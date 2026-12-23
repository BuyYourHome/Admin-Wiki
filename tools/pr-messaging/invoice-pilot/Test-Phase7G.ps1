#requires -Version 5.1
# WVE only. No scheduler or production paths. Use original task text and a
# separate, generated evidence tree under a fresh external directory.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ZipPath,[Parameter(Mandatory)][string]$ExpectedHash,
      [Parameter(Mandatory)][string]$EvidenceRoot)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
if($env:COMPUTERNAME -cne 'WES-VIDEOEDITOR' -or $PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or
    $MyInvocation.InvocationName -eq '.'){throw 'WVE Windows PowerShell 5.1 -File only'}
$utf8=[Text.UTF8Encoding]::new($false,$true)
$repo=[IO.Path]::GetFullPath("$PSScriptRoot\..\..\..").TrimEnd('\')+'\'
function TestPathInput($Path){
    if($Path -notmatch '^C:\\' -or $Path.Substring(2).Contains(':') -or
       [IO.Path]::GetFullPath($Path) -ine $Path -or $Path.StartsWith($repo,[StringComparison]::OrdinalIgnoreCase)){throw 'Local path outside Git required'}
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if([IO.File]::GetAttributes($p) -band 1024){throw 'Linked path'}
    }
}
function Digest($Path){(Get-FileHash -LiteralPath $Path).Hash}
function Check($ok,$label){if(!$ok){throw "Fixture failed $label"}}
function TextFile($Path,$Text){[IO.File]::WriteAllText($Path,$Text,$utf8)}
function JsonFile($Path,$Object){TextFile $Path ($Object|ConvertTo-Json -Depth 30 -Compress)}
function Reject($Label,[scriptblock]$Test){
    try{& $Test|Out-Null}catch{
        if($_.Exception.Message -notlike "*$Label*"){throw}
        $script:refusals++
        return
    }
    throw "Missed rejection $Label"
}
$script:refusals=0
TestPathInput $ZipPath
TestPathInput $EvidenceRoot
$fixtureRoot="$EvidenceRoot\Phase7F\verified\lab-1e870fb48658.tmp"
$export="$EvidenceRoot\Phase7E\Task-7E-R.utf8.txt"
TestPathInput $export
TestPathInput "$fixtureRoot\candidate.utf8.txt"
TestPathInput "$fixtureRoot\restored.utf8.txt"
$xmlBefore=$utf8.GetString([IO.File]::ReadAllBytes($export))
$xmlExpected=$utf8.GetString([IO.File]::ReadAllBytes("$fixtureRoot\candidate.utf8.txt"))
Check ((Digest $export) -ceq '5574F61F55B0B45B14C2A90E34D0C76951F103D1E35B4645E34414CAB4E6E157') 'original export'
Check ((Digest "$fixtureRoot\restored.utf8.txt") -ceq (Digest $export)) 'original recovery'
Check ((Digest "$fixtureRoot\candidate.utf8.txt") -ceq '4F58F95AF6B3A81E6DCE5D77E985322906D88D418FB4EBA2B739C0AADC8F792F') 'expected proposal'
$lab=Join-Path (Split-Path -Parent $ZipPath) ('check-'+[guid]::NewGuid().ToString('N').Substring(0,8)+'.tmp')
[void](New-Item -ItemType Directory -Path $lab)
TestPathInput $lab
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
function ReadReview([string]$Path,[string]$Pin){
    $bytes=[IO.File]::ReadAllBytes($Path)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$hash=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','')}finally{$sha.Dispose()}
    if($hash -cne $Pin){throw 'Wrong outer hash'}
    $stream=[IO.MemoryStream]::new($bytes,$false)
    $zip=[IO.Compression.ZipArchive]::new($stream,'Read')
    $items=@{}
    try{
        if($zip.Entries.Count -ne 2){throw 'Entry count'}
        foreach($entry in $zip.Entries){
            $n=$entry.FullName
            if($n -cnotin 'Baseline.sha256','Inspect-Phase7G.ps1' -or $items.ContainsKey($n) -or
               $entry.ExternalAttributes -ne 0 -or $entry.Length -gt 64KB){throw 'Unexpected entry'}
            $reader=$entry.Open()
            $buffer=[IO.MemoryStream]::new()
            try{$reader.CopyTo($buffer);$items[$n]=$buffer.ToArray()}finally{$reader.Dispose();$buffer.Dispose()}
            if($entry.Length -ne $items[$n].Length){throw 'Entry length'}
        }
    }finally{$zip.Dispose();$stream.Dispose()}
    $text=$utf8.GetString($items['Inspect-Phase7G.ps1'])
    $source=[IO.File]::ReadAllText("$PSScriptRoot\Inspect-Phase7G.ps1").Replace(([string][char]13+[char]10),[string][char]10)
    if(!$source.Equals($text,[StringComparison]::Ordinal)){throw 'Inspector source drift'}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$pin2=[BitConverter]::ToString($sha.ComputeHash($items['Baseline.sha256'])).Replace('-','')}finally{$sha.Dispose()}
    if($pin2 -cne '445FE9136033710CCA9E2F4E6B7D6B315FDB27742B1A15AB12678C7759F61CE1'){throw 'Inventory drift'}
    $items
}
$review=ReadReview $ZipPath $ExpectedHash
Reject 'Wrong outer hash' {ReadReview $ZipPath ('0'*64)}
function BadReview($a,$b){
    $file="$lab\invalid-$($script:refusals).zip"
    $z=[IO.Compression.ZipFile]::Open($file,'Create')
    try{
        foreach($name in @($a,$b)){
            $e=$z.CreateEntry($name)
            $e.ExternalAttributes=0
            $s=$e.Open()
            try{$s.WriteByte(65)}finally{$s.Dispose()}
        }
    }finally{$z.Dispose()}
    ReadReview $file (Digest $file)
}
Reject 'Unexpected entry' {BadReview 'Baseline.sha256' 'Baseline.sha256'}
Reject 'Unexpected entry' {BadReview '../Inspect-Phase7G.ps1' 'Baseline.sha256'}
Reject 'Inspector source drift' {BadReview 'Inspect-Phase7G.ps1' 'Baseline.sha256'}
foreach($key in $review.Keys){[IO.File]::WriteAllBytes("$lab\$key",$review[$key])}
$tokens=$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile("$lab\Inspect-Phase7G.ps1",[ref]$tokens,[ref]$errors)
if($errors.Count){throw $errors[0].Message}
$calls=@($ast.FindAll({param($node) $node -is [Management.Automation.Language.InvokeMemberExpressionAst] -and
    $node.Member.Value -eq 'RegisterTask'},$true))
