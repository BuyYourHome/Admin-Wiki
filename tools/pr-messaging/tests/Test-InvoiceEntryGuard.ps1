# Local synthetic transitions only. No host calls, scheduler or shared records.
$ErrorActionPreference='Stop'
. "$PSScriptRoot\..\release\InvoiceEntryGuard.ps1"
$tempRoot = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
$dir = Join-Path $tempRoot "byh-guard-$([guid]::NewGuid().ToString('N'))"
$script:clock = [DateTimeOffset]'2026-12-24T12:42:00Z'
function Get-IeUtcNow { $script:clock }
function Assert-IeCase($Test,[string]$Name) {
    if (!$Test) { throw "Failed $Name" }
}
function Assert-IeReject([scriptblock]$TryIt,[string]$Pattern) {
    try { $null = & $TryIt } catch {
        if ($_.Exception.Message -match $Pattern) { return }
        throw
    }
    throw "Expected rejection $Pattern"
}
function Start-IeFixture($Due,$Keys) {
    Invoke-IeGuard $dir -Action Enter -Mode Scheduled -SlotUtc $Due -Invoked $script:clock -WorkKeys $Keys
}
function Start-IeDirectFixture($Keys) {
    Invoke-IeGuard $dir -Action Enter -Mode Direct -WorkKeys $Keys
}
$a = @('dispatch/request-a','invoice/Sample/123','mail/source-a')
$b = @('invoice/Sample/456')
$evidence = 'E'*64
$null = New-Item -ItemType Directory -Path $dir
try {
    Initialize-IeGuard $dir
    Assert-IeReject { Initialize-IeGuard $dir } 'empty'
    foreach ($bad in '','2026-12-24T12:45:00Z','2026-12-24T12:30:00Z','2026-12-24T12:40:00Z','2026-02-31T12:45:00Z') {
        Assert-IeCase ((Start-IeFixture $bad $a).status -ceq 'SkipSlot') "reject $bad"
    }
    $slot = '2026-12-24T12:45:00Z'
    $script:clock = [DateTimeOffset]$slot
    Assert-IeCase ((Invoke-IeGuard $dir -Action Enter -Mode Scheduled -SlotUtc $slot -WorkKeys $a).status -ceq 'SkipSlot') 'no admission without invocation time'
    $s = Start-IeFixture $slot $a
    Assert-IeCase ($s.status -ceq 'Acquired') 'first scheduled review'
    Assert-IeCase ((Start-IeDirectFixture $b).status -ceq 'Busy') 'no preemption'
    Assert-IeCase ((Invoke-IeGuard $dir Begin -Token $s.token -WorkKeys $a).status -ceq 'Yielded') 'direct priority before effects'
    Assert-IeCase ((Start-IeFixture $slot $a).status -ceq 'SkipSlot') 'consumed slot'
    $direct = Start-IeDirectFixture $a
    Assert-IeReject { Invoke-IeGuard $dir Begin -Token $s.token -WorkKeys $a } 'Wrong owner'
    Assert-IeReject { Invoke-IeGuard $dir Begin -Token $direct.token -WorkKeys $b } 'Different work'
    Assert-IeCase ((Invoke-IeGuard $dir Begin -Token $direct.token -WorkKeys $a).status -ceq 'Started') 'direct begins'
    Assert-IeReject { Invoke-IeGuard $dir Begin -Token $direct.token -WorkKeys $a } 'already started'
    Assert-IeReject { Invoke-IeGuard $dir Checkpoint -Token $direct.token } 'checkpoint evidence'
    $slot = '2026-12-24T13:00:00Z'
    $script:clock = [DateTimeOffset]$slot
    Assert-IeCase ((Start-IeFixture $slot $b).status -ceq 'Busy') 'busy check skipped'
    Assert-IeCase ((Invoke-IeGuard $dir Checkpoint -Token $direct.token -Evidence $evidence).status -ceq 'Released') 'checkpoint'
    Assert-IeCase ((Start-IeFixture $slot $b).status -ceq 'SkipSlot') 'no catch-up after release'
    'PASS direct priority, non-preemption, stale ownership, no duplicate start or catch-up.'

    $slot = '2026-12-24T13:15:00Z'
    $script:clock = [DateTimeOffset]$slot
    $s = Start-IeFixture $slot $a
    $script:clock = $script:clock.AddMinutes(5)
    Assert-IeCase ((Invoke-IeGuard $dir Begin -Token $s.token -WorkKeys $a).status -ceq 'Started') 'admitted review survives the five-minute cutoff'
    Assert-IeReject { Invoke-IeGuard $dir Next -Token $s.token -Evidence $evidence -WorkKeys @('mail/source-a') } 'independent'
    $next = Invoke-IeGuard $dir Next -Token $s.token -Evidence $evidence -WorkKeys $b
    Assert-IeCase ($next.status -ceq 'Acquired' -and $next.token -cne $s.token) 'independent continuation'
    Assert-IeReject { Invoke-IeGuard $dir Checkpoint -Token $s.token -Evidence $evidence } 'Wrong owner'
    $null = Invoke-IeGuard $dir Begin -Token $next.token -WorkKeys $b
    Assert-IeCase ((Start-IeDirectFixture $a).status -ceq 'Busy') 'direct waits until checkpoint'
    $inspect = Invoke-IeGuard $dir Inspect
    Assert-IeCase ($inspect.phase -ceq 'InFlight' -and $inspect.yield_requested) 'protected in progress'
    Assert-IeCase ((Invoke-IeGuard $dir Next -Token $next.token -Evidence $evidence -WorkKeys $a).status -ceq 'Released') 'yield after effect'
    'PASS one at a time, rotate token on continuation and yield to direct work at checkpoint.'

    $s = Start-IeDirectFixture $a
    $null = Invoke-IeGuard $dir Begin -Token $s.token -WorkKeys $a
    $script:clock = $script:clock.AddDays(5)
    Assert-IeCase ((Start-IeDirectFixture $b).status -ceq 'Busy') 'never steal on timeout'
    Assert-IeReject { Invoke-IeGuard $dir Isolate -Reference $s.reference -Evidence $evidence } 'Wrong owner'
    Assert-IeReject { Invoke-IeGuard $dir Isolate -StoppedVerified -Reference 'wrong' -Evidence $evidence } 'interrupted owner'
    $held = Invoke-IeGuard $dir Isolate -StoppedVerified -Reference $s.reference -Evidence $evidence
    Assert-IeCase ($held.status -ceq 'Isolated') 'interrupted work isolated'
    foreach ($k in 'INVOICE/sample/123','mail/source-a','dispatch/request-a') {
        Assert-IeCase ((Start-IeDirectFixture @('dispatch/new-id',$k)).status -ceq 'Protected') 'cross-route alias blocked'
    }
    $other = Start-IeDirectFixture $b
    Assert-IeCase ($other.status -ceq 'Acquired') 'unrelated work allowed'
    $second = Invoke-IeGuard $dir Isolate -Token $other.token -Evidence $evidence
    Assert-IeReject { Invoke-IeGuard $dir Resolve -Reference $held.reference -Evidence $evidence } 'reconciliation'
    $null = Invoke-IeGuard $dir Resolve -Reference $held.reference -Evidence ('F'*64)
    Assert-IeCase ((Start-IeDirectFixture $b).status -ceq 'Protected') 'other hold intact'
    Assert-IeCase ((Invoke-IeGuard $dir Inspect).protected.Count -eq 1) 'single record resolved'
    Assert-IeCase ([IO.File]::ReadAllText("$dir\owner.state") -notmatch "source-a|sample|$($s.token)") 'sensitive data excluded'
    'PASS interrupted work, dependency isolation by shared keys, exact reconciliation and privacy.'

    $slot = '2026-12-29T13:30:00Z'
    $script:clock = [DateTimeOffset]$slot
    Assert-IeCase ((Start-IeFixture $slot $b).status -ceq 'Protected') 'scheduled alias blocked'
    Assert-IeCase ((Start-IeFixture $slot $a).status -ceq 'SkipSlot') 'no repeated protected check'
    $slot = '2026-12-29T13:45:00Z'
    $script:clock = [DateTimeOffset]$slot
    $s = Start-IeFixture $slot $a
    $script:clock = $script:clock.AddMinutes(15)
    Assert-IeCase ((Invoke-IeGuard $dir Begin -Token $s.token -WorkKeys $a).status -ceq 'Yielded') 'expired before begin'
    Assert-IeCase (!(Test-IeCurrentSlot $slot $script:clock)) 'reject late slot'
    $last='2026-12-30T04:00:00Z'
    Assert-IeCase (Test-IeCurrentSlot $last ([DateTimeOffset]$last).AddSeconds(59)) '23:00 minute'
    Assert-IeCase (!(Test-IeCurrentSlot $last ([DateTimeOffset]$last).AddMinutes(1))) 'past 23:00'
    $summer = '2027-07-04T11:45:00Z'
    Assert-IeCase (Test-IeCurrentSlot $summer ([DateTimeOffset]$summer)) 'weekend daylight saving time'
    foreach ($phase in 'Scanning','Review') {
        $scan = Invoke-IeGuard $dir Reserve -Mode Direct
        if ($phase -ceq 'Review') { $scan = Invoke-IeGuard $dir Bind -Token $scan.token -WorkKeys $a }
        $release = @{Directory=$dir;Action='ReleaseReview';Reference=$scan.reference;ExpectedPhase=$phase;Evidence=$evidence}
        Assert-IeReject { Invoke-IeGuard @release } 'stopped read-only'
        $release.Reference='wrong'
        Assert-IeReject { Invoke-IeGuard @release -StoppedVerified } 'stopped read-only'
        $release.Reference=$scan.reference
        Assert-IeCase ((Invoke-IeGuard @release -StoppedVerified).status -ceq 'Released') 'exact stopped review released'
        $fresh = Start-IeDirectFixture $a
        Assert-IeReject { Invoke-IeGuard $dir Begin -Token $scan.token -WorkKeys $a } 'Wrong owner token'
        $null = Invoke-IeGuard $dir Begin -Token $fresh.token -WorkKeys $a
        $release.Reference=$fresh.reference
        Assert-IeReject { Invoke-IeGuard @release -StoppedVerified } 'stopped read-only'
        $null = Invoke-IeGuard $dir Checkpoint -Token $fresh.token -Evidence $evidence
    }
    'PASS stopped scans and reviews release with proof, old tokens and in-flight recovery refused.'
    $gate = [IO.File]::Open("$dir\owner.lock",'Open','ReadWrite','None')
    try {
        $busy=Start-IeDirectFixture $a
        Assert-IeCase ($busy.status -ceq 'Busy' -and $busy.reason -ceq 'LocalLock' -and !$busy.yield_recorded) 'no false yield under contention'
    }
    finally { $gate.Dispose() }
    [IO.File]::AppendAllText("$dir\owner.state",'x')
    Assert-IeReject { Start-IeDirectFixture $a } 'Damaged guard state'
    'PASS Eastern window, late review stopped before effects, lock contention and corrupted state.'
} finally {
    $resolved = (Resolve-Path -LiteralPath $dir).Path
    if ($resolved -cne $dir -or (Split-Path -Parent $resolved) -ine $tempRoot -or
        (Split-Path -Leaf $resolved) -cnotmatch '^byh-guard-[a-f0-9]{32}\z' -or
        ([IO.File]::GetAttributes($resolved) -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected fixture path' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
