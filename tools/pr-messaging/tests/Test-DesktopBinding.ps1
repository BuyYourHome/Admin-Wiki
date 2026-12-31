# Entirely offline. No host inspection, executable, listener, room or queue.
# Model the worker and adapter as independent clients over one fake server.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$root = Split-Path -Parent $PSScriptRoot
. "$root\low-token\Common.ps1"
foreach ($file in 'MessageSelection','DesktopProject','RecipientReadiness','RecipientObserver','DesktopMetadata','DesktopBinding','DispatchReadiness') {
    . (Join-Path "$root\release" "$file.ps1")
}

$machineName=[Environment]::MachineName
switch -CaseSensitive ($machineName) {
    'WES-VIDEOEDITOR' {
        $targetId='01a05967-9a05-7081-a62e-616b2d8e61fd'
        $room='Quickbooks'
        $project='d0e2c36c-2fe7-440d-a88a-dafb64b147de'
    }
    'OFFICEASSIST' {
        $targetId='01a03956-fa4f-77c1-9ab7-f709e5f1174e'
        $room='Invoice Entry'
        $project='3750c6a8-356e-41b1-b3af-3bdcec5543c3'
    }
    default { throw 'Run the offline binding test on a pinned machine' }
}
$target=[pscustomobject]@{machine=$machineName;task_id=$targetId;project_room=$room}
$cfg=[pscustomobject]@{
    expected_machine=$machineName; dispatcher_task_id='11111111-1111-4111-8111-111111111111'
    destinations=@($target.PSObject.Copy())
    cli_path='fixture-cli';cli_package_full_name='OpenAI.Codex_26.1215.8310.0_x64__2p2nqsd0c76g0'
    cli_sha256='682A6CDCB52E465A186EC5F075D12A38D1CF49A9B220BB2303303E922FDC5F4E'
}
$cliProof=[pscustomobject]@{
    identity='fixture-file'; file=[pscustomobject]@{CanRead=$true};path=$cfg.cli_path
    sha256=$cfg.cli_sha256;package=$cfg.cli_package_full_name
}
$fixtureRecord=[pscustomobject]@{
    destination=$target;message_id='fixture-message';dispatch_id='fixture-dispatch';payload_hash='b'*64
    state='Queued';administrative_closure=$null;receipt=$null;result=$null;parent_message_id=$null
    payload=[pscustomobject]@{synthetic_test=$false};attempts=@();attempt_count=0
}
$fixtureIndex=@{byId=@{'fixture-message'=$fixtureRecord};conflicts=@{}}
$attempt='lt-'+('a'*32)
$configDigest='C'*64
$checked=0
function Assert-Fixture($Condition,[string]$Label) {
    if (!$Condition) { throw "Desktop binding failed $Label" }
    $script:checked++
}
function Reset-Fixture {
    $script:model=@{
        scenario=''; runtime='idle'; session=('d'*64); server=123; tree='test-tree'
        turns=1; opens=0; acquired=0; released=0; started=0; stopped=0; reads=0
        handshakes=0; checks=0; invalid=$false; remaining=340000
    }
    $script:pass=@{opened=@{};deferred=@{}}
}

