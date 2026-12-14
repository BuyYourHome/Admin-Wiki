[CmdletBinding()]
param(
    [ValidateSet('Plan','RefreshManifests','Stage','StartValidation','PromoteLive','UpgradeLive','RecoverUpgrade','RestorePrevious','EnrollValidationDestination','Rollback')]
    [string]$Action='Plan',
    [string]$ExpectedMachine='WES-VIDEOEDITOR',
    [string]$DispatcherTaskId='01a05d0c-8031-7d92-9474-ab2330008ddb',
    [string]$LegacyAutomationId='pr-messaging-dispatcher-wes-videoeditor',
    [switch]$AllowActiveEmbeddedFallback,
    [string]$ValidationMessageId,
    [string]$DestinationProjectRoom,
    [string]$DestinationTaskId,
    [string]$ExpectedManifestSha256,
    [string]$ExpectedValidationPayloadHash,
    [string]$ExpectedHoldSha256,
    [string]$ExpectedConfigSha256,
    [switch]$InspectStoreUpdate,
    [switch]$ApproveStoreUpdate,
    [string]$ExpectedOldCliSha256,
    [string]$ReplacementSha256,
    [string]$ApprovedCliVersion,
    [string]$ApprovedFileIdentity,
    [string]$ExpectedOwnerGeneration,
    [string]$PreviousConfigPath,
    [hashtable]$ReviewedFiles,
    [string]$ReviewedSet
)
$ErrorActionPreference='Stop'
if(($InspectStoreUpdate -or $ApproveStoreUpdate -or $ExpectedOldCliSha256 -or $ReplacementSha256 -or $ApprovedCliVersion -or $ApprovedFileIdentity) -and
   $Action -notin @('UpgradeLive','RecoverUpgrade')){throw 'StoreTransitionScopeMismatch'}
$release='0.4.15'
$queue='\\WES-VIDEOEDITOR\BYH-PRMessaging$'
$task="BYH PR Messaging Worker - $ExpectedMachine"
$root=Join-Path $env:LOCALAPPDATA "BuyYourHome\PRMessaging\low-token\releases\$release"
$pkg=Join-Path $root 'low-token'
$state=Join-Path $env:LOCALAPPDATA 'BuyYourHome\PRMessaging\low-token\production'
$configPath=Join-Path $pkg 'config.json'
$ownerPath=Join-Path (Join-Path $queue '.transport-owners') ($ExpectedMachine.ToUpperInvariant()+'.json')
$ps='C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
$wscript='C:\Windows\System32\wscript.exe'
$legacyTask='BYH PR Messaging Assisted Worker - Quickbooks'
$files=@('Common.ps1','Process.ps1','Canary.Guards.ps1','Invoke-LowTokenWorker.ps1','Invoke-CodexQueueAdapter.ps1','Invoke-ManagerCommand.ps1','Invoke-LowTokenWorkerHidden.vbs')
# Only Verify-Release.ps1 supplies the reviewed output mapping. The trust
# boundary is the operator's independent verifier hash, never a caller flag.
$media=Join-Path $PSScriptRoot 'approved-manifests'
if($Action -ne 'Plan'){
    if($MyInvocation.ScriptName -cne (Join-Path $PSScriptRoot 'Verify-Release.ps1') -or
        $ReviewedFiles.Count -ne 15 -or $ReviewedSet -cnotmatch '^[0-9a-f]{64}$'){throw 'VerifiedReleaseRequired'}
}
. (Join-Path $PSScriptRoot 'Common.ps1')
if($Action -notin @('Plan','UpgradeLive','RecoverUpgrade','Stage')){
    Assert-LtInstalledMedia $root $ReviewedFiles
    Assert-TrustedPath $configPath
}
. (Join-Path $PSScriptRoot 'installer\CliReview.ps1')

