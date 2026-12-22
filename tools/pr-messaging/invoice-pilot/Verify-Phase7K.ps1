#requires -Version 5.1
# Standalone read-only verification. Both digests come from outside this ZIP.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ZipPath,
    [Parameter(Mandatory)][ValidatePattern('\A[0-9a-fA-F]{64}\z')][string]$ExpectedSha256,
    [Parameter(Mandatory)][ValidatePattern('\A[0-9a-fA-F]{64}\z')][string]$ExpectedDriverSha256
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
if($PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or ![Environment]::Is64BitProcess -or
   $MyInvocation.InvocationName -eq '.'){throw 'Use separate 64-bit Windows PowerShell 5.1'}
if($ZipPath -notmatch '^C:\\[^\\]' -or $ZipPath.Substring(2) -match '[:/*?"<>|\x00-\x1f]|[. ](\\|$)' -or
   [IO.Path]::GetFullPath($ZipPath) -cne $ZipPath -or [IO.DriveInfo]::new('C').DriveType -ne 'Fixed'){
    throw 'Require a canonical absolute local ZIP path'
}
for($p=$ZipPath;$p;$p=[IO.Path]::GetDirectoryName($p)){
    if([IO.File]::GetAttributes($p) -band 1024){throw "Linked path $p"}
}
Add-Type -AssemblyName System.IO.Compression
$utf8=[Text.UTF8Encoding]::new($false,$true)
function Get-ArchiveDigest($Data){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{[BitConverter]::ToString($sha.ComputeHash($Data)).Replace('-','')}finally{$sha.Dispose()}
}
function Read-CheckedMember($Name,$Pin){
    if(!$entries.ContainsKey($Name)){throw "Missing file $Name"}
    $entry=$entries[$Name]
    $read=[IO.BinaryReader]::new($entry.Open())
    try{
        $bytes=$read.ReadBytes([int]$entry.Length)
        if($bytes.Length -ne $entry.Length -or $read.BaseStream.ReadByte() -ne -1){throw 'Length mismatch'}
        if((Get-ArchiveDigest $bytes) -cne $Pin){throw 'SHA256 mismatch'}
        $utf8.GetString($bytes)
    }catch{throw "$Name $($_.Exception.Message)"}finally{$read.Dispose()}
}
function Assert-Syntax($Name,[string]$Text){
    $tokens=$errors=$null
    $tree=[Management.Automation.Language.Parser]::ParseInput($Text.TrimStart([char]0xfeff),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw "Syntax error in $Name at line $($errors[0].Extent.StartLineNumber)"}
    if($Name -cne 'Invoke-Phase7K.ps1'){return}
    $definitions=@($tree.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst]})
    $unique=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($fn in $definitions){
        if(!$unique.Add($fn.Name)){throw "Duplicate definition in $Name $($fn.Name)"}
    }
    foreach($key in 'Get-KBinding','Read-KBaseline','Get-KTask','New-KConfig','Assert-GHost','Assert-KApproval',
                    'Assert-KProtected','New-KContext','Invoke-KTransaction'){
        if(!$unique.Contains($key)){throw "Missing definition in $Name $key"}
    }
    $calls=$tree.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst]},$false)
    $main=@($calls|ForEach-Object {$_.GetCommandName()}|Where-Object {$_ -in 'Assert-GHost','Assert-KApproval','Invoke-KTransaction'})
    if(($main -join '/') -cne 'Assert-GHost/Assert-KApproval/Invoke-KTransaction'){throw "Unexpected gate order in $Name"}
    if($Text -cnotmatch '\{"Install":"[0-9A-F]{64}","Recover":"[0-9A-F]{64}","Select":"[0-9A-F]{64}","Rollback":"[0-9A-F]{64}"\}'){
        throw "Missing commitments in $Name"
    }
}
# Inspect exactly the bytes hashed through this one non-sharing-for-write handle.
$file=[IO.File]::Open($ZipPath,'Open','Read','Read')
$archive=$null
try{
    if($file.Length -gt 2MB -or (Get-ArchiveDigest $file) -cne $ExpectedSha256.ToUpperInvariant()){
        throw "ZIP size or digest mismatch $ZipPath"
    }
    $file.Position=0
    $archive=[IO.Compression.ZipArchive]::new($file,'Read',$true)
    if($archive.Entries.Count -ne 21){throw 'Expected 21 ZIP entries'}
    $entries=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($e in $archive.Entries){
        $n=$e.FullName
        if($n -cnotmatch '\A(?:[A-Za-z0-9-]+/)*[A-Za-z0-9.-]+\z' -or $n.Contains('..') -or
           $e.ExternalAttributes -ne 0 -or $e.Length -lt 1 -or $e.Length -gt 256KB -or !$seen.Add($n)){
            throw "Unsafe, duplicate or invalid ZIP entry $n"
        }
        $entries.Add($n,$e)
    }
    $old=Read-CheckedMember 'Baseline.sha256' '445FE9136033710CCA9E2F4E6B7D6B315FDB27742B1A15AB12678C7759F61CE1'
    $new=Read-CheckedMember 'Payload.sha256' '94CBF5D1AABF53B22989873326937D2646C4FF7713D087534C650A910B00A082'
    $driver=Read-CheckedMember 'Invoke-Phase7K.ps1' $ExpectedDriverSha256.ToUpperInvariant()
    if($driver -match '@@DEFINITIONS@@|[^\x09\x0a\x20-\x7e]'){throw 'Invalid Invoke-Phase7K.ps1 source'}
    Assert-Syntax 'Invoke-Phase7K.ps1' $driver
    # Pinned inventories define the exact case-sensitive allowlist. Three
    # root members plus the 18 distinct payload names exhaust the archive.
    $prior=$old.TrimEnd([char]10).Split([char]10)
    $lines=$new.TrimEnd([char]10).Split([char]10)
    if($prior.Count -ne 18 -or $lines.Count -ne 18){throw 'Inventory length'}
    $scripts=1
    for($i=0;$i -lt 18;$i++){
        $row=$lines[$i]
        if($row -cnotmatch '\A[a-f0-9]{64}  [A-Za-z0-9./-]+\z' -or $prior[$i].Substring(66) -cne $row.Substring(66)){
            throw "Payload.sha256 path drift at row $($i+1)"
        }
        $name='payload/'+$row.Substring(66)
        $text=Read-CheckedMember $name $row.Substring(0,64).ToUpperInvariant()
        if($name.EndsWith('.ps1')){Assert-Syntax $name $text;$scripts++}
    }
    if($scripts -ne 15){throw 'Unexpected PowerShell count'}
    'PASS 21 regular files, both inventories, driver and 18 production files. All 15 scripts parse under Windows PowerShell 5.1. No extraction or execution.'
}finally{
    if($archive){$archive.Dispose()}
    $file.Dispose()
}
