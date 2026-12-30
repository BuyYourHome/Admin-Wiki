# Offline validation shared by room-specific enrollment checks. Load low-token\Common.ps1 first.
# The caller supplies trusted endpoints and digest pins independently of the message.
# A passing check never authorizes enrollment, dispatch or changes to a live configuration.
function ConvertTo-PrValidationUtc($Value) {
    # Windows PowerShell 5.1 retains ISO text. PowerShell 7 can return a UTC DateTime.
    if ($Value -is [datetime] -and $Value.Kind -eq [DateTimeKind]::Utc) { return $Value.ToString('o') }
    if ($Value -is [datetimeoffset] -and $Value.Offset -eq [timespan]::Zero) { return $Value.UtcDateTime.ToString('o') }
    $instant = [DateTimeOffset]::MinValue
    if ($Value -is [string] -and $Value -cmatch '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,7})?(?:Z|\+00:00)\z' -and
        [DateTimeOffset]::TryParse($Value,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$instant)) {
        return $instant.UtcDateTime.ToString('o')
    }
}

# Consume an existing Health response. Never call the manager or emit record counts.
function Get-PrValidationHealth($Health) {
    if ($Health -isnot [pscustomobject]) { throw 'Expected one Health object' }
    $stamp=ConvertTo-PrValidationUtc $Health.checked_at_utc
    $fields=[ordered]@{
        available=($Health.available -is [bool] -and $Health.available)
        host=($Health.host -is [string] -and $Health.host -ceq 'WES-VIDEOEDITOR')
        queue_path=($Health.queue_path -is [string] -and $Health.queue_path -ceq '\\WES-VIDEOEDITOR\BYH-PRMessaging$')
        total_messages=(($Health.total_messages -is [int] -or $Health.total_messages -is [long]) -and $Health.total_messages -gt 0)
        checked_at_utc=($null -ne $stamp)
    }
    $passed=$false -notin $fields.Values
    [pscustomobject]@{passed=$passed; fields=[pscustomobject]$fields; verified_utc=if ($passed) { $stamp } else { $null }}
}

