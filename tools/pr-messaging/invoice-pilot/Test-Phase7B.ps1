#requires -Version 5.1
# Offline WVE only. Every write is to a unique local synthetic installation.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ZipPath,[Parameter(Mandatory)][string]$ExpectedSha256)
$ErrorActionPreference='Stop'
if($env:COMPUTERNAME -cne 'WES-VIDEOEDITOR' -or $PSVersionTable.PSVersion.Major -ne 5 -or
   $MyInvocation.InvocationName -eq '.' -or $ZipPath -notmatch '^[a-z]:\\'){throw 'Dedicated WVE Windows PowerShell only'}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$enc=[Text.UTF8Encoding]::new($false,$true)
$lab=Join-Path (Split-Path -Parent $ZipPath) ('lab-'+[guid]::NewGuid().ToString('N').Substring(0,12)+'.tmp')
if($lab -notmatch '^[a-z]:\\' -or [IO.DriveInfo]::new($lab.Substring(0,1)).DriveType -ne 'Fixed'){throw 'Local disk only'}
foreach($file in (Split-Path -Parent $lab),$ZipPath){
    for($p=$file;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if([IO.File]::GetAttributes($p) -band 1024){throw 'Untrusted path'}
    }
}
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
function Save-FixtureAction($Change){
    if($Change.enabled -or $Change.resume_authorized){throw 'Attempt to enable fixture'}
    $stage="$lab\action-$([guid]::NewGuid().ToString('N')).tmp"
    TextFile $stage $Change.release
    [IO.File]::Replace($stage,"$lab\disabled.txt","$stage.bak")
    $task.release=[IO.File]::ReadAllText("$lab\disabled.txt")
    if($task.release -cne $Change.release){throw 'Action readback'}
}
function Read-FixtureEvidence {
    [pscustomobject]@{
        source_sha256=(Digest "$prior\low-token\config.json")
        predecessor_intent=(Digest "$lab\releases\0.4.15.upgrading.json")
        predecessor_ticket=(Digest "$prior\prepared.json")
        predecessor_proof=(Digest "$prior\upgrade-verified.json")
        preserved=(Get-TransitionDigest ((TreeHash $prior)+(TreeHash "$lab\production")))
        candidate_sha256=$(if([IO.File]::Exists("$next\low-token\config.json")){Digest "$next\low-token\config.json"})
        review_inventory=(Digest "$reviewPath\PACKAGE.sha256")
        candidate_tree=$(if([IO.Directory]::Exists($next)){TreeHash $next})
    }
}
"Fixture $lab"
# Keep the same ZIP open from independent verification through extraction.
$file=[IO.File]::Open($ZipPath,'Open','Read','Read')
try{
    & "$PSScriptRoot\Verify-Phase7B.ps1" -ZipPath $ZipPath -ExpectedSha256 $ExpectedSha256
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
$adapter=[IO.File]::ReadAllText("$media\low-token\Invoke-CodexQueueAdapter.ps1")
$worker=[IO.File]::ReadAllText("$media\low-token\Invoke-LowTokenWorker.ps1")
$manager=[IO.File]::ReadAllText("$media\manager-bundle\low-token\Manager.Extensions.ps1")
if((Digest "$media\low-token\Invoke-CodexQueueAdapter.ps1") -cne '9F676C082C3EAA7398D3CE63A03A81139812BDF6302F8B867056A27E654CF5C2'){
    throw 'Adapter fixture pin'
}
if(!$adapter.Contains('    . "$PSScriptRoot\CliReview.ps1"') -or $adapter.Contains('$PSScriptRootCliReview') -or
   !$adapter.Contains('low-token\releases\0.4.16\low-token') -or !$adapter.Contains('finally{$proof.file.Dispose()}') -or
   !$worker.Contains("){360}else{55}") -or !$worker.Contains('Test-LtHeld $holds $r.message_id $null') -or
   !$manager.Contains('Test-LtHeld $rows $MessageId $AttemptId') -or
   ($worker+$manager+$adapter) -match '0\.4\.15|Get-PilotExclusion|Assert-PilotConfig'){throw 'Unexpected generated policy'}
$manifests=@(Get-LtManifestSnapshot "$prior\manifests\$($review.manifest_set)" $review.manifest_set)
# Run only the pinned publication block. Use the actual exclusive marker on
# a synthetic path, a disposable proof stream, and a mock CLI.
& {
    $start=$adapter.IndexOf('    $proof=Open-LtVerifiedCli $cfg')
    $end=$adapter.IndexOf('    if($cfg.hold_register_sha256){',$start)
    if($start -lt 0 -or $end -le $start){throw 'Publication block missing'}
    $block=[scriptblock]::Create($adapter.Substring($start,$end-$start))
    $tokens=$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile("$prior\low-token\Canary.Guards.ps1",[ref]$tokens,[ref]$errors)
    $markerFn=@($ast.EndBlock.Statements|Where-Object {
        $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq 'New-LtCanarySubmissionMarker'
    })
    if($errors.Count -or $markerFn.Count -ne 1){throw 'Marker implementation missing'}
    . ([scriptblock]::Create($markerFn[0].Extent.Text))
    $calls=@{count=0}
    function Open-LtVerifiedCli($Pin){
        $calls.stream=[IO.MemoryStream]::new()
        @{file=$calls.stream}
    }
    function Assert-LtCurrentCli($Pin,$Handle){if(!$Handle.file.CanRead){throw 'Lost proof'}}
    function Invoke-ReviewedQueueSubmission {
        if(!$calls.stream.CanRead -or ![IO.File]::Exists($marker)){throw 'Missing marker or held proof'}
        $calls.count++
        throw 'InjectedCliTimeout'
    }
    $cfg=@{};$LiveConfigPath="$reviewPath\Review.json";$digest=Digest $LiveConfigPath
    $marker="$lab\isolated-marker.json";$MessageId='fixture';$AttemptId='lt-001';$CliPath='mock';$argv=@('mock')
    $actualDigest=$digest;$digest='bad'
    Reject WorkerConfigChanged $block
    if($calls.stream.CanRead -or [IO.File]::Exists($marker)){throw 'Configuration drift proceeded'}
    $digest=$actualDigest
    Reject InjectedCliTimeout $block
    if($calls.stream.CanRead){throw 'Leaked handle'}
    $pin=Digest $marker
    try{& $block;throw 'Duplicate publication'}catch [IO.IOException]{}
    if($calls.stream.CanRead -or $calls.count -ne 1 -or (Digest $marker) -cne $pin){throw 'Duplicate marker changed'}
    'PASS Config drift, proof lifetime, timeout, and actual create-new marker retained on collision.'
}
$oldHashes=Read-Binding $prior
$hashes=Read-Binding $media
$pkg='OpenAI.Codex_26.1212.2500.0_x64__2p2nqsd0c76g0'
$dispatcher=[guid]::NewGuid().ToString()
$sid='S-1-5-21-100-200-300-1010'
TextFile "$prior\low-token\holds.json" '["planned","submitted"]'
TextFile "$lab\production\journal.json" '{"fixture":true}'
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
foreach($n in 'prepared','upgrade-verified'){TextFile "$prior\$n.json" $ticket}
$identity='11-22-33-44-55-66-77-88-11-22-33-44-55-66-77-88-11-22-33-44-55-66-77-88'
$store=@{
    old_state='MissingDirectory';registrations=1;kind='Store';status='Ok';development=$false;arch='X64'
    signature='Valid';publisher='CN=50BDFD77-8903-4850-9FFE-6E8522F64D5B';identity=$identity;fresh_identity=$identity
    reparse=$false;path="C:\Program Files\WindowsApps\$($review.cli.package)\app\resources\codex.exe"
    package=$review.cli.package;sha256=$review.cli.sha256;signer=$review.cli.signer;bytes=$review.cli.bytes;version=$review.cli.version
}
$task=@{enabled=$false;state='Disabled';release='0.4.15';instances=0;overlap='IgnoreNew';task_seconds=55;trigger_seconds=0}
TextFile "$lab\disabled.txt" $task.release
$hosts=@(@{ProcessId=71;CommandLine='powershell.exe -NoProfile -File Verify-Phase7B.ps1'},
         @{ProcessId=72;CommandLine='pwsh.exe -File Review.ps1'})
$actual=@{
    config=(Get-TransitionDigest $original);intent=$intent;prepared=(Digest "$prior\prepared.json")
    verified=(Digest "$prior\upgrade-verified.json");prepared_intent=$intent;verified_intent=$intent
    prepared_config=(Get-TransitionDigest $original);verified_config=(Get-TransitionDigest $original)
    journal=(Digest "$lab\production\journal.json");holds=(Digest "$prior\low-token\holds.json")
    last_cli=(Digest "$lab\production\last-cli-result.json");task_markers=(TreeHash "$lab\production\submissions")
    inventory=(Digest "$reviewPath\Baseline.sha256");review=(Digest "$reviewPath\PACKAGE.sha256")
}
$expected=$actual.Clone()
$expected.root=$lab;$expected.sid=$sid;$expected.dispatcher=$dispatcher;$expected.identity=$identity;$expected.candidate=$hashes
$inputs=@{Review=$review;Expected=$expected;Snapshot=$actual;Observed=$store;Task=$task;Processes=$hosts;InspectorPid=71
    OriginalJson=$original;Candidate=$hashes;Manifests=$manifests}
$plan={New-TransitionProposal @inputs}
$proposal=& $plan
if($proposal.scheduler_budget_fits -or $proposal.enable_allowed -or $proposal.approved){throw 'Unsafe proposal'}
$task.task_seconds=390
if(!(Test-TransitionClock $task 360)){throw 'Valid task clock rejected'}
$task.trigger_seconds=55
if(Test-TransitionClock $task 360){throw 'Trigger timeout missed'}
$task.trigger_seconds=0
$task.task_seconds=55
$task.enabled=$true;Reject RequireDisabledTask $plan;$task.enabled=$false
$task.instances=1;Reject RequireDisabledTask $plan;$task.instances=0
foreach($process in $hosts){
    $saved=$process.CommandLine
    $process.CommandLine='powershell.exe -File Invoke-LowTokenWorker.ps1';Reject PossibleDispatcherActivity $plan
    $process.CommandLine=$null;Reject UnreadableCommandLine $plan
    $process.CommandLine=$saved
}
foreach($key in 'signer','version','sha256','package','bytes'){
    $saved=$store[$key];$store[$key]='changed';Reject "CliDrift-$key" $plan;$store[$key]=$saved
}
foreach($key in 'old_state','signature','fresh_identity','path'){
    $saved=$store[$key];$store[$key]='unverified';Reject RegistrationDrift $plan;$store[$key]=$saved
}
foreach($key in 'task_markers','config','intent','prepared','verified','holds','journal','last_cli','review','inventory'){
    $actual[$key]='changed';Reject "SnapshotDrift-$key" $plan;$actual[$key]=$expected[$key]
}
$actual.verified_intent='stale';Reject BrokenPredecessorChain $plan;$actual.verified_intent=$intent
$inputs.OriginalJson=$original.Replace('low-token-officeassist','wrong-owner');Reject BrokenPredecessorChain $plan
$inputs.OriginalJson=$original
$inputs.Manifests=@($manifests[0],$manifests[1],$manifests[1]);Reject RoomCount $plan
$inputs.Manifests=$manifests
$inputs.Candidate=$hashes.PSObject.Copy()
$inputs.Candidate.adapter_sha256='0'*64;Reject CandidateDigestMismatch $plan;$inputs.Candidate=$hashes
'PASS Review bindings, CLI drift, unknown script hosts, task limits and stale proof checks.'

# Compare the full preserved trees and simulate the disabled action as one
# replaceable file. Neither the real task nor any transport function is used.
$priorEvidence=Read-FixtureEvidence
$proposal|Add-Member preserved $priorEvidence.preserved
$proposal|Add-Member candidate_tree ('0'*64)
function Select-Fixture {
    $task.release=[IO.File]::ReadAllText("$lab\disabled.txt")
    $change=Get-DisabledTransition Select $task $hosts 71 $proposal (Read-FixtureEvidence)
    Save-FixtureAction $change
}
function Restore-Fixture {
    $task.release=[IO.File]::ReadAllText("$lab\disabled.txt")
    $change=Get-DisabledTransition Rollback $task $hosts 71 $proposal (Read-FixtureEvidence)
    Save-FixtureAction $change
}
function Assert-LabDisabled {
    Assert-TransitionInactive $task $hosts 71
    if([IO.File]::ReadAllText("$lab\disabled.txt") -cne '0.4.15' -or
       $priorEvidence.preserved -cne (Read-FixtureEvidence).preserved){throw 'Historical state changed'}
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
$locks=Open-FixtureLocks
try{
    $null=New-Item -ItemType Directory -Path $private
    # Interrupted partial copy and interrupted publication both leave the old action.
    [IO.File]::Copy("$media\Message-Integrity.ps1","$private\Message-Integrity.ps1")
    Reject TransitionDrift-candidate_sha256 {Select-Fixture}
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
    $proposal.candidate_tree=TreeHash $private
    TextFile "$lab\proof.json" ($proposal|ConvertTo-Json -Depth 30)
    $proofPin=Digest "$lab\proof.json"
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
    $task.enabled=$true;Reject RequireDisabledTask {Select-Fixture};$task.enabled=$false
    $changed=Read-FixtureEvidence
    $changed.preserved='0'*64
    Reject TransitionDrift-preserved {Get-DisabledTransition Select $task $hosts 71 $proposal $changed}
    Select-Fixture
    Reject StaleTaskAction {Select-Fixture}
    # Simulate restart after a switch. Load the sealed proof from disk, then
    # restore even if the new package has since been damaged.
    if((Digest "$lab\proof.json") -cne $proofPin){throw 'Proof changed'}
    $proposal=Read-LtJson "$lab\proof.json"
    TextFile "$next\low-token\fixture-damage.txt" 'extra'
    Restore-Fixture
    Assert-LabDisabled
    Reject StaleTaskAction {Restore-Fixture}
    Reject TransitionDrift-candidate_tree {Select-Fixture}
    Assert-LabDisabled
}finally{foreach($handle in $locks){$handle.Dispose()}}
'PASS Two lock conflicts, staged copy, publication, interrupted disabled selection, rollback and repeat rejection.'
'PASS Original 22 files, both synthetic holds, journal and 36 fixture markers preserved.'
foreach($test in 'Test-Phase7BBudget.ps1','Test-Phase7BHold.ps1','Test-Phase7BPairs.ps1'){
    & powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "$PSScriptRoot\$test" -Media $media
    if($LASTEXITCODE -ne 0){throw "Fixture failure $test"}
}
'PASS Review-only offline suite. No operational entry point, queue, CLI or scheduled task used.'