# Override every host, process and WinRT boundary in this script's scope.
function Get-PrDesktopHost($Config) {
    if ($model.scenario -ceq 'missing') { throw 'FixtureListenerMissing' }
    $model.acquired++
    @{
        session_id=$model.session;server_pid=$model.server;socket_path='fixture-socket'
        codex_home='fixture-home';cli_identity='fixture-file';released=$false
    }
}
function Assert-PrDesktopHost($HostEvidence) {
    $model.checks++
    if ($HostEvidence.released -or $HostEvidence.session_id -cne $model.session -or
        $HostEvidence.server_pid -ne $model.server) { throw 'FixtureServerChanged' }
}
function Close-PrDesktopHost($HostEvidence) {
    if ($HostEvidence.released) { $model.invalid=$true }
    $HostEvidence.released=$true
    $model.released++
}
function Start-PrDesktopProxy($CliPath,$SocketPath) {
    if ($CliPath -cne 'fixture-cli' -or $SocketPath -cne 'fixture-socket') { $model.invalid=$true; throw 'FixturePath' }
    $model.started++
    @{client=$model.started;state='start';seen=@{}}
}
function Stop-PrDesktopProxy($Proxy) {
    if ($Proxy.state -ceq 'closed') { $model.invalid=$true }
    $Proxy.state='closed'
    $model.stopped++
}
function Invoke-PrLocalThreadLink([string]$ThreadId) {
    $model.opens++
    if ($ThreadId -cne $targetId -or $model.runtime -cne 'notLoaded') { $model.invalid=$true; throw 'FixtureTarget' }
    if ($model.scenario -ceq 'uncertainOpen') { throw 'FixtureLinkUnknown' }
    $model.runtime='idle'
    $true
}
function Invoke-PrProxyExchange($Proxy,$Request,[int]$TimeoutMilliseconds) {
    if ($Proxy.state -ceq 'closed' -or $TimeoutMilliseconds -lt 1 -or $TimeoutMilliseconds -gt 5000) {
        $model.invalid=$true
        throw 'FixtureBudget'
    }
    if ($Request.method -ceq 'initialized') {
        if ($Proxy.state -cne 'reply' -or $Request.ContainsKey('id')) { $model.invalid=$true }
        $Proxy.state='ready'
        $model.handshakes++
        return
    }
    if ($Request.id -cnotmatch '^[a-f0-9]{32}\z' -or $Proxy.seen.ContainsKey($Request.id)) { $model.invalid=$true }
    $Proxy.seen[$Request.id]=$true
    $rpcId=$Request.id
    $body=$Request.params
    if ($Request.method -cne 'initialize' -and $Proxy.state -cne 'ready') { $model.invalid=$true }
    if ($Request.method -clike 'thread/*') {
        $model.reads++
        if ($Request.method -cne 'thread/list' -and $body.threadId -cne $targetId) { $model.invalid=$true }
        if ($model.scenario -ceq 'deadline') { $model.remaining=0 }
        if ($model.scenario -ceq 'wrongResponse') { $rpcId='stale' }
    }
    $response=switch -CaseSensitive ($Request.method) {
        'initialize' {
            if ($Proxy.state -cne 'start' -or !$body.capabilities.experimentalApi) { $model.invalid=$true }
            $Proxy.state='reply'
            $homeValue=if ($model.scenario -ceq 'wrongHome') {'other'} else {'fixture-home'}
            [pscustomobject]@{platformFamily='windows';platformOs='windows';codexHome=$homeValue}
        }
        'server/diagnostics' {
            $serverNumber=if ($model.scenario -ceq 'wrongServer') {999} else {$model.server}
            [pscustomobject]@{process=[pscustomobject]@{id=$serverNumber}}
        }
        'thread/list' {
            if ($body.projectId -cne $project -or $body.includedThreadIds.Count -ne 1 -or
                $body.includedThreadIds[0] -cne $targetId -or $body.archived) { $model.invalid=$true }
            $observedProject=if ($model.scenario -ceq 'wrongProject') {'wrong'} else {$project}
            $thread=[pscustomobject]@{id=$targetId;projectId=$observedProject;cwd='C:\Codex\Wiki Files'
                sessionId=$model.tree;status=[pscustomobject]@{type=$model.runtime}}
            [pscustomobject]@{data=@($thread);nextCursor=$null}
        }
        'thread/turns/list' {
            if ($body.itemsView -cne 'notLoaded' -or $body.sortDirection -cne 'asc') { $model.invalid=$true }
            $historyRows=@(for ($n=1;$n -le $model.turns;$n++) {
                [pscustomobject]@{id=('33333333-3333-4333-8333-{0:D12}' -f $n);items=@();itemsView='notLoaded'
                    status='completed';completedAt=(1700000000+$n)}
            })
            [pscustomobject]@{data=$historyRows;nextCursor=$null}
        }
        'thread/read' {
            if ($body.includeTurns) { $model.invalid=$true }
            [pscustomobject]@{thread=[pscustomobject]@{id=$targetId;cwd='C:\Codex\Wiki Files';status=[pscustomobject]@{type=$model.runtime}}}
        }
        'thread/queue/list' {
            if ($body.limit -ne 1) { $model.invalid=$true }
            $pendingRows=@(if ($model.scenario -ceq 'pending') { 'unread' })
            [pscustomobject]@{data=$pendingRows;nextCursor=$null}
        }
        default { $model.invalid=$true; throw 'UnexpectedMethod' }
    }
    [pscustomobject]@{id=$rpcId;result=$response}
}
function Assert-Clean {
    Assert-Fixture (!$model.invalid -and $model.started -eq $model.stopped -and $model.acquired -eq $model.released) 'fixture resources'
}
function Test-Worker([switch]$Activate) {
    $client = Get-PrBoundDesktop $cfg $target $cliProof -AllowActivation:$Activate
    try {
        Get-PrDispatchReadiness 'Eligible' $fixtureRecord $fixtureIndex $pass $client { $model.remaining }
    } finally {
        Close-PrBoundDesktop $client
        Close-PrBoundDesktop $client
    }
}
function Test-Adapter($Expected,[string]$AttemptValue=$attempt,[string]$ConfigValue=$configDigest) {
    $client=Get-PrBoundDesktop $cfg $target $cliProof
    try {
        Get-PrDispatchReadiness 'Eligible' $fixtureRecord $null @{} $client { [math]::Min(50000,$model.remaining) } -BeforeSubmission -ExpectedProof $Expected -AttemptId $AttemptValue -ConfigHash $ConfigValue
    } finally { Close-PrBoundDesktop $client }
}
function Assert-BlockedConnection($Expected,$Subject=$target,$Proof=$cliProof) {
    $errorCode=''
    $client=$null
    try { $client=Get-PrBoundDesktop $cfg $Subject $Proof -AllowActivation }
    catch { $errorCode=$_.Exception.Message }
    finally { if ($client) { Close-PrBoundDesktop $client } }
    Assert-Fixture ($errorCode -ceq $Expected -and !$model.opens -and !$model.reads) "expected $Expected received $errorCode"
    Assert-Clean
}

