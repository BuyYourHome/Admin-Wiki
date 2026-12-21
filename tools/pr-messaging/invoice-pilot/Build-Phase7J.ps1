#requires -Version 7.2
# WVE offline only. The installer itself never enters the OA preflight ZIP.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$EvidenceRoot,
    [Parameter(Mandatory)][string]$OutputDirectory,
    [Parameter(Mandatory)][string]$InstallerSha256
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
if($env:COMPUTERNAME -cne 'WES-VIDEOEDITOR'){throw 'WVE build only'}
if($InstallerSha256 -cnotmatch '\A[0-9A-F]{64}\z' -or $InstallerSha256 -ceq ('0'*64)){
    throw 'Supply the exact uppercase SHA256 of the offline installer'
}
if((Get-FileHash -LiteralPath "$PSScriptRoot\Install-Phase7J.ps1").Hash -cne $InstallerSha256){throw 'Offline installer drift'}
$utf8=[Text.UTF8Encoding]::new($false,$true)
function Assert-JPath($Path,[switch]$New){
    if($Path -notmatch '^C:\\[^\\]' -or $Path.Substring(2) -match '[:/*?"<>|\x00-\x1f]|[. ](\\|$)' -or
       ![IO.Path]::GetFullPath($Path).Equals($Path,[StringComparison]::OrdinalIgnoreCase) -or
       [IO.DriveInfo]::new('C').DriveType -ne 'Fixed'){throw 'Canonical local path required'}
    if($New){
        if(Test-Path -LiteralPath $Path){throw 'Use a fresh output directory'}
        $Path=[IO.Path]::GetDirectoryName($Path)
    }
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if([IO.File]::GetAttributes($p) -band 1024){throw 'Linked review path'}
        if(Test-Path -LiteralPath ([IO.Path]::Combine($p,'.git'))){throw 'External review path required'}
    }
}
function Digest([byte[]]$Data){[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Data))}
function Read-JPinned($Path,$Pin){
    Assert-JPath $Path
    $bytes=[IO.File]::ReadAllBytes($Path)
    if((Digest $bytes) -cne $Pin){throw "Prior evidence drift $Path"}
    return ,$bytes
}
function Read-JArchive($Path,$Pin,$ScriptName,$ScriptPin){
    $bytes=Read-JPinned $Path $Pin
    $archive=[IO.Compression.ZipArchive]::new([IO.MemoryStream]::new($bytes,$false),'Read')
    $files=@{}
    try{
        foreach($entry in $archive.Entries){
            $stream=$entry.Open()
            $buf=[IO.MemoryStream]::new()
            try{$stream.CopyTo($buf);$files.Add($entry.FullName,$buf.ToArray())}
            finally{$stream.Dispose();$buf.Dispose()}
        }
    }finally{$archive.Dispose()}
    if($files.Count -ne 2 -or (Digest $files[$ScriptName]) -cne $ScriptPin -or
       (Digest $files['Baseline.sha256']) -cne '445FE9136033710CCA9E2F4E6B7D6B315FDB27742B1A15AB12678C7759F61CE1'){
        throw "Reviewed archive mismatch $Path"
    }
    $files
}
function Get-JDefinitions([byte[]]$Script){
    $tokens=$errors=$null
    $tree=[Management.Automation.Language.Parser]::ParseInput($utf8.GetString($Script),[ref]$tokens,[ref]$errors)
    if($errors.Count){throw 'Prior syntax'}
    $definitions=[ordered]@{}
    foreach($stmt in $tree.EndBlock.Statements){
        if($stmt -is [Management.Automation.Language.FunctionDefinitionAst]){
            $definitions.Add($stmt.Name,$stmt.Extent.Text)
        }
    }
    $definitions
}

