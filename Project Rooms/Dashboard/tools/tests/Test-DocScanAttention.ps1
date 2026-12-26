# Feed the regular Dashboard reader a private, disposable snapshot. No delivery or live queue.
$ErrorActionPreference = 'Stop'
$tools = Split-Path -Parent $PSScriptRoot
$repo = (Resolve-Path -LiteralPath (Join-Path $tools '..\..\..')).Path
$messaging = Join-Path $repo 'tools\pr-messaging'
. "$messaging\low-token\Common.ps1"
Import-Module "$messaging\ProjectRoomWorkflow.psm1" -Scope Local
Import-Module "$messaging\release\DocScanPickup.psm1" -Scope Local -Function Get-PrDocScanRooms
$pins = Get-PrDocScanRooms
$em = 'Email Monitor'
$ie = 'Invoice Entry'
$ds = 'Doc Scan'
$tempRoot = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
if ($tempRoot.StartsWith('\\')) { throw 'Expected local storage' }
$fixture = Join-Path $tempRoot "byh-scan-page-$([guid]::NewGuid().ToString('N'))"

function New-LocationFixture($Key) {
    [ordered]@{site_url='https://lifeisanadventure.sharepoint.com/sites/SellYourHome'; item_id=$Key; content_hash=Get-LtSha256 $Key}
}
function New-PageRecord($Name,$From,$To,$Parent=$null) {
    $id = "private-message-$Name"
    $dispatch = "private-dispatch-$Name"
    $result = $Name -like '*Result'
    $body = [ordered]@{summary="private-summary-$Name"}
    $refs = @([ordered]@{reference_id='origin';sender='fixture';task_turn_id='private-turn'})
    if ($Parent) {
        $body.parent_message_id = $Parent.message_id
        $body.parent_dispatch_id = $Parent.dispatch_id
        $body.parent_payload_hash = $Parent.payload_hash
        $refs += New-PrWorkflowReference -MessageId $id -DispatchId $dispatch -ParentRecord $Parent -WorkflowId $Parent.references[1].workflow_id -RequireResult:(!$result)
    } elseif ($To -ceq $ds) {
        $refs += New-PrWorkflowReference -MessageId $id -DispatchId $dispatch -RootCompletionOwner Source -RequireResult
    } else {
        $refs += New-PrWorkflowReference -MessageId $id -DispatchId $dispatch -RootCompletionOwner Destination
    }
    if ($result) {
        $refs += [ordered]@{reference_id='parent'; message_id=$Parent.message_id; payload_hash=$Parent.payload_hash}
        $body.final_state = $Parent.state
        $body.business_action_performed = $false
    } elseif ($To -ceq $ds) {
        $body.requested_operation = 'SplitCombinedScan'
        $body.completion_mode = 'route-and-monitor'
        $body.scan_reference = New-LocationFixture 'private-scan'
    } elseif ($From -ceq $ds) {
        $body.requested_operation = 'ReviewPacket'
        $body.completion_mode = 'route-and-monitor'
        $body.source_workflow = $ds
        $body.packet_id = 'private-packet'
        $body.packet_version = 1
        $body.record_count = 1
        $body.confidence_status = 'Ready'
        $body.packet_reference = New-LocationFixture 'private-packet'
        $body.saved_document_reference = New-LocationFixture 'private-invoice'
    }
    [pscustomobject][ordered]@{
        schema_version=1; authoritative=$true; message_id=$id; dispatch_id=$dispatch
        message_type=if ($result) { 'result' } else { 'request' }
        parent_message_id=$Parent.message_id; references=$refs; payload=$body; payload_hash=$null
        source=[ordered]@{machine='OFFICEASSIST'; project_room=$From; task_id=$pins[$From]}
        destination=[ordered]@{machine='OFFICEASSIST'; project_room=$To; task_id=$pins[$To]}
        authorization=[ordered]@{authorized_by='fixture'; instruction='private-intake'; scope='intake'; evidence_reference='origin'; business_action_authorized=$false}
        state='Queued'; attempts=@(); attempt_count=0; max_attempts=1; receipt=$null; result=$null
    }
}
function Save-PageRecord($Row,$State='Queued') {
    $Row.payload_hash = Get-LtPayloadHash $Row
    $Row.state = $State
    $Row.result = $null
    $Row.receipt = $null
    if ($State -cne 'Queued') {
        $Row.receipt = [pscustomobject][ordered]@{
            task_id=$Row.destination.task_id; project_room=$Row.destination.project_room; machine='OFFICEASSIST'
            message_id=$Row.message_id; dispatch_id=$Row.dispatch_id; payload_hash=$Row.payload_hash; accepted_at_utc='2026-12-18T12:00:00Z'
        }
        if ($State -cne 'Processing') {
            $Row.result = [ordered]@{state=$State; machine='OFFICEASSIST'; completed_at_utc='2026-12-18T12:05:00Z'
                detail='private-detail'; data=@{business_action_performed=$false}}
        }
    }
    $Row | ConvertTo-Json -Depth 20 -Compress | Set-Content -LiteralPath "$fixture\records\$($Row.message_id).json" -Encoding UTF8
}
function Read-Page($Expected) {
    $raw = & "$tools\Get-TransactionAttention.ps1" -RepositoryRoot $repo -QueuePath $fixture
    if ($raw -match 'private-|fixture|sharepoint|[a-f0-9]{64}|[a-f0-9]{8}-[a-f0-9]{4}-') { throw 'Exposed private evidence' }
    $page = $raw | ConvertFrom-Json
    $view = $page.workflows
    $regular = @($view.items | Where-Object { $_.rootRoom -ceq $ie })
    if (!$page.ok -or $view.total -ne 2 -or $regular.Count -ne 1 -or $regular[0].status -cne 'Queued') { throw 'Lost independent invoice' }
    $item = @($view.items | Where-Object { $_.rootRoom -cne $ie })[0]
    if ($item.status -cne $Expected) { throw "Expected $Expected, got $($item.status)" }
    if ($Expected -ceq 'Unverified') {
        if ($view.status -cne 'partial' -or $item.ref -or $item.owner -or $item.next.Count -or !$item.attention) { throw 'Untrusted route visible' }
    } elseif ($view.status -cne 'available' -or $item.rootRoom -cne $ds -or $item.origin -cne $em -or $item.owner -cne $em) {
        throw 'Incorrect ownership'
    }
    $page
}

