# Candidate only. The deployed manager and worker do not load this file.
# Evaluate snapshots already supplied by a trusted local reader. No queue I/O,
# activation, approval or state transition. Never turn a claim back into Queued.
# Requires Common, ProjectRoomDeferrals, RecipientPickup, DesktopBinding and QueuedActivation.
function Get-PrNotifiedPickupReview {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Records,
        [Parameter(Mandatory)][string]$MessageId,
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)][string]$ConfigHash,
        [Parameter(Mandatory)]$Journal,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Holds,
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Markers,
        [Parameter(Mandatory)][AllowEmptyString()][string]$ResultJson,
        [Parameter(Mandatory)][string]$AttemptId,
        [string[]]$Excluded = @()
    )
    $ErrorActionPreference = 'Stop'
    $rooms = Get-PrPickupRooms
    $ie = $rooms['Invoice Entry']
    $em = $rooms['Email Monitor']
    $dispatcher = '01a09d84-a309-7591-a790-e770fcb53dee'
    $byId = @{}
    foreach ($row in $Records) {
        if ($row.message_id -isnot [string] -or !$row.message_id -or $byId.ContainsKey($row.message_id)) {
            throw 'Untrusted pickup inventory'
        }
        $byId.Add($row.message_id,$row)
    }
    $Record = $byId[$MessageId]
    if (!$Record -or $Record.message_id -cne $MessageId) { throw 'Missing notification record' }
    $id = $Record.message_id
    if (!(Test-PrReadinessIdentity $Record) -or $Record.source.machine -cne 'OFFICEASSIST' -or
        $Record.destination.machine -cne 'OFFICEASSIST' -or
        $Record.source.task_id -cne $em -or $Record.source.project_room -cne 'Email Monitor' -or
        $Record.destination.task_id -cne $ie -or $Record.destination.project_room -cne 'Invoice Entry' -or
        $Record.authoritative -isnot [bool] -or !$Record.authoritative -or
        $Record.message_type -cnotin 'request','result','decision' -or
        $Record.administrative_closure -or $id -like 'test-*' -or $Record.payload.synthetic_test -or
        !(Test-PrMessageHashValid $Record)) { throw 'Invalid notification record' }

    # A late signal must never cause a second acceptance, even after completion.
    if ($Record.receipt) {
        if (!(Test-LtReceipt $Record) -or
            (!(Test-LtAcceptedNotification $Record -IntegrityAlreadyValid) -and
             !(Test-PrMessageTerminal $Record -IntegrityAlreadyValid))) {
            throw 'Conflicting receipt'
        }
        return [pscustomobject]@{status='AlreadyReceived'; approved=$false}
    }
    if ($Config.expected_machine -cne 'OFFICEASSIST' -or $Config.dispatcher_task_id -cne $dispatcher -or
        $Config.owner -cne 'low-token-officeassist' -or $Config.generation -cne '0.4.0' -or
        $Config.adapter_kind -cne 'CodexQueue' -or $ConfigHash -notmatch '^[a-f0-9]{64}\z' -or
        $Config.adapter_sha256 -notmatch '^[a-f0-9]{64}\z' -or !$Config.release -or !$Config.cli_path -or !$Config.manager_path -or
        $Journal.machine -cne $Config.expected_machine -or $Journal.owner -cne $Config.owner -or
        $Journal.generation -cne $Config.generation -or $Journal.schema_version -ne 2 -or
        !$Config.expected_sid -or $Journal.sid -cne $Config.expected_sid -or $Journal.entries -isnot [array]) {
        throw 'Unverified notification owner'
    }
    foreach ($h in $Holds) {
        if (!$h.task_id -or !$h.project_room -or !$h.message_id -or !$h.attempt_id) { throw 'Incomplete hold' }
        if ($h.task_id -ieq $ie -or $h.project_room -ieq 'Invoice Entry' -or
            $h.message_id -ieq $id -or $h.attempt_id -ieq $AttemptId) {
            return [pscustomobject]@{status='DestinationHeld'; approved=$false}
        }
    }
    if ($AttemptId -cnotmatch '^lt-[a-f0-9]{32}\z' -or
        ($Record.attempt_count -isnot [int] -and $Record.attempt_count -isnot [long]) -or $Record.attempt_count -ne 1 -or
        ($Record.max_attempts -isnot [int] -and $Record.max_attempts -isnot [long]) -or $Record.max_attempts -lt 1 -or
        $Record.schema_version -ne 1 -or ($Record.payload.dispatch_id -and $Record.payload.dispatch_id -cne $Record.dispatch_id) -or
        $Record.attempts -isnot [array] -or $Record.attempts.Count -ne 1 -or
        $Record.events -isnot [array] -or $Record.events.Count -ne 2 -or
        $Record.events[0].event -cne 'Created' -or $Record.events[0].actor.task_id -cne $em -or
        $Record.events[0].actor.machine -cne 'OFFICEASSIST' -or $Record.events[0].actor.project_room -cne 'Email Monitor' -or
        $Record.events[1].event -cne 'DeliveryAttemptStarted' -or $Record.events[1].detail -cne $AttemptId -or
        $Record.events[1].actor.task_id -cne $dispatcher -or $Record.events[1].actor.machine -cne 'OFFICEASSIST' -or
        $Record.events[1].actor.project_room -cne 'PR Messaging Dispatcher' -or
        $Record.status_updates -isnot [array] -or $Record.status_updates.Count -or !(Test-PrPickupAuthority $Record)) {
        throw 'Unexpected notification history'
    }
    Assert-PrCurrentAttempt $Config $Record $Record $AttemptId
    # Use the original, unmodified snapshots. First check other unresolved
    # attempts, then apply the same business keys across current and former tasks.
    $keys = [hashtable]::new([StringComparer]::Ordinal)
    $conflicts = @{}
    foreach ($other in $Records) {
        if ($other.destination.machine -ine 'OFFICEASSIST') { continue }
        if ($other.message_id -cne $id -and $other.destination.task_id -ieq $ie -and
            (Test-LtDestinationOutstanding $other)) { throw 'Another central attempt outstanding' }
        if ($other.destination.project_room -notin $rooms.Keys) { continue }
        foreach ($key in (Get-PrPickupKeys $other)) {
            $name = $other.destination.project_room.ToLowerInvariant() + '/' + $key
            if (!$keys.ContainsKey($name)) { $keys.Add($name,$other.message_id) }
            elseif ($keys[$name] -cne $other.message_id) {
                $conflicts[$keys[$name]] = $true
                $conflicts[$other.message_id] = $true
            }
        }
    }
    $held = @($Holds | ForEach-Object { $_.message_id }) + @($Excluded)
    if ($id -in $held -or $conflicts.ContainsKey($id)) { throw 'Protected or duplicate request' }
    foreach ($link in @($Record.references) + @($Record.payload)) {
        if ($link.message_id -in $held -or $link.source_message_id -in $held -or
            $link.parent_message_id -in $held -or $link.dispatch_id -in $held -or
            @($link.source_message_ids | Where-Object { $_ -in $held }).Count) { throw 'Protected dependency' }
    }
    if (Get-PrPickupDependency $Record $byId $held $conflicts) { throw 'Unverified dependency' }
    $entries = @(foreach ($row in $Journal.entries) {
        if ($row.attempt_id -ieq $AttemptId) { $row; continue }
        if ($row.destination_task_id -ieq $ie -and $row.phase -cne 'closed') { throw 'Outstanding destination attempt' }
        if (($row.message_id -ieq $id -or $row.dispatch_id -ieq $Record.dispatch_id) -and
            ($row.phase -cne 'closed' -or $row.outcome -cne 'NotClaimed' -or $row.submission_started_at_utc -or
             $row.submission_completed_at_utc -or $row.submission_evidence)) { throw 'Another submission possible' }
    })
    if ($entries.Count -ne 1) { throw 'Expected one journal entry' }
    $entry = $entries[0]
    if ($entry.message_id -cne $id -or $entry.dispatch_id -cne $Record.dispatch_id -or
        $entry.attempt_id -cne $AttemptId -or $entry.payload_hash -cne $Record.payload_hash -or
        $entry.destination_task_id -cne $ie -or $entry.phase -cne 'submitted' -or
        $entry.outcome -cne 'QueuedAwaitingReceipt' -or $entry.adapter_release -cne $Config.release -or
        $entry.adapter_sha256 -ine $Config.adapter_sha256 -or $entry.worker_config_sha256 -ine $ConfigHash) {
        throw 'Unconfirmed journal entry'
    }
    $proofs = @($Markers | Where-Object { $_.message_id -ieq $id -or $_.attempt_id -ieq $AttemptId })
    if ($proofs.Count -ne 1) { throw 'Expected one submission marker' }
    $marker = $proofs[0]
    $ev = $entry.submission_evidence
    if ($ev.stderr_sha256 -cne (Get-LtSha256 '') -or
        $ev.stdout_sha256 -cne (Get-LtSha256 ($ResultJson+[Environment]::NewLine))) { throw 'CLI output changed' }
    $result = $ResultJson | ConvertFrom-Json -ErrorAction Stop
    if ($result -isnot [pscustomobject] -or $result -is [array] -or $marker.local_queue_proof -or
        $marker.arguments -isnot [array] -or $marker.arguments.Count -ne 7 -or
        $marker.arguments[5] -isnot [string] -or $marker.arguments[6] -isnot [string] -or
        $marker.arguments[5] -cne '--remote' -or $marker.arguments[6] -cne 'unix://') { throw 'Unexpected transport' }

    # The live adapter substitutes its pinned manager path in argument 4.
    # Verify that text and the first five arguments with the shared verifier.
    $notice = $marker.PSObject.Copy()
    $notice.arguments = $marker.arguments[0..4]
    Assert-PrQueuedEvidence $Config $Record $entry $notice $result
    $claim = Get-PrActivationTime $Record.attempts[0].started_at_utc
    $eventTime = Get-PrActivationTime $Record.events[1].at_utc
    if ((Get-PrActivationTime $Record.created_at_utc) -ne (Get-PrActivationTime $Record.events[0].at_utc) -or
        (Get-PrActivationTime $Record.created_at_utc) -gt $claim -or $claim -gt $eventTime -or
        $eventTime -gt (Get-PrActivationTime $entry.submission_started_at_utc)) { throw 'Claim timeline mismatch' }

    # Bind review to exactly one observed version. This is deliberately no
    # substitute for a fresh under-lock owner check and authoritative receipt.
    [pscustomobject]@{
        status='SubmissionConfirmed'; approved=$false; message_id=$id; attempt_id=$AttemptId
        record_version=(Get-LtVersion $Record); queue_reference=$ev.queue_message_id
        parent_version=if ($Record.parent_message_id) { Get-LtVersion $byId[$Record.parent_message_id] }
    }
}
