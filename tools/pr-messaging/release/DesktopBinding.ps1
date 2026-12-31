# The worker and adapter use separate read-only proxies. Bind to the same
# Windows server process lifetime and socket, never to a stored thread tree.
function Get-PrDesktopPin($Config,$Target) {
    $pins = switch -CaseSensitive ($Config.expected_machine) {
        'OFFICEASSIST' {
            $project='3750c6a8-356e-41b1-b3af-3bdcec5543c3'
            @{
                '01a03956-fe55-7f62-9c0a-17c18f763320'='Email Monitor'
                '01a03956-fa4f-77c1-9ab7-f709e5f1174e'='Invoice Entry'
                '01a07d59-9052-7623-a03c-f2b80b9116e0'='Doc Scan'
            }
        }
        'WES-VIDEOEDITOR' {
            $project='d0e2c36c-2fe7-440d-a88a-dafb64b147de'
            @{'01a05967-9a05-7081-a62e-616b2d8e61fd'='Quickbooks'}
        }
        default { throw 'DesktopPinMismatch' }
    }
    if ($Config.expected_machine -isnot [string] -or $Target.machine -isnot [string] -or
        $Target.machine -cne $Config.expected_machine -or $Target.machine -cne [Environment]::MachineName -or
        $Target.task_id -isnot [string] -or $Target.task_id -cnotin @($pins.Keys) -or
        $Target.task_id -ceq $Config.dispatcher_task_id -or $Target.project_room -isnot [string] -or
        $Target.project_room -cne $pins[$Target.task_id] -or !(Test-LtPinnedDestination $Config $Target)) {
        throw 'DesktopPinMismatch'
    }
    [pscustomobject]@{
        machine=$Config.expected_machine; task_id=$Target.task_id; project_room=$pins[$Target.task_id]
        project_id=$project; workspace='C:\Codex\Wiki Files'
    }
}

function Test-PrReadinessIdentity($Record) {
    foreach ($field in 'message_id','dispatch_id') {
        if (!$Record.PSObject.Properties[$field] -or $Record.$field -isnot [string] -or
            $Record.$field -cnotmatch '^[A-Za-z0-9][A-Za-z0-9._-]{2,127}\z') { return $false }
    }
    return ($Record.payload_hash -is [string] -and $Record.payload_hash -cmatch '^[a-f0-9]{64}\z')
}

function Get-PrAttemptReadinessProof($RoomProof,$Record,$AttemptId,$ConfigHash) {
    # The digest links the pre-claim observation to one attempt. It is not
    # authority. The adapter also requires a matching live claim and journal.
    if ($RoomProof -isnot [string] -or $RoomProof -cnotmatch '^[0-9a-f]{64}\z' -or
        $ConfigHash -isnot [string] -or $ConfigHash -notmatch '^[0-9a-f]{64}\z' -or
        $AttemptId -isnot [string] -or $AttemptId -cnotmatch '^lt-[0-9a-f]{32}\z' -or
        !(Test-PrReadinessIdentity $Record)) { throw 'InvalidAttemptProof' }
    Get-LtSha256 (@('PrAttempt/v1',$RoomProof,$ConfigHash.ToLowerInvariant(),$Record.message_id,
        $Record.dispatch_id,$Record.payload_hash,$AttemptId) -join '/')
}

function Close-PrBoundDesktop($Desktop) {
    if (!$Desktop -or !$Desktop.ContainsKey('binding')) { return }
    $b=$Desktop.binding
    if ($b.closed) { return }
    $b.closed=$true
    try {
        if ($b.proxy) { Stop-PrDesktopProxy -Proxy $b.proxy }
    } finally { Close-PrDesktopHost -HostEvidence $b.endpoint }
}

