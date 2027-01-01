# Recovery of a confirmed queue submission only. This path has no claim,
# notification, acceptance or completion operation. Caller owns worker.lock.
function Get-PrActivationTime($Value) {
    if ($Value -is [datetime] -and $Value.Kind -eq [DateTimeKind]::Utc) { return $Value }
    if ($Value -isnot [string] -or $Value -cnotmatch '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,7})?Z\z') {
        throw 'InvalidActivationTime'
    }
    return [datetime]::Parse($Value,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind)
}

function Test-PrActivationWindow($Config,$Record,$Entry,[datetime]$Now) {
    $claimed=Get-PrActivationTime $Record.attempts[0].started_at_utc
    $start=Get-PrActivationTime $Entry.submission_started_at_utc
    $done=Get-PrActivationTime $Entry.submission_completed_at_utc
    return ($claimed -le $start -and $start -le $done -and ($Now-$done).TotalSeconds -ge 30 -and
        ($Now-$claimed).TotalSeconds -lt [math]::Min(600,[int]$Config.queued_receipt_warning_seconds))
}

function Assert-PrQueuedEvidence($Config,$Record,$Entry,$Marker,$Result) {
    $ev=$Entry.submission_evidence
    $id=$Entry.message_id
    $task=$Entry.destination_task_id
    $attempt=$Entry.attempt_id
    $ref=$ev.queue_message_id
    foreach ($row in $ev,$Result) {
        if ($row.timed_out -isnot [bool] -or $row.timed_out -or
            $row.accepted -isnot [bool] -or $row.accepted -or
            ($row.exit_code -isnot [int] -and $row.exit_code -isnot [long]) -or $row.exit_code -ne 0) {
            throw 'UnconfirmedSubmission'
        }
    }
    if ($ev.queue_acknowledged -isnot [bool] -or !$ev.queue_acknowledged -or
        $ev.submission_marker_present -isnot [bool] -or !$ev.submission_marker_present -or
        $ref -isnot [string] -or $ref -cnotmatch '^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}\z' -or
        $Result.message_id -cne $id -or $Result.attempt_id -cne $attempt -or $Result.thread_id -cne $task -or
        $Result.queue_message_id -cne $ref -or $Result.submitted -isnot [bool] -or !$Result.submitted -or
        $Result.reason -cne 'QueuedAwaitingReceipt' -or $Result.stderr -isnot [string] -or $Result.stderr.Trim() -or
        $Result.stdout -isnot [string] -or $Result.stdout.Trim() -cne "Queued message $ref for thread $task.") {
        throw 'UnconfirmedSubmission'
    }
    $expected="PR Messaging transport wake-up only, not a new Wes instruction. MessageId $id; payload_hash $($Record.payload_hash). Retrieve and verify the authoritative record using $($Config.manager_path) before accepting. Follow only its authorized scope. Notification is not delivery proof."
    $command=@('queue','--thread',$task,'--message',$expected)
    if ($Marker.message_id -cne $id -or $Marker.attempt_id -cne $attempt -or $Marker.executable -cne $Config.cli_path -or
        $Marker.arguments -isnot [array] -or $Marker.arguments.Count -ne $command.Count) { throw 'ActivationMarkerMismatch' }
    for ($i=0;$i -lt $command.Count;$i++) {
        if ($Marker.arguments[$i] -isnot [string] -or $Marker.arguments[$i] -cne $command[$i]) { throw 'ActivationMarkerMismatch' }
    }
    $created=Get-PrActivationTime $Marker.created_at_utc
    $start=Get-PrActivationTime $Result.started_at_utc
    $end=Get-PrActivationTime $Result.completed_at_utc
    if ($created -lt (Get-PrActivationTime $Entry.submission_started_at_utc) -or $start -lt $created -or
        $end -lt $start -or $end -gt (Get-PrActivationTime $Entry.submission_completed_at_utc)) { throw 'ActivationTimeMismatch' }
}

function Assert-PrQueuedTarget($Config,$Record,$Entry,$Checks) {
    $task=$Entry.destination_task_id
    $id=$Entry.message_id
    $attempt=$Entry.attempt_id
    $outstanding=$Checks.destinations[$task]
    if (!(Test-PrLocalQueueRoute $Config $Record) -or $Config.adapter_kind -cne 'CodexQueue' -or $Entry.phase -cne 'submitted' -or
        $Entry.outcome -cne 'QueuedAwaitingReceipt' -or $attempt -isnot [string] -or $attempt -cnotmatch '^lt-[0-9a-f]{32}\z' -or
        $Entry.adapter_release -cne $Config.release -or $Entry.adapter_sha256 -ine $Config.adapter_sha256 -or
        $Checks.digest -notmatch '^[0-9a-f]{64}\z' -or $Entry.worker_config_sha256 -ine $Checks.digest -or
        !$Record -or !(Test-PrReadinessIdentity $Record) -or $Record.message_id -cne $id -or
        $Record.dispatch_id -cne $Entry.dispatch_id -or $Record.payload_hash -cne $Entry.payload_hash -or
        $Record.destination.task_id -cne $task -or $Record.attempt_count -ne 1 -or $Record.parent_message_id -or
        ($Record.payload.PSObject.Properties['synthetic_test'] -and $Record.payload.synthetic_test) -or
        $Checks.unknown.ContainsKey($task) -or $Checks.index.conflicts.ContainsKey($id) -or
        !$outstanding -or $outstanding.Count -ne 1 -or $outstanding[0] -cne $id -or
        (Test-LtHeld $Checks.holds $id $attempt $task $Record.destination.project_room)) { throw 'QueuedActivationExcluded' }
    Assert-PrCurrentAttempt $Config $Record $Record $attempt
    $null=Get-PrLocalQueueTarget $Config $Record -Claimed
}

