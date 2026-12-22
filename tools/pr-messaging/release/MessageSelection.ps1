# Use this index twice. The manager builds its own under its existing queue lock.
# Work keys come from the recipient's Get-PrWorkKeys (included at build time).
# Closed business work still counts as evidence of a possible duplicate.
function New-PrConflictIndex {
    param([AllowEmptyCollection()][object[]]$Records)
    $byId = @{}
    $byKey = [hashtable]::new([StringComparer]::Ordinal)
    $conflicts = @{}
    foreach ($item in $Records) {
        $id = [string]$item.message_id
        if (!$id -or $byId.ContainsKey($id)) { throw 'UntrustedInventoryIdentity' }
        $byId[$id] = $item
        $scope = "$($item.destination.machine)/$($item.destination.project_room)/"
        foreach ($key in (Get-PrWorkKeys $item)) {
            $match = $scope + $key
            if (!$byKey.ContainsKey($match)) { $byKey[$match] = $id }
            elseif ($byKey[$match] -cne $id) {
                $conflicts[$id] = $true
                $conflicts[$byKey[$match]] = $true
            }
        }
    }
    return @{ byId=$byId; conflicts=$conflicts }
}

function Get-PrConflictReason($Record, $Index) {
    if (!$Index.byId.ContainsKey($Record.message_id)) { return 'MissingSnapshotRecord' }
    if ($Record.state -cne 'Queued' -or $Record.administrative_closure -or
        $Record.receipt -or $Record.result -or $Record.payload.synthetic_test -eq $true) { return 'ManualReview' }
    if ($Index.conflicts.ContainsKey($Record.message_id)) { return 'DuplicateRisk' }
    # Preserve earlier evidence. Only a recorded, final non-submission is eligible
    # for the inherited bounded retry rules, never an uncertain outcome.
    $seen = @{}
    foreach ($attempt in $Record.attempts) {
        if (!$attempt.attempt_id -or $seen.ContainsKey($attempt.attempt_id) -or
            $attempt.outcome -cne 'NotDelivered' -or !$attempt.completed_at_utc) { return 'UncertainAttempt' }
        $seen[$attempt.attempt_id] = $true
    }
    if ($seen.Count -ne $Record.attempt_count) { return 'UncertainAttempt' }
    if ($Record.parent_message_id) {
        $parent = $Index.byId[$Record.parent_message_id]
        if (!$parent -or !(Test-LtCompleted $parent)) { return 'Dependency' }
    }
    return 'Eligible'
}