foreach ($startMode in 'idle','notLoaded') {
    Reset-Fixture
    $model.runtime=$startMode
    $expectedOpens=[int]($startMode -ceq 'notLoaded')
    Assert-Fixture ((Test-Worker -Activate) -ceq 'Eligible' -and $model.opens -eq $expectedOpens) "worker $startMode"
    $roomProof=$pass.proofs[$targetId]
    $attemptProof=Get-PrAttemptReadinessProof $roomProof $fixtureRecord $attempt $configDigest
    Assert-Fixture ($attemptProof -cmatch '^[0-9a-f]{64}\z' -and $attemptProof -cne $roomProof) 'attempt binding'
    Assert-Fixture ((Test-Adapter $attemptProof) -ceq 'Eligible' -and $model.started -eq 2 -and
        $model.handshakes -eq 2 -and $model.opens -eq $expectedOpens) 'same server separate worker and adapter'
    Assert-Fixture ((Test-Adapter $roomProof) -ceq 'ReadinessProofChanged') 'raw observation cannot stand in for attempt'
    Assert-Fixture ((Test-Adapter $attemptProof ('lt-'+('b'*32))) -ceq 'ReadinessProofChanged') 'other attempt'
    Assert-Fixture ((Test-Adapter $attemptProof $attempt ('d'*64)) -ceq 'ReadinessProofChanged') 'other configuration'
    $fixtureRecord.payload_hash='f'*64
    Assert-Fixture ((Test-Adapter $attemptProof) -ceq 'ReadinessProofChanged') 'changed payload'
    $fixtureRecord.payload_hash='b'*64
    foreach ($property in 'message_id','dispatch_id') {
        $original=$fixtureRecord.$property
        $fixtureRecord.$property='different'
        Assert-Fixture ((Test-Adapter $attemptProof) -ceq 'ReadinessProofChanged') "changed $property"
        $fixtureRecord.$property=$original
    }
    $model.turns++
    Assert-Fixture ((Test-Adapter $attemptProof) -ceq 'ReadinessProofChanged') 'intervening completed turn'
    $model.turns--
    $model.scenario='pending'
    Assert-Fixture ((Test-Adapter $attemptProof) -ceq 'PendingOrUnknown') 'pending after claim'
    $model.scenario=''
    $model.runtime='notLoaded'
    Assert-Fixture ((Test-Adapter $attemptProof) -ceq 'ActivationRequired' -and $model.opens -eq $expectedOpens) 'no adapter activation'
    $model.runtime='idle'
    $model.session='e'*64
    Assert-Fixture ((Test-Adapter $attemptProof) -ceq 'ReadinessProofChanged') 'reused PID different server lifetime'
    Assert-Clean
}
Reset-Fixture
$model.runtime='active'
Assert-Fixture ((Test-Worker -Activate) -ceq 'Busy' -and !$model.opens -and $model.reads -eq 1 -and
    !$pass.proofs.Count -and $pass.deferred[$targetId] -ceq 'Busy') 'active room defers before history or pending reads'
