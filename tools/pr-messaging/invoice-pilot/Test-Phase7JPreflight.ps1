#requires -Version 5.1
# WVE offline only. Verify the exact archive before loading any definitions.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$EvidenceRoot,
    [Parameter(Mandatory)][string]$ZipPath,
    [Parameter(Mandatory)][string]$ExpectedHash,
    [Parameter(Mandatory)][string]$ScriptHash,
    [Parameter(Mandatory)][string]$InstallerSha256
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
if($env:COMPUTERNAME -cne 'WES-VIDEOEDITOR' -or $PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or
   ![Environment]::Is64BitProcess -or $MyInvocation.InvocationName -eq '.'){throw 'WVE x64 Windows PowerShell 5.1 -File only'}
$utf8=[Text.UTF8Encoding]::new($false,$true)
$script:refusals=0
function Check($Condition,$Label){if(!$Condition){throw "Failed $Label"}}
function Reject($Label,[scriptblock]$Case){
    try{& $Case|Out-Null}catch{
        if(!$_.Exception.Message.Contains($Label)){throw}
        $script:refusals++
        return
    }
    throw "Failed to reject $Label"
}
function Digest([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{[BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','')}finally{$sha.Dispose()}
}
function CheckPath([string]$Path){
    if($Path -notmatch '^C:\\' -or $Path.Substring(2) -match '[:/*?"<>|\x00-\x1f]|[. ](\\|$)' -or
       [IO.Path]::GetFullPath($Path) -ine $Path -or [IO.DriveInfo]::new('C').DriveType -ne 'Fixed'){throw 'Require canonical local path'}
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if(([IO.File]::GetAttributes($p) -band 1024) -or (Test-Path -LiteralPath ([IO.Path]::Combine($p,'.git')))){
            throw 'Use an unlinked path outside Git'
        }
    }
}
function ReadText($Path,$Hash){
    CheckPath $Path
    $bytes=[IO.File]::ReadAllBytes($Path)
    Check ((Digest $bytes) -ceq $Hash) "input hash $Path"
    $utf8.GetString($bytes)
}
$inventoryPin='445FE9136033710CCA9E2F4E6B7D6B315FDB27742B1A15AB12678C7759F61CE1'
$driverName='Preflight-Phase7J.ps1'
Add-Type -AssemblyName System.IO.Compression
function ReadArchive([byte[]]$Data,$Pin,$InspectorPin){
    Check ((Digest $Data) -ceq $Pin) 'ZIP digest'
    $z=[IO.Compression.ZipArchive]::new([IO.MemoryStream]::new($Data,$false),'Read')
    try{
        $files=@{}
        Check ($z.Entries.Count -eq 2) 'entry count'
        foreach($e in $z.Entries){
            $name=$e.FullName
            Check ($name -cin $driverName,'Baseline.sha256' -and !$files.ContainsKey($name) -and
                   $e.ExternalAttributes -eq 0 -and $e.Length -gt 0 -and $e.Length -le 64KB) 'entry type'
            $reader=[IO.BinaryReader]::new($e.Open())
            try{
                $bytes=$reader.ReadBytes([int]$e.Length)
                Check ($bytes.Length -eq $e.Length -and $reader.BaseStream.ReadByte() -eq -1) 'entry length'
                $files.Add($name,$bytes)
            }finally{$reader.Dispose()}
        }
        Check ((Digest $files[$driverName]) -ceq $InspectorPin) 'script digest'
        Check ((Digest $files['Baseline.sha256']) -ceq $inventoryPin) 'inventory digest'
        $files
    }finally{$z.Dispose()}
}
function CheckDriver($Source,$InstallerHash){
    # Pin the reviewed bytes independently of the supplied ZIP/script hashes.
    # Only the single installer reference varies between builds.
    Check ($InstallerHash -cmatch '\A[0-9A-F]{64}\z' -and $InstallerHash -cne ('0'*64)) 'installer digest'
    $literal='$spec.installer='''+$InstallerHash+''''
    Check ($Source.Contains($literal)) 'installer reference'
    $fixed=$Source.Replace($literal,'$spec.installer=''@@INSTALLER@@''')
    Check ((Digest $utf8.GetBytes($fixed)) -ceq '823D44DEF5A9F0B1B521B96B58713523251A81B92A6624FE2073BF21AF66E725') 'reviewed source'
    $tokens=$errors=$null
    $tree=[Management.Automation.Language.Parser]::ParseInput($Source,[ref]$tokens,[ref]$errors)
    Check (!$errors.Count -and !$tree.ParamBlock.Parameters.Count) 'PowerShell syntax or arguments'
    Check ($Source -notmatch 'RegisterTask|(?:Set|Register|Enable|Start|Disable|Stop|Unregister)-ScheduledTask|Test-GWindowsSyntax|Start-Process|Invoke-Expression|Invoke-HProcess|ProcessStartInfo|--version|CreateNew|WriteAll|Remove-Item|Set-Content|Copy-Item') 'operational surface'
    $calls=$tree.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst]},$true)
    foreach($cmd in $calls){
        Check ($cmd.GetCommandName() -and !$cmd.Redirections.Count) 'dynamic command or redirection'
        if($cmd.GetCommandName() -eq 'New-Object'){Check ($cmd.Extent.Text -ceq "New-Object -ComObject 'Schedule.Service'") 'unexpected COM object'}
    }
    foreach($call in $tree.FindAll({param($n) $n -is [Management.Automation.Language.InvokeMemberExpressionAst]},$true)){
        Check ($call.Member.Value -notin 'Start','Run','RunEx','RegisterTaskDefinition','DeleteTask','Write','WriteByte','Flush','Move','Copy','Delete','Kill') 'operational method'
        if($call.Member.Value -eq 'Open'){Check ($call.Extent.Text.EndsWith(",'Open','Read','Read')")) 'write-capable handle'}
    }
    $steps=@($tree.EndBlock.Statements|Where-Object {$_ -isnot [Management.Automation.Language.FunctionDefinitionAst]})
    Check ($steps[3].Extent.Text -ceq '$spec=Get-JBinding' -and $steps[4].Extent.Text -ceq 'Assert-GHost $spec') 'host gate order'
    $tree
}
CheckPath $EvidenceRoot
CheckPath $ZipPath
Check (([IO.FileInfo]::new($ZipPath)).Length -le 128KB) 'archive size'
$zipBytes=[IO.File]::ReadAllBytes($ZipPath)
$items=ReadArchive $zipBytes $ExpectedHash $ScriptHash
Reject 'ZIP digest' {ReadArchive $zipBytes ('0'*64) $ScriptHash}
Reject 'script digest' {ReadArchive $zipBytes $ExpectedHash ('0'*64)}
# Recompute the outer digest of each malformed in-memory archive. Every
# structural check and the independently supplied inner pins still apply.
function Test-ChangedArchive([string]$Name,[int]$Attributes=0){
    $memory=[IO.MemoryStream]::new()
    $z=[IO.Compression.ZipArchive]::new($memory,'Create',$true)
    try{
        foreach($n in $driverName,$Name){
            $e=$z.CreateEntry($n)
            $e.ExternalAttributes=$Attributes
            $s=$e.Open()
            try{$s.Write($items[$driverName],0,$items[$driverName].Length)}finally{$s.Dispose()}
        }
    }finally{$z.Dispose();$bytes=$memory.ToArray();$memory.Dispose()}
    ReadArchive $bytes (Digest $bytes) $ScriptHash
}
Reject 'entry type' {Test-ChangedArchive $driverName}
Reject 'entry type' {Test-ChangedArchive '..\Baseline.sha256'}
Reject 'entry type' {Test-ChangedArchive 'Baseline.sha256' 1024}
Reject 'inventory digest' {Test-ChangedArchive 'Baseline.sha256'}
$driver=$utf8.GetString($items[$driverName])
$ast=CheckDriver $driver $InstallerSha256
Reject 'installer digest' {CheckDriver $driver ('0'*64)}
Reject 'installer reference' {CheckDriver ($driver.Replace($InstallerSha256,'@@INSTALLER@@')) $InstallerSha256}
Reject 'reviewed source' {CheckDriver ($driver+' ') $InstallerSha256}
$defs=@($ast.EndBlock.Statements|Where-Object {$_ -is [Management.Automation.Language.FunctionDefinitionAst]})
# 23 definitions common to 7G-R and 7H, Assert-HFile from 7H and New-GProposal from 7G-R.
Check ($defs.Count -eq 28 -and (Digest $utf8.GetBytes(($defs[0..24].Extent.Text -join [char]10))) -ceq
    '43D6203B3137B3AF75CD1FE454A189D9D6175561877E97187B6C72820CB8DA46') 'previously reviewed definitions'