$null = New-Item -ItemType Directory -Path "$fixture\records"
try {
    Save-PageRecord (New-PageRecord ordinary $em $ie)
    $scan = New-PageRecord scan $em $ds
    Save-PageRecord $scan 'Needs Wes'
    $decision = Read-Page Exception
    if ($decision.counts.wesDecision -ne 1 -or $decision.items[0].destinationRoom -cne $ds -or
        $decision.items[0].workflowRef -cnotmatch '^[a-f0-9]{16}\z') { throw 'Missing safe decision lookup' }
    $scan.destination.task_id = 'private-stale-task'
    Save-PageRecord $scan 'Needs Wes'
    $stale = Read-Page Unverified
    if ($stale.items[0].workflowRef -or $stale.items[0].destinationRoom) { throw 'Stale scan lookup' }
    $scan.destination.task_id = $pins[$ds]
    $scan.payload.requested_operation = 'Other'
    Save-PageRecord $scan
    $null = Read-Page Unverified
    $scan.payload.requested_operation = 'SplitCombinedScan'
    Save-PageRecord $scan Processing
    $packet = New-PageRecord packet $ds $ie $scan
    Save-PageRecord $packet
    $queued = (Read-Page Queued).workflows.items | Where-Object { $_.rootRoom -ceq $ds }
    if ($queued.messages -ne 2 -or $queued.next.Count -ne 1 -or $queued.next[0] -cne $ie) { throw 'Missing packet handoff' }
    Save-PageRecord $packet 'Needs Wes'
    if ((Read-Page Exception).items[0].destinationRoom -cne $ie) { throw 'Missing packet review lookup' }
    $scan.payload.summary = 'private-different-request'
    Save-PageRecord $scan Processing
    if ((Read-Page Unverified).items[0].workflowRef) { throw 'Review lookup survived changed parent' }
    $scan.payload.summary = 'private-summary-scan'
    Save-PageRecord $scan Processing
    Save-PageRecord $packet Completed
    $null = Read-Page AwaitingResult
    $reply = New-PageRecord packetResult $ie $ds $packet
    Save-PageRecord $reply Completed
    Save-PageRecord $scan Completed
    $answer = New-PageRecord scanResult $ds $em $scan
    Save-PageRecord $answer Completed
    $closed = (Read-Page Completed).workflows
    if ($closed.completed -ne 1 -or ($closed.items | Where-Object { $_.status -ceq 'Completed' }).messages -ne 4) { throw 'Incorrect scan completion' }
    $answer.payload.business_action_performed = $true
    Save-PageRecord $answer Completed
    $null = Read-Page Unverified
    'PASS Doc Scan decision, stale pin, unsupported operation, packet handoff, both returns, contradictory result, privacy and independent invoice'
} finally {
    $scratch = Get-Item -LiteralPath $fixture -Force
    if ($scratch.Parent.FullName -eq $tempRoot -and $scratch.Name -cmatch '^byh-scan-page-[0-9a-f]{32}$' -and
        !($scratch.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $scratch.FullName -Recurse -Force
    }
}