function Get-PrValidationScope {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Source,
        [Parameter(Mandatory)]$Destination,
        [Parameter(Mandatory)][string]$DispatcherTaskId,
        [Parameter(Mandatory)]$Client,
        [Parameter(Mandatory)]$Manifests,
        [Parameter(Mandatory)]$Records,
        [Parameter(Mandatory)][AllowEmptyCollection()]$JournalEntries,
        [Parameter(Mandatory)][string]$MessageId,
        [Parameter(Mandatory)][string]$PayloadHash
    )
    $ErrorActionPreference='Stop'
    foreach ($endpoint in $Source,$Destination) {
        if ($endpoint.task_id -isnot [string]) { throw 'Missing validation task' }
        Assert-LtUuid $endpoint.task_id
        if ($endpoint.machine -isnot [string] -or !$endpoint.machine.Trim() -or
            $endpoint.project_room -isnot [string] -or !$endpoint.project_room.Trim()) { throw 'Missing validation endpoint' }
    }
    Assert-LtUuid $DispatcherTaskId
    if ($Source.project_room -cne 'PR Messaging Dispatcher' -or $Source.machine -eq $Destination.machine -or
        $Source.task_id -eq $Destination.task_id -or $DispatcherTaskId -in $Destination.task_id,$Source.task_id -or
        $Records -isnot [array] -or $JournalEntries -isnot [array] -or $Manifests -isnot [array] -or
        $Client.registrations -isnot [array] -or $Client.machine -cne $Destination.machine) {
        throw 'Require separate dispatcher and recipient identities and complete inventories'
    }
    Assert-LtId $MessageId
    if ($MessageId -cnotmatch '^[A-Za-z0-9][A-Za-z0-9._-]{2,127}\z' -or
        $PayloadHash -cnotmatch '^[a-f0-9]{64}\z') { throw 'Expected exact validation ID and digest' }
    $routes=@{ registration=$Client.registrations; manifest=$Manifests }
    foreach ($kind in $routes.Keys) {
        $inventory=$routes[$kind]
        $bindings=@($inventory | Where-Object { $_.task_id -eq $Destination.task_id -or $_.project_room -eq $Destination.project_room })
        if ($bindings.Count -ne 1 -or $bindings[0].task_id -isnot [string] -or $bindings[0].project_room -isnot [string] -or
            $bindings[0].task_id -cne $Destination.task_id -or
            $bindings[0].project_room -cne $Destination.project_room) { throw 'Missing or conflicting validation route' }
        if ($kind -eq 'manifest') { $manifest=$bindings[0] }
    }
    if ($manifest.schema_version -ne 2 -or $manifest.execution_machine -cne $Destination.machine -or
        $manifest.dispatchable -isnot [bool] -or $manifest.dispatchable -or
        $manifest.messaging_readiness.status -cne 'validation_ready') { throw 'Expected a disabled validation manifest' }
    $proof = $manifest.messaging_readiness
    if ($proof.validation_message_id -cne $MessageId -or $proof.dispatcher_task_id -isnot [string] -or
        $proof.dispatcher_task_id -cne $DispatcherTaskId -or $proof.cross_machine_source -isnot [string] -or
        $proof.cross_machine_source -cne $Source.machine -or !$proof.PSObject.Properties['manual_intervention'] -or
        $null -ne $proof.manual_intervention -or !$proof.PSObject.Properties['lifecycle_completed_at_utc'] -or
        !(Test-LtEnrollmentTransport $proof $Destination.machine) -or $proof.transport_kind -cne 'deterministic_windows_worker' -or
        !$proof.PSObject.Properties['dispatcher_automation_id'] -or $null -ne $proof.dispatcher_automation_id -or
        $null -ne $proof.lifecycle_completed_at_utc -or
        $proof.validation_attempt_id -or $proof.accepted_at_utc -or $proof.processing_started_at_utc -or
        $proof.validation_message_id -isnot [string] -or
        $proof.validation_payload_hash -isnot [string] -or $proof.validation_payload_hash -cne $PayloadHash -or
        ($proof.notification_count -isnot [int] -and $proof.notification_count -isnot [long]) -or
        $proof.notification_count -ne 0) { throw 'Expected unused deterministic validation route' }
    foreach ($key in 'machine_registration_verified_at_utc','host_access_verified_at_utc') {
        if (!(ConvertTo-PrValidationUtc $proof.$key)) { throw "Missing UTC evidence for $key" }
    }
    # Check aliases before reducing the candidate set. Prior validation evidence
    # always blocks reuse. Completed, unrelated work belongs to the room's history.
    foreach ($entry in $JournalEntries) {
        if (!$entry.destination_task_id -or !$entry.message_id -or !$entry.attempt_id -or !$entry.phase -or
            ($entry.destination_task_id -eq $Destination.task_id -and
             ($entry.phase -cne 'closed' -or $entry.outcome -cnotin 'Delivered','NotClaimed','NotDelivered')) -or
            $entry.message_id -eq $MessageId -or
            $entry.dispatch_id -eq $MessageId -or $entry.payload_hash -eq $PayloadHash) {
            throw 'Missing journal identity or prior validation evidence'
        }
    }
    $matches = @(foreach ($row in $Records) {
        if (!$row.message_id -or !$row.destination.task_id) { throw 'Incomplete central inventory' }
        if ($row.message_id -eq $MessageId -or $row.dispatch_id -eq $MessageId -or $row.payload_hash -eq $PayloadHash) { $row }
        if (($row.destination.task_id -eq $Destination.task_id -or $row.destination.project_room -eq $Destination.project_room) -and
            ($row.destination.task_id -cne $Destination.task_id -or $row.destination.project_room -cne $Destination.project_room -or
             $row.destination.machine -cne $Destination.machine)) { throw 'Conflicting validation destination' }
    })
    if ($matches.Count -ne 1) { throw 'Missing or conflicting validation identity' }
    $record = $matches[0]
    # IDs are outside the manager's immutable hash. Require the reviewed
    # payload to bind this exact validation ID as well as both routing IDs.
    if ($record.payload.validation_message_id -isnot [string] -or
        $record.payload.validation_message_id -cne $MessageId) {
        throw 'Expected the validation ID in the immutable payload'
    }
    if ($record.schema_version -ne 1 -or $record.authoritative -isnot [bool] -or
        $record.source -isnot [pscustomobject] -or $record.destination -isnot [pscustomobject] -or
        $record.message_id -isnot [string] -or $record.dispatch_id -isnot [string] -or
        $record.message_type -isnot [string] -or $record.payload_hash -isnot [string] -or
        $record.payload -isnot [pscustomobject] -or $record.authorization -isnot [pscustomobject] -or
        $record.message_type -cne 'status' -or $record.parent_message_id -or $record.administrative_closure -or
        $record.references -isnot [array] -or $record.references.Count -or
        $record.status_updates -isnot [array] -or $record.status_updates.Count -or
        $record.attempts -isnot [array] -or $record.events -isnot [array] -or $record.events.Count -ne 1 -or
        $record.events[0].event -cne 'Created' -or $null -ne $record.receipt -or $null -ne $record.result -or
        ($record.attempt_count -isnot [int] -and $record.attempt_count -isnot [long]) -or
        ($record.max_attempts -isnot [int] -and $record.max_attempts -isnot [long])) {
        throw 'Require a pristine standalone status'
    }
    foreach ($actor in $record.source,$record.events[0].actor) {
        if ($actor.task_id -isnot [string] -or $actor.machine -isnot [string] -or $actor.project_room -isnot [string] -or
            $actor.project_room -cne 'PR Messaging Dispatcher' -or $actor.task_id -cne $Source.task_id -or
            $actor.machine -cne $Source.machine) { throw 'Unexpected validation origin' }
    }

    if ($record.message_id -cne $MessageId -or $record.dispatch_id -cne $MessageId -or
        $record.payload_hash -cne $PayloadHash -or (Get-LtPayloadHash $record) -cne $PayloadHash -or
        $record.destination.task_id -isnot [string] -or $record.destination.project_room -isnot [string] -or
        $record.destination.machine -isnot [string] -or $record.state -isnot [string] -or
        $record.destination.task_id -cne $Destination.task_id -or $record.destination.project_room -cne $Destination.project_room -or
        $record.destination.machine -cne $Destination.machine -or $record.state -cne 'Queued' -or
        !$record.created_at_utc -or $record.updated_at_utc -cne $record.created_at_utc -or
        $record.attempt_count -ne 0 -or $record.attempts.Count -or $record.max_attempts -ne 1 -or
        $record.authorization.authorized_by -isnot [string] -or $record.authorization.authorized_by -cne 'Wes' -or
        $record.payload.synthetic_test -isnot [bool] -or
        !$record.payload.synthetic_test) { throw 'Wrong synthetic message or attempt budget' }
    foreach ($flag in $record.authorization.business_action_authorized,$record.payload.business_action_authorized,$record.payload.business_action_performed) {
        if ($flag -isnot [bool] -or $flag) { throw 'Synthetic validation must explicitly exclude business actions' }
    }

    # Never filter the inventory before checking other same-destination holds.
    $reason = Test-LtRecord $record $Client $Manifests $Destination.machine 'Live' $MessageId $Records
    if ($reason -cne 'Eligible') { throw "Validation ineligible: $reason" }
    [pscustomobject]@{
        Approved = $false
        Candidate = $record
        DispatcherTaskId = $DispatcherTaskId
        RecordVersion = Get-LtVersion $record
        JournalVersion = Get-LtVersion $JournalEntries
        ConfigHash = Get-LtConfigHash $Client $Manifests
        RecoveryEntries = @()
        RecoveryRecords = @()
    }
}