foreach($def in $defs){. ([scriptblock]::Create($def.Extent.Text))}
$spec=Get-JBinding
Reject 'Host expected OFFICEASSIST' {Assert-GHost $spec}
'PASS 7J archive, exact script and inventory, PS 5.1 syntax, WVE refusal, no CLI launch or scheduler validation method.'

$observation='8F989A176097F69738CD28B17D228942E8C821666CB5D6DB697894887DE9ADB2'
$h=ReadText "$EvidenceRoot\Phase7H\Phase7H-return-OA.json" $observation | ConvertFrom-Json
$proofRoot="$EvidenceRoot\Phase7I\verified\lab-a0b1ef63c34e.tmp"
$proof=ReadText "$proofRoot\offline-7I.json" 'AF8F4DD0BA8F888C6F7AA071EFE724F1FFE5595150F29EA2EFEF3640FD712726' | ConvertFrom-Json
$xml=ReadText "$EvidenceRoot\Phase7E\Task-7E-R.utf8.txt" $h.original
$expected=ReadText "$proofRoot\candidate.utf8.txt" $proof.proposed
Check ((New-GProposal $xml $spec).Equals($expected,[StringComparison]::Ordinal)) '7I exact proposal'
Check ((ReadText "$proofRoot\restored.utf8.txt" $h.original).Equals($xml,[StringComparison]::Ordinal)) '7I exact rollback'
$guardBytes=[Text.Encoding]::ASCII.GetBytes("$($h.started) $($h.evidence) $($h.cli)")
Check ($guardBytes.Length -eq 163 -and (Digest $guardBytes) -ceq $spec.guard) 'version guard'
foreach($k in 'cli','package','signer','original','holds','evidence'){Check ($spec[$k] -ceq $h.$k) $k}
Check ($spec.identity -ceq $h.oa_identity -and $spec.combined -ceq $h.task_markers -and $spec.length -eq $h.bytes -and
       $spec.observation -ceq $observation -and $spec.runtime -ceq $h.version -and $spec.installer -ceq $InstallerSha256 -and
       $spec.folder -ceq 'C:\Users\OfficeAssistLogin\J7-8310-8f989a17') 'OA review pins'
