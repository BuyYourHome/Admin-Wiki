# Use this index twice. The manager builds its own under its existing queue lock.
# Work keys come from the recipient's Get-PrWorkKeys (included at build time).
# Closed business work still counts as evidence of a possible duplicate.
function Test-PrPrivateHistory($Record) {
    # Exact versions from the separate OA pilot journals. A changed record,
    # another attempt or a merely similar synthetic message cannot qualify.
    if ($Record.authoritative -ne $true -or $Record.payload.synthetic_test -isnot [bool] -or
        !$Record.payload.synthetic_test -or $Record.message_type -cne 'status' -or
        $Record.attempt_count -ne 1 -or @($Record.attempts).Count -ne 1) { return $false }
    $versions = @{
        'lt-aecb31636abb42288bb1a38d3861b5e1'='251917e04d6a1ad2d14ceb5fddd458a2b92b03953f81b56b080d3ca186fe35a4'
        'lt-cdab66b6081b4884a3d69a3598b00b6d'='db65be5c492c56bf8f15aa891f561971404885ef9103021f93da884ee2d77e56'
        'lt-05953ea84485439e99b9c8e251ef6b99'='5bd16beb62e8e83992eef2752f3e3b46ed40641e94eee9f5f0d250a24291782a'
    }
    $expected = $versions[[string]$Record.attempts[0].attempt_id]
    if (!$expected -or (Get-LtVersion $Record) -cne $expected -or !(Test-PrMessageHashValid $Record)) { return $false }
    return ((Test-PrAdministrativeClosure $Record) -or ((Test-LtCompleted $Record) -and
        $Record.result.data.business_action_performed -is [bool] -and !$Record.result.data.business_action_performed))
}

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
        if (!$parent -or $parent.authoritative -ne $true -or $parent.message_id -cne $Record.parent_message_id -or
            $parent.administrative_closure -or !(Test-LtCompleted $parent)) { return 'Dependency' }
    }
    return 'Eligible'
}
