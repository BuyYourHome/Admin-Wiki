# A lock observation is a point-in-time guard, never evidence of room readiness.
# Call again immediately before the one permitted activation. Keep the verified
# CLI handle from the package or isolated worker open throughout both samples.
function Initialize-PrSessionReader {
    if ('Byh.PrMessaging.LockedSession017' -as [type]) { return }
    [Threading.Monitor]::Enter([AppDomain]::CurrentDomain)
    try {
        if ('Byh.PrMessaging.LockedSession017' -as [type]) { return }
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace Byh.PrMessaging {
 public static class LockedSession017 {
    [DllImport("wtsapi32.dll", CharSet=CharSet.Unicode)]
    static extern bool WTSQuerySessionInformation(IntPtr server, int id, int kind, out IntPtr p, out int size);
    [DllImport("wtsapi32.dll")] static extern void WTSFreeMemory(IntPtr p);
    // x64 WTSINFOEXW level 1 starts at offset 8 (aligned union). Windows 7
    // and Server 2008 R2 report inverted lock flags and are never accepted.
    public static bool Matches(int session, int level, int id, int state, int flags) {
        return session > 0 && level == 1 && id == session && state == 0 && flags == 0;
    }
    public static bool Locked(int session) {
        if (session <= 0 || IntPtr.Size != 8 || Environment.OSVersion.Version < new Version(6,2)) return false;
        IntPtr p = IntPtr.Zero;
        int size;
        try {
            if (!WTSQuerySessionInformation(IntPtr.Zero, session, 25, out p, out size) ||
                p == IntPtr.Zero || size < 20) return false;
            return Matches(session, Marshal.ReadInt32(p), Marshal.ReadInt32(p,8),
                Marshal.ReadInt32(p,12), Marshal.ReadInt32(p,16));
        } finally { if (p != IntPtr.Zero) WTSFreeMemory(p); }
    }
 }
}
'@
    } finally { [Threading.Monitor]::Exit([AppDomain]::CurrentDomain) }
}

function Test-PrActivationSessionLocked {
    Initialize-PrSessionReader
    $current=[Diagnostics.Process]::GetCurrentProcess()
    try { return [Byh.PrMessaging.LockedSession017]::Locked($current.SessionId) }
    finally { $current.Dispose() }
}

function Assert-PrActivationSession {
    # Require an explicit affirmative reading. A failed or partial WTS query
    # cannot authorize a visible app launch on the operator's workstation.
    $locked=Test-PrActivationSessionLocked
    if ($locked -isnot [bool] -or !$locked) { throw 'ActivationSessionNotLocked' }
}

function Test-PrLocalServer([string[]]$Tokens,[string]$CliPath) {
    if ($Tokens.Count -lt 2 -or $Tokens[0] -ine $CliPath -or $Tokens[1] -cne 'app-server') { return $false }
    foreach ($arg in $Tokens) {
        if ($arg -match '^(?:proxy|daemon|--(?:listen|remote|sock|stdio|code-mode-host)(?:=.*)?)\z') { return $false }
    }
    return $true
}

function Get-PrActivationProfile {
    foreach ($scope in 'Process','User','Machine') {
        if ($null -ne [Environment]::GetEnvironmentVariable('CODEX_HOME',$scope)) { throw 'Home override' }
    }
    $path=[Environment]::GetFolderPath('UserProfile')
    if ($env:USERPROFILE -ine $path -or $path -cnotmatch '^[a-zA-Z]:\\Users\\[^\\/:*?"<>|]+\z' -or
        [IO.Path]::GetFullPath($path) -cne $path -or
        [IO.DriveInfo]::new($path.Substring(0,3)).DriveType -ne 'Fixed') { throw 'Profile' }
    return $path
}

function Get-PrActivationAttributes([string]$Path) { [IO.File]::GetAttributes($Path) }

