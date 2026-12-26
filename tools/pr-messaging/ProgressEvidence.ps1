# Shared evidence checks for message counts and workflow summaries. No queue access.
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
