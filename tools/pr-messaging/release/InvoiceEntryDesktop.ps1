# Development only. This file neither installs a hook nor reads a transcript.
# A real provider must answer each call from the live host, including checks
# within a command. Do not read a script argument or a cached JSON file here.
function Read-IeHostEvidence { return $null }

function Read-IeDesktopTurn {
    $observation = Read-IeHostEvidence
    if ($null -eq $observation) { return $null }
    if ($observation -isnot [pscustomobject] -or
        $observation.command_id -isnot [string] -or !$observation.command_id -or
        $observation.command_id -cne $env:CODEX_TOOL_CALL_ID) { throw 'Wrong owner command' }
    $observation
}

function Assert-IeHookScope($Hook,[string]$Event,[string]$Tool,[string]$Thread,[string]$Turn) {
    if ($Hook -isnot [pscustomobject] -or $Hook.hook_event_name -isnot [string] -or
        $Hook.hook_event_name -cne $Event -or $Hook.tool_name -isnot [string] -or
        $Hook.tool_name -cne $Tool -or $Hook.session_id -isnot [string] -or
        $Hook.session_id -cne $Thread -or $Hook.turn_id -isnot [string] -or
        $Hook.turn_id -cne $Turn -or $Hook.cwd -isnot [string] -or
        $Hook.cwd -ine 'C:\Codex\Wiki Files' -or $Hook.agent_id -or $Hook.agent_type -or
        $Hook.tool_use_id -isnot [string] -or !$Hook.tool_use_id.Trim() -or
        $Hook.tool_input -isnot [pscustomobject]) { throw 'Wrong Desktop event context' }
}

function Read-IeToolResult($Hook) {
    $r = $Hook.tool_response
    if ($r -isnot [pscustomobject] -or $r.isError -isnot [bool] -or $r.isError -or
        $null -ne $r.structuredContent -or
        $r.content -isnot [array] -or $r.content.Count -ne 1 -or
        $r.content[0].type -isnot [string] -or $r.content[0].type -cne 'text' -or
        $r.content[0].text -isnot [string] -or !$r.content[0].text.TrimStart().StartsWith('{')) {
        throw 'Incomplete Desktop result'
    }
    # Suppress parser details. They can include excerpts from a private turn.
    try { $result = ConvertFrom-Json -InputObject $r.content[0].text -ErrorAction Stop }
    catch { throw 'Unreadable Desktop result' }
    if ($result -isnot [pscustomobject]) { throw 'Incomplete Desktop result' }
    $result
}

function Assert-IeRoomRow($Row,[string]$Thread) {
    if ($Row -isnot [pscustomobject] -or $Row.id -isnot [string] -or $Row.id -cne $Thread -or
        $Row.kind -isnot [string] -or $Row.kind -cne 'codex' -or $Row.hostId -isnot [string] -or
        $Row.hostId -cne 'local' -or $Row.cwd -isnot [string] -or $Row.cwd -ine 'C:\Codex\Wiki Files' -or
        ($null -ne $Row.archived -and ($Row.archived -isnot [bool] -or $Row.archived))) {
        throw 'Wrong Desktop room'
    }
}

