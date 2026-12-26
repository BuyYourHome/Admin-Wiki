# Offline. Only the disposable manager records are written. No transport or mailbox.
$ErrorActionPreference = 'Stop'
$toolRoot = Split-Path -Parent $PSScriptRoot
$manager = Join-Path $toolRoot 'Manage-ProjectRoomMessage.ps1'
. "$toolRoot\low-token\Common.ps1"
. "$toolRoot\RecipientPickup.ps1"
Import-Module "$toolRoot\ProjectRoomDeferrals.psm1" -Scope Local -Force
Import-Module "$toolRoot\ProjectRoomWorkflow.psm1" -Scope Local -Force

$em = 'Email Monitor'
$ie = 'Invoice Entry'
$rooms = Get-PrPickupRooms
$proof = @{Digest='A'*64; Holds=@(); BlockingMessageIds=@()}
$tempRoot = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
$scratch = Join-Path $tempRoot "byh-workflow-$([guid]::NewGuid().ToString('N'))"
$paths = @{QueuePath=(Join-Path $scratch 'queue'); SpoolPath=(Join-Path $scratch 'spool')}
$oldMachine = $env:COMPUTERNAME
$oldThread = $env:CODEX_THREAD_ID

function Assert-Case($Condition,$Label) {
    if (!$Condition) { throw "Failed $Label" }
    Write-Host "PASS $Label"
}
function Read-CaseRecords {
    Get-ChildItem -LiteralPath (Join-Path $paths.QueuePath 'records') -Filter '*.json' -File |
        ForEach-Object { Read-LtJson $_.FullName }
}
function Read-CaseDashboard {
    $repo = [IO.Path]::GetFullPath("$toolRoot\..\..")
    $response = & "$repo\Project Rooms\Dashboard\tools\Get-TransactionAttention.ps1" -RepositoryRoot $repo -QueuePath $paths.QueuePath
    Assert-Case ($response -notmatch 'fixture|wfcase-|@|source-|sent-|task_id|[a-f0-9]{64}') 'Dashboard omits private evidence'
    $response | ConvertFrom-Json
}
function Assert-RejectedDecision($Parameters,$Expected) {
    $reason = ''
    try { $null = New-PrTimecardDecisionReference @Parameters } catch { $reason = $_.Exception.Message }
    Assert-Case ($reason -ceq $Expected) "reply stopped with $Expected"
}
function Get-CaseSummary($Count) {
    $view = Get-PrWorkflowStatus -Records @(Read-CaseRecords)
    $case = $view.workflows[0]
    Assert-Case ($view.workflows.Count -eq 1 -and $case.message_count -eq $Count -and
        $case.origin_room -ceq $em) "single Email Monitor workflow with $Count messages"
    $case
}
function New-CaseMessage($Step,$From,$Type,$Parent=$null,[switch]$RequireResult) {
    $id = "wfcase-$Step"
    $dispatch = "wfcase-dispatch-$Step"
    $to = if ($From -ceq $em) { $ie } else { $em }
    $ref = if ($Type -ceq 'decision') {
        New-PrTimecardDecisionReference @decisionArgs
    } elseif ($Parent) {
        New-PrWorkflowReference -MessageId $id -DispatchId $dispatch -ParentRecord $Parent -WorkflowId $wf -RequireResult:$RequireResult
    } else {
        New-PrWorkflowReference -MessageId $id -DispatchId $dispatch -RootCompletionOwner Destination
    }
    $refs = @(@{reference_id='origin'; sender='fixture'; outlook_message_id="source-$id"},$ref)
    if ($Parent) {
        $refs += @{reference_id='parent'; message_id=$Parent.message_id; payload_hash=$Parent.payload_hash}
    }
    if ($Type -ceq 'result') {
        # The delivery callback contract permits exactly these seven fields.
        $body = [ordered]@{
            delivery_request_id=$Parent.payload.delivery_request_id; status='Sent and Verified'
            sent_message_id="sent-$id"; sent_timestamp='2026-12-24T10:01:00Z'
            recipients=[ordered]@{to=@('review@example.invalid'); cc=@(); bcc=@()}
            subject="fixture-$Step"; attachment_verification=@("fixture-$Step.pdf")
        }
    } else {
        $body = [ordered]@{summary="fixture-$Step"}
        if ($Parent) { $body.parent_payload_hash=$Parent.payload_hash }
        if ($to -ceq $em) {
            $body.delivery_request_id="delivery-$id"
            $body.originating_project_room=$ie
            $body.originating_task_thread_id=$rooms[$ie]
            $body.callback_project_room=$ie
            $body.callback_task_thread_id=$rooms[$ie]
        }
    }
    $message = @{
        MessageId=$id; DispatchId=$dispatch; MessageType=$Type; ParentMessageId=$Parent.message_id
        SourceProjectRoom=$From; SourceTaskId=$rooms[$From]; SourceMachine='OFFICEASSIST'
        DestinationProjectRoom=$to; DestinationTaskId=$rooms[$to]; DestinationMachine='OFFICEASSIST'
        AuthorizationJson='{"authorized_by":"fixture","instruction":"fixture only","scope":"intake","business_action_authorized":false,"evidence_reference":"origin"}'
        ReferencesJson=(ConvertTo-Json -InputObject $refs -Depth 12 -Compress)
        PayloadJson=($body | ConvertTo-Json -Depth 12 -Compress)
    }
    if ($From -ceq $em) {
        $inputFields = $message.Clone()
        foreach ($name in 'SourceProjectRoom','SourceTaskId','SourceMachine') { $inputFields.Remove($name) }
        $sender = "$toolRoot\..\..\Project Rooms\Email Monitor\tools\Send-EmailMonitorProjectRoomHandoff.ps1"
        $validated = & $sender @inputFields -ValidateOnly | ConvertFrom-Json
        Assert-Case ($validated.valid -and !$validated.central_record_created) "sender contract for $Step"
    }
    $row = & $manager @paths @message -Action Send | ConvertFrom-Json
    $plan = Get-PrPickupPlan -Records @(Read-CaseRecords) -Room $to -Evidence $proof
    Assert-Case ($plan.candidates -eq 1 -and !$plan.protected.Count -and $plan.next_for_review.message_id -ceq $id -and
        $plan.next_for_review.version -ceq (Get-LtVersion $row)) "pickup and parent checks for $Step"
    if ($Type -ceq 'result') {
        Assert-Case ((Get-LtVersion $row.payload) -ceq (Get-LtVersion ($message.PayloadJson | ConvertFrom-Json))) "unchanged seven-field callback for $Step"
    }
    $row
}
function Set-CaseState($Row,$Action,$Detail='fixture') {
    $actor = @{MessageId=$Row.message_id; ActorProjectRoom=$Row.destination.project_room; ActorTaskId=$Row.destination.task_id}
    if ($Action -eq 'Update') {
        $actor.ExpectedHash = $Row.payload_hash
        $actor.ExpectedVersion = Get-LtVersion $Row
    }
    & $manager @paths @actor -Action $Action -Detail $Detail -ResultJson '{"business_action_performed":false}' | ConvertFrom-Json
}
function Start-CaseMessage($Row) {
    $accepted = Set-CaseState $Row Accept
    Assert-Case ($accepted.state -ceq 'Accepted' -and (Test-LtReceipt $accepted)) "receipt for $($Row.message_id)"
    Set-CaseState $accepted StartProcessing
}
function Complete-CaseDelivery($Step,$Parent) {
    $delivery = New-CaseMessage $Step $ie request $Parent -RequireResult
    $handoff = (Get-PrWorkflowStatus -Records @(Read-CaseRecords)).workflows[0]
    Assert-Case ($handoff.completion_owner -ceq $ie -and $handoff.responsible_rooms.Count -eq 1 -and
        $handoff.responsible_rooms[0] -ceq $em) "$Step delivery with Email Monitor while Invoice Entry retains ownership"
    $sent = Set-CaseState (Start-CaseMessage $delivery) Complete
    $awaiting = (Get-PrWorkflowStatus -Records @(Read-CaseRecords)).workflows[0]
    Assert-Case ($awaiting.status -ceq 'AwaitingResult' -and $awaiting.missing_results -eq 1) "$Step callback still required"
    $callback = New-CaseMessage "$Step-result" $em result $sent
    $null = Set-CaseState (Start-CaseMessage $callback) Complete
    $sent
}

