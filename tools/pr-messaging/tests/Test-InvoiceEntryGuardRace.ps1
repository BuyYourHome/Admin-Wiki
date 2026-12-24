# Compete in separate Windows PowerShell processes against disposable local state.
param(
    [ValidatePattern('\A[0-9a-f]{32}\z')][string]$FixtureId,
    [ValidateSet(1,2)][int]$Contender,
    [switch]$AfterExit
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\release\InvoiceEntryGuard.ps1"
$tempRoot = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
if (!$FixtureId) { $FixtureId = [guid]::NewGuid().ToString('N') }
$fixture = Join-Path $tempRoot "byh-ie-race-$FixtureId"
$directory = Join-Path $fixture 'guard'

if ($Contender) {
    if ($PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or ![Environment]::Is64BitProcess) { throw 'Expected Windows PowerShell x64' }
    foreach ($path in $fixture,$directory) {
        if ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked fixture' }
    }
    $label = if ($AfterExit) { 'late' } else { $Contender }
    [IO.File]::WriteAllText("$fixture\ready-$label",'')
    $wait = [Diagnostics.Stopwatch]::StartNew()
    while (![IO.File]::Exists("$fixture\go")) {
        if ($wait.ElapsedMilliseconds -gt 30000) { throw 'Start barrier timeout' }
        Start-Sleep -Milliseconds 10
    }
    $entry = Invoke-IeGuard -Directory $directory -Action Enter -Mode Direct -WorkKeys @("invoice/mock/$Contender")
    if ($entry.status -ceq 'Acquired' -and !$entry.token) { throw 'Missing ownership token' }
    [IO.File]::WriteAllText("$fixture\result-$label", $entry.status)
    exit 0
}
if ($PSBoundParameters.Count) { throw 'Run the parent without arguments' }

function Start-IeRaceChild([int]$Number,[switch]$Late) {
    $args51 = @('-NoProfile','-NonInteractive','-ExecutionPolicy','RemoteSigned','-File',
        ('"'+$PSCommandPath+'"'),'-FixtureId',$FixtureId,'-Contender',$Number)
    if ($Late) { $args51 += '-AfterExit' }
    Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $args51 -WindowStyle Hidden -PassThru
}
function Wait-IeRaceChild($Child) {
    if (!$Child.WaitForExit(20000) -or $Child.ExitCode -ne 0) { throw "Child $($Child.Id) failed or timed out" }
}

$children = @()
$null = New-Item -ItemType Directory -Path $fixture
try {
    $null = New-Item -ItemType Directory -Path $directory
    $null = Initialize-IeGuard -Directory $directory
    foreach ($n in 1,2) { $children += Start-IeRaceChild $n }
    $wait = [Diagnostics.Stopwatch]::StartNew()
    while (![IO.File]::Exists("$fixture\ready-1") -or ![IO.File]::Exists("$fixture\ready-2")) {
        if ($children.HasExited -contains $true -or $wait.ElapsedMilliseconds -gt 20000) { throw 'Contenders failed to reach start barrier' }
        Start-Sleep -Milliseconds 20
    }
    [IO.File]::WriteAllText("$fixture\go",'')
    foreach ($child in $children) { Wait-IeRaceChild $child }
    $results = @(foreach ($n in 1,2) { [IO.File]::ReadAllText("$fixture\result-$n") })
    if ($results -cnotcontains 'Acquired' -or $results -cnotcontains 'Busy') { throw "Expected one owner and one busy contender, got $results" }
    $loser = if ($results[0] -ceq 'Busy') { 1 } else { 2 }
    $children += Start-IeRaceChild $loser -Late
    Wait-IeRaceChild $children[2]
    if ([IO.File]::ReadAllText("$fixture\result-late") -cne 'Busy') { throw 'Ownership lost after process exit' }
    'PASS exactly one owner across competing processes and still Busy after both exited.'
} finally {
    foreach ($child in $children) {
        if (!$child.HasExited) { $child.Kill(); if (!$child.WaitForExit(5000)) { throw 'Child still running' } }
        $child.Dispose()
    }
    $resolved = (Resolve-Path -LiteralPath $fixture).Path
    if ($resolved -cne $fixture -or (Split-Path -Parent $resolved) -ine $tempRoot -or
        (Split-Path -Leaf $resolved) -cnotmatch '\Abyh-ie-race-[0-9a-f]{32}\z' -or
        ([IO.File]::GetAttributes($resolved) -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe fixture cleanup' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
