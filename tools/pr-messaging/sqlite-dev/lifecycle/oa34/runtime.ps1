# OA 34 development only. Inspect the current user's registration without invoking Node.
function Assert-OA34Runtime($Package,$Manifest,$Signature,$Resolved,$Hash,$Bytes){
 $name='OpenAI.CodexPrimaryRuntime.v26-1215-108-0'
 $version='26.1215.108.0'
 $full=$name+'_'+$version+'_x64__3k8sg7r9htsxt'
 $root="C:\Program Files\WindowsApps\$full"
 $publisher='CN="OpenAI OpCo, LLC", O="OpenAI OpCo, LLC", L=San Francisco, S=California, C=US'
 if($Package.PackageFullName -cne $full -or $Package.Name -cne $name -or
    [string]$Package.Version -cne $version -or $Package.Architecture -ne 'X64' -or
    $Package.Status -ne 'Ok' -or $Package.SignatureKind -ne 'Developer' -or
    $Package.IsDevelopmentMode -isnot [bool] -or $Package.IsDevelopmentMode -or
    $Package.Publisher -cne $publisher -or $Package.InstallLocation -ine $root){
  throw 'OA34 registration drift'
 }
 if($Manifest.Name -cne $name -or $Manifest.Publisher -cne $publisher -or
    $Manifest.Version -cne $version -or $Manifest.ProcessorArchitecture -ne 'x64'){
  throw 'OA34 manifest drift'
 }
 if($Resolved -ine "$root\dependencies\node\bin\node.exe" -or $Bytes -ne 94278448 -or
    $Hash -cne 'E01C0639DBE680A2C730560BA0F07737586359F168ED0E35A4AB82E0AB6A13D6'){
  throw 'OA34 executable drift'
 }
 if($Signature.Status -ne 'Valid' -or $Signature.SignatureType -ne 'Authenticode' -or
    $Signature.SignerCertificate.Subject -cne $publisher -or
    $Signature.SignerCertificate.Thumbprint -cne '265C908466F408191C8FF8FF2B4AFE88B53428E8'){
  throw 'OA34 signer drift'
 }
}
function Confirm-OA34Runtime {
 $ErrorActionPreference='Stop'
 $node=(Get-Command node.exe -CommandType Application | Select-Object -First 1).Source
 $expected='C:\Program Files\WindowsApps\OpenAI.CodexPrimaryRuntime.v26-1215-108-0_26.1215.108.0_x64__3k8sg7r9htsxt\dependencies\node\bin\node.exe'
 if($node -ine $expected){throw 'OA34 resolution drift'}
 $ancestor=$node
 while($ancestor){
  if([IO.File]::GetAttributes($ancestor) -band [IO.FileAttributes]::ReparsePoint){throw 'OA34 runtime reparse'}
  $ancestor=Split-Path -Parent $ancestor
 }
 $stream=[IO.File]::Open($node,'Open','Read','Read')
 try{
  $packages=@(Get-AppxPackage -Name OpenAI.CodexPrimaryRuntime.v26-1215-108-0)
  if($packages.Count -ne 1){throw 'OA34 registration count'}
  $pkg=$packages[0]
  $manifest=(Get-AppxPackageManifest $pkg.PackageFullName).Package.Identity
  $sig=Get-AuthenticodeSignature -LiteralPath $node
  $hash=(Get-FileHash -InputStream $stream -Algorithm SHA256).Hash
  Assert-OA34Runtime $pkg $manifest $sig $node $hash $stream.Length
  Write-Host "Verified $($pkg.PackageFullName) $hash $($sig.SignerCertificate.Thumbprint)"
 }finally{$stream.Dispose()}
}