function New-LtWorkerTaskAction([string]$Package,[string]$WorkerConfig,[string]$Mode,[string]$MessageId='') {
    $launcher=Join-Path $Package 'Invoke-LowTokenWorkerHidden.vbs'
    $worker=Join-Path $Package 'Invoke-LowTokenWorker.ps1'
    $arguments="//B //NoLogo `"$launcher`" `"$ps`" `"$worker`" `"$WorkerConfig`" `"$Mode`""
    if(![string]::IsNullOrWhiteSpace($MessageId)){$arguments+=" `"$MessageId`""}
    New-ScheduledTaskAction -Execute $wscript -Argument $arguments
}

function Get-LtTaskStructure($ScheduledTask) {
    [ordered]@{
        actions=@($ScheduledTask.Actions|ForEach-Object{[ordered]@{execute=[string]$_.Execute;arguments=[string]$_.Arguments;working_directory=[string]$_.WorkingDirectory}})
        triggers=@($ScheduledTask.Triggers|ForEach-Object{[ordered]@{start_boundary=[string]$_.StartBoundary;repetition_interval=[string]$_.Repetition.Interval;repetition_duration=[string]$_.Repetition.Duration;repetition_stop_at_duration_end=[bool]$_.Repetition.StopAtDurationEnd}})
        principal=[ordered]@{user_id=[string]$ScheduledTask.Principal.UserId;logon_type=[string]$ScheduledTask.Principal.LogonType;run_level=[string]$ScheduledTask.Principal.RunLevel}
        settings=[ordered]@{hidden=[bool]$ScheduledTask.Settings.Hidden;multiple_instances=[string]$ScheduledTask.Settings.MultipleInstances;execution_time_limit=[string]$ScheduledTask.Settings.ExecutionTimeLimit;start_when_available=[bool]$ScheduledTask.Settings.StartWhenAvailable}
    }
}
function Wait-LtWorkerTaskIdle([string]$TaskName) {
    # A disabled task can still have a running instance. Query the instances,
    # rather than treating the task's Disabled state as evidence of quiescence.
    $scheduler=New-Object -ComObject 'Schedule.Service'
    $scheduler.Connect()
    $registered=$scheduler.GetFolder('\').GetTask($TaskName)
    $deadline=[DateTime]::UtcNow.AddSeconds(60)
    while($registered.GetInstances(0).Count -gt 0 -and [DateTime]::UtcNow -lt $deadline){Start-Sleep -Milliseconds 250}
    if($registered.GetInstances(0).Count -gt 0){throw 'LiveWorkerDidNotBecomeIdle'}
}

if($Action -eq 'Plan'){
    $embeddedFallbackException=([bool]$AllowActiveEmbeddedFallback -and $ExpectedMachine -ceq 'OFFICEASSIST' -and $LegacyAutomationId -ceq 'officeassist-morning-email-summary-and-instruction-monitor')
    [ordered]@{schema_version=1;release=$release;action=$Action;machine=$ExpectedMachine;dispatcher_task_id=$DispatcherTaskId;task_name=$task;schedule='Every 60 seconds, 24/7';launcher='wscript.exe hidden window host';stage_changes_transport=$false;validation='One exact synthetic record before live promotion';active_embedded_fallback_exception=$embeddedFallbackException;exclusive_owner=$ownerPath;rollback='Remove only this worker and owner; preserve journals and central records; explicitly restore the prior dispatcher.'}|ConvertTo-Json -Depth 8
    return
}
if($env:COMPUTERNAME -cne $ExpectedMachine){throw 'InstallationMachineMismatch'}
if($ExpectedMachine -ieq 'OFFICEASSIST' -and $Action -notin @('UpgradeLive','RecoverUpgrade','RefreshManifests')){throw 'HoldProtectedUpgradeRequired'}
if($DispatcherTaskId -cnotmatch '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'){throw 'InvalidDispatcherTaskId'}

if($Action -eq 'RefreshManifests'){
    # Maintenance only. No changes to pins, enrollment, owner or task state.
    $s=Get-ScheduledTask -TaskName $task
    $expected=New-LtWorkerTaskAction $pkg $configPath 'Live'
    if($s.Settings.Enabled -or @($s.Actions).Count -ne 1 -or $s.Actions[0].Arguments -cne $expected.Arguments -or
        $s.Actions[0].Execute -ine $expected.Execute){throw 'DisabledLiveTaskRequired'}
    Wait-LtWorkerTaskIdle $task
    $lock=[IO.File]::Open((Join-Path $state 'worker.lock'),'OpenOrCreate','ReadWrite','None')
    try{
        $cfg=Read-LtJson $configPath
        $owner=Read-LtJson $ownerPath
        $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        if($cfg.expected_machine -cne $ExpectedMachine -or $cfg.expected_sid -cne $sid -or
            $cfg.dispatcher_task_id -cne $DispatcherTaskId -or $cfg.release -cne $release -or $cfg.state_directory -cne $state -or
            $owner.sid -cne $sid -or $owner.machine -cne $ExpectedMachine -or $owner.owner -cne $cfg.owner -or
            $owner.task_id -cne $DispatcherTaskId -or $owner.mode -cne 'Live' -or $owner.generation -cne $ExpectedOwnerGeneration -or
            $cfg.generation -cne $ExpectedOwnerGeneration -or !$ExpectedOwnerGeneration){throw 'RefreshOwnerMismatch'}
        Assert-LtManagerBundle $cfg $pkg
        Read-LtHolds $cfg $pkg|Out-Null
        Update-LtManifestSnapshot $configPath $ExpectedConfigSha256 $media $ReviewedSet
    }finally{$lock.Dispose()}
    return
}

if($Action -eq 'EnrollValidationDestination'){
    # Only the reviewed WESSTUDIO validation endpoints may be enrolled.
    if($ExpectedMachine -cne 'WESSTUDIO' -or $DispatcherTaskId -cne '01a06337-1b59-7dc2-9586-6660eb7b5da7' -or
        !(($DestinationProjectRoom -ceq 'Codex Environment' -and $DestinationTaskId -ceq '019f84d0-78d4-7013-8c07-42c01f961be1') -or
          ($DestinationProjectRoom -ceq 'Smart House' -and $DestinationTaskId -ceq '01a14585-ffe6-7850-8db1-efcdd58e7071') -or
          ($DestinationProjectRoom -ceq 'House Render' -and $DestinationTaskId -ceq '01a178f1-8292-7aa3-863d-f6de8a3c44f7') -or
          ($DestinationProjectRoom -ceq 'Medicare' -and $DestinationTaskId -ceq '01a198bd-6bd0-7013-bd02-2b26a715e552'))){
        throw 'EnrollmentEndpointNotAuthorized'
    }
    . (Join-Path $PSScriptRoot 'installer\Enrollment.ps1')
    $manifestName=if($DestinationProjectRoom -ceq 'Smart House'){'smart-house.json'}elseif($DestinationProjectRoom -ceq 'House Render'){'house-render.json'}elseif($DestinationProjectRoom -ceq 'Medicare'){'medicare.json'}else{'codex-environment.json'}
    $active=Read-LtJson $configPath
    if($active.manifest_set_sha256 -cne $ReviewedSet){throw 'RefreshReviewedSetFirst'}
    Read-LtPinnedManifests $active $pkg|Out-Null
    $manifestPath=Join-Path $active.manifest_directory $manifestName
    $expectedAction=New-LtWorkerTaskAction $pkg $configPath 'Live'
    $scheduleEvidence={
        $s=Get-ScheduledTask -TaskName $task -ErrorAction Stop
        $principalSid=try{([Security.Principal.NTAccount]$s.Principal.UserId).Translate([Security.Principal.SecurityIdentifier]).Value}catch{[string]$s.Principal.UserId}
        [pscustomobject]@{
            enabled=[bool]$s.Settings.Enabled
            principal_sid=$principalSid
            actions=@($s.Actions|ForEach-Object{[pscustomobject]@{execute=$_.Execute;arguments=$_.Arguments}})
            snapshot_hash=Get-LtSha256 (Export-ScheduledTask -TaskName $task)
        }
    }
    $readValidation={param($c,$id) & $c.manager_path -Action Get -QueuePath $c.queue_path -MessageId $id | ConvertFrom-Json}
    $reviewedCli=Get-LtReviewedCli -StoreOnly:($ExpectedMachine -ceq 'OFFICEASSIST')
    Invoke-LtValidationEnrollment -ConfigPath $configPath -StateDirectory $state -ManifestPath $manifestPath -OwnerPath $ownerPath `
        -Machine $ExpectedMachine -Sid ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value) -DispatcherTaskId $DispatcherTaskId `
        -ProjectRoom $DestinationProjectRoom -DestinationTaskId $DestinationTaskId `
        -ValidationMessageId $ValidationMessageId -ExpectedLiveConfigHash $ExpectedConfigSha256 -ExpectedOwnerGeneration $ExpectedOwnerGeneration `
        -ExpectedManifestHash $ExpectedManifestSha256 -ExpectedSyntheticPayloadHash $ExpectedValidationPayloadHash `
        -CurrentCliPath $reviewedCli.path -CurrentCliHash $reviewedCli.sha256 `
        -ExpectedActionExecute $expectedAction.Execute -ExpectedActionArguments $expectedAction.Arguments `
        -GetScheduleEvidence $scheduleEvidence -ReadValidationRecord $readValidation | ConvertTo-Json -Depth 8
    return
}

