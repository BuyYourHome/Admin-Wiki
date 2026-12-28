# Offline only. All rooms, machines, registrations, messages and attempts are fictional.
$ErrorActionPreference='Stop'
$tools=Split-Path -Parent $PSScriptRoot
. "$tools\low-token\Common.ps1"
. "$tools\release\RoomValidation.ps1"

$health='{"available":true,"host":"WES-VIDEOEDITOR","queue_path":"\\\\WES-VIDEOEDITOR\\BYH-PRMessaging$","total_messages":5,"checked_at_utc":"2026-01-01T00:01:00.1234567Z"}' | ConvertFrom-Json
$result=Get-PrValidationHealth $health
if (!$result.passed -or $result.verified_utc -cne '2026-01-01T00:01:00.1234567Z') { throw 'Health UTC round trip failed' }
foreach ($field in $health.PSObject.Properties.Name) {
    $bad=$health.PSObject.Copy()
    $bad.$field=$null
    $test=Get-PrValidationHealth $bad
    if ($test.passed -or $test.verified_utc -or $test.fields.$field -or
        @($test.fields.PSObject.Properties | Where-Object Value -EQ $false).Count -ne 1) { throw "Missing field not isolated: $field" }
}
foreach ($badTime in '2026-01-01T00:01:00','2026-01-01T00:01:00-05:00','2026-02-31T00:01:00Z',[datetime]::SpecifyKind([datetime]::UtcNow,'Unspecified')) {
    if (ConvertTo-PrValidationUtc $badTime) { throw 'Accepted invalid or ambiguous UTC evidence' }
}
'PASS sanitized Health field checks and UTC evidence.'

function New-RoomValidationFixture {
    $source=[pscustomobject]@{
        project_room='PR Messaging Dispatcher'; task_id='11111111-1111-4111-8111-111111111111'; machine='LAB-SOURCE'
    }
    $destination=[pscustomobject]@{
        project_room='Fixture Archive'; task_id='22222222-2222-4222-8222-222222222222'; machine='LAB-TARGET'
    }
    $dispatcher='33333333-3333-4333-8333-333333333333'
    $other=[pscustomobject]@{
        project_room='Fixture Calendar'; task_id='44444444-4444-4444-8444-444444444444'; machine='LAB-TARGET'
    }
    $id='test-lab-archive-001'
    $utc='2026-01-01T00:02:00.0000000Z'
    # Independent object copies let cases change a record without changing trusted inputs.
    $target=[pscustomobject]@{
        schema_version=1; message_id=$id; dispatch_id=$id; message_type='status'; parent_message_id=$null
        source=$source.PSObject.Copy(); destination=$destination.PSObject.Copy(); references=@()
        authorization=[pscustomobject]@{authorized_by='Wes'; instruction='Synthetic status only'; business_action_authorized=$false}
        payload=[pscustomobject]@{synthetic_test=$true; validation_message_id=$id; business_action_authorized=$false; business_action_performed=$false}
        payload_hash=''; authoritative=$true; state='Queued'; created_at_utc=$utc; updated_at_utc=$utc
        max_attempts=1; attempt_count=0; attempts=@(); receipt=$null; result=$null; status_updates=@()
        events=@([pscustomobject]@{event='Created'; actor=$source.PSObject.Copy(); at_utc=$utc})
    }
    $target.payload_hash=Get-LtPayloadHash $target
    $manifest=[pscustomobject]@{
        schema_version=2; project_room=$destination.project_room; task_id=$destination.task_id
        skill='fixture-archive'; execution_machine=$destination.machine; accepted_message_types=@('status'); dispatchable=$false
        messaging_readiness=[pscustomobject]@{
            status='validation_ready'; validation_message_id=$id; validation_payload_hash=$target.payload_hash
            machine_registration_verified_at_utc='2026-01-01T00:00:00Z'; host_access_verified_at_utc='2026-01-01T00:01:00Z'
            transport_kind='deterministic_windows_worker'; dispatcher_worker_task_name='BYH PR Messaging Worker - LAB-TARGET'
            dispatcher_task_id=$dispatcher; dispatcher_automation_id=$null; cross_machine_source=$source.machine
            manual_intervention=$null; lifecycle_completed_at_utc=$null; notification_count=0
        }
    }
    $pending=$target.PSObject.Copy()
    $pending.message_id='calendar-prior'; $pending.dispatch_id=$pending.message_id; $pending.destination=$other
    $pending.payload=[pscustomobject]@{fixture='earlier calendar item'}
    $pending.state='Delivery Attempted'; $pending.attempt_count=1
    $pending.attempts=@([pscustomobject]@{attempt_id='lt-calendar'; transport_owner='lab-worker'; outcome='Pending'})
    $pending.payload_hash=Get-LtPayloadHash $pending
    $history=[pscustomobject]@{
        message_id='archive-previous'; dispatch_id='archive-previous'; destination_task_id=$destination.task_id
        payload_hash='b'*64; attempt_id='lt-previous'; phase='closed'; outcome='Delivered'
    }
    $open=[pscustomobject]@{
        message_id=$pending.message_id; dispatch_id=$pending.dispatch_id; destination_task_id=$other.task_id
        payload_hash=$pending.payload_hash; attempt_id='lt-calendar'; phase='submitted'; outcome='QueuedAwaitingReceipt'
    }
    @{
        Source=$source; Destination=$destination; DispatcherTaskId=$dispatcher; MessageId=$id; PayloadHash=$target.payload_hash
        Client=[pscustomobject]@{schema_version=1; machine=$destination.machine; registrations=@($destination.PSObject.Copy())}
        Manifests=@($manifest); Records=@($target,$pending); JournalEntries=@($history,$open)
    }
}

