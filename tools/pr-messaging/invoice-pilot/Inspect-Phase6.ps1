# Local evidence only. No version probe, queue connection, task changes or dispatcher invocation.
$ErrorActionPreference='Stop'
if($PSVersionTable.PSVersion.Major -ne 5 -or $env:COMPUTERNAME -cne 'OFFICEASSIST'){throw 'Use Windows PowerShell 5.1 on OFFICEASSIST'}
$who=[Security.Principal.WindowsIdentity]::GetCurrent()
if($who.User.Value -cne 'S-1-5-21-2400897705-814644915-876046736-1010' -or
   ([Security.Principal.WindowsPrincipal]::new($who)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Wrong identity'}
function Assert-LocalPath($p){
    if($p -notlike 'C:\*'){throw 'Local path required'}
    while($p){
        if((Get-Item -LiteralPath $p -Force).Attributes -band 1024){throw 'Reparse point'}
        $p=Split-Path -Parent $p
    }
}
function Read-Hash($p){
    Assert-LocalPath $p
    (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash
}
function Get-VersionDigest($value){
    $b=[Text.Encoding]::UTF8.GetBytes(($value|ConvertTo-Json -Depth 30 -Compress))
    $sha=[Security.Cryptography.SHA256]::Create()
    try{[BitConverter]::ToString($sha.ComputeHash($b)).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
function Assert-Disabled {
    $t=@(Get-ScheduledTask -TaskPath '\' -TaskName 'BYH PR Messaging Worker - OFFICEASSIST')
    if($t.Count -ne 1 -or [string]$t[0].State -cne 'Disabled' -or $t[0].Settings.Enabled -ne $false){throw 'Task drift'}
}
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
Assert-Disabled
$base=Join-Path $env:LOCALAPPDATA 'BuyYourHome\PRMessaging\low-token'
$pkg=Join-Path $base 'releases\0.4.15\low-token'
$state=Join-Path $base 'production'
$files=@("$pkg\config.json","$pkg\holds.json","$state\journal.json","$state\last-cli-result.json")
$before=@($files|ForEach-Object {Read-Hash $_})
if($before[0] -cne '12C2CB716DA889C1B90BF34535EEECAA232E262DCAF34FB22F4FD53964F35257' -or
   $before[1] -cne '62D75169B867BFD6D5C61B9E8F209FDE972D7B5A6C47EA692F75D2E9CBAF3FEA' -or
   $before[2] -cne '3DC529495B27595C8328BA3011A465504F90F079E77E083464EC8EA6C7F69B5A'){throw 'Installed evidence drift'}
$cfg=Get-Content -LiteralPath $files[0] -Raw -Encoding UTF8|ConvertFrom-Json
if($cfg.state_directory -ine $state -or $cfg.release -cne '0.4.15' -or (Test-Path -LiteralPath $cfg.cli_path)){throw 'Production pin drift'}
$journal=Get-Content -LiteralPath $files[2] -Raw -Encoding UTF8|ConvertFrom-Json
$e=@($journal.entries|Where-Object attempt_id -CEQ 'lt-785d0632b11d428481c2ba172bf04e4c')
if($e.Count -ne 1 -or $e[0].phase -cne 'planned'){throw 'Plan drift'}
$last=Get-Content -LiteralPath $files[3] -Raw -Encoding UTF8|ConvertFrom-Json
if(!$last.message_id -or !$last.attempt_id -or !$last.thread_id -or $last.message_id -ieq $e[0].message_id -or
   $last.attempt_id -ieq $e[0].attempt_id){throw 'Prior result conflict'}
$name='OpenAI.Codex_26.1215.5372.0_x64__2p2nqsd0c76g0'
function Assert-Registration {
    $app=@(Get-AppxPackage -Name OpenAI.Codex)
    if($app.Count -ne 1 -or $app[0].PackageFullName -cne $name -or $app[0].InstallLocation -cne "C:\Program Files\WindowsApps\$name" -or
       $app[0].IsDevelopmentMode -or [string]$app[0].Status -cne 'Ok' -or [string]$app[0].SignatureKind -cne 'Store'){throw 'Store drift'}
    $m=(Get-AppxPackageManifest -Package $name).Package.Identity
    if($m.Name -cne 'OpenAI.Codex' -or $m.Version -cne '26.1215.5372.0' -or $m.ProcessorArchitecture -cne 'x64' -or
       $m.Publisher -cne 'CN=50BDFD77-8903-4850-9FFE-6E8522F64D5B'){throw 'Manifest drift'}
}
Assert-Registration
$exe="C:\Program Files\WindowsApps\$name\app\resources\codex.exe"
Assert-LocalPath $exe
$file=[IO.File]::Open($exe,'Open','Read','Read')
try{
    $identity=Get-LtFileIdentity $file
    $sig=Get-AuthenticodeSignature -LiteralPath $exe
    $digest=(Get-FileHash -InputStream $file).Hash
    if($file.Length -ne 405880112 -or $digest -cne 'EEC68E349BE489DAE916A63C8D63DED1E5ED4467D8938672F48FD8FCD3F47E57' -or
       [string]$sig.Status -cne 'Valid' -or $sig.SignerCertificate.Thumbprint -cne '1D47A8C0157255558C70884B5C748AE544424FAC'){throw 'CLI drift'}
    Assert-Registration
    Assert-Disabled
    $after=@($files|ForEach-Object {Read-Hash $_})
    if(($before -join ',') -cne ($after -join ',') -or (Read-Hash $exe) -cne $digest){throw 'Evidence changed'}
    $fresh=[IO.File]::Open($exe,'Open','Read','Read')
    try{if((Get-LtFileIdentity $fresh) -cne $identity){throw 'CLI changed'}}finally{$fresh.Dispose()}
    [ordered]@{inspection='ReadOnly';approved=$false;identity=$identity;entry=(Get-VersionDigest $e[0]);previous=$before[3]
        oldCli=$cfg.cli_sha256;cli=$digest;package=$name;utc=[datetime]::UtcNow.ToString('o')}|ConvertTo-Json -Compress
}finally{$file.Dispose()}