Assert-Clean
Reset-Fixture
$model.runtime='notLoaded'
Assert-Fixture ((Test-Worker) -ceq 'ActivationRequired' -and !$model.opens) 'default cannot open'
Assert-Clean
Reset-Fixture
$boundClient=Get-PrBoundDesktop $cfg $target $cliProof -AllowActivation
try {
    $attempted=$false
    $model.session='f'*64
    try { Assert-PrDesktopConnection $boundClient.binding }
    catch { $attempted=$_.Exception.Message -ceq 'FixtureServerChanged' }
    Assert-Fixture ($attempted -and !$model.opens) 'server replaced before final endpoint check'
} finally { Close-PrBoundDesktop $boundClient }
Assert-Clean
Reset-Fixture
$boundClient=Get-PrBoundDesktop $cfg $target $cliProof -AllowActivation
try {
    $model.runtime='notLoaded'
    $rejected=$false
    try { Invoke-PrDesktopRead $boundClient.binding @{method='thread/read';params=@{threadId='unrelated'}} 2000 $model.session }
    catch { $rejected=$_.Exception.Message -ceq 'DesktopPinMismatch' }
    Assert-Fixture ($rejected -and !$model.reads) 'wrong task never reaches the channel'
    $rejected=$false
    try { Invoke-PrDesktopRead $boundClient.binding @{method='thread/resume';params=@{threadId=$targetId}} 2000 $model.session }
    catch { $rejected=$_.Exception.Message -ceq 'DesktopPinMismatch' }
    Assert-Fixture ($rejected -and !$model.reads) 'forbidden method never reaches the channel'
    $ready=Get-PrDispatchReadiness 'Eligible' $fixtureRecord $fixtureIndex $pass $boundClient { $model.remaining }
    $rejected=$false
    try { Open-PrPinnedRoom $boundClient.binding $boundClient.pins[0] }
    catch { $rejected=$_.Exception.Message -ceq 'ActivationNotPermitted' }
    Assert-Fixture ($ready -ceq 'Eligible' -and $rejected -and $model.opens -eq 1) 'one launch per binding'
} finally { Close-PrBoundDesktop $boundClient }
Assert-Clean
foreach ($scenarioName in 'pending','wrongProject','wrongResponse','deadline','uncertainOpen') {
    Reset-Fixture
    $model.runtime='notLoaded'
    $model.scenario=$scenarioName
    $firstResult=Test-Worker -Activate
    $expectedReason=switch ($scenarioName) {
        'pending' { 'PendingOrUnknown' }
        'deadline' { 'InsufficientBudget' }
        'uncertainOpen' { 'ActivationUnconfirmed' }
        default { 'ObservationUnavailable' }
    }
    Assert-Fixture ($firstResult -ceq $expectedReason -and !$pass.proofs.Count -and $model.opens -eq [int]($scenarioName -ceq 'uncertainOpen')) "defer $scenarioName $firstResult"
    if ($scenarioName -ceq 'uncertainOpen') {
        Assert-Fixture ((Test-Worker -Activate) -cne 'Eligible' -and $model.opens -eq 1) 'failed launch cannot repeat in same tick'
    }
    Assert-Clean
}
Reset-Fixture
$wrong=$target.PSObject.Copy()
$wrong.project_room='Wrong Room'
Assert-BlockedConnection 'DesktopPinMismatch' $wrong
$wrong=$target.PSObject.Copy()
$wrong.task_id='99999999-9999-4999-8999-999999999999'
Assert-BlockedConnection 'DesktopPinMismatch' $wrong
Assert-Fixture (!$model.acquired -and !$model.started) 'wrong pins stop before access'
$wrongProof=$cliProof.PSObject.Copy()
$wrongProof.identity='changed'
Assert-BlockedConnection 'DesktopHostUnverified' $target $wrongProof
$model.scenario='missing'
Assert-BlockedConnection 'FixtureListenerMissing'
Assert-Fixture (!$model.started) 'no proxy without listener'
$model.scenario='wrongHome'
Assert-BlockedConnection 'DesktopHandshakeFailed'
$model.scenario='wrongServer'
Assert-BlockedConnection 'DesktopServerMismatch'
Reset-Fixture
$script:controlProbes=0
function Get-PrControlPath { $script:controlProbes++; throw 'FixtureMissing' }
foreach ($badId in $null,'','bad/dispatch') {
    $bad=$fixtureRecord.PSObject.Copy()
    $bad.dispatch_id=$badId
    $reason=Get-PrWorkerReadiness $cfg $bad $fixtureIndex $pass { 340000 }
    Assert-Fixture ($reason -ceq 'InvalidDispatchIdentity' -and !$pass.deferred.Count) 'invalid identity only affects that record'
}
$reason=Get-PrWorkerReadiness $cfg $fixtureRecord $fixtureIndex $pass { 340000 }
Assert-Fixture ($reason -ceq 'DesktopControlUnavailable' -and $pass.deferred[$targetId] -ceq $reason -and
    !$model.started -and !$model.opens) 'unavailable endpoint before planning'
