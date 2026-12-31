# Read-only host evidence. The caller retains Open-LtVerifiedCli throughout
# this check and must independently correlate the connected server PID.
function Initialize-PrHostReader {
    if ('Byh.PrMessaging.DesktopHost017' -as [type]) { return }
    [Threading.Monitor]::Enter([AppDomain]::CurrentDomain)
    try {
        if ('Byh.PrMessaging.DesktopHost017' -as [type]) { return }
        Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using Microsoft.Win32.SafeHandles;
namespace Byh.PrMessaging {
 public static class DesktopHost017 {
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern SafeFileHandle CreateFile(string path,uint access,uint share,IntPtr sa,uint disposition,uint flags,IntPtr template);
    [DllImport("kernel32.dll", SetLastError=true)]
    static extern bool GetFileInformationByHandleEx(SafeFileHandle file,int type,[Out] byte[] data,uint length);
    [DllImport("advapi32.dll")]
    static extern uint GetSecurityInfo(SafeFileHandle file,int type,uint flags,out IntPtr owner,IntPtr group,out IntPtr dacl,IntPtr sacl,out IntPtr descriptor);
    [DllImport("advapi32.dll")]
    static extern uint GetSecurityDescriptorLength(IntPtr descriptor);
    [DllImport("kernel32.dll")] static extern IntPtr LocalFree(IntPtr p);
    [DllImport("advapi32.dll",SetLastError=true)]
    static extern bool OpenProcessToken(IntPtr process,uint access,out IntPtr token);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    [DllImport("kernel32.dll",CharSet=CharSet.Unicode)]
    static extern int GetPackageFullName(IntPtr process, ref uint length, StringBuilder name);
    [DllImport("shell32.dll", CharSet=CharSet.Unicode,SetLastError=true)]
    static extern IntPtr CommandLineToArgvW(string command, out int count);
    public static string[] Split(string command) {
        int count;
        IntPtr p=CommandLineToArgvW(command,out count);
        if (p==IntPtr.Zero) throw new Win32Exception();
        try {
            string[] result=new string[count];
            for(int i=0;i<count;i++) result[i]=Marshal.PtrToStringUni(Marshal.ReadIntPtr(p,i*IntPtr.Size));
            return result;
        } finally { LocalFree(p); }
    }
    public static string Owner(IntPtr process) {
        IntPtr token;
        if (!OpenProcessToken(process,8,out token)) throw new Win32Exception();
        try { using (var identity=new WindowsIdentity(token)) return identity.User.Value; }
        finally { CloseHandle(token); }
    }
    public static string Package(IntPtr process) {
        uint length=256;
        var name=new StringBuilder((int)length);
        if (GetPackageFullName(process,ref length,name)!=0) throw new InvalidOperationException();
        return name.ToString();
    }
    static void CheckAcl(SafeFileHandle file,string sid) {
        IntPtr p,owner,dacl;
        if (GetSecurityInfo(file,1,5,out owner,IntPtr.Zero,out dacl,IntPtr.Zero,out p)!=0)
            throw new InvalidOperationException();
        try {
            if (owner==IntPtr.Zero || dacl==IntPtr.Zero || p==IntPtr.Zero) throw new InvalidOperationException();
            byte[] bytes=new byte[GetSecurityDescriptorLength(p)];
            Marshal.Copy(p,bytes,0,bytes.Length);
            var sd=new RawSecurityDescriptor(bytes,0);
            if (sd.Owner.Value!=sid || sd.DiscretionaryAcl==null) throw new InvalidOperationException();
            foreach (GenericAce entry in sd.DiscretionaryAcl) {
                if ((entry.AceFlags & AceFlags.InheritOnly)!=0) continue;
                var ace=entry as QualifiedAce;
                if (ace==null || ace.IsCallback) throw new InvalidOperationException();
                if (ace.AceQualifier==AceQualifier.AccessDenied) continue;
                if (ace.AceQualifier!=AceQualifier.AccessAllowed) throw new InvalidOperationException();
                string who=ace.SecurityIdentifier.Value;
                // Generic write/all, change permissions/owner, delete, create or alter.
                if (who!=sid && who!="S-1-5-18" && who!="S-1-5-32-544" &&
                    (ace.AccessMask & 0x500d0156)!=0) throw new InvalidOperationException();
            }
        } finally { LocalFree(p); }
    }
    public static string FileId(SafeFileHandle file) {
        byte[] id=new byte[24];
        if (!GetFileInformationByHandleEx(file,18,id,24)) throw new Win32Exception();
        for(int i=8;i<24;i++) if(id[i]!=0) return BitConverter.ToString(id);
        throw new InvalidOperationException();
    }
    public static string PathId(string path,bool socket,string sid) {
        // FILE_FLAG_OPEN_REPARSE_POINT and FILE_FLAG_BACKUP_SEMANTICS.
        // Metadata only. Never open the endpoint as a stream or follow a link.
        using(var file=CreateFile(path,0x20080,7,IntPtr.Zero,3,0x02200000,IntPtr.Zero)) {
            if (file.IsInvalid) throw new Win32Exception();
            byte[] tag=new byte[8];
            if (!GetFileInformationByHandleEx(file,9,tag,8)) throw new Win32Exception();
            uint mask=BitConverter.ToUInt32(tag,0)&0x410;
            if (socket ? mask!=0x400 || BitConverter.ToUInt32(tag,4)!=0x80000023U : mask!=0x10)
                throw new InvalidOperationException();
            CheckAcl(file,sid);
            return FileId(file);
        }
    }
 }
}
'@
    } finally { [Threading.Monitor]::Exit([AppDomain]::CurrentDomain) }
}

