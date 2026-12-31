# Read-only stdio client for a previously identified Desktop control socket.
# The caller verifies and holds the signed executable and the endpoint binding.
# This file does not establish Desktop identity or create a server. Keep handles
# and successful replies private. Never serialize them into health or logs.
function Start-PrDesktopProxy {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$CliPath, [Parameter(Mandatory)][string]$SocketPath)
    $ErrorActionPreference = 'Stop'
    $child = $null
    try {
        foreach ($path in $CliPath,$SocketPath) {
            if ($path -notmatch '^[a-z]:\\[^"<>|?*:\x00-\x1f]+\z' -or
                ![string]::Equals([IO.Path]::GetFullPath($path),$path,[StringComparison]::Ordinal)) { throw 'InvalidPath' }
        }
        if ($CliPath -notmatch '\\codex\.exe\z' -or
            $SocketPath -notmatch '\\app-server-control\\app-server-control\.sock\z') { throw 'InvalidPath' }
        $info = [Diagnostics.ProcessStartInfo]::new()
        $info.FileName = $CliPath
        $info.Arguments = 'app-server proxy --sock "' + $SocketPath + '"'
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.WindowStyle = [Diagnostics.ProcessWindowStyle]::Hidden
        $info.RedirectStandardInput = $true
        $info.RedirectStandardOutput = $true
        $info.RedirectStandardError = $true
        $child = [Diagnostics.Process]::new()
        $child.StartInfo = $info
        if (!$child.Start()) { throw 'NoChild' }
        # Drain errors without retaining stderr text or waiting on a full pipe.
        $discard = $child.StandardError.BaseStream.CopyToAsync([IO.Stream]::Null)
        return @{
            child=$child; input_stream=$child.StandardInput.BaseStream; output_stream=$child.StandardOutput.BaseStream
            discard=$discard; state='Fresh'; lock=[object]::new()
            request_ids=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        }
    } catch {
        if ($child) { Stop-PrDesktopProxy -Proxy @{child=$child; state='Starting'} }
        throw 'DesktopProxyStartFailed'
    }
}

function Stop-PrDesktopProxy {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable]$Proxy)
    if ($Proxy.state -ceq 'Closed') { return }
    $Proxy.state='Closed'
    $child = $Proxy.child
    # Own only this proxy process. Never stop its parent, server or process tree.
    if ($child) {
        try { if (!$child.HasExited) { $child.Kill() } } catch {}
        try { $null = $child.WaitForExit(500) } catch {}
    }
    foreach ($name in 'input_stream','output_stream','child') {
        if ($Proxy.ContainsKey($name) -and $null -ne $Proxy[$name]) {
            try { $Proxy[$name].Dispose() } catch {}
            $Proxy[$name] = $null
        }
    }
    if ($Proxy.ContainsKey('request_ids')) { $Proxy.request_ids.Clear() }
    $Proxy.discard=$null
}

