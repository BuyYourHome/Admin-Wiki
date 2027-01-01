# Offline only. No process inspection, WTS query, app launch or network calls.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot\..\release\LocalActivationHost.ps1"
Initialize-PrSessionReader
if (![Byh.PrMessaging.LockedSession017]::Matches(2,1,2,0,0)) { throw 'Locked session rejected' }
foreach ($case in @(@(0,1,0,0,0),@(2,0,2,0,0),@(2,1,3,0,0),@(2,1,2,4,0),@(2,1,2,0,-1),@(2,1,2,0,1))) {
    if ([Byh.PrMessaging.LockedSession017]::Matches($case[0],$case[1],$case[2],$case[3],$case[4])) {
        throw 'Unknown, disconnected, wrong or unlocked session accepted'
    }
}
function Test-PrActivationSessionLocked { $script:lockSample }
$script:lockSample=$true
if (@(Assert-PrActivationSession).Count) { throw 'Lock check returned data' }
foreach ($script:lockSample in $false,$null,1,'true',@($true,$true)) {
    try { Assert-PrActivationSession; throw 'Unlocked or ambiguous lock allowed' }
    catch { if ($_.Exception.Message -cne 'ActivationSessionNotLocked') { throw } }
}
$cli='C:\Fixture\codex.exe'
if (!(Test-PrLocalServer @($cli,'app-server') $cli) -or
    !(Test-PrLocalServer @($cli,'app-server','--analytics-default-enabled') $cli)) { throw 'Local host rejected' }
foreach ($flag in 'daemon','proxy','--sock','--listen','--listen=unix://','--remote','--stdio','--code-mode-host') {
    if (Test-PrLocalServer @($cli,'app-server',$flag) $cli) { throw "Unexpected server mode $flag" }
}
if ((Test-PrLocalServer @($cli,'exec','app-server') $cli) -or (Test-PrLocalServer @('other','app-server') $cli)) {
    throw 'Wrong host accepted'
}
# Exercise actual .NET missing-child mapping in a local fixture, never a user profile.
function Get-PrActivationProfile { return $PSScriptRoot }
function Get-PrActivationAttributes([string]$Path) {
    if ($Path -ceq "$PSScriptRoot\.codex") {
        if ($case -ceq 'reparse') { return 0x410 }
        if ($case -ceq 'homeMissing') { throw [IO.FileNotFoundException]::new() }
    }
    if ($Path.EndsWith('\app-server-control') -and $case -ceq 'controlAbsent') {
        return [IO.File]::GetAttributes([IO.Path]::Combine($PSScriptRoot,[guid]::NewGuid().ToString('N')))
    }
    if ($Path.EndsWith('\app-server-control') -and $case -ceq 'controlFile') { return 0x80 }
    if ($Path.EndsWith('\app-server-control.sock')) {
        switch ($case) {
            'socketAbsent' { throw [IO.FileNotFoundException]::new() }
            'accessDenied' { throw [UnauthorizedAccessException]::new() }
            'parentMissing' { throw [IO.DirectoryNotFoundException]::new() }
            'brokenLink' { return 0x400 }
            default { return 0x80 }
        }
    }
    return 0x10
}
foreach ($case in 'controlAbsent','socketAbsent') {
    if (@(Assert-PrLocalProfile).Count) { throw 'Profile check returned data' }
}
foreach ($case in 'reparse','homeMissing','controlFile','accessDenied','parentMissing','brokenLink','socketFile') {
    try { Assert-PrLocalProfile; throw "Bad profile permitted $case" }
    catch { if ($_.Exception.Message -cne 'LocalProfileUnverified') { throw } }
}
function Get-PrActivationProfile { throw 'Unverified profile or home override' }
try { Assert-PrLocalProfile; throw 'Unknown profile accepted' }
catch { if ($_.Exception.Message -cne 'LocalProfileUnverified') { throw } }
# Use two source files as inert stand-ins. Exercise actual Windows file IDs
# and hashing without reading a CLI, package registration or permit.
. "$PSScriptRoot\..\release\DesktopHost.ps1"
Initialize-PrHostReader
function Confirm-IsolatedCliRefusal($Candidate,$Evidence,$Verify,[string]$Expected='ActivationCliProofMismatch') {
    try { Assert-PrIsolatedActivationCli $Candidate $Evidence $Verify }
    catch {
        if ($_.Exception.Message -cne $Expected) { throw }
        return
    }
    throw "Expected isolated CLI refusal $Expected"
}
$fixture=[IO.File]::Open($PSCommandPath,'Open','Read','Read')
$otherFile=$null
try {
    $otherFile=[IO.File]::Open("$PSScriptRoot\..\release\DesktopHost.ps1",'Open','Read','Read')
    $cfg=[pscustomobject]@{
        cli_path=$fixture.Name;cli_package_full_name='OpenAI.Codex_1.2.3.4_x64__2p2nqsd0c76g0'
        cli_sha256=(Get-FileHash -LiteralPath $fixture.Name -Algorithm SHA256).Hash
    }
    $proof=[pscustomobject]@{
        file=$fixture;identity=[Byh.PrMessaging.DesktopHost017]::FileId($fixture.SafeFileHandle)
        path=$cfg.cli_path;sha256=$cfg.cli_sha256.ToLowerInvariant();package=$cfg.cli_package_full_name
    }
    $calls=0
    $approve={
        param($candidate,$evidence)
        if (![object]::ReferenceEquals($candidate,$cfg) -or ![object]::ReferenceEquals($evidence,$proof)) {
            throw 'Unexpected verifier arguments'
        }
        $script:calls++
        return $true
    }
    $fixture.Position=2
    if (@(Assert-PrIsolatedActivationCli $cfg $proof $approve).Count -or $calls -ne 1 -or
        !$fixture.CanRead -or $fixture.Position -ne 2) { throw 'Verifier disturbed the held file' }
    foreach ($key in 'path','package','sha256','identity','file') {
        $copy=$proof.PSObject.Copy()
        $copy.$key=switch ($key) {
            'path' { $otherFile.Name }
            'package' { $proof.package+'x' }
            'sha256' { 'a'*64 }
            'identity' { [Byh.PrMessaging.DesktopHost017]::FileId($otherFile.SafeFileHandle) }
            'file' { $otherFile }
        }
        Confirm-IsolatedCliRefusal $cfg $copy $approve
    }
    $badConfig=$cfg.PSObject.Copy()
    $badProof=$proof.PSObject.Copy()
    $badConfig.cli_sha256=$badProof.sha256='a'*64
    Confirm-IsolatedCliRefusal $badConfig $badProof $approve
    Confirm-IsolatedCliRefusal $cfg $proof $null
    if ($calls -ne 1) { throw 'Verifier reached before file checks' }
    foreach ($reply in $false,$null,1,'true',@($true,$true)) {
        Confirm-IsolatedCliRefusal $cfg $proof { $reply } 'ActivationCliUnverified'
    }
    Confirm-IsolatedCliRefusal $cfg $proof { throw 'Permit expired' } 'Permit expired'
    Confirm-IsolatedCliRefusal $cfg ($proof.PSObject.Copy()) { param($c,$p) $p.identity='changed'; $true }
    Confirm-IsolatedCliRefusal ($cfg.PSObject.Copy()) $proof { param($c,$p) $c.cli_path='changed'; $true }
    $fixture.Dispose()
    Confirm-IsolatedCliRefusal $cfg $proof $approve
} finally {
    if ($otherFile) { $otherFile.Dispose() }
    $fixture.Dispose()
}
'PASS offline lock, session, local profile, local server and isolated CLI checks'