if ($scratch.StartsWith('\\')) { throw 'Expected a local temp directory' }
$null = New-Item -ItemType Directory -Path $scratch
try {
    # The manager stamps its fixture receipts with the local process machine.
    $env:COMPUTERNAME = 'OFFICEASSIST'
    $env:CODEX_THREAD_ID = $rooms[$ie]
    $null = & $manager @paths -Action Initialize
    $empty = Read-CaseDashboard
    Assert-Case ($empty.workflows.status -ceq 'available' -and $empty.workflows.total -eq 0) 'empty workflow view'
    $root = New-CaseMessage timecard $em request
    $wf = ($root.references | Where-Object { $_.workflow_id }).workflow_id
    $queued = Get-CaseSummary 1
    Assert-Case ((Read-CaseDashboard).workflows.items[0].owner -ceq $em) 'Dashboard shows intake owner'
    Assert-Case ($wf -and $queued.status -ceq 'Queued' -and $queued.completion_owner -ceq $em) 'Email Monitor owns intake before acceptance'
    $root = Start-CaseMessage $root
    $active = Get-CaseSummary 1
    Assert-Case ($active.status -ceq 'Processing' -and $active.completion_owner -ceq $ie -and
        $ie -cin $active.responsible_rooms) 'Invoice Entry owns the accepted timecard'

    $draft = Complete-CaseDelivery draft $root
    $decisionArgs = @{
        Records=@(Read-CaseRecords); WorkflowId=$wf; DeliveryMessageId=$draft.message_id
        VerifiedSentMessageId='sent-wfcase-draft-result'; ReplySender='WesWill@BuyYourHomeLLC.com'
        SentDraftHash='A'*64; CurrentDraftHash='a'*64
        MessageId='wfcase-approval'; DispatchId='wfcase-dispatch-approval'
    }
    Assert-RejectedDecision $decisionArgs NoVerifiedTimecardWait
    $root = Set-CaseState $root Update "PR-WORKFLOW/1 WaitingForWes $($draft.message_id)"
    $waiting = Get-CaseSummary 3
    Assert-Case ($waiting.status -ceq 'WaitingForWes' -and $waiting.completion_owner -ceq $ie) 'draft returned for decision'
    $page = Read-CaseDashboard
    $shown = $page.workflows.items[0]
    Assert-Case ($page.workflows.status -ceq 'available' -and $page.workflows.total -eq 1 -and $page.counts.total -eq 0 -and
        $shown.status -ceq 'WaitingForWes' -and $shown.messages -eq 3 -and $shown.next[0] -ceq 'Wes' -and
        $shown.rootRoom -ceq $ie -and $shown.ref -ceq $waiting.root_ref) 'one workflow waiting separately from approval requests'
    $decisionArgs.Records = @(Read-CaseRecords)
    foreach ($name in 'CurrentDraftHash','ReplySender','VerifiedSentMessageId','DeliveryMessageId') {
        $bad = $decisionArgs.Clone()
        $bad[$name] = if ($name -eq 'CurrentDraftHash') { 'b'*64 } else { 'different' }
        $reason = switch ($name) {
            'VerifiedSentMessageId' { 'TimecardDraftLinkMismatch' }
            'DeliveryMessageId' { 'TimecardDraftNotUnique' }
            default { 'TimecardReplyEvidenceMismatch' }
        }
        Assert-RejectedDecision $bad $reason
    }

    $decision = Start-CaseMessage (New-CaseMessage approval $em decision $draft)
    $decisionArgs.Records = @(Read-CaseRecords)
    Assert-RejectedDecision $decisionArgs NoVerifiedTimecardWait
    $final = Complete-CaseDelivery final $decision
    $null = Set-CaseState $decision Complete
    Assert-Case ((Get-CaseSummary 6).status -cne 'Completed') 'delivery alone does not close the invoice'
    $null = Set-CaseState $root Complete
    $done = Get-CaseSummary 6
    Assert-Case ($done.status -ceq 'Completed' -and $done.completion_owner -ceq $ie) 'invoice closed by its owner'
    $page = Read-CaseDashboard
    Assert-Case ($page.workflows.total -eq 1 -and $page.workflows.completed -eq 1 -and
        $page.workflows.items[0].messages -eq 6 -and $page.workflows.items[0].next.Count -eq 0) 'Dashboard counts one completed invoice'

    $records = @(Read-CaseRecords)
    Assert-Case (@($records | Where-Object { Test-LtCompleted $_ }).Count -eq 6 -and
        (New-PrPickupIndex $records).conflicts.Count -eq 0) 'six completed records share a workflow without collisions'
    $report = & "$toolRoot\Measure-ProjectRoomProgress.ps1" -Records $records -IncludeWorkflows
    $summary = $report.workflow_summary
    $lookup = Find-PrWorkReference -Records $records -Reference $summary.workflows[0].root_ref
    Assert-Case ($report.completed -eq 6 -and $summary.count -eq 1 -and $lookup.message_id -ceq $root.message_id -and
        ($summary | ConvertTo-Json -Depth 10) -notmatch 'fixture|wfcase-|@|source-|sent-|task_id') 'private root lookup and redacted summary'
    $withoutResult = @($records | Where-Object { $_.message_id -cne 'wfcase-final-result' })
    Assert-Case ((Get-PrWorkflowStatus -Records $withoutResult).workflows[0].status -ceq 'AwaitingResult') 'missing result overrides a completed parent'
    $withoutDecision = @($records | Where-Object { $_.message_id -cne 'wfcase-approval' })
    Assert-Case ((Get-PrWorkflowStatus -Records $withoutDecision).workflows[0].status -ceq 'Unverified') 'missing parent is never inferred'
    $earlier = @(Read-CaseRecords)
    ($earlier | Where-Object { $_.message_type -ceq 'decision' }).created_at_utc = '2020-01-01T00:00:00Z'
    Assert-Case ((Get-PrWorkflowStatus -Records $earlier).workflows[0].status -ceq 'Unverified') 'early decision cannot satisfy a later wait'
    $premature = @(Read-CaseRecords)
    $intake = $premature | Where-Object { $_.message_id -ceq 'wfcase-timecard' }
    $intake.result.completed_at_utc = $intake.receipt.accepted_at_utc
    Assert-Case ((Get-PrWorkflowStatus -Records $premature).workflows[0].status -ceq 'Unverified') 'premature root completion is not workflow closure'
    $failed = @(Read-CaseRecords)
    $reply = $failed | Where-Object { $_.message_id -ceq 'wfcase-final-result' }
    $reply.payload.status = 'Unresolved'
    $reply.receipt.payload_hash = $reply.payload_hash = Get-LtPayloadHash $reply
    Assert-Case ((Get-PrWorkflowStatus -Records $failed).workflows[0].status -ceq 'Exception') 'failed final delivery is never reported complete'
    $another = New-CaseMessage independent $em request
    $issue = Set-CaseState (Start-CaseMessage $another) NeedsWes 'fixture private decision'
    $page = Read-CaseDashboard
    $short = (Get-PrMessageDigest $issue.message_id).Substring(0,16)
    Assert-Case ($page.counts.wesDecision -eq 1 -and $page.workflows.total -eq 2 -and
        $page.items[0].workflowRef -ceq $short -and $page.items[0].destinationRoom -ceq $ie -and
        $page.workflows.completed -eq 1) 'private decision still visible with exact owner lookup'
    $review = & "$toolRoot\Get-ProjectRoomWork.ps1" -QueuePath $paths.QueuePath -ProjectRoom $ie -Reference $short | ConvertFrom-Json
    Assert-Case ($review.review_only -and $review.message_id -ceq $another.message_id) 'copy prompt resolves in the registered room'
    $broken = @(Read-CaseRecords)
    ($broken | Where-Object { $_.message_id -ceq 'wfcase-timecard' }).receipt = $null
    $isolated = Get-PrWorkflowStatus -Records $broken
    Assert-Case ($isolated.status -ceq 'partial' -and $isolated.count -eq 2 -and
        'Unverified' -cin $isolated.workflows.status -and 'Exception' -cin $isolated.workflows.status) 'missing receipt isolated to its workflow'
    $alternate = $another
    $alternate.payload = $root.payload
    # No common Outlook ID or other business key should mask the hash check.
    $root.references[0] = $alternate.references[0] = [pscustomobject]@{reference_id='origin'; value='common locator'; sender='fixture'}
    $root.payload_hash = Get-LtPayloadHash $root
    $alternate.payload_hash = Get-LtPayloadHash $alternate
    $conflicts = (New-PrPickupIndex @($root,$alternate)).conflicts
    Assert-Case ($conflicts[$root.message_id] -and $conflicts[$alternate.message_id]) 'different workflow IDs cannot conceal the same underlying request'
    $alternate.references = @($alternate.references[0])
    $alternate.payload_hash = Get-LtPayloadHash $alternate
    $conflicts = (New-PrPickupIndex @($root,$alternate)).conflicts
    Assert-Case ($conflicts[$root.message_id] -and $conflicts[$alternate.message_id]) 'legacy request remains duplicate evidence'
    # Change only in-memory index inputs to isolate the existing duplicate key.
    foreach ($row in $draft,$final) { $row.payload | Add-Member -NotePropertyName transaction_id -NotePropertyValue 'shared-operation' }
    $index = New-PrPickupIndex @($draft,$final)
    Assert-Case ($index.conflicts[$draft.message_id] -and $index.conflicts[$final.message_id]) 'same transaction_id still flags duplicate work'
    $stale = $issue
    $stale.destination.task_id = 'former-task'
    $stale.receipt.task_id = 'former-task'
    $stale.receipt.payload_hash = $stale.payload_hash = Get-LtPayloadHash $stale
    $stale | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath (Join-Path $paths.QueuePath 'records\wfcase-independent.json') -Encoding utf8
    $page = Read-CaseDashboard
    Assert-Case ($page.workflows.status -ceq 'partial' -and $page.workflows.completed -eq 1 -and
        'Unverified' -cin $page.workflows.items.status -and $short -cnotin $page.workflows.items.ref -and
        !$page.items[0].workflowRef) 'former chat never gets a review link'
} finally {
    $env:COMPUTERNAME = $oldMachine
    $env:CODEX_THREAD_ID = $oldThread
    $resolved = (Resolve-Path -LiteralPath $scratch).Path
    if ($resolved -ine $scratch -or (Split-Path -Parent $resolved) -ine $tempRoot -or
        (Split-Path -Leaf $resolved) -cnotmatch '^byh-workflow-[0-9a-f]{32}\z' -or
        ((Get-Item -LiteralPath $resolved).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected fixture path' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
