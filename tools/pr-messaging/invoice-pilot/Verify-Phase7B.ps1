#requires -Version 5.1
# Independent review only. Supply the ZIP digest separately from the archive.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ZipPath,
    [Parameter(Mandatory)][ValidatePattern('\A[0-9a-fA-F]{64}\z')][string]$ExpectedSha256
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
Add-Type -AssemblyName System.IO.Compression
$utf8=[Text.UTF8Encoding]::new($false,$true)
$baseline='445fe9136033710cca9e2f4e6b7d6b315fdb27742b1a15ab12678c7759f61ce1'
$guarded=@('media/low-token/Invoke-LowTokenWorker.ps1','media/low-token/Invoke-CodexQueueAdapter.ps1',
           'media/low-token/Invoke-ManagerCommand.ps1','media/manager-bundle/Manage-ProjectRoomMessage.ps1')
function Get-ReviewHash($InputData){
    [BitConverter]::ToString($sha.ComputeHash($InputData)).Replace('-','').ToLowerInvariant()
}
function Read-ReviewBytes($Entry){
    if($Entry.Length -lt 1 -or $Entry.Length -gt 512KB -or ($Entry.ExternalAttributes -band 0x410) -or
       (($Entry.ExternalAttributes -shr 16) -band 0xf000) -notin 0,0x8000){throw 'Invalid ZIP entry'}
    $buffer=[byte[]]::new($Entry.Length)
    $stream=$Entry.Open()
    try{
        $offset=0
        while($offset -lt $buffer.Length){
            $n=$stream.Read($buffer,$offset,$buffer.Length-$offset)
            if(!$n){throw 'Short ZIP entry'}
            $offset+=$n
        }
        if($stream.ReadByte() -ne -1){throw 'Oversized ZIP entry'}
        return ,$buffer
    }finally{$stream.Dispose()}
}

# Hash and inspect a single retained read handle. No package code is loaded.
$item=Get-Item -LiteralPath $ZipPath -Force
if($item -isnot [IO.FileInfo]){throw 'ZIP file required'}
$file=[IO.File]::Open($item.FullName,'Open','Read','Read')
$sha=[Security.Cryptography.SHA256]::Create()
$archive=$null
try{
    if($file.Length -gt 2MB -or (Get-ReviewHash $file) -ine $ExpectedSha256){throw 'ZIP drift'}
    $file.Position=0
    $archive=[IO.Compression.ZipArchive]::new($file,'Read',$true)
    if($archive.Entries.Count -ne 22){throw 'ZIP entry count'}
    $data=[Collections.Generic.Dictionary[string,byte[]]]::new([StringComparer]::Ordinal)
    $total=0
    foreach($entry in $archive.Entries){
        $name=$entry.FullName
        $total+=$entry.Length
        if($total -gt 4MB -or $data.ContainsKey($name)){throw 'Oversized or duplicate ZIP entry'}
        $data.Add($name,(Read-ReviewBytes $entry))
    }
    if((Get-ReviewHash $data['Baseline.sha256']) -cne $baseline){throw 'Baseline drift'}
    [string[]]$names=@('Baseline.sha256','Review.json','Transition.ps1')
    foreach($row in $utf8.GetString($data['Baseline.sha256']).TrimEnd().Split([char]10)){
        $names+='media/'+$row.Substring(66)
    }
    [Array]::Sort($names,[StringComparer]::Ordinal)
    if($names.Count -ne 21 -or !$data.ContainsKey('PACKAGE.sha256')){throw 'Incomplete archive'}
    $lines=foreach($name in $names){
        if(!$data.ContainsKey($name)){throw "Missing file $name"}
        (Get-ReviewHash $data[$name])+'  '+$name
    }
    if(!$utf8.GetString($data['PACKAGE.sha256']).Equals(($lines -join [char]10)+[char]10)){throw 'Inventory drift'}

    $review=$utf8.GetString($data['Review.json']) | ConvertFrom-Json
    if($review.approved -isnot [bool] -or $review.approved -or $review.status -cne 'ReviewOnly' -or
       $review.source -cne '0.4.15' -or $review.target -cne '0.4.16'){throw 'Invalid review scope'}
    foreach($name in $names){
        if($name -notlike '*.ps1' -and $name -notlike '*.vbs'){continue}
        $source=$utf8.GetString($data[$name]) -replace '^\uFEFF',''
        if($name -like '*.vbs'){
            if($source -cnotmatch '\A\s*(?:Option Explicit[ \t]*\r?\n\s*)?WScript\.Quit 87[ \t]*(?:\r?\n|\z)'){
                throw 'Hidden launcher guard missing'
            }
            continue
        }
        $tokens=$errors=$null
        $ast=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
        if($errors.Count){throw "Syntax error in $name"}
        if($name -cin $guarded -and ($ast.BeginBlock -or $ast.ProcessBlock -or $ast.DynamicParamBlock -or
           $ast.EndBlock.Traps -or !$ast.EndBlock.Statements[0].Extent.Text.Equals("throw 'UnboundPhase7B'"))){throw "Missing guard in $name"}
    }
    'PASS 22 entries, 21 fingerprints, review scope, syntax and five launch guards. No extraction or execution.'
}finally{
    if($archive){$archive.Dispose()}
    $file.Dispose()
    $sha.Dispose()
}
