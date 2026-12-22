# Host-local readiness check for an already eligible, pinned, unheld recipient.
# Caller verifies the principal and supplies bounded callbacks to the SAME Desktop
# session. Destination pins machine, task_id, project_room, project_id and workspace.
# Observe(destination) must return the same identity fields, runtime, archived,
# active_turns, total_turns, completed_turns, latest_turn_id, history_sha256
# (ordered IDs, states and completion times), pending_complete and pending_count.
# Open(destination) returns true for a launch only. It never supplies readiness.
# RemainingMilliseconds() measures the tick budget. Opened is shared for one tick.
# The result's opened flag records an attempt, including an uncertain launch.
function Invoke-PrRecipientReadiness {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Destination,
        [Parameter(Mandatory)][AllowNull()][scriptblock]$Observe,
        [scriptblock]$Open = {
            param($Target)
            Start-Process -FilePath ('codex://threads/' + $Target.task_id) -WindowStyle Hidden -ErrorAction Stop
            return $true
        },
        [Parameter(Mandatory)][hashtable]$Opened,
        [Parameter(Mandatory)][scriptblock]$RemainingMilliseconds,
        [Parameter(Mandatory)][ValidateRange(0,2147483647)][int]$ReserveMilliseconds,
        [ValidateRange(1,30000)][int]$ActivationTimeoutMilliseconds = 30000,
        [ValidateRange(1,5000)][int]$PollMilliseconds = 1000,
        [scriptblock]$Delay = { param($Milliseconds) Start-Sleep -Milliseconds $Milliseconds }
    )
    $ErrorActionPreference = 'Stop'
    $didOpen = $false
    function Result([string]$Reason) {
        [pscustomobject]@{
            status = if ($Reason -ceq 'VerifiedIdle') { 'Ready' } else { 'Deferred' }
            reason = $Reason
            opened = $didOpen
        }
    }
    function HasBudget([int]$Cost = 0) {
        $left = & $RemainingMilliseconds
        return (($left -is [int] -or $left -is [long] -or $left -is [double]) -and
            ![double]::IsNaN($left) -and ![double]::IsInfinity($left) -and
            $left -gt ([long]$ReserveMilliseconds + $Cost))
    }
    $uuid = '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z'
    $failure = 'InvalidDestination'
    try {
        $pin = [ordered]@{}
        foreach ($key in 'machine','task_id','project_room','project_id','workspace') {
            $v = $Destination.$key
            if ($v -isnot [string] -or [string]::IsNullOrWhiteSpace($v)) { return Result 'InvalidDestination' }
            $pin[$key] = $v
        }
        if ($pin.machine -cne $env:COMPUTERNAME -or $pin.task_id -cnotmatch $uuid -or
            $pin.project_id -cnotmatch $uuid -or $pin.workspace -notmatch '^[a-z]:\\' -or
            [IO.Path]::GetFullPath($pin.workspace) -cne $pin.workspace) { return Result 'InvalidDestination' }
        if (!$Observe) { return Result 'ObserverUnavailable' }
        if ($Opened.ContainsKey($pin.task_id)) { return Result 'ActivationAlreadyAttempted' }

        $baseline = $null
        $idleSeen = $false
        # Do not shadow the caller's worker $watch used by the budget callback.
        $readinessWatch = [Diagnostics.Stopwatch]::new()
        $waited = 0
        while ($true) {
            $failure = 'BudgetUnknown'
            if (!(HasBudget)) { return Result 'InsufficientBudget' }
            if ($readinessWatch.ElapsedMilliseconds -ge $ActivationTimeoutMilliseconds) { return Result 'ActivationTimeout' }
            $failure = 'ObservationUnavailable'
            $sample = & $Observe ([pscustomobject]$pin)
            if (!$sample -or $sample -is [array]) { return Result 'ObservationUnavailable' }
            foreach ($key in $pin.Keys) {
                if ($sample.$key -isnot [string] -or ![string]::Equals($pin[$key], $sample.$key, [StringComparison]::Ordinal)) {
                    return Result 'IdentityMismatch'
                }
            }
            if ($sample.archived -isnot [bool] -or $sample.archived) { return Result 'ArchivedOrUnknown' }
            foreach ($key in 'active_turns','completed_turns','total_turns','pending_count') {
                if (($sample.$key -isnot [int] -and $sample.$key -isnot [long]) -or $sample.$key -lt 0) {
                    return Result 'IncompleteObservation'
                }
            }
            if ($sample.active_turns -or $sample.runtime -ceq 'active') { return Result 'Busy' }
            if ($sample.runtime -isnot [string] -or $sample.runtime -cnotin 'idle','notLoaded') { return Result 'UnknownRuntime' }
            if ($sample.pending_complete -isnot [bool] -or !$sample.pending_complete -or $sample.pending_count) {
                return Result 'PendingOrUnknown'
            }
            if (!$sample.PSObject.Properties['latest_turn_id'] -or $sample.completed_turns -gt $sample.total_turns -or
                ($sample.total_turns -gt 0 -and ($sample.latest_turn_id -isnot [string] -or $sample.latest_turn_id -cnotmatch $uuid)) -or
                ($sample.total_turns -eq 0 -and $null -ne $sample.latest_turn_id) -or
                $sample.history_sha256 -isnot [string] -or $sample.history_sha256 -cnotmatch '^[a-fA-F0-9]{64}\z') {
                return Result 'InvalidHistory'
            }
            $history = $sample.total_turns,$sample.completed_turns,$sample.latest_turn_id,$sample.history_sha256 -join '/'
            if ($null -eq $baseline) { $baseline = $history }
            elseif ($history -cne $baseline) { return Result 'HistoryChanged' }
            $failure = 'BudgetUnknown'
            if (!(HasBudget)) { return Result 'InsufficientBudget' }
            if ($readinessWatch.ElapsedMilliseconds -ge $ActivationTimeoutMilliseconds) { return Result 'ActivationTimeout' }
            if ($sample.runtime -ceq 'idle') {
                if ($idleSeen) { return Result 'VerifiedIdle' }
                $idleSeen = $true
                continue
            }
            if ($idleSeen) { return Result 'RuntimeChanged' }
            if (!$didOpen) {
                if (!(HasBudget $ActivationTimeoutMilliseconds)) { return Result 'InsufficientBudget' }
                # Consume before launch. A throw or unknown result may still have opened the chat.
                $Opened[$pin.task_id] = $true
                $didOpen = $true
                $failure = 'ActivationUnconfirmed'
                $readinessWatch.Start()
                $started = & $Open ([pscustomobject]$pin)
                if ($started -isnot [bool] -or !$started) { return Result 'ActivationUnconfirmed' }
                continue
            }
            if ([math]::Max([long]$waited, $readinessWatch.ElapsedMilliseconds) + $PollMilliseconds -ge $ActivationTimeoutMilliseconds) {
                return Result 'ActivationTimeout'
            }
            if (!(HasBudget $PollMilliseconds)) { return Result 'InsufficientBudget' }
            $failure = 'ObservationUnavailable'
            $null = & $Delay $PollMilliseconds
            $waited += $PollMilliseconds
        }
    } catch { return Result $failure }
}
