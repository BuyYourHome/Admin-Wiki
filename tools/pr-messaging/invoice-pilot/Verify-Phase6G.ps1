# Standalone archive inspection. No extraction or loading packaged code.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Zip,
      [Parameter(Mandatory)][string]$ExpectedZipHash,
      [Parameter(Mandatory)][string]$ExpectedInstallerHash)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression
$sha=[Security.Cryptography.SHA256]::Create()
function Digest($stream){[BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','')}
$expected=@{
    'Baseline.sha256'='445FE9136033710CCA9E2F4E6B7D6B315FDB27742B1A15AB12678C7759F61CE1'
    'Inspect-Phase6.ps1'='9958B4E65F2E29A05842D315F852BA17BDAC4DC8B35A490E873DD5A8F65AA2D0'
    'Stage-Phase6E.ps1'='34A22D59C82317BC46E919EFA48ADD2A75F2F08FEDC85117CC675B3F37F144B5'
    'Install-Phase6G.ps1'=$ExpectedInstallerHash
    'media/SHA256SUMS'='714050F9CDA51EF1AF837A96867701B5ADD766F83897F523788BCD96681E2DC6'
}
$file=[IO.File]::Open($Zip,'Open','Read','Read')
try{
    if((Digest $file) -ine $ExpectedZipHash){throw 'ZIP drift'}
    $file.Position=0
    $archive=[IO.Compression.ZipArchive]::new($file,'Read',$true)
    try{
        if($archive.Entries.Count -ne 22){throw 'Entry count'}
        $actual=@{}
        foreach($entry in $archive.Entries){
            $name=$entry.FullName
            if($name -cnotmatch '^[a-zA-Z0-9./-]+$' -or $name.Contains('..') -or $entry.Length -gt 1048576 -or
               $actual.ContainsKey($name) -or ($entry.ExternalAttributes -band 1024) -or
               (($entry.ExternalAttributes -shr 16) -band 61440) -eq 40960){throw "Unsafe entry $name"}
            $s=$entry.Open()
            try{$actual.Add($name,(Digest $s))}finally{$s.Dispose()}
        }
        if($actual['media/SHA256SUMS'] -cne $expected['media/SHA256SUMS']){throw 'Inventory drift'}
        $reader=[IO.StreamReader]::new($archive.GetEntry('media/SHA256SUMS').Open())
        try{
            while($null -ne ($line=$reader.ReadLine())){
                if($line -cnotmatch '^([a-f0-9]{64})  ([a-zA-Z0-9./-]+)$'){throw 'Inventory syntax'}
                $expected.Add(('media/'+$Matches[2]),$Matches[1])
            }
        }finally{$reader.Dispose()}
        foreach($key in $expected.Keys){
            if($key -cnotin $actual.Keys -or $actual[$key] -ine $expected[$key]){throw "File drift $key"}
        }
        if($expected.Count -ne 22){throw 'Incomplete inventory'}
        'PASS 22 entries, guarded payload and separate installer digest. No extraction.'
    }finally{$archive.Dispose()}
}finally{$file.Dispose();$sha.Dispose()}
