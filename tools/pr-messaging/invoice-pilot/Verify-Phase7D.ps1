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
$policy='c65183cf5c567dd1fba436af92a0ad6152960cf3c370b06a6b925e4ab772062c'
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
    if($archive.Entries.Count -ne 8){throw 'ZIP entry count'}
    $data=[Collections.Generic.Dictionary[string,byte[]]]::new([StringComparer]::Ordinal)
    $total=0
    foreach($entry in $archive.Entries){
        $name=$entry.FullName
        $total+=$entry.Length
        if($total -gt 4MB -or $data.ContainsKey($name)){throw 'Oversized or duplicate ZIP entry'}
        $data.Add($name,(Read-ReviewBytes $entry))
    }
    [string[]]$names=@('OA-Phase7B.zip','Verify-Phase7B.ps1','Phase7D.json','Verify-Phase7D.ps1',
                        'Phase7D-Task.ps1','Phase7D-Recovery.ps1','Phase7D-Plan.ps1')
    [Array]::Sort($names,[StringComparer]::Ordinal)
    if(!$data.ContainsKey('PACKAGE.sha256')){throw 'Missing inventory'}
    $lines=foreach($name in $names){
        if(!$data.ContainsKey($name)){throw "Missing file $name"}
        (Get-ReviewHash $data[$name])+'  '+$name
    }
    if(!$utf8.GetString($data['PACKAGE.sha256']).Equals(($lines -join [char]10)+[char]10)){throw 'Inventory drift'}
    if((Get-ReviewHash $data['Phase7D.json']) -cne $policy){throw 'Review policy drift'}
    $review=$utf8.GetString($data['Phase7D.json']) | ConvertFrom-Json
    if($review.scope -cne 'OfflineReviewOnly' -or $review.enabled -or $review.approved -or
       $review.dispatch_allowed -or $review.release_allowed -or $review.replay_allowed -or
       $review.source -cne '0.4.15' -or $review.target -cne '0.4.16' -or $review.tick_seconds -ne 360 -or
       $review.task_seconds -ne 390 -or $review.trigger_seconds -ne 390 -or $review.overlap -cne 'IgnoreNew' -or
       $review.interval_seconds -ne 60){throw 'Invalid scope'}
    if($data['OA-Phase7B.zip'].Length -ne 79945 -or (Get-ReviewHash $data['OA-Phase7B.zip']) -ine $review.review_sha256 -or
       (Get-ReviewHash $data['Verify-Phase7B.ps1']) -cne '76a8d2efcab9ca5c1942acb2eac1a0a06e30497eeda2f9c6df3ea7e77d862c04'){
        throw 'Prior review drift'
    }
    foreach($name in $names){
        if($name -notlike '*.ps1'){continue}
        $tokens=$errors=$null
        $ast=[Management.Automation.Language.Parser]::ParseInput($utf8.GetString($data[$name]),[ref]$tokens,[ref]$errors)
        if($errors.Count){throw "Syntax error in $name"}
        if($name -like 'Phase7D-*.ps1'){
            if($ast.BeginBlock -or $ast.ProcessBlock -or $ast.DynamicParamBlock -or $ast.ParamBlock -or
               $ast.UsingStatements.Count -or $ast.EndBlock.Traps -or !$ast.EndBlock.Statements.Count){throw "Unexpected script block $name"}
            foreach($statement in $ast.EndBlock.Statements){
                if($statement -isnot [Management.Automation.Language.FunctionDefinitionAst]){throw "Unexpected statement $name"}
            }
        }
    }
    'PASS 8 files, 7 fingerprints, prior review, offline policy and syntax. No extraction or execution.'
}finally{
    if($archive){$archive.Dispose()}
    $file.Dispose()
    $sha.Dispose()
}
