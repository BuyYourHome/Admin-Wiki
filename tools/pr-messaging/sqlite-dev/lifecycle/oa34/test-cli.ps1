$ErrorActionPreference='Stop'
$dir=[IO.Directory]::CreateTempSubdirectory().FullName
$config=Join-Path $dir config.json
$verifier=Join-Path $dir CliReview.ps1
$old='OpenAI.Codex_26.1212.4238.0_x64__2p2nqsd0c76g0'
$baseline=@{cli_trust_model='RegisteredSignedOpenAICodexPackage';cli_package_full_name=$old
 cli_path="C:\Program Files\WindowsApps\$old\app\resources\codex.exe"
 cli_sha256='99ABE8E68B162C0FEA1B4EBD536BD71D15BFB573F5FD884BC1782C8B2CBC1A44'}
[IO.File]::WriteAllText($config,($baseline|ConvertTo-Json -Compress))
$stub=@'
function Open-LtVerifiedCli($Pin){
 $script:held=[pscustomobject]@{Length=405880112;CanRead=$true}
 $held|Add-Member ScriptMethod Dispose {$this.CanRead=$false}
 @{file=$held;sha256=$Pin.cli_sha256;path=$Pin.cli_path;package=$Pin.cli_package_full_name}
}
function Assert-LtCurrentCli($Pin,$Proof){
 if(!$Proof.file.CanRead -or $Proof.path -cne $Pin.cli_path){throw 'Handle'}
 $script:checked=$true
}
'@
$stub=$stub.Replace([string][char]13,'')
[IO.File]::WriteAllText($verifier,$stub)
$initial=(Get-FileHash $config).Hash
$body=[IO.File]::ReadAllText((Join-Path $PSScriptRoot cli.ps1))
$body=$body.Replace('C:\Users\OfficeAssistLogin\OA-dev-pull-e04b1ff4187a48e29f3433bfdb4c2fbb\config.json',$config).
 Replace('C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging\low-token\releases\0.4.15\low-token\CliReview.ps1',$verifier).
 Replace('5BE3DD1AC7F122C1F4BD1CC4196FECC92808816748AFE5D6B2D169965AF8B534',$initial).
 Replace('89DB208516573DCFB31096245A1CAF02CC5996FE4BC573747C2A472C59550C60',(Get-FileHash $verifier).Hash)
if($body.Contains('C:\Users\OfficeAssistLogin')){throw 'Fixture failed to isolate paths'}
. ([scriptblock]::Create($body))
$approved='OpenAI.Codex_26.1215.2850.0_x64__2p2nqsd0c76g0'
$cfg=Check-Pin
if($cfg.cli_package_full_name -cne $approved -or $cfg.cli_path -cne "C:\Program Files\WindowsApps\$approved\app\resources\codex.exe" -or
 $cfg.cli_sha256 -cne '3F3CF63676A1904BDAEEBD3CFA55E6D112F81B3612F4EB1244AC6995A488A9BD'){throw 'Wrong development tuple'}
$reg=@{PackageFullName=$approved;Version='26.1215.2850.0';IsDevelopmentMode=$false;SignatureKind='Store';Status='Ok'}
$signature=@{Status='Valid';SignatureType='Authenticode';SignerCertificate=@{Thumbprint='E49E91C012D2EB8F796D1BA92AE23880F2779FFA'}}
function Get-AppxPackage {$reg}
function Get-AuthenticodeSignature {$signature}
$checked=$false
Test-OA34Cli
if(!$checked -or $held.CanRead -or (Get-FileHash $config).Hash -cne $initial){throw 'Missing check, leaked handle or baseline changed'}
function Reject($expected){
 try{Test-OA34Cli;throw 'Unexpected acceptance'}catch{if($_.Exception.Message -cne $expected){throw}}
 if($held.CanRead){throw 'Leaked handle'}
}
$reg.PackageFullName=$old
Reject 'OA34 CLI drift'
$reg.PackageFullName=$approved
$signature.SignerCertificate.Thumbprint='3EEC152111E0F10656402E78D5A39BBBEC64B387'
Reject 'OA34 CLI drift'
[IO.File]::AppendAllText($config,' ')
try{$null=Check-Pin;throw 'Drift accepted'}catch{if($_.Exception.Message -cne 'Test config drift'){throw}}
[IO.File]::AppendAllText($verifier,' ')
Reject 'Verifier changed'
'Static checks passed'
