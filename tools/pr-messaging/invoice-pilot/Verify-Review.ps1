# Reads the ZIP without extracting, loading or executing its contents.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Zip,[Parameter(Mandatory)][string]$ExpectedZipSha256)
$ErrorActionPreference='Stop'
$inventory='47cdb854704e9e10783184791e76c4f9fb6a94a85c4250e4bb3d8b82284c2973'
Add-Type -AssemblyName System.IO.Compression
$stream=[IO.File]::Open($Zip,'Open','Read','Read')
$sha=[Security.Cryptography.SHA256]::Create()
function Get-StreamDigest($Source){[BitConverter]::ToString($sha.ComputeHash($Source)).Replace('-','').ToLowerInvariant()}
try{
    if($ExpectedZipSha256 -notmatch '^[a-f0-9]{64}$' -or (Get-StreamDigest $stream) -ine $ExpectedZipSha256){throw 'Archive drift'}
    $stream.Position=0
    $archive=[IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Read,$true)
    if($archive.Entries.Count -ne 18){throw 'Inventory count'}
    $index=$archive.GetEntry('SHA256SUMS')
    if(!$index -or $index.Length -gt 8192){throw 'Missing inventory'}
    $reader=$index.Open()
    try{if((Get-StreamDigest $reader) -cne $inventory){throw 'Inventory drift'}}finally{$reader.Dispose()}
    $reader=[IO.StreamReader]::new($index.Open())
    $seen=@{}
    try{
        while($null -ne ($line=$reader.ReadLine())){
            if($line -cnotmatch '^([a-f0-9]{64})  ([A-Za-z0-9./-]+)$'){throw 'Invalid inventory'}
            $expected=$Matches[1];$name=$Matches[2]
            $entry=$archive.GetEntry($name)
            if(!$entry -or $seen.ContainsKey($name) -or $entry.Length -gt 1048576){throw 'Invalid entry'}
            $seen[$name]=$true
            $data=$entry.Open()
            try{if((Get-StreamDigest $data) -cne $expected){throw "Entry drift $name"}}finally{$data.Dispose()}
        }
    }finally{$reader.Dispose()}
    if($seen.Count -ne 17){throw 'Incomplete review set'}
    'PASS 17 verified files plus inventory. Review only.'
}finally{if($archive){$archive.Dispose()};$stream.Dispose();$sha.Dispose()}
