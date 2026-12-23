#requires -Version 5.1
# Test-Phase7D.ps1 invokes this test after verifying both review archives,
# recreating the isolated predecessor and loading the pinned 7H observations.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$FixturePath,
      [Parameter(Mandatory)][ValidateSet('Clean','Interrupted','Conflicts','AfterSelection','Backup')][string]$Scenario)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
if($FixturePath -cne $lab -or !$Phase7JCase -or
   [Environment]::MachineName -cne 'WES-VIDEOEDITOR'){throw 'Use the 7D fixture entry point'}
Write-JNew "$lab\.offline-7j" "Guarded fixture $lab"
Assert-JLab $lab
$installerPin=Get-JHash "$PSScriptRoot\Install-Phase7J.ps1"
$envArgs=@{Root=$lab;Inputs=$inputs;Recovery=$fixture;InstallerHash=$installerPin}
$make=$envArgs.Clone()
$make.Observation=Get-Phase7IObservation $Phase7IEvidenceRoot
$make.Export=$ExactExportPath
$realVersion=$store.version
$store.version=$review.cli.version=$policy.cli.version
Reject CliDrift-version {New-JInstallerPlan @make}
$review.cli.version=$store.version=$realVersion
$pkgJ=New-JInstallerPlan @make
$envArgs.IntentHash=$pkgJ.expected
$backupJ="$lab\releases\0.4.16.rollback"
$intentJ="$lab\releases\0.4.16.upgrading.json"
$stageJ="$lab\releases\0.4.16.pending"
$currentJ="$lab\current.xml"
Write-JNew $currentJ $pkgJ.original
$baselineJ=Get-JOldEvidence $lab
$fault=@{name='';hit=0;mutate=$null}