Check ($calls.Count -eq 1 -and $calls[0].Extent.Text -ceq '$Folder.RegisterTask($Spec.task,$Xml,1,$null,$null,3,$null)') 'single syntax flag'
# Load only the reviewed function definitions. Never evaluate the entry point.
foreach($statement in $ast.EndBlock.Statements){
    if($statement -is [Management.Automation.Language.FunctionDefinitionAst]){
        . ([scriptblock]::Create($statement.Extent.Text))
    }
}
$reference='26.1215.8310.0:406134576:682A6CDCB52E465A186EC5F075D12A38D1CF49A9B220BB2303303E922FDC5F4E:E52BBC27A101A27D2DE3FCF62E8D18A31DEF4D28'
$spec=Get-GPolicy $reference
$oldReview='26.1215.5372.0:405880112:EEC68E349BE489DAE916A63C8D63DED1E5ED4467D8938672F48FD8FCD3F47E57:1D47A8C0157255558C70884B5C748AE544424FAC'
$priorSpec=Get-GPolicy $oldReview
Check ($priorSpec.old -ceq $spec.old -and $priorSpec.oldHash -ceq $spec.oldHash -and $priorSpec.package -cne $spec.package) 'production pins separate from review inputs'
foreach($invalid in @('',($reference+[char]10),$reference.ToLowerInvariant(),$reference.Replace('8310','..\x'),$reference.Replace('406134576','0'),$reference.Substring(1,40))){
    Reject 'Require the exact independent' {Get-GPolicy $invalid}
}
Reject 'Missing WVE fingerprints' {Get-GPolicy ($reference.Replace($spec.cli,'0'*64))}
Reject 'Missing WVE fingerprints' {Get-GPolicy ($reference.Replace($spec.signer,'0'*40))}
Check ((New-GProposal $xmlBefore $spec).Equals($xmlExpected,[StringComparison]::Ordinal)) 'proposal'
Reject 'Input XML hash' {New-GProposal ($xmlBefore+' ') $spec}
Reject 'Windows input digest' {Test-GWindowsSyntax $null ($xmlExpected+' ') $spec}
$inventoryFile="$lab\Baseline.sha256"
$inventory=Get-GInventory $inventoryFile $spec
"PASS archive, source, Windows PowerShell 5.1 syntax, exact export, proposal and validation flag."
$previous="$lab\releases\0.4.14\low-token"
$release="$lab\releases\0.4.15"
$markers="$lab\production\submissions"
foreach($dir in $previous,$release,$markers){[void](New-Item -ItemType Directory -Path $dir -Force)}
$lines=@()
foreach($k in $inventory.Keys){
    $source="$fixtureRoot\releases\0.4.15\$k"
    TestPathInput $source
    Check ((Digest $source) -ceq $inventory[$k]) $k
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName("$release\$k"))
    [IO.File]::Copy($source,"$release\$k")
    if($k -notlike 'manifests\*'){$lines+=($k+':'+$inventory[$k])}
}
$open=@()
$holds=@()
foreach($room in 'Invoice Entry','Doc Scan'){
    $id='fixture-'+$room.Replace(' ','')
    $attempt=$spec.attempts[$room]
    $payload='a'*64
    $h=[ordered]@{attempt_id=$attempt;task_id=$spec.pins[$room];message_id=$id;payload_hash=$payload;project_room=$room}
    $j=[ordered]@{attempt_id=$attempt;destination_task_id=$h.task_id;dispatch_id=$id;message_id=$id;payload_hash=$payload}
    if($room -ceq 'Invoice Entry'){
        $h.disposition='claim outcome unknown'
        $j.phase='planned'
        $j.submission_started_at_utc=$null
        $j.submission_completed_at_utc=$null
        $j.submission_evidence=$null
        $j.outcome=$null
        $spec.entry=Get-GTextHash ($j|ConvertTo-Json -Depth 30 -Compress)
    }else{
        $h.disposition='submitted, not accepted'
        $j.phase='submitted'
        $j.outcome='QueuedAwaitingReceipt'
        $j.submission_evidence=@{queue_acknowledged=$true;accepted=$false;submission_marker_present=$true}
        JsonFile "$markers\$id--$attempt.json" @{message_id=$id;attempt_id=$attempt;arguments=@('a','b',$h.task_id,'d',$payload)}
    }
    $holds+=$h
    $open+=$j
}
$open+=@{phase='closed';attempt_id='another';message_id=$open[0].message_id}
$journal="$lab\production\journal.json"
JsonFile $journal @{sid=$spec.user;machine='OFFICEASSIST';owner='low-token-officeassist';generation='0.4.0';entries=$open}
$spec.journal=Digest $journal
JsonFile "$lab\production\last-cli-result.json" @{attempt_id='other';message_id='other'}
$spec.previous=Digest "$lab\production\last-cli-result.json"
JsonFile "$release\low-token\holds.json" @{holds=$holds}
$spec.holds=Digest "$release\low-token\holds.json"
foreach($i in 1..35){TextFile "$markers\$i.json" '{}'}
$rows=Get-ChildItem -LiteralPath $markers | Sort-Object Name | ForEach-Object {$_.Name+':'+(Digest $_.FullName)}
$spec.combined=Get-GTextHash ($xmlBefore+[char]10+($rows -join [char]10))
TextFile "$previous\config.json" '{}'
$intent="$lab\releases\0.4.15.upgrading.json"
JsonFile $intent @{
    source="$previous\config.json";source_hash=(Digest "$previous\config.json");hold_register_sha256=$spec.holds
    files=$lines;set=$spec.manifests;store_transition=@{package=$spec.old;sha256=$spec.oldHash;path="C:\Program Files\WindowsApps\$($spec.old)\app\resources\codex.exe"}
}
$spec.intent=Digest $intent
$original=Get-Content -LiteralPath "$fixtureRoot\releases\0.4.15\low-token\config.json" -Raw|ConvertFrom-Json
$original.expected_sid=$spec.user
$original.dispatcher_task_id=$spec.dispatcher
$original.state_directory="$lab\production"
$original.hold_register_sha256=$spec.holds
$original.manifest_directory="$release\manifests\$($spec.manifests)"
JsonFile "$release\low-token\config.json" $original
$spec.config=Digest "$release\low-token\config.json"
foreach($file in 'prepared.json','upgrade-verified.json'){
    JsonFile "$release\$file" @{intent_sha256=$spec.intent;config_sha256=$spec.config;fixture=$file}
}
$spec.prepared=Digest "$release\prepared.json"
$spec.verified=Digest "$release\upgrade-verified.json"