# Review the transport boundary without invoking a manager, adapter, recovery
# loop or scheduler. Inputs are independently captured by the calling release.
function New-PrValidationClaimPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Scope,
        [Parameter(Mandatory)]$Owner,
        [Parameter(Mandatory)][string]$AttemptId,
        [Parameter(Mandatory)]$Evidence,
        [Parameter(Mandatory)]$Config
    )
    $ErrorActionPreference='Stop'
    $record=$Scope.Candidate
    if ($Scope.Approved -isnot [bool] -or $Scope.Approved -or
        $Scope.RecoveryEntries -isnot [array] -or $Scope.RecoveryEntries.Count -or
        $Scope.RecoveryRecords -isnot [array] -or $Scope.RecoveryRecords.Count -or
        $Scope.ConfigHash -cnotmatch '^[a-f0-9]{64}\z' -or $Scope.RecordVersion -cne (Get-LtVersion $record) -or
        $AttemptId -cnotmatch '^lt-[a-f0-9]{32}\z' -or
        $Owner.mode -cne 'Live' -or !$Owner.owner -or !$Owner.generation -or !$Owner.sid -or
        $Owner.sid -cne $Config.expected_sid -or $Owner.owner -cne $Config.owner -or
        $Owner.generation -cne $Config.generation -or $Owner.machine -cne $Config.expected_machine -or
        $Owner.task_id -cne $Config.dispatcher_task_id -or
        $Owner.machine -cne $record.destination.machine -or $Owner.task_id -cne $Scope.DispatcherTaskId) {
        throw 'Changed scope, owner or attempt identity'
    }
    if ($Scope.JournalVersion -cne (Get-LtVersion $Evidence.journal)) { throw 'Journal changed before claim' }
    Assert-PrValidationEvidence $record $AttemptId $Evidence
    [pscustomobject][ordered]@{
        Approved=$false
        MessageId=$record.message_id
        ExpectedHash=$record.payload_hash
        ExpectedVersion=$Scope.RecordVersion
        ExpectedConfigHash=$Scope.ConfigHash
        AttemptId=$AttemptId
        OwnerVersion=Get-LtVersion $Owner
        DispatcherTaskId=$Scope.DispatcherTaskId
    }
}