'PASS 7H guard and file identity, original task, 7I proposed and restored XML, offline installer reference.'

# Hold only a local inventory, never the actual executable. Keep fixture data
# outside the archived packages. No packaged entry point is invoked.
$labRoot="$EvidenceRoot\Phase7J\preflight-tests"
CheckPath "$EvidenceRoot\Phase7J"
if(![IO.Directory]::Exists($labRoot)){[void][IO.Directory]::CreateDirectory($labRoot)}
CheckPath $labRoot
$lab=Join-Path $labRoot ('check-'+[guid]::NewGuid().ToString('N').Substring(0,8)+'.tmp')
[void](New-Item -ItemType Directory -Path $lab)
CheckPath $lab
$local="$lab\Baseline.sha256"
[IO.File]::WriteAllBytes($local,$items['Baseline.sha256'])
$localSpec=$spec.Clone()
$localSpec.exe=$local
$localSpec.cli=$inventoryPin
$localSpec.length=[long]1993
$file=[IO.File]::OpenRead($local)
try{
    $localSpec.identity=Get-LtFileIdentity $file
    Assert-HFile $localSpec $file
    Assert-HFile $localSpec $file
    $localSpec.identity='invalid'
    Reject 'Retained identity' {Assert-HFile $localSpec $file}
    $localSpec.identity=Get-LtFileIdentity $file
    $localSpec.cli='F'*64
    Reject 'Retained hash' {Assert-HFile $localSpec $file}
}finally{$file.Dispose()}
Check ((Get-GInventory $local $spec).Count -eq 18) '18 static files'
'PASS retained and fresh file identity checks using the local inventory.'

