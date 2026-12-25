# Summarize a supplied canonical List snapshot and optionally compare it to
# an earlier snapshot of the same scope. No I/O against the queue.
# Counts describe messages, never unique invoices, authorization or eligibility.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][AllowNull()][AllowEmptyCollection()][object[]]$Records,
    [AllowNull()][AllowEmptyCollection()][object[]]$BaselineRecords,
    $AsOfUtc = [DateTimeOffset]::UtcNow
)

$ErrorActionPreference = 'Stop'
$WarningPreference = 'Stop'
if ($null -eq $Records) { throw 'A snapshot is required. Null cannot establish an empty backlog.' }
$comparing = $PSBoundParameters.ContainsKey('BaselineRecords')
if ($comparing -and $null -eq $BaselineRecords) { throw 'A baseline snapshot is required for comparison.' }
if (!$comparing -and $PSBoundParameters.ContainsKey('AsOfUtc')) { throw 'AsOfUtc requires BaselineRecords.' }
. "$PSScriptRoot\low-token\Common.ps1"
Import-Module "$PSScriptRoot\ProjectRoomDeferrals.psm1" -Scope Local

function Get-ProgressBucket($r) {
    if ($r.authoritative -isnot [bool] -or !$r.authoritative) { throw 'Not authoritative' }
    if ($r.administrative_closure) {
        if (!(Test-PrClosedException $r)) { throw 'Unverified closure' }
        return 'closed'
    }
    # Try the normal byte representation before the manager's legacy encodings.
    if ($r.payload_hash -isnot [string] -or $r.payload_hash -cnotmatch '^[a-f0-9]{64}$' -or
        ($r.payload_hash -cne (Get-LtPayloadHash $r) -and !(Test-PrMessageHashValid $r))) { throw 'Payload mismatch' }
    if ($r.message_id -like 'test-*' -or $r.payload.synthetic_test -eq $true -or
        $r.result.data.synthetic_test -eq $true) { return 'synthetic' }
    if (!$r.destination.project_room -or !$r.destination.machine -or !$r.destination.task_id -or
        ($r.attempt_count -isnot [int] -and $r.attempt_count -isnot [long]) -or
        ($r.max_attempts -isnot [int] -and $r.max_attempts -isnot [long]) -or
        $r.attempts -isnot [array] -or $r.max_attempts -lt 1 -or $r.attempt_count -ne @($r.attempts).Count -or
        $r.attempt_count -gt $r.max_attempts) { throw 'Invalid destination or attempts' }

    $ids = @{}
    $last = $null
    foreach ($attempt in $r.attempts) {
        if (!$attempt.attempt_id -or $ids.ContainsKey($attempt.attempt_id) -or
            ($last -and $last -cnotin @('NotDelivered','DeliveryAmbiguous'))) { throw 'Inconsistent history' }
        $ids[$attempt.attempt_id] = $true
        $last = $attempt.outcome
        if ($last -cnotin @('Delivered','NotDelivered','DeliveryAmbiguous','Pending','Failed') -or
            ($last -ceq 'Pending') -eq [bool]$attempt.completed_at_utc) { throw 'Invalid attempt' }
        if ($last -cne 'Pending') { [void][DateTimeOffset]::Parse($attempt.completed_at_utc) }
    }
    if (!$r.receipt -and !$r.result) {
        if ($r.state -ceq 'Delivery Attempted' -and $last -ceq 'Pending') { return 'in_flight' }
        if ($r.state -ceq 'Delivery Ambiguous' -and $last -ceq 'DeliveryAmbiguous') { return 'ambiguous' }
        if ($r.state -ceq 'Blocked' -and $last -ceq 'Failed') { return 'blocked' }
        if ($r.state -ceq 'Queued' -and (!$last -or $last -ceq 'NotDelivered')) {
            if ('DeliveryAmbiguous' -cin $r.attempts.outcome) { return 'ambiguous' }
            if ($r.attempt_count -eq $r.max_attempts) { return 'exhausted' }
            return 'queued'
        }
        throw 'Missing or inconsistent delivery evidence'
    }
    if ($last -in @('Failed','Pending') -or !(Test-LtReceipt $r -IntegrityAlreadyValid)) { throw 'Invalid receipt' }
    if ($r.state -cin @('Accepted','Processing')) {
        if ($r.result) { throw 'Unexpected result' }
        # Include only paired, owner-verified open deferrals. Ordinary progress
        # notes and resolved controls do not count as deferred.
        $view = Get-PrDeferredAttention -Records @($r)
        if ($view.status -cne 'available') { throw 'Unverified deferral' }
        if ($view.total) { return 'deferred' }
        return $r.state.ToLowerInvariant()
    }
    if (!(Test-PrMessageTerminal $r -IntegrityAlreadyValid)) { throw 'Invalid final result' }
    switch ($r.state) {
        'Completed' { return 'completed' }
        'Blocked' { return 'blocked' }
        'Needs Wes' { return 'needs_wes' }
        'Rejected as Wrong Room' { return 'wrong_room' }
    }
}

