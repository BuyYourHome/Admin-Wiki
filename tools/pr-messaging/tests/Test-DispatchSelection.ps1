# Offline fixtures. Only reviewed helper functions and the selection gate run.
$ErrorActionPreference = 'Stop'
$tools = Split-Path -Parent $PSScriptRoot
$release = Join-Path $tools 'release'
. "$tools\low-token\Common.ps1"
. "$release\DesktopProject.ps1"
. "$release\RecipientReadiness.ps1"
. "$release\RecipientObserver.ps1"
. "$release\DispatchReadiness.ps1"
. "$release\MessageSelection.ps1"
. "$release\LocalSnapshot.ps1"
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
$testState = @{opens=0;observations=0;active=$null;unloaded=$null;left=355000;history='a'*64;maxTimeout=0}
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
        $testState.maxTimeout = [math]::Max($testState.maxTimeout,$budget)
        $match = $hostFixture.pins | Where-Object task_id -CEQ $id
        [pscustomobject]@{task_id=$id; project_room=$match.project_room; machine=$env:COMPUTERNAME; workspace=$match.workspace
            project_id=$match.project_id; archived=$false; session_id=$session; total_turns=0; completed_turns=0
            active_turns=[int]($testState.active -ceq $id); latest_turn_id=$null; history_complete=$true; history_sha256=$testState.history}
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
function Recheck($Row,$Expected) {
    Get-PrDispatchReadiness Eligible $Row $null @{} $hostFixture $clock -BeforeSubmission -ExpectedProof $Expected
}
Check ((Review $a PersistentDestinationHold) -ceq 'PersistentDestinationHold' -and !$testState.observations) 'hold before any observation'
Check ((Get-PrDispatchReadiness Eligible $a $index $tick (Get-PrBoundDesktop) $clock) -ceq 'ObserverUnavailable') 'unbound review cannot claim'
$testState.active=$a.destination.task_id
Check ((Review $a) -cne 'Eligible') 'busy room waits'
$n=$testState.observations
Check ((Review $b) -cne 'Eligible' -and $testState.observations -eq $n) 'one busy check per room per pass'
$testState.unloaded=$c.destination.task_id
Check ((Review $c) -ceq 'Eligible' -and $testState.opens -eq 1) 'independent unloaded room activated once'
$bound = $tick.proofs[$c.destination.task_id]
Check ($tick.proofs.Count -eq 1 -and $bound -cmatch '^[0-9a-f]{64}\z') 'only verified room has a compact proof'
$n=$testState.observations
Check ((Get-PrDispatchReadiness Eligible $c $null @{} $hostFixture $clock -BeforeSubmission) -ceq 'MissingReadinessProof') 'missing proof stops submission'
Check ((Recheck $c ($bound+"x")) -ceq 'MissingReadinessProof' -and $testState.observations -eq $n) 'malformed proof stops before observation'
Check ((Recheck $c $bound) -ceq 'Eligible') 'adapter rechecks without activation'
$hostFixture.session_id='new-session'
Check ((Recheck $c $bound) -ceq 'ReadinessProofChanged') 'desktop restart invalidates an otherwise idle proof'
$hostFixture.session_id='fixture'
$testState.history='b'*64
Check ((Recheck $c $bound) -ceq 'ReadinessProofChanged') 'intervening turn history change stops submission'
$testState.history='a'*64
$oldProject=$hostFixture.pins[1].project_id
$hostFixture.pins[1].project_id=[guid]::NewGuid().ToString()
Check ((Recheck $c $bound) -ceq 'ReadinessProofChanged') 'repinned project stops submission'
$hostFixture.pins[1].project_id=$oldProject
$testState.left=17000
$testState.maxTimeout=0
Check ((Recheck $c $bound) -ceq 'Eligible' -and $testState.maxTimeout -le 2000 -and $testState.maxTimeout -gt 0) 'observations never spend the adapter reserve'
$testState.left=15000
$n=$testState.observations
Check ((Recheck $c $bound) -ceq 'InsufficientBudget' -and $testState.observations -eq $n) 'full adapter reserve required before any observation'
$testState.left=355000
$testState.unloaded=$c.destination.task_id
Check ((Recheck $c $bound) -ceq 'ActivationRequired' -and $testState.opens -eq 1) 'lost readiness after claim stays protected'
$testState.active=$null
$tick=@{opened=@{};deferred=@{}}
$testState.left=224999
Check ((Review $a) -ceq 'InsufficientBudget') 'reserve full claim and submission budget'
$testState.left=355000
$tick=@{opened=@{};deferred=@{}}
Check ((Review $a) -ceq 'Eligible') 'idle passes without launch'
Check ((Recheck $a $bound) -ceq 'ReadinessProofChanged') 'another destination proof never substitutes'
$index=New-PrConflictIndex ($rows + $late)
Check ((Get-PrConflictReason $a $index) -ceq 'DuplicateRisk' -and (Review $late) -ceq 'DuplicateRisk' -and
    !$tick.proofs.ContainsKey($a.destination.task_id) -and (Review $b) -ceq 'Eligible') 'late conflict invalidates proof and allows independent item'
