# Offline owner integration. Only the synthetic queue below may be opened.
$ErrorActionPreference = 'Stop'
$toolRoot = Split-Path -Parent $PSScriptRoot
$manager = Join-Path $toolRoot 'Manage-ProjectRoomMessage.ps1'
. "$toolRoot\low-token\Common.ps1"
. "$toolRoot\RecipientPickup.ps1"
. "$toolRoot\DocScanOwner.ps1"
Import-Module "$toolRoot\ProjectRoomDeferrals.psm1" -Scope Local -Force
Import-Module "$toolRoot\ProjectRoomWorkflow.psm1" -Scope Local -Force
Import-Module "$toolRoot\release\DocScanPickup.psm1" -Scope Local -Force

# Use the real lock, reader and receipt writer without executing the production
# entry point or weakening its canonical path and local evidence checks.
$ast = [Management.Automation.Language.Parser]::ParseFile($manager,[ref]$null,[ref]$null)
foreach ($node in $ast.EndBlock.Statements) {
    if ($node -is [Management.Automation.Language.FunctionDefinitionAst]) {
        . ([scriptblock]::Create($node.Extent.Text))
    }
}
$tempRoot = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
if ($tempRoot.StartsWith('\\')) { throw 'Expected a local temp directory' }
$QueuePath = Join-Path $tempRoot "byh-scan-$([guid]::NewGuid().ToString('N'))"
$paths = @{QueuePath=$QueuePath; SpoolPath=(Join-Path $QueuePath 'spool')}
$oldMachine = $env:COMPUTERNAME
$oldThread = $env:CODEX_THREAD_ID
$em = 'Email Monitor'
$ds = 'Doc Scan'
$ie = 'Invoice Entry'
$rooms = Get-PrPickupRooms
$rooms.Add($ds,'01a07d59-9052-7623-a03c-f2b80b9116e0')
$proof = [pscustomobject]@{Digest='A'*64; Holds=@(); BlockingMessageIds=@()}
$BlockingMessageId = @()
$stale = 'review|protected|eligible|changed|stale'

