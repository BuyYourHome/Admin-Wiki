# Offline only. Read checkout manifests and build new in-memory inputs per case.
$ErrorActionPreference = 'Stop'
$tools = Split-Path -Parent $PSScriptRoot
. "$tools\low-token\Common.ps1"
. "$tools\release\StudioValidationScope.ps1"

function New-ScopeRecord($Key,$Destination,$State='Queued') {
    $source = [pscustomobject]@{
        project_room='PR Messaging Dispatcher'; task_id='01a05d0c-8031-7d92-9474-ab2330008ddb'; machine='WES-VIDEOEDITOR'
    }
    $utc = '2026-12-27T21:00:00.0000000Z'
    $row = [pscustomobject]@{
        schema_version=1; message_id=$Key; dispatch_id=$Key; message_type='status'; parent_message_id=$null
        source=$source; destination=$Destination; references=@()
        authorization=[pscustomobject]@{authorized_by='Wes'; instruction='Synthetic status only'; business_action_authorized=$false}
        payload=[pscustomobject]@{synthetic_test=$true; business_action_authorized=$false; business_action_performed=$false; validation_message_id=$Key}
        payload_hash=''; state=$State; authoritative=$true; created_at_utc=$utc; updated_at_utc=$utc
        max_attempts=1; attempt_count=0; attempts=@(); status_updates=@(); receipt=$null; result=$null
        events=@([pscustomobject]@{event='Created'; at_utc=$utc; actor=$source; detail='Durable message created before task notification.'})
    }
    if ($State -cne 'Queued') {
        $outcome = if ($State -ceq 'Delivery Ambiguous') { 'DeliveryAmbiguous' } else { 'Pending' }
        $row.attempt_count=1
        $row.attempts=@([pscustomobject]@{attempt_id="lt-$Key"; transport_owner='low-token-wesstudio'; outcome=$outcome})
    }
    $row.payload_hash=Get-LtPayloadHash $row
    $row
}

function New-OfflineManagerRecord($Message) {
    # Exercise the real serializer without running the manager's entry point.
    $names = 'Get-UtcTimestamp','ConvertFrom-RequiredJson','Get-Sha256','Get-PayloadHash','New-MessageRecord'
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile("$tools\Manage-ProjectRoomMessage.ps1",[ref]$null,[ref]$errors)
    if ($errors.Count) { throw 'Manager syntax error' }
    foreach ($name in $names) {
        $def = @($ast.EndBlock.Statements | Where-Object {
            $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name
        })
        if ($def.Count -ne 1) { throw "Expected one manager definition for $name" }
        . ([scriptblock]::Create($def[0].Extent.Text))
    }
    $MessageId=$Message.message_id; $DispatchId=$Message.dispatch_id; $MessageType=$Message.message_type
    $ParentMessageId=$Message.parent_message_id; $MaxAttempts=$Message.max_attempts
    $SourceProjectRoom=$Message.source.project_room; $SourceTaskId=$Message.source.task_id; $SourceMachine=$Message.source.machine
    $DestinationProjectRoom=$Message.destination.project_room; $DestinationTaskId=$Message.destination.task_id
    $DestinationMachine=$Message.destination.machine
    $AuthorizationJson=ConvertTo-Json -InputObject $Message.authorization -Compress
    $ReferencesJson=ConvertTo-Json -InputObject $Message.references -Compress
    $PayloadJson=ConvertTo-Json -InputObject $Message.payload -Compress
    New-MessageRecord
}