if($Action -eq 'RestorePrevious'){
    $scheduled=Get-ScheduledTask -TaskName $task -ErrorAction Stop
    $current=Read-LtJson $configPath
    $releases=Join-Path $env:LOCALAPPDATA 'BuyYourHome\PRMessaging\low-token\releases'
    Assert-LtUnder $PreviousConfigPath $releases
    if([IO.Path]::GetFullPath($PreviousConfigPath) -ceq [IO.Path]::GetFullPath($configPath)){throw 'PreviousPackageMustDiffer'}
    if([Security.Principal.WindowsIdentity]::GetCurrent().User.Value -cne $current.expected_sid){throw 'LiveSourceWindowsIdentityMismatch'}
    $owner=Read-LtJson $ownerPath
    if($owner.mode -cne 'Live' -or $owner.owner -cne $current.owner -or $owner.generation -cne $current.generation -or $owner.task_id -cne $DispatcherTaskId -or $current.expected_machine -cne $ExpectedMachine -or $owner.sid -cne $current.expected_sid){throw 'LiveSourceOwnerMismatch'}
    $previous=Get-LtVerifiedPreviousPackage $PreviousConfigPath $current
    # Reuse the signed normal-user review; rollback cannot resurrect a vanished CLI.
    $reviewedCli=Get-LtReviewedCli -StoreOnly:($ExpectedMachine -ceq 'OFFICEASSIST')
    if($ExpectedMachine -ceq 'OFFICEASSIST'){Assert-LtOfficeCliPin $previous}
    if($reviewedCli.path -cne $previous.cli_path -or $reviewedCli.sha256 -ine $previous.cli_sha256){throw 'PreviousCliReviewMismatch'}
    Disable-ScheduledTask -TaskName $task|Out-Null
    try{
        Wait-LtWorkerTaskIdle $task
        $previous=Get-LtVerifiedPreviousPackage $PreviousConfigPath $current
        $restoredAction=New-LtWorkerTaskAction (Split-Path -Parent $PreviousConfigPath) $PreviousConfigPath 'Live'
        Set-ScheduledTask -TaskName $task -Action $restoredAction|Out-Null
        Assert-LtDisabledAction $task $restoredAction
    }catch{
        Restore-LtDisabledAction $task $scheduled.Actions $_.Exception.Message
        throw
    }
    [pscustomobject]@{status='PreviousPackageRestored';task_enabled=$false;resume_requires_authorization=$true;config_path=$PreviousConfigPath;release=$previous.release;generation_preserved=$previous.generation;state_directory=$previous.state_directory}|ConvertTo-Json
    return
}
if($Action -in @('UpgradeLive','RecoverUpgrade')){
    # This transition is from the completed 0803bcf5 package only.
    $sourceRelease='0.4.14'
    $parent=Split-Path -Parent $root
    $oldRoot=Join-Path $parent $sourceRelease
    $oldPkg=Join-Path $oldRoot 'low-token'
    $oldConfigPath=Join-Path $oldPkg 'config.json'
    $oldIntent=Join-Path $parent '0.4.14.upgrading.json'
    $oldProof=Join-Path $oldRoot 'upgrade-verified.json'
    $intentPath=Join-Path $parent '0.4.15.upgrading.json'
    $completePath=Join-Path $root 'upgrade-verified.json'
    $recover=$Action -eq 'RecoverUpgrade'
    $oldAction=New-LtWorkerTaskAction $oldPkg $oldConfigPath 'Live'
    $taskAction=New-LtWorkerTaskAction $pkg $configPath 'Live'
    foreach($p in $parent,$oldRoot,$oldPkg,$oldConfigPath,$oldIntent,$oldProof,$state){Assert-TrustedPath $p}
    $guardPath=Join-Path $parent '0.4.15.upgrade.lock'
    if(Test-Path -LiteralPath $guardPath){Assert-TrustedPath $guardPath}
    $guard=[IO.File]::Open($guardPath,'OpenOrCreate','ReadWrite','None')
    try{
        $scheduled=Get-ScheduledTask -TaskName $task -ErrorAction Stop
        Assert-LtDisabledAction $task $scheduled.Actions
        $onOld=Test-LtActionMatch $scheduled.Actions $oldAction
        if(!$onOld -and (!$recover -or !(Test-LtActionMatch $scheduled.Actions $taskAction))){throw 'LiveSourceTaskActionMismatch'}
        if(Test-Path -LiteralPath $completePath){throw 'ReleaseAlreadyInstalled'}
        if(!$recover -and ((Test-Path -LiteralPath $root) -or (Test-Path -LiteralPath $intentPath))){throw 'UnexpectedUpgradeTarget'}
        if($recover){
            if(!(Test-Path -LiteralPath $intentPath -PathType Leaf)){throw 'UpgradeIntentMissing'}
            Assert-TrustedPath $intentPath
        }
        Wait-LtWorkerTaskIdle $task
        Assert-LtDisabledAction $task $scheduled.Actions
        $lockPath=Join-Path $state 'worker.lock'
        Assert-TrustedPath $lockPath
        $storeProof=$null
        $workerLock=[IO.File]::Open($lockPath,'Open','ReadWrite','None')
        try{
            $scheduledBefore=Get-LtTaskStructure $scheduled
            $proof=Read-LtJson $oldProof
            $prior=Read-LtJson $oldIntent
            $oldCfg=Read-LtJson $oldConfigPath
            $owner=Read-LtJson $ownerPath
            foreach($field in @('triggers','principal','settings')){
                if(($prior.$field|ConvertTo-Json -Depth 12 -Compress) -cne ($scheduledBefore[$field]|ConvertTo-Json -Depth 12 -Compress)){
                    throw 'LiveSourceTaskStructureMismatch'
                }
            }
            if($ExpectedConfigSha256 -notmatch '^[a-f0-9]{64}$' -or
               $proof.config_sha256 -ine $ExpectedConfigSha256 -or
               (Get-FileHash -LiteralPath $oldConfigPath).Hash -ine $ExpectedConfigSha256 -or
               (Get-FileHash -LiteralPath $oldIntent).Hash -cne $proof.intent_sha256 -or
               !$proof.verified_at -or $prior.task -cne $task -or $prior.set -cne $ReviewedSet -or
               $prior.owner_hash -cne (Get-FileHash -LiteralPath $ownerPath).Hash -or
               (Get-LtSha256 ($prior.files -join [char]10)) -cne 'cf180b5d8563ab46045ab34944344f33007899c7ac7d1fcd95b1e18a92601849'){
                throw 'SourceVerificationMismatch'
            }
            $priorFiles=@{}
            foreach($line in $prior.files){$key,$value=$line.Split(':');$priorFiles[$key]=$value}
            Assert-LtInstalledMedia $oldRoot $priorFiles
            if($oldCfg.expected_sid -cne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value){throw 'LiveSourceWindowsIdentityMismatch'}
            if($oldCfg.release -cne $sourceRelease -or $oldCfg.schema_version -ne 1 -or $oldCfg.expected_machine -cne $ExpectedMachine -or
                $oldCfg.dispatcher_task_id -cne $DispatcherTaskId -or $oldCfg.owner -cne ('low-token-'+$ExpectedMachine.ToLowerInvariant()) -or
                $oldCfg.generation -cne $ExpectedOwnerGeneration -or !$ExpectedOwnerGeneration -or
                $owner.mode -cne 'Live' -or $owner.machine -cne $ExpectedMachine -or $owner.sid -cne $oldCfg.expected_sid -or
                $owner.owner -cne $oldCfg.owner -or $owner.generation -cne $oldCfg.generation -or $owner.task_id -cne $DispatcherTaskId -or
                $oldCfg.max_tick_seconds -ne 180 -or $oldCfg.state_directory -cne $state -or $oldCfg.queue_path -cne $queue -or
                $oldCfg.manifest_set_sha256 -cne $ReviewedSet -or $oldCfg.adapter_kind -cne 'CodexQueue' -or
                $oldCfg.adapter_path -cne (Join-Path $oldPkg 'Invoke-CodexQueueAdapter.ps1') -or
                $oldCfg.adapter_sha256 -ine $priorFiles['low-token\Invoke-CodexQueueAdapter.ps1'] -or
                $oldCfg.manager_sha256 -ine $priorFiles['manager-bundle\Manage-ProjectRoomMessage.ps1'] -or
                (Get-LtPackageHash $oldPkg) -cne $oldCfg.package_sha256){throw 'LiveSourceConfigurationMismatch'}
            Assert-LtManagerBundle $oldCfg $oldPkg
            Read-LtPinnedManifests $oldCfg $oldPkg|Out-Null
            $office=$ExpectedMachine -ceq 'OFFICEASSIST'
            $storeChange=$InspectStoreUpdate -or $ApproveStoreUpdate -or $ExpectedOldCliSha256 -or $ReplacementSha256 -or $ApprovedCliVersion -or $ApprovedFileIdentity
            $transition=$null
            if($office -and ($ExpectedHoldSha256 -cne $oldCfg.hold_register_sha256 -or $prior.hold_register_sha256 -cne $ExpectedHoldSha256)){throw 'HoldPinMismatch'}
            if($storeChange){
                # Require the old CLI to be missing. Compare the protected source against
                # the external baseline, never against the current registration.
                if(!$office -or $DispatcherTaskId -cne '01a09d84-a309-7591-a790-e770fcb53dee' -or
                    [bool]$InspectStoreUpdate -eq [bool]$ApproveStoreUpdate -or ($InspectStoreUpdate -and $recover)){
                    throw 'StoreTransitionNotAuthorized'
                }
                $workerSid=[string]$scheduled.Principal.UserId
                if($workerSid -notmatch '^S-1-'){
                    $workerSid=([Security.Principal.NTAccount]$workerSid).Translate([Security.Principal.SecurityIdentifier]).Value
                }
                if($workerSid -cne $oldCfg.expected_sid){throw 'StoreWorkerSidMismatch'}
                $oldName='OpenAI.Codex_26.1209.5187.0_x64__2p2nqsd0c76g0'
                $newName='OpenAI.Codex_26.1212.2500.0_x64__2p2nqsd0c76g0'
                $apps='C:\Program Files\WindowsApps'
                $relative='app\resources\codex.exe'
                if($ExpectedOldCliSha256 -notmatch '^[a-f0-9]{64}$' -or $oldCfg.cli_sha256 -ine $ExpectedOldCliSha256 -or
                   $oldCfg.cli_trust_model -cne 'RegisteredSignedOpenAICodexPackage' -or $oldCfg.cli_package_full_name -cne $oldName -or
                   $oldCfg.cli_path -cne (Join-Path (Join-Path $apps $oldName) $relative)){throw 'StoreBaselineMismatch'}
                if($ReplacementSha256 -notmatch '^[a-f0-9]{64}$' -or $ReplacementSha256 -ieq $ExpectedOldCliSha256 -or
                    ($ApproveStoreUpdate -and (!$ApprovedFileIdentity -or !$ApprovedCliVersion))){throw 'StoreApprovalIncomplete'}
                $replacement=$oldCfg.PSObject.Copy()
                $replacement.cli_path=Join-Path (Join-Path $apps $newName) $relative
                $replacement.cli_package_full_name=$newName
                $replacement.cli_sha256=$ReplacementSha256.ToUpperInvariant()
                function Assert-OldCliAbsent {
                    # Access failures and all other errors must surface.
                    try{[IO.File]::GetAttributes($oldCfg.cli_path)|Out-Null}
                    catch [IO.FileNotFoundException]{return}
                    catch [IO.DirectoryNotFoundException]{return}
                    throw 'OldCliStillPresent'
                }
                Assert-OldCliAbsent
                function Assert-StoreRegistration {
                    Assert-OldCliAbsent
                    $reg=@(Get-AppxPackage -Name 'OpenAI.Codex' -ErrorAction Stop)
                    if($reg.Count -ne 1 -or [string]$reg[0].Version -cne '26.1212.2500.0' -or
                        $reg[0].PackageFullName -cne $newName -or [string]$reg[0].Status -cne 'Ok'){throw 'CliRegistrationChanged'}
                    Assert-LtCurrentCli $replacement $storeProof
                }
                # A deny-write/delete handle protects the exact signed file from
                # before the first hash until the installer exits, including recovery.
                $storeProof=Open-LtVerifiedCli $replacement
                Assert-StoreRegistration
                if($ApproveStoreUpdate -and $storeProof.identity -cne $ApprovedFileIdentity){throw 'StoreApprovalIdentityMismatch'}
                $storeProof.file.Position=0
                $checked=Get-LtReviewedCli -StoreOnly -HeldFile $storeProof.file
                Assert-StoreRegistration
                if($checked.path -cne $replacement.cli_path -or $checked.package_full_name -cne $newName -or
                    $checked.sha256 -ine $replacement.cli_sha256 -or $checked.trust_model -cne $replacement.cli_trust_model -or
                    $checked.version_output -cnotmatch '^codex-cli [0-9A-Za-z][0-9A-Za-z.+-]*$' -or
                    ($ApproveStoreUpdate -and $checked.version_output -cne $ApprovedCliVersion)){throw 'StoreApprovalMismatch'}
                $transition=[ordered]@{sid=$workerSid;source_package=$oldName;source_sha256=$ExpectedOldCliSha256.ToUpperInvariant()
                    package=$newName;path=$replacement.cli_path;sha256=$replacement.cli_sha256;version=$checked.version_output;identity=$storeProof.identity}
            }else{
                # Avoid invoking --version on a replacement via the normal path.
                if($office){Assert-LtOfficeCliPin $oldCfg}
                $reviewedCli=Get-LtReviewedCli -StoreOnly:$office
                if($reviewedCli.path -cne $oldCfg.cli_path -or $reviewedCli.sha256 -ine $oldCfg.cli_sha256){throw 'CliReleaseMismatch'}
            }

            function Get-PreservedEvidence {
                $rows=@(Read-LtHolds $oldCfg $oldPkg)
                $items=[Collections.Generic.List[string]]::new()
                $items.Add($ownerPath)
                $items.Add($oldIntent)
                foreach($dir in $oldRoot,$state){
                    foreach($file in Get-ChildItem -LiteralPath $dir -Recurse -Force -File -ErrorAction Stop){
                        if($file.FullName -ieq $lockPath){continue}
                        Assert-TrustedPath $file.FullName
                        $items.Add($file.FullName)
                    }
                }
                if($office){
                    if($rows.Count -ne 2){throw 'BothHoldsRequired'}
                    $records=foreach($row in $rows){
                        $path=Join-Path $queue ('records\'+$row.message_id+'.json')
                        $items.Add($path)
                        Read-LtJson $path
                    }
                    Assert-LtHoldEvidence $oldCfg $rows (Read-LtJson (Join-Path $state 'journal.json')) $records
                }
                $lines=foreach($item in ($items|Sort-Object)){$item+':'+(Get-FileHash -LiteralPath $item -ErrorAction Stop).Hash}
                Get-LtSha256 ($lines -join [char]10)
            }
            $intent=[ordered]@{
                source=$oldConfigPath;source_hash=$proof.config_sha256;owner_hash=$prior.owner_hash
                hold_register_sha256=$ExpectedHoldSha256;set=$ReviewedSet;preserved=(Get-PreservedEvidence)
                files=@($ReviewedFiles.Keys|Sort-Object|ForEach-Object {$_+':'+$ReviewedFiles[$_]})
                task=$task;triggers=$scheduledBefore.triggers;settings=$scheduledBefore.settings;principal=$scheduledBefore.principal
            }
            if($transition){
                Assert-StoreRegistration
                if($InspectStoreUpdate){
                    Assert-LtDisabledAction $task $oldAction
                    [pscustomobject]@{status='InspectedOnly';approved=$false;proposal=$transition;preserved_sha256=$intent.preserved}|ConvertTo-Json -Depth 5
                    return
                }
                $intent['store_transition']=$transition
            }
            if($recover){
                if(!(Test-Path -LiteralPath $intentPath -PathType Leaf) -or
                    ((Read-LtJson $intentPath)|ConvertTo-Json -Depth 15 -Compress) -cne ($intent|ConvertTo-Json -Depth 15 -Compress)){throw 'UpgradeRecoveryIdentityMismatch'}
            }else{Write-LtJson $intentPath $intent}
            $intentHash=(Get-FileHash -LiteralPath $intentPath).Hash
            # Build privately. Publish only a complete tree with a same-volume, no-replace rename.
            # A crash during copy leaves the private tree untouched and unreferenced.
            function New-TargetConfig($directory){
                $cfg=$oldCfg.PSObject.Copy()
                $cfg.release=$release
                if($transition){
                    $cfg.cli_path=$transition.path
                    $cfg.cli_package_full_name=$transition.package
                    $cfg.cli_sha256=$transition.sha256
                }
                $cfg.manager_path=Join-Path $root 'manager-bundle\Manage-ProjectRoomMessage.ps1'
                $cfg.manager_bundle_sha256=Get-LtManagerBundleHash (Join-Path $directory 'manager-bundle')
                $cfg.manager_sha256=$ReviewedFiles['manager-bundle\Manage-ProjectRoomMessage.ps1']
                $cfg.adapter_path=Join-Path $pkg 'Invoke-CodexQueueAdapter.ps1'
                $cfg.adapter_sha256=$ReviewedFiles['low-token\Invoke-CodexQueueAdapter.ps1']
                $cfg.manifest_directory=Join-Path $root ('manifests\'+$ReviewedSet)
                $cfg.package_sha256=Get-LtPackageHash (Join-Path $directory 'low-token')
                if($cfg.state_directory -cne $state){throw 'StateDirectoryMismatch'}
                $cfg
            }
            if(!(Test-Path -LiteralPath $root)){
                if(!$onOld){throw 'SwitchedTargetMissing'}
                $stage=Join-Path $parent ('s'+[guid]::NewGuid().ToString('N').Substring(0,12))
                New-Item -ItemType Directory -Path $stage -ErrorAction Stop|Out-Null
                Assert-TrustedPath $stage
                $stagePkg=Join-Path $stage 'low-token'
                New-Item -ItemType Directory -Path $stagePkg -ErrorAction Stop|Out-Null
                foreach($f in $files){Copy-Item -LiteralPath (Join-Path $PSScriptRoot $f) -Destination $stagePkg}
                Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\Message-Integrity.ps1') -Destination $stage
                Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'installer\CliReview.ps1') -Destination $stagePkg
                Install-LtManagerBundle (Split-Path $PSScriptRoot -Parent) $stage|Out-Null
                Assert-LtInstalledMedia $stage $ReviewedFiles
                if($office){[IO.File]::Copy((Join-Path $oldPkg 'holds.json'),(Join-Path $stagePkg 'holds.json'),$false)}
                Install-LtManifestSnapshot ($oldCfg.PSObject.Copy()) $stagePkg $oldCfg.manifest_directory $ReviewedSet
                Write-LtJson (Join-Path $stagePkg 'config.json') (New-TargetConfig $stage)
                Write-LtJson (Join-Path $stage 'prepared.json') @{intent_sha256=$intentHash;config_sha256=(Get-FileHash (Join-Path $stagePkg 'config.json')).Hash}
                if($transition){Assert-StoreRegistration}
                [IO.Directory]::Move($stage,$root)
            }
            function Assert-ReadyTarget($expectedAction){
                Assert-TrustedPath $root
                $prepared=Join-Path $root 'prepared.json'
                foreach($p in $prepared,$configPath){Assert-TrustedPath $p}
                $expectedFiles=@($ReviewedFiles.Keys)+@('prepared.json','low-token\config.json')
                if($office){$expectedFiles+='low-token\holds.json'}
                foreach($manifest in Get-ChildItem -LiteralPath $oldCfg.manifest_directory -Force -File){
                    $expectedFiles+=('manifests\'+$ReviewedSet+'\'+$manifest.Name)
                }
                foreach($item in Get-ChildItem -LiteralPath $root -Force -Recurse -ErrorAction Stop){
                    Assert-TrustedPath $item.FullName
                    if(!$item.PSIsContainer -and $item.FullName.Substring($root.Length+1) -cnotin $expectedFiles){throw 'UnexpectedTargetFile'}
                }
                $ticket=Read-LtJson $prepared
                if($ticket.intent_sha256 -cne $intentHash -or (Get-FileHash $intentPath).Hash -cne $intentHash -or
                    $ticket.config_sha256 -cne (Get-FileHash $configPath).Hash){throw 'TargetIdentityMismatch'}
                Assert-LtInstalledMedia $root $ReviewedFiles
                $cfg=Read-LtJson $configPath
                if(($cfg|ConvertTo-Json -Depth 30 -Compress) -cne ((New-TargetConfig $root)|ConvertTo-Json -Depth 30 -Compress)){throw 'TargetConfigurationMismatch'}
                Assert-LtManagerBundle $cfg $pkg
                Read-LtPinnedManifests $cfg $pkg|Out-Null
                if($office){
                    Assert-TrustedPath (Join-Path $pkg 'holds.json')
                    Assert-LtOfficeCliPin $cfg
                    if(@(Read-LtHolds $cfg $pkg).Count -ne 2){throw 'BothHoldsRequired'}
                }
                if((Get-PreservedEvidence) -cne $intent.preserved){throw 'UpgradeInputsChanged'}
                $actual=Get-LtTaskStructure (Get-ScheduledTask -TaskName $task -ErrorAction Stop)
                foreach($field in @('triggers','principal','settings')){
                    if(($actual[$field]|ConvertTo-Json -Depth 12 -Compress) -cne ($scheduledBefore[$field]|ConvertTo-Json -Depth 12 -Compress)){throw 'LiveTaskStructureChanged'}
                }
                Assert-LtDisabledAction $task $expectedAction
            }
            try{
                if($onOld){
                    Assert-ReadyTarget $oldAction
                    if($transition){Assert-StoreRegistration}
                    Set-ScheduledTask -TaskName $task -Action $taskAction -ErrorAction Stop|Out-Null
                }
                Assert-LtDisabledAction $task $taskAction
                Assert-ReadyTarget $taskAction
                $verifiedHash=(Get-FileHash $configPath).Hash
                if((Read-LtJson (Join-Path $root 'prepared.json')).config_sha256 -cne $verifiedHash){throw 'TargetConfigChanged'}
                if($transition){Assert-StoreRegistration}
                Write-LtJson $completePath @{config_sha256=$verifiedHash;intent_sha256=$intentHash;verified_at=[DateTime]::UtcNow.ToString('o')}
            }catch{
                $cause=$_.Exception.Message
                if(!(Test-LtActionMatch (Get-ScheduledTask -TaskName $task -ErrorAction Stop).Actions $oldAction)){
                    Restore-LtDisabledAction $task $oldAction $cause
                }
                Assert-LtDisabledAction $task $oldAction
                throw
            }
            [pscustomobject]@{release=$release;status='LiveUpgraded';task=$task;task_enabled=$false;resume_requires_authorization=$true;config_path=$configPath;owner=$owner.owner;generation_preserved=$owner.generation;state_directory=$state;journal_preserved=$true;preserved_sha256=$intent.preserved;task_structure_preserved=$true}|ConvertTo-Json
        }finally{
            try{if($storeProof){$storeProof.file.Dispose()}}finally{$workerLock.Dispose()}
        }
    }finally{$guard.Dispose()}
    return
}

if($Action -eq 'Rollback'){
    if(Test-Path -LiteralPath $configPath){
        . (Join-Path $pkg 'Common.ps1')
        $rollbackCfg=Read-LtJson $configPath
        $journalPath=Join-Path $rollbackCfg.state_directory 'journal.json'
        if(Test-Path -LiteralPath $journalPath){
            $journal=Read-LtJson $journalPath
            if(@($journal.entries|Where-Object phase -ne 'closed').Count){throw 'RollbackBlockedByOutstandingJournal'}
        }
        $owned=@((& $rollbackCfg.manager_path -Action List -QueuePath $queue|Out-String)|ConvertFrom-Json|Where-Object {@($_.attempts|Where-Object {$_.transport_owner -ceq $rollbackCfg.owner -and $_.outcome -eq 'Pending'}).Count})
        if($owned.Count){throw 'RollbackBlockedByOutstandingCentralAttempt'}
    }
    Disable-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue|Out-Null
    Unregister-ScheduledTask -TaskName $task -Confirm:$false -ErrorAction SilentlyContinue
    if(Test-Path -LiteralPath $ownerPath){
        $owner=Get-Content -Raw -LiteralPath $ownerPath|ConvertFrom-Json
        if($owner.owner -cne ('low-token-'+$ExpectedMachine.ToLowerInvariant()) -or $owner.task_id -cne $DispatcherTaskId){throw 'ForeignTransportOwnerRefused'}
        Remove-Item -LiteralPath $ownerPath -Force
    }
    [pscustomobject]@{release=$release;status='RolledBack';task=$task;owner_removed=!(Test-Path -LiteralPath $ownerPath);state_preserved=$true}|ConvertTo-Json
    return
}

if($Action -eq 'Stage'){
    $clientPath=Join-Path $env:LOCALAPPDATA 'BuyYourHome\PRMessaging\client.json'
    if(!(Test-Path -LiteralPath $clientPath)){throw 'ClientRegistrationMissing'}
    $client=Get-Content -Raw -LiteralPath $clientPath|ConvertFrom-Json
    if($client.machine -cne $ExpectedMachine){throw 'ClientMachineMismatch'}
    $manifestDirectory=$media
    $manifests=@(Get-LtManifestSnapshot $media $ReviewedSet)
    $destinations=@()
    foreach($reg in @($client.registrations)){
        if($reg.task_id -ceq $DispatcherTaskId){continue}
        $matches=@($manifests|Where-Object {Test-LtStageManifest $_ $reg $ExpectedMachine})
        if($matches.Count -eq 1){$destinations+=@{project_room=$reg.project_room;task_id=$reg.task_id;machine=$ExpectedMachine}}
    }
    if(!$destinations.Count){throw 'NoDispatchableLocalDestinations'}
    $reviewedCli=Get-LtReviewedCli -StoreOnly:($ExpectedMachine -ceq 'OFFICEASSIST')
    $cli=$reviewedCli.path
    New-Item -ItemType Directory -Path $pkg,$state -Force|Out-Null
    foreach($f in $files){Copy-Item -LiteralPath (Join-Path $PSScriptRoot $f) -Destination (Join-Path $pkg $f) -Force}
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\Message-Integrity.ps1') -Destination (Join-Path $root 'Message-Integrity.ps1') -Force
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'installer\CliReview.ps1') -Destination (Join-Path $pkg 'CliReview.ps1') -Force
    $managerBundle=Install-LtManagerBundle (Split-Path $PSScriptRoot -Parent) $root
    Assert-LtInstalledMedia $root $ReviewedFiles
    $cfg=[ordered]@{schema_version=1;release=$release;expected_machine=$ExpectedMachine;expected_sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value;owner=('low-token-'+$ExpectedMachine.ToLowerInvariant());generation=$release;dispatcher_task_id=$DispatcherTaskId;queue_path=$queue;manager_path=$managerBundle.path;manager_sha256=$null;client_path=$clientPath;manifest_directory=$manifestDirectory;state_directory=$state;powershell_path=$ps;max_tick_seconds=180;queued_receipt_warning_seconds=600;adapter_kind='CodexQueue';adapter_path=(Join-Path $pkg 'Invoke-CodexQueueAdapter.ps1');adapter_sha256=(Get-FileHash (Join-Path $pkg 'Invoke-CodexQueueAdapter.ps1')).Hash;cli_path=$cli;cli_sha256=$reviewedCli.sha256;destinations=@($destinations|Sort-Object project_room,task_id)}
    Install-LtManifestSnapshot $cfg $pkg $media $ReviewedSet
    $cfg.manager_path=$managerBundle.path
    $cfg.cli_trust_model=$reviewedCli.trust_model
    $cfg.cli_package_full_name=$reviewedCli.package_full_name
    $cfg.manager_sha256=(Get-FileHash -LiteralPath $cfg.manager_path).Hash
    $cfg.manager_bundle_sha256=$managerBundle.sha256
    $cfg.package_sha256=Get-LtPackageHash $pkg
    Write-LtJson $configPath $cfg
    $taskAction=New-LtWorkerTaskAction $pkg $configPath 'Paused'
    $trigger=New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Seconds 60) -RepetitionDuration (New-TimeSpan -Days 3650)
    $principal=New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited
    $settings=New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Seconds 55) -MultipleInstances IgnoreNew -StartWhenAvailable
    Register-ScheduledTask -TaskName $task -Action $taskAction -Trigger $trigger -Principal $principal -Settings $settings -Description '24/7 deterministic Project Room transport worker.' -Force|Out-Null
    Disable-ScheduledTask -TaskName $task|Out-Null
    [pscustomobject]@{release=$release;status='Staged';task=$task;task_enabled=$false;destinations=$cfg.destinations;config_path=$configPath;owner_written=$false}|ConvertTo-Json -Depth 8
    return
}