$other=$fixtureRecord.PSObject.Copy()
$other.destination=$fixtureRecord.destination.PSObject.Copy()
$other.destination.task_id='99999999-9999-4999-8999-999999999999'
$other.message_id='fixture-unrelated'
$fixtureIndex.byId[$other.message_id]=$other
$reason=Get-PrWorkerReadiness $cfg $other $fixtureIndex $pass { 340000 }
Assert-Fixture ($reason -ceq 'DesktopControlUnavailable' -and $controlProbes -eq 1 -and !$model.opens) 'one failed control lookup per tick'
Reset-Fixture
$reason=Get-PrWorkerReadiness $cfg $fixtureRecord $fixtureIndex $pass { 340000 }
Assert-Fixture ($reason -ceq 'DesktopControlUnavailable' -and $controlProbes -eq 2) 'fresh check on next tick'

function Get-PrMessageHashEvidence($Record) { [pscustomobject]@{valid=($Record.payload_hash -ceq ('b'*64))} }
$owner=[pscustomobject]@{owner='fixture';generation='1'}
$claimed=$fixtureRecord.PSObject.Copy()
$claimed.PSObject.Properties.Remove('administrative_closure')
$claimed | Add-Member NoteProperty authoritative $true
$claimed.state='Delivery Attempted'
$claimed.attempts=@([pscustomobject]@{
    attempt_id=$attempt;outcome='Pending';completed_at_utc=$null
    transport_owner=$owner.owner;transport_generation=$owner.generation
})
$claimed.attempt_count=1
Assert-PrCurrentAttempt $owner $claimed $claimed $attempt
foreach ($field in 'dispatch_id','message_id','payload_hash','receipt','result','attempt_count','state',
                   'transport_owner','transport_generation','outcome','attempt_id','completed_at_utc','administrative_closure') {
    $changed=$claimed.PSObject.Copy()
    $changed.attempts=@($claimed.attempts[0].PSObject.Copy())
    if ($field -ceq 'administrative_closure') { $changed | Add-Member NoteProperty administrative_closure $true }
    elseif ($changed.PSObject.Properties[$field]) { $changed.$field='changed' }
    else { $changed.attempts[0].$field='changed' }
    $rejected=$false
    try { Assert-PrCurrentAttempt $owner $claimed $changed $attempt }
    catch { $rejected=$_.Exception.Message -ceq 'ClaimChangedAfterReadiness' }
    Assert-Fixture $rejected "changed claim $field"
}
"PASS $checked offline Desktop binding checks"