$dir=$OutputDirectory.TrimEnd('\')
Assert-JPath $dir -New
$gRoot="$EvidenceRoot\Phase7GR"
$hRoot="$EvidenceRoot\Phase7H"
$memo=Read-JPinned "$gRoot\Phase7G-R-return-WVE.txt" '8A161A76BCB9EB72F0E74E82367D7FB3E54EA5E26802CD4E66CB748BC08ECA6E'
$gPin='8323934369F6C1E37901E4E9B0A34DA1756AE9F86F6E4288417E5F14871C36F9'
$lines=@($utf8.GetString($memo) -split '\r?\n'|Where-Object { $_.StartsWith('{"phase":') })
if($lines.Count -ne 1 -or (Digest $utf8.GetBytes($lines[0])) -cne $gPin){throw '7G-R report drift'}
$g=$lines[0]|ConvertFrom-Json
$hPin='8F989A176097F69738CD28B17D228942E8C821666CB5D6DB697894887DE9ADB2'
$raw=$utf8.GetString((Read-JPinned "$hRoot\Phase7H-return-OA.json" $hPin))
$h=$raw|ConvertFrom-Json
if($g.scope -cne 'ReadOnly' -or $g.validation_calls -ne 1 -or $g.windows_xml_syntax -cne 'PASS' -or
   $g.task_seconds_proposed -ne 390 -or $g.trigger_override -or $h.scope -cne 'VersionOnly' -or
   $h.evidence -cne $gPin -or $h.enabled -or $h.approved -or $h.calls -ne 1 -or $h.exit -ne 0 -or
   $h.postcheck -cne 'PASS' -or $h.version -cne 'codex-cli 0.179.0' -or
   $h.package -cne 'OpenAI.Codex_26.1215.8310.0_x64__2p2nqsd0c76g0'){throw 'Observation scope drift'}
foreach($key in 'approved','enabled','package','bytes','signer','cli','oa_identity','original','task_markers','holds'){
    if(!$g.$key.Equals($h.$key)){throw "Report mismatch $key"}
}
# Preserve the exact timestamp spelling. ConvertFrom-Json can coerce it to a date.
if($raw -cnotmatch '"started":"([0-9T.:\-+]+)"'){throw 'Missing guard timestamp'}
$guardBytes=[Text.Encoding]::ASCII.GetBytes("$($Matches[1]) $gPin $($g.cli)")
$guard=Digest $guardBytes
if($guardBytes.Length -ne 163 -or $guard -cne '853C1AEA1CF27DCCB225593278CB17198D68FDCA3174AE1DB036C5FCBBC853AE'){
    throw '7H guard derivation mismatch'
}
$lab="$EvidenceRoot\Phase7I\verified\lab-a0b1ef63c34e.tmp"
$proof=$utf8.GetString((Read-JPinned "$lab\offline-7I.json" 'AF8F4DD0BA8F888C6F7AA071EFE724F1FFE5595150F29EA2EFEF3640FD712726'))|ConvertFrom-Json
if($proof.scope -cne 'OfflineReviewOnly' -or $proof.enabled -or $proof.approved -or $proof.dispatch_allowed -or
   $proof.observation_7gr -cne $gPin -or $proof.observation_7h -cne $hPin -or $proof.identity -cne $h.oa_identity -or
   $proof.cli.version -cne $h.version -or $proof.cli.sha256 -cne $h.cli -or $proof.proposed -cne $g.proposed -or
   $proof.original -cne $g.original -or $proof.restored -cne $g.original){throw 'Prior rehearsal drift'}
$null=Read-JPinned "$EvidenceRoot\Phase7E\Task-7E-R.utf8.txt" $g.original
$null=Read-JPinned "$lab\candidate.utf8.txt" $g.proposed
$null=Read-JPinned "$lab\restored.utf8.txt" $g.original

# Reuse only verified definitions. Never import, execute or extract either driver.
$gr=Read-JArchive "$gRoot\final\OFFICEASSIST-7G-R-Review.zip" 'D6A4D2E6169A1ABFEA050E835A12BEC0FE6802C98D46619FF25246BBEEDF1CBB' 'Inspect-Phase7G.ps1' '4D0AF7D9B83B4C3D52517D8832C6DDDAC3D0A4E62267C9C9F0BF162DCC82F351'
$hr=Read-JArchive "$hRoot\final\OFFICEASSIST-7H-Version.zip" '4DEAC3C08283E44748929BAC8F05D9CC71984F2FA01697742432BBBE6D156A85' 'Version-Phase7H.ps1' '1A5224DF5246676340C065E260C6FE61A1D4577133AD3BF9DA1F5C389CB1306C'
$gd=Get-JDefinitions $gr['Inspect-Phase7G.ps1']
$hd=Get-JDefinitions $hr['Version-Phase7H.ps1']
$parts=@(foreach($key in $hd.Keys){
    if($gd.Contains($key)){
        if(!$hd[$key].Equals($gd[$key])){throw "Definition mismatch $key"}
        $hd[$key]
    }
})
if($parts.Count -ne 23){throw 'Prior function count'}
$parts+=$hd['Assert-HFile']
$parts+=$gd['New-GProposal']
$reference='26.1215.8310.0:'+$g.bytes+':'+$g.cli+':'+$g.signer
$source=[IO.File]::ReadAllText("$PSScriptRoot\Phase7J-Preflight.ps1.in",$utf8).ReplaceLineEndings([string][char]10)
$source=$source.Replace('@@READ_ONLY@@',($parts -join [char]10)).Replace('@@REFERENCE@@',$reference).Replace('@@IDENTITY@@',$g.oa_identity)
$source=$source.Replace('@@EVIDENCE@@',$gPin).Replace('@@OBSERVATION@@',$hPin).Replace('@@GUARD@@',$guard).Replace('@@RUNTIME@@',$h.version).Replace('@@INSTALLER@@',$InstallerSha256)
if($source -match '@@|[^\x09\x0a\x0d\x20-\x7e]|RegisterTask|Invoke-GCheck|Test-GWindowsSyntax|Start-Process|Invoke-HProcess|ProcessStartInfo|--version|CreateNew|WriteAll|Set-ScheduledTask'){
    throw 'Unexpected driver scope'
}
$tokens=$errors=$null
$null=[Management.Automation.Language.Parser]::ParseInput($source,[ref]$tokens,[ref]$errors)
if($errors.Count){throw "Syntax error line $($errors[0].Extent.StartLineNumber)"}
$driver=$utf8.GetBytes($source)
[void](New-Item -ItemType Directory -Path $dir)
Assert-JPath $dir
$zip="$dir\OFFICEASSIST-7J-Preflight.zip"
$entries=[ordered]@{'Baseline.sha256'=$hr['Baseline.sha256'];'Preflight-Phase7J.ps1'=$driver}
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
[ordered]@{
    zip=$zip;bytes=([IO.FileInfo]::new($zip)).Length;sha256=(Get-FileHash -LiteralPath $zip).Hash
    script_bytes=$driver.Length;script_sha256=(Digest $driver);inventory_sha256=(Digest $entries['Baseline.sha256'])
    installer_sha256=$InstallerSha256
}|ConvertTo-Json -Compress