function Assert-PrProxyRequest([hashtable]$Proxy,[hashtable]$Request) {
    function Check-Keys($Map,[string[]]$Names) {
        if ($Map -isnot [hashtable] -or $Map.Count -ne $Names.Count) { throw 'Shape' }
        foreach ($k in $Map.Keys) {
            if ($k -isnot [string] -or [array]::IndexOf($Names,$k) -lt 0) { throw 'Shape' }
        }
    }
    function Check-Id($Value) {
        if ($Value -isnot [string] -or $Value -cnotmatch '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z') { throw 'ID' }
    }
    function Check-Number($Value,[int]$Expected) {
        if (($Value -isnot [int] -and $Value -isnot [long]) -or $Value -ne $Expected) { throw 'Limit' }
    }
    $method = $Request.method
    $fields = $Request.params
    if ($method -isnot [string] -or $method -cnotmatch '^(initialize|initialized|server/diagnostics|thread/list|thread/read|thread/turns/list|thread/queue/list)\z') { throw 'Method' }
    if ($method -ceq 'initialized') {
        Check-Keys $Request @('method','params')
        Check-Keys $fields @()
        if ($Proxy.state -cne 'InitializedReply') { throw 'Sequence' }
        return
    }
    Check-Keys $Request @('id','method','params')
    if ($Request.id -isnot [string] -or $Request.id -cnotmatch '^[a-f0-9]{32}\z' -or
        $Proxy.request_ids.Count -ge 16384 -or !$Proxy.request_ids.Add($Request.id)) { throw 'Correlation' }
    if ($method -ceq 'initialize') {
        if ($Proxy.state -cne 'Fresh') { throw 'Sequence' }
        Check-Keys $fields @('clientInfo','capabilities')
        Check-Keys $fields.clientInfo @('name','version')
        Check-Keys $fields.capabilities @('experimentalApi')
        if (!$fields.clientInfo.name.Equals('byh_dispatcher') -or !$fields.clientInfo.version.Equals('0.4.17') -or
            $fields.capabilities.experimentalApi -isnot [bool] -or !$fields.capabilities.experimentalApi) { throw 'Client' }
        return
    }
    if ($Proxy.state -cne 'Ready') { throw 'Sequence' }
    switch -CaseSensitive ($method) {
        'server/diagnostics' { Check-Keys $fields @() }
        'thread/list' {
            Check-Keys $fields @('archived','includedThreadIds','projectId','limit')
            Check-Number $fields.limit 2
            if ($fields.archived -isnot [bool] -or $fields.archived -or $fields.includedThreadIds -isnot [array] -or
                $fields.includedThreadIds.Count -ne 1) { throw 'Scope' }
            Check-Id $fields.includedThreadIds[0]
            if (!(Test-PrDesktopProjectId $fields.projectId $fields.includedThreadIds[0])) { throw 'Project' }
        }
        'thread/read' {
            Check-Keys $fields @('threadId','includeTurns')
            Check-Id $fields.threadId
            if ($fields.includeTurns -isnot [bool] -or $fields.includeTurns) { throw 'Turns' }
        }
        'thread/queue/list' {
            Check-Keys $fields @('threadId','limit')
            Check-Id $fields.threadId
            Check-Number $fields.limit 1
        }
        'thread/turns/list' {
            Check-Keys $fields @('threadId','sortDirection','itemsView','limit','cursor')
            Check-Id $fields.threadId
            Check-Number $fields.limit 100
            if (!$fields.sortDirection.Equals('asc') -or !$fields.itemsView.Equals('notLoaded') -or
                ($null -ne $fields.cursor -and ($fields.cursor -isnot [string] -or [string]::IsNullOrWhiteSpace($fields.cursor) -or
                    $fields.cursor.Length -gt 4096))) { throw 'View' }
        }
    }
}

function ConvertFrom-PrProxyFrame([byte[]]$Bytes) {
    # Validate field names and the object envelope before PS5.1 can collapse
    # duplicate keys or unwrap a one-element array. Never inspect text nodes.
    if ($PSVersionTable.PSVersion.Major -eq 5 -and !('System.Xml.XmlDictionaryReaderQuotas' -as [type])) {
        Add-Type -AssemblyName System.Runtime.Serialization -ErrorAction Stop
    }
    $json = [Text.UTF8Encoding]::new($false,$true).GetString($Bytes)
    if ($json -cnotmatch '^\s*\{' -or $json -cnotmatch '\}\s*\z') { throw 'Frame' }
    $quota = [System.Xml.XmlDictionaryReaderQuotas]::new()
    $quota.MaxDepth=48
    $quota.MaxStringContentLength=1048576
    $reader = [System.Runtime.Serialization.Json.JsonReaderWriterFactory]::CreateJsonReader($Bytes,$quota)
    $keys = @{}
    $levels = [object[]]::new(48)
    $levels[0]=$keys
    $nodes=0
    try {
        if (!$reader.Read() -or $reader.GetAttribute('type') -cne 'object') { throw 'Envelope' }
        while ($reader.Read()) {
            if ($reader.NodeType -ne [Xml.XmlNodeType]::Element) { continue }
            $depth = $reader.Depth
            if ($depth -lt 1 -or $depth -ge $levels.Length -or ++$nodes -gt 32768) { throw 'Complexity' }
            $parent=$levels[$depth-1]
            $kind=$reader.GetAttribute('type')
            if ($null -ne $parent) {
                $key=$reader.LocalName
                if ($reader.NamespaceURI -ceq 'item') { $key=$reader.GetAttribute('item') }
                if (($depth -eq 1 -and $key -cnotmatch '^(id|result|jsonrpc|method|params)\z') -or
                    $parent.ContainsKey($key)) { throw 'Field' }
                $parent[$key]=$kind
            }
            if ($kind -ceq 'object') { $levels[$depth]=@{} }
            else { $levels[$depth]=$null }
        }
    } finally { $reader.Dispose() }
    $frame = ConvertFrom-Json -InputObject $json -ErrorAction Stop
    if ($keys.ContainsKey('jsonrpc') -and ($keys.jsonrpc -cne 'string' -or $frame.jsonrpc -cne '2.0')) { throw 'Protocol' }
    if ($keys.ContainsKey('method')) {
        if ($keys.ContainsKey('id') -or $keys.ContainsKey('result') -or $keys.method -cne 'string' -or
            [string]::IsNullOrWhiteSpace($frame.method) -or $keys['params'] -cne 'object') { throw 'ServerRequest' }
        return $null
    }
    if ($keys['id'] -cne 'string' -or $keys['result'] -cne 'object' -or $keys.ContainsKey('params')) { throw 'Reply' }
    return $frame
}

