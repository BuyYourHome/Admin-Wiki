# The locked manager still reads its own complete snapshot before a claim.
function Select-PrLocalSnapshot {
    param([AllowEmptyCollection()][object[]]$Items, [string]$Machine)
    $parents = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($row in $Items) {
        if ($row.destination.machine -ceq $Machine -and $row.state -ceq 'Queued' -and
            $row.parent_message_id -is [string] -and $row.parent_message_id) {
            [void]$parents.Add($row.parent_message_id)
        }
    }
    foreach ($row in $Items) {
        if ($row.destination.machine -ceq $Machine -or $parents.Contains([string]$row.message_id)) { $row }
    }
}