function Test-RoomScopeCase([string]$Label,[scriptblock]$Change,[string]$ExpectedFailure) {
    $p=New-RoomValidationFixture
    if ($Change) { & $Change $p }
    $before=Get-LtVersion $p
    $failure=$null
    try { $result=Get-PrValidationScope @p } catch { $failure=$_.Exception.Message }
    if ($before -cne (Get-LtVersion $p)) { throw "Inputs changed in $Label" }
    if ($ExpectedFailure) {
        if ($failure -cne $ExpectedFailure) { throw "Unexpected result in $Label [$failure]" }
        return
    }
    if ($failure) { throw "$Label failed [$failure]" }
    if (@($result).Count -ne 1 -or $result.Approved -isnot [bool] -or $result.Approved -or
        $result.DispatcherTaskId -cne $p.DispatcherTaskId -or $result.Candidate.message_id -cne $p.MessageId -or
        $result.RecordVersion -cne (Get-LtVersion $p.Records[0]) -or $result.ConfigHash -cne (Get-LtConfigHash $p.Client $p.Manifests) -or
        $result.RecoveryEntries -isnot [array] -or $result.RecoveryEntries.Count -or
        $result.RecoveryRecords -isnot [array] -or $result.RecoveryRecords.Count) { throw "Unexpected scope in $Label" }
}

Test-RoomScopeCase 'one registration with closed history and unrelated open work'
Test-RoomScopeCase 'no local history and unrelated unjournaled attempt' { param($p) $p.JournalEntries=@() }
Test-RoomScopeCase 'same recipient local uncertainty' { param($p)
    $p.JournalEntries[0].phase='unresolved'; $p.JournalEntries[0].outcome='DeliveryAmbiguous'
} 'Missing journal identity or prior validation evidence'
Test-RoomScopeCase 'same recipient central uncertainty' { param($p)
    $p.Records[1].destination=$p.Destination.PSObject.Copy()
    $p.Records[1].payload_hash=Get-LtPayloadHash $p.Records[1]
    $p.JournalEntries=@()
} 'Validation ineligible: DestinationOutstanding'
Test-RoomScopeCase 'prior dispatch alias' { param($p) $p.JournalEntries[0].dispatch_id=$p.MessageId } 'Missing journal identity or prior validation evidence'
Test-RoomScopeCase 'prior payload alias' { param($p) $p.JournalEntries[0].payload_hash=$p.PayloadHash } 'Missing journal identity or prior validation evidence'
Test-RoomScopeCase 'central dispatch alias' { param($p) $p.Records[1].dispatch_id=$p.MessageId } 'Missing or conflicting validation identity'
Test-RoomScopeCase 'duplicate registration' { param($p) $p.Client.registrations+=$p.Destination } 'Missing or conflicting validation route'
Test-RoomScopeCase 'wrong origin' { param($p) $p.Records[0].source.machine='LAB-OTHER' } 'Unexpected validation origin'
Test-RoomScopeCase 'wrong recipient machine' { param($p) $p.Records[0].destination.machine='LAB-OTHER' } 'Conflicting validation destination'
Test-RoomScopeCase 'wrong manifest machine' { param($p) $p.Manifests[0].execution_machine='LAB-OTHER' } 'Expected a disabled validation manifest'
Test-RoomScopeCase 'local-only route' { param($p) $p.Source.machine=$p.Destination.machine } 'Require separate dispatcher and recipient identities and complete inventories'
'PASS independent cross-machine fixture. Closed history preserved, unrelated recovery excluded, conflicting evidence refused.'

