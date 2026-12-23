#requires -Version 7.2
# WVE offline packaging. Read the inspector as data and never invoke it.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OutputDirectory,
    [Parameter(Mandatory)][string]$BaselinePath
)
$ErrorActionPreference='Stop'
if($env:COMPUTERNAME -cne 'WES-VIDEOEDITOR'){throw 'WVE build only'}

function Assert-ReviewPath([string]$Path,[switch]$NewOutput){
    if($Path -notmatch '^[a-z]:\\[^\\]' -or $Path.Substring(2) -match '[:/*?"<>|\x00-\x1f]|[. ](\\|$)' -or
       [IO.DriveInfo]::new($Path.Substring(0,1)).DriveType -ne 'Fixed' -or
       ![IO.Path]::GetFullPath($Path).Equals($Path,[StringComparison]::OrdinalIgnoreCase)){
        throw 'Require a canonical absolute path on a fixed local drive'
    }
    $p=$Path
    if($NewOutput){$p=[IO.Path]::GetDirectoryName($Path)}
    while($p){
        if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){throw 'Review path contains a link'}
        if($NewOutput -and (Test-Path -LiteralPath ([IO.Path]::Combine($p,'.git')))){throw 'Output must be outside Git'}
        $p=[IO.Path]::GetDirectoryName($p)
    }
}
function Get-ReviewDigest([byte[]]$Data){
    [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Data))
}

$dir=$OutputDirectory.TrimEnd('\')
Assert-ReviewPath $dir -NewOutput
if(Test-Path -LiteralPath $dir){throw 'Output directory exists'}
Assert-ReviewPath $BaselinePath
$inventory=[IO.File]::ReadAllBytes($BaselinePath)
$pin='445FE9136033710CCA9E2F4E6B7D6B315FDB27742B1A15AB12678C7759F61CE1'
if($inventory.Length -ne 1993 -or (Get-ReviewDigest $inventory) -cne $pin){throw 'Rollback inventory drift'}

$source=Join-Path $PSScriptRoot 'Inspect-Phase7G.ps1'
Assert-ReviewPath $source
$text=[Text.UTF8Encoding]::new($false,$true).GetString([IO.File]::ReadAllBytes($source)).TrimStart([char]0xfeff)
if([string]::IsNullOrWhiteSpace($text) -or $text -match '[^\x09\x0a\x0d\x20-\x7e]'){throw 'Require nonempty ASCII inspector'}
$text=$text.ReplaceLineEndings([string][char]10)
$tokens=$errors=$null
$null=[Management.Automation.Language.Parser]::ParseInput($text,[ref]$tokens,[ref]$errors)
if($errors.Count){throw "Inspector syntax error at line $($errors[0].Extent.StartLineNumber)"}
$inspector=[Text.Encoding]::ASCII.GetBytes($text)

$entries=[ordered]@{'Baseline.sha256'=$inventory;'Inspect-Phase7G.ps1'=$inspector}
[void](New-Item -ItemType Directory -Path $dir)
Assert-ReviewPath $dir
$zip=Join-Path $dir 'OFFICEASSIST-7G-R-Review.zip'
$archive=[IO.Compression.ZipFile]::Open($zip,'Create')
try{
    foreach($name in $entries.Keys){
        $entry=$archive.CreateEntry($name,'Optimal')
        $entry.LastWriteTime=[datetimeoffset]'2000-01-01T00:00:00Z'
        $entry.ExternalAttributes=0
        $stream=$entry.Open()
        try{$stream.Write($entries[$name],0,$entries[$name].Length)}
        finally{$stream.Dispose()}
    }
}finally{$archive.Dispose()}
[pscustomobject][ordered]@{
    zip=$zip;bytes=(Get-Item -LiteralPath $zip).Length;sha256=(Get-FileHash -LiteralPath $zip).Hash
    script_bytes=$inspector.Length;script_sha256=(Get-ReviewDigest $inspector);inventory_sha256=$pin
}|ConvertTo-Json -Compress
