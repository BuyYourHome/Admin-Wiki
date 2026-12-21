#requires -Version 7.2
# Offline only. Use a new directory outside the repository.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$OutputDirectory)
$ErrorActionPreference='Stop'
if($env:COMPUTERNAME -cne 'WES-VIDEOEDITOR'){throw 'WVE build only'}
$dir=[IO.Path]::GetFullPath($OutputDirectory)
$repo=[IO.Path]::GetFullPath("$PSScriptRoot\..\..\..").TrimEnd('\')
if($dir.StartsWith($repo+'\',[StringComparison]::OrdinalIgnoreCase) -or
   $dir.StartsWith('\\') -or (Test-Path -LiteralPath $dir)){throw 'Require new local output outside Git'}
$parent=Split-Path -Parent $dir
while($parent){
    $item=Get-Item -LiteralPath $parent -Force
    if(!$item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)){throw 'Invalid output path'}
    $parent=Split-Path -Parent $parent
}
[void](New-Item -ItemType Directory -Path $dir)
$source="$dir\candidate"
$zip="$dir\OA-Phase7B.zip"
$build=& node.exe "$PSScriptRoot\build-phase7b.cjs" $source
if($LASTEXITCODE -ne 0 -or ($build|ConvertFrom-Json).count -ne 22){throw 'Incomplete package'}
$entryNames=@(Get-ChildItem -LiteralPath $source -File -Recurse | ForEach-Object {
    [IO.Path]::GetRelativePath($source,$_.FullName).Replace('\','/')
})
[Array]::Sort($entryNames,[StringComparer]::Ordinal)
$archive=[IO.Compression.ZipFile]::Open($zip,'Create')
try{
    foreach($name in $entryNames){
        $entry=$archive.CreateEntry($name,'Optimal')
        $entry.LastWriteTime=[datetimeoffset]'2000-01-01T00:00:00Z'
        $entry.ExternalAttributes=0
        $stream=$entry.Open()
        try{$data=[IO.File]::ReadAllBytes("$source\$name");$stream.Write($data,0,$data.Length)}
        finally{$stream.Dispose()}
    }
}finally{$archive.Dispose()}
$utf8=[Text.UTF8Encoding]::new($false)
$verifier="$dir\Verify-Phase7B.ps1"
[IO.File]::WriteAllText($verifier,[IO.File]::ReadAllText("$PSScriptRoot\Verify-Phase7B.ps1").Replace("`r`n","`n"),$utf8)
$pin=(Get-FileHash -LiteralPath $zip).Hash
& powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File $verifier -ZipPath $zip -ExpectedSha256 $pin
if($LASTEXITCODE -ne 0){throw 'Release archive rejected'}
[pscustomobject]@{zip=$zip;sha256=$pin;bytes=(Get-Item -LiteralPath $zip).Length
    inventory=(Get-FileHash -LiteralPath "$source\PACKAGE.sha256").Hash
    verifier=(Get-FileHash -LiteralPath $verifier).Hash}|ConvertTo-Json
