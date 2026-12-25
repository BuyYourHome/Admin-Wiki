# Development only. These functions accept streams supplied by a supervising
# host. Never infer a connection from a console, an argument or a saved file.
# The protocol carries a challenge and a minimal turn observation only.
function New-IeCommandChannel([IO.Stream]$FromPeer,[IO.Stream]$ToPeer) {
    if (!$FromPeer.CanRead -or !$ToPeer.CanWrite) { throw 'Missing command streams' }
    @{ read=$FromPeer; write=$ToPeer; sequence=0; closed=$false; pending=$null; buffer=[byte[]]::new(1024) }
}

function Close-IeCommandChannel($Link) {
    if ($Link.closed) { return }
    $Link.closed=$true
    try { $Link.write.Dispose() } finally { $Link.read.Dispose() }
}

function Get-IeTimeLeft($Deadline) {
    $left=$Deadline.limit-$Deadline.watch.ElapsedMilliseconds
    if ($left -le 0) { throw 'Host check expired' }
    [int]$left
}

function Write-IeFrame($Link,[string]$Text,$Deadline) {
    if ($Link.closed -or $Text -cnotmatch '^[A-Za-z0-9_.:+|-]{1,1023}\z') { throw 'Invalid command frame' }
    $bytes=[Text.Encoding]::ASCII.GetBytes($Text+[char]10)
    $null=Get-IeTimeLeft $Deadline
    $write=$Link.write.WriteAsync($bytes,0,$bytes.Length)
    if (!$write.Wait((Get-IeTimeLeft $Deadline))) { throw 'Host write expired' }
    if (!$Link.write.FlushAsync().Wait((Get-IeTimeLeft $Deadline))) { throw 'Host flush expired' }
}

function Read-IeFrame($Link,$Deadline) {
    if ($Link.closed) { throw 'Closed command stream' }
    $bytes=$Link.buffer
    $used=0
    while ($used -lt $bytes.Length) {
        $null=Get-IeTimeLeft $Deadline
        $read=$Link.pending
        $Link.pending=$null
        if (!$read) { $read=$Link.read.ReadAsync($bytes,$used,$bytes.Length-$used) }
        if (!$read.Wait((Get-IeTimeLeft $Deadline))) { throw 'Host read expired' }
        $count=$read.GetAwaiter().GetResult()
        if (!$count) { throw 'Host unavailable' }
        $used+=$count
        if ($bytes[$used-1] -eq 10) {
            $line=[Text.Encoding]::ASCII.GetString($bytes,0,$used-1)
            if ($line -cnotmatch '^[A-Za-z0-9_.:+|-]{1,1023}\z') { throw 'Invalid command frame' }
            return $line
        }
    }
    throw 'Oversized command frame'
}

function Request-IeCommandObservation($Link) {
    if ($Link.closed) { return $null }
    $deadline=@{watch=[Diagnostics.Stopwatch]::StartNew();limit=2000}
    try {
        $Link.sequence++
        $query="IE1|$($Link.sequence)|$([guid]::NewGuid().ToString('N'))|$PID"
        Write-IeFrame $Link $query $deadline
        $wire=Read-IeFrame $Link $deadline
        $fields=$wire.Split('|')
        if (!$wire.StartsWith($query+'|',[StringComparison]::Ordinal) -or $fields.Count -ne 13 -or
            $fields[12] -cnotmatch '^[A-F0-9]{64}\z' -or
            ($fields[11] -and $fields[11] -cnotmatch '^[A-F0-9]{64}\z') -or
            $fields[4] -cne $env:CODEX_TOOL_CALL_ID -or $fields[5] -cne $env:CODEX_THREAD_ID -or
            $fields[8] -cnotin 'userMessage','automation_run') { throw 'Unmatched host response' }
        $null=Get-IeTimeLeft $deadline
        # All returned values go through the same room, policy and time checks.
        [pscustomobject]@{
            command_id=$fields[4]; thread=$fields[5]; turn=$fields[6]; project=$fields[7]
            status='inProgress'; event=$fields[8]; due_utc=$null
            automation_id=$(if ($fields[9]) { $fields[9] })
            current_time_iso=$(if ($fields[10]) { $fields[10] })
            previous_success=$(if ($fields[11]) { $fields[11] })
            command_history=$fields[12]
        }
    } catch {
        Close-IeCommandChannel $Link
        return $null
    }
}

# One supervised child for exactly one command. The host supplies the Process
# object at spawn. The child never selects the turn, command or authority.
function New-IeCommandSession($State,[Diagnostics.Process]$Child) {
    if ($State.closed -or !$State.active -or $Child.HasExited -or
        $State.boundCommand -ceq $State.active.command_id) { throw 'Missing or already bound command' }
    $State.boundCommand=$State.active.command_id
    [pscustomobject]@{
        link=New-IeCommandChannel $Child.StandardOutput.BaseStream $Child.StandardInput.BaseStream
        child=$Child; command=$State.active.command_id; turn=$State.turn; thread=$State.thread
    }
}

function Answer-IeCommandQuery($State,$Session,[scriptblock]$ObserveCurrent,
    [ValidateRange(0,10000)][int]$WaitMilliseconds=0) {
    $link=$Session.link
    if ($link.closed) { return $false }
    try {
        # No deadline between questions. Keep one pending read so the host
        # can handle lifecycle events while the child is doing other work.
        if ($State.closed -or !$State.active -or $Session.child.HasExited -or
            $State.boundCommand -cne $Session.command) { throw 'Command ended' }
        if (!$link.pending) { $link.pending=$link.read.ReadAsync($link.buffer,0,$link.buffer.Length) }
        if (!$link.pending.Wait($WaitMilliseconds)) { return $false }
        $deadline=@{watch=[Diagnostics.Stopwatch]::StartNew();limit=2000}
        $query=Read-IeFrame $link $deadline
        $link.sequence++
        if ($query -cnotmatch '^IE1\|([1-9][0-9]{0,8})\|([0-9a-f]{32})\|([1-9][0-9]{0,9})\z' -or
            $Matches[1] -cne [string]$link.sequence -or $Matches[3] -cne [string]$Session.child.Id -or
            $Session.child.HasExited -or $State.closed -or $Session.thread -cne $State.thread -or
            $Session.turn -cne $State.turn -or $Session.command -cne $State.active.command_id) {
            throw 'Mismatched command query'
        }
        $challenge=$Matches[2]
        # Acquire the current turn after the request, even when no interrupt
        # arrived. A cached PreToolUse alone is inadequate.
        Assert-IeCurrentDesktop $State (& $ObserveCurrent $challenge) $challenge
        $view=Get-IeHostObservation $State $Session.command
        if ($null -eq $view -or $Session.child.HasExited -or $State.boundCommand -cne $Session.command) {
            throw 'Lost command authority'
        }
        $answer=@($query,$view.command_id,$view.thread,$view.turn,$view.project,$view.event,
            $view.automation_id,$view.current_time_iso,$view.previous_success,$view.command_history) -join '|'
        Write-IeFrame $link $answer $deadline
        return $true
    } catch {
        Clear-IeHostObservation $State -Close
        Close-IeCommandChannel $link
        return $false
    }
}
