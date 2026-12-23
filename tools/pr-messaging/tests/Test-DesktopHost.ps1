# Offline only. No connection, socket, scheduler, CLI or process enumeration.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\release\DesktopHost.ps1')
Initialize-PrHostReader
$fixtureCli = 'C:\Program Files\Fixture\codex.exe'
function Test-ListenerFixture([string]$Arguments) {
    $line = '"' + $fixtureCli + '" ' + $Arguments
    Test-PrDesktopListener ([Byh.PrMessaging.DesktopHost017]::Split($line)) $fixtureCli
}
foreach ($allowed in 'app-server --listen unix://','app-server --listen=unix://') {
    if (!(Test-ListenerFixture $allowed)) { throw 'Expected explicit default local listener' }
}
foreach ($denied in 'app-server','app-server proxy','app-server --listen unix://path',
    'app-server --listen ws://localhost:2000','app-server --listen unix:// --stdio',
    'app-server --listen unix:// --listen=unix://','app-server --listen unix:// --config something',
    'app-server --listen unix:///','exec app-server --listen unix://') {
    if (Test-ListenerFixture $denied) { throw 'Unexpected listener accepted' }
}
$sample = [ordered]@{
    machine='Fixture';sid='synthetic';interactive_session=1
    server_pid=3;server_start=9999L;parent_pid=2;parent_start=8888L
    package='Fixture';cli_path=$fixtureCli;cli_sha256=('a'*64);cli_identity='stable'
    codex_home='C:\Fixture\.codex';socket_path='C:\Fixture\.codex\app-server-control\app-server-control.sock'
    control_ids='one/two/three'
}
$first = Get-PrHostDigest $sample
if ($first -cnotmatch '^[0-9a-f]{64}\z' -or $first -cne (Get-PrHostDigest $sample)) { throw 'Unstable session' }
foreach ($field in @($sample.Keys)) {
    $prior = $sample[$field]
    $sample[$field] = [string]$prior + 'changed'
    if ($first -ceq (Get-PrHostDigest $sample)) { throw "Omitted $field" }
    $sample[$field] = $prior
}
function Get-PrControlPath { throw 'No default socket' }
try { $null = Get-PrDesktopHost -Config $null; throw 'No socket passed' }
catch { if ($_.Exception.Message -cne 'DesktopControlUnavailable') { throw } }
$closed = [pscustomobject]@{server_process=[IO.MemoryStream]::new();parent_process=[IO.MemoryStream]::new()}
Close-PrDesktopHost -HostEvidence $closed
if ($closed.server_process.CanRead -or $closed.parent_process.CanRead) { throw 'Retained handles still open' }
'PASS offline listener policy, host correlation, missing control and disposal.'
