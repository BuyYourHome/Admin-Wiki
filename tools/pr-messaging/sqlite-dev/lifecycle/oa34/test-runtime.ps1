$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot runtime.ps1)
$name='OpenAI.CodexPrimaryRuntime.v26-1215-108-0'
$version='26.1215.108.0'
$full=$name+'_'+$version+'_x64__3k8sg7r9htsxt'
$root="C:\Program Files\WindowsApps\$full"
$publisher='CN="OpenAI OpCo, LLC", O="OpenAI OpCo, LLC", L=San Francisco, S=California, C=US'
$good=@{
 Package=@{Name=$name;PackageFullName=$full;Version=$version;Architecture='X64';Status='Ok'
   SignatureKind='Developer';IsDevelopmentMode=$false;Publisher=$publisher;InstallLocation=$root}
 Manifest=@{Name=$name;Publisher=$publisher;Version=$version;ProcessorArchitecture='x64'}
 Signature=@{Status='Valid';SignatureType='Authenticode';SignerCertificate=@{
   Subject=$publisher;Thumbprint='265C908466F408191C8FF8FF2B4AFE88B53428E8'}}
 Resolved="$root\dependencies\node\bin\node.exe"
 Hash='E01C0639DBE680A2C730560BA0F07737586359F168ED0E35A4AB82E0AB6A13D6'
 Bytes=94278448
}
Assert-OA34Runtime @good
$changes=@{
 'Package.Version'='26.1213.1200.0'
 'Package.PackageFullName'=$full.Replace('26.1215.108.0','26.1215.109.0')
 'Package.Name'='other'
 'Package.IsDevelopmentMode'=$true
 'Package.SignatureKind'='None'
 'Package.Status'='Modified'
 'Package.InstallLocation'='C:\Other'
 'Package.Architecture'='Arm64'
 'Package.Publisher'='other'
 'Manifest.Publisher'='other'
 'Manifest.Version'='26.1213.1200.0'
 'Manifest.Name'='other'
 'Manifest.ProcessorArchitecture'='x86'
 'Signature.Status'='NotSigned'
 'Signature.SignatureType'='Catalog'
 'Signature.SignerCertificate.Subject'='other'
 'Signature.SignerCertificate.Thumbprint'='C677D4EEC34959856851071F942476C9A6F21603'
 'Resolved'='C:\Other\node.exe'
 'Bytes'=94278447
 'Hash'='9055B6CDA7BB4513DDBC93ABDABFAA0527FE00AF973A568B49940B2E64EEDA1C'
}
foreach($field in $changes.Keys){
 $case=$good|ConvertTo-Json -Depth 6|ConvertFrom-Json -AsHashtable
 $obj=$case
 $parts=$field.Split('.')
 for($i=0;$i -lt $parts.Length-1;$i++){$obj=$obj[$parts[$i]]}
 $obj[$parts[-1]]=$changes[$field]
 $denied=$false
 try{Assert-OA34Runtime @case}catch{
  if($_.Exception.Message -cnotmatch '^OA34 (registration|manifest|executable|signer) drift$'){throw}
  $denied=$true
 }
 if(!$denied){throw "Accepted changed $field"}
}
"Approved=1 Rejected=$($changes.Count)"
