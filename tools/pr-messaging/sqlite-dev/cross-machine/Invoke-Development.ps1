[CmdletBinding()]
param(
 [Parameter(Mandatory)][ValidateSet('Offline','HostWVE','ClientOA')][string]$Mode,
 [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{64}$')][string]$ManifestSha256,
 [string]$RunId,
 [string]$NodePath,
 [string]$NodeSha256,
 [switch]$ApprovedTest
)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if($PSVersionTable.PSVersion.Major -lt 7){throw 'Requires PowerShell 7'}
$root=Split-Path $PSScriptRoot
$manifest=Join-Path $PSScriptRoot 'SHA256SUMS'
if((Get-FileHash -LiteralPath $manifest).Hash -ne $ManifestSha256){throw 'Manifest mismatch'}
foreach($entry in Get-Content -LiteralPath $manifest){
 if($entry -cnotmatch '^([A-F0-9]{64})  ((?:cross-machine/)?[a-zA-Z0-9._-]+)$'){throw 'Invalid inventory'}
 $target=Join-Path $root $Matches[2]
 if((Get-FileHash -LiteralPath $target).Hash -cne $Matches[1]){throw "Package drift $target"}
}
. (Join-Path $PSScriptRoot 'Read-PipeFrame.ps1')
$remote=$Mode -ne 'Offline'
if($remote){
 if(!$ApprovedTest -or !$IsWindows){throw 'Separate Windows development test approval required'}
 $me=[Security.Principal.WindowsIdentity]::GetCurrent()
 if([Security.Principal.WindowsPrincipal]::new($me).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Use normal identity'}
 $hostSid='S-1-5-21-1521029673-3171984744-1536701252-1005'
 $oaSid='S-1-5-21-1521029673-3171984744-1536701252-1011'
 if($Mode -eq 'HostWVE'){
  if($env:COMPUTERNAME -ne 'WES-VIDEOEDITOR' -or $me.User.Value -ne $hostSid -or $RunId){throw 'Host context mismatch'}
  if([Security.Principal.NTAccount]::new('WES-VIDEOEDITOR','PRMsg-OfficeAssist').Translate([Security.Principal.SecurityIdentifier]).Value -ne $oaSid){throw 'Transport mapping mismatch'}
 }elseif($env:COMPUTERNAME -ne 'OFFICEASSIST' -or $me.User.Value -ne 'S-1-5-21-2400897705-814644915-876046736-1010' -or $RunId -cnotmatch '^[a-f0-9]{32}$'){throw 'Client context mismatch'}
 if($NodePath -notmatch '^[A-Za-z]:\\.+\\node\.exe$' -or $NodeSha256 -notmatch '^[A-F0-9]{64}$'){throw 'Approved local Node path and digest required'}
 if((Get-AuthenticodeSignature -LiteralPath $NodePath).Status -ne 'Valid'){throw 'Invalid signature'}
}else{
 $NodePath=(Get-Command node.exe -CommandType Application|Select-Object -First 1).Source
 $NodeSha256=(Get-FileHash -LiteralPath $NodePath).Hash
}
if($Mode -ne 'ClientOA'){$RunId=[guid]::NewGuid().ToString('N')}
$name="BYH-Dev-SQLite-$RunId"
$deadline=[Threading.CancellationTokenSource]::new([timespan]::FromMinutes(5))
$token=$deadline.Token
$children=[Collections.Generic.List[Diagnostics.Process]]::new()
function Start-FixtureRole([string]$Role){
 $token.ThrowIfCancellationRequested()
 if((Get-FileHash -LiteralPath $NodePath).Hash -ne $NodeSha256){throw 'Runtime drift'}
 $info=[Diagnostics.ProcessStartInfo]::new()
 $info.FileName=$NodePath
 $info.UseShellExecute=$false
 $info.CreateNoWindow=$true
 $info.RedirectStandardInput=$true
 $info.RedirectStandardOutput=$true
 $info.WorkingDirectory=$PSScriptRoot
 $null=$info.Environment.Remove('NODE_OPTIONS')
 $null=$info.Environment.Remove('NODE_PATH')
 foreach($a in 'bridge.cjs',$Role,$RunId){$info.ArgumentList.Add($a)}
 $p=[Diagnostics.Process]::Start($info)
 $children.Add($p)
 return $p
}
function Read-ChildFrame($Reader){
 $line=$Reader.ReadLineAsync($token).AsTask().GetAwaiter().GetResult()
 if(!$line -or $line.Length -gt 16384){throw 'Unexpected end or oversized frame'}
 return $line
}
function Send-Frame($Writer,[string]$Frame){
 $token.ThrowIfCancellationRequested()
 if(!$Writer.WriteLineAsync($Frame).Wait(5000)){throw 'Write timeout'}
}
function Finish-Role($Process){
 $summary=(Read-ChildFrame $Process.StandardOutput|ConvertFrom-Json -AsHashtable).summary
 if(!$summary -or !$Process.WaitForExit(5000) -or $Process.ExitCode){throw 'Child did not finish cleanly'}
 return $summary
}
$pipe=$null
$authority=$null
$client=$null
$observed="SIMULATED"
try{
 if($Mode -ne 'ClientOA'){
  $hostRole=if($remote){"host"}else{"offline"}
  $authority=Start-FixtureRole $hostRole
  $ready=Read-ChildFrame $authority.StandardOutput|ConvertFrom-Json -AsHashtable
  if(!$ready.ready){throw 'No authority'}
  Write-Host "Disposable fixture $($ready.dir)"
 }
 if($Mode -eq 'HostWVE'){
  $security=[IO.Pipes.PipeSecurity]::new()
  $security.SetAccessRuleProtection($true,$false)
  foreach($sid in $hostSid,$oaSid){
   $rights=if($sid -eq $hostSid){'FullControl'}else{'ReadWrite'}
   $security.AddAccessRule([IO.Pipes.PipeAccessRule]::new([Security.Principal.SecurityIdentifier]::new($sid),$rights,'Allow'))
  }
  $pipe=[IO.Pipes.NamedPipeServerStreamAcl]::Create($name,'InOut',1,'Byte',([IO.Pipes.PipeOptions]::Asynchronous -bor [IO.Pipes.PipeOptions]::FirstPipeInstance),4096,4096,$security)
  $actual=[IO.Pipes.PipesAclExtensions]::GetAccessControl($pipe)
  if($actual.GetSecurityDescriptorSddlForm('Access') -cne $security.GetSecurityDescriptorSddlForm('Access')){throw 'Unexpected pipe ACL'}
  Write-Host "READY run=$RunId maximum lifetime 300 seconds"
  $null=$pipe.WaitForConnectionAsync($token).GetAwaiter().GetResult()
 }elseif($Mode -eq 'ClientOA'){
  $pipe=[IO.Pipes.NamedPipeClientStream]::new('WES-VIDEOEDITOR',$name,[IO.Pipes.PipeAccessRights]::ReadWrite,[IO.Pipes.PipeOptions]::Asynchronous,[Security.Principal.TokenImpersonationLevel]::Identification,[IO.HandleInheritability]::None)
  $pipe.Connect(7000)
 }
 if($pipe){
  # Network reads use bounded bytes and an explicit LF delimiter.
  $writer=[IO.StreamWriter]::new($pipe,[Text.UTF8Encoding]::new($false))
  $writer.NewLine=[string][char]10
  $writer.AutoFlush=$true
 }
 foreach($role in 'sender','collector'){
  if($Mode -ne 'HostWVE'){$client=Start-FixtureRole $role}
  $count=if($role -eq 'sender'){3}else{4}
  for($i=0;$i -lt $count;$i++){
   if($Mode -eq 'HostWVE'){
    $line=Read-PipeFrame $pipe $token
    $peer=@{}
    $pipe.RunAsClient([IO.Pipes.PipeStreamImpersonationWorker]{
     $identity=[Security.Principal.WindowsIdentity]::GetCurrent($true)
     try{$peer.sid=$identity.User.Value}finally{$identity.Dispose()}
    })
    if($peer.sid -cne $oaSid){throw 'Unauthorized transport'}
    $observed=$peer.sid
   }else{$line=Read-ChildFrame $client.StandardOutput}
   if($Mode -eq 'ClientOA'){
    Send-Frame $writer $line
    $reply=Read-PipeFrame $pipe $token
   }else{
    Send-Frame $authority.StandardInput (@{observed=$observed;wire=$line}|ConvertTo-Json -Compress)
    $reply=Read-ChildFrame $authority.StandardOutput
   }
   if($Mode -eq 'HostWVE'){Send-Frame $writer $reply}else{Send-Frame $client.StandardInput $reply}
  }
  if($client){$result=Finish-Role $client;Write-Host "$role $($result.code) $($result.id)";if($role -eq 'collector'){$result|ConvertTo-Json -Compress}}
 }
 if($authority){
  $summary=Finish-Role $authority
  if(!$remote){
   if($summary.digest -cne $result.digest -or $summary.attempt -cne $result.id){throw 'Receipt mismatch'}
   $summary.transportSid='SIMULATED'
  }
  $summary|ConvertTo-Json -Compress
 }
}finally{
 if($null -ne $pipe){$pipe.Dispose();Write-Host 'Test pipe disposed'}
 foreach($p in $children){if(!$p.HasExited){$p.StandardInput.Close();if(!$p.WaitForExit(3000)){$p.Kill()}};$p.Dispose()}
 $deadline.Dispose()
}
