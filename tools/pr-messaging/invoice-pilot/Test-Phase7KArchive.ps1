#requires -Version 5.1
# WVE regression tests for the separately pinned verifier. All modified
# archives stay in an isolated local test directory. No extraction.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ZipPath,
    [Parameter(Mandatory)][string]$ExpectedSha256,
    [Parameter(Mandatory)][string]$ExpectedDriverSha256,
    [Parameter(Mandatory)][string]$ExpectedVerifierSha256
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
if([Environment]::MachineName -cne 'WES-VIDEOEDITOR' -or $PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or
   ![Environment]::Is64BitProcess -or $MyInvocation.InvocationName -eq '.'){throw 'WVE x64 Windows PowerShell 5.1 -File only'}
if($ZipPath -notmatch '^C:\\[^\\]' -or $ZipPath.Substring(2) -match '[:/*?"<>|\x00-\x1f]|[. ](\\|$)' -or
   [IO.Path]::GetFullPath($ZipPath) -cne $ZipPath -or [IO.DriveInfo]::new('C').DriveType -ne 'Fixed'){
    throw 'Require canonical local path'
}
for($p=$ZipPath;$p;$p=[IO.Path]::GetDirectoryName($p)){
    if(([IO.File]::GetAttributes($p) -band 1024) -or (Test-Path -LiteralPath ([IO.Path]::Combine($p,'.git')))){
        throw 'Unlinked local archive outside Git required'
    }
}
$parent=[IO.Path]::GetDirectoryName($ZipPath)
$verifier="$parent\Verify-Phase7K.ps1"
if(([IO.File]::GetAttributes($verifier) -band 1024) -or
   (Get-FileHash -LiteralPath $verifier).Hash -cne $ExpectedVerifierSha256){throw 'Verifier source drift'}
Add-Type -AssemblyName System.IO.Compression.FileSystem
function Reject([string]$Needle,[string]$Path,[string]$ZipHash,[string]$DriverHash){
    try{& $verifier -ZipPath $Path -ExpectedSha256 $ZipHash -ExpectedDriverSha256 $DriverHash|Out-Null}
    catch{
        if(!$_.Exception.Message.Contains($Needle)){throw}
        $script:rejections++
        return
    }
    throw "Unexpected acceptance $Needle"
}
$script:rejections=0
& $verifier -ZipPath $ZipPath -ExpectedSha256 $ExpectedSha256 -ExpectedDriverSha256 $ExpectedDriverSha256
Reject 'ZIP size or digest' $ZipPath ('0'*64) $ExpectedDriverSha256
Reject 'Invoke-Phase7K.ps1 SHA256' $ZipPath $ExpectedSha256 ('0'*64)
$lab=(New-Item -ItemType Directory -Path "$parent\negative-$([guid]::NewGuid().ToString('N').Substring(0,8)).tmp").FullName
$original=[IO.Compression.ZipFile]::OpenRead($ZipPath)
try{
    $source=[ordered]@{}
    foreach($e in $original.Entries){
        $r=[IO.BinaryReader]::new($e.Open())
        try{$source.Add($e.FullName,$r.ReadBytes([int]$e.Length))}finally{$r.Dispose()}
    }
}finally{$original.Dispose()}
function Change-Archive([string]$Name,[string]$Mode,[int]$Index=0){
    $out="$lab\$Mode-$Index.zip"
    $z=[IO.Compression.ZipFile]::Open($out,'Create')
    try{
        foreach($n in $source.Keys){
            $dest=$n
            $data=$source[$n]
            $attr=0
            if($n -ceq $Name){
                if($Mode -ceq 'missing'){continue}
                switch($Mode){
                    'duplicate' {$dest='Baseline.sha256'}
                    'alias' {$dest='baseline.sha256'}
                    'traversal' {$dest='../unsafe.ps1'}
                    'wrongCase' {$dest=$dest.ToUpperInvariant()}
                    'link' {$attr=1024}
                    'directory' {$attr=16}
                    'empty' {$data=[byte[]]::new(0)}
                    'large' {$data=[byte[]]::new(262145)}
                    'fixture' {$data=$fixture}
                    default {$data=[byte[]](1,2,3)}
                }
            }
            $e=$z.CreateEntry($dest,'Fastest')
            $e.ExternalAttributes=$attr
            $s=$e.Open()
            try{$s.Write($data,0,$data.Length)}finally{$s.Dispose()}
        }
    }finally{$z.Dispose()}
    $out
}
$worker='payload/low-token/Invoke-LowTokenWorker.ps1'
$cases=@{
    duplicate='Unsafe, duplicate';alias='Unsafe, duplicate';traversal='Unsafe, duplicate'
    link='Unsafe, duplicate';directory='Unsafe, duplicate';empty='Unsafe, duplicate';large='Unsafe, duplicate'
    wrongCase="Missing file $worker";missing='Expected 21 ZIP entries';modified="$worker SHA256"
}
foreach($mode in $cases.Keys){
    $test=Change-Archive $worker $mode
    Reject $cases[$mode] $test (Get-FileHash -LiteralPath $test).Hash $ExpectedDriverSha256
}
foreach($name in 'Baseline.sha256','Payload.sha256','Invoke-Phase7K.ps1'){
    $test=Change-Archive $name ([IO.Path]::GetFileNameWithoutExtension($name))
    Reject "$name SHA256" $test (Get-FileHash -LiteralPath $test).Hash $ExpectedDriverSha256
}
# Simulate erroneous driver pins using inert source, never an edited installer.
$inert='throw "Fixture"'+[char]10
foreach($fn in 'Get-KBinding','Read-KBaseline','Get-KTask','New-KConfig','Assert-GHost','Assert-KApproval',
               'Assert-KProtected','New-KContext','Invoke-KTransaction'){
    $inert+="function $fn {throw 'Fixture'}"+[char]10
}
$fixtures=[ordered]@{
    'Syntax error in Invoke-Phase7K.ps1'='function Invalid {'
    'Missing definition'='throw "No installer"'
    'Duplicate definition'=($inert+'function assert-kapproval {throw "Duplicate"}')
    'Unexpected gate order'=($inert+'Assert-KApproval; Assert-GHost; Invoke-KTransaction')
    'Missing commitments'=($inert+'Assert-GHost; Assert-KApproval; Invoke-KTransaction')
}
$idx=0
foreach($label in $fixtures.Keys){
    $fixture=[Text.Encoding]::ASCII.GetBytes($fixtures[$label])
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$pin=[BitConverter]::ToString($sha.ComputeHash($fixture)).Replace('-','')}finally{$sha.Dispose()}
    $idx++
    $test=Change-Archive 'Invoke-Phase7K.ps1' 'fixture' $idx
    Reject $label $test (Get-FileHash -LiteralPath $test).Hash $pin
}
if($script:rejections -ne 20 -or (Get-FileHash -LiteralPath $ZipPath).Hash -cne $ExpectedSha256 -or
   (Get-FileHash -LiteralPath $verifier).Hash -cne $ExpectedVerifierSha256){throw 'Final archive check failed'}
"PASS $script:rejections refusals including malformed scripts, unsafe members and incorrect fingerprints. Inputs unchanged."