function Test-ClaimBoundary([string]$Label,[scriptblock]$Pre,[scriptblock]$Post,[string]$Expected) {
    $p=New-RoomValidationFixture
    $scope=Get-PrValidationScope @p
    $owner=[pscustomobject]@{ owner='lab-worker'; generation='test-1'; mode='Live'; task_id=$p.DispatcherTaskId; machine=$p.Destination.machine; sid='fixture-sid' }
    $cfg=[pscustomobject]@{owner='lab-worker'; generation='test-1'; dispatcher_task_id=$p.DispatcherTaskId; expected_machine=$p.Destination.machine; expected_sid='fixture-sid'}
    $id='lt-' + ('a'*32)
    $e=[pscustomobject]@{used=$false; records=$p.Records; journal=$p.JournalEntries; markers=@(); results=@(); holds=@(); spool=@()}
    $failed=$null
    if ($Pre) { . $Pre }
    try {
        $plan=New-PrValidationClaimPlan -Scope $scope -Owner $owner -AttemptId $id -Evidence $e -Config $cfg
        if ($plan.Approved -or $plan.MessageId -cne $p.MessageId -or $plan.ExpectedHash -cne $p.PayloadHash) {
            throw 'Unexpected validation plan'
        }
        # Simulate the manager response, separately read back the same record.
        $utc='2026-01-01T00:03:00.0000000Z'
        $claim=$p.Records[0].PSObject.Copy()
        $claim.state='Delivery Attempted'; $claim.updated_at_utc=$utc; $claim.attempt_count=1
        $claim.attempts=@([pscustomobject]@{
            attempt_id=$id; started_at_utc=$utc; completed_at_utc=$null; outcome='Pending'; detail=$null
            transport_owner=$owner.owner; transport_generation=$owner.generation
        })
        $actor=[pscustomobject]@{project_room='PR Messaging Dispatcher';task_id=$owner.task_id;machine=$owner.machine}
        $claim.events+=@([pscustomobject]@{event='DeliveryAttemptStarted';actor=$actor;detail=$id;at_utc=$utc})
        $response=[pscustomobject]@{claimed=$true;idempotent=$false;may_submit=$true;attempt_id=$id;record=$claim}
        $readback=@($claim.PSObject.Copy(), $p.Records[1])
        if ($Post) { . $Post }
        $before=Get-LtVersion @($plan,$owner,$response,$readback,$p)
        Assert-PrValidationClaim $plan $owner $response $readback $p.Client $p.Manifests
        if ($before -cne (Get-LtVersion @($plan,$owner,$response,$readback,$p))) { throw 'Validation modified evidence' }
    } catch { $failed=$_.Exception.Message }
    if ($Expected -and $failed -cne $Expected) { throw "$Label expected [$Expected], got [$failed]" }
    if (!$Expected -and $failed) { throw "$Label failed [$failed]" }
}
Test-ClaimBoundary 'sole eligible status'
Test-ClaimBoundary 'wrong host account' { $owner.sid='other' } -Expected 'Changed scope, owner or attempt identity'
Test-ClaimBoundary 'prior guard' { $e.used=$true } -Expected 'Missing or spent validation guard'
Test-ClaimBoundary 'spool alias' { $e.spool=@([pscustomobject]@{message_id='different';dispatch_id=$p.MessageId}) } -Expected 'Prior validation evidence in spool'
Test-ClaimBoundary 'held' { $e.holds=@([pscustomobject]@{message_id='other';attempt_id='old';task_id=$p.Destination.task_id;project_room=$p.Destination.project_room}) } -Expected 'Destination hold or incomplete hold'
Test-ClaimBoundary 'marker alias' { $e.markers=@([pscustomobject]@{message_id=$p.MessageId;attempt_id='old'}) } -Expected 'Prior validation evidence in markers'
Test-ClaimBoundary 'new journal row' { $e.journal+=@($e.journal[0]) } -Expected 'Journal changed before claim'
Test-ClaimBoundary 'unknown inventory' { $e.results=$null } -Expected 'Missing validation inventory: results'
Test-ClaimBoundary 'repeated attempt' { $e.records[1].attempts[0].attempt_id=$id } -Expected 'Unknown or reused attempt'
Test-ClaimBoundary 'hold before claim' { $e.records[1].destination=$p.Destination } -Expected 'Competing attempt or validation alias before claim'
Test-ClaimBoundary 'hold after claim' -Post { $readback[1].destination=$p.Destination } -Expected 'Competing attempt or validation alias after claim'
Test-ClaimBoundary 'changed registration' -Post { $p.Client.machine='OTHER' } -Expected 'Uncertain or repeated claim, owner or registration changed'
Test-ClaimBoundary 'prior claim' -Post { $response.idempotent=$true } -Expected 'Uncertain or repeated claim, owner or registration changed'
Test-ClaimBoundary 'wrong owner' -Post { $claim.attempts[0].transport_owner='other' } -Expected 'Unexpected claimed validation record'
Test-ClaimBoundary 'changed event' -Post { $claim.events[1].actor.task_id=$p.Source.task_id } -Expected 'Unexpected claimed validation record'
Test-ClaimBoundary 'changed dispatch' -Post { $claim.dispatch_id='other' } -Expected 'Unexpected claimed validation record'
Test-ClaimBoundary 'unexpected receipt' -Post { $claim.receipt=[pscustomobject]@{state='Accepted'} } -Expected 'Claim changed unrelated record fields'
Test-ClaimBoundary 'readback changed' -Post { $readback[0].state='Accepted' } -Expected 'Claim readback mismatch'
'PASS isolated pre-claim and post-claim checks. Synthetic inputs only.'
