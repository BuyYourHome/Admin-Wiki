# Use only an authenticated, already initialized channel on this user's current
# local Desktop. The host verifies the principal, endpoint, live session ID and
# installed method shapes before injection. Both callbacks must enforce the
# supplied remaining timeout, avoid cached replies and abort on session change.
# Exchange(request, remainingMs, sessionId) returns {session_id,id,result}.
# session_id is trusted transport metadata, not an extra field sent to Codex.
# VerifyRoom(taskId, remainingMs, sessionId) independently returns session_id,
# the five destination fields, archived, active_turns, total_turns, completed_turns,
# latest_turn_id, history_complete and history_sha256 (all ordered turn IDs,
# statuses and completion times). Metadata-only thread/read lacks this evidence.
# Neither callback may start a service, resume a room or expose message bodies.
function Get-PrRecipientObservation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Destination,
        [Parameter(Mandatory)][string]$SessionId,
        [Parameter(Mandatory)][scriptblock]$Exchange,
        [Parameter(Mandatory)][scriptblock]$VerifyRoom,
        [ValidateRange(1,10000)][int]$TimeoutMilliseconds = 5000
    )
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    $observationWatch = [Diagnostics.Stopwatch]::StartNew()
    $observerUuid = '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z'
    function Get-ObservationBudget {
        $timeLeft = $TimeoutMilliseconds - $observationWatch.ElapsedMilliseconds
        if ($timeLeft -le 0) { throw 'Deadline' }
        return [int]$timeLeft
    }
    function Assert-ObservedString($Actual, [string]$Expected) {
        if ($Actual -isnot [string] -or ![string]::Equals($Actual, $Expected, [StringComparison]::Ordinal)) {
            throw 'Mismatch'
        }
    }
    function Read-RoomEvidence {
        $room = & $VerifyRoom $subject.task_id (Get-ObservationBudget) $SessionId
        $null = Get-ObservationBudget
        if ($room -isnot [pscustomobject] -or $room -is [array]) { throw 'RoomMissing' }
        Assert-ObservedString $room.session_id $SessionId
        foreach ($field in $subject.Keys) { Assert-ObservedString $room.$field $subject[$field] }
        if (($room.active_turns -is [int] -or $room.active_turns -is [long]) -and $room.active_turns -gt 0) {
            throw 'RecipientBusy'
        }
        if ($room.archived -isnot [bool] -or $room.archived -or
            $room.history_complete -isnot [bool] -or !$room.history_complete) { throw 'RoomUnverified' }
        foreach ($field in 'active_turns','completed_turns','total_turns') {
            if (($room.$field -isnot [int] -and $room.$field -isnot [long]) -or $room.$field -lt 0) { throw 'Count' }
        }
        if ($room.active_turns -or $room.completed_turns -gt $room.total_turns -or
            ($room.total_turns -eq 0 -and $null -ne $room.latest_turn_id) -or
            ($room.total_turns -gt 0 -and ($room.latest_turn_id -isnot [string] -or $room.latest_turn_id -cnotmatch $observerUuid)) -or
            $room.history_sha256 -isnot [string] -or $room.history_sha256 -cnotmatch '^[a-fA-F0-9]{64}\z') { throw 'History' }
        # Snapshot scalar values now, even if the provider reuses an object.
        return [pscustomobject]@{
            total_turns=$room.total_turns; completed_turns=$room.completed_turns
            latest_turn_id=$room.latest_turn_id; history_sha256=$room.history_sha256
        }
    }
    function Read-ObservedMethod([ValidateSet('thread/read','thread/queue/list')][string]$Method) {
        $requestId = [guid]::NewGuid().ToString('N')
        $parameters = @{threadId=$subject.task_id}
        if ($Method -ceq 'thread/read') { $parameters.includeTurns = $false }
        else { $parameters.limit = 1 }
        $request = @{id=$requestId; method=$Method; params=$parameters}
        $reply = & $Exchange $request (Get-ObservationBudget) $SessionId
        $null = Get-ObservationBudget
        if ($reply -isnot [pscustomobject] -or $reply -is [array] -or $reply.PSObject.Properties['method'] -or
            ($reply.PSObject.Properties['error'] -and $null -ne $reply.error) -or $reply.result -isnot [pscustomobject] -or
            $reply.result -is [array]) { throw 'InvalidReply' }
        Assert-ObservedString $reply.session_id $SessionId
        Assert-ObservedString $reply.id $requestId
        if ($Method -ceq 'thread/queue/list') {
            if ($reply.result.data -isnot [array] -or $reply.result.data.Count -gt 1 -or
                ($null -ne $reply.result.nextCursor -and $reply.result.nextCursor -isnot [string])) { throw 'UnknownQueue' }
            # Count is the observed page count only. Any cursor prevents readiness.
            return [pscustomobject]@{count=$reply.result.data.Count; complete=($null -eq $reply.result.nextCursor)}
        }
        $thread = $reply.result.thread
        if ($thread -isnot [pscustomobject] -or $thread -is [array]) { throw 'InvalidThread' }
        Assert-ObservedString $thread.id $subject.task_id
        Assert-ObservedString $thread.cwd $subject.workspace
        if ($thread.PSObject.Properties['projectId']) { Assert-ObservedString $thread.projectId $subject.project_id }
        if ($thread.PSObject.Properties['archived'] -and ($thread.archived -isnot [bool] -or $thread.archived)) { throw 'Archived' }
        $runtime = $thread.status.type
        if ($runtime -is [string] -and $runtime -ceq 'active') { throw 'RecipientBusy' }
        if ($runtime -isnot [string] -or $runtime -cnotin 'idle','notLoaded') { throw 'NotReady' }
        return $runtime
    }
    try {
        if ([string]::IsNullOrWhiteSpace($SessionId)) { throw 'NoSession' }
        $subject = [ordered]@{}
        foreach ($field in 'machine','task_id','project_room','project_id','workspace') {
            $value = $Destination.$field
            if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value)) { throw 'Pin' }
            $subject[$field] = $value
        }
        Assert-ObservedString $subject.machine $env:COMPUTERNAME
        if ($subject.task_id -cnotmatch $observerUuid -or $subject.project_id -cnotmatch $observerUuid -or
            $subject.workspace -notmatch '^[a-z]:\\' -or [IO.Path]::GetFullPath($subject.workspace) -cne $subject.workspace) { throw 'Pin' }
        $prior = Read-RoomEvidence
        $firstRuntime = Read-ObservedMethod 'thread/read'
        $page = Read-ObservedMethod 'thread/queue/list'
        $lastRuntime = Read-ObservedMethod 'thread/read'
        Assert-ObservedString $lastRuntime $firstRuntime
        $current = Read-RoomEvidence
        foreach ($field in 'total_turns','completed_turns','latest_turn_id','history_sha256') {
            if ($prior.$field -cne $current.$field) { throw 'HistoryChanged' }
        }
        $null = Get-ObservationBudget
        [pscustomobject]@{
            machine=$subject.machine; task_id=$subject.task_id; project_room=$subject.project_room
            project_id=$subject.project_id; workspace=$subject.workspace; runtime=$lastRuntime
            archived=$false; active_turns=0; total_turns=$current.total_turns; completed_turns=$current.completed_turns
            latest_turn_id=$current.latest_turn_id; history_sha256=$current.history_sha256
            pending_count=$page.count; pending_complete=$page.complete
        }
    } catch {
        # Never propagate callback errors or raw Desktop/queue content to evidence.
        if ($_.Exception.Message -ceq 'RecipientBusy') { throw 'RecipientBusy' }
        throw 'RecipientObservationUnavailable'
    }
}