function Test-ScopeCase([string]$Label,[scriptblock]$Change,$Draft) {
    $id='test-wve-jean-validation-offline'
    $manifests=@(foreach ($name in 'bathroom-fixtures','codex-environment','create-pr','smart-house','jean-wright') {
        Read-LtJson "$tools\..\..\config\pr-messaging-manifests\$name.json"
    })
    $proof=$manifests[4].messaging_readiness
    $proof.status='validation_ready'; $proof.validation_message_id=$id
    $proof.machine_registration_verified_at_utc='2026-12-27T20:00:00.0000000Z'
    $proof.host_access_verified_at_utc='2026-12-27T20:01:00.0000000Z'
    $proof.cross_machine_source='WES-VIDEOEDITOR'
    $proof | Add-Member -NotePropertyMembers @{
        transport_kind='deterministic_windows_worker'; dispatcher_worker_task_name='BYH PR Messaging Worker - WESSTUDIO'
    }
    $pins=@(foreach ($m in $manifests) {
        [pscustomobject]@{project_room=$m.project_room; task_id=$m.task_id; machine=$m.execution_machine}
    })
    $cfg=[pscustomobject]@{
        schema_version=1; release='0.4.13'; expected_machine='WESSTUDIO'; owner='low-token-wesstudio'; generation='0.4.0'
        dispatcher_task_id='01a06337-1b59-7dc2-9586-6660eb7b5da7'; adapter_kind='CodexQueue'; destinations=$pins[2,0,1,3]
    }
    $client=[pscustomobject]@{schema_version=1; machine='WESSTUDIO'; registrations=$pins}
    $target=New-ScopeRecord $id $pins[4]
    $hash=$target.payload_hash
    $proof | Add-Member -NotePropertyName validation_payload_hash -NotePropertyValue $hash
    if ($Draft) {
        $manifests[4]=$Draft.proposed_manifest_lf | ConvertFrom-Json
        $proof=$manifests[4].messaging_readiness
        $id=$Draft.validation_message_id
        $hash=$Draft.validation_payload_hash
        $target=New-OfflineManagerRecord $Draft.proposed_message
        if ($target.payload_hash -cne $hash -or $target.payload.validation_message_id -cne $id -or
            $proof.validation_payload_hash -cne $hash -or $target.references.Count -ne 0) {
            throw 'Draft differs from manager serialization'
        }
    }
    $old=New-ScopeRecord 'old-smart-house-request' $pins[2] 'Delivery Ambiguous'
    $setup=New-ScopeRecord 'queued-setup' $pins[2]
    $setup.message_type='request'
    $setup.source=$pins[4]
    $setup.events[0].actor=$setup.source
    $setup.authorization | Add-Member scope 'CreateProjectRoom'
    $setup.payload=[pscustomobject]@{requested_operation='CreateProjectRoom';room_name='Development & QA'}
    $setup.payload_hash=Get-LtPayloadHash $setup
    $records=@($old, $target, (New-ScopeRecord 'unjournaled' $pins[0] 'Delivery Attempted'), $setup)
    $journal=@([pscustomobject]@{
        destination_task_id=$old.destination.task_id; message_id=$old.message_id; dispatch_id=$old.dispatch_id
        attempt_id=$old.attempts[0].attempt_id; phase='unresolved'; payload_hash=$old.payload_hash
    })
    if ($Change) { . $Change }
    $parameters=@{Config=$cfg; Client=$client; Manifests=$manifests; Records=$records; JournalEntries=$journal; MessageId=$id; PayloadHash=$hash}
    $before=Get-LtVersion $parameters
    $failure=$null
    try { $result=Get-StudioValidationScope @parameters } catch { $failure=$_ }
    if ($before -cne (Get-LtVersion $parameters)) { throw "Input changed in $Label" }
    if ($Change) {
        if (!$failure) { throw "Expected refusal for $Label" }
        return
    }
    if ($failure) { throw $failure }
    if (@($result).Count -ne 1 -or $result.Approved -isnot [bool] -or $result.Approved -or
        (Get-LtVersion $result.Candidate) -cne (Get-LtVersion $target) -or
        $result.RecoveryEntries -isnot [array] -or $result.RecoveryEntries.Count -or
        $result.RecoveryRecords -isnot [array] -or $result.RecoveryRecords.Count -or
        $result.Enrollment.config.destinations.Count -ne 5) { throw "Wrong scope in $Label" }
    if ((Get-LtVersion $result.Enrollment.config.destinations) -cne (Get-LtVersion $pins[2,0,1,3,4])) {
        throw 'The proposal must append Jean and preserve every prior pin in order'
    }
    if ($Draft) {
        $cfg | Add-Member expected_sid 'fixture-sid'
        $owner=[pscustomobject]@{owner=$cfg.owner;generation=$cfg.generation;sid=$cfg.expected_sid;machine=$cfg.expected_machine;task_id=$cfg.dispatcher_task_id;mode='Live'}
        $evidence=[pscustomobject]@{used=$false;records=$records;journal=$journal;holds=@();markers=@();results=@();spool=@()}
        $plan=New-PrValidationClaimPlan -Scope $result -Owner $owner -AttemptId ('lt-'+('e'*32)) -Config $cfg -Evidence $evidence
        if ($plan.Approved -or $plan.MessageId -cne $id -or $plan.ExpectedHash -cne $hash -or
            $plan.ExpectedVersion -cne (Get-LtVersion $target)) { throw 'Unexpected Jean claim plan' }
    }
}

