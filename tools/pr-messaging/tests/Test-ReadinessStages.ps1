# Offline fixtures only. The fixture manager supports Health and Get on a private directory.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\Message-Integrity.ps1"
$validator = Join-Path $PSScriptRoot '..\Test-ProjectRoomMessagingReadiness.ps1'
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
$root = Join-Path $temp ('byh-stages-'+[guid]::NewGuid().ToString('N'))
$room = 'Jean Wright'
$task = '11111111-1111-4111-8111-111111111111'
$other = '22222222-2222-4222-8222-222222222222'
$dispatcher = '33333333-3333-4333-8333-333333333333'
$machine = $env:COMPUTERNAME
$completed = '2026-12-26T22:17:00.0000000Z'
$id = 'synthetic-readiness-001'
$route = "| $room | jean-wright | $task | Route |"
$passed = 0
$params = @{
    ProjectRoom=$room; TaskId=$task; ReadmePath=(Join-Path $root 'README.md')
    RegistryPath=(Join-Path $root 'registry.md'); RoutingMapPath=(Join-Path $root 'routing.md')
    ClientConfigPath=(Join-Path $root 'client.json'); ManifestPath=(Join-Path $root 'manifest.json')
    QueuePath=$root; ManageToolPath=(Join-Path $PSScriptRoot 'ReadinessFixtureManager.ps1')
}
function Save-Json($Path,$Data) {
    [IO.File]::WriteAllText($Path,($Data | ConvertTo-Json -Depth 24),[Text.UTF8Encoding]::new($false))
}
function Invoke-Fixture([string]$Name,[scriptblock]$Edit={},[string]$Failure='', [switch]$Final,[switch]$Local,[switch]$RequireRemote,[switch]$Isolated) {
    $sourceMachine = if ($Local) { $machine } else { 'OTHERPC' }
    $sender = [ordered]@{project_room='Create PR';task_id=$other;machine=$sourceMachine}
    $owner = [ordered]@{project_room=$room;task_id=$task;machine=$machine}
    $worker = [ordered]@{project_room='PR Messaging Dispatcher';task_id=$dispatcher;machine=$machine}
    $client = @{machine=$machine;queue_path=$root;registrations=@(@{project_room=$room;task_id=$task})}
    $record = [ordered]@{
        message_id=$id;dispatch_id='dispatch-1';message_type='status';authoritative=$true
        source=$sender;destination=$owner;references=@()
        authorization=@{business_action_authorized=$false}
        payload=[ordered]@{synthetic_test=$true;business_action_authorized=$false;business_action_performed=$false}
        state='Completed';attempt_count=1;attempts=@(@{attempt_id='try1';outcome='Delivered'})
        result=@{state='Completed';machine=$machine;completed_at_utc=$completed;data=@{business_action_performed=$false}}
        events=@(@{event='Created';actor=$sender},@{event='DeliveryAttemptStarted';actor=$worker;detail='try1'},
            @{event='Accepted';actor=$owner},@{event='ProcessingStarted';actor=$owner},@{event='FinalResult';actor=$owner})
    }
    $record.payload_hash=(Get-PrMessageHashEvidence $record).default_hash
    $record.receipt=@{message_id=$id;dispatch_id='dispatch-1';payload_hash=$record.payload_hash;
        accepted_at_utc='2026-12-26T22:16:00Z';project_room=$room;task_id=$task;machine=$machine}
    $proof = @{
        status='validation_ready';lifecycle_completed_at_utc=$completed;machine_registration_verified_at_utc=$completed
        host_access_verified_at_utc=$completed;validation_message_id=$id;notification_count=1
        validation_payload_hash=$record.payload_hash;validation_attempt_id='try1';manual_intervention=$false
        dispatcher_task_id=$dispatcher;dispatcher_automation_id='local-dispatcher'
    }
    if (!$Local) { $proof.cross_machine_source=$sourceMachine }
    if ($Final) { $proof.status='ready' }
    $manifest = @{schema_version=2;skill='jean-wright';project_room=$room;task_id=$task;execution_machine=$machine;
        dispatchable=[bool]$Final;messaging_readiness=$proof}
    $routing = $route
    $options=@{}
    if ($Isolated) {
        $sender.project_room='PR Messaging Dispatcher'
        $attempt='lt-'+('b'*32)
        $record.max_attempts=1
        $record.authorization.authorized_by='Wes'
        $record.dispatch_id=$record.receipt.dispatch_id=$id
        $record.payload.validation_message_id=$id
        $record.payload_hash=(Get-PrMessageHashEvidence $record).default_hash
        $proof.validation_payload_hash=$record.receipt.payload_hash=$record.payload_hash
        $record.result.data.message_id=$id
        $record.result.data.payload_hash=$record.payload_hash
        $record.attempts[0].transport_owner='fixture-worker'
        $record.attempts[0].transport_generation='0.4.0'
        $record.attempts[0].attempt_id=$record.events[1].detail=$proof.validation_attempt_id=$attempt
        $proof.dispatcher_automation_id=$null
        $proof.transport_kind='deterministic_windows_worker'
        $proof.dispatcher_worker_task_name="BYH PR Messaging Worker - $machine"
        $summary=@{
            schema_version=1;notification_count=1;accepted=$false;delivery_verified=$false
            status='QueuedAwaitingReceipt';message_id=$id;dispatch_id=$id;payload_hash=$record.payload_hash
            attempt_id=$attempt;transport_owner='fixture-worker';transport_generation='0.4.0'
            destination_task_id=$task;machine=$machine;dispatcher_task_id=$dispatcher;queue_message_id=$other
        }
        $files=@{
            claim_sha256='claim.json';guard_sha256='guard.json';journal_sha256='journal.json'
            marker_sha256="submissions\$id--$attempt.json";result_sha256='last-cli-result.json'
        }
        [void][IO.Directory]::CreateDirectory("$root\submissions")
        foreach ($key in $files.Keys) {
            $path=Join-Path $root $files[$key]
            Save-Json $path @{fixture=$key}
            $summary[$key]=(Get-FileHash -LiteralPath $path).Hash
        }
        $options=@{WorkerEvidencePath="$root\worker.json";UnattendedVerified=$true}
    }
    . $Edit
    if ($options.WorkerEvidencePath) {
        Save-Json $options.WorkerEvidencePath $summary
        if (!$options.ExpectedWorkerEvidenceHash) {
            $options.ExpectedWorkerEvidenceHash=(Get-FileHash -LiteralPath $options.WorkerEvidencePath).Hash
        }
    }
    [IO.File]::WriteAllText($params.RoutingMapPath,$routing)
    Save-Json $params.ClientConfigPath $client
    Save-Json $params.ManifestPath $manifest
    Save-Json (Join-Path $root 'record.json') $record
    $stage = if ($Final) { 'Final' } else { 'PrePromotion' }
    $response = & $validator @params @options -Stage $stage -RequireCrossMachine:$RequireRemote
    $exit = $LASTEXITCODE
    $data = $response | ConvertFrom-Json
    $failedChecks = @($data.checks | Where-Object { !$_.passed } | ForEach-Object { $_.name })
    if ($data.stage -cne $stage -or $exit -ne [int][bool]$Failure -or
        $data.cross_machine_evidence -ne (!$Local -and !$Failure) -or
        $data.ready -ne ($Final -and !$Failure) -or $data.promotion_eligible -ne (!$Final -and !$Failure) -or
        ($Failure -and $Failure -cnotin $failedChecks) -or (!$Failure -and $failedChecks.Count)) {
        throw "$Name returned exit=$exit, ready=$($data.ready), promotion_eligible=$($data.promotion_eligible), failed=$failedChecks"
    }
    $script:passed++
}

