# The bound host supplies the session, immutable local room pins and bounded
# callbacks. Queue fields never supply a project, workspace, command or channel.
function Get-PrDispatchReadiness {
    param(
        [string]$Reason, $Record, $Index, [hashtable]$Tick, $Desktop,
        [scriptblock]$RemainingMilliseconds, [switch]$BeforeSubmission, [string]$ExpectedProof,
        [string]$AttemptId, [string]$ConfigHash
    )
    $task = $Record.destination.task_id
    if (!$BeforeSubmission) {
        # No subsequent decision may accidentally reuse an earlier pass.
        if (!$Tick.ContainsKey('proofs')) { $Tick.proofs = @{} }
        $Tick.proofs.Remove($task)
    }
    if ($Reason -cne 'Eligible') { return $Reason }
    if ($BeforeSubmission -and $ExpectedProof -cnotmatch '^[0-9a-f]{64}\z') { return 'MissingReadinessProof' }
    if (!$BeforeSubmission) {
        $check = Get-PrConflictReason $Record $Index
        if ($check -cne 'Eligible') { return $check }
        if ($Tick.deferred.ContainsKey($task)) { return $Tick.deferred[$task] }
    }
    $arguments=@{Record=$Record;Desktop=$Desktop;RemainingMilliseconds=$RemainingMilliseconds}
    if ($BeforeSubmission) {
        $gate=Get-PrDesktopReadiness @arguments -Opened @{} -NoActivation -ReserveMilliseconds 15000
    } else {
        $gate=Get-PrDesktopReadiness @arguments -Opened $Tick.opened -ReserveMilliseconds 225000
    }
    if ($gate.status -cne 'Ready') {
        if (!$BeforeSubmission) { $Tick.deferred[$task] = $gate.reason }
        return $gate.reason
    }
    if ($BeforeSubmission) {
        $actual = $gate.proof
        if ($Desktop.ContainsKey('binding')) {
            $actual = Get-PrAttemptReadinessProof $gate.proof $Record $AttemptId $ConfigHash
        }
        if (![string]::Equals($ExpectedProof,$actual,[StringComparison]::Ordinal)) { return 'ReadinessProofChanged' }
    } else {
        $Tick.proofs[$task] = $gate.proof
    }
    return 'Eligible'
}

# Share the observation only. Normal dispatch and isolated validation each
# enforce their own eligibility, hold and replay checks before reaching here.
function Get-PrDesktopReadiness {
    param($Record,$Desktop,[scriptblock]$RemainingMilliseconds,[hashtable]$Opened,
        [int]$ReserveMilliseconds,[switch]$NoActivation)
    if (!$Desktop -or $Desktop.session_id -isnot [string] -or [string]::IsNullOrWhiteSpace($Desktop.session_id)) {
        return [pscustomobject]@{status='Deferred';reason='ObserverUnavailable'}
    }
    $boundSession = $Desktop.session_id
    $task = $Record.destination.task_id
    $pins = @($Desktop.pins | Where-Object {
        $_.machine -ceq $Record.destination.machine -and $_.project_room -ceq $Record.destination.project_room -and
        $_.task_id -ceq $task
    })
    if ($pins.Count -ne 1) { return [pscustomobject]@{status='Deferred';reason='RoomIdentityUnknown'} }
    $observe = {
        param($target,$timeout)
        if (![string]::Equals($boundSession,$Desktop.session_id,[StringComparison]::Ordinal)) { throw 'SessionChanged' }
        if ($Desktop -is [hashtable] -and $Desktop.ContainsKey('metadata_contract')) {
            if ($Desktop.metadata_contract -cne 'PrDesktop/v1') { throw 'UnknownDesktopContract' }
            # The same authenticated channel supplies both metadata snapshots
            # and the intervening read/list/read. Runtime can change between
            # observations during activation, never within one observation.
            $channel = $Desktop.exchange
            if ($Desktop.ContainsKey('binding')) {
                $channel = {
                    param($rpc,$timeLeft,$sourceSession)
                    Invoke-PrDesktopRead $Desktop.binding $rpc $timeLeft $sourceSession
                }
            }
            $checks = [Collections.Generic.List[string]]::new()
            $verify = {
                param($id,$budget,$session)
                if ($id -cne $target.task_id -or $session -cne $boundSession) { throw 'IdentityChanged' }
                $metadata = Get-PrDesktopMetadata -Destination $target -SessionId $session -Exchange $channel -TimeoutMilliseconds $budget
                $checks.Add($metadata.runtime)
                $metadata
            }
            $observed = Get-PrRecipientObservation -Destination $target -SessionId $boundSession -Exchange $channel -VerifyRoom $verify -TimeoutMilliseconds $timeout
            if ($checks.Count -ne 2 -or $checks[0] -cne $observed.runtime -or $checks[1] -cne $observed.runtime) {
                throw 'RuntimeChanged'
            }
            return $observed
        }
        Get-PrRecipientObservation -Destination $target -SessionId $boundSession -Exchange $Desktop.exchange -VerifyRoom $Desktop.verify_room -TimeoutMilliseconds $timeout
    }
    $arguments = @{
        Destination=$pins[0]; Observe=$observe; SessionId=$boundSession
        Opened=$Opened; ReserveMilliseconds=$ReserveMilliseconds; RemainingMilliseconds=$RemainingMilliseconds
        NoActivation=$NoActivation
    }
    if (!$NoActivation) {
        if ($Desktop.ContainsKey('binding')) {
            if ($Desktop.binding.allow_open) {
                $arguments.Open = { param($room) Open-PrPinnedRoom $Desktop.binding $room }
            }
        } elseif ($Desktop.open) { $arguments.Open = $Desktop.open }
    }
    $gate = Invoke-PrRecipientReadiness @arguments
    if ($gate.status -ceq 'Ready' -and ($gate.proof -isnot [string] -or $gate.proof -cnotmatch '^[0-9a-f]{64}\z' -or
        ![string]::Equals($boundSession,$Desktop.session_id,[StringComparison]::Ordinal))) {
        return [pscustomobject]@{status='Deferred';reason='ProofUnavailable'}
    }
    return $gate
}

# A missing configuration never starts a proxy or opens a room.
function Get-PrBoundDesktop($Config,$Target,$CliProof,[switch]$AllowActivation) {
    if (!$Config -or !$Target -or !$CliProof) { return $null }
    Connect-PrRecipientDesktop $Config $Target $CliProof -AllowActivation:$AllowActivation
}
