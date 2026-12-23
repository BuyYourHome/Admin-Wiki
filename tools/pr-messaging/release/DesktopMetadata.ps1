# An owner supplies one authenticated, initialized Desktop channel and reviewed
# local pins. Exchange(request, remainingMs, sessionId) must correlate every
# reply, enforce a transport deadline and return {id,session_id,result}. The
# session_id belongs to that Desktop connection. A thread's sessionId identifies
# its tree and can never establish the identity of the Desktop connection.
function New-PrDesktopContext {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$SessionId,
        [Parameter(Mandatory)][object[]]$Pins,
        [Parameter(Mandatory)][scriptblock]$Exchange,
        [scriptblock]$Open
    )
    if ([string]::IsNullOrWhiteSpace($SessionId) -or !$Pins.Count) { throw 'InvalidDesktopContext' }
    $seenTasks = @{}
    $localPins = foreach ($entry in $Pins) {
        $copy = [ordered]@{}
        foreach ($key in 'machine','task_id','project_room','project_id','workspace') {
            if ($entry.$key -isnot [string] -or [string]::IsNullOrWhiteSpace($entry.$key)) { throw 'InvalidDesktopPin' }
            $copy[$key] = $entry.$key
        }
        if ($copy.machine -cne $env:COMPUTERNAME -or $seenTasks.ContainsKey($copy.task_id)) { throw 'InvalidDesktopPin' }
        $seenTasks[$copy.task_id] = $true
        [pscustomobject]$copy
    }
    # No endpoint discovery, process launch, authentication or live calls.
    return @{
        metadata_contract='PrDesktop/v1'; session_id=$SessionId; pins=@($localPins)
        exchange=$Exchange; open=$Open
    }
}