function Get-ProgressIndex($Rows) {
    # Identical repetitions count once. Conflicting versions invalidate the
    # identity in either order. Keep its key so it cannot become a new arrival.
    $index = @{rows=@{}; buckets=@{}; duplicates=0; invalid_ids=0}
    foreach ($r in $Rows) {
        if ($r.message_id -isnot [string]) { $index.invalid_ids++; continue }
        try { Assert-LtId $r.message_id } catch { $index.invalid_ids++; continue }
        $id = $r.message_id
        if (!$index.rows.ContainsKey($id)) { $index.rows[$id] = $r; continue }
        $index.duplicates++
        try {
            if ((Get-LtVersion $index.rows[$id]) -cne (Get-LtVersion $r)) { $index.rows[$id] = $null }
        } catch { $index.rows[$id] = $null }
    }
    foreach ($id in $index.rows.Keys) {
        try {
            if (!$index.rows[$id]) { throw 'Conflicting versions' }
            $index.buckets[$id] = Get-ProgressBucket $index.rows[$id]
        } catch { $index.buckets[$id] = 'unverified' }
    }
    return $index
}

function Get-ProgressTime($Value) {
    if ($Value -is [DateTimeOffset]) { return $Value.ToUniversalTime() }
    if ($Value -is [datetime] -and $Value.Kind -ne [DateTimeKind]::Unspecified) {
        return [DateTimeOffset]$Value.ToUniversalTime()
    }
    if ($Value -isnot [string] -or $Value -cnotmatch '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,7})?(?:Z|[+-]\d\d:\d\d)\z') {
        throw 'Expected an ISO timestamp with time zone.'
    }
    return [DateTimeOffset]::Parse($Value,[Globalization.CultureInfo]::InvariantCulture).ToUniversalTime()
}

function Get-ProgressCreation($Record,$Cutoff) {
    if ($Record.dispatch_id -isnot [string]) { throw 'Missing dispatch identity' }
    Assert-LtId $Record.dispatch_id
    $created = Get-ProgressTime $Record.created_at_utc
    if ($created -gt $Cutoff) { throw 'Future record' }
    if ($Record.receipt) {
        $accepted = Get-ProgressTime $Record.receipt.accepted_at_utc
        if ($accepted -lt $created -or $accepted -gt $Cutoff) { throw 'Invalid receipt time' }
    }
    if ($Record.result -and (Get-ProgressTime $Record.result.completed_at_utc) -gt $Cutoff) { throw 'Future result' }
    if ($Record.administrative_closure -and (Get-ProgressTime $Record.administrative_closure.closed_at_utc) -gt $Cutoff) {
        throw 'Future closure'
    }
    foreach ($attempt in $Record.attempts) {
        if (!$attempt.completed_at_utc) { continue }
        $finished = Get-ProgressTime $attempt.completed_at_utc
        if ($finished -lt $created -or $finished -gt $Cutoff) { throw 'Invalid attempt time' }
    }
    return $created
}

