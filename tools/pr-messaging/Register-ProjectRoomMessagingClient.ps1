[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectRoom,
    [Parameter(Mandatory = $true)]
    [string]$TaskId,
    [string]$QueuePath = "\\WES-VIDEOEDITOR\BYH-PRMessaging$",
    [string]$ConfigPath = (Join-Path $env:LOCALAPPDATA "BuyYourHome\PRMessaging\client.json")
)

$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($ProjectRoom) -or $ProjectRoom.Trim() -cne $ProjectRoom -or
    $ProjectRoom -match '[\x00-\x1f]' -or $TaskId -cnotmatch '^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\z' -or
    [string]::IsNullOrWhiteSpace($env:COMPUTERNAME)) { throw 'Invalid client registration identity' }
if (-not (Test-Path -LiteralPath $QueuePath -PathType Container)) { throw "PR messaging host is unavailable or access is denied: $QueuePath" }

$ConfigPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ConfigPath)
$directory = [IO.Path]::GetDirectoryName($ConfigPath)
for ($p = [IO.DirectoryInfo]::new($directory); $p; $p = $p.Parent) {
    if ($p.Exists -and ($p.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Linked client directory' }
}
[void][IO.Directory]::CreateDirectory($directory)
$lockPath = "$ConfigPath.register.lock"
foreach ($path in $ConfigPath,$lockPath) {
    if ((Test-Path -LiteralPath $path) -and
        ([IO.File]::GetAttributes($path) -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory))) {
        throw 'Invalid client file path'
    }
}

# All writers take the same lock before reading. A busy caller must recheck later.
$lock = [IO.FileStream]::new($lockPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::ReadWrite,
    [IO.FileShare]::None,4096,[IO.FileOptions]::DeleteOnClose)
try {
    $utf8 = [Text.UTF8Encoding]::new($true,$true)
    $exists = [IO.File]::Exists($ConfigPath)
    if ($exists) {
        $original = [IO.File]::ReadAllText($ConfigPath,$utf8)
        $options = @{}
        if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $options.DateKind = 'String' }
        $config = ConvertFrom-Json -InputObject $original @options
        if ($original -notmatch '^\s*\{' -or ($config.schema_version -isnot [int] -and $config.schema_version -isnot [long]) -or
            $config.schema_version -ne 1 -or
            $config.machine -isnot [string] -or $config.machine -cne $env:COMPUTERNAME -or
            $config.queue_path -isnot [string] -or $config.queue_path -ine $QueuePath -or
            $config.registrations -isnot [array]) { throw 'Unexpected client configuration or host' }
        $matched = $false
        foreach ($r in $config.registrations) {
            if ($r.project_room -isnot [string] -or $r.task_id -isnot [string] -or
                !$r.project_room.Trim() -or !$r.task_id.Trim() -or
                $r.project_room -cne $r.project_room.Trim() -or $r.task_id -cne $r.task_id.Trim()) {
                throw 'Malformed client registration'
            }
            if ($r.project_room -ine $ProjectRoom -and $r.task_id -ine $TaskId) { continue }
            if ($matched -or !$r.project_room.Equals($ProjectRoom) -or !$r.task_id.Equals($TaskId)) {
                throw 'Conflicting or duplicate client registration. Reconcile the original mapping before making changes.'
            }
            $matched = $true
        }
        if ($matched) { return $original }
    } else {
        $config = [pscustomobject][ordered]@{
            schema_version = 1
            machine = $env:COMPUTERNAME
            queue_path = $QueuePath
            spool_path = (Join-Path $env:LOCALAPPDATA "BuyYourHome\PRMessaging\spool")
            registrations = @()
        }
    }

    $config.registrations += [pscustomobject][ordered]@{
        project_room = $ProjectRoom
        task_id = $TaskId
        registered_at_utc = [DateTime]::UtcNow.ToString("o")
    }
    $json = ConvertTo-Json -InputObject $config -Depth 100
    # Use a BOM so Windows PowerShell 5.1 readers retain non-ASCII names.
    $bytes = $utf8.GetPreamble() + $utf8.GetBytes($json)
    $stage = Join-Path $directory ([guid]::NewGuid().ToString('N') + '.tmp')
    $stream = [IO.File]::Open($stage,'CreateNew','Write','None')
    try {
        try { $stream.Write($bytes,0,$bytes.Length); $stream.Flush($true) }
        finally { $stream.Dispose() }
        if ($exists) {
            if (![IO.File]::ReadAllText($ConfigPath,$utf8).Equals($original)) { throw 'Client configuration changed during registration' }
            [IO.File]::Replace($stage,$ConfigPath,[System.Management.Automation.Language.NullString]::Value)
        } else {
            [IO.File]::Move($stage,$ConfigPath)
        }
    } finally {
        if ([IO.File]::Exists($stage)) { [IO.File]::Delete($stage) }
    }
    if (![IO.File]::ReadAllText($ConfigPath,$utf8).Equals($json)) { throw 'Client registration readback mismatch' }
    $json
} finally {
    $lock.Dispose()
}