function ConvertTo-IeTurnObservation($Evidence) {
    $thread = (Get-PrPickupRooms)['Invoice Entry']
    $call = $evidence.command
    if ($evidence -isnot [pscustomobject] -or
        $call.turn_id -isnot [string] -or !$call.turn_id -or
        $evidence.reads -isnot [array] -or !$evidence.reads.Count) { throw 'Missing Desktop evidence' }
    $turn = $call.turn_id
    Assert-IeHookScope $call PreToolUse Bash $thread $turn
    $list = $evidence.listing
    Assert-IeHookScope $list PostToolUse mcp__codex_app__list_threads $thread $turn
    $argsList = $list.tool_input
    if ($argsList.mode -isnot [string] -or $argsList.mode -cne 'history' -or
        $argsList.hostId -isnot [string] -or $argsList.hostId -cne 'local' -or
        $argsList.source -isnot [string] -or $argsList.source -cne 'codex' -or
        $argsList.archived -isnot [bool] -or $argsList.archived) { throw 'Expected active local inventory' }
    $history = Read-IeToolResult $list
    $rows = @($history.threads | Where-Object { $_.id -ceq $thread })
    if ($history.threads -isnot [array] -or $rows.Count -ne 1 -or
        $rows[0].status -isnot [string] -or $rows[0].status -cne 'active') { throw 'Missing unique active room' }
    Assert-IeRoomRow $rows[0] $thread
    $project = $rows[0].projectId
    if ($project -isnot [string] -or $project -cne '3750c6a8-356e-41b1-b3af-3bdcec5543c3') { throw 'Wrong Desktop project' }

    # A read starts at the latest turn. Follow its item cursors back to the
    # beginning, never its history cursor into a different turn.
    $ids = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $cursors = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $calls = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    if (!$calls.Add($call.tool_use_id) -or !$calls.Add($list.tool_use_id)) { throw 'Repeated Desktop call' }
    $cursor = $null
    $initiator = $null
    $firstPage = $true
    foreach ($read in $evidence.reads) {
        Assert-IeHookScope $read PostToolUse mcp__codex_app__read_thread $thread $turn
        $q = $read.tool_input
        if (!$calls.Add($read.tool_use_id) -or $q.threadId -isnot [string] -or $q.threadId -cne $thread -or
            $q.hostId -isnot [string] -or $q.hostId -cne 'local' -or $null -ne $q.cursor -or
            $q.includeOutputs -isnot [bool] -or $q.includeOutputs) { throw 'Unexpected Desktop read' }
        $page = Read-IeToolResult $read
        if ($firstPage) {
            if ($null -ne $q.itemCursor -or ($q.turnLimit -isnot [int] -and $q.turnLimit -isnot [long]) -or
                $q.turnLimit -ne 1 -or $q.includeTurns -isnot [bool] -or !$q.includeTurns -or
                ($page.schemaVersion -isnot [int] -and $page.schemaVersion -isnot [long]) -or $page.schemaVersion -ne 1 -or
                $page.page.order -isnot [string] -or $page.page.order -cne 'newest_first' -or
                $page.turns -isnot [array] -or $page.turns.Count -ne 1 -or
                $page.thread.status.type -isnot [string] -or $page.thread.status.type -cne 'active' -or
                ($null -ne $page.thread.projectId -and
                 ($page.thread.projectId -isnot [string] -or $page.thread.projectId -cne $project))) {
                throw 'Incomplete active turn'
            }
            Assert-IeRoomRow $page.thread $thread
            $part = $page.turns[0]
            if ($part.id -isnot [string] -or $part.id -cne $turn -or
                $part.status -isnot [string] -or $part.status -cne 'inProgress' -or
                $null -ne $part.completedAt -or $null -ne $part.error) { throw 'Unverified Invoice Entry turn' }
            $firstPage = $false
        } else {
            if (!$cursor -or $q.itemCursor -isnot [string] -or $q.itemCursor -cne $cursor -or
                $page.threadId -isnot [string] -or $page.threadId -cne $thread -or
                $page.turnId -isnot [string] -or $page.turnId -cne $turn) { throw 'Wrong turn page' }
            $part = $page
        }
        if ($part.items -isnot [array] -or !$part.items.Count) { throw 'Missing turn items' }
        foreach ($item in $part.items) {
            if ($item.id -isnot [string] -or !$item.id -or !$ids.Add($item.id) -or
                $item.type -isnot [string] -or !$item.type) { throw 'Invalid or repeated turn item' }
            if ($item.type -cin 'userMessage','automation_run') {
                if ($null -ne $initiator) { throw 'Ambiguous initiating event' }
                $initiator = $item
            }
        }
        $cursor = $part.nextItemCursor
        if ($null -ne $cursor -and ($cursor -isnot [string] -or !$cursor -or !$cursors.Add($cursor))) {
            throw 'Invalid turn cursor'
        }
    }
    if ($null -ne $cursor -or !$initiator -or $initiator.id -cne $part.items[0].id) {
        throw 'Incomplete initiating event'
    }
    # Proposed automation shape only. Never parse prompt text as event fields.
    if ($initiator.type -ceq 'userMessage') {
        if ($initiator.content -isnot [array] -or !$initiator.content.Count) { throw 'Missing direct event' }
        foreach ($entry in $initiator.content) {
            if ($entry.type -isnot [string] -or $entry.type -cne 'text') { throw 'Ambiguous direct turn' }
        }
    }
    foreach ($value in $initiator.automation_id,$initiator.current_time_iso,$initiator.due_utc) {
        if ($null -ne $value -and $value -isnot [string]) { throw 'Invalid initiating event metadata' }
    }
    [pscustomobject]@{
        command_id=$call.tool_use_id;thread=$thread;turn=$turn;project=$project;status='inProgress';event=$initiator.type
        automation_id=$initiator.automation_id;current_time_iso=$initiator.current_time_iso;due_utc=$initiator.due_utc
    }
}

