# Independent, explicitly pinned deployment choice. Missing or failed
# Desktop observations must never switch an attempt to this transport.
function Test-PrLocalQueueRoute($Config,$Record) {
    $route=$Config.PSObject.Properties['local_queue_task_id']
    if (!$route) { return $false }
    $allowed=switch -CaseSensitive ($Config.expected_machine) {
        'WES-VIDEOEDITOR' { '01a05967-9a05-7081-a62e-616b2d8e61fd' } # Quickbooks
        'OFFICEASSIST'    { '01a03956-fe55-7f62-9c0a-17c18f763320' } # Email Monitor
        default           { throw 'LocalQueueRouteInvalid' }
    }
    if ($route.Value -isnot [string] -or $route.Value -cne $allowed) { throw 'LocalQueueRouteInvalid' }
    return ($Record.destination.task_id -ceq $allowed)
}

function Get-PrLocalQueueTarget($Config,$Record,[switch]$Claimed) {
    $pin=Get-PrDesktopPin $Config $Record.destination
    $count=if ($Claimed) { 1 } else { 0 }
    $state=if ($Claimed) { 'Delivery Attempted' } else { 'Queued' }
    if (!(Test-PrLocalQueueRoute $Config $Record) -or $Config.adapter_kind -cne 'CodexQueue' -or
        !(Test-PrReadinessIdentity $Record) -or $Record.authoritative -isnot [bool] -or !$Record.authoritative -or
        $Record.state -cne $state -or $Record.attempts -isnot [array] -or
        $Record.attempts.Count -ne $count -or $Record.attempt_count -ne $count -or
        $Record.source.project_room -isnot [string] -or !$Record.source.project_room.Trim() -or
        $Record.source.project_room.Trim() -ieq 'Email Monitor' -or
        $Record.source.task_id -isnot [string] -or $Record.source.task_id -cnotmatch '^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}\z' -or
        $Record.source.task_id -ieq '01a03956-fe55-7f62-9c0a-17c18f763320' -or
        $Record.source.task_id -ieq $pin.task_id -or $Record.parent_message_id -or
        ($Record.payload.PSObject.Properties['synthetic_test'] -and $Record.payload.synthetic_test) -or
        ($Record.PSObject.Properties['administrative_closure'] -and $Record.administrative_closure) -or $Record.receipt -or $Record.result) {
        throw 'LocalQueueRequiresObservedIdle'
    }
    return $pin
}

function Get-PrLocalQueueProof($Config,$Record,$CliProof,[switch]$Claimed) {
    $pin=Get-PrLocalQueueTarget $Config $Record -Claimed:$Claimed
    $hostProof=Get-PrActivationHost $Config $CliProof
    if ($hostProof -isnot [string] -or $hostProof -cnotmatch '^[0-9a-f]{64}\z') { throw 'ActivationHostUnverified' }
    Get-LtSha256 (@('LocalQueueOnly/v1',$hostProof,$pin.machine,$pin.project_id,$pin.task_id) -join '/')
}

function Assert-PrLocalQueueProof($Config,$Record,$CliProof,$Attempt,$Digest,$Expected) {
    $proof=Get-PrLocalQueueProof $Config $Record $CliProof -Claimed
    $actual=Get-PrAttemptReadinessProof $proof $Record $Attempt $Digest
    if (![string]::Equals($actual,$Expected,[StringComparison]::Ordinal)) { throw 'LocalQueueHostChanged' }
}
