# Offline only. All traffic uses memory streams or a local, hidden echo child.
# Never call Start-PrDesktopProxy with real inputs or reach a socket.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '..\release\DesktopProject.ps1')
. (Join-Path $PSScriptRoot '..\release\DesktopProxy.ps1')
$studio=Get-PrStudioValidationPin
$id='1'*32
$threadId='11111111-1111-4111-8111-111111111111'
$project='22222222-2222-4222-8222-222222222222'
$init=@{id=$id;method='initialize';params=@{clientInfo=@{name='byh_dispatcher';version='0.4.17'};capabilities=@{experimentalApi=$true}}}
$notice=@{method='initialized';params=@{}}
$diagnostic=@{id=$id;method='server/diagnostics';params=@{}}
$replyText='{"id":"' + $id + '","result":{"ok":true}}'
$notification='{"method":"fixture","params":{}}'
$line=[char]10
$cases=0
function Fixture([string]$State='Ready') {
    return @{
        child=$null; input_stream=[IO.MemoryStream]::new();output_stream=[IO.MemoryStream]::new()
        state=$State; lock=[object]::new(); discard=$null
        request_ids=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    }
}
function Feed($Handle,$Content) {
    $Handle.output_stream.Dispose()
    $bytes = if ($Content -is [byte[]]) { $Content } else { [Text.Encoding]::UTF8.GetBytes($Content) }
    $Handle.output_stream=[IO.MemoryStream]::new([byte[]]$bytes)
}
function Expect-Rejection($InputRequest,$Content,[string]$Stage='Ready',[switch]$BeforeWrite) {
    $handle=Fixture $Stage
    $saved=$handle.input_stream
    if ($null -ne $Content) { Feed $handle $Content }
    $failed=$false
    try { $null=Invoke-PrProxyExchange $handle $InputRequest 3000 }
    catch {
        if ($_.Exception.Message -cne 'DesktopProxyExchangeFailed') { throw }
        $failed=$true
    }
    if (!$failed -or $handle.state -cne 'Closed' -or ($BeforeWrite -and $saved.ToArray().Length)) { throw "Unexpected acceptance $cases" }
    Stop-PrDesktopProxy $handle
    $script:cases++
}
$test=Fixture 'Fresh'
try {
    Feed $test ($replyText + $line)
    $response=Invoke-PrProxyExchange $test $init 5000
    if ($response.id -cne $id -or !$response.result.ok -or $test.state -cne 'InitializedReply') { throw 'Initialize' }
    $output=@(Invoke-PrProxyExchange $test $notice 5000)
    if ($output.Count -or $test.state -cne 'Ready') { throw 'Initialized' }
    $cases+=2
    foreach ($item in @(
        @{method='server/diagnostics';params=@{}}
        @{method='thread/list';params=@{archived=$false;includedThreadIds=@($threadId);projectId=$project;limit=2}}
        @{method='thread/list';params=@{archived=$false;includedThreadIds=@($studio.task_id);projectId=$studio.project_id;limit=2}}
        @{method='thread/read';params=@{threadId=$threadId;includeTurns=$false}}
        @{method='thread/turns/list';params=@{threadId=$threadId;sortDirection='asc';itemsView='notLoaded';limit=100;cursor=$null}}
        @{method='thread/turns/list';params=@{threadId=$threadId;sortDirection='asc';itemsView='notLoaded';limit=100;cursor='next'}}
        @{method='thread/queue/list';params=@{threadId=$threadId;limit=1}}
    )) {
        $item.id=[guid]::NewGuid().ToString('N')
        $frame='{"jsonrpc":"2.0","id":"' + $item.id + '","result":{"ok":true,"padding":"' + ('x'*12000) + '"}}'
        Feed $test ($notification+$line+$frame+[char]13+$line)
        $response=Invoke-PrProxyExchange $test $item 3000
        if ($response.id -cne $item.id -or !$response.result.ok -or $response.result.padding.Length -ne 12000) { throw 'Framing' }
        $cases++
    }
    $wire=[Text.Encoding]::UTF8.GetString($test.input_stream.ToArray()).TrimEnd([char]10).Split([char]10)
    if ($wire.Count -ne 9 -or ($wire[4]|ConvertFrom-Json).params.projectId -cne $studio.project_id -or
        ($wire[0]|ConvertFrom-Json).method -cne 'initialize' -or
        ($wire[1]|ConvertFrom-Json).method -cne 'initialized') { throw 'Wrong command count' }
    $rejected=$false
    try { $null=Invoke-PrProxyExchange $test $item 3000 } catch { $rejected=$_.Exception.Message -ceq 'DesktopProxyExchangeFailed' }
    if (!$rejected -or $test.state -cne 'Closed') { throw 'Repeated ID' }
    $cases++
} finally { Stop-PrDesktopProxy $test }
foreach ($badRequest in @(
    $init, $notice
    @{id=$id;method='thread/start';params=@{}}
    @{id=$id;method='thread/resume';params=@{}}
    @{id=$id;method='thread/queue/add';params=@{}}
    @{id=$id;method='THREAD/READ';params=@{threadId=$threadId;includeTurns=$false}}
    @{id=$id;method='thread/read';params=@{threadId=$threadId;includeTurns=$true}}
    @{id=$id;method='thread/read';params=@{threadId=$threadId;includeTurns=$false;prompt='sensitive'}}
    @{id=$id;method='thread/list';params=@{archived=$false;includedThreadIds=@($threadId,$project);projectId=$project;limit=2}}
    @{id=$id;method='thread/list';params=@{archived=$false;includedThreadIds=@($threadId);projectId=$studio.project_id;limit=2}}
    @{id=$id;method='thread/list';params=@{archived=$false;includedThreadIds=@($studio.task_id);projectId=$project;limit=2}}
    @{id=$id;method='thread/list';params=@{archived=$false;includedThreadIds=@($studio.project_id);projectId=$project;limit=2}}
    @{id=$id;method='thread/read';params=@{threadId=$studio.project_id;includeTurns=$false}}
    @{id=$id;method='thread/turns/list';params=@{threadId=$threadId;sortDirection='asc';itemsView='full';limit=100;cursor=$null}}
    @{id=$id;method='thread/queue/list';params=@{threadId=$threadId;limit=2}}
    @{id=$id;method='server/diagnostics';params=@{user='sensitive'}}
    @{id=12;method='server/diagnostics';params=@{}}
    @{id=$id;method='server/diagnostics';params=@{};extra=$true}
)) { Expect-Rejection $badRequest ($replyText+$line) -BeforeWrite }
Expect-Rejection $diagnostic ($replyText+$line) 'Fresh' -BeforeWrite
Expect-Rejection $notice $null 'Fresh' -BeforeWrite
Expect-Rejection @{id=$id;method='initialize';params=@{clientInfo=@{name='other';version='0.4.17'};capabilities=@{experimentalApi=$true}}} ($replyText+$line) 'Fresh' -BeforeWrite
foreach ($badFrame in @(
    'invalid', '{}', '[]', ('[' + $replyText + ']')
    ($replyText.Replace($id,('2'*32)))
    ('{"id":"'+$id+'","error":{"message":"sensitive"}}')
    ('{"id":"'+$id+'","method":"sensitive","params":{}}'+$line+$replyText)
    ('{"id":"other","id":"'+$id+'","result":{}}')
    ('{"id":"'+$id+'","result":{},"result":{}}')
    ('{"id":"'+$id+'","result":{"thread":{"id":"wrong","id":"other"}}}')
    ('{"id":"'+$id+'","result":{"data":[{"status":"active","Status":"idle"}]}}')
    ('{"id":"'+$id+'","result":{},"error":null}')
    ('{"id":"'+$id+'","result":[]}')
    ($replyText+$line+$replyText)
    ((($notification+$line)*9)+$replyText)
    ('x'*1048577)
)) { Expect-Rejection $diagnostic ($badFrame+$line) }
Expect-Rejection $diagnostic $replyText
Expect-Rejection $diagnostic $null
Expect-Rejection $diagnostic ([byte[]]@(255,254,10))