function Compare-ProgressSnapshots($Start,$Current,$Cutoff) {
    $remaining = [ordered]@{
        queued=0; in_flight=0; accepted=0; processing=0; deferred=0
        ambiguous=0; exhausted=0; blocked=0; needs_wes=0; wrong_room=0
    }
    $out = [ordered]@{
        status='available'; as_of_utc=$Cutoff.ToString('o'); original_backlog=0
        newly_completed=0; newly_completed_reporting_business_action=0; administratively_closed=0
        newly_received=0; longest_time_to_receipt_seconds=$null
        still_awaiting_receipt=0; oldest_wait_seconds=$null; remaining=$null
        missing=0; conflicts=0; invalid=0; baseline_unverified=$Start.invalid_ids
        new_arrivals=0; new_arrivals_completed=0; outside_cohort_unverified=$Current.invalid_ids
    }
    $original = @{}
    foreach ($id in $Start.rows.Keys) {
        $bucket = $Start.buckets[$id]
        if ($bucket -ceq 'unverified') { $out.baseline_unverified++; continue }
        if (!$remaining.Contains($bucket)) { continue }
        $prior = $Start.rows[$id]
        try { $created = Get-ProgressCreation $prior $Cutoff }
        catch { $out.baseline_unverified++; continue }
        $original[$id] = $true
        $out.original_backlog++
        if (!$Current.rows.ContainsKey($id)) { $out.missing++; continue }
        $now = $Current.rows[$id]
        if (!$now) { $out.conflicts++; continue }
        $state = $Current.buckets[$id]
        if ($state -cin 'unverified','synthetic') { $out.invalid++; continue }
        try {
            $when = Get-ProgressCreation $now $Cutoff
            $lostAttempt = $now.attempt_count -lt $prior.attempt_count
            for ($i=0; !$lostAttempt -and $i -lt $prior.attempt_count; $i++) {
                $lostAttempt = $prior.attempts[$i].attempt_id -cne $now.attempts[$i].attempt_id
            }
            if ($lostAttempt -or $prior.message_id -cne $now.message_id -or $prior.dispatch_id -cne $now.dispatch_id -or
                $prior.payload_hash -cne $now.payload_hash -or $created -ne $when -or
                ($prior.receipt -and (!$now.receipt -or (Get-LtVersion $prior.receipt) -cne (Get-LtVersion $now.receipt)))) {
                $out.conflicts++; continue
            }
        } catch { $out.invalid++; continue }
        if ($state -ceq 'closed') { $out.administratively_closed++; continue }
        # A message first received since the earlier view can already have
        # finished. Measure from creation, without guessing the wake-up path.
        if (!$prior.receipt -and $now.receipt) {
            $out.newly_received++
            $elapsed = [Math]::Floor(((Get-ProgressTime $now.receipt.accepted_at_utc) - $created).TotalSeconds)
            if ($null -eq $out.longest_time_to_receipt_seconds -or $elapsed -gt $out.longest_time_to_receipt_seconds) {
                $out.longest_time_to_receipt_seconds = $elapsed
            }
        }
        if ($state -ceq 'completed') {
            $out.newly_completed++
            if ($now.result.data.business_action_performed -is [bool] -and $now.result.data.business_action_performed) {
                $out.newly_completed_reporting_business_action++
            }
            continue
        }
        $remaining[$state]++
        if ($state -cin 'queued','in_flight') {
            $out.still_awaiting_receipt++
            $age = [Math]::Floor(($Cutoff - $created).TotalSeconds)
            if ($null -eq $out.oldest_wait_seconds -or $age -gt $out.oldest_wait_seconds) { $out.oldest_wait_seconds = $age }
        }
    }
    $out.remaining = [pscustomobject]$remaining
    foreach ($id in $Current.rows.Keys) {
        if ($original.ContainsKey($id)) { continue }
        $bucket = $Current.buckets[$id]
        if ($bucket -ceq 'unverified') { $out.outside_cohort_unverified++; continue }
        if ($Start.rows.ContainsKey($id) -or $bucket -cin 'closed','synthetic') { continue }
        try { $null = Get-ProgressCreation $Current.rows[$id] $Cutoff }
        catch { $out.outside_cohort_unverified++; continue }
        $out.new_arrivals++
        if ($bucket -ceq 'completed') { $out.new_arrivals_completed++ }
    }
    if ($out.missing + $out.conflicts + $out.invalid + $out.baseline_unverified + $out.outside_cohort_unverified) {
        $out.status = 'partial'
    }
    [pscustomobject]$out
}

$current = Get-ProgressIndex $Records
$counts = [ordered]@{
    completed=0; queued=0; in_flight=0; accepted=0; processing=0; deferred=0
    ambiguous=0; exhausted=0; blocked=0; needs_wes=0; wrong_room=0
    closed=0; synthetic=0; unverified=$current.invalid_ids; duplicate_rows=$current.duplicates
}
$reported = 0
$queuedWithoutAttempt = 0
$receiptsWithoutAttempt = 0
foreach ($id in $current.rows.Keys) {
    $r = $current.rows[$id]
    $bucket = $current.buckets[$id]
    $counts[$bucket]++
    # Only validated business rows contribute. An owner can accept during
    # startup. An empty central attempt history cannot identify the trigger.
    if ($bucket -cnotin 'unverified','synthetic','closed' -and $r.attempt_count -eq 0) {
        if ($bucket -ceq 'queued') { $queuedWithoutAttempt++ }
        elseif ($r.receipt) { $receiptsWithoutAttempt++ }
    }
    if ($bucket -eq 'completed' -and $r.result.data.business_action_performed -is [bool] -and
        $r.result.data.business_action_performed) { $reported++ }
}
$awaitingReceipt = $counts.queued + $counts.in_flight
$withReceipt = $counts.accepted + $counts.processing
$pending = $awaitingReceipt + $withReceipt
$exceptions = $counts.ambiguous + $counts.exhausted + $counts.blocked + $counts.needs_wes + $counts.wrong_room
$backlog = $pending + $counts.deferred + $exceptions
$report = [ordered]@{
    status=if ($counts.unverified) { 'partial' } else { 'available' }
    rows=$Records.Count; verified=($counts.completed + $backlog)
    completed=$counts.completed; completed_reporting_business_action=$reported
    backlog=$backlog; pending=$pending; deferred=$counts.deferred; exceptions=$exceptions
    breakdown=[pscustomobject]$counts
    # The first pair partitions pending. The remaining fields overlap existing
    # counts. Receipts span pending, deferred and terminal business records.
    intake=[pscustomobject][ordered]@{
        pending_awaiting_receipt=$awaitingReceipt; pending_with_receipt=$withReceipt
        queued_without_attempt=$queuedWithoutAttempt
        receipts_without_recorded_attempt=$receiptsWithoutAttempt
    }
}
if ($comparing) {
    $report.comparison = Compare-ProgressSnapshots (Get-ProgressIndex $BaselineRecords) $current (Get-ProgressTime $AsOfUtc)
}
[pscustomobject]$report