function Invoke-JCheckpoint([string]$Name){
    if($Name -cne $fault.name){return}
    $fault.hit++
    if($null -ne $fault.mutate){& $fault.mutate;return}
    throw "Stopped after $Name"
}
function Require-JState($Result,[string]$State){
    if($Result.scope -cne 'GuardedOfflineOnly' -or $Result.state -cne $State -or $Result.enabled -or
       $Result.service_restored -or $Result.approved -or $Result.dispatch_allowed -or
       $Result.intent -cne $pkgJ.expected){throw "Unexpected result $State"}
    $wanted=if($State -ceq 'Selected'){$observation.proposed}else{$oa.original}
    if((Get-JHash $currentJ) -cne $wanted -or $Result.xml -cne $wanted){throw 'Wrong task readback'}
}
function Stop-JAt($Name,$Mode){
    $fault.name=$Name;$fault.hit=0
    Reject "Stopped after $Name" {Invoke-JInstaller @envArgs -Operation $Mode -Package $pkgJ}
    $fault.name=''
    if($fault.hit -ne 1){throw 'Fault was not injected'}
}
function Reject-JChange([string]$Path,[string]$Reason,[scriptblock]$Case){
    $originalBytes=[IO.File]::ReadAllBytes($Path)
    $originalXml=Get-JHash $currentJ
    try{
        [IO.File]::AppendAllText($Path,' ')
        Reject $Reason $Case
        if($Path -cne $currentJ -and (Get-JHash $currentJ) -cne $originalXml){throw 'Unexpected swap'}
    }finally{[IO.File]::WriteAllBytes($Path,$originalBytes)}
}
function Park-JFixture([string]$Source,[string]$Name){
    $to="$lab\$Name"
    foreach($path in $Source,$to){
        $full=[IO.Path]::GetFullPath($path)
        if($full -cne $path -or !$full.StartsWith("$lab\",[StringComparison]::Ordinal)){throw 'Wrong lab path'}
    }
    if(!(Test-JEntry $Source) -or (Test-JEntry $to)){throw 'Invalid parked fixture'}
    [IO.Directory]::Move($Source,$to)
}
function Inspect-JState([string]$State){
    Require-JState (Invoke-JInstaller @envArgs -Operation Inspect) $State
}
$installJ={Invoke-JInstaller @envArgs -Operation Install -Package $pkgJ}
$selectJ={Invoke-JInstaller @envArgs -Operation Select}
$rollbackJ={Invoke-JInstaller @envArgs -Operation Rollback}
$recoverJ={Invoke-JInstaller @envArgs -Operation Recover}
$envBad=$envArgs.Clone()
$envBad.InstallerHash='A'*64
Reject 'Installer drift' {Invoke-JInstaller @envBad}
$envBad=$envArgs.Clone()
$envBad.IntentHash='B'*64
Reject 'Unreviewed intent' {Invoke-JInstaller @envBad -Operation Install -Package $pkgJ}
Reject 'Exact operation required' {Invoke-JInstaller @envArgs -Operation select}
foreach($name in 'maintenance','worker'){
    $lockJ=[IO.File]::Open("$lab\$name.lock",'Open','ReadWrite','None')
    try{Reject 'Lock busy' $installJ}finally{$lockJ.Dispose()}
}
if($Scenario -eq 'Backup'){
    Stop-JAt Backup Install
    Reject 'Upgrade path occupied' $installJ
    Reject 'Missing text' $recoverJ
    if((Test-JEntry $next) -or (Test-JEntry $intentJ) -or !(Test-JEntry "$backupJ\original.xml") -or
       (Get-JHash $currentJ) -cne $oa.original){throw 'Pre-intent drift'}
    Assert-LabDisabled
    'PASS Pre-intent interruption stopped safely. Backup preserved and task unchanged. No publication.'
    return
}
if($Scenario -eq 'Interrupted'){
    Stop-JAt Intent Install
    Inspect-JState Original
    $store.status='Missing';Reject RegistrationDrift $recoverJ;$store.status='Ok'
    if((Test-JEntry $next) -or (Test-JEntry $stageJ)){throw 'Unexpected publication'}
    Stop-JAt Copy Recover
    if((Get-JTree $stageJ).Count -ne 1){throw 'Wrong partial inventory'}
    $partial=(Get-ChildItem -LiteralPath $stageJ -Recurse -File)[0].FullName
    Reject-JChange $partial 'Interrupted copy drift' $recoverJ
    Stop-JAt Published Recover
    Inspect-JState Original
    Reject 'Missing text' $selectJ
    Require-JState (& $recoverJ) Original
    'PASS Intent, partial-copy and publication interruptions recovered. Corrupt partial copy refused.'
}elseif($Scenario -eq 'Conflicts'){
    $null=New-Item -ItemType Directory -Path $next
    Reject 'Upgrade path occupied' $installJ
    Park-JFixture $next 'existing-target'
    $store.status='Missing';Reject RegistrationDrift $installJ;$store.status='Ok'
    $task.enabled=$true;Reject RequireDisabledTask $installJ;$task.enabled=$false
    $task.instances=1;Reject RequireDisabledTask $installJ;$task.instances=0
    Reject-JChange "$media\low-token\Invoke-LowTokenWorkerHidden.vbs" 'Guarded media drift' $installJ
    $fault.name='BeforePublish'
    $fault.mutate={$store.status='Missing'}
    Reject RegistrationDrift $installJ
    $store.status='Ok';$fault.name='';$fault.mutate=$null
    if(Test-JEntry $next){throw 'Published despite CLI drift'}
    $null=New-Item -ItemType Directory -Path $next
    Reject 'Conflicting publication' $recoverJ
    Park-JFixture $next 'raced-target'
    Require-JState (& $recoverJ) Original
}else{
    Require-JState (& $installJ) Original
}
Inspect-JState Original
Reject 'Upgrade path occupied' $installJ
if((Test-JEntry $stageJ) -or (Get-JTree $next).Count -ne 20){throw 'Bad target inventory'}
$cfgJ=Read-LtJson "$next\low-token\config.json"
Assert-LtManagerBundle $cfgJ "$next\low-token"
$pinsJ=@(Read-LtPinnedManifests $cfgJ "$next\low-token")
if($pinsJ.Count -ne 3 -or $cfgJ.cli_sha256 -cne $oa.cli -or
   (Get-JHash "$prior\low-token\holds.json") -cne (Get-JHash "$next\low-token\holds.json")){throw 'Pins or holds changed'}
Test-Phase7IPreviousCli $prior $cfgJ
if($Scenario -eq 'Conflicts'){
    Reject-JChange $currentJ 'Unknown task or swap history' $selectJ
    Reject-JChange "$next\low-token\config.json" 'Guarded tree mismatch' $selectJ
    Reject-JChange "$next\low-token\Invoke-CodexQueueAdapter.ps1" 'Guarded tree mismatch' $selectJ
    Reject-JChange "$backupJ\plan.json" 'Evidence drift plan.json' $selectJ
    Reject-JChange $intentJ 'Evidence drift 0.4.16.upgrading.json' $selectJ
    Reject-JChange "$lab\production\journal.json" 'Preservation drift preserved' $selectJ
    Reject-JChange "$lab\production\submissions\1.json" 'Preservation drift preserved' $selectJ
    Reject-JChange "$lab\private-pilots\fixture-234.json" 'Preservation drift preserved' $selectJ
    Reject-JChange "$prior\low-token\holds.json" 'Preservation drift preserved' $selectJ
    $store.status='Missing';Reject RegistrationDrift $selectJ;$store.status='Ok'
    $store.version=$policy.cli.version;Reject CliDrift-version $selectJ;$store.version=$oa.version
    $task.instances=1;Reject RequireDisabledTask $selectJ;$task.instances=0
    $fault.name='BeforeSelect'
    $pub="$backupJ\published.json"
    $pubBytes=[IO.File]::ReadAllBytes($pub)
    $fault.mutate={ [IO.File]::AppendAllText($pub,' ') }
    try{Reject 'Evidence drift published.json' $selectJ}finally{[IO.File]::WriteAllBytes($pub,$pubBytes)}
    $fault.mutate={ $null=New-Item -ItemType Directory -Path $stageJ }
    Reject 'Conflicting publication' $selectJ
    Park-JFixture $stageJ 'raced-pending'
    $fault.name='';$fault.mutate=$null
    Inspect-JState Original
    'PASS Conflicting targets, active tasks, CLI, proof, journal, marker, pilot, holds and pre-swap changes blocked.'
}
if($Scenario -eq 'Interrupted'){
    Stop-JAt AfterSelect Select
}elseif($Scenario -eq 'AfterSelection'){
    $fault.name='AfterSelect'
    $fault.mutate={$store.status='Missing'}
    Reject 'Selected disabled, verification failed. RegistrationDrift' $selectJ
    $fault.name='';$fault.mutate=$null
}else{Require-JState (& $selectJ) Selected}
Inspect-JState Selected
Reject 'Already switched' $selectJ
Reject 'Installation no longer pending' $recoverJ
$selectedJ=Read-JText $currentJ $observation.proposed
Write-JNew "$lab\candidate.utf8.txt" $selectedJ
$store.status='Missing'
# Lose both candidate and CLI. Restoration must rely only on the pre-sealed
# predecessor. Do not overwrite any operational evidence for this test.
if($Scenario -ne 'Clean'){
    Park-JFixture $next 'damaged-release'
    Park-JFixture "$lab\zip" 'unavailable-media'
}
Reject-JChange "$backupJ\original.xml" 'Evidence drift original.xml' $rollbackJ
Reject-JChange "$prior\prepared.json" 'Preservation drift predecessor_ticket' $rollbackJ
$task.enabled=$true;Reject RequireDisabledTask $rollbackJ;$task.enabled=$false
if($Scenario -eq 'Interrupted'){Stop-JAt AfterRollback Rollback}
else{Require-JState (& $rollbackJ) Restored}
Inspect-JState Restored
Reject 'Not selected' $rollbackJ
Reject 'Already switched' $selectJ
Reject 'Installation no longer pending' $recoverJ
Assert-LabDisabled
if((Get-JOldEvidence $lab).preserved -cne $baselineJ.preserved){throw 'Baseline drift'}
& "$PSScriptRoot\Test-Phase7FDelta.ps1" -OriginalPath $ExactExportPath -CandidatePath "$lab\candidate.utf8.txt" -RestoredPath $currentJ
"PASS $Scenario guarded installation and disabled rollback. Intent $($pkgJ.expected) installer $installerPin"
'PASS 0.4.15 disabled, service unavailable. No Scheduler, CLI, queue, holds or operational actions.'