$draft=& "$tools\release\Preview-StudioValidation.ps1" -IncludeDraft
if ($draft.approved -ne $false -or $draft.reserved -ne $false -or
    $draft.candidate_lf -cne '56f9b8fff09b57bb84c2f1c0b364521ac0cfccb43a3f82eac31ff89a306a1f81' -or
    $draft.candidate_crlf -cne 'e55e8cdb4c6a57fbd5a02483a1250f85974cfb10cc5443e144d1b449d23242ec') {
    throw 'Unexpected Jean draft or approval flag'
}
Test-ScopeCase 'reviewed draft through manager serializer' -Draft $draft
Test-ScopeCase 'changed validation hash in manifest' { $proof.validation_payload_hash='a'*64 } -Draft $draft
Test-ScopeCase 'missing validation hash' { $proof.PSObject.Properties.Remove('validation_payload_hash') } -Draft $draft
Test-ScopeCase 'empty validation hash' { $proof.validation_payload_hash='' } -Draft $draft
Test-ScopeCase 'changed routing IDs but same immutable payload' {
    $id='different-review-id'
    $target.message_id=$id; $target.dispatch_id=$id; $proof.validation_message_id=$id
} -Draft $draft
Test-ScopeCase 'isolated proposal'
Test-ScopeCase 'changed original pin' { $cfg.destinations[0].task_id='11111111-1111-4111-8111-111111111111' }
Test-ScopeCase 'setup task as validation' { $id=$setup.message_id; $hash=$setup.payload_hash; $proof.validation_message_id=$id }
Test-ScopeCase 'missing' { $records=$records[0,2,3] }
Test-ScopeCase 'duplicate' { $records += $target }
Test-ScopeCase 'aliased dispatch' { $records[3].dispatch_id=$id }
Test-ScopeCase 'journal alias' { $journal[0].message_id=$id }
Test-ScopeCase 'prior journal history' { $journal[0].destination_task_id=$pins[4].task_id; $journal[0].phase='closed' }
Test-ScopeCase 'same payload with a different ID' {
    $alias=New-ScopeRecord 'alias-jean' $pins[4]
    $alias.payload=$target.payload; $alias.payload_hash=Get-LtPayloadHash $alias
    if ($alias.payload_hash -cne $hash) { throw 'Alias fixture must preserve the original payload' }
    $records += $alias
}
Test-ScopeCase 'same destination pending' {
    $pending=New-ScopeRecord 'pending-jean' $pins[4] 'Delivery Attempted'
    $pending.authorization.instruction='Earlier, unrelated validation'
    $pending.payload_hash=Get-LtPayloadHash $pending
    $records += $pending
}
Test-ScopeCase 'already attempted' { $records[1]=New-ScopeRecord $id $pins[4] 'Delivery Ambiguous' }
Test-ScopeCase 'wrong expected hash' { $hash='0'*64 }
Test-ScopeCase 'tampered payload' { $target.payload.synthetic_test=$false }
Test-ScopeCase 'business authority' {
    $target.authorization.business_action_authorized=$true
    $hash=Get-LtPayloadHash $target
    $target.payload_hash=$hash
    $proof.validation_payload_hash=$hash
}
Test-ScopeCase 'pending manifest' { $proof.status='pending' }
Test-ScopeCase 'wrong validation ID' { $proof.validation_message_id='other-validation' }
Test-ScopeCase 'missing access evidence' { $proof.host_access_verified_at_utc=$null }
Test-ScopeCase 'prior notification' { $proof.notification_count=1 }
Test-ScopeCase 'wrong event actor' { $target.events[0].actor=$pins[2] }
Test-ScopeCase 'wrong dispatcher' { $cfg.dispatcher_task_id=$pins[0].task_id }
Test-ScopeCase 'manual intervention' { $proof.manual_intervention=$false }
Test-ScopeCase 'early enablement' { $manifests[4].dispatchable=$true }
Test-ScopeCase 'wider attempt budget' { $target.max_attempts=2 }
Test-ScopeCase 'malformed status' { $target.message_type=@('status') }
Test-ScopeCase 'false as text' {
    $target.payload.business_action_authorized='false'
    $hash=Get-LtPayloadHash $target
    $target.payload_hash=$hash
    $proof.validation_payload_hash=$hash
}
Test-ScopeCase 'duplicate registration' { $client.registrations += $pins[4] }
'PASS isolated Jean validation proposal, no recovery, no input changes and refusal of changed scope.'