function Get-PrControlPath {
    $profilePath = [Environment]::GetFolderPath('UserProfile')
    $homePath = [IO.Path]::Combine($profilePath,'.codex')
    $directory = [IO.Path]::Combine($homePath,'app-server-control')
    $socket = [IO.Path]::Combine($directory,'app-server-control.sock')
    if ($profilePath -cnotmatch '^[a-zA-Z]:\\Users\\[^\\]+$' -or $env:USERPROFILE -ine $profilePath -or
        [IO.Path]::GetFullPath($socket) -cne $socket -or [IO.DriveInfo]::new($socket.Substring(0,3)).DriveType -ne 'Fixed') {
        throw 'DesktopControlUnavailable'
    }
    foreach ($scope in 'Process','User','Machine') {
        if ([Environment]::GetEnvironmentVariable('CODEX_HOME',$scope)) { throw 'DesktopControlUnavailable' }
    }
    foreach ($dir in ([IO.Path]::GetDirectoryName($profilePath)),$profilePath,$homePath,$directory) {
        if (([IO.File]::GetAttributes($dir) -band 0x410) -ne 0x10) { throw 'DesktopControlUnavailable' }
    }
    if (([IO.File]::GetAttributes($socket) -band 0x410) -ne 0x400) { throw 'DesktopControlUnavailable' }
    [pscustomobject]@{home=$homePath;directory=$directory;socket=$socket}
}

function Get-PrControlIds($Paths,[string]$Sid) {
    $homeId = [Byh.PrMessaging.DesktopHost017]::PathId($Paths.home,$false,$Sid)
    $dirId = [Byh.PrMessaging.DesktopHost017]::PathId($Paths.directory,$false,$Sid)
    $socketId = [Byh.PrMessaging.DesktopHost017]::PathId($Paths.socket,$true,$Sid)
    return "$homeId/$dirId/$socketId"
}

function Test-PrDesktopListener([string[]]$Tokens,[string]$CliPath) {
    # Exact allowlist. No inherited transport, extra commands or settings.
    if ($Tokens.Count -lt 3 -or $Tokens[0] -ine $CliPath -or $Tokens[1] -cne 'app-server') { return $false }
    return (($Tokens.Count -eq 3 -and $Tokens[2] -ceq '--listen=unix://') -or
        ($Tokens.Count -eq 4 -and $Tokens[2] -ceq '--listen' -and $Tokens[3] -ceq 'unix://'))
}

function Get-PrHostDigest($Evidence) {
    $stream = [IO.MemoryStream]::new()
    $writer = [IO.BinaryWriter]::new($stream,[Text.UTF8Encoding]::new($false,$true))
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        foreach ($key in 'machine','sid','interactive_session','server_pid','server_start','parent_pid','parent_start',
            'package','cli_path','cli_sha256','cli_identity','codex_home','socket_path','control_ids') {
            $value = [string]$Evidence.$key
            if ([string]::IsNullOrWhiteSpace($value)) { throw 'DesktopHostChanged' }
            $writer.Write($value)
        }
        $writer.Flush()
        [BitConverter]::ToString($sha.ComputeHash($stream.ToArray())).Replace('-','').ToLowerInvariant()
    } finally { $sha.Dispose(); $writer.Dispose(); $stream.Dispose() }
}

function Assert-PrDesktopHost($HostEvidence) {
    $ErrorActionPreference = 'Stop'
    try {
        $e = $HostEvidence
        $user = [Security.Principal.WindowsIdentity]::GetCurrent()
        $current = [Diagnostics.Process]::GetCurrentProcess()
        try {
            if ($e.sid -cne $user.User.Value -or $current.SessionId -le 0 -or $current.SessionId -ne $e.interactive_session -or
                $e.machine -cne [Environment]::MachineName -or $e.session_id -cne (Get-PrHostDigest $e)) { throw 'Changed' }
        } finally { $user.Dispose(); $current.Dispose() }
        foreach ($role in 'server','parent') {
            $proc = $e.($role + '_process')
            if (!$proc -or $proc.HasExited -or $proc.Handle -ne $e.($role + '_handle') -or
                $proc.Id -ne $e.($role + '_pid') -or $proc.StartTime.ToUniversalTime().Ticks -ne $e.($role + '_start') -or
                $proc.SessionId -ne $e.interactive_session -or
                [Byh.PrMessaging.DesktopHost017]::Owner($proc.Handle) -cne $e.sid) { throw 'Changed' }
        }
        $paths = Get-PrControlPath
        if ($paths.socket -cne $e.socket_path -or $paths.home -cne $e.codex_home -or
            (Get-PrControlIds $paths $e.sid) -cne $e.control_ids -or
            $e.server_process.HasExited -or $e.parent_process.HasExited) { throw 'Changed' }
    } catch { throw 'DesktopHostChanged' }
}