function Assert-PrValidationEvidence($Record,[string]$AttemptId,$Evidence) {
    # Spool, markers and prior results must be explicitly inventoried. Only
    # the planned validation is in scope. Never schedule recovery of other rows.
    if ($Evidence.used -isnot [bool] -or $Evidence.used) { throw 'Missing or spent validation guard' }
    foreach ($key in 'holds','markers','results','spool','journal','records') {
        if ($Evidence.$key -isnot [array]) { throw "Missing validation inventory: $key" }
        foreach ($item in $Evidence.$key) {
            if (!$item.message_id) { throw "Incomplete validation inventory: $key" }
            if ($key -eq 'records') {
                if (!$item.destination.task_id -or $item.attempts -isnot [array] -or $AttemptId -in $item.attempts.attempt_id) {
                    throw 'Unknown or reused attempt'
                }
                if ($item.message_id -ne $Record.message_id -and
                    (Test-PrValidationConflict $item $Record $AttemptId)) {
                    throw 'Competing attempt or validation alias before claim'
                }
                continue
            }
            if ($key -ne 'spool' -and !$item.attempt_id) { throw "Missing attempt in $key" }
            if ($item.message_id -eq $Record.message_id -or $item.dispatch_id -eq $Record.dispatch_id -or
                $item.payload_hash -eq $Record.payload_hash -or $item.attempt_id -eq $AttemptId) {
                throw "Prior validation evidence in $key"
            }
            if ($key -eq 'holds' -and (!$item.task_id -or !$item.project_room -or
                $item.task_id -eq $Record.destination.task_id -or $item.project_room -eq $Record.destination.project_room)) {
                throw 'Destination hold or incomplete hold'
            }
        }
    }
    $targets=@($Evidence.records | Where-Object message_id -EQ $Record.message_id)
    if ($targets.Count -ne 1 -or (Get-LtVersion $targets[0]) -cne (Get-LtVersion $Record)) {
        throw 'Target changed before claim'
    }
}

function Test-PrValidationConflict($Row,$Target,[string]$AttemptId) {
    if ($Row.dispatch_id -eq $Target.message_id -or $Row.payload_hash -eq $Target.payload_hash -or
        $Row.attempts -isnot [array] -or $AttemptId -in $Row.attempts.attempt_id) { return $true }
    $d=$Row.destination
    $expected=$Target.destination
    if ($d.task_id -ne $expected.task_id -and $d.project_room -ne $expected.project_room) { return $false }
    return ($d.task_id -cne $expected.task_id -or $d.project_room -cne $expected.project_room -or
        $d.machine -cne $expected.machine -or (Test-LtDestinationOutstanding $Row))
}

