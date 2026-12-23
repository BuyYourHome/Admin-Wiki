#requires -Version 7.2
# Offline review only. Preserve the previously reviewed archive byte for byte.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutputDirectory,
    [Parameter(Mandatory)][string]$PriorDirectory
)
$ErrorActionPreference='Stop'
if($env:COMPUTERNAME -cne 'WES-VIDEOEDITOR'){throw 'WVE build only'}

function Assert-LocalBuildPath([string]$Path){
    if($Path -notmatch '^[a-z]:\\' -or $Path.Substring(2).Contains(':') -or
        [IO.DriveInfo]::new($Path.Substring(0,1)).DriveType -ne 'Fixed'){throw 'Local fixed path required'}
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){throw 'Build path contains a link'}
    }
}
function Get-MediaDigest([byte[]]$Bytes){
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes))
}
$dir=[IO.Path]::GetFullPath($OutputDirectory,$PWD.Path).TrimEnd('\')
$prior=[IO.Path]::GetFullPath($PriorDirectory,$PWD.Path)
$repo=[IO.Path]::GetFullPath("$PSScriptRoot\..\..\..").TrimEnd('\')
if($dir -notmatch '^[a-z]:\\' -or $dir.Substring(2).Contains(':') -or $dir -ieq $repo -or
   $dir.StartsWith($repo+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Require new local output outside Git'}
Assert-LocalBuildPath ([IO.Path]::GetDirectoryName($dir))
if(Test-Path -LiteralPath $dir){throw 'Output path exists'}

$files=@{}
$pins=@{
    'OA-Phase7B.zip'='D5515E7405F4CC58977CC13AD5993F09547C4E478AC1DBFAC280006D98B31524'
    'Verify-Phase7B.ps1'='76A8D2EFCAB9CA5C1942ACB2EAC1A0A06E30497EEDA2F9C6DF3EA7E77D862C04'
}
foreach($name in $pins.Keys){
    $path=[IO.Path]::Combine($prior,$name)
    Assert-LocalBuildPath $path
    $files[$name]=[IO.File]::ReadAllBytes($path)
    if((Get-MediaDigest $files[$name]) -cne $pins[$name]){throw "Prior review drift $name"}
}
$utf8=[Text.UTF8Encoding]::new($false,$true)
foreach($name in 'Phase7D-Task.ps1','Phase7D-Recovery.ps1','Phase7D-Plan.ps1','Verify-Phase7D.ps1','Phase7D.json'){
    $path=Join-Path $PSScriptRoot $name
    Assert-LocalBuildPath $path
    $text=$utf8.GetString([IO.File]::ReadAllBytes($path)).TrimStart([char]0xfeff)
    if([string]::IsNullOrWhiteSpace($text)){throw "Empty review source $name"}
    $files[$name]=$utf8.GetBytes($text.ReplaceLineEndings([string][char]10))
}
[string[]]$names=$files.Keys
[Array]::Sort($names,[StringComparer]::Ordinal)
$lines=foreach($name in $names){(Get-MediaDigest $files[$name]).ToLowerInvariant()+'  '+$name}
$files['PACKAGE.sha256']=$utf8.GetBytes(($lines -join [char]10)+[char]10)
$names+='PACKAGE.sha256'
[Array]::Sort($names,[StringComparer]::Ordinal)

[void](New-Item -ItemType Directory -Path $dir)
$zip=Join-Path $dir 'OFFICEASSIST-7D-Review.zip'
$archive=[IO.Compression.ZipFile]::Open($zip,'Create')
try{
    foreach($name in $names){
        $entry=$archive.CreateEntry($name,'Optimal')
        $entry.LastWriteTime=[datetimeoffset]'2000-01-01T00:00:00Z'
        $entry.ExternalAttributes=0
        $stream=$entry.Open()
        try{$stream.Write($files[$name],0,$files[$name].Length)}
        finally{$stream.Dispose()}
    }
}finally{$archive.Dispose()}
$verifier=Join-Path $dir 'Verify-Phase7D.ps1'
$out=[IO.File]::Open($verifier,'CreateNew','Write','None')
try{$out.Write($files['Verify-Phase7D.ps1'],0,$files['Verify-Phase7D.ps1'].Length)}
finally{$out.Dispose()}
[pscustomobject]@{
    zip=$zip;sha256=(Get-FileHash -LiteralPath $zip).Hash;bytes=(Get-Item -LiteralPath $zip).Length
    inventory=(Get-MediaDigest $files['PACKAGE.sha256']);verifier=(Get-FileHash -LiteralPath $verifier).Hash
}|ConvertTo-Json -Compress