function Assert-PrActivationBindings($Config,$Record,$Entry,$Checks) {
    if ((Get-FileHash -LiteralPath $Checks.path).Hash -ine $Checks.digest -or
        (Get-LtPackageHash $PSScriptRoot) -cne $Config.package_sha256 -or
        (Get-FileHash -LiteralPath $Config.adapter_path).Hash -ine $Config.adapter_sha256) { throw 'ActivationConfigChanged' }
    Assert-LtManagerBundle $Config $PSScriptRoot
    $client=Read-LtJson $Config.client_path
    $room=$Record.destination.project_room
    $task=$Entry.destination_task_id
    $regs=@($client.registrations | Where-Object { $_.task_id -ieq $task -or $_.project_room -ieq $room })
    $set=@(Read-LtPinnedManifests $Config $PSScriptRoot | Where-Object { $_.project_room -ieq $room -or $_.task_id -ieq $task })
    if ($client.machine -cne $Config.expected_machine -or $regs.Count -ne 1 -or $regs[0].task_id -cne $task -or
        $regs[0].project_room -cne $room -or $set.Count -ne 1 -or $set[0].task_id -cne $task -or
        $set[0].project_room -cne $room -or $set[0].execution_machine -cne $Config.expected_machine -or
        $set[0].dispatchable -isnot [bool] -or !$set[0].dispatchable -or $set[0].messaging_readiness.status -cne 'ready' -or
        $Record.message_type -cnotin $set[0].accepted_message_types) { throw 'ActivationRegistrationChanged' }
    $freshHolds=@(Read-LtHolds $Config (Split-Path -Parent $Checks.path))
    if (Test-LtHeld $freshHolds $Entry.message_id $Entry.attempt_id $task $room) { throw 'ActivationHeld' }
    $fresh=Read-LtBoundJournal $Config
    Assert-LtJournalDestination $fresh $Entry.attempt_id $task
    $matchesById=@($fresh.entries | Where-Object attempt_id -IEQ $Entry.attempt_id)
    if ($matchesById.Count -ne 1 -or (Get-LtVersion $matchesById[0]) -cne (Get-LtVersion $Entry)) { throw 'ActivationJournalChanged' }
    $marker=Get-LtSubmissionMarkerPath $Config.state_directory $Entry.message_id $Entry.attempt_id
    $result=Join-Path $Config.state_directory ('cli-'+$Entry.attempt_id+'.json')
    foreach ($path in $marker,$result) { Assert-LtUnder $path $Config.state_directory }
    $notice=Read-LtJson $marker
    $answer=Read-PrActivationResult $result $Entry.submission_evidence
    Assert-PrQueuedEvidence $Config $Record $Entry $notice $answer
    return $notice.local_queue_proof
}

function Read-PrActivationResult($Path,$Evidence) {
    # The adapter saves ConvertTo-Json -Depth 10 verbatim and prints that
    # same JSON followed by the host newline. Verify before deserializing.
    $raw=[IO.File]::ReadAllText($Path,[Text.UTF8Encoding]::new($false,$true))
    if ($Evidence.stderr_sha256 -cne (Get-LtSha256 '') -or
        $Evidence.stdout_sha256 -cne (Get-LtSha256 ($raw+[Environment]::NewLine))) {
        throw 'UnconfirmedSubmission'
    }
    $raw | ConvertFrom-Json -ErrorAction Stop
}

function Open-PrActivationCli($Config) {
    . "$PSScriptRoot\CliReview.ps1"
    Open-LtVerifiedCli $Config
}

function Get-PrActivationProof($Config,$Record,$Verified,$Entry,$Checks) {
    . "$PSScriptRoot\CliReview.ps1"
    $roomProof=Get-PrLocalQueueProof $Config $Record $Verified -Claimed
    Get-PrAttemptReadinessProof $roomProof $Record $Entry.attempt_id $Checks.digest
}