# Consume an unambiguous fresh claim and a separate authoritative readback.
# Compare against the complete pre-claim version, allowing only the fields
# updated by Invoke-LtManagerOperation and Add-Event. No automatic retry.
function Assert-PrValidationClaim {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Plan,
        [Parameter(Mandatory)]$Owner,
        [Parameter(Mandatory)]$Response,
        [Parameter(Mandatory)]$Records,
        [Parameter(Mandatory)]$Client,
        [Parameter(Mandatory)]$Manifests
    )
    $ErrorActionPreference='Stop'
    if ($Plan.Approved -isnot [bool] -or $Plan.Approved -or $Plan.OwnerVersion -cne (Get-LtVersion $Owner) -or
        $Plan.ExpectedConfigHash -cne (Get-LtConfigHash $Client $Manifests) -or
        $Records -isnot [array] -or $Response -isnot [pscustomobject] -or
        $Response.claimed -isnot [bool] -or !$Response.claimed -or
        $Response.may_submit -isnot [bool] -or !$Response.may_submit -or
        $Response.idempotent -isnot [bool] -or $Response.idempotent -or
        $Response.attempt_id -isnot [string] -or $Response.attempt_id -cne $Plan.AttemptId) {
        throw 'Uncertain or repeated claim, owner or registration changed'
    }
    $r=$Response.record
    $attempt=$r.attempts[0]
    $event=$r.events[1]
    if ($r.message_id -cne $Plan.MessageId -or $r.dispatch_id -cne $Plan.MessageId -or
        $r.payload_hash -cne $Plan.ExpectedHash -or (Get-LtPayloadHash $r) -cne $Plan.ExpectedHash -or
        $r.state -isnot [string] -or $r.state -cne 'Delivery Attempted' -or
        $r.attempts -isnot [array] -or $r.attempts.Count -ne 1 -or
        ($r.attempt_count -isnot [int] -and $r.attempt_count -isnot [long]) -or $r.attempt_count -ne 1 -or
        $attempt.attempt_id -cne $Plan.AttemptId -or $attempt.outcome -cne 'Pending' -or
        !(ConvertTo-PrValidationUtc $attempt.started_at_utc) -or $null -ne $attempt.completed_at_utc -or $null -ne $attempt.detail -or
        $attempt.transport_owner -cne $Owner.owner -or $attempt.transport_generation -cne $Owner.generation -or
        $r.events -isnot [array] -or $r.events.Count -ne 2 -or $event.event -cne 'DeliveryAttemptStarted' -or
        !(ConvertTo-PrValidationUtc $event.at_utc) -or !(ConvertTo-PrValidationUtc $r.updated_at_utc) -or $event.detail -cne $Plan.AttemptId -or
        $event.actor.project_room -cne 'PR Messaging Dispatcher' -or $event.actor.task_id -cne $Plan.DispatcherTaskId -or
        $event.actor.machine -cne $Owner.machine) { throw 'Unexpected claimed validation record' }
    $before=$r.PSObject.Copy()
    $before.state='Queued'; $before.attempt_count=0; $before.attempts=@()
    $before.events=@($r.events[0]); $before.updated_at_utc=$before.created_at_utc
    if ((Get-LtVersion $before) -cne $Plan.ExpectedVersion) { throw 'Claim changed unrelated record fields' }
    $found=0
    foreach ($row in $Records) {
        if (!$row.message_id -or !$row.destination.task_id) { throw 'Incomplete post-claim inventory' }
        if ($row.message_id -eq $Plan.MessageId) {
            if ((Get-LtVersion $row) -cne (Get-LtVersion $r)) { throw 'Claim readback mismatch' }
            $found++
        } elseif (Test-PrValidationConflict $row $r $Plan.AttemptId) {
            throw 'Competing attempt or validation alias after claim'
        }
    }
    if ($found -ne 1) { throw 'Missing or duplicate claim readback' }
}
