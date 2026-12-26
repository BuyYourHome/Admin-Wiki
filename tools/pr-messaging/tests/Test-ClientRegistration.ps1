# Offline only. Every invocation explicitly targets the same disposable directory.
$ErrorActionPreference = 'Stop'
$register = Join-Path $PSScriptRoot '..\Register-ProjectRoomMessagingClient.ps1'
$root = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\'
$fixture = Join-Path $root ('byh-register-' + [guid]::NewGuid().ToString('N'))
$client = Join-Path $fixture 'profile\client.json'
$queue = Join-Path $fixture 'queue'
$first = '11111111-1111-4111-8111-111111111111'
$second = '22222222-2222-4222-8222-222222222222'
$third = '33333333-3333-4333-8333-333333333333'

function Register-Fixture([string]$Room,[string]$Id) {
    $data = & $register -ProjectRoom $Room -TaskId $Id -ConfigPath $client -QueuePath $queue
    if ($data -cne [IO.File]::ReadAllText($client)) { throw 'JSON readback differed from the saved registration' }
    $data | ConvertFrom-Json
}
function Assert-Rejected([string]$Room,[string]$Id,[string]$Reason) {
    $before = (Get-FileHash -LiteralPath $client).Hash
    $denial = $null
    try { $null = & $register -ProjectRoom $Room -TaskId $Id -ConfigPath $client -QueuePath $queue }
    catch { $denial = $_.Exception.Message }
    if (!$denial -or $denial -notmatch $Reason -or (Get-FileHash -LiteralPath $client).Hash -cne $before) {
        throw "Expected a safe rejection ($Reason), got '$denial'"
    }
}

$null = New-Item -ItemType Directory -Path $fixture
try {
    [void][IO.Directory]::CreateDirectory($queue)
    $one = Register-Fixture 'Jean Wright' $first
    if ($one.registrations.Count -ne 1 -or $one.registrations[0].task_id -cne $first) { throw 'First registration failed' }
    $before = (Get-FileHash -LiteralPath $client).Hash
    $stamp = [IO.File]::GetLastWriteTimeUtc($client)
    $null = Register-Fixture 'Jean Wright' $first
    if ((Get-FileHash -LiteralPath $client).Hash -cne $before -or [IO.File]::GetLastWriteTimeUtc($client) -ne $stamp) {
        throw 'Repeated registration modified the file'
    }
    Assert-Rejected 'Jean Wright' $second 'Conflicting'
    Assert-Rejected 'Create PR' $first 'Conflicting'
    Assert-Rejected 'JEAN WRIGHT' $first 'Conflicting'
    Assert-Rejected ' Jean Wright' $second 'Invalid client registration identity'
    Assert-Rejected 'Create PR' 'pending' 'Invalid client registration identity'

    $one.spool_path = Join-Path $fixture 'custom-spool'
    $one | Add-Member -NotePropertyName 'custom' -NotePropertyValue 'preserve'
    $one.registrations[0].registered_at_utc = '2026-12-21T17:10:00.0200000Z'
    [IO.File]::WriteAllText($client,($one | ConvertTo-Json -Depth 10))
    $two = Register-Fixture 'Create PR' $second
    if ($two.registrations.Count -ne 2 -or $two.registrations[0].task_id -cne $first -or
        $two.registrations[1].task_id -cne $second -or $two.custom -cne 'preserve' -or
        $two.spool_path -cne $one.spool_path -or ![IO.File]::ReadAllText($client).Contains('2026-12-21T17:10:00.0200000Z')) {
        throw 'Second registration dropped existing data'
    }
    Assert-Rejected 'Jean Wright' $second 'Conflicting'
    $guard = [IO.File]::Open("$client.register.lock",'CreateNew','Write','None')
    try { Assert-Rejected 'Other' $third '.+' }
    finally { $guard.Dispose(); [IO.File]::Delete("$client.register.lock") }
    $reader = [IO.File]::Open($client,'Open','Read','Read')
    try { Assert-Rejected 'Other' $third '.+' }
    finally { $reader.Dispose() }
    $three = Register-Fixture 'Other' $third
    if ($three.registrations.Count -ne 3) { throw 'Registration after lock release failed' }
    $three.registrations += $three.registrations[0]
    [IO.File]::WriteAllText($client,($three | ConvertTo-Json -Depth 10))
    Assert-Rejected 'Jean Wright' $first 'Conflicting'
    $three.registrations[3] = [pscustomobject]@{project_room='Jean Wright'; task_id=$second}
    [IO.File]::WriteAllText($client,($three | ConvertTo-Json -Depth 10))
    Assert-Rejected 'Jean Wright' $first 'Conflicting'
    Assert-Rejected 'Create PR' $second 'Conflicting'
    $three.registrations[3] = $null
    [IO.File]::WriteAllText($client,($three | ConvertTo-Json -Depth 10))
    Assert-Rejected 'Jean Wright' $first 'Malformed client registration'
    $two.machine = 'WRONG-MACHINE'
    [IO.File]::WriteAllText($client,($two | ConvertTo-Json -Depth 10))
    Assert-Rejected 'Other' $third 'Unexpected client configuration'
    $two.machine = $env:COMPUTERNAME
    $two.queue_path = 'unrelated'
    [IO.File]::WriteAllText($client,($two | ConvertTo-Json -Depth 10))
    Assert-Rejected 'Other' $third 'Unexpected client configuration'
    [IO.File]::WriteAllText($client,'null')
    Assert-Rejected 'Other' $third 'Unexpected client configuration'
    if (@(Get-ChildItem -LiteralPath (Split-Path -Parent $client) -Force).Count -ne 1) { throw 'Orphaned staging or lock file' }
    "PASS offline registration, idempotence, conflicts, lock contention, atomic failure and host checks ($($PSVersionTable.PSVersion))"
} finally {
    $full = [IO.Path]::GetFullPath($fixture)
    if ($full -ceq $fixture -and [IO.Path]::GetDirectoryName($full) -ieq $root.TrimEnd('\') -and
        [IO.Path]::GetFileName($full) -cmatch '^byh-register-[a-f0-9]{32}\z' -and
        !([IO.File]::GetAttributes($full) -band [IO.FileAttributes]::ReparsePoint)) {
        [IO.Directory]::Delete($full,$true)
    }
}