function Assert-PrDesktopConnection($Binding,[int]$Budget=2000) {
    if (!$Binding -or $Binding.closed -or $Budget -le 0 -or $Budget -gt 10000) { throw 'DesktopUnavailable' }
    $probeClock=[Diagnostics.Stopwatch]::StartNew()
    Assert-PrDesktopHost -HostEvidence $Binding.endpoint
    $diag=@{method='server/diagnostics';id=[guid]::NewGuid().ToString('N');params=@{}}
    $time=$Budget-$probeClock.ElapsedMilliseconds
    if ($time -le 0) { throw 'DesktopDeadline' }
    $outcome=Invoke-PrProxyExchange $Binding.proxy $diag $time
    $reported=$outcome.result.process.id
    if ($outcome.id -cne $diag.id -or ($reported -isnot [int] -and $reported -isnot [long]) -or
        $reported -ne $Binding.endpoint.server_pid) { throw 'DesktopServerMismatch' }
    Assert-PrDesktopHost -HostEvidence $Binding.endpoint
    if ($probeClock.ElapsedMilliseconds -ge $Budget) { throw 'DesktopDeadline' }
}

function Connect-PrRecipientDesktop($Config,$Target,$CliProof,[switch]$AllowActivation) {
    $ErrorActionPreference='Stop'
    $pin=Get-PrDesktopPin $Config $Target
    if ($Config.cli_package_full_name -cne 'OpenAI.Codex_26.1215.8310.0_x64__2p2nqsd0c76g0' -or
        $Config.cli_sha256 -ine '682A6CDCB52E465A186EC5F075D12A38D1CF49A9B220BB2303303E922FDC5F4E') {
        throw 'DesktopVersionMismatch'
    }
    Connect-PrVerifiedDesktop $Config $pin $CliProof -AllowActivation:$AllowActivation
}

# Callers must first verify the route and exact package against their own
# approved pins. Shared session verification never grants a destination.
function Connect-PrVerifiedDesktop($Config,$Pin,$CliProof,[switch]$AllowActivation) {
    $ErrorActionPreference='Stop'
    if (!(Test-PrDesktopProjectPin $Pin) -or $Pin.machine -cne $Config.expected_machine -or
        ($AllowActivation -and $Pin.project_id.StartsWith('local-',[StringComparison]::Ordinal))) { throw 'DesktopPinMismatch' }
    $endpoint=Get-PrDesktopHost $Config
    $binding=@{endpoint=$endpoint; target=$pin; proxy=$null; closed=$false; opened=$false; allow_open=[bool]$AllowActivation}
    $failure='DesktopHostUnverified'
    try {
        if ($endpoint.session_id -cnotmatch '^[a-f0-9]{64}\z' -or !$CliProof.file.CanRead -or
            $endpoint.cli_identity -cne $CliProof.identity -or $Config.cli_path -cne $CliProof.path -or
            $Config.cli_sha256 -ine $CliProof.sha256 -or $Config.cli_package_full_name -cne $CliProof.package) { throw 'CLI' }
        $timer=[Diagnostics.Stopwatch]::StartNew()
        $failure='DesktopProxyUnavailable'
        $binding.proxy=Start-PrDesktopProxy -CliPath $CliProof.path -SocketPath $endpoint.socket_path
        $failure='DesktopHandshakeFailed'
        $hello=@{id=[guid]::NewGuid().ToString('N');method='initialize';params=@{
            clientInfo=@{name='byh_dispatcher';version='0.4.17'};capabilities=@{experimentalApi=$true}
        }}
        $reply=Invoke-PrProxyExchange $binding.proxy $hello (5000-$timer.ElapsedMilliseconds)
        if ($reply.id -cne $hello.id -or $reply.result.platformFamily -cne 'windows' -or
            $reply.result.platformOs -cne 'windows' -or $reply.result.codexHome -isnot [string] -or
            $reply.result.codexHome -cne $endpoint.codex_home) { throw 'WrongServer' }
        Invoke-PrProxyExchange $binding.proxy @{method='initialized';params=@{}} (5000-$timer.ElapsedMilliseconds)
        $failure='DesktopServerMismatch'
        Assert-PrDesktopConnection $binding (5000-$timer.ElapsedMilliseconds)
        # DispatchReadiness supplies the scoped reader dynamically so there
        # is no cross-module closure or session credential in a child argv.
        $context=New-PrDesktopContext $endpoint.session_id @($pin) { throw 'UnscopedExchangeForbidden' }
        $context.binding=$binding
        return $context
    } catch {
        Close-PrBoundDesktop @{binding=$binding}
        throw $failure
    }
}