function Close-PrDesktopHost($HostEvidence) {
    if (!$HostEvidence) { return }
    try { if ($HostEvidence.server_process) { $HostEvidence.server_process.Dispose() } }
    finally { if ($HostEvidence.parent_process) { $HostEvidence.parent_process.Dispose() } }
}

function Get-PrDesktopHost($Config) {
    $ErrorActionPreference = 'Stop'
    $server = $parent = $null
    $reason = 'DesktopControlUnavailable'
    try {
        $paths = Get-PrControlPath
        Initialize-PrHostReader
        $controls = Get-PrControlIds $paths $Config.expected_sid
        $reason = 'DesktopHostUnverified'
        $current = [Diagnostics.Process]::GetCurrentProcess()
        $user = [Security.Principal.WindowsIdentity]::GetCurrent()
        try {
            $session = $current.SessionId
            if ($session -le 0 -or $user.User.Value -cne $Config.expected_sid -or
                $Config.expected_machine -cne [Environment]::MachineName -or
                $Config.cli_package_full_name -cnotmatch '^OpenAI\.Codex_[0-9]+(?:\.[0-9]+){3}_x64__2p2nqsd0c76g0\z' -or
                $Config.cli_sha256 -cnotmatch '^[0-9a-fA-F]{64}\z') { throw 'Identity' }
        } finally { $current.Dispose(); $user.Dispose() }
        $app = "C:\Program Files\WindowsApps\$($Config.cli_package_full_name)\app"
        if ($Config.cli_path -cne "$app\resources\codex.exe") { throw 'Package' }
        $rows = @(Get-CimInstance Win32_Process -Filter "Name='codex.exe' AND SessionId=$session" -OperationTimeoutSec 3)
        $matchesFound = @()
        foreach ($row in $rows) {
            if (!$row.CommandLine -or !$row.ExecutablePath) { throw 'Unknown process' }
            $tokens = [Byh.PrMessaging.DesktopHost017]::Split($row.CommandLine)
            if ($tokens.Count -lt 2 -or $tokens[1] -cne 'app-server') { continue }
            if ($row.ExecutablePath -ine $Config.cli_path -or !(Test-PrDesktopListener $tokens $Config.cli_path)) {
                throw 'Listener'
            }
            $matchesFound += $row
        }
        if ($matchesFound.Count -ne 1) { throw 'Ambiguous' }
        $row = $matchesFound[0]
        $server = [Diagnostics.Process]::GetProcessById($row.ProcessId)
        $parent = [Diagnostics.Process]::GetProcessById($row.ParentProcessId)
        $serverHandle = $server.Handle
        $parentHandle = $parent.Handle
        $serverStart = $server.StartTime.ToUniversalTime().Ticks
        $parentStart = $parent.StartTime.ToUniversalTime().Ticks
        if ($server.MainModule.FileName -ine $Config.cli_path -or $parent.MainModule.FileName -ine "$app\ChatGPT.exe" -or
            $parentStart -ge $serverStart -or [Math]::Abs($serverStart - $row.CreationDate.ToUniversalTime().Ticks) -gt 9 -or
            [Byh.PrMessaging.DesktopHost017]::Package($parentHandle) -cne $Config.cli_package_full_name) { throw 'Process' }
        $cli = [IO.File]::Open($Config.cli_path,'Open','Read','Read')
        try { $cliIdentity = [Byh.PrMessaging.DesktopHost017]::FileId($cli.SafeFileHandle) } finally { $cli.Dispose() }
        $e = [pscustomobject]@{
            machine=$Config.expected_machine; sid=$Config.expected_sid; interactive_session=$session
            package=$Config.cli_package_full_name; cli_path=$Config.cli_path
            cli_sha256=$Config.cli_sha256.ToLowerInvariant(); cli_identity=$cliIdentity
            server_pid=$server.Id; server_start=$serverStart; server_process=$server; server_handle=$serverHandle
            parent_pid=$parent.Id; parent_start=$parentStart; parent_process=$parent; parent_handle=$parentHandle
            codex_home=$paths.home; socket_path=$paths.socket; control_ids=$controls; session_id=$null
        }
        $e.session_id = Get-PrHostDigest $e
        Assert-PrDesktopHost $e
        return $e
    } catch {
        if ($server) { $server.Dispose() }
        if ($parent) { $parent.Dispose() }
        throw $reason
    }
}
