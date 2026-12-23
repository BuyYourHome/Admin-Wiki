#requires -Version 7.2
# WVE offline packaging only. The standalone 5.1 verifier parses the ZIP in memory.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$EvidenceRoot,[Parameter(Mandatory)][string]$OutputDirectory)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
if([Environment]::MachineName -cne 'WES-VIDEOEDITOR' -or $env:COMPUTERNAME -cne 'WES-VIDEOEDITOR' -or
   $MyInvocation.InvocationName -eq '.'){throw 'Use dedicated WVE PowerShell 7'}
$utf8=[Text.UTF8Encoding]::new($false,$true)
$lf=[string][char]10
function HashBytes([byte[]]$Bytes){[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes))}
function Assert-LocalPath([string]$Path,[switch]$New){
    if($Path -notmatch '^C:\\[^\\]' -or $Path.Substring(2) -match '[:/*?"<>|\x00-\x1f]|[. ](\\|$)' -or
       [IO.Path]::GetFullPath($Path) -cne $Path -or [IO.DriveInfo]::new('C').DriveType -ne 'Fixed'){
        throw "Require canonical local path $Path"
    }
    if($New){
        if(Test-Path -LiteralPath $Path){throw 'Require unused output directory'}
        $Path=[IO.Path]::GetDirectoryName($Path)
    }
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if(([IO.File]::GetAttributes($p) -band 1024) -or (Test-Path -LiteralPath ([IO.Path]::Combine($p,'.git')))){
            throw "Use an unlinked path outside Git $p"
        }
    }
}
function Read-Source([string]$File){
    $path="$PSScriptRoot\$File"
    if([IO.File]::GetAttributes($path) -band 1024){throw "Linked source $File"}
    $text=[IO.File]::ReadAllText($path,$utf8).ReplaceLineEndings($lf)
    if($text -match '[^\x09\x0a\x20-\x7e]'){throw "Non-ASCII Windows PowerShell input $File"}
    $text
}
function Read-Evidence($Path,$Pin){
    Assert-LocalPath $Path
    $bytes=[IO.File]::ReadAllBytes($Path)
    if((HashBytes $bytes) -cne $Pin){throw "7J evidence drift $Path"}
    return ,$bytes
}
$dir=$OutputDirectory.TrimEnd('\')
Assert-LocalPath $dir -New
$null=Read-Evidence "$EvidenceRoot\Phase7J\Phase7J-return-WVE.txt" 'E6516A3DE0E738B1200CFD2915E008F954BFCA1E2A925E8B12F399EF28B4D31E'
$prior=Read-Evidence "$EvidenceRoot\Phase7J\final\OFFICEASSIST-7J-Preflight.zip" '4C88A597F323E3A88CEEEF67EF6F23182B7E3299975B9220702CA3F46E11BAA3'
$entries=[ordered]@{}
$archive=[IO.Compression.ZipArchive]::new([IO.MemoryStream]::new($prior,$false),'Read')
try{
    $reader=[IO.BinaryReader]::new($archive.GetEntry('Baseline.sha256').Open())
    try{$baseline=$reader.ReadBytes(1994)}finally{$reader.Dispose()}
}finally{$archive.Dispose()}
if((HashBytes $baseline) -cne '445FE9136033710CCA9E2F4E6B7D6B315FDB27742B1A15AB12678C7759F61CE1'){throw 'Baseline inventory drift'}
$entries.Add('Baseline.sha256',$baseline)
$parts=foreach($name in 'Baseline','Config','Transaction'){
    $part=(Read-Source "Phase7K-$name.ps1").TrimEnd([char]10)
    $errors=$tokens=$null
    $ast=[Management.Automation.Language.Parser]::ParseInput($part,[ref]$tokens,[ref]$errors)
    if($errors.Count -or !$ast.EndBlock.Statements.Count){throw "Invalid definitions $name"}
    foreach($stmt in $ast.EndBlock.Statements){
        if($stmt -isnot [Management.Automation.Language.FunctionDefinitionAst]){throw "Unexpected top-level code $name"}
    }
    $part
}
$template=Read-Source 'Phase7K-Driver.ps1.in'
if([regex]::Matches($template,'@@DEFINITIONS@@').Count -ne 1){throw 'Driver definition slot drift'}
if([regex]::Matches($template,"'@@GATES@@'").Count -ne 1){throw 'Driver gate slot drift'}
$commitments="$EvidenceRoot\Phase7K\commitments.json"
Assert-LocalPath $commitments
$gates=$utf8.GetString([IO.File]::ReadAllBytes($commitments))
if($gates -cnotmatch '\A\{"Install":"[0-9A-F]{64}","Recover":"[0-9A-F]{64}","Select":"[0-9A-F]{64}","Rollback":"[0-9A-F]{64}"\}\z' -or
   @([regex]::Matches($gates,'[0-9A-F]{64}').Value|Sort-Object -Unique).Count -ne 4){throw 'Four distinct gate digests required'}
$driver=$template.Replace('@@DEFINITIONS@@',($parts -join ($lf+$lf))).Replace('@@GATES@@',$gates)
if($driver -match '@@[A-Z]+@@'){throw 'Unresolved source marker'}
$entries.Add('Invoke-Phase7K.ps1',$utf8.GetBytes($driver))
$verifier=$utf8.GetBytes((Read-Source 'Verify-Phase7K.ps1'))
$generator=Read-Source 'build-phase7k.cjs'
if((HashBytes $utf8.GetBytes($generator)) -cne '80802B1FC457738517BE39CA28C74854063B8700028BDDEE243266E909255C51'){throw 'Payload builder drift'}
[void](New-Item -ItemType Directory -Path $dir)
Assert-LocalPath $dir
$payload="$dir\payload"
$pin='94CBF5D1AABF53B22989873326937D2646C4FF7713D087534C650A910B00A082'
$build=& node.exe "$PSScriptRoot\build-phase7k.cjs" $payload
if($LASTEXITCODE -ne 0){throw 'Production file build failed'}
$report=$build|ConvertFrom-Json
if($report.count -ne 18 -or $report.root -cne $payload -or $report.inventory -ine $pin){throw 'Payload builder result drift'}
$rows=foreach($line in $utf8.GetString($baseline).TrimEnd([char]10).Split([char]10)){
    $name=$line.Substring(66)
    $path="$payload\"+$name.Replace('/','\')
    Assert-LocalPath $path
    $data=[IO.File]::ReadAllBytes($path)
    $entries.Add("payload/$name",$data)
    (HashBytes $data).ToLowerInvariant()+'  '+$name
}
$index=$utf8.GetBytes(($rows -join $lf)+$lf)
if((HashBytes $index) -cne $pin){throw 'Production file digest mismatch'}
$entries.Add('Payload.sha256',$index)
$zip="$dir\OFFICEASSIST-7K.zip"
$z=[IO.Compression.ZipFile]::Open($zip,'Create')
try{
    foreach($name in $entries.Keys){
        $entry=$z.CreateEntry($name,'Optimal')
        $entry.LastWriteTime=[datetimeoffset]'2000-01-01T00:00:00Z'
        $entry.ExternalAttributes=0
        $s=$entry.Open()
        try{$s.Write($entries[$name],0,$entries[$name].Length)}finally{$s.Dispose()}
    }
}finally{$z.Dispose()}
$check="$dir\Verify-Phase7K.ps1"
$s=[IO.File]::Open($check,'CreateNew','Write','None')
try{$s.Write($verifier,0,$verifier.Length);$s.Flush($true)}finally{$s.Dispose()}
$vp=HashBytes $verifier
if((Get-FileHash -LiteralPath $check).Hash -cne $vp){throw 'Standalone verifier drift'}
$outer=(Get-FileHash -LiteralPath $zip).Hash
$dp=HashBytes $entries['Invoke-Phase7K.ps1']
$ps51="$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"
$verification=& $ps51 -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File $check -ZipPath $zip -ExpectedSha256 $outer -ExpectedDriverSha256 $dp
if($LASTEXITCODE -ne 0 -or $verification -cnotlike 'PASS 21 regular files*'){throw 'Standalone verification failed'}
[ordered]@{
    zip=$zip;sha256=$outer;bytes=([IO.FileInfo]::new($zip)).Length;entries=$entries.Count
    driver_sha256=$dp;driver_bytes=$entries['Invoke-Phase7K.ps1'].Length
    verifier=$check;verifier_sha256=$vp;verifier_bytes=$verifier.Length
    payload_sha256=$pin;baseline_sha256=(HashBytes $baseline)
}|ConvertTo-Json -Compress