function Invoke-PrDesktopRead($Binding,$Request,[int]$Budget,$Session) {
    if ($Binding.closed -or $Session -cne $Binding.endpoint.session_id -or $Budget -le 0) { throw 'DesktopUnavailable' }
    $target=$Binding.target
    if ($Request.method -ceq 'thread/list') {
        if ($Request.params.includedThreadIds.Count -ne 1 -or $Request.params.includedThreadIds[0] -cne $target.task_id -or
            $Request.params.projectId -cne $target.project_id) { throw 'DesktopPinMismatch' }
    } elseif ($Request.method -cnotin 'thread/read','thread/turns/list','thread/queue/list' -or
        $Request.params.threadId -cne $target.task_id) { throw 'DesktopPinMismatch' }
    $answer=Invoke-PrProxyExchange $Binding.proxy $Request $Budget
    if ($answer.id -cne $Request.id) { throw 'DesktopCorrelation' }
    [pscustomobject]@{id=$answer.id;session_id=$Session;result=$answer.result}
}

function Open-PrPinnedRoom($Binding,$Target) {
    if (!$Binding.allow_open -or $Binding.closed -or $Binding.opened) { throw 'ActivationNotPermitted' }
    foreach ($field in 'task_id','machine','workspace','project_id','project_room') {
        if ($Target.$field -isnot [string] -or $Target.$field -cne $Binding.target.$field) { throw 'DesktopPinMismatch' }
    }
    if ($Target.task_id -cnotmatch '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}\z') { throw 'DesktopPinMismatch' }
    $Binding.opened=$true
    Assert-PrDesktopConnection $Binding
    Invoke-PrLocalThreadLink $Target.task_id
}

function Invoke-PrLocalThreadLink([string]$ThreadId) {
    # Target only the signed Store family. No generic URL handler fallback.
    if ($ThreadId -cnotmatch '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}\z') { throw 'InvalidThreadId' }
    Add-Type -AssemblyName System.Runtime.WindowsRuntime -ErrorAction Stop
    $null=[Windows.System.Launcher,Windows.System,ContentType=WindowsRuntime]
    $options=[Windows.System.LauncherOptions,Windows.System,ContentType=WindowsRuntime]::new()
    $options.TargetApplicationPackageFamilyName='OpenAI.Codex_2p2nqsd0c76g0'
    $options.DisplayApplicationPicker=$false
    $convert=@([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -ceq 'AsTask' -and $_.IsGenericMethodDefinition -and $_.GetParameters().Count -eq 1 -and
        $_.GetParameters()[0].ParameterType.Name -ceq ('IAsyncOperation' + [char]96 + '1')
    })
    if ($convert.Count -ne 1) { throw 'LauncherUnavailable' }
    $method=$convert[0].MakeGenericMethod([bool])
    # The two routes share this last check. The session can unlock while
    # Desktop or the manager is being checked, or during WinRT setup.
    Assert-PrActivationSession
    $operation=[Windows.System.Launcher]::LaunchUriAsync([uri]('codex://threads/'+$ThreadId),$options)
    $result=$method.Invoke($null,@($operation))
    if (!$result.Wait(3000)) { throw 'ActivationUnconfirmed' }
    return $result.GetAwaiter().GetResult()
}

