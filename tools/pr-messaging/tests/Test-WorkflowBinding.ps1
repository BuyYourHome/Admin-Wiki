# Offline regression. Every manager invocation uses a new local queue and spool.
$ErrorActionPreference = 'Stop'
$tools = Split-Path -Parent $PSScriptRoot
$manager = Join-Path $tools 'Manage-ProjectRoomMessage.ps1'
Import-Module "$tools\ProjectRoomWorkflow.psm1" -Scope Local -Force
$tempRoot = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
$scratch = Join-Path $tempRoot "byh-binding-$([guid]::NewGuid().ToString('N'))"
$paths = @{QueuePath=(Join-Path $scratch 'queue'); SpoolPath=(Join-Path $scratch 'spool')}
$records = Join-Path $paths.QueuePath 'records'

function Assert-Case($Condition,$Label) {
    if (!$Condition) { throw "Failed $Label" }
    Write-Host "PASS $Label"
}
function Get-CaseSnapshot {
    @(Get-ChildItem -LiteralPath $scratch -File -Force -Recurse | Sort-Object FullName | ForEach-Object {
        if ($_.Name -ne '.queue.lock') { $_.FullName + '=' + (Get-FileHash -LiteralPath $_.FullName).Hash }
    }) -join '|'
}
function Assert-Refusal($Label,$Expected,[scriptblock]$Operation) {
    $before = Get-CaseSnapshot
    $failure = $null
    try { $null = & $Operation } catch { $failure = $_.Exception.Message }
    if (!$failure -or $failure -cnotmatch $Expected) { throw "$Label expected $Expected, got '$failure'" }
    Assert-Case ((Get-CaseSnapshot) -ceq $before) "$Label refused with queue and spool unchanged"
}
function New-CaseRoot($Id) {
    New-PrWorkflowReference -MessageId $Id -DispatchId "dispatch-$Id" -RootCompletionOwner Destination
}
function Send-Case {
    param($Id,$Link,$Parent,[switch]$Offline,[switch]$Result,[switch]$WrongRoute,
        [switch]$MarkerAuthority,[switch]$DuplicateMarker,[switch]$AlterBody)
    $refs = @([ordered]@{reference_id='source'; value="source-$Id"; sender='fixture'})
    if ($Link) { $refs += $Link }
    if ($DuplicateMarker) { $refs += $Link }
    if ($Parent) { $refs += [ordered]@{reference_id='parent'; message_id=$Parent.message_id; payload_hash=$Parent.payload_hash} }
    $authority = [ordered]@{authorized_by='fixture'; instruction='fixture only'; scope='review'
        business_action_authorized=$false; evidence_reference='source'}
    if ($MarkerAuthority) { $authority.evidence_reference='pr-workflow-v1' }
    $from = 'Origin'
    $to = 'Recipient'
    if ($Result) { $from,$to = $to,$from }
    $message = @{
        MessageId=$Id; DispatchId="dispatch-$Id"; ParentMessageId=$Parent.message_id
        MessageType=$(if ($Result) { 'result' } else { 'request' })
        SourceProjectRoom=$from; SourceTaskId="fixture-$from"; SourceMachine=$env:COMPUTERNAME
        DestinationProjectRoom=$to; DestinationTaskId="fixture-$to"; DestinationMachine=$env:COMPUTERNAME
        ReferencesJson=(ConvertTo-Json -InputObject $refs -Depth 10 -Compress)
        AuthorizationJson=($authority | ConvertTo-Json -Compress)
        PayloadJson='{"summary":"offline fixture"}'
    }
    if ($WrongRoute) { $message.DestinationTaskId='another-task' }
    if ($AlterBody) { $message.PayloadJson='{"summary":"different body"}' }
    & $manager @paths @message -Action Send -ForceOffline:$Offline | ConvertFrom-Json
}