# Simulate only the OS boundary. Keep the complete on-disk inspection logic.
$script:callsMade=0
$script:exports=0
$script:instances=0
$script:running=$false
$script:drift=$false
$script:rejectXml=$false
$script:cliChecks=0
$script:replaceFile=$false
$script:replacePackage=$false
$script:taskSample=[pscustomobject]@{
    State='Disabled';Settings=@{Enabled=$false;Hidden=$false};Principal=@{UserId=$spec.user}
    Actions=@(@{Execute='C:\Windows\System32\wscript.exe';WorkingDirectory=$null;Arguments=([xml]$xmlBefore).Task.Actions.Exec.Arguments})
}
function Get-ScheduledTask($TaskPath,$TaskName,$ErrorAction){$script:taskSample}
function Export-ScheduledTask($TaskPath,$TaskName,$ErrorAction){$script:exports++;$xmlBefore}
function Get-CimInstance($ClassName,$Filter,$ErrorAction){
    [pscustomobject]@{ProcessId=$PID;CommandLine='powershell.exe -File "Inspect-Phase7G.ps1"'}
    if($script:running){[pscustomobject]@{ProcessId=200;CommandLine='powershell.exe -File Invoke-LowTokenWorker.ps1'}}
}
$folder=[pscustomobject]@{Enabled=$false}
$folder|Add-Member ScriptMethod GetTask {param($name) $this}
$folder|Add-Member ScriptMethod GetInstances {param($flags) [pscustomobject]@{Count=$script:instances}}
$folder|Add-Member ScriptMethod RegisterTask {
    param($name,$xml,$flags,$user,$password,$type,$descriptor)
    $script:callsMade++
    if($name -cne 'BYH PR Messaging Worker - OFFICEASSIST' -or !$xml.Equals($xmlExpected,[StringComparison]::Ordinal) -or
        $flags -ne 1 -or $type -ne 3 -or $null -ne $user -or $null -ne $password -or $null -ne $descriptor){throw 'Invalid call'}
    if($script:drift){$script:taskSample.Settings.Enabled=$true}
    if($script:replaceFile){$script:observedId='10-11-12-13-14-15-16-17-18-19-1A-1B-1C-1D-1E-1F-20-21-22-23-24-25-26-27'}
    if($script:replacePackage){$script:store.PackageFullName='other'}
    if($script:rejectXml){throw 'Simulated rejection'}
}
$script:store=[pscustomobject]@{
    PackageFullName='OpenAI.Codex_26.1215.8310.0_x64__2p2nqsd0c76g0';InstallLocation='C:\Program Files\WindowsApps\OpenAI.Codex_26.1215.8310.0_x64__2p2nqsd0c76g0'
    IsDevelopmentMode=$false;Status='Ok';SignatureKind='Store';Architecture='X64'
}
function Get-AppxPackage($Name,$ErrorAction){$script:store}
function Get-AppxPackageManifest($Package,$ErrorAction){
    [xml]'<Package><Identity Name="OpenAI.Codex" Version="26.1215.8310.0" ProcessorArchitecture="x64" Publisher="CN=50BDFD77-8903-4850-9FFE-6E8522F64D5B" /></Package>'
}
Reject 'Store package' {Assert-GStore $priorSpec}
$badManifest=$spec.Clone()
$badManifest.version=$priorSpec.version
Reject 'Manifest version' {Assert-GStore $badManifest}
# Test the same handle reader on local test data, never the installed CLI.
$file=[IO.File]::OpenRead($inventoryFile)
$other=[IO.File]::OpenRead($inventoryFile)
try{
    $one=Get-LtFileIdentity $file
    Check ($one -cmatch '^[0-9A-F]{2}(-[0-9A-F]{2}){23}$' -and $one -ceq (Get-LtFileIdentity $other)) 'independent local handles'
}finally{$file.Dispose();$other.Dispose()}
$proof=@{
    Length=[long]406134576;Identity=$one;Fresh=$one;Retained=$one
    Hash='682A6CDCB52E465A186EC5F075D12A38D1CF49A9B220BB2303303E922FDC5F4E'
    Signature=@{Status='Valid';SignerCertificate=@{Thumbprint='E52BBC27A101A27D2DE3FCF62E8D18A31DEF4D28'}}
}
Check ((Assert-GCliProof -Spec $spec @proof) -ceq $one) 'identity output'
Reject 'CLI size' {Assert-GCliProof -Spec $priorSpec @proof}
foreach($field in 'cli','signer'){
    $changed=$spec.Clone()
    $changed[$field]=$priorSpec[$field]
    Reject 'CLI' {Assert-GCliProof -Spec $changed @proof}
}
foreach($badId in @($null,('00-'*23+'00'),('99-'*8+'00-'*15+'00'),($one+[char]10))){
    $bad=$proof.Clone()
    $bad.Identity=$bad.Fresh=$bad.Retained=$badId
    Reject 'Invalid CLI file identity' {Assert-GCliProof -Spec $spec @bad}
}
foreach($field in 'Identity','Fresh','Retained','Hash','Length'){
    $bad=$proof.Clone()
    $bad[$field]='wrong'
    Reject 'CLI' {Assert-GCliProof -Spec $spec @bad}
}
$proof.Signature.Status='Invalid'
Reject 'CLI signature' {Assert-GCliProof -Spec $spec @proof}
$proof.Signature.Status='Valid'
$proof.Signature.SignerCertificate.Thumbprint='wrong'
Reject 'CLI signer' {Assert-GCliProof -Spec $spec @proof}
$proof.Signature.SignerCertificate.Thumbprint=$spec.signer
$script:observedId=$one
function Assert-GCli($Spec){
    $script:cliChecks++
    Assert-GStore $Spec
    $observed=$proof.Clone()
    $observed.Identity=$observed.Fresh=$observed.Retained=$script:observedId
    Assert-GCliProof -Spec $Spec @observed
}
$exercise={Invoke-GCheck $folder $lab $spec $inventoryFile}
$info=(& $exercise 6>$null)|ConvertFrom-Json
Check ($info.oa_identity -ceq $one -and $info.package -ceq $spec.package -and $info.signer -ceq $spec.signer -and $info.cli -ceq $spec.cli -and $info.bytes -eq $spec.length) 'OA observation'
Check ($info.approved -eq $false -and $info.enabled -eq $false -and $script:callsMade -eq 1 -and $script:exports -eq 2 -and $script:cliChecks -eq 2) 'successful inspection counts'
'PASS complete rehearsal with mock scheduler, signed CLI boundary and local synthetic evidence.'
$script:instances=1
Reject 'Running instances' $exercise
$script:instances=$null
Reject 'Running instances' $exercise
$script:instances=0
$script:running=$true
Reject 'Possible dispatcher PID' $exercise
$script:running=$false
$script:taskSample.Settings.Enabled='False'
Reject 'Settings.Enabled' $exercise
$script:taskSample.Settings.Enabled=$false
$script:taskSample.Principal.UserId='S-1-0-0'
Reject 'Task SID' $exercise
$script:taskSample.Principal.UserId=$spec.user
$script:store.PackageFullName='version-drift'
Reject 'Store package' $exercise
$script:store.PackageFullName=$spec.package
$script:store.IsDevelopmentMode=$true
Reject 'Store development mode' $exercise
$script:store.IsDevelopmentMode=$false
$checks=@{
    config='Installed low-token\config.json';prepared='Installed prepared.json';verified='Installed upgrade-verified.json'
    holds='Installed low-token\holds.json';intent='Original upgrade intent';previous='Previous CLI result'
    journal='Journal SHA256';entry='Capital One digest';combined='Task and marker snapshot'
    inventory='Baseline inventory';arguments='Arguments digest';candidate='Proposed XML hash'
}
foreach($key in $checks.Keys){
    $save=$spec[$key]
    $spec[$key]='0'*64
    Reject $checks[$key] {& $exercise 6>$null}
    $spec[$key]=$save
}
$save=$spec.attempts['Invoice Entry']
$spec.attempts['Invoice Entry']='lt-wrong'
Reject 'Invoice Entry hold count' {& $exercise 6>$null}
$spec.attempts['Invoice Entry']=$save
$old=$spec.journal
$open[0].outcome='unexpected'
JsonFile $journal @{sid=$spec.user;machine='OFFICEASSIST';owner='low-token-officeassist';generation='0.4.0';entries=$open}
$spec.journal=Digest $journal
Reject 'Capital One unexpected outcome' {& $exercise 6>$null}
$open[0].outcome=$null
$open[1].submission_evidence.submission_marker_present=$false
JsonFile $journal @{sid=$spec.user;machine='OFFICEASSIST';owner='low-token-officeassist';generation='0.4.0';entries=$open}
$spec.journal=Digest $journal
Reject 'Doc Scan recorded marker' {& $exercise 6>$null}
$open[1].submission_evidence.submission_marker_present=$true
JsonFile $journal @{sid=$spec.user;machine='OFFICEASSIST';owner='low-token-officeassist';generation='0.4.0';entries=$open}
$spec.journal=$old
$save=$spec.pins['Doc Scan']
$spec.pins['Doc Scan']='wrong'
Reject 'Doc Scan manifest ID' $exercise
$spec.pins['Doc Scan']=$save
Check ($script:callsMade -eq 1) 'preflight failures must not validate'
$script:rejectXml=$true
$count=$script:exports
Reject 'Windows syntax check failed*Simulated rejection' {& $exercise 6>$null}
Check ($script:callsMade -eq 2 -and $script:exports -eq $count+2 -and $script:cliChecks -ge 4) 'readback on error with no retry'
$script:drift=$true
Reject 'Windows syntax check failed*Post-check failed*Settings.Enabled' {& $exercise 6>$null}
$script:taskSample.Settings.Enabled=$false
$script:rejectXml=$false
Reject 'Post-check failed*Settings.Enabled' {& $exercise 6>$null}
Check ($script:callsMade -eq 4) 'one check per validation scenario'
$script:taskSample.Settings.Enabled=$false
$script:drift=$false
$script:replaceFile=$true
Reject 'Post-check failed*CLI identity across observations' {& $exercise 6>$null}
$script:observedId=$one
$script:replaceFile=$false
$script:replacePackage=$true
Reject 'Post-check failed*Store package' {& $exercise 6>$null}
Check ($script:callsMade -eq 6) 'post-check failures never repeat validation'
'PASS '+$script:refusals+' negative cases, mandatory readback after simulated rejection, no retry.'
'PASS WVE only. No scheduler, live release, queue, CLI or worker access.'