function Get-PrWorkerReadiness($Config,$Record,$Index,$Tick,[scriptblock]$RemainingMilliseconds) {
    # Check individual conflicts before paying for a proxy or touching a room.
    $task=$Record.destination.task_id
    if (!(Test-PrReadinessIdentity $Record)) { return 'InvalidDispatchIdentity' }
    $reason=Get-PrConflictReason $Record $Index
    if ($reason -cne 'Eligible') { return $reason }
    if ($Tick.deferred.ContainsKey($task)) { return $Tick.deferred[$task] }
    if ((& $RemainingMilliseconds) -le 225000) { return 'InsufficientBudget' }
    $verified=$desktopLink=$null
    try {
        if ($Config.PSObject.Properties['local_queue_task_id'] -and (Test-PrLocalQueueRoute $Config $Record)) {
            if (!$Tick.ContainsKey('proofs')) { $Tick.proofs=@{} }
            $Tick.proofs.Remove($task)
            $null=Get-PrLocalQueueTarget $Config $Record
            $verified=& { . "$PSScriptRoot\CliReview.ps1"; Open-LtVerifiedCli $Config }
            $Tick.proofs[$task]=& {
                . "$PSScriptRoot\CliReview.ps1"
                Get-PrLocalQueueProof $Config $Record $verified
            }
            if ((& $RemainingMilliseconds) -le 225000) { throw 'InsufficientBudget' }
            return 'Eligible'
        }
        # Missing listener is a local, pre-claim deferral. Do not start a
        # server or let the CLI choose an unrelated embedded instance.
        # A missing Desktop endpoint is shared by observed routes on this
        # host. Remember only failure for this pass. Never cache readiness,
        # switch transports, or suppress a separately pinned local route.
        if ($Tick.ContainsKey('controlUnavailable')) { throw 'DesktopControlUnavailable' }
        try { $null=Get-PrControlPath } catch {
            $Tick.controlUnavailable=$true
            throw 'DesktopControlUnavailable'
        }
        # Don't propagate CliReview's strict mode to legacy record selection.
        $verified=& { . "$PSScriptRoot\CliReview.ps1"; Open-LtVerifiedCli $Config }
        $desktopLink=& {
            . "$PSScriptRoot\CliReview.ps1"
            Get-PrBoundDesktop $Config $Record.destination $verified -AllowActivation
        }
        $reason=Get-PrDispatchReadiness 'Eligible' $Record $Index $Tick $desktopLink $RemainingMilliseconds
        if ($reason -ceq 'Eligible') {
            Assert-PrDesktopConnection $desktopLink.binding
            if ((& $RemainingMilliseconds) -le 225000) { throw 'InsufficientBudget' }
        }
        return $reason
    } catch {
        $reason=$_.Exception.Message
        # A record-specific exclusion must not block other work in the room.
        if ($reason -ceq 'LocalQueueRequiresObservedIdle') { return $reason }
        if ($reason -cnotin 'DesktopControlUnavailable','DesktopHostUnverified','DesktopPinMismatch','DesktopVersionMismatch',
            'ActivationHostUnverified','ActivationSessionNotLocked','LocalProfileUnverified','LocalQueueRouteInvalid',
            'DesktopProxyUnavailable','DesktopHandshakeFailed','DesktopServerMismatch','DesktopHostChanged','InsufficientBudget') {
            $reason='ObserverUnavailable'
        }
        if ($Tick.ContainsKey('proofs')) { $Tick.proofs.Remove($task) }
        $Tick.deferred[$task]=$reason
        return $reason
    } finally {
        try { Close-PrBoundDesktop $desktopLink }
        finally { if ($verified) { $verified.file.Dispose() } }
    }
}

function Assert-PrCurrentAttempt($Config,$Earlier,$Latest,$AttemptId) {
    if (!$Latest -or $Latest -is [array] -or $Latest.authoritative -isnot [bool] -or !$Latest.authoritative -or
        $Latest.state -cne 'Delivery Attempted' -or ($Latest.PSObject.Properties['administrative_closure'] -and $Latest.administrative_closure) -or
        $Latest.receipt -or $Latest.result -or
        $Latest.message_id -cne $Earlier.message_id -or $Latest.dispatch_id -cne $Earlier.dispatch_id -or
        $Latest.payload_hash -cne $Earlier.payload_hash -or $Latest.destination.task_id -cne $Earlier.destination.task_id -or
        $Latest.destination.machine -cne $Earlier.destination.machine -or
        $Latest.destination.project_room -cne $Earlier.destination.project_room -or
        $Latest.attempts -isnot [array] -or !$Latest.attempts.Count -or
        $Latest.attempts.Count -ne $Latest.attempt_count -or $Latest.attempt_count -ne $Earlier.attempt_count -or
        !(Get-PrMessageHashEvidence $Latest).valid) { throw 'ClaimChangedAfterReadiness' }
    $last=$Latest.attempts[-1]
    if ($last.attempt_id -cne $AttemptId -or $last.outcome -cne 'Pending' -or $last.completed_at_utc -or
        $last.transport_owner -cne $Config.owner -or $last.transport_generation -cne $Config.generation -or
        @($Latest.attempts | Where-Object attempt_id -CEQ $AttemptId).Count -ne 1) { throw 'ClaimChangedAfterReadiness' }
}