function Assert-Case($Ok,$Label) {
    if (!$Ok) { throw "Failed $Label" }
    Write-Host "PASS $Label"
}
function Assert-Refusal($Row,[scriptblock]$Call,$Pattern,$Label) {
    $path = Get-RecordPath $QueuePath $Row.message_id
    $hashAtEntry = (Get-FileHash -LiteralPath $path).Hash
    $reason = ''
    try { $null = & $Call } catch { $reason = $_.Exception.Message }
    Assert-Case ($reason -match $Pattern -and (Get-FileHash -LiteralPath $path).Hash -ceq $hashAtEntry) "$Label ($reason)"
}
function Read-CaseRows {
    Get-ChildItem -LiteralPath "$QueuePath\records" -Filter '*.json' -File | ForEach-Object { Read-Record $_.FullName }
}
function New-Locator($Key) {
    @{site_url='https://lifeisanadventure.sharepoint.com/sites/SellYourHome'; item_id=$Key; content_hash=Get-LtSha256 $Key}
}
function New-CaseMessage($Step,$From,$To,$Parent=$null,[switch]$MisreportAction) {
    $id = "scan-case-$Step"
    $dispatch = "dispatch-$Step"
    $type = if ($Step -like '*Result') { 'result' } else { 'request' }
    $body = [ordered]@{summary="Fixture $Step"}
    if ($type -eq 'request') {
        $body.requested_operation = $Step
        $body.completion_mode = 'route-and-monitor'
        if ($Step -eq 'SplitCombinedScan') {
            $body.scan_reference = New-Locator 'source-scan'
        } else {
            $body.source_workflow = $ds
            $body.packet_id = 'fixture-packet'
            $body.packet_version = 1
            $body.record_count = 1
            $body.confidence_status = 'Ready'
            $body.packet_reference = New-Locator 'review-packet'
            $body.saved_document_reference = New-Locator 'saved-invoice'
        }
    } else {
        $body.final_state = $Parent.result.state
        $body.business_action_performed = [bool]$MisreportAction
    }
    $refs = @(@{reference_id='origin'; sender='fixture'; task_turn_id="turn-$Step"})
    if ($From -ceq $em) { $refs[0].outlook_message_id = 'fixture-combined-scan' }
    if ($Parent) {
        $body.parent_message_id = $Parent.message_id
        $body.parent_dispatch_id = $Parent.dispatch_id
        $body.parent_payload_hash = $Parent.payload_hash
        $refs += New-PrWorkflowReference -MessageId $id -DispatchId $dispatch -ParentRecord $Parent -WorkflowId $wf -RequireResult:($type -eq 'request')
        if ($type -eq 'result') {
            $refs += @{reference_id='parent'; message_id=$Parent.message_id; payload_hash=$Parent.payload_hash}
        }
    } else {
        $refs += New-PrWorkflowReference -MessageId $id -DispatchId $dispatch -RootCompletionOwner Source -RequireResult
    }
    $message = @{
        MessageId=$id; DispatchId=$dispatch; MessageType=$type; ParentMessageId=$Parent.message_id
        SourceProjectRoom=$From; SourceTaskId=$rooms[$From]; SourceMachine='OFFICEASSIST'
        DestinationProjectRoom=$To; DestinationTaskId=$rooms[$To]; DestinationMachine='OFFICEASSIST'
        AuthorizationJson='{"authorized_by":"fixture","instruction":"fixture only","scope":"intake","business_action_authorized":false,"evidence_reference":"origin"}'
        ReferencesJson=(ConvertTo-Json -InputObject $refs -Depth 12 -Compress)
        PayloadJson=($body | ConvertTo-Json -Depth 12 -Compress)
    }
    $env:CODEX_THREAD_ID = $rooms[$From]
    if ($From -ceq $em) {
        $fields = $message.Clone()
        foreach ($name in 'SourceProjectRoom','SourceTaskId','SourceMachine') { $fields.Remove($name) }
        $sender = "$toolRoot\..\..\Project Rooms\Email Monitor\tools\Send-EmailMonitorProjectRoomHandoff.ps1"
        $validation = & $sender @fields -ValidateOnly | ConvertFrom-Json
        Assert-Case ($validation.valid -and !$validation.central_record_created) 'Email Monitor sender validation only'
    }
    & $manager @paths @message -Action Send | ConvertFrom-Json
}
function Read-CasePlan($Row,[object[]]$Effects=@(),[switch]$Received) {
    $ActorProjectRoom = $Row.destination.project_room
    $ActorTaskId = $rooms[$ActorProjectRoom]
    $env:CODEX_THREAD_ID = $ActorTaskId
    Read-PrScanPlan -Evidence $proof -PriorEffects $Effects -Received:$Received
}
function Receive-CaseMessage($Plan,[object[]]$Effects=@(),$Snapshot=$null) {
    $ActorProjectRoom = $Plan.room
    $ActorTaskId = $rooms[$ActorProjectRoom]
    $item = $Plan.next_for_review
    $MessageId = $item.message_id
    $DispatchId = $item.dispatch_id
    $ExpectedVersion = $item.version
    $ExpectedHash = $item.payload_hash
    $ExpectedRecordVersion = $item.parent_version
    $ExpectedConfigHash = $proof.Digest
    $EvidenceReviewed = $true
    $ExpectedScanReview = $item.review_token
    if (!$Snapshot) {
        $Snapshot = Read-PrPickupInventory
        $Plan = Read-PrScanPlan -Evidence $proof -PriorEffects $Effects
    }
    Invoke-WithQueueLock { Confirm-PrScanPickup -Evidence $proof -Inventory $Snapshot -Plan $Plan }
}
function Set-CaseState($Row,$Action) {
    $actor = @{MessageId=$Row.message_id; ActorProjectRoom=$Row.destination.project_room; ActorTaskId=$Row.destination.task_id}
    $env:CODEX_THREAD_ID = $actor.ActorTaskId
    if ($Action -eq 'StartProcessing') {
        $actor.RequireReviewedStart = $true
        $actor.ExpectedVersion = Get-LtVersion $Row
        $actor.ExpectedHash = $Row.payload_hash
    }
    & $manager @paths @actor -Action $Action -Detail 'Fixture only' -ResultJson '{"business_action_performed":false}' | ConvertFrom-Json
}
function Start-CaseMessage($Row) {
    $plan = Read-CasePlan $Row
    $item = $plan.next_for_review
    Assert-Case ($plan.candidates -eq 1 -and $item.message_id -ceq $Row.message_id -and $item.review_token -and
        $item.version -ceq (Get-LtVersion $Row) -and [string]$item.parent_message_id -ceq [string]$Row.parent_message_id) "review $($Row.message_id)"
    Assert-Refusal $Row { Set-CaseState $Row Accept } 'Doc Scan owner review required' 'ordinary acceptance cannot bypass owner review'
    $receipt = Receive-CaseMessage $plan
    $saved = Read-Record (Get-RecordPath $QueuePath $Row.message_id)
    Assert-Case ($receipt.version -ceq (Get-LtVersion $saved) -and $saved.state -ceq 'Accepted' -and
        (Test-LtReceipt $saved) -and !$saved.attempts.Count -and !$receipt.business_action_performed) "receipt $($Row.message_id)"
    $accepted = Read-CasePlan $saved -Received
    Assert-Case ($accepted.candidates -eq 1 -and $accepted.next_for_review.state -ceq 'Accepted' -and
        $accepted.next_for_review.version -ceq $receipt.version) "owner sees accepted $($Row.message_id)"
    Set-CaseState $saved StartProcessing
}