function Invoke-PrProxyExchange {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable]$Proxy,
        [Parameter(Mandatory)][hashtable]$Request,
        [Parameter(Mandatory)][ValidateRange(1,10000)][int]$TimeoutMilliseconds
    )
    Set-StrictMode -Version Latest
    $ErrorActionPreference='Stop'
    $proxyWatch=[Diagnostics.Stopwatch]::StartNew()
    function Get-ProxyTime {
        $remaining=$TimeoutMilliseconds - $proxyWatch.ElapsedMilliseconds
        if ($remaining -le 0) { throw 'Deadline' }
        return [int]$remaining
    }
    if (![Threading.Monitor]::TryEnter($Proxy.lock)) { throw 'DesktopProxyBusy' }
    $buffer=$null
    try {
        if ($Proxy.state -ceq 'Closed' -or ($Proxy.child -and $Proxy.child.HasExited)) { throw 'Closed' }
        Assert-PrProxyRequest $Proxy $Request
        $wire = (ConvertTo-Json -InputObject $Request -Depth 8 -Compress -ErrorAction Stop) + [char]10
        $outgoing = [Text.UTF8Encoding]::new($false,$true).GetBytes($wire)
        if ($outgoing.Length -gt 32768) { throw 'Size' }
        $null=Get-ProxyTime
        $writing=$Proxy.input_stream.WriteAsync($outgoing,0,$outgoing.Length)
        if (!$writing.Wait((Get-ProxyTime))) { throw 'Deadline' }
        if (!$Proxy.input_stream.FlushAsync().Wait((Get-ProxyTime))) { throw 'Deadline' }
        $null=Get-ProxyTime
        if ($Request.method -ceq 'initialized') { $Proxy.state='Ready'; return }

        # Byte-limited line framing avoids unbounded ReadLineAsync allocations.
        $buffer=[IO.MemoryStream]::new()
        $chunk=[byte[]]::new(8192)
        $total=0
        $notifications=0
        while ($true) {
            $null=Get-ProxyTime
            $reading=$Proxy.output_stream.ReadAsync($chunk,0,$chunk.Length)
            if (!$reading.Wait((Get-ProxyTime))) { throw 'Deadline' }
            $n=$reading.GetAwaiter().GetResult()
            $total+=$n
            if (!$n -or $total -gt 1048576) { throw 'Frame' }
            $offset=0
            while ($offset -lt $n) {
                $end=[array]::IndexOf($chunk,[byte]10,$offset,($n-$offset))
                if ($end -lt 0) { $buffer.Write($chunk,$offset,($n-$offset)); break }
                $buffer.Write($chunk,$offset,($end-$offset))
                $offset=$end+1
                $reply=ConvertFrom-PrProxyFrame $buffer.ToArray()
                $buffer.SetLength(0)
                $null=Get-ProxyTime
                if ($null -eq $reply) {
                    if (++$notifications -gt 8) { throw 'NotificationLimit' }
                    continue
                }
                if ($offset -ne $n -or ![string]::Equals($reply.id,$Request.id,[StringComparison]::Ordinal) -or
                    ($Proxy.child -and $Proxy.child.HasExited)) { throw 'Correlation' }
                if ($Request.method -ceq 'initialize') { $Proxy.state='InitializedReply' }
                return $reply
            }
        }
    } catch {
        Stop-PrDesktopProxy -Proxy $Proxy
        if ($proxyWatch.ElapsedMilliseconds -ge $TimeoutMilliseconds) { throw 'DesktopProxyDeadline' }
        throw 'DesktopProxyExchangeFailed'
    } finally {
        if ($buffer) { $buffer.Dispose() }
        [Threading.Monitor]::Exit($Proxy.lock)
    }
}