function Get-PrDesktopMetadata {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Destination,
        [Parameter(Mandatory)][string]$SessionId,
        [Parameter(Mandatory)][scriptblock]$Exchange,
        [Parameter(Mandatory)][ValidateRange(1,10000)][int]$TimeoutMilliseconds
    )
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    $metaClock = [Diagnostics.Stopwatch]::StartNew()
    $metaIdPattern = '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z'
    function Assert-MetaEqual($Actual, [string]$Expected) {
        if ($Actual -isnot [string] -or ![string]::Equals($Actual,$Expected,[StringComparison]::Ordinal)) { throw 'Mismatch' }
    }
    function Read-MetaPage([ValidateSet('thread/list','thread/turns/list')][string]$Method, [hashtable]$Fields) {
        $requestId = [guid]::NewGuid().ToString('N')
        $request = @{id=$requestId; method=$Method; params=$Fields}
        $remaining = $TimeoutMilliseconds - $metaClock.ElapsedMilliseconds
        if ($remaining -le 0) { throw 'Deadline' }
        $envelope = & $Exchange $request ([int]$remaining) $SessionId
        if ($metaClock.ElapsedMilliseconds -ge $TimeoutMilliseconds) { throw 'Deadline' }
        if ($envelope -isnot [pscustomobject] -or $envelope -is [array] -or $envelope.PSObject.Properties['method'] -or
            ($envelope.PSObject.Properties['error'] -and $null -ne $envelope.error)) { throw 'Protocol' }
        Assert-MetaEqual $envelope.session_id $SessionId
        Assert-MetaEqual $envelope.id $requestId
        $result = $envelope.result
        if ($result -isnot [pscustomobject] -or $result -is [array] -or $result.data -isnot [array] -or
            !$result.PSObject.Properties['nextCursor']) { throw 'InvalidMetadataPage' }
        return $result
    }
    try {
        if ([string]::IsNullOrWhiteSpace($SessionId)) { throw 'NoSession' }
        $local = [ordered]@{}
        foreach ($field in 'machine','task_id','project_room','project_id','workspace') {
            $value = $Destination.$field
            if ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value)) { throw 'Pin' }
            $local[$field] = $value
        }
        Assert-MetaEqual $local.machine $env:COMPUTERNAME
        if ($local.task_id -cnotmatch $metaIdPattern -or $local.project_id -cnotmatch $metaIdPattern -or
            $local.workspace -notmatch '^[a-z]:\\' -or [IO.Path]::GetFullPath($local.workspace) -cne $local.workspace) { throw 'Pin' }
        # Archive eligibility is supplied by this filtered query. Never infer it
        # from a missing row. project_room is the administrator's local alias.
        $matchPage = Read-MetaPage 'thread/list' @{
            archived=$false; includedThreadIds=@($local.task_id); projectId=$local.project_id; limit=2
        }
        if ($matchPage.data.Count -ne 1 -or $null -ne $matchPage.nextCursor) { throw 'AmbiguousRoom' }
        $row = $matchPage.data[0]
        if ($row -isnot [pscustomobject] -or $row -is [array] -or
            ($row.PSObject.Properties['archived'] -and ($row.archived -isnot [bool] -or $row.archived))) { throw 'ArchiveState' }
        Assert-MetaEqual $row.id $local.task_id
        Assert-MetaEqual $row.cwd $local.workspace
        Assert-MetaEqual $row.projectId $local.project_id
        $tree = $row.sessionId
        $state = $row.status.type
        # A busy room needs no history walk. This signal can only defer.
        if ($state -is [string] -and $state -ceq 'active') { throw 'RecipientBusy' }
        if ($tree -isnot [string] -or [string]::IsNullOrWhiteSpace($tree) -or
            $state -isnot [string] -or $state -cnotin 'idle','notLoaded') { throw 'UnknownRoom' }

        $turnIds = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $cursors = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        $completed = 0
        $latest = $null
        $cursor = $null
        $pages = 0
        $buffer = [IO.MemoryStream]::new()
        $writer = [IO.BinaryWriter]::new($buffer,[Text.UTF8Encoding]::new($false,$true))
        $sha = [Security.Cryptography.SHA256]::Create()
        try {
            $writer.Write('PrDesktopHistory/v1')
            $writer.Write($tree)
            do {
                if (++$pages -gt 256) { throw 'TooManyPages' }
                $page = Read-MetaPage 'thread/turns/list' @{
                    threadId=$local.task_id; sortDirection='asc'; itemsView='notLoaded'; limit=100; cursor=$cursor
                }
                if ($page.data.Count -gt 100 -or ($page.data.Count -eq 0 -and ($pages -gt 1 -or $null -ne $page.nextCursor))) {
                    throw 'PartialPage'
                }
                foreach ($turn in $page.data) {
                    if ($turn -isnot [pscustomobject] -or $turn -is [array] -or $turn.id -isnot [string] -or
                        $turn.id -cnotmatch $metaIdPattern -or !$turnIds.Add($turn.id)) { throw 'InvalidTurn' }
                    Assert-MetaEqual $turn.itemsView 'notLoaded'
                    if ($turn.items -isnot [array] -or $turn.items.Count) { throw 'UnexpectedItems' }
                    if ($turn.status -isnot [string] -or $turn.status -cnotin 'completed','failed','interrupted') { throw 'ActiveOrUnknown' }
                    $timestamp = -1L
                    if ($turn.PSObject.Properties['completedAt'] -and $null -ne $turn.completedAt) {
                        if (($turn.completedAt -isnot [int] -and $turn.completedAt -isnot [long]) -or
                            $turn.completedAt -lt 0 -or $turn.completedAt -gt 253402300799L) { throw 'InvalidCompletionTime' }
                        $timestamp = [long]$turn.completedAt
                    }
                    if ($turn.status -ceq 'completed') { $completed++ }
                    $latest = $turn.id
                    $writer.Write($latest)
                    $writer.Write($turn.status)
                    $writer.Write($timestamp)
                }
                $cursor = $page.nextCursor
                if ($null -ne $cursor -and ($cursor -isnot [string] -or [string]::IsNullOrWhiteSpace($cursor) -or
                    !$cursors.Add($cursor))) { throw 'Cursor' }
            } while ($null -ne $cursor)
            $writer.Flush()
            $hash = [BitConverter]::ToString($sha.ComputeHash($buffer.ToArray())).Replace('-','').ToLowerInvariant()
        } finally {
            $sha.Dispose()
            $writer.Dispose()
            $buffer.Dispose()
        }
        if ($metaClock.ElapsedMilliseconds -ge $TimeoutMilliseconds) { throw 'Deadline' }
        [pscustomobject]@{
            session_id=$SessionId; machine=$local.machine; project_room=$local.project_room
            task_id=$local.task_id; workspace=$local.workspace; project_id=$local.project_id
            runtime=$state; archived=$false; active_turns=0; total_turns=$turnIds.Count; completed_turns=$completed
            latest_turn_id=$latest; history_complete=$true; history_sha256=$hash
        }
    } catch {
        if ($_.Exception.Message -ceq 'RecipientBusy') { throw 'RecipientBusy' }
        throw 'DesktopMetadataUnavailable'
    }
}