function Assert-PrLocalProfile {
    $ErrorActionPreference='Stop'
    try {
        $profilePath=Get-PrActivationProfile
        $homePath=[IO.Path]::Combine($profilePath,'.codex')
        $control=[IO.Path]::Combine($homePath,'app-server-control')
        foreach ($folder in ([IO.Path]::GetPathRoot($profilePath)),([IO.Path]::GetDirectoryName($profilePath)),$profilePath,$homePath) {
            if (((Get-PrActivationAttributes $folder) -band 0x410) -ne 0x10) { throw 'Directory' }
        }
        # Only a missing immediate child of a verified directory is acceptable.
        # A disappearing ancestor, inaccessible entry or broken link is ambiguous.
        try { $flags=Get-PrActivationAttributes $control } catch [IO.FileNotFoundException] { return }
        if (($flags -band 0x410) -ne 0x10) { throw 'Control directory' }
        try { $null=Get-PrActivationAttributes ([IO.Path]::Combine($control,'app-server-control.sock')) }
        catch [IO.FileNotFoundException] { return }
        throw 'Control entry exists'
    } catch { throw 'LocalProfileUnverified' }
}

# The isolated worker verifies its own registration and permit. It cannot
# replace the held file, change its pins or waive the local identity checks.
function Assert-PrIsolatedActivationCli($Config,$CliProof,[scriptblock]$VerifyCli) {
    $path=$Config.cli_path
    $package=$Config.cli_package_full_name
    $hash=$Config.cli_sha256
    $identity=$CliProof.identity
    $held=$CliProof.file
    if (!$VerifyCli -or $path -isnot [string] -or $package -isnot [string] -or
        $hash -isnot [string] -or $hash -notmatch '^[a-f0-9]{64}\z' -or
        $identity -isnot [string] -or $held -isnot [IO.FileStream] -or $held.CanWrite) {
        throw 'ActivationCliProofMismatch'
    }
    function Assert-HeldActivationCli {
        if ($Config.cli_path -isnot [string] -or $Config.cli_path -cne $path -or
            $Config.cli_package_full_name -isnot [string] -or $Config.cli_package_full_name -cne $package -or
            $Config.cli_sha256 -isnot [string] -or $Config.cli_sha256 -ine $hash -or
            $CliProof.path -isnot [string] -or $CliProof.path -cne $path -or
            $CliProof.package -isnot [string] -or $CliProof.package -cne $package -or
            $CliProof.sha256 -isnot [string] -or $CliProof.sha256 -ine $hash -or
            $CliProof.identity -isnot [string] -or $CliProof.identity -cne $identity -or
            ![object]::ReferenceEquals($held,$CliProof.file) -or !$held.CanRead -or $held.Name -cne $path -or
            [Byh.PrMessaging.DesktopHost017]::FileId($held.SafeFileHandle) -cne $identity) {
            throw 'ActivationCliProofMismatch'
        }
    }
    Assert-HeldActivationCli
    $fresh=[IO.File]::Open($path,'Open','Read','Read')
    try {
        if ($fresh.Name -cne $path -or [Byh.PrMessaging.DesktopHost017]::FileId($fresh.SafeFileHandle) -cne $identity -or
            (Get-FileHash -InputStream $fresh -Algorithm SHA256).Hash -ine $hash) {
            throw 'ActivationCliProofMismatch'
        }
        $verified=& $VerifyCli $Config $CliProof
        if ($verified -isnot [bool] -or !$verified) { throw 'ActivationCliUnverified' }
        Assert-HeldActivationCli
    } finally { $fresh.Dispose() }
}

