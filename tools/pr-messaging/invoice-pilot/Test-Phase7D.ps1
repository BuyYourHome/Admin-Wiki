#requires -Version 5.1
# Offline WVE only. Every write is to a unique local synthetic installation.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ZipPath,[Parameter(Mandatory)][string]$ExpectedSha256,
      [ValidateNotNullOrEmpty()][string]$ExactExportPath,
      [ValidateNotNullOrEmpty()][string]$Phase7IEvidenceRoot,
      [ValidateSet('Clean','Interrupted','Conflicts','AfterSelection','Backup')][string]$Phase7JCase)
$ErrorActionPreference='Stop'
if($env:COMPUTERNAME -cne 'WES-VIDEOEDITOR' -or $PSVersionTable.PSVersion.Major -ne 5 -or
   $MyInvocation.InvocationName -eq '.' -or $ZipPath -notmatch '^[a-z]:\\'){throw 'Dedicated WVE Windows PowerShell only'}
Add-Type -AssemblyName System.IO.Compression.FileSystem
if($Phase7JCase -and (!$Phase7IEvidenceRoot -or [IO.Path]::GetFullPath($ZipPath) -ine $ZipPath -or
   $ZipPath -notmatch '^C:\\[^:]*\\Phase7J\\[a-z0-9-]+\\OFFICEASSIST-7D-Review\.zip$')){
    throw 'Phase 7J requires a separate WVE lab and 7H observations'
}
if($Phase7IEvidenceRoot -and !$ExactExportPath){throw 'Phase 7I requires the original task export'}
if($ExactExportPath -and $ExpectedSha256 -ine 'B120EA0CA108FC214D98D1FA2893024EA8C45FEC9D0DF34F5A671E474C15E3BB'){
    throw 'Phase 7F requires the exact reviewed Phase 7D archive'
}
$enc=[Text.UTF8Encoding]::new($false,$true)
$lab=Join-Path (Split-Path -Parent $ZipPath) ('lab-'+[guid]::NewGuid().ToString('N').Substring(0,12)+'.tmp')
if($lab -notmatch '^[a-z]:\\' -or [IO.DriveInfo]::new($lab.Substring(0,1)).DriveType -ne 'Fixed'){throw 'Local disk only'}
foreach($file in (Split-Path -Parent $lab),$ZipPath){
    for($p=$file;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if([IO.File]::GetAttributes($p) -band 1024){throw 'Untrusted path'}
    }
}
$repo=[IO.Path]::GetFullPath("$PSScriptRoot\..\..\..").TrimEnd('\')
if([IO.Path]::GetFullPath($lab).StartsWith($repo+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Lab outside Git required'}
$null=New-Item -ItemType Directory -Path $lab
$reviewPath="$lab\zip"
$prior="$lab\releases\0.4.15"
$next="$lab\releases\0.4.16"
$private="$lab\staging"
$media="$reviewPath\media"
function Digest($Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash}
function TextFile($Path,$Value){[IO.File]::WriteAllText($Path,$Value,$enc)}
function Reject($ErrorText,[scriptblock]$Case){
    try{& $Case|Out-Null}catch{if($_.Exception.Message -ceq $ErrorText){return};throw}
    throw "Failed to reject $ErrorText"
}
function TreeHash($Root){
    $entries=Get-ChildItem -LiteralPath $Root -Force -File -Recurse|Sort-Object FullName|ForEach-Object{
        $_.FullName.Substring($Root.Length+1)+':'+(Digest $_.FullName)
    }
    Get-TransitionDigest ($entries -join [char]10)
}
function Read-Binding($Root){
    [pscustomobject]@{package_sha256=(Get-LtPackageHash "$Root\low-token")
        manager_bundle_sha256=(Get-LtManagerBundleHash "$Root\manager-bundle")
        manager_sha256=(Digest "$Root\manager-bundle\Manage-ProjectRoomMessage.ps1")
        adapter_sha256=(Digest "$Root\low-token\Invoke-CodexQueueAdapter.ps1")}
}
function Read-FixtureEvidence([switch]$Rollback) {
    [pscustomobject]@{
        source_sha256=(Digest "$prior\low-token\config.json")
        predecessor_intent=(Digest "$lab\releases\0.4.15.upgrading.json")
        predecessor_ticket=(Digest "$prior\prepared.json")
        predecessor_proof=(Digest "$prior\upgrade-verified.json")
        preserved=(Get-TransitionDigest ((TreeHash $prior)+(TreeHash "$lab\production")+(TreeHash "$lab\private-pilots")))
        candidate_sha256=$(if(!$Rollback -and [IO.File]::Exists("$next\low-token\config.json")){Digest "$next\low-token\config.json"})
        review_inventory=$(if(!$Rollback){Digest "$reviewPath\PACKAGE.sha256"})
        candidate_tree=$(if(!$Rollback -and [IO.Directory]::Exists($next)){TreeHash $next})
    }
}
"Fixture $lab"

$outer="$lab\review"
$sourceFile=[IO.File]::Open($ZipPath,'Open','Read','Read')
try{
    & "$PSScriptRoot\Verify-Phase7D.ps1" -ZipPath $ZipPath -ExpectedSha256 $ExpectedSha256
    if($Phase7IEvidenceRoot){$sourceDigest7I=Digest $ZipPath}
    [IO.Compression.ZipFile]::ExtractToDirectory($ZipPath,$outer)
}finally{$sourceFile.Dispose()}
foreach($row in [IO.File]::ReadAllLines("$outer\PACKAGE.sha256")){
    $name=$row.Substring(66)
    if((Digest "$outer\$name") -ine $row.Substring(0,64)){throw 'Extracted review drift'}
    if($name -like '*7D*'){
        $source=[IO.File]::ReadAllText("$PSScriptRoot\$name",$enc).Replace(([string][char]13+[char]10),[string][char]10)
        if(![IO.File]::ReadAllText("$outer\$name",$enc).Equals($source)){throw "Source mismatch $name"}
    }
}
$policy=[IO.File]::ReadAllText("$outer\Phase7D.json")|ConvertFrom-Json
# Try corrupt media even when the outer hash is recalculated. The trusted
# verifier must reject the content before any extraction of a mutated ZIP.
Reject 'ZIP drift' { & "$PSScriptRoot\Verify-Phase7D.ps1" -ZipPath $ZipPath -ExpectedSha256 ('0'*64) }
foreach($case in 'duplicate','traversal','content','policy','prior'){
    $bad="$lab\$case.zip"
    $files=@{}
    foreach($item in Get-ChildItem -LiteralPath $outer -File){
        $files[$item.Name]=[IO.File]::ReadAllBytes($item.FullName)
    }
    $reason='Inventory drift'
    if($case -ceq 'duplicate'){$reason='Oversized or duplicate ZIP entry'}
    if($case -ceq 'traversal'){$reason='Missing file Phase7D-Plan.ps1'}
    if($case -ceq 'content'){$files['Phase7D-Plan.ps1'][0]=0}
    if($case -cin 'policy','prior'){
        $name='Phase7D.json';$reason='Review policy drift'
        if($case -ceq 'prior'){$name='OA-Phase7B.zip';$reason='Prior review drift'}
        $oldHash=(Digest "$outer\$name").ToLowerInvariant()
        $files[$name][0]=0
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$newHash=[BitConverter]::ToString($sha.ComputeHash($files[$name])).Replace('-','').ToLowerInvariant()}
        finally{$sha.Dispose()}
        $files['PACKAGE.sha256']=$enc.GetBytes($enc.GetString($files['PACKAGE.sha256']).Replace($oldHash,$newHash))
    }
    $archive=[IO.Compression.ZipFile]::Open($bad,'Create')
    try{
        foreach($name in $files.Keys){
            $entryName=$name
            if($name -ceq 'Phase7D-Plan.ps1'){
                if($case -ceq 'duplicate'){$entryName='Phase7D.json'}
                if($case -ceq 'traversal'){$entryName='../Phase7D-Plan.ps1'}
            }
            $stream=$archive.CreateEntry($entryName).Open()
            try{$stream.Write($files[$name],0,$files[$name].Length)}finally{$stream.Dispose()}
        }
    }finally{$archive.Dispose()}
    Reject $reason { & "$PSScriptRoot\Verify-Phase7D.ps1" -ZipPath $bad -ExpectedSha256 (Digest $bad) }
}
'PASS Wrong outer digest and five malformed or modified packages rejected without extraction.'
$ZipPath="$outer\OA-Phase7B.zip"
$ExpectedSha256=$policy.review_sha256
# Keep the same ZIP open from independent verification through extraction.
$file=[IO.File]::Open($ZipPath,'Open','Read','Read')
try{
    & "$outer\Verify-Phase7B.ps1" -ZipPath $ZipPath -ExpectedSha256 $ExpectedSha256
    [IO.Compression.ZipFile]::ExtractToDirectory($ZipPath,$reviewPath)
}finally{$file.Dispose()}
foreach($row in [IO.File]::ReadAllLines("$reviewPath\PACKAGE.sha256")){
    if((Digest "$reviewPath\$($row.Substring(66))") -ine $row.Substring(0,64)){throw 'Extraction drift'}
}
# Do not load arbitrary modules from the archive. Bind the pure transition
# functions to this checkout and the original libraries to their reviewed Git bytes.
$local=[IO.File]::ReadAllText("$PSScriptRoot\Phase7B-Transition.ps1").Replace(([string][char]13+[char]10),[string][char]10)
if(![IO.File]::ReadAllText("$reviewPath\Transition.ps1").Equals($local)){throw 'Unexpected transition code'}
. "$reviewPath\Transition.ps1"
if($Phase7IEvidenceRoot){
    . "$PSScriptRoot\Phase7I-Observation.ps1"
    $observation=Get-Phase7IObservation $Phase7IEvidenceRoot
    $oa=$observation.observed
    $null=Read-Phase7IEvidence $ExactExportPath $oa.original
}
$null=New-Item -ItemType Directory -Path "$lab\releases","$lab\production\submissions"
$build="$PSScriptRoot\build-phase7b.cjs"
& node.exe -e 'const b=require(process.argv[1]); b.create(process.argv[2],b.previous())' $build $prior
if($LASTEXITCODE -ne 0){throw 'Could not reproduce 0.4.15'}
foreach($row in [IO.File]::ReadAllLines("$reviewPath\Baseline.sha256")){
    $name=$row.Substring(66)
    if((Digest "$prior\$name") -ine $row.Substring(0,64)){throw 'Historical baseline drift'}
    $changed=(Digest "$media\$name") -ine $row.Substring(0,64)
    if($changed -ne ($name -match '(Invoke-LowTokenWorker(Hidden)?|Invoke-CodexQueueAdapter|Invoke-ManagerCommand|Manage-ProjectRoomMessage|Manager\.Extensions)\.(ps1|vbs)$')){
        throw "Unexpected file delta $name"
    }
}
. "$prior\low-token\Common.ps1"
$review=Read-LtJson "$reviewPath\Review.json"
if($review.transition -ine (Digest "$reviewPath\Transition.ps1")){throw 'Transition pin mismatch'}
$manifests=@(Get-LtManifestSnapshot "$prior\manifests\$($review.manifest_set)" $review.manifest_set)

if($ExactExportPath){'Phase 7D synthetic regression only. The two-limit fixture is incompatible with the Phase 7E-R export.'}
foreach($part in 'Task','Recovery'){
    & "$PSScriptRoot\Test-Phase7D$part.ps1" -ModulePath "$outer\Phase7D-$part.ps1"
}
. "$outer\Phase7D-Task.ps1"
. "$outer\Phase7D-Recovery.ps1"
. "$outer\Phase7D-Plan.ps1"

$fixture=New-Phase7DRecoveryFixture
$null=New-Item -ItemType Directory -Path "$lab\private-pilots"
foreach($pilot in $fixture.pilots){
    TextFile "$lab\private-pilots\$($pilot.pin.id).json" ($pilot | ConvertTo-Json -Depth 8)
}
$oldHashes=Read-Binding $prior
$hashes=Read-Binding $media
$pkg='OpenAI.Codex_26.1212.2500.0_x64__2p2nqsd0c76g0'
$dispatcher=[guid]::NewGuid().ToString()
$sid='S-1-5-21-100-200-300-1010'
TextFile "$prior\low-token\holds.json" ($fixture.holds | ConvertTo-Json -Depth 8)
TextFile "$lab\production\journal.json" ($fixture.holds.journal | ConvertTo-Json -Depth 8)
TextFile "$lab\production\last-cli-result.json" '{"previous":true}'
1..36|ForEach-Object {TextFile "$lab\production\submissions\$_.json" "marker-$_"}
$old=[ordered]@{
    schema_version=1;release='0.4.15';adapter_kind='CodexQueue';expected_machine='OFFICEASSIST';expected_sid=$sid
    owner='low-token-officeassist';generation='0.4.0';dispatcher_task_id=$dispatcher;max_tick_seconds=180
    state_directory="$lab\production";hold_register_sha256=(Digest "$prior\low-token\holds.json").ToLowerInvariant()
    adapter_path="$prior\low-token\Invoke-CodexQueueAdapter.ps1";manager_path="$prior\manager-bundle\Manage-ProjectRoomMessage.ps1"
    manifest_set_sha256=$review.manifest_set;manifest_directory="$prior\manifests\$($review.manifest_set)"
    cli_package_full_name=$pkg;cli_trust_model='RegisteredSignedOpenAICodexPackage'
    cli_path="C:\Program Files\WindowsApps\$pkg\app\resources\codex.exe"
    cli_sha256='936F05BAE8F0EC31AA43CA681B6FA026EE1A5ED89FEFF92B106A7B91A1650DEE'
    queue_path="$lab\unconnected";client_path="$lab\unconnected.json"
    destinations=@($manifests|ForEach-Object {@{machine=$_.execution_machine;project_room=$_.project_room;task_id=$_.task_id}})
}
foreach($prop in $oldHashes.PSObject.Properties){$old[$prop.Name]=$prop.Value}
$original=$old|ConvertTo-Json -Depth 30
TextFile "$prior\low-token\config.json" $original
TextFile "$lab\releases\0.4.15.upgrading.json" '{"fixture":"old-intent"}'
$intent=Digest "$lab\releases\0.4.15.upgrading.json"
$ticket=@{intent_sha256=$intent;config_sha256=(Digest "$prior\low-token\config.json")}|ConvertTo-Json
TextFile "$prior\prepared.json" $ticket
TextFile "$prior\upgrade-verified.json" (([ordered]@{verified=$true;intent_sha256=$intent;config_sha256=(Digest "$prior\low-token\config.json")})|ConvertTo-Json)
$identity='11-22-33-44-55-66-77-88-11-22-33-44-55-66-77-88-11-22-33-44-55-66-77-88'
$store=@{
    old_state='MissingDirectory';registrations=1;kind='Store';status='Ok';development=$false;arch='X64'
    signature='Valid';publisher='CN=50BDFD77-8903-4850-9FFE-6E8522F64D5B';identity=$identity;fresh_identity=$identity
    reparse=$false;path="C:\Program Files\WindowsApps\$($policy.cli.package)\app\resources\codex.exe"
    package=$policy.cli.package;sha256=$policy.cli.sha256;signer=$policy.cli.signer;bytes=$policy.cli.bytes;version=$policy.cli.version
}
if($Phase7IEvidenceRoot){
    # Overlay the reviewed CLI in memory only. Both archived inventories and
    # the historical 7D policy remain immutable.
    $review.cli=$observation.review
    $identity=$observation.identity
    $store.identity=$store.fresh_identity=$oa.oa_identity
    $store.package=$oa.package
    $store.path="C:\Program Files\WindowsApps\$($oa.package)\app\resources\codex.exe"
    $store.sha256=$oa.cli
    $store.signer=$oa.signer
    $store.bytes=$oa.bytes
    $store.version=$oa.version
    "PASS Pinned OFFICEASSIST 7G-R and 7H observations. $($oa.package) / $($oa.version)"
}
$task=@{enabled=$false;state='Disabled';release='0.4.15';instances=0;overlap='IgnoreNew';task_seconds=55;trigger_seconds=$null}
$xmlPath="$lab\task.xml"
$beforeXml=New-Phase7DTaskFixture -OldPackage "$prior\low-token" -Principal $sid
TextFile $xmlPath $beforeXml
function Read-TaskMarkers {
    $rows=@(Get-ChildItem -LiteralPath "$lab\production\submissions" -Force | Sort-Object Name | ForEach-Object {
        $_.Name+':'+(Digest $_.FullName)
    })
    if($rows.Count -ne 36){throw 'Marker count changed'}
    Get-TransitionDigest ([IO.File]::ReadAllText($xmlPath)+[char]10+($rows -join [char]10))
}
$hosts=@(@{ProcessId=71;CommandLine='powershell.exe -NoProfile -File Verify-Phase7D.ps1'},
         @{ProcessId=72;CommandLine='pwsh.exe -File Review.ps1'})
$actual=@{
    config=(Get-TransitionDigest $original);intent=$intent;prepared=(Digest "$prior\prepared.json")
    verified=(Digest "$prior\upgrade-verified.json");prepared_intent=$intent;verified_intent=$intent
    prepared_config=(Get-TransitionDigest $original);verified_config=(Get-TransitionDigest $original)
    journal=(Digest "$lab\production\journal.json");holds=(Digest "$prior\low-token\holds.json")
    last_cli=(Digest "$lab\production\last-cli-result.json");task_markers=(Read-TaskMarkers)
    inventory=(Digest "$reviewPath\Baseline.sha256");review=(Digest "$reviewPath\PACKAGE.sha256")
}
$expected=$actual.Clone()
$expected.root=$lab;$expected.sid=$sid;$expected.dispatcher=$dispatcher;$expected.identity=$identity;$expected.candidate=$policy.candidate
$inputs=@{Review=$review;Expected=$expected;Snapshot=$actual;Observed=$store;Task=$task;Processes=$hosts;InspectorPid=71
    OriginalJson=$original;Candidate=$hashes;Manifests=$manifests}
$expected.original_xml=Digest $xmlPath
$expected.recovery=Get-Phase7DRecoveryDigest $fixture
$expected.preserved=(Read-FixtureEvidence).preserved
$proposal=New-TransitionProposal @inputs

function Read-FixtureChange([string]$Op) {
    $sealed=[IO.File]::ReadAllText("$lab\plan.json")
    $params=@{Operation=$Op;PlanJson=$sealed;ExpectedPlanHash=$planPin;CurrentXml=[IO.File]::ReadAllText($xmlPath)
        Inputs=$inputs;Evidence=(Read-FixtureEvidence -Rollback:($Op -ceq 'Rollback'));Recovery=$fixture}
    Get-Phase7DAction @params
}
function Write-FixtureChange($Change) {
    if($Change.enabled -or $Change.resume_authorized){throw 'Activation requested'}
    $stage="$lab\action-$([guid]::NewGuid().ToString('N')).tmp"
    TextFile $stage $Change.xml
    [IO.File]::Replace($stage,$xmlPath,"$stage.bak")
    $xml=[IO.File]::ReadAllText($xmlPath)
    if(!$Change.xml.Equals($xml)){throw 'Task readback'}
    $task.release=$Change.release
    if($task.release -ceq '0.4.16'){
        $clock=Get-Phase7DClock $xml
        $task.task_seconds=$clock.task_seconds
        $task.trigger_seconds=$clock.trigger_seconds
        if($xml.Contains('0.4.15') -or !$xml.Contains('0.4.16')){throw 'Stale action'}
    }else{
        if(!$xml.Equals($beforeXml)){throw 'Rollback changed predecessor'}
        $task.task_seconds=55
        $task.trigger_seconds=$null
    }
}
function Assert-LabDisabled {
    Assert-TransitionInactive $task $hosts 71
    if($task.release -cne '0.4.15' -or (Read-TaskMarkers) -cne $expected.task_markers -or
       (Read-FixtureEvidence -Rollback).preserved -cne $expected.preserved){throw 'Original installation changed'}
}
function Open-FixtureLocks {
    $handles=@()
    try{
        foreach($name in 'maintenance','worker'){
            $handles+=[IO.File]::Open("$lab\$name.lock",'Open','ReadWrite','None')
        }
        return $handles
    }catch{foreach($handle in $handles){$handle.Dispose()};throw 'LockUnavailable'}
}
foreach($name in 'maintenance','worker'){
    TextFile "$lab\$name.lock" ''
}
foreach($name in 'maintenance','worker'){
    $busy=[IO.File]::Open("$lab\$name.lock",'Open','ReadWrite','None')
    try{Reject LockUnavailable {Open-FixtureLocks}}finally{$busy.Dispose()}
}
if($Phase7JCase){
    # Use only the verified predecessor fixture and proposal above. The 7J
    # installer owns all staging, publication, task copies and recovery.
    . "$PSScriptRoot\Phase7F-Task.ps1"
    . "$PSScriptRoot\Install-Phase7J.ps1"
    & "$PSScriptRoot\Test-Phase7J.ps1" -FixturePath $lab -Scenario $Phase7JCase
    return
}
$locks=Open-FixtureLocks
try{
    $null=New-Item -ItemType Directory -Path $private
    # Interrupted partial copy and interrupted publication both leave the old action.
    [IO.File]::Copy("$media\Message-Integrity.ps1","$private\Message-Integrity.ps1")
    Assert-LabDisabled
    foreach($row in [IO.File]::ReadAllLines("$reviewPath\Baseline.sha256")){
        $name=$row.Substring(66)
        if($name -ceq 'Message-Integrity.ps1'){continue}
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName("$private\$name"))
        [IO.File]::Copy("$media\$name","$private\$name")
    }
    if((TreeHash $private) -cne (TreeHash $media)){throw 'Staging mismatch'}
    [IO.File]::Copy("$prior\low-token\holds.json","$private\low-token\holds.json")
    TextFile "$private\low-token\config.json" $proposal.config
    $expected.candidate_tree=TreeHash $private
    $plan=New-Phase7DPlan -Inputs $inputs -Xml $beforeXml -Recovery $fixture -Preserved $expected.preserved -CandidateTree $expected.candidate_tree
    if($plan.task_seconds -ne $policy.task_seconds -or $plan.trigger_seconds -ne $policy.trigger_seconds -or
       !$plan.proof.config.Equals($proposal.config)){throw 'Plan mismatch'}
    $json=$plan|ConvertTo-Json -Depth 15 -Compress
    $planPin=Get-TransitionDigest $json
    TextFile "$lab\plan.json" $json
    Reject MissingEvidence {Read-FixtureChange Select}
    [IO.Directory]::Move($private,$next)
    Assert-LabDisabled
    $nextCfg=Read-LtJson "$next\low-token\config.json"
    Assert-LtManagerBundle $nextCfg "$next\low-token"
    $newSet=@(Read-LtPinnedManifests $nextCfg "$next\low-token")
    $observedHashes=Read-Binding $next
    foreach($key in $observedHashes.PSObject.Properties.Name){
        if($nextCfg.$key -cne $observedHashes.$key){throw "Target hash drift $key"}
    }
    $allowed=@('release','max_tick_seconds','cli_path','cli_package_full_name','cli_sha256','manager_path',
        'manifest_directory','adapter_path','package_sha256','adapter_sha256','manager_sha256','manager_bundle_sha256')
    if($old.Count -ne @($nextCfg.PSObject.Properties).Count){throw 'Unexpected property'}
    foreach($key in $old.Keys){
        $diff=($old[$key]|ConvertTo-Json -Depth 30 -Compress) -cne ($nextCfg.$key|ConvertTo-Json -Depth 30 -Compress)
        if($diff -ne ($key -cin $allowed)){throw "Scope mismatch $key"}
    }
    if($newSet.Count -ne 3 -or $nextCfg.max_tick_seconds -ne 360 -or
       $nextCfg.cli_path -cne $store.path -or $nextCfg.release -cne '0.4.16' -or
       (Digest "$next\low-token\holds.json") -cne $actual.holds){throw 'Activation scope drift'}

    # Interrupt after publication and re-open the plan. Every rejected selection
    # must leave the original disabled task and all predecessor evidence intact.
    $select={Read-FixtureChange Select}
    TextFile "$lab\plan.json" ($json+' ')
    Reject PlanDrift $select
    TextFile "$lab\plan.json" $json
    TextFile $xmlPath ($beforeXml.Replace('PT55S','PT54S'))
    Reject TaskChanged $select
    TextFile $xmlPath $beforeXml
    $task.instances=1;Reject RequireDisabledTask $select;$task.instances=0
    $task.trigger_seconds=0;Reject PredecessorTaskDrift $select;$task.trigger_seconds=$null
    $cmd=$hosts[1].CommandLine
    $hosts[1].CommandLine=$null;Reject UnreadableCommandLine $select
    $hosts[1].CommandLine='pwsh -File Invoke-LowTokenWorker.ps1';Reject PossibleDispatcherActivity $select
    $hosts[1].CommandLine=$cmd
    $store.fresh_identity='stale';Reject RegistrationDrift $select;$store.fresh_identity=$identity
    $savedSigner=$store.signer
    $store.signer='F'*40;Reject CliDrift-signer $select
    $review.cli.signer=$store.signer;Reject RevalidationFailed $select
    $review.cli.signer=$store.signer=$savedSigner
    if($Phase7IEvidenceRoot){
        Test-Phase7IPreviousCli $prior $nextCfg
        Test-Phase7IDrift $observation $policy $store $review $expected $select
    }
    $saved=$actual.journal
    $actual.journal=$expected.journal='0'*64;Reject RevalidationFailed $select
    $actual.journal=$expected.journal=$saved
    $row=$fixture.records[1]
    $row.limit=4;Reject UnreviewedEvidence $select;$row.limit=3
    $marker="$lab\production\submissions\1.json"
    TextFile $marker 'drift';Reject UnreviewedEvidence $select;TextFile $marker 'marker-1'
    Assert-LabDisabled
    'PASS Paired and single evidence drift, queue changes, marker changes, active and unknown processes rejected.'

    $change=Read-FixtureChange Select
    # Optional Phase 7F sidecar. The 7D fixture still has synthetic paths,
    # principal and limits. Only its release checks are reused for the export.
    if($ExactExportPath){
        . "$PSScriptRoot\Phase7F-Task.ps1"
        . "$PSScriptRoot\Test-Phase7F.ps1"
        Start-Phase7FRehearsal $ExactExportPath
    }
    Write-FixtureChange $change
    if((Read-TaskMarkers) -ceq $expected.task_markers){throw 'Task snapshot did not change'}
    Reject TaskChanged $select
    $task.enabled=$true;Reject RequireDisabledTask {Read-FixtureChange Rollback};$task.enabled=$false
    $saved=[IO.File]::ReadAllText("$prior\prepared.json")
    TextFile "$prior\prepared.json" 'damaged'
    Reject TransitionDrift-predecessor_ticket {Read-FixtureChange Rollback}
    TextFile "$prior\prepared.json" $saved
    # Simulate a restart with candidate corruption and the replacement CLI gone.
    $plan=$null;$json=$null;$proposal=$null
    $store.status='Missing'
    TextFile "$next\low-token\fixture-damage.txt" 'unexpected'
    if($ExactExportPath){Complete-Phase7FRehearsal $ExactExportPath}
    Write-FixtureChange (Read-FixtureChange Rollback)
    Assert-LabDisabled
    Reject TaskChanged {Read-FixtureChange Rollback}
    $store.status='Ok'
    Reject UnreviewedEvidence $select
    Assert-LabDisabled
    if((Digest "$lab\plan.json") -cne $planPin -or
       (Get-Phase7DRecoveryDigest $fixture) -cne $expected.recovery){throw 'Preservation failure'}
    if($Phase7IEvidenceRoot){
        $verified=Get-Phase7IObservation $Phase7IEvidenceRoot
        Assert-Phase7IResult $verified $lab $planPin
        if($verified.pin -cne $observation.pin -or (Digest "$lab\candidate.utf8.txt") -cne $verified.proposed -or
           (Digest "$lab\restored.utf8.txt") -cne $verified.observed.original){throw 'Phase 7I evidence drift'}
        $sidecar=[ordered]@{
            scope='OfflineReviewOnly';approved=$false;enabled=$false;dispatch_allowed=$false
            archive_7d=$sourceDigest7I;archive_7b=$policy.review_sha256
            observation_7gr=$verified.observed.evidence;observation_7h=$verified.pin
            original=$verified.observed.original;proposed=$verified.proposed
            identity=$verified.identity;cli=$verified.review;plan=$planPin
            config=(Digest "$next\low-token\config.json");restored=(Digest "$lab\restored.utf8.txt")
        }|ConvertTo-Json -Depth 5 -Compress
        TextFile "$lab\offline-7I.json" $sidecar
        $resultHash=Get-TransitionDigest $sidecar
        $null=Read-Phase7IEvidence "$lab\offline-7I.json" $resultHash
        "PASS Phase 7I offline evidence SHA256 $resultHash"
    }
    'PASS Disabled selection and rollback, including damaged successor and unavailable CLI. Original task and 36 markers restored.'
    'PASS Both holds, predecessor files, production journal and three private pilot snapshots preserved in the lab.'
    if($ExactExportPath){'PASS Phase 7F. Exact export restored. Offline review only.'}
}finally{foreach($handle in $locks){$handle.Dispose()}}
'PASS Offline Phase 7D. No scheduler, live queue, installed release, worker, adapter or Codex CLI used.'