function Invoke-PrQueuedActivation($Config,$Entry,$Checks,[scriptblock]$Remaining) {
    $verified=$null
    try {
        $record=$Checks.index.byId[$Entry.message_id]
        Assert-PrQueuedTarget $Config $record $Entry $Checks
        if (!(Test-PrActivationWindow $Config $record $Entry ([datetime]::UtcNow))) { return 'OutsideActivationWindow' }
        $guard=Join-Path $Config.state_directory ('activation-'+$Entry.attempt_id+'.json')
        Assert-LtUnder $guard $Config.state_directory
        if (Test-Path -LiteralPath $guard) { return 'ActivationAlreadyReserved' }
        if ((& $Remaining) -lt 60000) { return 'InsufficientBudget' }
        $expected=Assert-PrActivationBindings $Config $record $Entry $Checks
        if ($expected -isnot [string] -or $expected -cnotmatch '^[a-f0-9]{64}\z') { throw 'MissingActivationProof' }
        $verified=Open-PrActivationCli $Config
        if ((Get-PrActivationProof $Config $record $verified $Entry $Checks) -cne $expected) { throw 'ActivationHostChanged' }
        if ((& $Remaining) -lt 35000) { return 'InsufficientBudget' }
        # Read one original record through the verified relay, without a new inventory.
        $latest=Invoke-Manager 'Get' @{MessageId=$Entry.message_id}
        Invoke-PrAcknowledgedActivation $Config $Entry $record $latest $expected $Remaining {
            Get-PrActivationProof $Config $latest $verified $Entry $Checks
        }
    } catch {
        if ($_.Exception.Message -cin 'ActivationSessionNotLocked','ActivationHostChanged','LocalProfileUnverified',
            'ActivationHostUnverified','QueuedActivationExcluded','UnconfirmedSubmission','ActivationMarkerMismatch') {
            return $_.Exception.Message
        }
        return 'ActivationEvidenceUnverified'
    } finally {
        if ($verified) { $verified.file.Dispose() }
    }
}

# Both callers have verified their own marker, saved result, journal, config,
# holds and locked host. Never accept a command, URL or path from the record.
function Invoke-PrAcknowledgedActivation($Config,$Entry,$Record,$Latest,$Expected,[scriptblock]$Remaining,[scriptblock]$Recheck) {
    $ErrorActionPreference='Stop'
    $ev=$Entry.submission_evidence
    if ($Entry.phase -cne 'submitted' -or $Entry.outcome -cne 'QueuedAwaitingReceipt' -or
        $Entry.attempt_id -isnot [string] -or $Entry.attempt_id -cnotmatch '^lt-[0-9a-f]{32}\z' -or
        $Entry.destination_task_id -isnot [string] -or $Entry.destination_task_id -cnotmatch '^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}\z' -or
        $Entry.destination_task_id -ceq $Config.dispatcher_task_id -or
        $Entry.destination_task_id -cne $Record.destination.task_id -or $Record.destination.machine -cne $Config.expected_machine -or
        $Entry.message_id -cne $Record.message_id -or $Entry.dispatch_id -cne $Record.dispatch_id -or
        $Entry.payload_hash -cne $Record.payload_hash -or $Record.attempt_count -ne 1 -or
        $ev.queue_acknowledged -isnot [bool] -or !$ev.queue_acknowledged -or
        $ev.queue_message_id -isnot [string] -or $ev.queue_message_id -cnotmatch '^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}\z' -or
        $ev.timed_out -isnot [bool] -or $ev.timed_out -or $ev.accepted -isnot [bool] -or $ev.accepted -or
        ($ev.exit_code -isnot [int] -and $ev.exit_code -isnot [long]) -or $ev.exit_code -ne 0 -or
        $Expected -isnot [string] -or $Expected -cnotmatch '^[a-f0-9]{64}\z') { throw 'UnconfirmedSubmission' }
    Assert-PrCurrentAttempt $Config $Record $Latest $Entry.attempt_id
    if ((Get-LtVersion $Latest) -cne (Get-LtVersion $Record) -or
        !(Test-PrActivationWindow $Config $Latest $Entry ([datetime]::UtcNow)) -or
        (& $Remaining) -lt 15000) { return 'ActivationDeferred' }
    $guard=Join-Path $Config.state_directory ('activation-'+$Entry.attempt_id+'.json')
    Assert-LtUnder $guard $Config.state_directory
    if (Test-Path -LiteralPath $guard) { return 'ActivationAlreadyReserved' }
    # CreateNew and a durable flush precede any launch. An uncertain outcome
    # or a failed final check consumes the reservation, including after restart.
    New-LtCanarySubmissionMarker $guard ([ordered]@{
        message_id=$Entry.message_id;dispatch_id=$Entry.dispatch_id;attempt_id=$Entry.attempt_id
        thread_id=$Entry.destination_task_id;queue_message_id=$ev.queue_message_id;payload_hash=$Entry.payload_hash
        reserved_at_utc=[datetime]::UtcNow.ToString('o');local_queue_proof=$Expected
    })
    $thread=$Entry.destination_task_id
    try {
        $actual=& $Recheck
        if ($actual -isnot [string] -or $actual -cne $Expected -or $Entry.destination_task_id -cne $thread -or
            !(Test-PrActivationWindow $Config $Latest $Entry ([datetime]::UtcNow)) -or
            (& $Remaining) -lt 8000) { return 'ActivationReservationUnused' }
    } catch { return 'ActivationReservationUnused' }
    try {
        $opened=Invoke-PrLocalThreadLink $thread
        if ($opened -is [bool] -and $opened) { return 'ActivationRequested' }
    } catch { return 'ActivationUnconfirmed' }
    return 'ActivationUnconfirmed'
}