$b | Add-Member parent_message_id 'absent'
Check ((Review $b) -ceq 'Dependency') 'unknown parent is a local exception'
$parent=Fixture 'remote-parent' 'Origin' 'remote-source'
$parent.destination.machine='REMOTE'
$parent.state='Completed'
$parent|Add-Member authoritative $true
$parent|Add-Member message_type 'request'
$parent|Add-Member source $b.destination
$parent|Add-Member authorization ([pscustomobject]@{instruction='fixture only'})
$parent|Add-Member payload_hash (Get-LtPayloadHash $parent)
$parent|Add-Member receipt ([pscustomobject]@{machine='REMOTE';task_id=$parent.destination.task_id;project_room='Origin'
    message_id=$parent.message_id;dispatch_id=$parent.dispatch_id;payload_hash=$parent.payload_hash;accepted_at_utc='2026-01-01T00:00:00Z'})
$parent|Add-Member result ([pscustomobject]@{machine='REMOTE';state='Completed';completed_at_utc='2026-01-01T00:01:00Z'})
$foreign=Fixture 'irrelevant' 'Another' 'unrelated'
$foreign.destination.machine='REMOTE'
$b.parent_message_id=$parent.message_id
$snap=@(Select-PrLocalSnapshot -Items ($rows+$parent+$foreign) -Machine $env:COMPUTERNAME)
$index=New-PrConflictIndex $snap
Check ($snap.Count -eq 4 -and !$index.byId.ContainsKey($foreign.message_id) -and
    (Get-PrConflictReason $b $index) -ceq 'Eligible') 'include only the verified cross-machine parent'
$parent.authoritative=$false
Check ((Get-PrConflictReason $b $index) -ceq 'Dependency') 'parent must be authoritative'
$parent.authoritative=$true
$parent.payload.synthetic_test=$true
Check ((Get-PrConflictReason $b $index) -ceq 'Dependency') 'altered parent cannot authorize dependent message'
$parent.attempts=@([pscustomobject]@{attempt_id='lt-cdab66b6081b4884a3d69a3598b00b6d'})
$parent.message_type='status'
$parent.attempt_count=1
Check (!(Test-PrPrivateHistory $parent)) 'an attempt ID alone cannot exempt a record from review'
$b.parent_message_id=$null
$b.attempts=@(@{attempt_id='maybe';outcome='DeliveryAmbiguous';completed_at_utc='2026-01-01T00:00:00Z'})
$b.attempt_count=1
Check ((Review $b) -ceq 'UncertainAttempt') 'never automatically repeat uncertain submission'
$bad = $false
try { $null=New-PrConflictIndex ($rows + $b) } catch { $bad=$_.Exception.Message -ceq 'UntrustedInventoryIdentity' }
Check $bad 'conflicting record identity blocks unsafe selection'
