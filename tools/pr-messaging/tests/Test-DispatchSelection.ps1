# Offline fixtures. Only reviewed helper functions and the selection gate run.
$ErrorActionPreference = 'Stop'
$tools = Split-Path -Parent $PSScriptRoot
$release = Join-Path $tools 'release'
. "$tools\low-token\Common.ps1"
. "$release\RecipientReadiness.ps1"
. "$release\RecipientObserver.ps1"
. "$release\DispatchReadiness.ps1"
. "$release\MessageSelection.ps1"
# The builder shares the actual owner's key function. Never run the worker.
Import-Module "$tools\ProjectRoomDeferrals.psm1" -Scope Local
function Check($Condition, $Case) {
    if (!$Condition) { throw "Selection failed $Case" }
    Write-Output "PASS $Case"
}
function Fixture($Id,$Room,$Source) {
    $dest = [pscustomobject]@{machine=$env:COMPUTERNAME; project_room=$Room; task_id=[guid]::NewGuid().ToString()}
    [pscustomobject]@{message_id=$Id; dispatch_id="d-$Id"; destination=$dest; references=@([pscustomobject]@{outlook_message_id=$Source})
        payload=@{}; state='Queued'; attempts=@(); attempt_count=0}
}
$a = Fixture 'first' 'Fixture A' '1'
$b = Fixture 'next' 'Fixture A' '2'
$b.destination = $a.destination
$c = Fixture 'other' 'Fixture B' '3'
$late = Fixture 'duplicate' 'Fixture A' '1'
$late.destination = $a.destination
$rows = @($a,$b,$c)
$index = New-PrConflictIndex $rows
$testState = @{opens=0;observations=0;active=$null;unloaded=$null;left=355000}
$tick = @{opened=@{};deferred=@{}}
$clock = { $testState.left }
$hostFixture = @{
    session_id='fixture'
    pins=@(foreach ($item in @($a,$c)) {
        [pscustomobject]@{task_id=$item.destination.task_id; project_room=$item.destination.project_room; machine=$env:COMPUTERNAME
            workspace='C:\Fixture'; project_id=[guid]::NewGuid().ToString()}
    })
    verify_room={
        param($id,$budget,$session)
        $testState.observations++
        $match = $hostFixture.pins | Where-Object task_id -CEQ $id
        [pscustomobject]@{task_id=$id; project_room=$match.project_room; machine=$env:COMPUTERNAME; workspace=$match.workspace
            project_id=$match.project_id; archived=$false; session_id=$session; total_turns=0; completed_turns=0
            active_turns=[int]($testState.active -ceq $id); latest_turn_id=$null; history_complete=$true; history_sha256='a'*64}
    }
    exchange={
        param($req,$budget,$session)
        $answer = if ($req.method -ceq 'thread/read') {
            $id=$req.params.threadId
            $runtime=if($testState.unloaded -ceq $id){'notLoaded'}else{'idle'}
            [pscustomobject]@{thread=[pscustomobject]@{id=$id;cwd='C:\Fixture';status=[pscustomobject]@{type=$runtime}}}
        } elseif ($req.method -ceq 'thread/queue/list') { [pscustomobject]@{data=@();nextCursor=$null} }
        else { throw 'No other requests' }
        [pscustomobject]@{id=$req.id;session_id=$session;result=$answer}
    }
    open={
        param($target)
        $testState.opens++
        if ($target.task_id -cne $testState.unloaded) { throw 'Wrong room' }
        $testState.unloaded=$null
        $true
    }
}
function Review($Row,$Reason='Eligible') {
    Get-PrDispatchReadiness $Reason $Row $index $tick $hostFixture $clock
}
Check ((Review $a PersistentDestinationHold) -ceq 'PersistentDestinationHold' -and !$testState.observations) 'hold before any observation'
Check ((Get-PrDispatchReadiness Eligible $a $index $tick (Get-PrBoundDesktop) $clock) -ceq 'ObserverUnavailable') 'unbound review cannot claim'
$testState.active=$a.destination.task_id
Check ((Review $a) -cne 'Eligible') 'busy room waits'
$n=$testState.observations
Check ((Review $b) -cne 'Eligible' -and $testState.observations -eq $n) 'one busy check per room per pass'
$testState.unloaded=$c.destination.task_id
Check ((Review $c) -ceq 'Eligible' -and $testState.opens -eq 1) 'independent unloaded room activated once'
Check ((Get-PrDispatchReadiness Eligible $c $null @{} $hostFixture $clock -BeforeSubmission) -ceq 'Eligible') 'adapter rechecks without activation'
$testState.unloaded=$c.destination.task_id
Check ((Get-PrDispatchReadiness Eligible $c $null @{} $hostFixture $clock -BeforeSubmission) -cne 'Eligible' -and $testState.opens -eq 1) 'lost readiness after claim stays protected'
$testState.active=$null
$tick=@{opened=@{};deferred=@{}}
$testState.left=224999
Check ((Review $a) -ceq 'InsufficientBudget') 'reserve full claim and submission budget'
$testState.left=355000
$tick=@{opened=@{};deferred=@{}}
Check ((Review $a) -ceq 'Eligible') 'idle passes without launch'
$index=New-PrConflictIndex ($rows + $late)
Check ((Get-PrConflictReason $a $index) -ceq 'DuplicateRisk' -and (Review $late) -ceq 'DuplicateRisk' -and (Review $b) -ceq 'Eligible') 'late conflict protects both copies and allows independent item'
$b | Add-Member parent_message_id 'absent'
Check ((Review $b) -ceq 'Dependency') 'unknown parent is a local exception'
$b.parent_message_id=$null
$b.attempts=@(@{attempt_id='maybe';outcome='DeliveryAmbiguous';completed_at_utc='2026-01-01T00:00:00Z'})
$b.attempt_count=1
Check ((Review $b) -ceq 'UncertainAttempt') 'never automatically repeat uncertain submission'
$bad = $false
try { $null=New-PrConflictIndex ($rows + $b) } catch { $bad=$_.Exception.Message -ceq 'UntrustedInventoryIdentity' }
Check $bad 'conflicting record identity blocks unsafe selection'
