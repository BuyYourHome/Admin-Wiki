#requires -Version 5.1
# One local comparison. No queue, notification, installation or task changes.
[CmdletBinding(DefaultParameterSetName='Office')]
param(
    [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{40}$')][string]$ExpectedCommit,
    [Parameter(ParameterSetName='Source')][switch]$SourceOnly,
    [switch]$IncludeDocScan,
    [Parameter(ParameterSetName='Office')][switch]$RequireInstalled
)
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath("$PSScriptRoot\..\..\..")
$utf8 = [Text.UTF8Encoding]::new($false, $true)

function Read-PickupFile([string]$Path, [switch]$AllowAbsent) {
    if ($Path -notmatch '^[a-z]:\\' -or $Path.Substring(2).Contains(':') -or
        [IO.Path]::GetFullPath($Path) -cne $Path -or
        [IO.DriveInfo]::new($Path.Substring(0,3)).DriveType -ne 'Fixed') { throw 'Expected a fixed local path.' }
    $current = $Path.Substring(0,3)
    foreach ($part in $Path.Substring(3).Split('\')) {
        $current = [IO.Path]::Combine($current, $part)
        try { $attr = [IO.File]::GetAttributes($current) }
        catch [IO.FileNotFoundException] { if ($AllowAbsent) { return }; throw }
        catch [IO.DirectoryNotFoundException] { if ($AllowAbsent) { return }; throw }
        if ($attr -band [IO.FileAttributes]::ReparsePoint) { throw "Linked path $current" }
        if ([bool]($attr -band [IO.FileAttributes]::Directory) -ne ($current -cne $Path)) { throw "Unexpected path type $current" }
    }
    $bytes = [IO.File]::ReadAllBytes($Path)
    $lf = $utf8.GetBytes($utf8.GetString($bytes).Replace([string][char]13+[char]10, [string][char]10))
    # Git stores these UTF-8 files with LF. Ignore only checkout CRLF conversion.
    # Compare actual bytes, even if the index ignores local changes.
    $sha = [Security.Cryptography.SHA256]::Create()
    $gitHash = [Security.Cryptography.SHA1]::Create()
    try {
        $header = $utf8.GetBytes("blob $($lf.Length)" + [char]0)
        [void]$gitHash.TransformBlock($header, 0, $header.Length, $header, 0)
        [void]$gitHash.TransformFinalBlock($lf, 0, $lf.Length)
        [pscustomobject]@{
            blob = [BitConverter]::ToString($gitHash.Hash).Replace('-','').ToLowerInvariant()
            sha256 = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','')
        }
    } finally { $gitHash.Dispose(); $sha.Dispose() }
}

function Read-PickupGit([string[]]$Arguments) {
    $result = & git.exe --no-optional-locks --no-replace-objects --no-lazy-fetch -C $root @Arguments
    if ($LASTEXITCODE -ne 0) { throw 'Could not verify the local Git checkout.' }
    $result
}

function Assert-PickupRevision {
    if ((Read-PickupGit @('rev-parse','--show-toplevel')) -ine $root.Replace('\','/') -or
        (Read-PickupGit @('branch','--show-current')) -cne 'main' -or
        (Read-PickupGit @('rev-parse','HEAD')) -cne $ExpectedCommit) { throw 'Expected the reviewed main revision.' }
}

if (!$SourceOnly) {
    if ([Environment]::MachineName -cne 'OFFICEASSIST' -or $root -ine 'C:\Codex\Wiki Files' -or
        $env:CODEX_THREAD_ID -cne '01a09d84-a309-7591-a790-e770fcb53dee' -or
        $PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or ![Environment]::Is64BitProcess) {
        throw 'Use the existing OFFICEASSIST Dispatcher under 64-bit Windows PowerShell 5.1.'
    }
    foreach ($scope in 'Process','User','Machine') {
        if ([Environment]::GetEnvironmentVariable('CODEX_HOME',$scope)) { throw 'Check the Codex home override.' }
    }
}

$skills = @('email-monitor','invoice-entry')
if ($IncludeDocScan) { $skills += 'doc-scan' }
$files = @(
    'tools/pr-messaging/release/Inspect-RecipientPickup.ps1'
    'tools/pr-messaging/release/recipient-operations.md'
    'tools/pr-messaging/release/InvoiceEntryGuard.ps1'
    'tools/pr-messaging/release/InvoiceEntryCommand.ps1'
    'tools/pr-messaging/release/InvoiceEntryDesktop.ps1'
    'tools/pr-messaging/release/InvoiceEntryOwner.ps1'
    'tools/pr-messaging/release/invoice-entry-turn.cjs'
    'tools/pr-messaging/release/invoice-entry-schedule.md'
    'skills/invoice-entry/scripts/Get-InvoiceEntryQueueDrain.ps1'
    'skills/invoice-entry/scripts/Test-InvoiceEntryRunClosure.ps1'
    'tools/pr-messaging/Manage-ProjectRoomMessage.ps1'
    'tools/pr-messaging/Message-Integrity.ps1'
    'tools/pr-messaging/low-token/Common.ps1'
    'tools/pr-messaging/ProjectRoomDeferrals.psm1'
    'tools/pr-messaging/ProjectRoomWorkflow.psm1'
    'tools/pr-messaging/ProgressEvidence.ps1'
    'tools/pr-messaging/RecipientPickup.ps1'
    'tools/pr-messaging/RecipientEvidence.ps1'
    'tools/pr-messaging/Get-ProjectRoomWork.ps1'
    'tools/pr-messaging/Measure-ProjectRoomProgress.ps1'
    if ($IncludeDocScan) {
        'tools/pr-messaging/DocScanOwner.ps1'
        'tools/pr-messaging/release/DocScanPickup.psm1'
        'tools/pr-messaging/release/doc-scan-pickup.md'
    }
    foreach ($name in $skills) {
        "config/pr-messaging-manifests/$name.json"
        "skills/$name/SKILL.md"
    }
)
if ($PSCommandPath -ine [IO.Path]::Combine($root,$files[0].Replace('/','\'))) { throw 'Unexpected inspector path.' }
Assert-PickupRevision
$blobs = @{}
foreach ($entry in Read-PickupGit (@('ls-tree','-r','--full-tree',$ExpectedCommit,'--') + $files)) {
    if ($entry -cnotmatch '^100644 blob ([0-9a-f]{40})\t(.+)$' -or $Matches[2] -cnotin $files) { throw 'Unexpected Git tree entry.' }
    $blobs.Add($Matches[2], $Matches[1])
}
$source = @{}
$parsed = 0
foreach ($file in $files) {
    $path = [IO.Path]::Combine($root,$file.Replace('/','\'))
    $source[$file] = Read-PickupFile $path
    if ($source[$file].blob -cne $blobs[$file]) { throw "Source mismatch $file" }
    if ($file -match '\.ps(m)?1$') {
        $errors = $null
        [void][Management.Automation.Language.Parser]::ParseFile($path,[ref]$null,[ref]$errors)
        if ($errors.Count) { throw "Syntax error $file at line $($errors[0].Extent.StartLineNumber)" }
        $parsed++
    }
}
$report = [ordered]@{
    scope = 'SourceOnly'; commit = $ExpectedCommit; files = $source.Count; scripts_parsed = $parsed
    powershell = $PSVersionTable.PSVersion.ToString(); approved = $false
}
if (!$SourceOnly) {
    $reader = "$root\tools\pr-messaging\RecipientEvidence.ps1"
    $guard = [IO.File]::Open($reader, 'Open', 'Read', 'Read')
    try {
        if ((Read-PickupFile $reader).sha256 -cne $source['tools/pr-messaging/RecipientEvidence.ps1'].sha256) { throw 'Evidence reader changed.' }
        . $reader
        $evidence = Get-PrRecipientEvidence -DispatcherReview
    } finally { $guard.Dispose() }
    if ($evidence.Digest -cnotmatch '^[A-F0-9]{64}$' -or $evidence.Holds -isnot [array] -or $evidence.Holds.Count -ne 0 -or $evidence.Lock) {
        throw 'Incomplete dispatcher evidence.'
    }
    $report.scope = 'OfficeAssistReadOnly'
    $report.evidence_sha256 = $evidence.Digest
    $report.holds = $evidence.Holds.Count
    $report.skills = @(foreach ($name in $skills) {
        $expected = $source["skills/$name/SKILL.md"]
        $actual = Read-PickupFile "C:\Users\OfficeAssistLogin\.codex\skills\$name\SKILL.md" -AllowAbsent
        $status = if (!$actual) { 'Absent' } elseif ($actual.sha256 -ceq $expected.sha256) { 'Match' }
            elseif ($actual.blob -ceq $expected.blob) { 'LineEndingsOnly' } else { 'Different' }
        [pscustomobject]@{
            name = $name; status = $status; source_sha256 = $expected.sha256; installed_sha256 = $actual.sha256
        }
    })
    $report.helpers = @(foreach ($file in $files) {
        if (!$file.StartsWith('skills/invoice-entry/scripts/')) { continue }
        $helper = [IO.Path]::Combine('C:\Users\OfficeAssistLogin\.codex', $file.Replace('/','\'))
        $actual = Read-PickupFile $helper -AllowAbsent
        $status = if (!$actual) { 'Absent' } elseif ($actual.blob -ceq $source[$file].blob) { 'Match' } else { 'Different' }
        [pscustomobject]@{name=[IO.Path]::GetFileName($file); status=$status}
    })
    $report.installed_match = @(($report.skills + $report.helpers) | Where-Object status -CNE 'Match').Count -eq 0
}
Assert-PickupRevision
$report | ConvertTo-Json -Depth 4 -Compress
if ($RequireInstalled -and !$report.installed_match) { throw 'An installed skill or Invoice Entry helper differs from the reviewed checkout.' }