# Exercise real process pipes only against our own noninteractive PowerShell.
# Emit a matching reply then stay silent on the second request.
$childFixture=Fixture
$child=[Diagnostics.Process]::new()
try {
    $exe=if ($PSVersionTable.PSVersion.Major -eq 5) { 'powershell.exe' } else { 'pwsh.exe' }
    $child.StartInfo.FileName=Join-Path $PSHOME $exe
    $child.StartInfo.UseShellExecute=$false
    $child.StartInfo.CreateNoWindow=$true
    $child.StartInfo.WindowStyle=[Diagnostics.ProcessWindowStyle]::Hidden
    $child.StartInfo.RedirectStandardInput=$true
    $child.StartInfo.RedirectStandardOutput=$true
    $child.StartInfo.RedirectStandardError=$true
    $child.StartInfo.Arguments='-NoLogo -NoProfile -NonInteractive -Command "$line=[Console]::ReadLine(); $id=($line|ConvertFrom-Json).id; [Console]::Error.WriteLine((''sensitive''*10000)); [Console]::WriteLine((@{id=$id;result=@{ok=$true}}|ConvertTo-Json -Compress)); [Console]::Out.Flush(); Start-Sleep -Seconds 10"'
    if (!$child.Start()) { throw 'Fixture could not start' }
    $childFixture.child=$child
    $childFixture.discard=$child.StandardError.BaseStream.CopyToAsync([IO.Stream]::Null)
    $childFixture.input_stream=$child.StandardInput.BaseStream
    $childFixture.output_stream=$child.StandardOutput.BaseStream
    $answer=Invoke-PrProxyExchange $childFixture $diagnostic 8000
    if ($answer.id -cne $id -or !$answer.result.ok) { throw 'Child response' }
    $expired=$false
    $timer=[Diagnostics.Stopwatch]::StartNew()
    try { $null=Invoke-PrProxyExchange $childFixture @{id='3'*32;method='server/diagnostics';params=@{}} 100 }
    catch { $expired=$_.Exception.Message -ceq 'DesktopProxyDeadline' }
    if (!$expired -or $childFixture.state -cne 'Closed' -or $timer.ElapsedMilliseconds -gt 1800) { throw 'Child deadline' }
    $cases+=2
} finally { Stop-PrDesktopProxy $childFixture; $child.Dispose() }
"PASS $cases offline proxy cases"