# Exercise both passes of Read-GBaseline. Replace only the local evidence
# boundaries and Windows API calls. The task reader, marker/hold routing,
# inventory, 7J comparisons and JSON output remain the packaged functions.
$oaBase='C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging\low-token'
$task=[pscustomobject]@{
    State='Disabled';Settings=@{Enabled=$false;Hidden=$false};Principal=@{UserId=$spec.user}
    Actions=@(@{Execute='C:\Windows\System32\wscript.exe';WorkingDirectory=$null;Arguments=([xml]$xml).Task.Actions.Exec.Arguments})
}
$folder=[pscustomobject]@{Enabled=$false}
$folder|Add-Member ScriptMethod GetTask {param($name) $this}
$folder|Add-Member ScriptMethod GetInstances {param($flags) [pscustomobject]@{Count=$script:instances}}
function Assert-GHost($Spec){
    $script:pass++
    if($script:pass -eq $script:at){
        $script:active=$script:issue
        if($script:issue -eq 'instance'){$script:instances=1}
    }
}
function Get-CimInstance($ClassName,$Filter,$ErrorAction){
    [pscustomobject]@{ProcessId=$PID;CommandLine='powershell.exe -File Preflight-Phase7J.ps1'}
    if($script:active -eq 'worker'){[pscustomobject]@{ProcessId=107;CommandLine='powershell.exe -File Invoke-LowTokenWorker.ps1'}}
    if($script:active -eq 'unknown'){[pscustomobject]@{ProcessId=108;CommandLine=$null}}
}
function Get-ScheduledTask($TaskPath,$TaskName,$ErrorAction){
    Check ($TaskPath -ceq '\' -and $TaskName -ceq $spec.task) 'task path'
    $task
}
function Export-ScheduledTask($TaskPath,$TaskName,$ErrorAction){
    $script:exports++
    if($script:active -eq 'task'){$xml+' '}else{$xml}
}
function Get-GFileHash($Path){
    Check ($Path -ceq 'C:\Users\OfficeAssistLogin\H7-8310-83239343\version-started.txt') '7H guard path'
    if($script:active -eq 'guard'){'0'*64}else{Digest $guardBytes}
}
function Assert-GAbsent($Path){
    $name=[IO.Path]::GetFileName($Path)
    Check ($Path -ceq "$oaBase\releases\$name") 'target path'
    $script:absent.Add($name)
    if($script:active -ceq $name){throw "Unexpected path $name"}
}
function Assert-GRelease($Base,$Spec,$Inventory){
    Check ($Base -ceq $oaBase -and $Inventory.Count -eq 18) 'baseline selection'
    Assert-GAbsent "$Base\releases\0.4.16"
    if($script:active -eq 'chain'){throw 'Upgrade evidence changed'}
}
function Assert-GCli($Spec){
    $signature=@{Status='Valid';SignerCertificate=@{Thumbprint=$h.signer}}
    if($script:active -eq 'signer'){$signature.SignerCertificate.Thumbprint='invalid'}
    $id=if($script:active -eq 'identity'){'AA-'+$h.oa_identity.Substring(3)}else{$h.oa_identity}
    Assert-GCliProof $Spec ([long]$h.bytes) $id $signature $h.cli $id $id
}
function Assert-GMarkers($State,$Spec,$Xml){
    Check ($State -ceq "$oaBase\production" -and (Get-GTextHash $Xml) -ceq $h.original) 'marker state'
    if($script:active -eq 'markers'){throw 'Marker drift'}
    @{snapshot=$h.task_markers}
}
function Assert-GHolds($Base,$Spec,$Markers){
    Check ($Base -ceq $oaBase -and $Markers.snapshot -ceq $Spec.combined -and $Spec.holds -ceq $h.holds) 'hold state'
    if($script:active -eq 'holds'){throw 'Hold register changed'}
}
function Assert-HFile($Spec,$File){
    Check ($File -ceq 'retained' -and $Spec.identity -ceq $h.oa_identity) 'retained handle'
    if($script:active -eq 'held'){throw 'Handle changed'}
}
function Assert-GStore($Spec){
    $script:stores++
    if($script:active -eq 'store'){throw 'Registration drift'}
}
function RunCase([string]$Failure,[int]$FailAt){
    $script:pass=$script:stores=$script:exports=$script:instances=0
    $script:absent=[Collections.Generic.List[string]]::new()
    $script:active=''
    $script:issue=$Failure
    $script:at=$FailAt
    $spec.folder=$lab
    try{Invoke-JPreflight $spec $folder 'retained' 6>$null}finally{$spec.folder=$oaFolder}
}
$oaFolder=$spec.folder
$result=(RunCase '' 0)|ConvertFrom-Json
Check ($result.scope -ceq 'ReadOnly' -and $result.phase -ceq '7J' -and !$result.approved -and !$result.enabled -and
       !$result.service_restored -and !$result.target_present -and $result.postcheck -ceq 'PASS' -and
       $result.rollback -ceq 'DisabledXmlOnly' -and $result.task_seconds_proposed -eq 390 -and !$result.trigger_override -and
       $result.cli_calls -eq 0 -and $result.validation_calls -eq 0) 'output boundaries'
foreach($k in 'installer','cli','package','original','guard','evidence','observation','signer','holds','config','journal','previous','intent','prepared','verified'){
    Check ($result.$k -ceq $spec[$k]) "result $k"
}
Check ($result.proposed -ceq $proof.proposed -and $result.runtime_7h -ceq $h.version -and $result.bytes -eq $h.bytes -and
       $result.oa_identity -ceq $h.oa_identity -and $result.task_markers -ceq $h.task_markers) 'reported identity'
Check ($script:pass -eq 2 -and $script:exports -eq 2 -and $script:stores -eq 2 -and $script:absent.Count -eq 8) 'two complete reads'
$cases=@{
    guard='Consumed 7H guard';identity='7H OA identity';task='Original task SHA256';worker='Possible dispatcher PID'
    unknown='Unknown process PID';instance='Running instances';chain='Upgrade evidence changed';markers='Marker drift'
    holds='Hold register changed';held='Handle changed';store='Registration drift';signer='CLI signer'
}
foreach($entry in '0.4.16','0.4.16.pending','0.4.16.upgrading.json','0.4.16.rollback'){$cases[$entry]="Unexpected path $entry"}
foreach($key in $cases.Keys){
    foreach($passNumber in 1,2){
        Reject $cases[$key] {RunCase $key $passNumber}
        Check ($script:pass -eq $passNumber) "no retry $key"
    }
}
$task.Settings.Enabled=$true
Reject 'Settings.Enabled' {RunCase '' 0}
$task.Settings.Enabled=$false
$spec.candidate='0'*64
Reject 'Proposed XML hash' {RunCase '' 0}
Check ($script:pass -eq 2 -and $script:exports -eq 2) 'readback after failed comparison'
Check ((Get-FileHash -LiteralPath $local).Hash -ceq $inventoryPin -and @(Get-ChildItem -LiteralPath $lab -Force).Count -eq 1) 'inventory unchanged'
"PASS $script:refusals negative cases. Simulated successful preflight, separate first and final read failures and no retry."
'PASS WVE offline only. No production paths, worker, scheduler, queue or CLI invoked.'
