# Pure review of one WVE -> WESSTUDIO validation. Load low-token\Common.ps1 first.
# No scheduling, owner change, file access or transport. The caller must supply the
# complete inventory and a separately approved ID and immutable payload digest.
function Get-StudioValidationScope {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)]$Client,
        [Parameter(Mandatory)]$Manifests,
        [Parameter(Mandatory)]$Records,
        [Parameter(Mandatory)][AllowEmptyCollection()]$JournalEntries,
        [Parameter(Mandatory)][string]$MessageId,
        [Parameter(Mandatory)][string]$PayloadHash
    )

    $jean = '019e8e54-f8c3-7233-88dd-e1dffd79c9a6'
    $dispatcher = '01a06337-1b59-7dc2-9586-6660eb7b5da7'
    $sender = '01a05d0c-8031-7d92-9474-ab2330008ddb'
    if ($Config.release -cne '0.4.13' -or $Config.adapter_kind -cne 'CodexQueue' -or
        $Config.owner -cne 'low-token-wesstudio' -or $Records -isnot [array] -or
        $Config.generation -cne '0.4.0' -or $Config.destinations -isnot [array] -or
        $Config.destinations.Count -ne 4 -or $JournalEntries -isnot [array]) {
        throw 'Expected the selected four-pin WESSTUDIO baseline and complete journal'
    }
    Assert-LtId $MessageId
    if ($MessageId -cnotmatch '^[A-Za-z0-9][A-Za-z0-9._-]{2,127}\z' -or
        $PayloadHash -cnotmatch '^[a-f0-9]{64}\z') { throw 'Expected exact validation ID and digest' }
    $existing = @{
        'Bathroom Fixtures'='01a0432b-d780-7b01-aed3-e0af40daa663'
        'Codex Environment'='019f84d0-78d4-7013-8c07-42c01f961be1'
        'Create PR'='019fdc5e-a1da-7e10-b388-a3be3830ac89'
        'Smart House'='01a14585-ffe6-7850-8db1-efcdd58e7071'
    }
    foreach ($room in $existing.Keys) {
        $pin = [pscustomobject]@{ project_room=$room; task_id=$existing[$room]; machine='WESSTUDIO' }
        if (!(Test-LtPinnedDestination $Config $pin)) { throw "Unexpected original pin for $room" }
    }

    # Check aliases before reducing the candidate set. No prior validation,
    # including a closed plan, can be treated as a fresh run.
    foreach ($entry in $JournalEntries) {
        if (!$entry.destination_task_id -or !$entry.message_id -or !$entry.attempt_id -or !$entry.phase -or
            $entry.destination_task_id -eq $jean -or $entry.message_id -eq $MessageId -or
            $entry.dispatch_id -eq $MessageId -or $entry.payload_hash -eq $PayloadHash) {
            throw 'Missing journal identity or prior validation evidence'
        }
    }
    $matches = @(foreach ($row in $Records) {
        if (!$row.message_id -or !$row.destination.task_id) { throw 'Incomplete central inventory' }
        if ($row.message_id -eq $MessageId -or $row.dispatch_id -eq $MessageId -or $row.payload_hash -eq $PayloadHash) { $row }
        if (($row.destination.task_id -eq $jean -or $row.destination.project_room -eq 'Jean Wright') -and
            ($row.destination.task_id -cne $jean -or $row.destination.project_room -cne 'Jean Wright' -or
             $row.destination.machine -cne 'WESSTUDIO')) { throw 'Conflicting Jean identity' }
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
        if ($actor.project_room -cne 'PR Messaging Dispatcher' -or $actor.task_id -cne $sender -or
            $actor.machine -cne 'WES-VIDEOEDITOR') { throw 'Unexpected validation origin' }
    }

    # Reuse the existing exact endpoint, manifest, client, payload and authority
    # checks. This constructs a copy. It never invokes the enrollment installer.
    $enrollment = New-LtValidationEnrollmentConfig $Config $Client $Manifests $record 'WESSTUDIO' $dispatcher 'Jean Wright' $jean $MessageId $PayloadHash
    $proof = $enrollment.manifest.messaging_readiness
    if ($enrollment.already_enrolled -or $proof.transport_kind -cne 'deterministic_windows_worker' -or
        !$proof.PSObject.Properties['dispatcher_automation_id'] -or $null -ne $proof.dispatcher_automation_id -or
        $proof.lifecycle_completed_at_utc -or
        $proof.validation_attempt_id -or $proof.accepted_at_utc -or $proof.processing_started_at_utc -or
        $proof.validation_message_id -isnot [string] -or
        $proof.validation_payload_hash -isnot [string] -or $proof.validation_payload_hash -cne $PayloadHash -or
        ($proof.notification_count -isnot [int] -and $proof.notification_count -isnot [long]) -or
        $proof.notification_count -ne 0) { throw 'Expected unused deterministic validation route' }
    foreach ($key in 'machine_registration_verified_at_utc','host_access_verified_at_utc') {
        $utc = $proof.$key
        if ($utc -is [datetime] -and $utc.Kind -eq [DateTimeKind]::Utc) { $utc = $utc.ToString('o') }
        $instant = [DateTimeOffset]::MinValue
        if ($utc -isnot [string] -or $utc -cnotmatch '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,7})?(?:Z|\+00:00)\z' -or
            ![DateTimeOffset]::TryParse($utc,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$instant)) {
            throw "Missing UTC evidence for $key"
        }
    }

    # The enrollment helper checks its single record in isolation. Recheck it
    # against ALL records so a different unresolved Jean attempt still blocks.
    $reason = Test-LtRecord $record $Client $Manifests 'WESSTUDIO' 'Live' $MessageId $Records
    if ($reason -cne 'Eligible') { throw "Validation ineligible: $reason" }
    # Match the installer's append-only order without modifying the supplied config.
    $addition = @($enrollment.config.destinations | Where-Object task_id -CEQ $jean)
    if ($addition.Count -ne 1) { throw 'Expected one proposed Jean pin' }
    $original = $enrollment.config.destinations
    $enrollment.config.destinations = @(foreach ($pin in $Config.destinations) {
        $original | Where-Object task_id -CEQ $pin.task_id
    }) + $addition
    [pscustomobject]@{
        Approved = $false
        Candidate = $record
        RecordVersion = Get-LtVersion $record
        Enrollment = $enrollment
        RecoveryEntries = @()
        RecoveryRecords = @()
    }
}
