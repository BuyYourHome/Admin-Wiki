# Exercise the owner under the manager's lock and writer in a disposable
# directory. Substitute machine evidence only in this test's private scope.
$ErrorActionPreference = 'Stop'
$tools = Split-Path -Parent $PSScriptRoot
$manager = "$tools\Manage-ProjectRoomMessage.ps1"
$ast = [Management.Automation.Language.Parser]::ParseFile($manager,[ref]$null,[ref]$null)
foreach ($node in $ast.EndBlock.Statements) {
    if ($node -is [Management.Automation.Language.FunctionDefinitionAst]) {
        . ([scriptblock]::Create($node.Extent.Text))
    }
}
$publish = (Get-Command Write-JsonAtomic).ScriptBlock
. "$tools\release\NotifiedAcceptance.ps1"
function Assert-Refusal([scriptblock]$Call,$Reason) {
    try { $null = & $Call } catch {
        if ($_.Exception.Message -notmatch $Reason) { throw }
        "PASS refusal $Reason"
        return
    }
    throw "Expected refusal $Reason"
}
function Assert-Case($Ok,$Name) {
    if (!$Ok) { throw "Failed $Name" }
    "PASS $Name"
}
$parent = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
$fixture = Join-Path $parent ('byh-notice-'+[guid]::NewGuid().ToString('N'))
$QueuePath = $fixture
Assert-Refusal { Invoke-PrNotifiedPickup } 'canonical queue'
function Assert-PrNotificationHost {
    if ($QueuePath -cne $fixture -or (Split-Path -Parent $QueuePath) -cne $parent -or
        (Split-Path -Leaf $QueuePath) -cnotmatch '^byh-notice-[a-f0-9]{32}$') { throw 'Not a fixture' }
}
function Read-PrNotificationOwner { $stats.owner }
function Get-PrNotifiedEvidence($MessageId,$AttemptId,[switch]$RetainLock) {
    $inputs = $options.Clone()
    $inputs.Remove('Records')
    $lock = if ($RetainLock) { [IO.MemoryStream]::new() }
    $stats.lock = $lock
    [pscustomobject]@{ Inputs=$inputs; UnresolvedMessageIds=@($MessageId); Lock=$lock; Digest=$stats.digest }
}
function Assert-PrNotifiedEvidenceCurrent($Local) {
    if (!$Local.Lock.CanRead -or $stats.stale) { throw 'Changed evidence' }
    try {
        $file=[IO.File]::Open((Join-Path $fixture '.queue.lock'),'Open','Read','None')
        $file.Dispose()
        throw 'Queue lock was not retained'
    } catch [IO.IOException] { $stats.locked++ }
    if ($stats.arrival) {
        & $publish (Get-RecordPath $fixture $stats.arrival.message_id) $stats.arrival
        $stats.arrival=$null
    }
}
function Write-JsonAtomic($Path,$Value) {
    if ($Path -cne $recordPath -or !$stats.lock.CanRead) { throw 'Unexpected write' }
    $stats.writes++
    & $publish $Path $Value
    if ($stats.interrupted) { throw 'Readback unavailable' }
}
function Test-Receipt([switch]$Reverse,[switch]$Interrupt) {
    . "$PSScriptRoot\NotifiedPickupFixture.ps1" -ToEmailMonitor:$Reverse
    . "$tools\release\MessageSelection.ps1"
    # Follow the same immutable request from selection through locked claim
    # review. Only the transport transition itself is represented by the fixture.
    $candidate=$r.PSObject.Copy()
    $candidate.state='Queued'
    $candidate.attempt_count=0
    $candidate.attempts=@()
    $candidate.events=@($r.events[0])
    $cfg|Add-Member destinations @($from,$dest)
    $cfg|Add-Member hold_register_sha256 (Get-LtSha256 '{"schema_version":1,"holds":[]}')
    $client=[pscustomobject]@{machine='OFFICEASSIST';registrations=$cfg.destinations}
    $manifests=@(foreach($room in $cfg.destinations) {
        [pscustomobject]@{project_room=$room.project_room;task_id=$room.task_id;execution_machine='OFFICEASSIST'
            dispatchable=$true;messaging_readiness=[pscustomobject]@{status='ready'};accepted_message_types=@('request')}
    })
    $before=$journal.PSObject.Copy()
    $before.entries=@()
    $inputs=@{Records=@($candidate);Journal=$before;Holds=@();Markers=@();ConfigHash=$digest}
    $index=New-PrWorkerPickupIndex @inputs
    Assert-Case ((Test-LtRecord $candidate $client $manifests 'OFFICEASSIST' 'Live' $null @($candidate)) -ceq 'Eligible' -and
        (Get-PrWorkerPickupReason $candidate $index $cfg $client $manifests) -ceq 'Eligible') 'eligible before Desktop observation'
    $planned=$entry.PSObject.Copy()
    $planned.phase='planned'
    foreach($field in 'submission_started_at_utc','submission_completed_at_utc','submission_evidence','outcome') { $planned.$field=$null }
    $before.entries=@($planned)
    $index=New-PrWorkerPickupIndex @inputs -PlannedAttemptId $attempt
    Assert-Case ((Get-PrWorkerPickupReason $candidate $index $cfg $client $manifests) -ceq 'Eligible') 'same identity under claim review'
    $stats=@{writes=0;locked=0;owner='fixture-owner';digest='d'*64;interrupted=[bool]$Interrupt}
    $ActorProjectRoom=$r.destination.project_room
    $ActorTaskId=$r.destination.task_id
    $env:CODEX_THREAD_ID=$ActorTaskId
    $MessageId=$id
    $DispatchId=$r.dispatch_id
    $ExpectedHash=$r.payload_hash
    $AttemptId=$attempt
    $BlockingMessageId=@()
    $recordPath=Get-RecordPath $QueuePath $id
    & $publish $recordPath $r
    $recordHash=(Get-FileHash -LiteralPath $recordPath).Hash
    $Action='ReviewNotifiedPickup'
    $plan=Invoke-PrNotifiedPickup
    Assert-Case ($plan.status -ceq 'SubmissionConfirmed' -and !$plan.approved -and !$stats.writes) "review only for $ActorProjectRoom"
    $ExpectedVersion=$plan.record_version
    $ExpectedRecordVersion=$plan.parent_version
    $ExpectedConfigHash=$plan.evidence
    $Action='AcceptNotifiedPickup'
    $EvidenceReviewed=$false
    Assert-Refusal { Invoke-PrNotifiedPickup } 'unreviewed'
    $EvidenceReviewed=$true
    $stats.owner='changed'
    Assert-Refusal { Invoke-PrNotifiedPickup } 'Stale'
    $stats.owner='fixture-owner'
    $stats.stale=$true
    Assert-Refusal { Invoke-PrNotifiedPickup } 'Changed evidence'
    $stats.stale=$false
    $wrongTask=$rooms[$r.source.project_room]
    Assert-Refusal { $env:CODEX_THREAD_ID=$wrongTask; Invoke-PrNotifiedPickup } 'registered owner'
    $env:CODEX_THREAD_ID=$ActorTaskId
    Assert-Refusal { $ExpectedHash='a'*64; Invoke-PrNotifiedPickup } 'route changed'
    Assert-Refusal { $ExpectedVersion='e'*64; Invoke-PrNotifiedPickup } 'Stale'
    Assert-Refusal { $ExpectedRecordVersion='e'*64; Invoke-PrNotifiedPickup } 'Stale'
    Assert-Refusal { $BlockingMessageId=@('changed'); Invoke-PrNotifiedPickup } 'Stale'
    Assert-Case (!$stats.writes -and !$stats.lock.CanRead -and $recordHash -ceq (Get-FileHash -LiteralPath $recordPath).Hash) 'failed checks leave record unchanged and lock disposed'
    if ($Interrupt) {
        Assert-Refusal { Invoke-PrNotifiedPickup } 'Uncertain notification receipt'
    } else {
        # Add an independent message to the fixture just as the lock is taken.
        $arrival=$candidate | ConvertTo-Json -Depth 10 | ConvertFrom-Json
        $arrival.message_id=$arrival.dispatch_id='arrival-other'
        $arrival.payload.outlook_message_id=$arrival.references[0].outlook_message_id='other-mail'
        $arrival.payload_hash=Get-LtPayloadHash $arrival
        $stats.arrival=$arrival
        $accepted=Invoke-PrNotifiedPickup
        $untouched=Read-Record (Get-RecordPath $fixture $arrival.message_id)
        Assert-Case ($untouched.state -ceq 'Queued' -and !$untouched.receipt -and $accepted.receipt.message_id -ceq $id) 'unrelated arrival leaves original choice intact'
        Assert-Case ($accepted.state -ceq 'Accepted' -and !$accepted.business_action_performed) 'receipt verified before work'
    }
    $saved=Read-Record $recordPath
    Assert-Case ($stats.writes -eq 1 -and $stats.locked -eq 1 -and !$stats.lock.CanRead -and
        $saved.state -ceq 'Accepted' -and !$saved.result -and $saved.attempt_count -eq 1 -and
        $saved.attempts[0].outcome -ceq 'Delivered' -and $saved.attempts[0].attempt_id -ceq $attempt -and
        $saved.events.Count -eq 3 -and $saved.receipt.payload_hash -ceq $ExpectedHash -and
        (Test-LtAcceptedNotification $saved)) 'one write binds receipt and delivered attempt'
    $Action='ReviewNotifiedPickup'
    Assert-Case ((Invoke-PrNotifiedPickup).status -ceq 'AlreadyReceived' -and $stats.writes -eq 1) 'read-only reconciliation of late signal'
    # Simulate a simultaneous turn reaching the lock after this receipt.
    $Action='AcceptNotifiedPickup'
    $local=Get-PrNotifiedEvidence $MessageId $AttemptId -RetainLock
    try {
        $late=Invoke-WithQueueLock { Confirm-PrNotifiedPickup $local $plan @{} $stats.owner }
        Assert-Case ($late.status -ceq 'AlreadyReceived' -and $stats.writes -eq 1) 'late claimant returns existing status only'
    } finally { $local.Lock.Dispose() }
    if (!$Interrupt) {
        Assert-PrNotificationHost
        $ownerArgs=@{QueuePath=$fixture;MessageId=$id;ActorProjectRoom=$ActorProjectRoom;ActorTaskId=$ActorTaskId}
        $processing=& $manager @ownerArgs -Action StartProcessing | ConvertFrom-Json
        $done=& $manager @ownerArgs -Action Complete -ResultJson '{"business_action_performed":false}' | ConvertFrom-Json
        $Action='ReviewNotifiedPickup'
        Assert-Case ($processing.state -ceq 'Processing' -and (Test-LtCompleted $done) -and
            !(Test-LtDestinationOutstanding $done) -and !$done.result.data.business_action_performed -and
            (Invoke-PrNotifiedPickup).status -ceq 'AlreadyReceived' -and $stats.writes -eq 1) 'normal owner completion releases the slot without another receipt'
    }
}
$oldMachine=$env:COMPUTERNAME
$oldThread=$env:CODEX_THREAD_ID
try {
    $env:COMPUTERNAME='OFFICEASSIST'
    [void][IO.Directory]::CreateDirectory((Join-Path $QueuePath 'records'))
    Test-Receipt
    Test-Receipt -Reverse -Interrupt
} finally {
    $env:COMPUTERNAME=$oldMachine
    $env:CODEX_THREAD_ID=$oldThread
    if (Test-Path -LiteralPath $fixture) {
        Assert-PrNotificationHost
        if ((Resolve-Path -LiteralPath $fixture).Path -ceq $fixture) {
            Remove-Item -LiteralPath $fixture -Recurse -Force
        }
    }
}
