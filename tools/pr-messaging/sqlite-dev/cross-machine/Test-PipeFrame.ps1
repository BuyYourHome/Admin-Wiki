$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Read-PipeFrame.ps1')
$lf=[string][char]10
function Test-InputFrame([byte[]]$Bytes,$Expected,$Failure,[switch]$Cancel){
 $stream=[IO.MemoryStream]::new($Bytes)
 $cts=[Threading.CancellationTokenSource]::new()
 try{
  if($Cancel){$cts.Cancel()}
  $caught=$null
  try{$result=Read-PipeFrame $stream $cts.Token}catch{$caught=$_.Exception.GetBaseException()}
  if($stream.Position -gt 16385){throw 'Read beyond limit'}
  if($Failure){
   if(!$caught -or ($caught.Message -cne $Failure -and $caught.GetType().Name -cne $Failure)){throw "Expected $Failure but got $caught"}
  }elseif($caught -or $result -cne $Expected){throw "Frame mismatch $caught"}
 }finally{$stream.Dispose();$cts.Dispose()}
}
$utf=[Text.Encoding]::UTF8
Test-InputFrame ($utf.GetBytes('{}'+$lf)) '{}'
Test-InputFrame ($utf.GetBytes(('a'*16384)+$lf)) ('a'*16384)
Test-InputFrame ($utf.GetBytes(('a'*16385)+$lf)) '' 'Oversized frame'
Test-InputFrame ([byte[]]::new(1048576)) '' 'Oversized frame'
Test-InputFrame ($utf.GetBytes('{"q":1}')) '' 'EOF before frame delimiter'
Test-InputFrame ($utf.GetBytes($lf)) '' 'Invalid frame'
Test-InputFrame ([byte[]](255,10)) '' 'DecoderFallbackException'
Test-InputFrame ($utf.GetBytes('{}'+$lf+'{}'+$lf)) '' 'Unexpected pipelined input'
Test-InputFrame ($utf.GetBytes('{}'+$lf)) '' 'OperationCanceledException' -Cancel
Test-InputFrame ($utf.GetBytes('{}'+[char]13+$lf)) '' 'Invalid frame'
'PASS 10 offline frame checks'