function Get-PrActivationHost($Config,$CliProof,[scriptblock]$VerifyCli) {
    Set-StrictMode -Version Latest
    $ErrorActionPreference='Stop'
    $server=$parent=$current=$user=$null
    try {
        Assert-PrLocalProfile
        $current=[Diagnostics.Process]::GetCurrentProcess()
        $session=$current.SessionId
        $user=[Security.Principal.WindowsIdentity]::GetCurrent()
        $sid=$user.User.Value
        $package=$Config.cli_package_full_name
        $app="C:\Program Files\WindowsApps\$package\app"
        if ($Config.expected_machine -cne [Environment]::MachineName -or $sid -cne $Config.expected_sid -or
            $package -cnotmatch '^OpenAI\.Codex_[0-9]+(?:\.[0-9]+){3}_x64__2p2nqsd0c76g0\z' -or
            $Config.cli_path -cne "$app\resources\codex.exe" -or $Config.cli_sha256 -notmatch '^[a-f0-9]{64}\z' -or
            $CliProof.identity -cnotmatch '^[A-F0-9]{2}(?:-[A-F0-9]{2}){23}\z') { throw 'Binding' }
        Initialize-PrSessionReader
        if (![Byh.PrMessaging.LockedSession017]::Locked($session)) { throw 'ActivationSessionNotLocked' }
        Initialize-PrHostReader
        $row=$null
        foreach ($item in @(Get-CimInstance Win32_Process -Filter "Name='codex.exe' AND SessionId=$session" -OperationTimeoutSec 3)) {
            if (!$item.CommandLine -or !$item.ExecutablePath) { throw 'Unknown process' }
            $tokens=[Byh.PrMessaging.DesktopHost017]::Split($item.CommandLine)
            if ($tokens.Count -lt 2 -or $tokens[1] -cne 'app-server') { continue }
            if ($row -or $item.ExecutablePath -ine $Config.cli_path -or
                !(Test-PrLocalServer $tokens $Config.cli_path)) { throw 'Ambiguous host' }
            $row=$item
        }
        if (!$row) { throw 'Absent host' }
        $server=[Diagnostics.Process]::GetProcessById($row.ProcessId)
        $parent=[Diagnostics.Process]::GetProcessById($row.ParentProcessId)
        foreach ($process in $server,$parent) {
            if ($process.SessionId -ne $session -or [Byh.PrMessaging.DesktopHost017]::Owner($process.Handle) -cne $sid) {
                throw 'Session'
            }
        }
        $born=$server.StartTime.ToUniversalTime().Ticks
        $parentBorn=$parent.StartTime.ToUniversalTime().Ticks
        if ($parentBorn -ge $born -or [Math]::Abs($born-$row.CreationDate.ToUniversalTime().Ticks) -gt 9 -or
            $server.MainModule.FileName -ine $Config.cli_path -or $parent.MainModule.FileName -ine "$app\ChatGPT.exe" -or
            [Byh.PrMessaging.DesktopHost017]::Package($parent.Handle) -cne $package) { throw 'Process' }
        if ($PSBoundParameters.ContainsKey('VerifyCli')) {
            Assert-PrIsolatedActivationCli $Config $CliProof $VerifyCli
        } else {
            Assert-LtCurrentCli $Config $CliProof
        }
        $digest=Get-LtSha256 (@('PrLocalHost/v1',$Config.expected_machine,$sid,$session,$package,
            $Config.cli_sha256.ToLowerInvariant(),$CliProof.identity,$parent.Id,$parentBorn,$server.Id,$born) -join '/')
        Assert-PrLocalProfile
        if ($server.HasExited -or $parent.HasExited) { throw 'Host changed' }
        if (![Byh.PrMessaging.LockedSession017]::Locked($session)) { throw 'ActivationSessionNotLocked' }
        return $digest
    } catch {
        if ($_.Exception.Message -ceq 'LocalProfileUnverified') { throw 'LocalProfileUnverified' }
        if ($_.Exception.Message -ceq 'ActivationSessionNotLocked') { throw 'ActivationSessionNotLocked' }
        throw 'ActivationHostUnverified'
    } finally {
        foreach ($resource in $server,$parent,$current,$user) { if ($resource) { $resource.Dispose() } }
    }
}
