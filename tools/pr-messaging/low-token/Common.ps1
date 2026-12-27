# Development release 0.2.0. No production activation in this package.
. "$PSScriptRoot\..\Message-Integrity.ps1"
function Test-LtStudioHandoff($Row) {
    $request=$Row.source.project_room -eq 'Jean Wright' -and $Row.destination.project_room -eq 'Create PR'
    $reply=$Row.source.project_room -eq 'Create PR' -and $Row.destination.project_room -eq 'Jean Wright'
    if (!$request -and !$reply) { return $false }
    # Reserve even malformed setup declarations for review, never for ordinary notification.
    if ($Row.authorization.scope -in 'CreateProjectRoom','ReportSetup' -or
        $Row.payload.requested_operation -eq 'CreateProjectRoom') { return $true }
    if ('pr-workflow-v1' -notin $Row.references.reference_id) { return $false }
    $root=@($Row.references | Where-Object reference_id -EQ 'pr-workflow-v1')
    return (($request -and $Row.message_type -eq 'request' -and $root.root_owner -contains 'Source') -or
        ($reply -and $Row.message_type -eq 'result'))
}
function Get-LtSha256([string]$Text) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)))).Replace('-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}
function Get-LtPayloadHash($Record) {
    $c = [ordered]@{message_type=[string]$Record.message_type;parent_message_id=[string]$Record.parent_message_id;source=$Record.source;destination=$Record.destination;authorization=$Record.authorization;references=$Record.references;payload=$Record.payload}
    Get-LtSha256 ($c | ConvertTo-Json -Depth 30 -Compress)
}
function Get-LtVersion($Record) { Get-LtSha256 ($Record | ConvertTo-Json -Depth 30 -Compress) }
function Read-LtJson([string]$Path) { Get-Content -LiteralPath $Path -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }
function Write-LtJson([string]$Path, $Value) {
    $dir = Split-Path -Parent $Path
    if (!(Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $tmp = Join-Path $dir ('.' + [guid]::NewGuid().ToString('N') + '.tmp')
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes(($Value | ConvertTo-Json -Depth 30))
    $stream = [IO.File]::Open($tmp, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try { $stream.Write($bytes,0,$bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
    # File.Replace requests SMB rights that are not available to the restricted
    # transport accounts. A same-directory forced move preserves the atomic
    # publication pattern used by the canonical queue manager.
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}
function Assert-LtId([string]$Id) {
    if ([string]::IsNullOrWhiteSpace($Id) -or $Id -cnotmatch '^[A-Za-z0-9][A-Za-z0-9._-]{2,127}$') { throw 'InvalidOrBlankMessageId' }
}
function Assert-LtUuid([string]$Id) {
    if ($Id -cnotmatch '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') { throw 'InvalidTaskUuid' }
}
function Get-LtTransportOwnerPath([string]$QueuePath,[string]$Machine=$env:COMPUTERNAME) {
    if ([string]::IsNullOrWhiteSpace($Machine) -or $Machine -cnotmatch '^[A-Za-z0-9-]{1,63}$') { throw 'InvalidOwnerMachine' }
    Join-Path (Join-Path $QueuePath '.transport-owners') ($Machine.ToUpperInvariant()+'.json')
}
function Get-LtSubmissionMarkerPath([string]$StateDirectory,[string]$MessageId,[string]$AttemptId) {
    Assert-LtId $MessageId
    Assert-LtId $AttemptId
    Join-Path (Join-Path $StateDirectory 'submissions') ($MessageId+'--'+$AttemptId+'.json')
}
function Test-LtPinnedDestination($Config,$Destination) {
    @($Config.destinations|Where-Object {$_.project_room -ceq $Destination.project_room -and $_.task_id -ceq $Destination.task_id -and $_.machine -ceq $Destination.machine}).Count -eq 1
}
function Test-LtActiveEmbeddedFallbackException([string]$Machine,[string]$AutomationId,[bool]$ExplicitlyAllowed) {
    $ExplicitlyAllowed -and $Machine -ceq 'OFFICEASSIST' -and $AutomationId -ceq 'officeassist-morning-email-summary-and-instruction-monitor'
}
function Assert-LtUnder([string]$Path,[string]$Root) {
    $p = [IO.Path]::GetFullPath($Path); $r = [IO.Path]::GetFullPath($Root).TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
    if (!$p.StartsWith($r,[StringComparison]::OrdinalIgnoreCase)) { throw 'PathOutsideFixture' }
    $walk=$p
    while($walk -and $walk.Length -ge $r.TrimEnd('\','/').Length){
        if(Test-Path -LiteralPath $walk){if((Get-Item -LiteralPath $walk -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'ReparsePointForbidden'}}
        $walk=Split-Path -Parent $walk
    }
}
function Get-LtPackageHash([string]$Directory) {
    $parts=@(Get-ChildItem -LiteralPath $Directory -File|Where-Object {$_.Extension -in @('.ps1','.vbs')}|Sort-Object Name|ForEach-Object{$_.Name+':'+(Get-FileHash -LiteralPath $_.FullName).Hash})
    $parts+=@('Message-Integrity.ps1:'+(Get-FileHash -LiteralPath (Join-Path $Directory '..\Message-Integrity.ps1')).Hash)
    Get-LtSha256 ($parts -join "`n")
}
function Assert-LtFixture([string]$Root,[string[]]$Paths) {
    if ([string]::IsNullOrWhiteSpace($Root) -or $Root.StartsWith('\\')) { throw 'FixtureRootRequired' }
    $rootFull = [IO.Path]::GetFullPath($Root)
    Assert-LtUnder $rootFull ([IO.Path]::GetTempPath())
    if (!(Test-Path -LiteralPath (Join-Path $rootFull '.lowtoken-fixture'))) { throw 'FixtureMarkerMissing' }
    foreach ($p in $Paths) { if (![string]::IsNullOrWhiteSpace($p)) { Assert-LtUnder $p $rootFull } }
}
function Get-LtConfigHash($Client,$Manifests) {
    Get-LtSha256 (([ordered]@{client=$Client;manifests=@($Manifests | Sort-Object project_room)} | ConvertTo-Json -Depth 30 -Compress))
}
function Test-LtStageManifest($Manifest,$Registration,[string]$Machine) {
    if(!$Manifest -or !$Registration -or $Manifest.project_room -cne $Registration.project_room -or
        $Manifest.task_id -cne $Registration.task_id -or $Manifest.execution_machine -cne $Machine){return $false}
    $ready=($Manifest.dispatchable -is [bool] -and $Manifest.dispatchable -eq $true -and
        $Manifest.messaging_readiness.status -ceq 'ready')
    $validationReady=($Manifest.dispatchable -is [bool] -and $Manifest.dispatchable -eq $false -and
        $Manifest.messaging_readiness.status -ceq 'validation_ready' -and
        ![string]::IsNullOrWhiteSpace([string]$Manifest.messaging_readiness.validation_message_id))
    return ($ready -or $validationReady)
}
function Test-LtEnrollmentTransport($Proof,[string]$Machine) {
    if ($Proof.transport_kind -or $Proof.dispatcher_worker_task_name) {
        return ($Proof.transport_kind -ceq 'deterministic_windows_worker' -and
            $Proof.dispatcher_worker_task_name -ceq "BYH PR Messaging Worker - $Machine" -and
            !$Proof.dispatcher_automation_id)
    }
    return ($Proof.dispatcher_automation_id -ceq 'pr-messaging-dispatcher')
}
function Get-LtValidationEnrollmentSkill([string]$Room,[string]$Task,[string]$Machine,[string]$Dispatcher) {
    # Keep the exact Jean binding in both the pure validator and installer, including idempotent checks.
    if ($Room -ieq 'Jean Wright' -or $Task -ieq '019e8e54-f8c3-7233-88dd-e1dffd79c9a6') {
        if ($Room -cne 'Jean Wright' -or $Task -cne '019e8e54-f8c3-7233-88dd-e1dffd79c9a6' -or
            $Machine -cne 'WESSTUDIO' -or $Dispatcher -cne '01a06337-1b59-7dc2-9586-6660eb7b5da7') {
            throw 'EnrollmentEndpointNotAuthorized'
        }
        return 'jean-wright'
    }
    switch -CaseSensitive ($Room) {
        'Codex Environment' { return 'codex-environment' }
        'Smart House' { return 'smart-house' }
        'House Render' { return 'house-render' }
        'Medicare' { return 'medicare' }
        default { throw 'EnrollmentEndpointNotAuthorized' }
    }
}
function New-LtValidationEnrollmentConfig($Config,$Client,$Manifests,$Record,[string]$ExpectedMachine,[string]$DispatcherTaskId,[string]$DestinationProjectRoom,[string]$DestinationTaskId,[string]$ValidationMessageId,[string]$ExpectedPayloadHash) {
    Assert-LtUuid $DispatcherTaskId
    Assert-LtUuid $DestinationTaskId
    Assert-LtId $ValidationMessageId
    if([string]::IsNullOrWhiteSpace($DestinationProjectRoom) -or $DestinationTaskId -ceq $DispatcherTaskId){throw 'EnrollmentIdentityInvalid'}
    if($ExpectedPayloadHash -cnotmatch '^[0-9a-f]{64}$'){throw 'EnrollmentPayloadHashInvalid'}
    if(!$Config -or $Config.expected_machine -cne $ExpectedMachine -or $Config.dispatcher_task_id -cne $DispatcherTaskId){throw 'EnrollmentConfigIdentityMismatch'}
    if($Client.machine -cne $ExpectedMachine){throw 'EnrollmentClientMachineMismatch'}

    $registrations=@($Client.registrations|Where-Object {$_.project_room -ceq $DestinationProjectRoom -and $_.task_id -ceq $DestinationTaskId})
    $registrationConflicts=@($Client.registrations|Where-Object {
        ($_.project_room -ieq $DestinationProjectRoom -or $_.task_id -ieq $DestinationTaskId) -and
        !($_.project_room -ceq $DestinationProjectRoom -and $_.task_id -ceq $DestinationTaskId)
    })
    if($registrations.Count -ne 1 -or $registrationConflicts.Count){throw 'EnrollmentRegistrationMismatch'}

    $manifestMatches=@($Manifests|Where-Object {$_.project_room -ieq $DestinationProjectRoom -or $_.task_id -ieq $DestinationTaskId})
    if($manifestMatches.Count -ne 1 -or $manifestMatches[0].project_room -cne $DestinationProjectRoom){throw 'EnrollmentManifestMissingOrDuplicate'}
    $manifest=$manifestMatches[0]
    $manualProperty=$manifest.messaging_readiness.PSObject.Properties['manual_intervention']
    $expectedSkill=Get-LtValidationEnrollmentSkill $DestinationProjectRoom $DestinationTaskId $ExpectedMachine $DispatcherTaskId
    if($manifest.schema_version -ne 2 -or $manifest.skill -cne $expectedSkill -or
        $manifest.task_id -cne $DestinationTaskId -or $manifest.execution_machine -cne $ExpectedMachine -or
        $manifest.dispatchable -isnot [bool] -or $manifest.dispatchable -ne $false -or
        $manifest.messaging_readiness.status -cne 'validation_ready' -or
        $manifest.messaging_readiness.validation_message_id -cne $ValidationMessageId -or
        $manifest.messaging_readiness.dispatcher_task_id -cne $DispatcherTaskId -or
        !(Test-LtEnrollmentTransport $manifest.messaging_readiness $ExpectedMachine) -or
        [string]::IsNullOrWhiteSpace([string]$manifest.messaging_readiness.cross_machine_source) -or
        $manifest.messaging_readiness.cross_machine_source -ceq $ExpectedMachine -or
        !$manualProperty -or $null -ne $manifest.messaging_readiness.manual_intervention){throw 'EnrollmentManifestNotValidationReady'}

    if(!$Record -or $Record.message_id -cne $ValidationMessageId -or $Record.dispatch_id -cne $ValidationMessageId -or
        $Record.payload_hash -cne $ExpectedPayloadHash -or !(Get-PrMessageHashEvidence $Record).valid -or
        $Record.destination.project_room -cne $DestinationProjectRoom -or $Record.destination.task_id -cne $DestinationTaskId -or
        $Record.destination.machine -cne $ExpectedMachine -or $Record.source.machine -cne $manifest.messaging_readiness.cross_machine_source -or
        $Record.authoritative -ne $true -or $Record.state -cne 'Queued' -or [int]$Record.attempt_count -ne 0 -or
        @($Record.attempts).Count -ne 0 -or [int]$Record.max_attempts -ne 1 -or $Record.receipt -or $Record.result){throw 'EnrollmentValidationRecordMismatch'}
    $synthetic=($Record.payload.synthetic_test -is [bool] -and $Record.payload.synthetic_test -eq $true -and
        $Record.authorization.authorized_by -ceq 'Wes' -and
        $Record.authorization.business_action_authorized -is [bool] -and $Record.authorization.business_action_authorized -eq $false -and
        $Record.payload.business_action_authorized -is [bool] -and $Record.payload.business_action_authorized -eq $false -and
        $Record.payload.business_action_performed -is [bool] -and $Record.payload.business_action_performed -eq $false)
    if(!$synthetic -or (Test-LtRecord $Record $Client $Manifests $ExpectedMachine 'Live' '' @($Record)) -cne 'Eligible'){throw 'EnrollmentValidationRecordNotSafe'}

    $destinations=@($Config.destinations)
    $keys=@{}
    foreach($destination in $destinations){
        $key=([string]$destination.project_room)+'|'+([string]$destination.task_id)+'|'+([string]$destination.machine)
        if([string]::IsNullOrWhiteSpace([string]$destination.project_room) -or [string]::IsNullOrWhiteSpace([string]$destination.machine)){throw 'EnrollmentExistingDestinationInvalid'}
        Assert-LtUuid ([string]$destination.task_id)
        if($keys.ContainsKey($key)){throw 'EnrollmentExistingDestinationDuplicate'}
        $keys[$key]=$true
    }
    $exact=@($destinations|Where-Object {$_.project_room -ceq $DestinationProjectRoom -and $_.task_id -ceq $DestinationTaskId -and $_.machine -ceq $ExpectedMachine})
    $conflicts=@($destinations|Where-Object {
        ($_.project_room -ieq $DestinationProjectRoom -or $_.task_id -ieq $DestinationTaskId) -and
        !($_.project_room -ceq $DestinationProjectRoom -and $_.task_id -ceq $DestinationTaskId -and $_.machine -ceq $ExpectedMachine)
    })
    if($exact.Count -gt 1 -or $conflicts.Count){throw 'EnrollmentDestinationConflict'}

    $updated=$Config|ConvertTo-Json -Depth 30|ConvertFrom-Json
    if($exact.Count -eq 0){
        $updated.destinations=@($updated.destinations)+@([pscustomobject]@{project_room=$DestinationProjectRoom;task_id=$DestinationTaskId;machine=$ExpectedMachine})
        $updated.destinations=@($updated.destinations|Sort-Object project_room,task_id,machine)
    }
    return [pscustomobject]@{config=$updated;already_enrolled=($exact.Count -eq 1);manifest=$manifest}
}
function Get-LtIntegrityFingerprint($Record) {
    @(
        [string]$Record.message_id,[string]$Record.updated_at_utc,[string]$Record.payload_hash,[string]$Record.state,
        [string]$Record.attempt_count,[string]$Record.receipt.accepted_at_utc,[string]$Record.receipt.payload_hash,
        [string]$Record.result.completed_at_utc,[string]$Record.result.state,[string]$Record.administrative_closure.closed_at_utc
    ) -join "`n"
}
function Get-LtIntegrityValidityIndex($Records,[string]$CachePath,[string]$Machine,[string]$Sid) {
    $prior=@{}
    if(Test-Path -LiteralPath $CachePath){
        try{
            $saved=Read-LtJson $CachePath
            if($saved.schema_version -eq 1 -and $saved.machine -ceq $Machine -and $saved.sid -ceq $Sid){
                foreach($entry in @($saved.entries)){
                    if(![string]::IsNullOrWhiteSpace([string]$entry.message_id) -and $entry.valid -is [bool]){$prior[[string]$entry.message_id]=$entry}
                }
            }
        }catch{$prior=@{}}
    }
    $validity=@{};$entries=[System.Collections.Generic.List[object]]::new();$hits=0;$calculations=0
    foreach($record in @($Records)){
        $attempts=@($record.attempts)
        $complex=($attempts.Count -gt 0 -or $record.receipt -or $record.result -or $record.state -cne 'Queued' -or $record.administrative_closure)
        if(!$complex){continue}
        $fingerprint=Get-LtIntegrityFingerprint $record
        $cached=$prior[[string]$record.message_id]
        if($cached -and $cached.fingerprint -ceq $fingerprint){$valid=[bool]$cached.valid;$hits++}
        else{$valid=Test-PrMessageHashValid $record;$calculations++}
        $validity[[string]$record.message_id]=$valid
        $entries.Add([pscustomobject]@{message_id=[string]$record.message_id;fingerprint=$fingerprint;valid=$valid})
    }
    Write-LtJson $CachePath ([pscustomobject][ordered]@{schema_version=1;machine=$Machine;sid=$Sid;updated_at_utc=[DateTime]::UtcNow.ToString('o');authoritative=$false;entries=@($entries)})
    [pscustomobject]@{validity=$validity;cache_hits=$hits;calculations=$calculations;entries=$entries.Count}
}
function Test-LtRecordIntegrity($Record,$IntegrityValidity=$null) {
    $id=[string]$Record.message_id
    if($null -ne $IntegrityValidity -and $IntegrityValidity.ContainsKey($id)){return [bool]$IntegrityValidity[$id]}
    $valid=Test-PrMessageHashValid $Record
    if($null -ne $IntegrityValidity){$IntegrityValidity[$id]=$valid}
    return $valid
}
function Get-LtDestinationHoldIndex($Records,$IntegrityValidity=$null) {
    $holds=@{}
    foreach($record in @($Records)){
        $key=[string]$record.destination.task_id
        if([string]::IsNullOrWhiteSpace($key)){continue}
        if(Test-LtDestinationOutstanding $record $IntegrityValidity){
            if(!$holds.ContainsKey($key)){$holds[$key]=[System.Collections.Generic.List[string]]::new()}
            $holds[$key].Add([string]$record.message_id)
        }
    }
    return $holds
}
function Get-LtOrderedCandidates($Records) {
    @($Records|Sort-Object @{Expression='created_at_utc';Descending=$true},@{Expression='message_id';Descending=$true})
}
function Test-LtRecord($Record,$Client,$Manifests,[string]$Machine,[string]$Mode,[string]$MessageId,$AllRecords=@(),$IntegrityValidity=$null,$DestinationHoldIndex=$null) {
    if (!$Record) { return 'MissingTarget' }
    if (Test-PrRetiredNotice $Record.message_id $Record.dispatch_id $null) { return 'AdministrativelyRetired' }
    if ($MessageId -and $Record.message_id -cne $MessageId) { return 'WrongTarget' }
    if (!(Test-LtRecordIntegrity $Record $IntegrityValidity)) { return 'HashMismatch' }
    if($Record.administrative_closure.disposition -ceq 'SupersededSyntheticRetired'){
        if(Test-PrAdministrativeClosure $Record){return 'AdministrativelyRetired'}
        return 'InvalidAdministrativeClosure'
    }
    if($Record.administrative_closure.disposition -ceq 'ObsoleteRollbackRetired' -and (Test-PrAdministrativeClosure $Record)){return 'AdministrativelyRetired'}
    try { Assert-LtId $Record.message_id; Assert-LtUuid $Record.destination.task_id; Assert-LtUuid $Record.source.task_id } catch { return 'InvalidIdentity' }
    if ($Record.authoritative -ne $true) { return 'NotAuthoritative' }
    if ($Record.destination.machine -cne $Machine -or $Client.machine -cne $Machine) { return 'MachineMismatch' }
    # Active owners read monitored room setup from the same queue. Never
    # start a competing transport attempt, including while a return is pending.
    if (Test-LtStudioHandoff $Record) {
        return 'StudioOwnerPickup'
    }
    if ($Record.receipt -or $Record.result) { return 'ReceiptOrResult' }
    if ($Record.state -notin @('Queued','Delivery Ambiguous')) { return 'StateNotEligible' }
    if (@($Record.attempts).Count -ne [int]$Record.attempt_count) { return 'AttemptCountMismatch' }
    if (@($Record.attempts | Where-Object outcome -eq 'Pending').Count) { return 'PendingAttempt' }
    if ([int]$Record.attempt_count -ge [int]$Record.max_attempts -or [int]$Record.max_attempts -lt 1) { return 'AttemptsExhausted' }
    if (@($Record.attempts | Where-Object outcome -ne 'NotDelivered').Count) { return 'SubmissionUnresolved' }
    if ([string]::IsNullOrWhiteSpace($Record.authorization.authorized_by) -or [string]::IsNullOrWhiteSpace($Record.authorization.instruction) -or [string]::IsNullOrWhiteSpace($Record.source.project_room) -or [string]::IsNullOrWhiteSpace($Record.source.machine)) { return 'AuthorizationMissing' }
    $m = @($Manifests | Where-Object project_room -CEQ $Record.destination.project_room)
    if ($m.Count -ne 1) { return 'ManifestMissingOrDuplicate' }
    $m = $m[0]
    if ($m.task_id -cne $Record.destination.task_id) { return 'TaskMismatch' }
    if ($m.execution_machine -cne $Machine) { return 'ManifestMachineMismatch' }
    if ($Record.message_type -cnotin @($m.accepted_message_types)) { return 'MessageTypeNotAccepted' }
    $regs = @($Client.registrations | Where-Object { $_.project_room -ceq $Record.destination.project_room -and $_.task_id -ceq $Record.destination.task_id })
    if ($regs.Count -ne 1) { return 'RegistrationMismatch' }
    $synthetic = ($Record.payload.synthetic_test -is [bool] -and $Record.payload.synthetic_test -eq $true -and $Record.authorization.business_action_authorized -is [bool] -and $Record.authorization.business_action_authorized -eq $false -and $Record.payload.business_action_authorized -is [bool] -and $Record.payload.business_action_authorized -eq $false -and $Record.payload.business_action_performed -is [bool] -and $Record.payload.business_action_performed -eq $false)
    if ($Mode -eq 'Validation') {
        if ([string]::IsNullOrWhiteSpace($MessageId)) { return 'ValidationFilterRequired' }
        if (!$synthetic) { return 'NotExplicitSynthetic' }
        if ($Record.authorization.authorized_by -cne 'Wes') { return 'ValidationAuthorizationMissing' }
        $alreadyReady = ($m.dispatchable -eq $true -and $m.messaging_readiness.status -ceq 'ready')
        if (!$alreadyReady -and $m.messaging_readiness.validation_message_id -cne $MessageId) { return 'ValidationManifestMismatch' }
        if ([int]$Record.max_attempts -ne 1) { return 'ValidationBudgetMustBeOne' }
    }
    $exception = $synthetic -and $m.messaging_readiness.status -ceq 'validation_ready' -and $m.messaging_readiness.validation_message_id -ceq $Record.message_id
    if ($exception -and $m.project_room -ceq 'Jean Wright') {
        $exception = $Record.authorization.authorized_by -ceq 'Wes' -and $Record.max_attempts -eq 1 -and
            $Record.dispatch_id -ceq $Record.message_id -and $Record.source.machine -ceq $m.messaging_readiness.cross_machine_source -and
            $Record.source.machine -ine $Machine
    }
    if ($m.dispatchable -ne $true -and !$exception) { return 'NotDispatchable' }
    if($null -ne $DestinationHoldIndex){
        $held=if($DestinationHoldIndex.ContainsKey([string]$Record.destination.task_id)){@($DestinationHoldIndex[[string]$Record.destination.task_id]|Where-Object {$_ -cne $Record.message_id})}else{@()}
        if($held.Count){return 'DestinationOutstanding'}
    }else{
        foreach ($other in @($AllRecords)) {
            if ($other.message_id -cne $Record.message_id -and $other.destination.task_id -ceq $Record.destination.task_id -and (Test-LtDestinationOutstanding $other $IntegrityValidity)) { return 'DestinationOutstanding' }
        }
    }
    if ($Record.attempt_count -gt 0) {
        $last = @($Record.attempts)[-1]
        if (!$last.completed_at_utc) { return 'AttemptMissingCompletion' }
        $delay = if ($Record.attempt_count -eq 1) { 300 } else { 900 }
        if (([DateTime]::UtcNow - [DateTime]::Parse($last.completed_at_utc).ToUniversalTime()).TotalSeconds -lt $delay) { return 'RetryDelay' }
    }
    return 'Eligible'
}
function Test-LtReceipt($Record,[switch]$IntegrityAlreadyValid) {
    $r=$Record.receipt
    if($null -eq $r -or $r.project_room -cne $Record.destination.project_room -or
        $r.task_id -cne $Record.destination.task_id -or $r.machine -cne $Record.destination.machine){return $false}
    try{
        Assert-LtId ([string]$Record.message_id)
        Assert-LtId ([string]$Record.dispatch_id)
        if([string]$Record.payload_hash -cnotmatch '^[0-9a-f]{64}$' -or (!$IntegrityAlreadyValid -and !(Test-PrMessageHashValid $Record))){return $false}
        [void][DateTimeOffset]::Parse([string]$r.accepted_at_utc)
    }catch{return $false}
    $bindingFields=@('message_id','dispatch_id','payload_hash')
    $hasBinding=@($bindingFields|Where-Object {$null -ne $r.PSObject.Properties[$_] -and ![string]::IsNullOrWhiteSpace([string]$r.$_)}).Count -gt 0
    if($hasBinding){
        return ($r.message_id -ceq $Record.message_id -and $r.dispatch_id -ceq $Record.dispatch_id -and $r.payload_hash -ceq $Record.payload_hash)
    }
    # Receipts written before 0.4.7 are bound by their containing canonical
    # record plus the exact destination-authored Accepted event.
    return @($Record.events|Where-Object {
        $_.event -ceq 'Accepted' -and $_.actor.project_room -ceq $Record.destination.project_room -and
        $_.actor.task_id -ceq $Record.destination.task_id -and $_.actor.machine -ceq $Record.destination.machine
    }).Count -eq 1
}
function Test-LtAcceptedNotification($Record,[switch]$IntegrityAlreadyValid) {
    if(!(Test-LtReceipt $Record -IntegrityAlreadyValid:$IntegrityAlreadyValid) -or $Record.result){return $false}
    return $Record.state -in @('Accepted','Processing')
}
function Test-LtCompleted($Record) {
    # Acceptance proves delivery, not completion. Only verified completion releases a slot.
    if (!(Test-LtReceipt $Record) -or $Record.state -cne 'Completed' -or $Record.result.state -cne 'Completed' -or $Record.result.machine -cne $Record.destination.machine) { return $false }
    try {
        $accepted=[DateTimeOffset]::Parse($Record.receipt.accepted_at_utc)
        $completed=[DateTimeOffset]::Parse($Record.result.completed_at_utc)
        return ($completed -ge $accepted)
    } catch { return $false }
}
function Test-LtDestinationOutstanding($Record,$IntegrityValidity=$null) {
    $attempts=@($Record.attempts)
    if (!$attempts.Count -and !$Record.receipt -and !$Record.result -and $Record.state -eq 'Queued') { return $false }
    if (Test-PrAdministrativeClosure $Record) { return $false }
    if (!(Test-LtRecordIntegrity $Record $IntegrityValidity)) { return $true }
    if (Test-PrMessageTerminal $Record -IntegrityAlreadyValid) { return $false }
    if (Test-LtAcceptedNotification $Record -IntegrityAlreadyValid) { return $false }
    if (!$Record.receipt -and !$Record.result -and $Record.state -eq 'Queued' -and $attempts.Count -gt 0 -and !@($attempts | Where-Object outcome -ne 'NotDelivered').Count) { return $false }
    return $true
}
function Test-LtQueueAcknowledgment($Response,[string]$MessageId,[string]$ThreadId,[string]$AttemptId) {
    if ($Response.timed_out -or $Response.exit_code -ne 0) { return $false }
    try {
        $a=$Response.stdout | ConvertFrom-Json -ErrorAction Stop
        Assert-LtUuid $a.queue_message_id
        return ($a.submitted -is [bool] -and $a.submitted -eq $true -and $a.accepted -is [bool] -and $a.accepted -eq $false -and $a.message_id -ceq $MessageId -and $a.thread_id -ceq $ThreadId -and $a.attempt_id -ceq $AttemptId)
    } catch { return $false }
}
function Test-LtProvenPreSubmissionFailure($Response,[string]$SubmissionMarkerPath) {
    return ($null -ne $Response -and $Response.timed_out -eq $false -and
        $null -ne $Response.exit_code -and [int]$Response.exit_code -ne 0 -and
        ![string]::IsNullOrWhiteSpace($SubmissionMarkerPath) -and
        !(Test-Path -LiteralPath $SubmissionMarkerPath))
}
