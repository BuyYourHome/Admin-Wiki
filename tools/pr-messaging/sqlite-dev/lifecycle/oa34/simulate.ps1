$ErrorActionPreference='Stop'
$ObservedSetup=$env:TEST_SETUP
$timer=[Diagnostics.Stopwatch]::StartNew()
$cutoff=[datetimeoffset]::UtcNow.AddMinutes(1)
$stop=$cutoff.AddMinutes(3)
$cfg=@{cli_path='fake'}
function Check-Pin {$cfg}
function Open-LtVerifiedCli {return @{file=[IO.MemoryStream]::new()}}
function Assert-LtCurrentCli {
 if(!$args[1].file.CanRead){throw 'Closed'}
 if(($env:BAD_ROOM -eq 'beforeGrant' -and $chan.seq -eq 10) -or ($env:BAD_ROOM -eq 'beforeQueue' -and $chan.seq -eq 11)){
  $pins[(Join-Path $right 'canary-ack.bin')]='corrupt'
 }
}
function Assert-LtOfficeCliPin($config,$HeldFile){if(!$HeldFile.CanRead){throw 'Missing'}}
function Digest($bytes){[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([byte[]]$bytes))}
function Spawn-Test($arguments){
 $info=[Diagnostics.ProcessStartInfo]::new()
 $info.FileName=$env:TEST_NODE
 $info.UseShellExecute=$false
 $info.RedirectStandardInput=$true
 $info.RedirectStandardOutput=$true
 $info.WorkingDirectory=$PSScriptRoot
 foreach($a in $arguments){$info.ArgumentList.Add($a)}
 [Diagnostics.Process]::Start($info)
}
function Start-Simulation{
 $script:child=Spawn-Test @('cross-machine/bridge.cjs','host',$run)
 if(!($child.StandardOutput.ReadLine()|ConvertFrom-Json).ready){throw 'Host not ready'}
 $script:writer=$child.StandardInput
 $writer.AutoFlush=$true
}
function Invoke-CanaryQueue($exe,$thread,$notice,$deadline){
 if($exe -cne 'fake' -or !$proof.file.CanRead -or $notice.Contains($grant.token)){throw 'Unsafe dispatch'}
 $role=Spawn-Test @('room.cjs',$root,$thread,$notice)
 $roles.Add($role)
 return [guid]::NewGuid().ToString()
}
$roles=[Collections.Generic.List[object]]::new()
function Read-PipeFrame {
 $child.StandardOutput.ReadLineAsync($cts.Token).AsTask().GetAwaiter().GetResult()
}
