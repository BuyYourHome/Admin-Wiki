# Summarize one supplied canonical List snapshot. No I/O against the queue.
# Counts describe messages, never unique invoices, authorization or eligibility.
[CmdletBinding()]
param([Parameter(Mandatory)][AllowNull()][AllowEmptyCollection()][object[]]$Records)

$ErrorActionPreference = 'Stop'
$WarningPreference = 'Stop'
if ($null -eq $Records) { throw 'A snapshot is required. Null cannot establish an empty backlog.' }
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

$counts = [ordered]@{
    completed=0; queued=0; in_flight=0; accepted=0; processing=0; deferred=0
    ambiguous=0; exhausted=0; blocked=0; needs_wes=0; wrong_room=0
    closed=0; synthetic=0; unverified=0; duplicate_rows=0
}
# Count an identical repeated row once. A conflicting version invalidates the
# entire identity irrespective of order. Never select the more favorable state.
$unique = @{}
foreach ($r in $Records) {
    if ($r.message_id -isnot [string]) { $counts.unverified++; continue }
    try { Assert-LtId $r.message_id } catch { $counts.unverified++; continue }
    $id = $r.message_id
    if (!$unique.ContainsKey($id)) { $unique[$id] = $r; continue }
    $counts.duplicate_rows++
    try {
        if ($unique[$id] -and (Get-LtVersion $unique[$id]) -cne (Get-LtVersion $r)) { $unique[$id] = $null }
    } catch { $unique[$id] = $null }
}
$reported = 0
$queuedWithoutAttempt = 0
$receiptsWithoutAttempt = 0
foreach ($r in $unique.Values) {
    try {
        if (!$r) { throw 'Conflicting versions' }
        $bucket = Get-ProgressBucket $r
        $counts[$bucket]++
        # Only validated business rows contribute. An owner can accept during
        # startup. An empty central attempt history cannot identify the trigger.
        if ($bucket -cnotin 'synthetic','closed' -and $r.attempt_count -eq 0) {
            if ($bucket -ceq 'queued') { $queuedWithoutAttempt++ }
            elseif ($r.receipt) { $receiptsWithoutAttempt++ }
        }
        if ($bucket -eq 'completed' -and $r.result.data.business_action_performed -is [bool] -and
            $r.result.data.business_action_performed) { $reported++ }
    } catch { $counts.unverified++ }
}
$awaitingReceipt = $counts.queued + $counts.in_flight
$withReceipt = $counts.accepted + $counts.processing
$pending = $awaitingReceipt + $withReceipt
$exceptions = $counts.ambiguous + $counts.exhausted + $counts.blocked + $counts.needs_wes + $counts.wrong_room
$backlog = $pending + $counts.deferred + $exceptions
[pscustomobject][ordered]@{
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
