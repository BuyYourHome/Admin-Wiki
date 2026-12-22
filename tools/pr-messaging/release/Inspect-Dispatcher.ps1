#requires -Version 5.1
# Read-only dispatcher comparison. Run in a dedicated Windows PowerShell process.
# The original task XML and installed configuration stay on the local pipe.
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$stage = 'host'

function Get-ByteDigest([byte[]]$Bytes) {
    $hash = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($hash.ComputeHash($Bytes)).Replace('-', '') }
    finally { $hash.Dispose() }
}
function Get-TextDigest([string]$Text) { Get-ByteDigest ($utf8.GetBytes($Text)) }

function Test-LocalPath([string]$Path, [switch]$AllowMissing) {
    # Walk top down. Only definite absence qualifies as a missing legacy CLI.
    if ($Path -notmatch '^[a-z]:\\' -or $Path.Substring(2).Contains(':') -or
        [IO.Path]::GetFullPath($Path) -cne $Path -or
        [IO.DriveInfo]::new($Path.Substring(0, 3)).DriveType -ne 'Fixed') { throw 'Nonlocal' }
    $current = $Path.Substring(0, 3)
    foreach ($name in $Path.Substring(3).Split('\')) {
        $current = [IO.Path]::Combine($current, $name)
        try { $attr = [IO.File]::GetAttributes($current) }
        catch [IO.FileNotFoundException] { if ($AllowMissing) { return $false }; throw }
        catch [IO.DirectoryNotFoundException] { if ($AllowMissing) { return $false }; throw }
        if ($attr -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked path' }
        if ($current -cne $Path -and !($attr -band [IO.FileAttributes]::Directory)) { throw 'Non-directory' }
    }
    if ($AllowMissing -and ($attr -band [IO.FileAttributes]::Directory)) { throw 'Unexpected directory' }
    return $true
}

function Get-LocalDigest([string]$Path) {
    $null = Test-LocalPath $Path
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}

function Get-Inventory([string]$Root, [switch]$Release, [switch]$OfficeRelease) {
    $null = Test-LocalPath $Root
    $paths = @{}
    $metadata = @{}
    $extra = @('low-token/config.json','low-token/holds.json','prepared.json','upgrade-verified.json')
    $folders = @('low-token','manager-bundle','manager-bundle/low-token','manager-bundle/low-token/installer',
        'manifests','manifests/39f94a58c21a8e3a852e17251e09649e2e89530d712e3c9650162efee4d4f57f')
    $dirs = [Collections.Generic.Stack[string]]::new()
    $dirs.Push($Root)
    while ($dirs.Count) {
        foreach ($item in Get-ChildItem -LiteralPath ($dirs.Pop()) -Force) {
            $name = $item.FullName.Substring($Root.Length + 1).Replace('\','/')
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked item' }
            if ($item.PSIsContainer) {
                if ($OfficeRelease) {
                    if ($name -cnotin $folders) { throw 'Unexpected directory' }
                } elseif (!$Release -or $name -cne 'low-token') { throw 'Unexpected directory' }
                $dirs.Push($item.FullName)
            } elseif ($OfficeRelease -and $name -cin $extra) {
                $metadata.Add($name,(Get-LocalDigest $item.FullName))
            } else {
                $paths.Add($name, (Get-LocalDigest $item.FullName).ToLowerInvariant())
            }
        }
    }
    [string[]]$names = @($paths.Keys)
    [Array]::Sort($names, [StringComparer]::Ordinal)
    $list = foreach ($name in $names) { $paths[$name] + '  ' + $name + [char]10 }
    if ($OfficeRelease -and ($paths.Count -ne 18 -or $metadata.Count -ne 4)) { throw 'Release count' }
    [pscustomobject]@{ count = $names.Length; digest = Get-TextDigest ($list -join ''); metadata = $metadata }
}

# Phase 7N retained-handle verifier. Called only on OFFICEASSIST.
function Get-LtFileIdentity([IO.FileStream]$Stream){
    if(!('Byh.PrMessaging.FileIdentity014' -as [type])){
        # Concurrent PowerShell runspaces can share the same AppDomain.
        [Threading.Monitor]::Enter([AppDomain]::CurrentDomain)
        try{
            if(!('Byh.PrMessaging.FileIdentity014' -as [type])){
                Add-Type -TypeDefinition @'
using System;
using System.Linq;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace Byh.PrMessaging {
    public static class FileIdentity014 {
        [DllImport("kernel32.dll", SetLastError=true)]
        static extern bool GetFileInformationByHandleEx(SafeFileHandle h, int infoClass,
            [Out] byte[] data, uint length);
        public static string Read(SafeFileHandle h) {
            // FileIdInfo = 18. FILE_ID_INFO is an 8-byte volume serial and 16-byte file ID.
            byte[] data = new byte[24];
            if (!GetFileInformationByHandleEx(h, 18, data, 24))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            if (Array.TrueForAll(new ArraySegment<byte>(data,8,16).ToArray(), b => b == 0))
                throw new InvalidOperationException("FileIdentityUnavailable");
            return BitConverter.ToString(data);
        }
    }
}
'@
            }
        }finally{[Threading.Monitor]::Exit([AppDomain]::CurrentDomain)}
    }
    [Byh.PrMessaging.FileIdentity014]::Read($Stream.SafeFileHandle)
}

function Read-StoreCli {
    $apps = @(Get-AppxPackage -Name OpenAI.Codex)
    if ($apps.Count -ne 1) { throw 'Ambiguous Store registration' }
    $app = $apps[0]
    $name = [string]$app.PackageFullName
    if ($name -cnotmatch '^OpenAI\.Codex_[0-9]+(?:\.[0-9]+){3}_x64__2p2nqsd0c76g0\z' -or
        $app.InstallLocation -ine "C:\Program Files\WindowsApps\$name" -or
        $app.IsDevelopmentMode -ne $false -or [string]$app.Architecture -ine 'X64' -or
        [string]$app.Status -cne 'Ok' -or [string]$app.SignatureKind -cne 'Store') { throw 'Registration' }
    $manifest = (Get-AppxPackageManifest -Package $name).Package.Identity
    if ($manifest.Name -cne 'OpenAI.Codex' -or $manifest.ProcessorArchitecture -cne 'x64' -or
        $manifest.Version -cne [string]$app.Version -or $manifest.Publisher -cne $app.Publisher -or
        $manifest.Publisher -cne 'CN=50BDFD77-8903-4850-9FFE-6E8522F64D5B') { throw 'Store manifest' }
    $path = [IO.Path]::Combine($app.InstallLocation, 'app\resources\codex.exe')
    $null = Test-LocalPath $path
    $file = [IO.File]::Open($path, 'Open', 'Read', 'Read')
    try {
        if ($office) { $id = Get-LtFileIdentity $file }
        $sig = Get-AuthenticodeSignature -LiteralPath $path
        if (!$sig.SignerCertificate) { throw 'Missing signer' }
        $result = [ordered]@{
            package = $name
            digest = (Get-FileHash -InputStream $file -Algorithm SHA256).Hash
            signer = $sig.SignerCertificate.Thumbprint
            valid = ([string]$sig.Status -ceq 'Valid' -and [string]$sig.SignatureType -ceq 'Authenticode')
        }
        if ($office) {
            $script:stage = 'registered CLI file identity'
            $fresh = [IO.File]::Open($path, 'Open', 'Read', 'Read')
            try {
                if ((Get-LtFileIdentity $file) -cne $id -or (Get-LtFileIdentity $fresh) -cne $id) {
                    throw 'Unstable file'
                }
                $result.identity = $id
            } finally { $fresh.Dispose() }
        }
        [pscustomobject]$result
    } finally { $file.Dispose() }
}

function Read-OfficeEvidence($TaskEvidence, $Config) {
    $script:stage = 'OfficeAssist release inventory'
    $tree = Get-Inventory $release -OfficeRelease
    $meta = $tree.metadata
    if ($meta['low-token/config.json'] -cne $TaskEvidence.config_sha256 -or
        $meta['prepared.json'] -cne 'DA612D56F2152D19F521485B92BACE9E991534AA944BDC18F2944862F00F1A98') {
        throw 'Preparation'
    }
    # The 18 payload files are checked as one ordered digest by the separate
    # comparator. Each of the four remaining entries has its own binding.
    $script:stage = 'OfficeAssist upgrade intent'
    $intentPath = "$release.upgrading.json"
    $null = Test-LocalPath $intentPath
    $intentBytes = [IO.File]::ReadAllBytes($intentPath)
    $intentDigest = Get-ByteDigest $intentBytes
    $intent = $utf8.GetString($intentBytes) | ConvertFrom-Json
    if ($intent.security -cne $TaskEvidence.descriptor_sha256 -or $intent.candidate -cne $TaskEvidence.xml_sha256 -or
        $intent.config_sha256 -cne $TaskEvidence.config_sha256 -or $intent.scope -cne 'DisabledOnly') { throw 'Intent' }
    $script:stage = 'OfficeAssist selection proof'
    $proofBytes = [IO.File]::ReadAllBytes("$release\upgrade-verified.json")
    $proof = $utf8.GetString($proofBytes) | ConvertFrom-Json
    if ((Get-ByteDigest $proofBytes) -cne $meta['upgrade-verified.json'] -or
        $proof.intent_sha256 -cne $intentDigest -or $proof.config_sha256 -cne $TaskEvidence.config_sha256 -or
        $proof.task -cne $TaskEvidence.xml_sha256 -or $proof.enabled -isnot [bool] -or $proof.enabled -or
        $proof.scope -cne 'DisabledOnly') { throw 'Proof' }

    $script:stage = 'OfficeAssist preserved holds'
    $holds = $meta['low-token/holds.json']
    if ($Config.hold_register_sha256 -ine $holds -or
        (Get-LocalDigest "$base\releases\0.4.15\low-token\holds.json") -cne $holds) { throw 'Hold change' }
    $script:stage = 'OfficeAssist rollback evidence'
    $saved = "$release.rollback"
    $null = Test-LocalPath $saved
    $expected = @{
        'original.xml' = '5574F61F55B0B45B14C2A90E34D0C76951F103D1E35B4645E34414CAB4E6E157'
        'candidate.xml' = $TaskEvidence.xml_sha256
        'select-started.json' = 'E174FAF18D0E7C3E01D2E585ECF8F6BEA27340B25D022F72E4C14E5D4DB70DE0'
        'published.json' = '2ECB3FAD36CC1DFE3621DD9206C1710986B9FC3942ED00D382E43D7B536EC2C2'
    }
    $items = @(Get-ChildItem -LiteralPath $saved -Force)
    if ($items.Count -ne 4 -or (Test-LocalPath "$release.pending" -AllowMissing)) { throw 'Incomplete transition' }
    foreach ($item in $items) {
        if ($item.PSIsContainer -or $item.Name -cnotin $expected.Keys -or
            (Get-LocalDigest $item.FullName) -cne $expected[$item.Name]) { throw 'Backup mismatch' }
    }
    $original = [IO.File]::ReadAllBytes("$saved\original.xml")
    if ((Get-ByteDigest $original) -cne $expected['original.xml']) { throw 'Original XML' }

    # 7M used the preserved predecessor XML and Name:UPPERCASE_SHA rows,
    # sorted with Sort-Object Name. There is no trailing newline after row 36.
    $script:stage = 'OfficeAssist production markers'
    $null = Test-LocalPath "$state\submissions"
    $markers = @(Get-ChildItem -LiteralPath "$state\submissions" -Force | Sort-Object Name)
    if ($markers.Count -ne 36) { throw 'Marker count' }
    $rows = foreach ($marker in $markers) {
        if ($marker.PSIsContainer) { throw 'Marker type' }
        $marker.Name + ':' + (Get-LocalDigest $marker.FullName)
    }
    $lf = [string][char]10
    [ordered]@{
        sid = $sid
        payload_sha256 = $tree.digest
        intent_sha256 = $intentDigest
        proof_sha256 = $meta['upgrade-verified.json']
        owner_sha256 = $intent.owner_hash
        holds_sha256 = $holds
        markers = $markers.Count
        original_xml_markers_sha256 = Get-TextDigest ($utf8.GetString($original) + $lf + ($rows -join $lf))
    }
}

function Read-DispatcherSnapshot {
    $script:stage = 'installed configuration'
    $configPath = "$release\low-token\config.json"
    $null = Test-LocalPath $configPath
    $bytes = [IO.File]::ReadAllBytes($configPath)
    $configHash = Get-ByteDigest $bytes
    # Never follow a path from unrecognized configuration bytes.
    if ($configHash -cne $expectedConfig) { throw 'Drift' }
    $config = $utf8.GetString($bytes) | ConvertFrom-Json
    $rooms = @($config.destinations)
    if ($config.expected_machine -cne $machine -or $config.expected_sid -cne $sid -or
        $config.state_directory -ine $state) { throw 'Binding' }
    if ($office) {
        $script:stage = 'OfficeAssist dispatcher binding'
        if ($config.dispatcher_task_id -cne $env:CODEX_THREAD_ID -or $rooms.Count -ne 3) { throw 'Binding' }
    } else {
        if ($rooms.Count -ne 1 -or $rooms[0].machine -cne $machine) { throw 'Binding' }
        $legacy = Test-LocalPath $config.cli_path -AllowMissing
        $script:stage = 'installed release and submission evidence'
        $inventory = Get-Inventory $release -Release
        $markers = Get-Inventory "$state\submissions"
        $previous = Get-LocalDigest "$state\last-cli-result.json"
    }
    $script:stage = 'production journal'
    $journal = Get-LocalDigest "$state\journal.json"
    $script:stage = 'registered Store CLI'
    $cli = Read-StoreCli
    $script:stage = 'registered task'
    $task = $folder.GetTask($taskName)
    if ($office) {
        # Match Phase 7N's exported text, not a serialization of the DOM.
        $text = Export-ScheduledTask -TaskPath '\' -TaskName $taskName
        if ($task.Enabled -ne $false -or $task.GetInstances(0).Count -ne 0) { throw 'Task activity' }
    } else { $text = [string]$task.Xml }
    $security = [string]$task.GetSecurityDescriptor(7)
    if ($task.Path -cne ('\' + $taskName) -or [string]::IsNullOrWhiteSpace($security) -or
        $text.Length -gt 16384 -or $text -match '<!DOCTYPE') { throw 'Unexpected task' }
    $doc = [Xml.XmlDocument]::new()
    $doc.XmlResolver = $null
    $doc.LoadXml($text)
    $principal = [string]$doc.Task.Principals.Principal.UserId
    if ($principal -cne $sid -and $principal -ine $identity.Name) { throw 'Task principal' }
    $settings = $doc.Task.Settings
    $trigger = $doc.Task.Triggers.TimeTrigger
    $observed = [ordered]@{
        machine = $machine
        release = $config.release
        dispatcher = $config.dispatcher_task_id
        elevated = $elevated
        task = $task.Name
        enabled = $task.Enabled
        instances = $task.GetInstances(0).Count
        execution_seconds = [Xml.XmlConvert]::ToTimeSpan($settings.ExecutionTimeLimit).TotalSeconds
        interval_seconds = [Xml.XmlConvert]::ToTimeSpan($trigger.Repetition.Interval).TotalSeconds
        overlap = [string]$settings.MultipleInstancesPolicy
        trigger_override = ($doc.Task.Triggers.GetElementsByTagName('ExecutionTimeLimit').Count -ne 0)
        xml_sha256 = Get-TextDigest $text
        descriptor_sha256 = Get-TextDigest $security
        config_sha256 = $configHash
        journal_sha256 = $journal
        cli_package = $cli.package
        cli_sha256 = $cli.digest
        cli_signer = $cli.signer
        cli_signature_valid = $cli.valid
    }
    if ($office) {
        if ($settings.Enabled -cne 'false' -or $observed.enabled -ne $false -or $observed.instances -ne 0) {
            throw 'Not disabled'
        }
        $observed.cli_identity = $cli.identity
        $observed += Read-OfficeEvidence $observed $config
    } else {
        $observed += [ordered]@{
            sid_sha256 = Get-TextDigest $sid
            owner = $config.owner
            generation = $config.generation
            inventory_sha256 = $inventory.digest
            manager_pin_sha256 = $config.manager_sha256
            cli_pin_sha256 = $config.cli_sha256
            cli_present = $legacy
            markers = $markers.count
            markers_sha256 = $markers.digest
            previous_sha256 = $previous
            destination = $rooms[0].project_room
            destination_task_id = $rooms[0].task_id
            destination_count = $rooms.Count
        }
    }
    [ordered]@{
        observed = $observed
        xml_base64 = [Convert]::ToBase64String($utf8.GetBytes($text))
        config_base64 = [Convert]::ToBase64String($bytes)
    } | ConvertTo-Json -Compress -Depth 4
}

try {
    $machine = [Environment]::MachineName
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $sid = $identity.User.Value
    $elevated = [Security.Principal.WindowsPrincipal]::new($identity).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
    $office = $machine -ceq 'OFFICEASSIST'
    if ((!$office -and $machine -cne 'WES-VIDEOEDITOR') -or $elevated -or !$([Environment]::Is64BitProcess) -or
        $PSVersionTable.PSVersion.ToString(2) -cne '5.1') { throw 'Wrong context' }
    $base = [IO.Path]::Combine([Environment]::GetFolderPath('UserProfile'), 'AppData\Local\BuyYourHome\PRMessaging\low-token')
    if ($office) {
        $stage = 'OfficeAssist account and dispatcher thread'
        if ($sid -cne 'S-1-5-21-2400897705-814644915-876046736-1010' -or
            $identity.Name -ine 'OfficeAssist\OfficeAssistLogin' -or
            $env:CODEX_THREAD_ID -cne '01a09d84-a309-7591-a790-e770fcb53dee') { throw 'Identity' }
        $release = "$base\releases\0.4.16"
        $expectedConfig = '8F24B05DA3337BB6E1F53820E2DC8EC1B1358D2A7BBF3865622D975C9728A881'
    } else {
        $release = "$base\releases\0.4.7"
        $expectedConfig = '81823100880909907F70F1801D1CA3FE5BB31FB15A5D34383A09631461966103'
    }
    $state = "$base\production"
    $taskName = 'BYH PR Messaging Worker - ' + $machine
    $stage = 'local comparison code'
    $node = (Get-Command node.exe -CommandType Application | Select-Object -First 1).Source
    $child = "$PSScriptRoot\inspect-dispatcher.cjs"
    $hostReader = "$PSScriptRoot\DesktopHost.ps1"
    $hostReaderHash = Get-LocalDigest $hostReader
    $nodeHash = Get-LocalDigest $node
    $childHash = Get-LocalDigest $child
    $stage = 'local scheduler connection'
    $scheduler = New-Object -ComObject Schedule.Service
    $scheduler.Connect()
    $folder = $scheduler.GetFolder('\')
    $snapshot = Read-DispatcherSnapshot
    $stage = 'offline comparison'
    if ((Get-LocalDigest $child) -cne $childHash -or (Get-LocalDigest $node) -cne $nodeHash) { throw 'Changed comparator' }
    $summary = @($snapshot | & $node $child 2>$null)
    $code = $LASTEXITCODE
    # Only inspect local prerequisites. Never attach a proxy, start a server,
    # open a room or treat a successful inventory as a verified connection.
    $stage = 'local Desktop prerequisite'
    if ((Get-LocalDigest $hostReader) -cne $hostReaderHash) { throw 'Changed host check' }
    . $hostReader
    $control = 'DesktopControlUnavailable'
    $desktopHostEvidence = $heldCli = $null
    try {
        $null = Get-PrControlPath
        $control = 'DesktopHostUnverified'
        $observedCli = ($snapshot | ConvertFrom-Json).observed
        $cliPath = "C:\Program Files\WindowsApps\$($observedCli.cli_package)\app\resources\codex.exe"
        $heldCli = [IO.File]::Open($cliPath,'Open','Read','Read')
        if ((Get-FileHash -InputStream $heldCli).Hash -ine $observedCli.cli_sha256) { throw 'Changed CLI' }
        $desktopHostEvidence = Get-PrDesktopHost ([pscustomobject]@{
            expected_sid=$sid; expected_machine=$machine; cli_path=$cliPath
            cli_sha256=$observedCli.cli_sha256; cli_package_full_name=$observedCli.cli_package
        })
        $control = 'HostMatchedConnectionUntested'
    } catch {
        if ($_.Exception.Message -ceq 'Changed CLI') { throw }
    } finally {
        try { if ($desktopHostEvidence) { Close-PrDesktopHost $desktopHostEvidence } }
        finally { if ($heldCli) { $heldCli.Dispose() } }
    }
    $after = Read-DispatcherSnapshot
    $stage = 'post-check'
    if ($snapshot -cne $after -or (Get-LocalDigest $hostReader) -cne $hostReaderHash -or (Get-LocalDigest $child) -cne $childHash -or
        (Get-LocalDigest $node) -cne $nodeHash) { throw 'Changed evidence' }
    $stage = 'comparison result'
    if ($summary.Count -ne 1 -or $summary[0] -notmatch '^\s*\{' -or
        $summary[0] -match 'xml_base64|config_base64|<Task') { throw 'Invalid result' }
    $report = $summary[0] | ConvertFrom-Json
    if ($code -ne 0 -or $report.status -cne 'Compared') {
        # Map known failure groups to fixed labels. Never relay child errors.
        foreach ($blocker in $report.blockers) {
            if ($blocker -isnot [string]) { continue }
            switch -Regex ($blocker) {
                '/cli_' { $stage = 'registered CLI comparison'; break }
                '/(xml_|descriptor_|execution_|interval_|trigger_|instances|enabled|task)' { $stage = 'task comparison'; break }
                '/(journal_|markers|holds_|original_xml_)' { $stage = 'journal, marker or hold comparison'; break }
                '/(intent_|owner_|proof_|payload_|inventory_)' { $stage = 'installation proof comparison'; break }
                '/(candidate|rollback)' { $stage = 'disabled transition comparison'; break }
            }
        }
        throw 'Blocked'
    }
    if ($report.status -isnot [string] -or $report.authority -isnot [string] -or $report.authority -cne 'None' -or
        $report.blockers -isnot [array] -or $report.blockers.Count -ne 0) { throw 'Unverified result' }
    foreach ($key in 'approved','enabled','rollback_enabled','service_restored') {
        if ($report.$key -isnot [bool] -or $report.$key) { throw 'Unsafe result' }
    }
    $report | Add-Member NoteProperty desktop_control $control
    $report | Add-Member NoteProperty activation_verified $false
    $report | ConvertTo-Json -Depth 6 -Compress
    exit 0
} catch {
    # Avoid echoing command arguments, machine paths, private XML or config.
    [Console]::Error.WriteLine("Dispatcher inspection blocked at $stage.")
    exit 1
}
