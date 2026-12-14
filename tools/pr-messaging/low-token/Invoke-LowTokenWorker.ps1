[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$ConfigPath,
    [ValidateSet('Shadow','Validation','Canary','Live','Drain','Paused')][string]$Mode='Shadow',
    [string]$MessageId,
    [ValidateSet('None','AfterPlan','AfterClaim','BeforeAdapter','AfterAdapter')][string]$FailurePoint='None',
    [ValidateSet('None','AfterPlan','AfterClaim','BeforeAdapter','AfterAdapter')][string]$CrashTestPauseAt='None'
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Common.ps1"
. "$PSScriptRoot\Process.ps1"
. "$PSScriptRoot\Canary.Guards.ps1"
$started=[DateTime]::UtcNow; $watch=[Diagnostics.Stopwatch]::StartNew()
$lock=$null; $cfg=$null; $journal=$null
$script:centralRecordChanged=$false
$health=[ordered]@{schema_version=1;release=$null;mode=$Mode;machine=$env:COMPUTERNAME;sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value;started_at_utc=$started.ToString('o');status='Starting';queue_reachable=$false;claims=0;submissions=0;model_requests=0;journal_closed_skipped=0;reconciled=@();attention=@();candidates=@();claim_attempts=0;failure_before_claim=$null;failure_phase=$null;next_tick_at_utc=$started.AddSeconds(60).ToString('o')}
$script:PrHashMetrics=@{calls=0;calculations=0;cache_hits=0;elapsed_ms=0.0}
$health.diagnostics=[ordered]@{version=1;pid=$PID;priority=[string]([Diagnostics.Process]::GetCurrentProcess().PriorityClass);phases=@();manager_calls=@();before_conditional_claim=@();hash_checks=$script:PrHashMetrics}
$script:phase='preflight';$script:phaseStart=0L;$script:phaseHashStart=0
function Set-LtPhase([string]$Name) {
    $health.diagnostics.phases+=@{name=$script:phase;elapsed_ms=($watch.ElapsedMilliseconds-$script:phaseStart);hash_checks=($script:PrHashMetrics.calls-$script:phaseHashStart)}
    $script:phase=$Name;$script:phaseStart=$watch.ElapsedMilliseconds;$script:phaseHashStart=$script:PrHashMetrics.calls
    $health.diagnostics.current_phase=$Name
}
function Save-LtCheckpoint {
    if($lock){
        $health.diagnostics.checkpoint_at_utc=[DateTime]::UtcNow.ToString('o')
        $health.diagnostics.checkpoint_elapsed_ms=$watch.ElapsedMilliseconds
        try{Write-LtJson (Join-Path $cfg.state_directory 'health.json') $health}catch{}
    }
}
function Save-Journal {
    $script:journal | Add-Member updated_at_utc ([DateTime]::UtcNow.ToString('o')) -Force
    Write-LtJson (Join-Path $cfg.state_directory 'journal.json') $script:journal
}
function Invoke-CrashTestPause([string]$Point) {
    if($CrashTestPauseAt -ne $Point){return}
    # A fixture-only rendezvous lets the harness terminate THIS test worker process.
    Assert-LtFixture $cfg.fixture_root @($cfg.state_directory)
    Write-LtJson (Join-Path $cfg.state_directory 'crash-ready.json') @{pid=$PID;point=$Point}
    Start-Sleep -Seconds 30
    throw 'CrashTestWasNotTerminated'
}
function New-JournalEntry($Record,[string]$AttemptId,[string]$Phase) {
    [pscustomobject]@{message_id=$Record.message_id;dispatch_id=$Record.dispatch_id;destination_task_id=$Record.destination.task_id;payload_hash=$Record.payload_hash;attempt_id=$AttemptId;phase=$Phase;outcome=$null;created_at_utc=[DateTime]::UtcNow.ToString('o');submission_started_at_utc=$null;submission_completed_at_utc=$null;adapter_release=$cfg.release;adapter_sha256=$cfg.adapter_sha256;worker_config_sha256=$health.config_sha256;submission_evidence=$null}
}
function Invoke-Manager([string]$Action,[hashtable]$Extra=@{}) {
    $left=[Math]::Floor($cfg.max_tick_seconds-$watch.Elapsed.TotalSeconds)
    if ($left -le 0) { throw 'TickBudgetExhausted' }
    $argv=@('-NoProfile','-ExecutionPolicy','Bypass','-File',(Join-Path $PSScriptRoot 'Invoke-ManagerCommand.ps1'),'-ManagerPath',$cfg.manager_path,'-ExpectedManagerHash',$cfg.manager_sha256,'-Action',$Action,'-QueuePath',$cfg.queue_path)
    if($cfg.release -ceq '0.4.15'){
        Assert-LtManagerBundle $cfg $PSScriptRoot
        $argv+=@('-ExpectedManagerBundleHash',$cfg.manager_bundle_sha256)
    }
    if ($Mode -in @('Validation','Drain','Live')) {
        $managerMode=if($Mode -ceq 'Live'){'Live'}else{'Validation'}
        $argv+=@('-TransportOwner',$cfg.owner,'-Generation',$cfg.generation,'-Mode',$managerMode,'-ClientConfigPath',$cfg.client_path,'-ManifestDirectory',$cfg.manifest_directory,'-ActorTaskId',$cfg.dispatcher_task_id,'-ActorProjectRoom','PR Messaging Dispatcher')
        if($cfg.release -cne '0.4.15'){$argv+=@('-FixtureRoot',$cfg.fixture_root)}
    }
    if($Mode -ceq 'Canary' -and $Action -ne 'List'){
        $argv+=@('-TransportOwner',$cfg.owner,'-Generation',$cfg.generation,'-Mode','Canary','-ClientConfigPath',$cfg.client_path,'-ManifestDirectory',$cfg.manifest_directory,'-ActorTaskId',$cfg.dispatcher_task_id,'-ActorProjectRoom','PR Messaging Dispatcher')
    }
    if($Action -in @('ConditionalClaim','ReconcileAttempt')){
        $argv+=@('-WorkerConfigPath',$ConfigPath,'-ExpectedWorkerConfigHash',$health.config_sha256)
    }
    foreach($k in $Extra.Keys){$argv+=@("-$k",[string]$Extra[$k])}
    $managerBound=if($cfg.release -in @('0.4.5','0.4.6','0.4.7','0.4.8','0.4.9','0.4.10','0.4.11','0.4.12','0.4.13','0.4.15')){if($Action -ceq 'List'){60}else{120}}else{if($Action -ceq 'List'){25}else{15}}
    $callWatch=[Diagnostics.Stopwatch]::StartNew()
    $invocation=@{}
    if($Action -eq 'ConditionalClaim' -and $claimNonce){$invocation.ClaimNonce=$claimNonce}
    try{$p=Invoke-LtProcess $cfg.powershell_path $argv ([Math]::Min($managerBound,$left)) @invocation}
    finally{$health.diagnostics.manager_calls+=@{action=$Action;elapsed_ms=$callWatch.ElapsedMilliseconds;started_elapsed_ms=($watch.ElapsedMilliseconds-$callWatch.ElapsedMilliseconds)}}
    if($p.timed_out){throw 'ManagerTimeoutUncertain'}
    if($p.exit_code -ne 0){throw ('ManagerFailed: '+$p.stderr)}
    $parsed=$p.stdout | ConvertFrom-Json
    foreach($item in $parsed){$item}
}
function Recover-Entry($Entry,$Record) {
    if (!$Record) { throw 'JournalRecordMissing' }
    if ($Record.message_id -cne $Entry.message_id -or $Record.dispatch_id -cne $Entry.dispatch_id -or
        $Record.payload_hash -cne $Entry.payload_hash -or !(Get-PrMessageHashEvidence $Record).valid -or
        $Record.destination.task_id -cne $Entry.destination_task_id -or $Record.destination.machine -cne $cfg.expected_machine) { throw 'JournalHashOrDestinationMismatch' }
    $early=$Entry.phase -in @('planned','claimed')
    if($early){
        if($Record.authoritative -ne $true -or @($Record.attempts).Count -ne $Record.attempt_count){throw 'RecoveryRecordConflict'}
        $conflict=Get-LtSubmissionConflict $cfg.state_directory $Entry
        if($holds.Count -and $conflict -ceq 'SubmissionResultInconclusive'){
            # An older result is never proof of non-submission. Retain this
            # exact entry and its destination veto without stalling other rooms.
            $health.attention+=@{message_id=$Entry.message_id;attempt_id=$Entry.attempt_id;reason=$conflict}
            return
        }
        if($conflict){throw $conflict}
    }
    $a=@($Record.attempts | Where-Object attempt_id -CEQ $Entry.attempt_id)
    if (!$a.Count) {
        if ($Entry.phase -ne 'planned' -and $Entry.outcome -ne 'NotClaimed') { throw 'JournalAttemptMissing' }
        $Entry.phase='closed'; $Entry.outcome='NotClaimed'; Save-Journal; return
    }
    if ($a.Count -ne 1) { throw 'JournalAttemptMismatch' }
    if ($a[0].transport_owner -cne $cfg.owner -or $a[0].transport_generation -cne $cfg.generation) { throw 'JournalAttemptOwnerMismatch' }
    if(Test-PrAdministrativeClosure $Record){
        $Entry.phase='closed';$Entry.outcome=$Record.administrative_closure.disposition;Save-Journal
        $health.reconciled+=@{message_id=$Entry.message_id;outcome=$Entry.outcome;phase='closed'}
        return
    }
    $outcome=$null; $detail=$null
    if (Test-LtReceipt $Record) {
        if ($a[0].outcome -ne 'Delivered') {
            $answer=Invoke-Manager 'ReconcileAttempt' @{MessageId=$Entry.message_id;ExpectedHash=$Entry.payload_hash;AttemptId=$Entry.attempt_id;AttemptOutcome='DeliveryAmbiguous';Detail='Exact authoritative acceptance proves delivery and releases only the notification hold; business work remains independently nonterminal.'}
            $script:centralRecordChanged=$true
            $Record=$answer.record
        }
        $Entry.outcome='Delivered'
        $Entry.phase='closed'
        Save-Journal
        $health.reconciled+=@{message_id=$Entry.message_id;outcome='Delivered';phase='closed';notification_hold_released=$true;business_completion_claimed=$false};return
    }
    elseif ($Record.receipt -or $Record.result) { throw 'RecipientStateRequiresReview' }
    elseif ($a[0].outcome -ne 'Pending') {
        $Entry.phase=if($a[0].outcome -eq 'NotDelivered'){'closed'}else{'unresolved'}
        $Entry.outcome=$a[0].outcome; Save-Journal
        if($Entry.phase -eq 'unresolved'){$health.attention+=@{message_id=$Entry.message_id;reason='SubmissionUnresolved'}}
        return
    }
    elseif ($early) {
        if($Record.state -cne 'Delivery Attempted' -or $Record.attempts[-1].attempt_id -cne $Entry.attempt_id -or
            $a[0].completed_at_utc -or @($Record.attempts | Where-Object {$_.attempt_id -cne $Entry.attempt_id -and $_.outcome -ne 'NotDelivered'}).Count){
            throw 'RecoveryRecordConflict'
        }
        $outcome='NotDelivered'; $detail='Pre-submission journal, absent exact marker and matching pending attempt.'
    }
    elseif ($Entry.submission_evidence.queue_acknowledged -eq $true) {
        $age=([DateTime]::UtcNow-[DateTime]::Parse($a[0].started_at_utc).ToUniversalTime()).TotalSeconds
        $reason=if($age -ge $cfg.queued_receipt_warning_seconds){'QueuedReceiptOverdue'}else{'QueuedAwaitingReceipt'}
        $health.attention+=@{message_id=$Entry.message_id;reason=$reason;age_seconds=[int]$age};return
    }
    else { $outcome='DeliveryAmbiguous'; $detail='Submission may have happened without a durable verified queue acknowledgment. Hold destination; never resubmit.' }
    $request=@{MessageId=$Entry.message_id;ExpectedHash=$Entry.payload_hash;AttemptId=$Entry.attempt_id;AttemptOutcome=$outcome;Detail=$detail}
    $request.ExpectedVersion=Get-LtVersion $Record
    $answer=Invoke-Manager 'ReconcileAttempt' $request
    $script:centralRecordChanged=$true
    $Entry.phase=if($answer.outcome -eq 'NotDelivered'){'closed'}else{'unresolved'}; $Entry.outcome=$answer.outcome; Save-Journal
    $health.reconciled+=@{message_id=$Entry.message_id;outcome=$answer.outcome}
}
try {
    $configBefore=(Get-FileHash -LiteralPath $ConfigPath).Hash
    $cfg=Read-LtJson $ConfigPath
    if ($cfg.schema_version -ne 1 -or $cfg.release -notin @('0.2.0','0.4.0','0.4.1','0.4.2','0.4.3','0.4.4','0.4.5','0.4.6','0.4.7','0.4.8','0.4.9','0.4.10','0.4.11','0.4.12','0.4.13','0.4.15')) { throw 'UnsupportedConfigRelease' }
    $health.release=$cfg.release
    if($cfg.release -ceq '0.4.15'){
        Assert-LtManagerBundle $cfg $PSScriptRoot
        $manifests=@(Read-LtPinnedManifests $cfg $PSScriptRoot)
    }elseif($Mode -eq 'Live' -or ($Mode -eq 'Validation' -and !$cfg.fixture_root)){throw 'BundledReleaseRequired'}
    if((Get-LtPackageHash $PSScriptRoot) -cne $cfg.package_sha256){throw 'PackageReleaseMismatch'}
    if($cfg.expected_machine -cne $env:COMPUTERNAME -or $cfg.expected_sid -cne $health.sid){throw 'WorkerIdentityMismatch'}
    $maxAllowedTick=if($cfg.release -in @('0.4.4','0.4.5','0.4.6','0.4.7','0.4.8','0.4.9','0.4.10','0.4.11','0.4.12','0.4.13','0.4.15')){180}else{55}
    if ($cfg.max_tick_seconds -lt 5 -or $cfg.max_tick_seconds -gt $maxAllowedTick -or $cfg.queued_receipt_warning_seconds -lt 1 -or $cfg.queued_receipt_warning_seconds -gt 86400) { throw 'InvalidTimeBounds' }
    Assert-LtUuid $cfg.dispatcher_task_id
    if($Mode -eq 'Live' -and $cfg.release -notin @('0.4.0','0.4.1','0.4.2','0.4.3','0.4.4','0.4.5','0.4.6','0.4.7','0.4.8','0.4.9','0.4.10','0.4.11','0.4.12','0.4.13','0.4.15')){throw 'LiveDisabledInDevelopmentRelease'}
    if($PSBoundParameters.ContainsKey('MessageId')){Assert-LtId $MessageId}
    if($Mode -eq 'Validation' -and [string]::IsNullOrWhiteSpace($MessageId)){throw 'ValidationFilterRequired'}
    if($Mode -ceq 'Canary'){Assert-LtCanaryConfig $cfg $MessageId}
    if($Mode -in @('Validation','Drain')){
        if($cfg.release -in @('0.4.0','0.4.1','0.4.2','0.4.3','0.4.4','0.4.5','0.4.6','0.4.7','0.4.8','0.4.9','0.4.10','0.4.11','0.4.12','0.4.13','0.4.15') -and $Mode -ceq 'Validation'){
            if($cfg.adapter_kind -cne 'CodexQueue'){throw 'ProductionAdapterRequired'}
        } else {
            Assert-LtFixture $cfg.fixture_root @($cfg.queue_path,$cfg.state_directory,$cfg.client_path,$cfg.manifest_directory,$cfg.adapter_path)
            if($cfg.adapter_kind -cne 'Fixture'){throw 'RealAdapterDisabledInDevelopmentRelease'}
        }
        if($Mode -eq 'Validation' -and $cfg.validation_message_id -cne $MessageId){throw 'ValidationConfigMismatch'}
    } elseif($FailurePoint -ne 'None' -or $CrashTestPauseAt -ne 'None') { throw 'FailureInjectionRequiresFixture' }
    if($Mode -eq 'Shadow' -and !$cfg.fixture_root){
        if($cfg.release -cne '0.4.15' -or $cfg.queue_path -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$'){throw 'ShadowCanonicalManagerRequired'}
        Assert-LtUnder $cfg.state_directory (Join-Path $env:LOCALAPPDATA 'BuyYourHome\PRMessaging\low-token')
    }
    if ((Get-FileHash -LiteralPath $cfg.manager_path).Hash -ine $cfg.manager_sha256){throw 'ManagerReleaseMismatch'}
    if (!(Test-Path -LiteralPath $cfg.state_directory)){New-Item -ItemType Directory -Path $cfg.state_directory -Force|Out-Null}
    try{$lock=[IO.File]::Open((Join-Path $cfg.state_directory 'worker.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)}catch{throw 'WorkerAlreadyRunning'}
    $health.config_sha256=(Get-FileHash -LiteralPath $ConfigPath).Hash
    if($configBefore -cne $health.config_sha256){throw 'WorkerConfigChanged'}
    $health.status='Running';Set-LtPhase 'List';Save-LtCheckpoint
    if($Mode -eq 'Paused'){$health.status='Paused';return}
    $records=@(Invoke-Manager 'List' @{DestinationMachine=$env:COMPUTERNAME}); $health.queue_reachable=$true
    $health.diagnostics.inventory_count=$records.Count
    Set-LtPhase 'journal_reconciliation';Save-LtCheckpoint
    $client=Read-LtJson $cfg.client_path
    if($cfg.release -cne '0.4.15'){
        Assert-LtFixture $cfg.fixture_root @($cfg.manifest_directory)
        $manifests=@(Get-ChildItem -LiteralPath $cfg.manifest_directory -Filter '*.json' -File|ForEach-Object{Read-LtJson $_.FullName})
    }
    $holds=@(Read-LtHolds $cfg (Split-Path -Parent $ConfigPath))
    $configurationHash=Get-LtConfigHash $client $manifests
    if($Mode -in @('Validation','Drain','Canary','Live')){
        $jp=Join-Path $cfg.state_directory 'journal.json'
        if(Test-Path -LiteralPath $jp){$journal=Read-LtJson $jp}else{$journal=[pscustomobject]@{schema_version=2;machine=$env:COMPUTERNAME;sid=$health.sid;owner=$cfg.owner;generation=$cfg.generation;created_at_utc=[DateTime]::UtcNow.ToString('o');entries=@()}}
        if($journal.schema_version -ne 2 -or $journal.machine -cne $env:COMPUTERNAME -or $journal.sid -cne $health.sid -or $journal.owner -cne $cfg.owner -or $journal.generation -cne $cfg.generation -or $null -eq $journal.entries){throw 'JournalIdentityOrSchemaMismatch'}
        Assert-LtHoldEvidence $cfg $holds $journal $records
        foreach($h in $holds){
            $health.attention+=@{message_id=$h.message_id;attempt_id=$h.attempt_id;reason='PersistentDestinationHold';disposition=$h.disposition}
        }
        $keys=@{};$activeJournalEntries=[System.Collections.Generic.List[object]]::new()
        foreach($entry in @($journal.entries)){
            Assert-LtId $entry.message_id;Assert-LtId $entry.attempt_id;Assert-LtUuid $entry.destination_task_id
            if($entry.payload_hash -cnotmatch '^[0-9a-f]{64}$' -or $entry.phase -notin @('planned','claimed','submission_started','submitted','awaiting_completion','unresolved','closed') -or $keys.ContainsKey($entry.attempt_id)){throw 'JournalCorrupt'}
            $keys[$entry.attempt_id]=$true
            if($entry.phase -ceq 'closed'){$health.journal_closed_skipped++;continue}
            if(Test-LtHeld $holds $entry.message_id $entry.attempt_id $entry.destination_task_id $null){continue}
            $activeJournalEntries.Add($entry)
        }
        foreach($entry in @($activeJournalEntries)){
            if($watch.Elapsed.TotalSeconds -gt $cfg.max_tick_seconds-5){throw 'TickBudgetExhausted'}
            $match=@($records|Where-Object message_id -CEQ $entry.message_id)
            if($match.Count -gt 1){throw 'DuplicateRecord'}
            Recover-Entry $entry ($match|Select-Object -First 1)
        }
        foreach($r in $records){foreach($a in @($r.attempts|Where-Object {$_.transport_owner -ceq $cfg.owner})){
            if(Test-LtHeld $holds $r.message_id $a.attempt_id $r.destination.task_id $r.destination.project_room){continue}
            if(!$keys.ContainsKey($a.attempt_id)){
                $health.attention+=@{message_id=$r.message_id;reason='UnjournaledAttempt'}
                # Unknown journal is uncertainty, never proof that submission did not happen.
                $entry=New-JournalEntry $r $a.attempt_id 'submission_started'
                $journal.entries+=@($entry);$keys[$a.attempt_id]=$true;Save-Journal;Recover-Entry $entry $r
            }
        }}
        if($script:centralRecordChanged){$records=@(Invoke-Manager 'List' @{DestinationMachine=$env:COMPUTERNAME})}
    }
    Set-LtPhase 'candidate_evaluation';Save-LtCheckpoint
    # Snapshot after recovery, including held and newly reconciled entries.
    # Rejected claims close their plan. A successful claim ends this pass.
    $outstandingTasks=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    if($journal){
        foreach($je in $journal.entries){
            if($je.phase -ne 'closed'){[void]$outstandingTasks.Add([string]$je.destination_task_id)}
        }
    }
    Start-PrIntegritySnapshot
    $integrityCachePath=Join-Path $cfg.state_directory 'integrity-cache.json'
    $integrityCache=Get-LtIntegrityValidityIndex $records $integrityCachePath $env:COMPUTERNAME $health.sid
    $integrityValidity=$integrityCache.validity
    $destinationHoldIndex=Get-LtDestinationHoldIndex $records $integrityValidity
    $health.diagnostics.integrity_cache=[ordered]@{authoritative=$false;entries=$integrityCache.entries;hits=$integrityCache.cache_hits;calculations=$integrityCache.calculations}
    $scoped=@(if($MessageId){$records|Where-Object message_id -CEQ $MessageId}else{$records|Where-Object {$_.destination.machine -ceq $env:COMPUTERNAME -and $_.state -in @('Queued','Delivery Ambiguous')}})
    if($MessageId -and $scoped.Count -ne 1){$health.attention+=@{message_id=$MessageId;reason='MissingOrDuplicateTarget'}}
    $nextCheckpoint=0
    foreach($r in @(Get-LtOrderedCandidates $scoped)){
        $candidateWatch=[Diagnostics.Stopwatch]::StartNew();$candidateHashes=$script:PrHashMetrics.calls
        $evaluationMode=if($Mode -eq 'Validation'){'Validation'}else{'Live'}
        $reason=Test-LtRecord $r $client $manifests $env:COMPUTERNAME $evaluationMode $MessageId $records $integrityValidity $destinationHoldIndex
        if($cfg.release -in @('0.4.0','0.4.1','0.4.2','0.4.3','0.4.4','0.4.5','0.4.6','0.4.7','0.4.8','0.4.9','0.4.10','0.4.11','0.4.12','0.4.13','0.4.15') -and !(Test-LtPinnedDestination $cfg $r.destination)){$reason='DestinationNotPinned'}
        if($Mode -ceq 'Canary'){Assert-LtCanaryRecord $r; if($cfg.payload_hash -cne $r.payload_hash){throw 'CanaryPinnedHashMismatch'}}
        if($r.destination.task_id -ceq $cfg.dispatcher_task_id){$reason='SelfNotificationForbidden'}
        if($outstandingTasks.Contains([string]$r.destination.task_id)){$reason='DestinationOutstanding'}
        if(Test-LtHeld $holds $r.message_id $null $r.destination.task_id $r.destination.project_room){$reason='PersistentDestinationHold'}
        $health.candidates+=@{message_id=$r.message_id;state=$r.state;reason=$reason;elapsed_ms=$candidateWatch.ElapsedMilliseconds;hash_checks=($script:PrHashMetrics.calls-$candidateHashes)}
        # Keep full diagnostics, but bound rewrites of the growing candidate list.
        if($watch.ElapsedMilliseconds -ge $nextCheckpoint){
            Save-LtCheckpoint
            $nextCheckpoint=$watch.ElapsedMilliseconds+1000
        }
        if($Mode -notin @('Validation','Canary','Live') -or $reason -cne 'Eligible' -or $health.claims -ge 1){continue}
        if($Mode -ceq 'Canary'){Assert-LtCanaryRecord $r -ForSubmission}
        $health.diagnostics.before_conditional_claim+=@{elapsed_ms=$watch.ElapsedMilliseconds;remaining_ms=($cfg.max_tick_seconds*1000-$watch.ElapsedMilliseconds);hash_checks=$script:PrHashMetrics.calls}
        Save-LtCheckpoint
        if($watch.Elapsed.TotalSeconds -gt $cfg.max_tick_seconds-20){throw 'TickBudgetExhausted'}
        if((Get-FileHash -LiteralPath $cfg.adapter_path).Hash -ine $cfg.adapter_sha256){throw 'AdapterReleaseMismatch'}
        # codex queue serializes behind an existing turn. No desktop status connection.
        # The journal plus the manager's locked same-destination check serialize our work.
        $entry=New-JournalEntry $r ('lt-'+[guid]::NewGuid().ToString('N')) 'planned'
        # Only this process can supply the fresh preimage. A restarted worker
        # never reconstructs it from the saved plan or a CLI result.
        $claimNonce=$null
        if($holds.Count){
            $claimNonce=[guid]::NewGuid().ToString('N')
            $entry|Add-Member claim_nonce_sha256 (Get-LtSha256 $claimNonce)
        }
        $journal.entries+=@($entry);Save-Journal
        Invoke-CrashTestPause 'AfterPlan'
        if($FailurePoint -eq 'AfterPlan'){throw 'InjectedAfterPlan'}
        Set-LtPhase 'claim_and_submission';Save-LtCheckpoint
        Stop-PrIntegritySnapshot
        if($Mode -eq 'Live' -and $env:COMPUTERNAME -ieq 'OFFICEASSIST'){
            & { . "$PSScriptRoot\CliReview.ps1"; Assert-LtOfficeCliPin $cfg }
        }
        $health.claim_attempts++
        $claim=Invoke-Manager 'ConditionalClaim' @{MessageId=$r.message_id;ExpectedHash=$r.payload_hash;ExpectedVersion=(Get-LtVersion $r);ExpectedConfigHash=$configurationHash;AttemptId=$entry.attempt_id}
        if(!$claim.claimed){$entry.phase='closed';$entry.outcome='NotClaimed';$entry|Add-Member claim_denial $claim.reason -Force;Save-Journal;continue}
        $health.diagnostics.locked_cli_check_ms=$claim.cli_check_ms
        $health.claims++
        Invoke-CrashTestPause 'AfterClaim'
        if($FailurePoint -eq 'AfterClaim'){throw 'InjectedAfterClaim'}
        if(!$claim.may_submit){$entry.phase='submission_started';Save-Journal;break}
        $entry.phase='claimed';Save-Journal
        if((Get-LtPackageHash $PSScriptRoot) -cne $cfg.package_sha256 -or (Get-FileHash -LiteralPath $cfg.adapter_path).Hash -ine $cfg.adapter_sha256){throw 'ReleaseChangedBeforeSubmission'}
        $entry.phase='submission_started';$entry.submission_started_at_utc=[DateTime]::UtcNow.ToString('o');Save-Journal
        Invoke-CrashTestPause 'BeforeAdapter'
        if($FailurePoint -eq 'BeforeAdapter'){throw 'InjectedBeforeAdapter'}
        $argv=@('-NoProfile','-ExecutionPolicy','Bypass','-File',$cfg.adapter_path,'-FixtureRoot',$cfg.fixture_root,'-MessageId',$r.message_id,'-ThreadId',$r.destination.task_id,'-AttemptId',$entry.attempt_id)
        if($Mode -ceq 'Canary'){
            $argv=@('-NoProfile','-ExecutionPolicy','Bypass','-File',$cfg.adapter_path,'-CanaryConfigPath',$ConfigPath,'-MessageId',$r.message_id,'-ThreadId',$r.destination.task_id,'-DispatcherTaskId',$cfg.dispatcher_task_id,'-PayloadHash',$r.payload_hash,'-CliPath',$cfg.cli_path,'-ExpectedCliHash',$cfg.cli_sha256,'-AttemptId',$entry.attempt_id,'-TimeoutSeconds','8')
        } elseif($Mode -ceq 'Live' -or ($Mode -ceq 'Validation' -and $cfg.release -in @('0.4.0','0.4.1','0.4.2','0.4.3','0.4.4','0.4.5','0.4.6','0.4.7','0.4.8','0.4.9','0.4.10','0.4.11','0.4.12','0.4.13','0.4.15'))) {
            $argv=@('-NoProfile','-ExecutionPolicy','Bypass','-File',$cfg.adapter_path,'-LiveConfigPath',$ConfigPath,'-ExpectedWorkerConfigHash',$health.config_sha256,'-MessageId',$r.message_id,'-ThreadId',$r.destination.task_id,'-DispatcherTaskId',$cfg.dispatcher_task_id,'-PayloadHash',$r.payload_hash,'-CliPath',$cfg.cli_path,'-ExpectedCliHash',$cfg.cli_sha256,'-AttemptId',$entry.attempt_id,'-TimeoutSeconds','10')
        }
        if($holds.Count){
            $fresh=@(Read-LtHolds $cfg (Split-Path -Parent $ConfigPath))
            if(Test-LtHeld $fresh $r.message_id $entry.attempt_id $r.destination.task_id $r.destination.project_room){throw 'PersistentDestinationHold'}
        }
        $health.submissions++
        $adapterBound=if($Mode -in @('Canary','Live') -or ($Mode -ceq 'Validation' -and $cfg.release -in @('0.4.0','0.4.1','0.4.2','0.4.3','0.4.4','0.4.5','0.4.6','0.4.7','0.4.8','0.4.9','0.4.10','0.4.11','0.4.12','0.4.13','0.4.15'))){20}else{10}
        $answer=Invoke-LtProcess $cfg.powershell_path $argv ([Math]::Min($adapterBound,[Math]::Max(1,[int]($cfg.max_tick_seconds-$watch.Elapsed.TotalSeconds))))
        if($Mode -ceq 'Canary'){Write-LtJson (Join-Path $cfg.state_directory 'adapter-process-result.json') $answer}
        Invoke-CrashTestPause 'AfterAdapter'
        if($FailurePoint -eq 'AfterAdapter'){throw 'InjectedAfterAdapter'}
        $productionMarker=if($cfg.release -in @('0.4.1','0.4.2','0.4.3','0.4.4','0.4.5','0.4.6','0.4.7','0.4.8','0.4.9','0.4.10','0.4.11','0.4.12','0.4.13','0.4.15') -and ($Mode -ceq 'Live' -or $Mode -ceq 'Validation')){Get-LtSubmissionMarkerPath $cfg.state_directory $r.message_id $entry.attempt_id}else{$null}
        if(!$answer.timed_out -and $null -ne $answer.exit_code -and $answer.exit_code -ne 0){
            # A nonzero exit is never positive proof of non-submission. Preserve
            # the process evidence and let the same recovery path hold the attempt.
            $entry.submission_evidence=@{timed_out=$false;exit_code=$answer.exit_code;stdout_sha256=(Get-LtSha256 $answer.stdout);stderr_sha256=(Get-LtSha256 $answer.stderr)}
            Save-Journal
            $conflict=Get-LtSubmissionConflict $cfg.state_directory $entry
            $health.attention+=@{message_id=$entry.message_id;reason=$conflict}
            Recover-Entry $entry $claim.record
            break
        }
        # Any exit after submission began is uncertain, including nonzero and timeout.
        $ack=Test-LtQueueAcknowledgment $answer $r.message_id $r.destination.task_id $entry.attempt_id
        $entry.phase='submitted'; $entry.outcome=if($ack){'QueuedAwaitingReceipt'}else{'SubmissionUncertain'}
        $entry.submission_completed_at_utc=[DateTime]::UtcNow.ToString('o')
        $entry.submission_evidence=@{timed_out=$answer.timed_out;exit_code=$answer.exit_code;stdout_sha256=(Get-LtSha256 $answer.stdout);stderr_sha256=(Get-LtSha256 $answer.stderr);accepted=$false;queue_acknowledged=$ack;queue_message_id=if($ack){($answer.stdout|ConvertFrom-Json).queue_message_id}else{$null};submission_marker_present=if($productionMarker){Test-Path -LiteralPath $productionMarker}else{$null}}
        Save-Journal
        $health.attention+=@{message_id=$r.message_id;reason=$entry.outcome}
        break
    }
    $health.status=if($Mode -eq 'Shadow'){'ShadowComplete'}elseif($Mode -eq 'Drain'){'DrainComplete'}else{'TickComplete'}
}catch{
    $health.status='Blocked'
    $health.failure_before_claim=($health.claim_attempts -eq 0)
    $health.failure_phase=$script:phase
    $failureText=$_.Exception.Message
    $health.error=if($failureText -cmatch '^[A-Za-z][A-Za-z0-9]{0,80}$'){$failureText}elseif($failureText.StartsWith('ManagerFailed:')){'ManagerFailed'}else{'WorkerFailure'}
    if($failureText -match 'EmptyQueueRecord:([^\r\n]+)'){
        $health.error='EmptyQueueRecord'
        $health.record_file=$Matches[1].Trim()
    }
    $health.error_sha256=Get-LtSha256 $failureText
}finally{
    Stop-PrIntegritySnapshot
    Set-LtPhase 'finished'
    if($journal){$health.outstanding_attempts=@($journal.entries|Where-Object phase -ne 'closed'|ForEach-Object{@{message_id=$_.message_id;destination_task_id=$_.destination_task_id;attempt_id=$_.attempt_id;phase=$_.phase;queued_receipt_warning_seconds=$cfg.queued_receipt_warning_seconds}})}
    $health.completed_at_utc=[DateTime]::UtcNow.ToString('o');$health.elapsed_ms=$watch.ElapsedMilliseconds
    if($cfg -and $lock){try{Write-LtJson (Join-Path $cfg.state_directory 'health.json') $health}catch{$health.health_write_error=$_.Exception.Message}}
    if(!$lock){
        # Never trust a failed configuration's arbitrary state path. Keep preflight
        # diagnostics separate so a concurrent launch cannot overwrite tick health.
        try{
            $diagnosticRoot=Join-Path $env:LOCALAPPDATA 'BuyYourHome\PRMessaging\low-token'
            if($cfg.fixture_root){Assert-LtFixture $cfg.fixture_root @($cfg.state_directory);$diagnosticRoot=$cfg.state_directory}
            $safeError=if($health.error -cmatch '^[A-Za-z][A-Za-z0-9]{0,80}$'){$health.error}else{'PreflightFailure'}
            Write-LtJson (Join-Path $diagnosticRoot 'preflight-health.json') @{status='Blocked';error_code=$safeError;started_at_utc=$health.started_at_utc;completed_at_utc=$health.completed_at_utc;diagnostics=$health.diagnostics}
        }catch{}
    }
    if($lock){$lock.Dispose()}
    $health|ConvertTo-Json -Depth 15
}
