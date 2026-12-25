# Development only. This file neither installs a hook nor reads a transcript.
# Only the isolated fixture child binds the command streams. Redirection alone
# must never opt in. No live Desktop provider or schedule is configured.
. "$PSScriptRoot\InvoiceEntryCommand.ps1"
function Get-IeHostChannel { return $null }

function Read-IeHostEvidence {
    $link = Get-IeHostChannel
    if ($null -eq $link -or !$env:CODEX_TOOL_CALL_ID -or !$env:CODEX_THREAD_ID) { return $null }
    Request-IeCommandObservation $link
}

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

function Read-IeHeartbeat($Item) {
    # Only the host's named initiating item has this format. A matching tag
    # in a prompt, later tool response or an instruction block has no authority.
    if ($Item.PSObject.Properties.Name -cnotcontains 'name' -or
        $Item.PSObject.Properties.Name -cnotcontains 'namespace' -or
        $Item.name -isnot [string] -or $Item.name -cne 'automation_run' -or
        $Item.namespace -isnot [string] -or $Item.namespace -cne 'agent' -or
        $Item.type -iin 'userMessage','agentMessage' -or $Item.output -isnot [pscustomobject] -or
        $Item.PSObject.Properties.Name -cnotcontains 'output' -or
        $Item.output.PSObject.Properties.Name -cnotcontains 'text' -or
        $Item.output.text -isnot [string] -or !$Item.output.text -or $Item.output.text.Length -gt 20000 -or
        $Item.outputTruncated -or $Item.output.truncated -or $Item.output.textTruncated -or $Item.truncated) {
        throw 'Incomplete heartbeat event'
    }
    # Accept sibling metadata elements or one automation_run wrapper. Never
    # resolve external content or return raw parser errors to the caller.
    $settings = [Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver = $null
    $settings.MaxCharactersInDocument = 20100
    $settings.IgnoreWhitespace = $true
    $source = [IO.StringReader]::new('<root>' + $Item.output.text + '</root>')
    $reader = $null
    try {
        $reader = [Xml.XmlReader]::Create($source,$settings)
        $doc = [Xml.XmlDocument]::new()
        $doc.XmlResolver = $null
        $doc.Load($reader)
        $root = $doc.DocumentElement
        $wrapper = $root.SelectNodes('.//*[local-name()="automation_run"]')
        if ($wrapper.Count) {
            if ($wrapper.Count -ne 1 -or $root.psbase.ChildNodes.Count -ne 1 -or
                $wrapper[0].psbase.ParentNode -ne $root -or $wrapper[0].psbase.NamespaceURI -or
                $wrapper[0].psbase.HasAttributes) { throw 'Unexpected wrapper' }
            $root = $wrapper[0]
        }
        if ($root.SelectNodes('./node()[not(self::*)]').Count) { throw 'Mixed envelope' }
        $values = @{}
        foreach ($key in 'automation_id','current_time_iso') {
            $nodes = $root.SelectNodes(".//*[local-name()='$key']")
            if (!$nodes.Count -and $key -ceq 'current_time_iso') { continue }
            if ($nodes.Count -ne 1 -or $nodes[0].psbase.ParentNode -ne $root -or
                $nodes[0].psbase.NamespaceURI -or $nodes[0].psbase.HasAttributes -or
                $nodes[0].psbase.ChildNodes.Count -ne 1 -or
                $nodes[0].psbase.FirstChild.NodeType -ne [Xml.XmlNodeType]::Text) { throw 'Invalid field' }
            $values[$key]=$nodes[0].psbase.InnerText
        }
        if ($values.automation_id -cnotmatch '^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}\z') { throw 'Invalid schedule' }
    } catch { throw 'Invalid heartbeat envelope' }
    finally {
        if ($reader) { $reader.Dispose() }
        $source.Dispose()
    }
    if ($null -ne $values.current_time_iso) {
        try { $null = ConvertFrom-IeInvocationTime $values.current_time_iso }
        catch { throw 'Expected an offset-qualified event time' }
    }
    [pscustomobject]$values
}

function Get-IeActiveProject($List,[string]$Thread,[string]$Turn) {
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
    $project
}

function Assert-IeActivePage($Page,$Q,[string]$Thread,[string]$Turn,[string]$Project) {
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
}

# A supervising host must acquire both results after the challenge. Require
# distinct host calls and the active room and turn, never a history search for
# a running command. The process handle and original command are checked apart.
function Assert-IeCurrentDesktop($State,$Now,[string]$Challenge) {
    if ($Now -isnot [pscustomobject] -or $Now -is [array] -or
        $Now.challenge -isnot [string] -or $Now.challenge -cne $Challenge) { throw 'Stale Desktop check' }
    $list=$Now.listing
    $read=$Now.read
    $project=Get-IeActiveProject $list $State.thread $State.turn
    Assert-IeHookScope $read PostToolUse mcp__codex_app__read_thread $State.thread $State.turn
    $q=$read.tool_input
    if (!$State.calls.Add($list.tool_use_id) -or !$State.calls.Add($read.tool_use_id) -or
        $q.threadId -isnot [string] -or $q.threadId -cne $State.thread -or
        $q.hostId -isnot [string] -or $q.hostId -cne 'local' -or $null -ne $q.cursor -or
        $q.includeOutputs -isnot [bool] -or $q.includeOutputs -or
        ($q.itemLimit -isnot [int] -and $q.itemLimit -isnot [long]) -or $q.itemLimit -ne 1 -or
        ($q.maxOutputCharsPerItem -isnot [int] -and $q.maxOutputCharsPerItem -isnot [long]) -or
        $q.maxOutputCharsPerItem -ne 0 -or $project -cne $State.active.project) { throw 'Wrong Desktop check' }
    Assert-IeActivePage (Read-IeToolResult $read) $q $State.thread $State.turn $project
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
    $project=Get-IeActiveProject $list $thread $turn

    # A read starts at the latest turn. Follow its item cursors back to the
    # beginning, never its history cursor into a different turn.
    $ids = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $cursors = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $calls = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    if (!$calls.Add($call.tool_use_id) -or !$calls.Add($list.tool_use_id)) { throw 'Repeated Desktop call' }
    $cursor = $null
    $initiator = $null
    $previous = $null
    $history = [Collections.Generic.Stack[string]]::new()
    $firstPage = $true
    foreach ($read in $evidence.reads) {
        Assert-IeHookScope $read PostToolUse mcp__codex_app__read_thread $thread $turn
        $q = $read.tool_input
        if (!$calls.Add($read.tool_use_id) -or $q.threadId -isnot [string] -or $q.threadId -cne $thread -or
            $q.hostId -isnot [string] -or $q.hostId -cne 'local' -or $null -ne $q.cursor -or
            $q.includeOutputs -isnot [bool]) { throw 'Unexpected Desktop read' }
        $page = Read-IeToolResult $read
        if ($firstPage) {
            Assert-IeActivePage $page $q $thread $turn $project
            $part = $page.turns[0]
            $firstPage = $false
        } else {
            if (!$cursor -or $q.itemCursor -isnot [string] -or $q.itemCursor -cne $cursor -or
                $page.threadId -isnot [string] -or $page.threadId -cne $thread -or
                $page.turnId -isnot [string] -or $page.turnId -cne $turn) { throw 'Wrong turn page' }
            $part = $page
        }
        if ($part.items -isnot [array] -or !$part.items.Count) { throw 'Missing turn items' }
        # When output is necessary, restrict it to the one initiating item.
        if ($q.includeOutputs -and (($q.itemLimit -isnot [int] -and $q.itemLimit -isnot [long]) -or
            $q.itemLimit -ne 1 -or $part.items.Count -ne 1 -or
            $null -ne $part.nextItemCursor -or $part.items[0].name -cne 'automation_run' -or
            $part.items[0].namespace -cne 'agent')) { throw 'Unexpected Desktop output' }
        # Pages arrive newest first, items within one page oldest first.
        # Only the most recent shell command can prove the prior handoff.
        # Never fall back past an intervening failed or unfinished command.
        for ($i=$part.items.Count-1; $i -ge 0; $i--) {
            $item=$part.items[$i]
            if ($item.type -ine 'commandExecution') { continue }
            if ($item.type -cne 'commandExecution' -or $item.id -isnot [string] -or
                !$item.id.Trim() -or $item.id -ceq $call.tool_use_id) { throw 'Invalid command history' }
            if (!$previous) { $previous=$item }
            $history.Push($item.id)
        }
        foreach ($item in $part.items) {
            $namedHeartbeat = $item.name -ceq 'automation_run' -and $item.namespace -ceq 'agent'
            if ($item.id -isnot [string] -or !$item.id -or !$ids.Add($item.id) -or
                (($item.type -isnot [string] -or !$item.type) -and
                 (!$namedHeartbeat -or $null -ne $item.type))) { throw 'Invalid or repeated turn item' }
            if ($item.type -cin 'userMessage','automation_run' -or $item.name -ieq 'automation_run') {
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
    $eventType='userMessage'
    $metadata=$null
    if ($initiator.type -ceq 'userMessage') {
        if ($initiator.content -isnot [array] -or !$initiator.content.Count -or
            $null -ne $initiator.name -or $null -ne $initiator.namespace -or $null -ne $initiator.output -or
            $null -ne $initiator.automation_id -or $null -ne $initiator.current_time_iso -or
            $null -ne $initiator.due_utc) { throw 'Ambiguous direct turn' }
        foreach ($entry in $initiator.content) {
            if ($entry.type -isnot [string] -or $entry.type -cne 'text') { throw 'Ambiguous direct turn' }
        }
    } else {
        if ($null -ne $initiator.automation_id -or $null -ne $initiator.current_time_iso -or
            $null -ne $initiator.due_utc) { throw 'Invalid initiating event metadata' }
        $metadata=Read-IeHeartbeat $initiator
        $eventType='automation_run'
    }
    # Stack enumeration restores chronological order across page boundaries.
    # Only a digest survives this observation. Never include command text.
    $chain=Get-IeDigest 'Invoice Entry command history v1'
    foreach ($commandId in $history) {
        $chain=Get-IeDigest ($chain + (Get-IeDigest $commandId))
    }
    $completed = $null
    if ($previous -and $previous.type -ceq 'commandExecution' -and $previous.id -cne $call.tool_use_id -and
        $previous.status -is [string] -and $previous.status -ceq 'completed' -and
        $previous.cwd -is [string] -and $previous.cwd -ieq 'C:\Codex\Wiki Files' -and
        ($previous.exitCode -is [int] -or $previous.exitCode -is [long]) -and $previous.exitCode -eq 0) {
        $completed=Get-IeDigest $previous.id
    }
    [pscustomobject]@{
        command_id=$call.tool_use_id;thread=$thread;turn=$turn;project=$project;status='inProgress';event=$eventType
        previous_success=$completed; command_history=$chain
        automation_id=$metadata.automation_id;current_time_iso=$metadata.current_time_iso;due_utc=$null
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
        listing=$null; reads=[Collections.Generic.List[object]]::new(); active=$null; boundCommand=$null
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
