#requires -Version 7.2
# WVE only. Read the verified 7G-R evidence without invoking a packaged script.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$EvidenceRoot,[Parameter(Mandatory)][string]$OutputDirectory)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
if($env:COMPUTERNAME -cne 'WES-VIDEOEDITOR'){throw 'WVE build only'}
$utf8=[Text.UTF8Encoding]::new($false,$true)
function Assert-ReviewPath($Path){
    if($Path -notmatch '^C:\\[^\\]' -or $Path.Substring(2) -match '[:/*?"<>|\x00-\x1f]|[. ](\\|$)' -or
        ![IO.Path]::GetFullPath($Path).Equals($Path,[StringComparison]::OrdinalIgnoreCase) -or
        [IO.DriveInfo]::new('C').DriveType -ne 'Fixed'){throw 'Use a canonical local path'}
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if([IO.File]::GetAttributes($p) -band 1024){throw 'Linked review path'}
        if(Test-Path -LiteralPath ([IO.Path]::Combine($p,'.git'))){throw 'External review path required'}
    }
}
function Digest([byte[]]$Bytes){[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes))}
function Read-Pinned($Path,$Pin){
    Assert-ReviewPath $Path
    $b=[IO.File]::ReadAllBytes($Path)
    if((Digest $b) -cne $Pin){throw "Prior evidence drift $Path"}
    return ,$b
}
$prior="$EvidenceRoot\Phase7GR"
$memo=Read-Pinned "$prior\Phase7G-R-return-WVE.txt" '8A161A76BCB9EB72F0E74E82367D7FB3E54EA5E26802CD4E66CB748BC08ECA6E'
$evidenceHash='8323934369F6C1E37901E4E9B0A34DA1756AE9F86F6E4288417E5F14871C36F9'
$json=@($utf8.GetString($memo) -split '\r?\n'|Where-Object { $_.StartsWith('{"phase":') })
if($json.Count -ne 1 -or (Digest ($utf8.GetBytes($json[0]))) -cne $evidenceHash){throw '7G-R report drift'}
$r=$json[0]|ConvertFrom-Json
if($r.package -cne 'OpenAI.Codex_26.1215.8310.0_x64__2p2nqsd0c76g0' -or
    $r.approved -or $r.enabled -or $r.windows_xml_syntax -cne 'PASS' -or $r.validation_calls -ne 1){throw 'Review scope drift'}
$reference='26.1215.8310.0:'+$r.bytes+':'+$r.cli+':'+$r.signer
$priorZip=Read-Pinned "$prior\final\OFFICEASSIST-7G-R-Review.zip" 'D6A4D2E6169A1ABFEA050E835A12BEC0FE6802C98D46619FF25246BBEEDF1CBB'
$archive=[IO.Compression.ZipArchive]::new([IO.MemoryStream]::new($priorZip,$false),'Read')
$files=@{}
try{
    foreach($item in $archive.Entries){
        $s=$item.Open()
        $mem=[IO.MemoryStream]::new()
        try{$s.CopyTo($mem);$files.Add($item.FullName,$mem.ToArray())}finally{$s.Dispose();$mem.Dispose()}
    }
}finally{$archive.Dispose()}
if($files.Count -ne 2 -or (Digest $files['Inspect-Phase7G.ps1']) -cne '4D0AF7D9B83B4C3D52517D8832C6DDDAC3D0A4E62267C9C9F0BF162DCC82F351' -or
   (Digest $files['Baseline.sha256']) -cne '445FE9136033710CCA9E2F4E6B7D6B315FDB27742B1A15AB12678C7759F61CE1'){throw 'Prior package drift'}
$tokens=$errors=$null
$tree=[Management.Automation.Language.Parser]::ParseInput($utf8.GetString($files['Inspect-Phase7G.ps1']),[ref]$tokens,[ref]$errors)
if($errors.Count){throw 'Prior syntax'}
# The exact archive above pins all input definitions. Omit proposal construction,
# validation, the old driver and all executable entry-point statements.
$parts=@(foreach($stmt in $tree.EndBlock.Statements){
    if($stmt -is [Management.Automation.Language.FunctionDefinitionAst] -and
       $stmt.Name -cnotin 'New-GProposal','Test-GWindowsSyntax','Invoke-GCheck'){$stmt.Extent.Text}
})
if($parts.Count -ne 23){throw "Unexpected definition count $($parts.Count)"}
$source=[IO.File]::ReadAllText("$PSScriptRoot\Version-Phase7H.ps1.in",$utf8).ReplaceLineEndings([string][char]10)
$source=$source.Replace('@@READ_ONLY@@',($parts -join [char]10)).Replace('@@REFERENCE@@',$reference).Replace('@@IDENTITY@@',$r.oa_identity).Replace('@@EVIDENCE@@',$evidenceHash)
if($source -match '@@|[^\x09\x0a\x0d\x20-\x7e]|RegisterTask|Invoke-GCheck|Test-GWindowsSyntax'){throw 'Unexpected output scope'}
$null=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
if($errors.Count){throw "Syntax error line $($errors[0].Extent.StartLineNumber)"}
$driver=$utf8.GetBytes($source)
$dir=$OutputDirectory.TrimEnd('\')
Assert-ReviewPath ([IO.Path]::GetDirectoryName($dir))
if($dir -notmatch '^C:\\' -or $dir.Substring(2) -match '[:/*?"<>|\x00-\x1f]|[. ](\\|$)' -or
   [IO.Path]::GetFullPath($dir) -ine $dir -or (Test-Path -LiteralPath $dir)){throw 'New local output directory required'}
[void](New-Item -ItemType Directory -Path $dir)
Assert-ReviewPath $dir
$zip="$dir\OFFICEASSIST-7H-Version.zip"
$entries=[ordered]@{'Baseline.sha256'=$files['Baseline.sha256'];'Version-Phase7H.ps1'=$driver}
$z=[IO.Compression.ZipFile]::Open($zip,'Create')
try{
    foreach($n in $entries.Keys){
        $e=$z.CreateEntry($n,'Optimal')
        $e.LastWriteTime=[datetimeoffset]'2000-01-01T00:00:00Z'
        $e.ExternalAttributes=0
        $stream=$e.Open()
        try{$stream.Write($entries[$n],0,$entries[$n].Length)}finally{$stream.Dispose()}
    }
}finally{$z.Dispose()}
[ordered]@{zip=$zip;bytes=([IO.FileInfo]::new($zip)).Length;sha256=(Get-FileHash -LiteralPath $zip).Hash
    script_bytes=$driver.Length;script_sha256=(Digest $driver);inventory_sha256=(Digest $entries['Baseline.sha256'])}|ConvertTo-Json -Compress