# In-memory host side. A trusted caller must serialize events and reads for
# one independently identified turn. No background process or live binding.
function New-IeHostTurn([string]$TurnId) {
    if ($TurnId -cnotmatch '^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\z' -or
        $TurnId -ceq [guid]::Empty.ToString()) { throw 'Expected current turn' }
    [pscustomobject]@{
        thread=(Get-PrPickupRooms)['Invoice Entry']; turn=$TurnId; closed=$false
        calls=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        listing=$null; reads=[Collections.Generic.List[object]]::new(); active=$null
    }
}

function Clear-IeHostObservation($State,[switch]$Close) {
    $State.listing=$null
    $State.reads.Clear()
    $State.active=$null
    if ($Close) { $State.closed=$true; $State.calls.Clear() }
}

function Receive-IeHostEvent($State,$Hook) {
    if ($State.closed) { throw 'Closed Invoice Entry turn' }
    try {
        if ($Hook -isnot [pscustomobject] -or $Hook.session_id -isnot [string] -or
            $Hook.session_id -cne $State.thread -or $Hook.hook_event_name -isnot [string]) {
            throw 'Invalid host event'
        }
        $eventName=$Hook.hook_event_name
        if ($eventName -cin 'Stop','Interrupt','SessionEnd' -or $Hook.turn_id -isnot [string] -or
            $Hook.turn_id -cne $State.turn) {
            Clear-IeHostObservation $State -Close
            return
        }
        if ($Hook.tool_name -isnot [string]) { throw 'Unexpected host event' }
        $tool=$Hook.tool_name
        if ($eventName -ceq 'PostToolUse' -and $tool -ceq 'Bash') {
            if (!$State.active -or $Hook.tool_use_id -isnot [string] -or
                $Hook.tool_use_id -cne $State.active.command_id) { throw 'Unmatched owner completion' }
            Clear-IeHostObservation $State
            return
        }
        if ($State.active) { throw 'Competing owner command' }
        Assert-IeHookScope $Hook $eventName $tool $State.thread $State.turn
        if (!$State.calls.Add($Hook.tool_use_id)) { throw 'Repeated Desktop call' }
        if ($eventName -ceq 'PostToolUse' -and $tool -ceq 'mcp__codex_app__list_threads') {
            if ($State.listing) { throw 'Incomplete prior observation' }
            $State.listing=$Hook
        } elseif ($eventName -ceq 'PostToolUse' -and $tool -ceq 'mcp__codex_app__read_thread') {
            if (!$State.listing) { throw 'Missing Desktop listing' }
            $State.reads.Add($Hook)
        } elseif ($eventName -ceq 'PreToolUse' -and $tool -ceq 'Bash') {
            if (!$State.listing -or !$State.reads.Count) { throw 'Missing fresh Desktop evidence' }
            $view=ConvertTo-IeTurnObservation ([pscustomobject]@{
                command=$Hook;listing=$State.listing;reads=$State.reads.ToArray()
            })
            # Discard the tool results before exposing the narrow projection.
            Clear-IeHostObservation $State
            $State.active=$view
        } else { throw 'Unexpected host event' }
    } catch {
        Clear-IeHostObservation $State -Close
        throw
    }
}

function Get-IeHostObservation($State,[string]$CommandId) {
    if ($State.closed -or !$State.active -or !$CommandId -or $CommandId -cne $State.active.command_id) {
        return $null
    }
    $State.active.PSObject.Copy()
}
