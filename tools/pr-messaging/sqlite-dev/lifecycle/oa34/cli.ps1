# Static development preflight only. The original configuration stays read-only.
function Digest($b){[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([byte[]]$b))}
function Get-OA34Baseline {
$path='C:\Users\OfficeAssistLogin\OA-dev-pull-e04b1ff4187a48e29f3433bfdb4c2fbb\config.json'
$pin='5BE3DD1AC7F122C1F4BD1CC4196FECC92808816748AFE5D6B2D169965AF8B534'
$pkg='OpenAI.Codex_26.1212.4238.0_x64__2p2nqsd0c76g0'
$sha='99ABE8E68B162C0FEA1B4EBD536BD71D15BFB573F5FD884BC1782C8B2CBC1A44'
 $bytes=[IO.File]::ReadAllBytes($path)
 if((Digest $bytes) -cne $pin){throw 'Test config drift'}
 $cfg=[Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]65279)|ConvertFrom-Json
 if($cfg.cli_sha256 -ine $sha -or $cfg.cli_package_full_name -cne $pkg -or $cfg.cli_path -cne "C:\Program Files\WindowsApps\$pkg\app\resources\codex.exe" -or $cfg.cli_trust_model -cne 'RegisteredSignedOpenAICodexPackage'){throw 'OA pin mismatch'}
 $cfg
}
function Assert-LtUnder($Path,$Root){$p=[IO.Path]::GetFullPath($Path);$r=[IO.Path]::GetFullPath($Root).TrimEnd('\')+'\';if(!$p.StartsWith($r,[StringComparison]::OrdinalIgnoreCase)){throw 'path'};while($p -and $p.Length -ge $r.Length-1){if((Get-Item -LiteralPath $p -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'reparse'};$p=Split-Path -Parent $p}}
function Initialize-OA34Verifier {
$verifier='C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging\low-token\releases\0.4.15\low-token\CliReview.ps1'
$text=[IO.File]::ReadAllText($verifier).Replace([string][char]13,'')
if((Digest ([Text.Encoding]::UTF8.GetBytes($text))) -ne '89DB208516573DCFB31096245A1CAF02CC5996FE4BC573747C2A472C59550C60'){throw 'Verifier changed'}
return [scriptblock]::Create($text)
}


function Check-Pin {
 $baseline=Get-OA34Baseline
 $approved='OpenAI.Codex_26.1215.2850.0_x64__2p2nqsd0c76g0'
 [pscustomobject]@{
  cli_trust_model=$baseline.cli_trust_model
  cli_package_full_name=$approved
  cli_path="C:\Program Files\WindowsApps\$approved\app\resources\codex.exe"
  cli_sha256='3F3CF63676A1904BDAEEBD3CFA55E6D112F81B3612F4EB1244AC6995A488A9BD'
 }
}
function Assert-OA34CliEvidence($Proof,$Registration,$Signature){
 if($Registration.PackageFullName -cne 'OpenAI.Codex_26.1215.2850.0_x64__2p2nqsd0c76g0' -or
    [string]$Registration.Version -cne '26.1215.2850.0' -or
    $Registration.IsDevelopmentMode -isnot [bool] -or $Registration.IsDevelopmentMode -or
    $Registration.SignatureKind -ne 'Store' -or $Registration.Status -ne 'Ok' -or
    $Proof.file.Length -ne 405880112 -or
    $Proof.sha256 -cne '3F3CF63676A1904BDAEEBD3CFA55E6D112F81B3612F4EB1244AC6995A488A9BD' -or
    $Signature.Status -ne 'Valid' -or $Signature.SignatureType -ne 'Authenticode' -or
    $Signature.SignerCertificate.Thumbprint -cne 'E49E91C012D2EB8F796D1BA92AE23880F2779FFA'){
  throw 'OA34 CLI drift'
 }
}
function Confirm-OA34Cli($Proof){
 $packages=@(Get-AppxPackage -Name OpenAI.Codex -ErrorAction Stop)
 if($packages.Count -ne 1){throw 'OA34 CLI registration count'}
 $sig=Get-AuthenticodeSignature -LiteralPath $Proof.path -ErrorAction Stop
 Assert-OA34CliEvidence $Proof $packages[0] $sig
 Assert-LtCurrentCli (Check-Pin) $Proof
}
function Test-OA34Cli {
 $ErrorActionPreference='Stop'
 . (Initialize-OA34Verifier)
 $held=Open-LtVerifiedCli (Check-Pin)
 try{
  Confirm-OA34Cli $held
  Write-Host "Verified $($held.package) $($held.sha256)"
 }finally{$held.file.Dispose()}
}