if (!$env:COMPUTERNAME -or $scratch.StartsWith('\\')) { throw 'Local Windows fixtures required' }
$null = New-Item -ItemType Directory -Path $scratch
try {
    $null = & $manager @paths -Action Initialize
    $id = 'wfcase-offline'
    $link = New-PrWorkflowReference -MessageId $id -DispatchId "dispatch-$id" -RootCompletionOwner Source -RequireResult
    $pending = Send-Case $id $link -Offline
    $snapshot = Get-CaseSnapshot
    $again = Send-Case $id (New-PrWorkflowReference -MessageId $id -DispatchId "dispatch-$id" -RootCompletionOwner Source -RequireResult) -Offline
    Assert-Case ($pending.state -ceq 'Pending Host' -and !$pending.authoritative -and
        $pending.payload_hash -ceq $again.payload_hash -and (Get-CaseSnapshot) -ceq $snapshot) 'stable same-ID offline repeat'
    Assert-Refusal 'offline altered payload' 'Spool already contains MessageId with different content' { Send-Case $id $link -Offline -AlterBody }
    $synced = & $manager @paths -Action SyncSpool | ConvertFrom-Json
    $root = & $manager @paths -Action Get -MessageId $id | ConvertFrom-Json
    Assert-Case ($synced.count -eq 1 -and $synced.message_ids[0] -ceq $id -and
        !(Test-Path -LiteralPath (Join-Path $paths.SpoolPath "$id.json")) -and
        $root.authoritative -and $root.state -ceq 'Queued' -and $root.payload_hash -ceq $pending.payload_hash -and
        $root.references[1].workflow_id -ceq $link.workflow_id) 'SyncSpool preserves root and immutable content'
    $snapshot = Get-CaseSnapshot
    $again = Send-Case $id $link
    Assert-Case ($again.payload_hash -ceq $root.payload_hash -and (Get-CaseSnapshot) -ceq $snapshot) 'central same-ID repeat'
    Assert-Refusal 'tracked ID stripped to legacy' 'different immutable content' { Send-Case $id }
    Assert-Refusal 'altered body' 'different immutable content' { Send-Case $id $link -AlterBody }

    $legacy = Send-Case 'wfcase-legacy'
    $snapshot = Get-CaseSnapshot
    $same = Send-Case $legacy.message_id
    $view = Get-PrWorkflowStatus -Records @($root,$legacy)
    Assert-Case ($same.payload_hash -ceq $legacy.payload_hash -and (Get-CaseSnapshot) -ceq $snapshot -and
        $legacy.references.Count -eq 1 -and $legacy.references[0].reference_id -ceq 'source' -and
        $view.count -eq 1 -and $view.untracked_rows -eq 1 -and !$view.unverified) 'legacy stays untracked and idempotent'
    Assert-Refusal 'retroactive workflow tag' 'different immutable content' {
        Send-Case $legacy.message_id (New-CaseRoot $legacy.message_id)
    }

    $other = New-CaseRoot 'wfcase-other'
    $null = Send-Case $other.root_message_id $other
    $bad = New-CaseRoot 'wfcase-invalid'
    Assert-Refusal 'marker as authority' 'InvalidWorkflowBinding' { Send-Case $bad.bound_message_id $bad -MarkerAuthority }
    Assert-Refusal 'repeated marker' 'WorkflowReferenceMissingOrRepeated' { Send-Case $bad.bound_message_id $bad -DuplicateMarker }
    $bad.workflow_id = $bad.value = $link.workflow_id
    Assert-Refusal 'wrong workflow ID' 'InvalidWorkflowBinding' { Send-Case $bad.bound_message_id $bad -Offline }
    $bad.root_message_id = $root.message_id
    Assert-Refusal 'impersonated root' 'InvalidWorkflowRoot' { Send-Case $bad.bound_message_id $bad }

    $childId = 'wfcase-child'
    $childArgs = @{MessageId=$childId; DispatchId="dispatch-$childId"; ParentRecord=$root}
    Assert-Refusal 'wrong expected workflow in builder' 'UnexpectedWorkflowParent' {
        New-PrWorkflowReference @childArgs -WorkflowId $other.workflow_id
    }
    $child = New-PrWorkflowReference @childArgs -WorkflowId $link.workflow_id
    $child.parent_hash = 'bad'
    Assert-Refusal 'malformed parent hash' 'InvalidWorkflowParent' { Send-Case $childId $child $root -Offline }
    $child.parent_hash = '0'*64
    Assert-Refusal 'wrong parent hash' 'WorkflowParentMismatch' { Send-Case $childId $child $root }
    $child.parent_hash = $root.payload_hash
    $child.root_message_id = $other.root_message_id
    $child.workflow_id = $child.value = $other.workflow_id
    Assert-Refusal 'valid parent and root from different workflows' 'WorkflowChainMismatch' { Send-Case $childId $child $root }

    $actor = @{MessageId=$id; ActorProjectRoom=$root.destination.project_room; ActorTaskId=$root.destination.task_id}
    $null = & $manager @paths @actor -Action Accept
    $null = & $manager @paths @actor -Action StartProcessing
    $done = & $manager @paths @actor -Action Complete -ResultJson '{"fixture":true}' | ConvertFrom-Json
    $view = (Get-PrWorkflowStatus -Records @($done)).workflows[0]
    Assert-Case ($view.completion_owner -ceq 'Origin' -and $view.status -ceq 'AwaitingResult') 'retained source ownership requires a return'
    $resultId = 'wfcase-return'
    $returnLink = New-PrWorkflowReference -MessageId $resultId -DispatchId "dispatch-$resultId" -ParentRecord $done -WorkflowId $link.workflow_id
    Assert-Refusal 'wrong return task' 'WorkflowReturnMismatch' { Send-Case $resultId $returnLink $done -Result -WrongRoute }
    $result = Send-Case $resultId $returnLink $done -Result
    $snapshot = Get-CaseSnapshot
    $repeat = Send-Case $resultId $returnLink $done -Result
    Assert-Case ($result.state -ceq 'Queued' -and $repeat.payload_hash -ceq $result.payload_hash -and
        (Get-CaseSnapshot) -ceq $snapshot -and @(Get-ChildItem -LiteralPath $records -File).Count -eq 4) 'valid return and repeat create exactly one child'
    $returnActor = @{MessageId=$resultId; ActorProjectRoom='Origin'; ActorTaskId='fixture-Origin'}
    $null = & $manager @paths @returnActor -Action Accept
    $confirmed = & $manager @paths @returnActor -Action Complete | ConvertFrom-Json
    $closed = (Get-PrWorkflowStatus -Records @($confirmed,$done)).workflows[0]
    Assert-Case ($closed.status -ceq 'Completed' -and $closed.completion_owner -ceq 'Origin') 'source completed its return'
    $null = Send-Case $childId $child $done -Offline
    $blockedPath = Join-Path $paths.SpoolPath "$childId.json"
    $before = (Get-FileHash -LiteralPath $blockedPath).Hash
    $independentId = 'wfcase-unrelated'
    $null = Send-Case $independentId (New-CaseRoot $independentId) -Offline
    $partial = & $manager @paths -Action SyncSpool | ConvertFrom-Json
    Assert-Case ($partial.result -ceq 'Partial' -and $partial.deferred_workflow_refs.Count -eq 1 -and
        (Get-FileHash -LiteralPath $blockedPath).Hash -ceq $before -and $partial.count -eq 1 -and
        $partial.message_ids[0] -ceq $independentId -and !(Test-Path -LiteralPath (Join-Path $records "$childId.json"))) 'invalid offline child held separately from independent publication'
} finally {
    $resolved = (Resolve-Path -LiteralPath $scratch).Path
    if ($resolved -ine $scratch -or (Split-Path -Parent $resolved) -ine $tempRoot -or
        (Split-Path -Leaf $resolved) -cnotmatch '^byh-binding-[0-9a-f]{32}\z' -or
        ((Get-Item -LiteralPath $resolved).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected fixture path' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