$null = New-Item -ItemType Directory -Path $QueuePath
try {
    $env:COMPUTERNAME = 'OFFICEASSIST'
    $null = & $manager @paths -Action Initialize
    $split = New-CaseMessage SplitCombinedScan $em $ds
    $wf = ($split.references | Where-Object { $_.workflow_id }).workflow_id
    Assert-Refusal $split { & $manager @paths -Action ReviewPickup -DocScanPickup } 'Invalid Doc Scan' 'missing prior evidence rejected'
    Assert-Refusal $split { & $manager @paths -Action ReviewPickup -DocScanPickup -PriorEffects @() } 'canonical queue' 'live entry point refuses a test queue'
    $review = Read-CasePlan $split
    $env:CODEX_THREAD_ID = $rooms[$ie]
    Assert-Refusal $split { Receive-CaseMessage $review -Snapshot (Read-PrPickupInventory) } 'identity|owner|thread' 'wrong thread leaves scan untouched'
    $env:CODEX_THREAD_ID = $rooms[$ds]
    $effect = [pscustomobject]@{room=$ds; scan_reference=$split.payload.scan_reference}
    Assert-Refusal $split { Receive-CaseMessage $review @($effect) } $stale 'new filing evidence prevents receipt'
    $other = [pscustomobject]@{room=$ds; scan_reference=New-Locator 'other-source'}
    $changed = Read-CasePlan $split @($other)
    Assert-Case ($changed.candidates -eq 1 -and $review.next_for_review.review_token -cne $changed.next_for_review.review_token) 'all reviewed evidence is bound'
    Assert-Refusal $split { Receive-CaseMessage $review @($other) } $stale 'changed evidence requires review even if still eligible'
    $split = Start-CaseMessage $split
    $generic = Get-PrWorkPlan -Records @($split) -ProjectRoom $ds -TaskId $rooms[$ds] -Machine 'OFFICEASSIST'
    Assert-Case (!$generic.independent_candidates -and $generic.deferred_or_protected.Count -eq 1) 'ordinary review cannot resume a tracked split'
    Assert-Refusal $split { Receive-CaseMessage $review } $stale 'stale review cannot accept twice'
    $active = Read-CasePlan $split -Received
    Assert-Case ($active.candidates -eq 1 -and $active.next_for_review.state -ceq 'Processing' -and
        $active.next_for_review.version -ceq (Get-LtVersion $split)) 'processing scan remains visible to its owner'

    $packet = New-CaseMessage ReviewPacket $ds $ie $split
    Assert-Case (!(Read-CasePlan $split -Received).candidates) 'scan waits while the packet is with Invoice Entry'
    $legacy = Get-PrPickupPlan -Room $ie -Records @(Read-CaseRows) -Evidence $proof
    Assert-Case (!$legacy.candidates -and !(Get-PrPickupRooms).ContainsKey($ds)) 'standard two-room intake excludes scan traffic'
    $packet = Set-CaseState (Start-CaseMessage $packet) Complete
    Assert-Case (!(Read-CasePlan $split -Received).candidates) 'packet completion alone does not release the scan'
    Assert-Refusal $packet { New-CaseMessage PacketResult $ie $ds $packet -MisreportAction } 'WorkflowScanReturnMismatch' 'callback cannot invent a business action'
    Assert-Case (@(Read-CaseRows).Count -eq 2) 'invalid callback never published'
    $reply = New-CaseMessage PacketResult $ie $ds $packet
    $before = Read-CasePlan $reply
    $split = Set-CaseState $split Update
    $after = Read-CasePlan $reply
    Assert-Case ($after.candidates -eq 1 -and $before.next_for_review.parent_version -ceq $after.next_for_review.parent_version -and
        $before.next_for_review.version -ceq $after.next_for_review.version -and
        $before.next_for_review.review_token -cne $after.next_for_review.review_token) 'only the grandparent changed'
    Assert-Refusal $reply { Receive-CaseMessage $before } $stale 'packet return requires a fresh review'
    # Even apparently current inventory metadata cannot substitute for a
    # fresh comparison of the bytes in the reviewed ancestor chain.
    Assert-Refusal $reply { Receive-CaseMessage $before -Snapshot (Read-PrPickupInventory) } 'ancestor changed' 'locked ancestor recheck rejects stale scan'
    $null = Set-CaseState (Start-CaseMessage $reply) Complete
    $ready = Read-CasePlan $split -Received
    Assert-Case ($ready.candidates -eq 1 -and $ready.next_for_review.message_id -ceq $split.message_id -and
        $ready.next_for_review.state -ceq 'Processing') 'completed packet return releases only the waiting scan'
    $filed = Read-CasePlan $split @($effect) -Received
    Assert-Case ($filed.candidates -eq 1 -and $filed.next_for_review.reconcile_only) 'a filed source can be reconciled without filing it again'
    $split = Set-CaseState $split Complete
    $waiting = (Get-PrWorkflowStatus -Records @(Read-CaseRows)).workflows[0]
    Assert-Case ($waiting.status -ceq 'AwaitingResult' -and $waiting.missing_results -eq 1) 'Email Monitor still needs its return'
    $result = New-CaseMessage ScanResult $ds $em $split
    $null = Set-CaseState (Start-CaseMessage $result) Complete
    $view = Get-PrWorkflowStatus -Records @(Read-CaseRows)
    $case = $view.workflows[0]
    Assert-Case ($view.count -eq 1 -and !$view.untracked_rows -and $case.workflow_id -ceq $wf -and
        $case.message_count -eq 4 -and $case.completion_owner -ceq $em -and $case.status -ceq 'Completed' -and
        !$case.outstanding_count -and !$case.missing_results -and !$case.exceptions) 'one completed Email Monitor workflow from four messages'
} finally {
    $env:COMPUTERNAME = $oldMachine
    $env:CODEX_THREAD_ID = $oldThread
    $resolved = (Resolve-Path -LiteralPath $QueuePath).Path
    if ((Split-Path -Parent $resolved) -eq $tempRoot -and (Split-Path -Leaf $resolved) -cmatch '^byh-scan-[0-9a-f]{32}$' -and
        !((Get-Item -LiteralPath $resolved).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