[void][IO.Directory]::CreateDirectory($root)
try {
    [IO.File]::WriteAllText($params.ReadmePath,"$room $task")
    [IO.File]::WriteAllText($params.RegistryPath,"## Jean Wright / Office Assistant`nTask $task`n")
    Invoke-Fixture 'pending can qualify without declaring production' -RequireRemote
    Invoke-Fixture 'final can pass with same proof' -Final -RequireRemote
    Invoke-Fixture 'local only' -Local
    Invoke-Fixture 'local cannot prove remote' -Local -RequireRemote -Failure origin_evidence
    Invoke-Fixture 'no premature flag' { $manifest.dispatchable=$true } dispatchable_declared
    Invoke-Fixture 'final requires enabled declaration' { $manifest.dispatchable=$false } dispatchable_declared -Final
    Invoke-Fixture 'pending is not validation ready' { $proof.status='pending' } readiness_status
    Invoke-Fixture 'string flag' { $manifest.dispatchable='false' } dispatchable_declared
    Invoke-Fixture 'missing origin even without switch' { $proof.Remove('cross_machine_source') } origin_evidence
    Invoke-Fixture 'wrong source' { $proof.cross_machine_source='WRONG' } origin_evidence
    Invoke-Fixture 'manual handoff' { $proof.manual_intervention=$true } origin_evidence
    Invoke-Fixture 'unknown intervention' { $proof.manual_intervention=$null } origin_evidence
    Invoke-Fixture 'different dispatcher' { $worker.task_id=$other } origin_evidence
    Invoke-Fixture 'no scheduler evidence' { $proof.dispatcher_automation_id=$null } origin_evidence
    Invoke-Fixture 'conflicting transport evidence' { $proof.transport_kind='deterministic_windows_worker'
        $proof.dispatcher_worker_task_name="BYH PR Messaging Worker - $machine" } origin_evidence
    Invoke-Fixture 'worker without model heartbeat' { $proof.dispatcher_automation_id=$null
        $proof.transport_kind='deterministic_windows_worker';$proof.dispatcher_worker_task_name="BYH PR Messaging Worker - $machine" }
    Invoke-Fixture 'conflicting local room' { $client.registrations+=@(@{project_room=$room;task_id=$other}) } machine_registration
    Invoke-Fixture 'conflicting local task' { $client.registrations+=@(@{project_room='Other';task_id=$task}) } machine_registration
    Invoke-Fixture 'wrong registered queue' { $client.queue_path='elsewhere' } client_machine
    Invoke-Fixture 'wrong registration schema' { $client.registrations=$client.registrations[0] } read_sources
    Invoke-Fixture 'conflicting route' { $routing+="`n| Other | other | $task |" } routing_task_id
    Invoke-Fixture 'task only in notes' { $routing="| Jean Wright | jean-wright | pending | $task |" } routing_task_id
    Invoke-Fixture 'forged receipt' { $record.receipt.payload_hash='0'*64 } synthetic_lifecycle
    Invoke-Fixture 'wrong dispatch' { $record.receipt.dispatch_id='other-id' } synthetic_lifecycle
    Invoke-Fixture 'missing dispatch' { $record.receipt.dispatch_id=$null;$record.dispatch_id=$null } synthetic_lifecycle
    Invoke-Fixture 'contradictory terminal evidence' { $record.result.data.payload_hash='0'*64 } synthetic_lifecycle
    Invoke-Fixture 'wrong message' { $record.message_id='other-id' } synthetic_lifecycle
    Invoke-Fixture 'changed hash' { $record.payload.extra='drift' } synthetic_lifecycle
    Invoke-Fixture 'missing attempt event' { $record.events=$record.events[0,2,3,4] } synthetic_lifecycle
    Invoke-Fixture 'wrong owner' { $record.events[2].actor=$sender } synthetic_lifecycle
    Invoke-Fixture 'out of order' { $record.events=$record.events[0,1,3,2,4] } synthetic_lifecycle
    Invoke-Fixture 'business work' { $record.result.data.business_action_performed=$true } synthetic_lifecycle
    Invoke-Fixture 'isolated worker proof supports review' -Isolated -RequireRemote
    Invoke-Fixture 'same isolated proof supports final' -Isolated -RequireRemote -Final
    Invoke-Fixture 'no remote requirement' -Isolated -Failure unattended_verified
    Invoke-Fixture 'missing operator attestation' { $options.UnattendedVerified=$false } unattended_verified -Isolated -RequireRemote
    Invoke-Fixture 'legacy record cannot claim isolated verification' { $options.RequireIsolatedWorkerEvidence=$true } isolated_worker_evidence -RequireRemote
    $reject=@{Failure='isolated_worker_evidence';Isolated=$true;RequireRemote=$true}
    Invoke-Fixture 'cannot opt out' { $options=@{} } @reject
    Invoke-Fixture 'mismatched report hash' { $options.ExpectedWorkerEvidenceHash='0'*64 } @reject
    Invoke-Fixture 'wrong transport owner' { $summary.transport_owner='other' } @reject
    Invoke-Fixture 'wrong dispatcher' { $summary.dispatcher_task_id=$task } @reject
    Invoke-Fixture 'bad queue id' { $summary.queue_message_id='unknown' } @reject
    Invoke-Fixture 'attempt proof required' { $proof.Remove('validation_attempt_id') } @reject
    Invoke-Fixture 'result must name original' { $record.result.data.Remove('message_id') } @reject
    Invoke-Fixture 'result must match digest' { $record.result.data.Remove('payload_hash') } @reject
    Invoke-Fixture 'notification count is numeric' { $summary.notification_count='1' } @reject
    Invoke-Fixture 'premature acceptance' { $summary.accepted=$true } @reject
    Invoke-Fixture 'premature delivery' { $summary.delivery_verified=$true } @reject
    Invoke-Fixture 'worker status must be exact' { $summary.status='Completed' } @reject
    foreach ($field in 'claim_sha256','guard_sha256','journal_sha256','marker_sha256','result_sha256') {
        Invoke-Fixture "changed $field" { Save-Json (Join-Path $root $files[$field]) @{changed=$true} } @reject -Final
    }
    "Passed $passed readiness stage cases"
} finally {
    $full = [IO.Path]::GetFullPath($root)
    if ($full.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -and
        [IO.Path]::GetFileName($full) -cmatch '^byh-stages-[a-f0-9]{32}$' -and [IO.Directory]::Exists($full)) {
        [IO.Directory]::Delete($full,$true)
    }
}