if(!(Test-Path -LiteralPath $configPath)){throw 'StagedConfigMissing'}
. (Join-Path $pkg 'Common.ps1')
$cfg=Read-LtJson $configPath
if($cfg.manifest_set_sha256 -cne $ReviewedSet){throw 'RefreshReviewedSetFirst'}
Read-LtPinnedManifests $cfg $pkg|Out-Null
Assert-LtManagerBundle $cfg $pkg
if($cfg.release -cne $release -or $cfg.expected_machine -cne $ExpectedMachine -or $cfg.dispatcher_task_id -cne $DispatcherTaskId){throw 'StagedConfigMismatch'}
if((Get-LtPackageHash $pkg) -cne $cfg.package_sha256){throw 'StagedPackageMismatch'}

if($Action -eq 'StartValidation'){
    Assert-LtId $ValidationMessageId
    $record=& $cfg.manager_path -Action Get -QueuePath $queue -MessageId $ValidationMessageId|ConvertFrom-Json
    $synthetic=$record.payload.synthetic_test -is [bool] -and $record.payload.synthetic_test -eq $true -and $record.authorization.business_action_authorized -ne $true -and $record.payload.business_action_performed -ne $true
    $pinned=@($cfg.destinations|Where-Object {$_.project_room -ceq $record.destination.project_room -and $_.task_id -ceq $record.destination.task_id -and $_.machine -ceq $ExpectedMachine})
    if(!$synthetic -or $pinned.Count -ne 1 -or $record.destination.machine -cne $ExpectedMachine -or $record.state -cne 'Queued' -or [int]$record.attempt_count -ne 0 -or [int]$record.max_attempts -ne 1){throw 'ValidationRecordNotSafe'}
    if(-not [string]::IsNullOrWhiteSpace($LegacyAutomationId)){
        $legacyAutomation=Join-Path $env:USERPROFILE ('.codex\automations\'+$LegacyAutomationId+'\automation.toml')
        $legacyActive=(Test-Path -LiteralPath $legacyAutomation) -and (Get-Content -Raw -LiteralPath $legacyAutomation) -notmatch '(?m)^status\s*=\s*"PAUSED"\s*$'
        if($legacyActive -and !(Test-LtActiveEmbeddedFallbackException $ExpectedMachine $LegacyAutomationId ([bool]$AllowActiveEmbeddedFallback))){throw 'LegacyHeartbeatMustBePaused'}
    }
    $cfg|Add-Member validation_message_id $ValidationMessageId -Force
    Write-LtJson $configPath $cfg
    Disable-ScheduledTask -TaskName $legacyTask -ErrorAction SilentlyContinue|Out-Null
    New-Item -ItemType Directory -Path (Split-Path -Parent $ownerPath) -Force|Out-Null
    Write-LtJson $ownerPath @{schema_version=1;owner=$cfg.owner;generation=$cfg.generation;mode='Validation';machine=$ExpectedMachine;sid=$cfg.expected_sid;task_id=$DispatcherTaskId;validation_message_id=$ValidationMessageId;created_at_utc=[DateTime]::UtcNow.ToString('o')}
    $taskAction=New-LtWorkerTaskAction $pkg $configPath 'Validation' $ValidationMessageId
    Set-ScheduledTask -TaskName $task -Action $taskAction|Out-Null
    Enable-ScheduledTask -TaskName $task|Out-Null
    [pscustomobject]@{release=$release;status='ValidationActive';message_id=$ValidationMessageId;task=$task;legacy_assisted_disabled=$true;active_embedded_fallback_guarded=[bool]$legacyActive;production_enabled=$false}|ConvertTo-Json
    return
}

if($Action -eq 'PromoteLive'){
    if([string]::IsNullOrWhiteSpace([string]$cfg.validation_message_id)){throw 'ValidationIdentityMissing'}
    $record=& $cfg.manager_path -Action Get -QueuePath $queue -MessageId $cfg.validation_message_id|ConvertFrom-Json
    if(!(Test-LtCompleted $record) -or [int]$record.attempt_count -ne 1){throw 'ValidationLifecycleIncomplete'}
    $currentManifests=@(Read-LtPinnedManifests $cfg $pkg)
    foreach($destination in @($cfg.destinations)){
        $match=@($currentManifests|Where-Object {$_.project_room -ceq $destination.project_room -and $_.task_id -ceq $destination.task_id -and $_.execution_machine -ceq $ExpectedMachine -and $_.dispatchable -eq $true -and $_.messaging_readiness.status -ceq 'ready'})
        if($match.Count -ne 1){throw ('DestinationNotReadyForLive: '+$destination.project_room)}
    }
    Write-LtJson $ownerPath @{schema_version=1;owner=$cfg.owner;generation=$cfg.generation;mode='Live';machine=$ExpectedMachine;sid=$cfg.expected_sid;task_id=$DispatcherTaskId;validation_message_id=$cfg.validation_message_id;promoted_at_utc=[DateTime]::UtcNow.ToString('o')}
    $taskAction=New-LtWorkerTaskAction $pkg $configPath 'Live'
    Set-ScheduledTask -TaskName $task -Action $taskAction|Out-Null
    Enable-ScheduledTask -TaskName $task|Out-Null
    [pscustomobject]@{release=$release;status='Live';task=$task;schedule='Every 60 seconds, 24/7';destinations=$cfg.destinations;legacy_assisted_disabled=$true}|ConvertTo-Json -Depth 8
    return
}
