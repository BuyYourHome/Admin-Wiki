# Offline fixtures only. Never use the default opener or connect to Desktop.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot '..\release\DesktopProject.ps1')
. (Join-Path $PSScriptRoot '..\release\RecipientReadiness.ps1')
$destination = [pscustomobject]@{
    machine=$env:COMPUTERNAME; task_id='11111111-1111-4111-8111-111111111111'
    project_room='Test Room'; project_id='22222222-2222-4222-8222-222222222222'; workspace='C:\Fixture'
}
function Snapshot([string]$Runtime='idle') {
    [pscustomobject]@{
        machine=$destination.machine; task_id=$destination.task_id
        project_room=$destination.project_room; project_id=$destination.project_id; workspace=$destination.workspace
        runtime=$Runtime; archived=$false; active_turns=0; total_turns=4; completed_turns=3
        latest_turn_id='33333333-3333-4333-8333-333333333333'; history_sha256='a'*64
        pending_count=0; pending_complete=$true
    }
}
function Assert-Readiness {
    param([object[]]$Samples, [string]$Expected, [int]$Opens = 0, [hashtable]$Options = @{})
    $fixture = @{samples=$Samples; reads=0; opens=0; delay=0; budget=300000; timeouts=@()}
    $params = @{
        Destination=$destination
        Opened=@{}
        RemainingMilliseconds={ $fixture.budget }
        ReserveMilliseconds=225000
        PollMilliseconds=1000
        ActivationTimeoutMilliseconds=3000
        Delay={param($ms) $fixture.delay += $ms}
        Observe={
            param($target,$timeout)
            $fixture.timeouts += $timeout
            if ($target.task_id -cne $destination.task_id) { throw 'Wrong subject' }
            $sample = $fixture.samples[$fixture.reads]
            $fixture.reads++
            $sample
        }
        Open={
            param($target)
            $fixture.opens++
            if ($target.task_id -cne $destination.task_id) { throw 'Wrong activation target' }
            $true
        }
    }
    foreach ($key in $Options.Keys) { $params[$key] = $Options[$key] }
    if (!$params.Open) { throw 'A mock opener is required' }
    $answer = Invoke-PrRecipientReadiness @params
    $expectedStatus = if ($Expected -ceq 'VerifiedIdle') { 'Ready' } else { 'Deferred' }
    if ($answer -is [array] -or $answer.reason -cne $Expected -or $answer.status -cne $expectedStatus -or
        $answer.opened -ne ($Opens -gt 0) -or $fixture.opens -ne $Opens -or $fixture.reads -ne $Samples.Count) {
        throw "Expected $Expected opens=$Opens reads=$($Samples.Count). Observed $($answer | ConvertTo-Json -Compress) opens=$($fixture.opens) reads=$($fixture.reads)"
    }
    if ($Opens -and !$params.Opened[$destination.task_id]) { throw 'Missing one-use protection' }
    if ($answer.status -ceq 'Ready' -and $params.ContainsKey('SessionId')) {
        if ($answer.proof -cnotmatch '^[0-9a-f]{64}\z' -or
            ($answer | ConvertTo-Json -Compress).Contains($params.SessionId)) { throw 'Unsafe or missing proof' }
        $script:lastProof = $answer.proof
    } elseif ($null -ne $answer.proof) { throw 'Unexpected proof' }
    foreach ($timeout in $fixture.timeouts) {
        if ($timeout -le 0 -or $timeout -gt 5000) { throw 'Unsafe observer budget' }
    }
    $script:passed++
}
$passed = 0
Assert-Readiness @((Snapshot),(Snapshot)) 'VerifiedIdle'
Assert-Readiness @() 'ObserverUnavailable' 0 @{SessionId=' '}
Assert-Readiness @((Snapshot 'notLoaded')) 'ActivationRequired' 0 @{SessionId='private-session'; NoActivation=$true}
Assert-Readiness @((Snapshot),(Snapshot)) 'VerifiedIdle' 0 @{SessionId='private-session'}
$firstProof = $lastProof
Assert-Readiness @((Snapshot 'notLoaded'),(Snapshot),(Snapshot)) 'VerifiedIdle' 1 @{SessionId='private-session'}
if ($lastProof -cne $firstProof) { throw 'Idle history changed on activation' }
Assert-Readiness @((Snapshot),(Snapshot)) 'VerifiedIdle' 0 @{SessionId='new-session'}
if ($lastProof -ceq $firstProof) { throw 'Changed session retained proof' }
$different = Snapshot
$different.latest_turn_id='44444444-4444-4444-8444-444444444444'
Assert-Readiness @($different,$different) 'VerifiedIdle' 0 @{SessionId='private-session'}
if ($lastProof -ceq $firstProof) { throw 'Changed turn retained proof' }
Assert-Readiness @((Snapshot 'notLoaded'),$different) 'HistoryChanged' 1 @{SessionId='private-session'}
Assert-Readiness @((Snapshot 'notLoaded'),(Snapshot 'notLoaded'),(Snapshot),(Snapshot)) 'VerifiedIdle' 1
Assert-Readiness @((Snapshot),(Snapshot 'active')) 'Busy'
$partial=Snapshot 'active'
$partial.active_turns=$null
$partial.pending_count=$null
Assert-Readiness @($partial) 'Busy'
foreach ($runtime in 'idle','notLoaded') {
    $partial.runtime=$runtime
    Assert-Readiness @($partial) 'IncompleteObservation'
}
Assert-Readiness @((Snapshot),(Snapshot 'notLoaded')) 'RuntimeChanged'
Assert-Readiness @((Snapshot 'unknown')) 'UnknownRuntime'
Assert-Readiness @((Snapshot 'notLoaded'),(Snapshot 'active')) 'Busy' 1
Assert-Readiness @((Snapshot 'notLoaded'),(Snapshot 'notLoaded'),(Snapshot 'notLoaded'),(Snapshot 'notLoaded')) 'ActivationTimeout' 1
Assert-Readiness @() 'ObserverUnavailable' 0 @{Observe=$null}
Assert-Readiness @() 'ObservationUnavailable' 0 @{Observe={throw 'private failure'}}
Assert-Readiness @() 'ObservationUnavailable' 0 @{Observe={Snapshot; Snapshot}}
Assert-Readiness @() 'BudgetUnknown' 0 @{RemainingMilliseconds={throw 'No time source'}}
Assert-Readiness @() 'InsufficientBudget' 0 @{RemainingMilliseconds={'300000'}}
Assert-Readiness @() 'InsufficientBudget' 0 @{RemainingMilliseconds={[double]::NaN}}
Assert-Readiness @() 'InsufficientBudget' 0 @{RemainingMilliseconds={[double]::PositiveInfinity}}
Assert-Readiness @((Snapshot 'notLoaded')) 'InsufficientBudget' 0 @{RemainingMilliseconds={226000}}
Assert-Readiness @((Snapshot 'notLoaded')) 'InsufficientBudget' 1 @{Open={$fixture.opens++; $fixture.budget=100; $true}}
Assert-Readiness @((Snapshot 'notLoaded')) 'ActivationUnconfirmed' 1 @{Open={$fixture.opens++; 'true'}}
Assert-Readiness @((Snapshot 'notLoaded')) 'ActivationSessionNotLocked' 1 @{Open={$fixture.opens++; throw 'ActivationSessionNotLocked'}}
$once = @{}
Assert-Readiness @((Snapshot 'notLoaded')) 'ActivationUnconfirmed' 1 @{Opened=$once; Open={$fixture.opens++; throw 'private launch error'}}
Assert-Readiness @() 'ActivationAlreadyAttempted' 0 @{Opened=$once}
$bad = $destination.PSObject.Copy()
$bad.machine = 'OTHER-HOST'
Assert-Readiness @() 'InvalidDestination' 0 @{Destination=$bad}
$bad.machine = $destination.machine
$bad.task_id += '?prompt=test'
Assert-Readiness @() 'InvalidDestination' 0 @{Destination=$bad}
foreach ($field in 'task_id','machine','workspace','project_id','project_room') {
    $s = Snapshot 'notLoaded'
    $s.$field += '-different'
    Assert-Readiness @($s) 'IdentityMismatch'
}
foreach ($field in 'latest_turn_id','total_turns','completed_turns','history_sha256') {
    $s = Snapshot
    $s.$field = switch ($field) {
        'latest_turn_id' { '44444444-4444-4444-8444-444444444444' }
        'total_turns' { 5 }
        'completed_turns' { 4 }
        'history_sha256' { 'b'*64 }
    }
    Assert-Readiness @((Snapshot 'notLoaded'),$s) 'HistoryChanged' 1
}
$s = Snapshot 'notLoaded'
$s.archived = $true
Assert-Readiness @($s) 'ArchivedOrUnknown'
$s = Snapshot 'notLoaded'
$s.active_turns = 1
Assert-Readiness @($s) 'Busy'
$s = Snapshot 'notLoaded'
$s.pending_count = 1
Assert-Readiness @($s) 'PendingOrUnknown'
$s = Snapshot
$s.pending_complete = $false
Assert-Readiness @((Snapshot),$s) 'PendingOrUnknown'
$s = Snapshot
$s.pending_count = '0'
Assert-Readiness @($s) 'IncompleteObservation'
$s = Snapshot
$s.history_sha256 = $null
Assert-Readiness @($s) 'InvalidHistory'
$s = Snapshot
$s.completed_turns = $s.total_turns = 0
$s.latest_turn_id = $null
Assert-Readiness @($s,$s) 'VerifiedIdle'
$s.PSObject.Properties.Remove('latest_turn_id')
Assert-Readiness @($s) 'InvalidHistory'
"PASS $passed offline recipient readiness cases"
