# The bound host supplies the session, immutable local room pins and bounded
# callbacks. Queue fields never supply a project, workspace, command or channel.
function Get-PrDispatchReadiness {
    param(
        [string]$Reason, $Record, $Index, [hashtable]$Tick, $Desktop,
        [scriptblock]$RemainingMilliseconds, [switch]$BeforeSubmission
    )
    if ($Reason -cne 'Eligible') { return $Reason }
    $task = $Record.destination.task_id
    if (!$BeforeSubmission) {
        $check = Get-PrConflictReason $Record $Index
        if ($check -cne 'Eligible') { return $check }
        if ($Tick.deferred.ContainsKey($task)) { return $Tick.deferred[$task] }
    }
    if (!$Desktop) { return 'ObserverUnavailable' }
    $pins = @($Desktop.pins | Where-Object {
        $_.machine -ceq $Record.destination.machine -and $_.project_room -ceq $Record.destination.project_room -and
        $_.task_id -ceq $task
    })
    if ($pins.Count -ne 1) { return 'RoomIdentityUnknown' }
    $observe = {
        param($target)
        Get-PrRecipientObservation -Destination $target -SessionId $Desktop.session_id -Exchange $Desktop.exchange -VerifyRoom $Desktop.verify_room
    }
    $arguments = @{
        Destination=$pins[0]; Observe=$observe; Opened=$Tick.opened
        ReserveMilliseconds=225000; RemainingMilliseconds=$RemainingMilliseconds
    }
    if ($BeforeSubmission) {
        # The adapter re-observes without launching. A newly busy or unloaded
        # room after a claim must not receive a stale submission.
        $arguments.Opened = @{}
        $arguments.Open = { throw 'NoActivationAfterClaim' }
        $arguments.ReserveMilliseconds = 15000
    } elseif ($Desktop.open) {
        $arguments.Open = $Desktop.open
    }
    $gate = Invoke-PrRecipientReadiness @arguments
    if ($gate.status -cne 'Ready') {
        if (!$BeforeSubmission) { $Tick.deferred[$task] = $gate.reason }
        return $gate.reason
    }
    return 'Eligible'
}

# No session bootstrap is permitted in a review package. A release needs a
# separately reviewed machine-local binding in both the worker and adapter.
function Get-PrBoundDesktop { return $null }
