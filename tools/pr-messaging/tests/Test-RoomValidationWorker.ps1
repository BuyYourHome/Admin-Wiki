# Offline integration using one synthetic room and a private TEMP directory per case.
$ErrorActionPreference='Stop'
$tools=Split-Path -Parent $PSScriptRoot
. "$tools\low-token\Common.ps1"
. "$tools\low-token\Canary.Guards.ps1"
. "$tools\release\QueuedActivation.ps1"
. "$tools\release\RoomValidationActivation.ps1"
foreach ($library in 'DesktopProject','DesktopMetadata','DispatchReadiness','RecipientReadiness','RecipientObserver','DesktopBinding') {
    . "$tools\release\$library.ps1"
}
. "$tools\release\RoomReviewCopy.ps1"
. "$tools\release\RoomValidation.ps1"
. "$tools\release\RoomValidationAck.ps1"
. "$tools\release\RoomValidationWorker.ps1"
. "$tools\release\RoomValidationProof.ps1"

# Exercise the real publisher and reader together. Import only the pure
# parsing functions, never the readiness entry point or its manager calls.
$errors=$null
$validator=[Management.Automation.Language.Parser]::ParseFile(
    "$tools\Test-ProjectRoomMessagingReadiness.ps1",[ref]$null,[ref]$errors)
$functions=@($validator.EndBlock.Statements | Where-Object {
    $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and
    $_.Name -in 'ConvertFrom-ReadinessJson','Test-SingleCount','Test-ExplicitFalse'
})
if ($errors.Count -or $functions.Count -ne 3) { throw 'Missing readiness parsing functions' }
foreach ($f in $functions) { . ([scriptblock]::Create($f.Extent.Text)) }

function Assert-WorkerProofRoundTrip($OutputRow,$Row,$Readiness) {
    $target=$Row.destination
    $jean=$false
    $uuidPattern='^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z'
    $completed=$Row.PSObject.Copy()
    $completed.state='Completed'
    $completed.attempts=@($Row.attempts[0].PSObject.Copy())
    $completed.attempts[0].outcome='Delivered'
    $completed.result=@{data=@{message_id=$Row.message_id;payload_hash=$Row.payload_hash;business_action_performed=$false}}
    $candidate=$Readiness.PSObject.Copy()
    $candidate | Add-Member validation_attempt_id $Row.attempts[0].attempt_id
    if (!(Test-PrWorkerProof $OutputRow.worker_evidence $OutputRow.proof_sha256 $completed $candidate)) {
        throw 'Readiness rejected the isolated worker output'
    }
}

# Load only the existing synthetic builders.
foreach ($name in 'RoomValidation','ValidationAck') {
    $file=if ($name -eq 'ValidationAck') { 'Test-RoomValidationAck.ps1' } else { 'Test-RoomValidation.ps1' }
    $errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile("$PSScriptRoot\$file",[ref]$null,[ref]$errors)
    $builder=@($ast.EndBlock.Statements | Where-Object {
        $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq ('New-'+$name+'Fixture')
    })
    if ($errors.Count -or $builder.Count -ne 1) { throw 'Invalid synthetic fixture source' }
    . ([scriptblock]::Create($builder[0].Extent.Text))
}

function Remove-SyntheticValidationFiles([string]$Root,[string]$Key) {
    if (!(Test-Path -LiteralPath $Root)) { return }
    $temp=[IO.Path]::GetTempPath()
    if ($Key -cnotmatch '^test-[a-f0-9]{16}\z' -or
        $Root -cne [IO.Path]::Combine($temp,'test-'+(Get-LtSha256 $Key).Substring(0,16))) { throw 'Unexpected test path' }
    Assert-LtUnder $Root $temp
    Assert-LtUnder "$Root\guard.json" $Root
    $guard=Read-LtJson "$Root\guard.json"
    if ($guard.MessageId -cne $Key -or $guard.AttemptId -cnotmatch '^lt-[a-f0-9]{32}\z') { throw 'Foreign test guard' }
    $marker=Get-LtSubmissionMarkerPath $Root $Key $guard.AttemptId
    foreach ($path in @($marker,"$Root\manifests\fixture-archive.json","$Root\last-cli-result.json",
        "$Root\activation-$($guard.AttemptId).json","$Root\activation-result.json",
        "$Root\claim.json","$Root\proof.json","$Root\journal.json","$Root\config.json","$Root\guard.json")) {
        Assert-LtUnder $path $Root
        if ([IO.File]::Exists($path)) { [IO.File]::Delete($path) }
    }
    foreach ($child in 'manifests','submissions') {
        Assert-LtUnder "$Root\$child" $Root
        if ([IO.Directory]::Exists("$Root\$child")) { [IO.Directory]::Delete("$Root\$child",$false) }
    }
    [IO.Directory]::Delete($Root,$false)
}

function Test-IsolatedTick([string]$Case,[string]$Expected,[int]$Submissions,[string]$DeferredReason='') {
    $localCase=$Case.StartsWith('local ')
    $expectedOpens=[int]($Case -cin 'local opens','local timeout','local accepted after link','local lost read')
    $sample=New-RoomValidationFixture
    $key='test-'+[guid]::NewGuid().ToString('N').Substring(0,16)
    $target=$sample.Records[0]
    # The real readiness gate requires a local machine pin. All other identities
    # and all Desktop traffic remain fictional, including on production hosts.
    $machine=[Environment]::MachineName
    $sample.Destination.machine=$target.destination.machine=$machine
    $sample.Client.machine=$sample.Client.registrations[0].machine=$machine
    $sample.Manifests[0].execution_machine=$machine
    $sample.Manifests[0].messaging_readiness.dispatcher_worker_task_name="BYH PR Messaging Worker - $machine"
    $sample.Records[1].destination.machine=$machine
    $sample.Records[1].payload_hash=Get-LtPayloadHash $sample.Records[1]
    $sample.JournalEntries[1].payload_hash=$sample.Records[1].payload_hash
    $fixturePin=[pscustomobject]@{
        machine=$machine; task_id=$target.destination.task_id; project_room=$target.destination.project_room
        project_id='55555555-5555-4555-8555-555555555555'; workspace='C:\Fixture'
    }
    if ($Case -ceq 'wrong pin') { $fixturePin.task_id=$sample.Records[1].destination.task_id }
    # Model the wire format on both 5.1 and 7.7, which decode UTC differently.
    $target.created_at_utc=$target.updated_at_utc=$target.events[0].at_utc=('"2026-01-01T00:02:00.1234567Z"' | ConvertFrom-Json)
    $target.message_id=$key; $target.dispatch_id=$key; $target.payload.validation_message_id=$key
    $target.payload_hash=Get-LtPayloadHash $target
    $sample.MessageId=$key; $sample.PayloadHash=$target.payload_hash
    $sample.Manifests[0].messaging_readiness.validation_message_id=$key
    $sample.Manifests[0].messaging_readiness.validation_payload_hash=$target.payload_hash
    # Include both an unrelated open journal entry and an unjournaled pending attempt.
    $other=$sample.Records[1].PSObject.Copy()
    $other.message_id='untracked-calendar'; $other.dispatch_id=$other.message_id
    $other.attempts=@($other.attempts[0].PSObject.Copy()); $other.attempts[0].attempt_id='lt-untracked'
    $sample.Records+=@($other)
    $ownerFixture=[pscustomobject]@{
        owner='lab-worker'; generation='test-1'; mode='Live'; task_id=$sample.DispatcherTaskId
        machine=$sample.Destination.machine; sid='fixture-sid'
    }
    $base=[pscustomobject]@{
        schema_version=1; package_sha256='a'*64;queued_receipt_warning_seconds=600
        owner=$ownerFixture.owner; generation=$ownerFixture.generation; dispatcher_task_id=$ownerFixture.task_id
        expected_machine=$ownerFixture.machine; expected_sid=$ownerFixture.sid; cli_path='C:\fixture\codex.exe'
        state_directory='fixture-only'; manifest_directory='fixture-only'; destinations=@($other.destination)
    }
    $baseline=Get-LtVersion @($sample,$base,$ownerFixture,$fixturePin)
    $temp=[IO.Path]::GetTempPath()
    $root=[IO.Path]::Combine($temp,'test-'+(Get-LtSha256 $key).Substring(0,16))
    if ($temp.StartsWith('\\') -or (Test-Path -LiteralPath $root)) { throw 'Expected unused local test path' }
    $ctx=@{claims=0; submissions=0; reads=0; checks=0; saved=$null; opens=0; requests=0; queues=0; invalid=$false
        gets=0;hosts=0;waits=0}
    # Neither fixture route may reach Windows. Move only the test deadline
    # past the grace period. Use the actual window test and exclusive writer.
    $realWindow=(Get-Command Test-PrActivationWindow).ScriptBlock
    function Test-PrActivationWindow($cfg,$item,$row,$now) {
        & $realWindow $cfg $item $row $now.AddSeconds(31)
    }
    function Invoke-PrLocalThreadLink($thread) {
        $ctx.opens++
        $attempt=$ctx.saved.attempts[0].attempt_id
        $linkGuard=Read-LtJson "$root\activation-$attempt.json"
        $sent=Read-LtJson "$root\proof.json"
        if (!$localCase -or $thread -cne $fixturePin.task_id -or $sent.queue_message_id -cne $linkGuard.queue_message_id -or
            $linkGuard.thread_id -cne $thread -or $linkGuard.attempt_id -cne $attempt -or $ctx.gets -ne 3 -or !$ctx.waits) {
            $ctx.invalid=$true
        }
        if ($Case -ceq 'local timeout') { throw 'Mock failed to confirm launch' }
        return $true
    }
    if ($localCase) {
        function Start-Sleep { $ctx.waits++ }
    }
    # Exercise the full metadata and queue readers. Change the fixture between
    # stages only, so a changed proof cannot be confused with a torn snapshot.
    $mockExchange={
        param($rpc,$budget,$sessionKey)
        $ctx.requests++
        $afterClaim=$ctx.claims -gt 0
        $atGuard=!$afterClaim -and [IO.File]::Exists("$root\guard.json")
        $changed=($Case -ceq 'guard drift' -and $atGuard) -or ($Case -ceq 'claim drift' -and $afterClaim)
        $runtimeState=if ($Case -ceq 'busy' -or ($Case -ceq 'claim busy' -and $afterClaim)) { 'active' }
            elseif ($Case -ceq 'unloaded' -or ($Case -ceq 'guard unloaded' -and $atGuard)) { 'notLoaded' }
            else { 'idle' }
        $threadFixture=[pscustomobject]@{
            id=$fixturePin.task_id; cwd=$fixturePin.workspace; projectId=$fixturePin.project_id
            sessionId='fixture-tree'; status=[pscustomobject]@{type=$runtimeState}
        }
        if ($sessionKey -cne ('f'*64) -or $budget -le 0 -or
            ($rpc.method -cne 'thread/list' -and $rpc.params.threadId -cne $fixturePin.task_id)) { $ctx.invalid=$true }
        $replyFixture=[pscustomobject]@{id=$rpc.id; session_id=$sessionKey; result=$null}
        if ($Case -ceq 'claim session changed' -and $afterClaim) { $replyFixture.session_id='e'*64 }
        switch -CaseSensitive ($rpc.method) {
            'thread/list' {
                if ($rpc.params.includedThreadIds.Count -ne 1 -or $rpc.params.includedThreadIds[0] -cne $fixturePin.task_id -or
                    $rpc.params.projectId -cne $fixturePin.project_id -or $rpc.params.archived) { $ctx.invalid=$true }
                if ($Case -ceq 'wrong project') { $threadFixture.projectId='66666666-6666-4666-8666-666666666666' }
                $replyFixture.result=[pscustomobject]@{data=@($threadFixture);nextCursor=$null}
            }
            'thread/turns/list' {
                if ($rpc.params.itemsView -cne 'notLoaded') { $ctx.invalid=$true }
                $historyRow=[pscustomobject]@{id='77777777-7777-4777-8777-777777777777';status='completed'
                    items=@();itemsView='notLoaded';completedAt=1720000000L}
                if ($changed) { $historyRow.completedAt++ }
                $replyFixture.result=[pscustomobject]@{data=@($historyRow);nextCursor=$null}
            }
            'thread/read' {
                if ($rpc.params.includeTurns) { $ctx.invalid=$true }
                $replyFixture.result=[pscustomobject]@{thread=$threadFixture}
            }
            'thread/queue/list' {
                $ctx.queues++
                if ($rpc.params.limit -ne 1 -or ($ctx.queues -le 2 -and [IO.Directory]::Exists($root)) -or
                    ($ctx.queues -in 3,4 -and !$atGuard) -or ($ctx.queues -gt 4 -and !$afterClaim)) { $ctx.invalid=$true }
                if ($Case -ceq 'unavailable') { throw 'Synthetic queue unavailable' }
                $replyFixture.result=[pscustomobject]@{data=@();nextCursor=$null}
                if ($Case -ceq 'pending') { $replyFixture.result.data=@([pscustomobject]@{id='pending'}) }
                if ($Case -ceq 'claim pending' -and $afterClaim) { $replyFixture.result.nextCursor='more' }
            }
            default { $ctx.invalid=$true; throw 'Unexpected Desktop method' }
        }
        $replyFixture
    }
    $params=@{
        Run=@{Directory=$root; ExpectedVersion=(Get-LtVersion $target); Config=$base; MessageId=$key
            PayloadHash=$target.payload_hash; Client=$null; ManifestCount=0}
        VerifyBinding={ $ctx.checks++ }
        RemainingMilliseconds={ 400000 }
        ReadInventory={
            $ctx.reads++
            $rows=@($sample.Records)
            if ($ctx.saved) {
                $rows[0]=$ctx.saved.PSObject.Copy()
                if ($Case -ceq 'conflict') {
                    $rows[1]=$rows[1].PSObject.Copy()
                    $rows[1].destination=$sample.Destination
                }
            }
            $bytes=[Text.Encoding]::UTF8.GetBytes(($sample.Manifests[0] | ConvertTo-Json -Depth 10))
            [pscustomobject]@{
                Owner=$ownerFixture; Client=$sample.Client
                Set=[pscustomobject]@{Files=@{'fixture-archive.json'=$bytes}; Manifests=$sample.Manifests}
                Evidence=[pscustomobject]@{records=$rows; journal=$sample.JournalEntries; used=$false
                    holds=@(); markers=@(); results=@(); spool=@()}
            }
        }
        SelectScope={ param($inventory)
            $inputs=$sample.Clone(); $inputs.Records=$inventory.Evidence.records
            $selected=Get-PrValidationScope @inputs
            $enrolled=$base.PSObject.Copy(); $enrolled.destinations+=@($sample.Destination)
            $selected | Add-Member Enrollment ([pscustomobject]@{already_enrolled=$false;config=$enrolled})
            $selected
        }
        Claim={ param($request,$private)
            $ctx.claims++
            $reservation=Read-LtJson "$root\guard.json"
            $intent=Read-LtJson "$root\journal.json"
            if ($ctx.claims -ne 1 -or $ctx.queues -ne (4*[int](!$localCase)) -or $request.MessageId -cne $key -or $private.state_directory -cne $root -or
                $private.schema_version -or $private.package_sha256 -or $private.destinations.Count -ne 1 -or
                $private.destinations[0].task_id -cne $sample.Destination.task_id -or
                $private.manifest_directory -cne "$root\manifests" -or $intent.entries.Count -ne 1 -or
                $intent.entries[0].phase -cne 'planned' -or $intent.entries[0].attempt_id -cne $request.AttemptId -or
                (Get-LtVersion $reservation) -cne (Get-LtVersion $request)) { throw 'Invalid claim boundary' }
            if ($Case -ceq 'denied') { return [pscustomobject]@{claimed=$false} }
            $utc='"2026-01-01T00:03:00.1234567Z"' | ConvertFrom-Json
            if ($localCase) { $utc=[DateTime]::UtcNow.AddSeconds(-1).ToString('o') }
            $row=$target.PSObject.Copy()
            $row.state='Delivery Attempted'; $row.updated_at_utc=$utc; $row.attempt_count=1
            $row.attempts=@([pscustomobject]@{
                attempt_id=$request.AttemptId; started_at_utc=$utc; completed_at_utc=$null; outcome='Pending'; detail=$null
                transport_owner=$private.owner; transport_generation=$private.generation
            })
            $actor=[pscustomobject]@{project_room='PR Messaging Dispatcher'; task_id=$private.dispatcher_task_id; machine=$private.expected_machine}
            $row.events+=@([pscustomobject]@{event='DeliveryAttemptStarted';actor=$actor;detail=$request.AttemptId;at_utc=$utc})
            $ctx.saved=$row
            if ($Case -ceq 'lost claim') { return }
            [pscustomobject]@{claimed=$true; idempotent=$false; may_submit=$true; attempt_id=$request.AttemptId; record=$row}
        }
        ReadClaim={ param($request,$private)
            $ctx.gets++
            $latest=$ctx.saved.PSObject.Copy()
            if ($Case -ceq 'changed claim') { $latest.state='Accepted' }
            if ($Case -ceq 'local lost read' -and $ctx.opens) {throw 'Unavailable'}
            if ($Case -ceq 'local read lost after guard' -and $ctx.gets -eq 3) { throw 'Unavailable' }
            if (($Case -cin 'local received','local wrong receipt','local wrong state','local missing completion',
                    'local wrong actor','local completed','local unsafe result' -and $ctx.gets -eq 2) -or
                ($Case -ceq 'local reservation race' -and $ctx.gets -eq 3) -or
                ($Case -ceq 'local accepted after link' -and $ctx.gets -eq 5)) {
                $latest.state='Accepted'
                $latest.attempts=@($latest.attempts[0].PSObject.Copy())
                $latest.attempts[0].outcome='Delivered'
                $latest.attempts[0].completed_at_utc=[datetime]::UtcNow.ToString('o')
                $latest.receipt=[pscustomobject]@{
                    message_id=$latest.message_id;dispatch_id=$latest.dispatch_id;payload_hash=$latest.payload_hash
                    project_room=$fixturePin.project_room;task_id=$fixturePin.task_id;machine=$fixturePin.machine
                    accepted_at_utc=[datetime]::UtcNow.ToString('o')
                }
                $actor=[pscustomobject]@{project_room=$fixturePin.project_room;task_id=$fixturePin.task_id;machine=$fixturePin.machine}
                $latest.events+=@([pscustomobject]@{event='Accepted';actor=$actor;at_utc=[datetime]::UtcNow.ToString('o')})
                if ($Case -ceq 'local wrong receipt') { $latest.receipt.payload_hash='b'*64 }
                if ($Case -ceq 'local wrong state') { $latest.state='Queued' }
                if ($Case -ceq 'local wrong actor') { $actor.task_id='wrong' }
                if ($Case -ceq 'local missing completion') { $latest.attempts[0].completed_at_utc=$null }
                if ($Case -cin 'local completed','local unsafe result') {
                    $latest.state='Completed'
                    $latest.events+=@([pscustomobject]@{event='ProcessingStarted';actor=$actor;at_utc=[datetime]::UtcNow.ToString('o')})
                    $latest.result=[pscustomobject]@{
                        state='Completed';machine=$fixturePin.machine;completed_at_utc=[datetime]::UtcNow.ToString('o')
                        data=@{message_id=$latest.message_id;payload_hash=$latest.payload_hash;business_action_performed=($Case -ceq 'local unsafe result')}
                    }
                    $latest.events+=@([pscustomobject]@{event='FinalResult';actor=$actor;at_utc=[datetime]::UtcNow.ToString('o')})
                }
            }
            $latest
        }
        Submit={ param($request,$private,$claimed,$link,$arguments)
            $ctx.submissions++
            $intent=Read-LtJson "$root\journal.json"
            New-PrValidationMarker $request $private $claimed $arguments
            $duplicateRejected=$false
            try { New-PrValidationMarker $request $private $claimed $arguments }
            catch [IO.IOException] { $duplicateRejected=$true }
            if (!$duplicateRejected) { throw 'Repeated submission marker was accepted' }
            $marker=Read-LtJson (Get-LtSubmissionMarkerPath $root $key $request.AttemptId)
            if ($ctx.submissions -ne 1 -or $ctx.queues -ne (6*[int](!$localCase)) -or $ctx.reads -ne 2 -or $intent.entries[0].phase -cne 'submission_started' -or
                (!$localCase -and $link.session_id -cne ('f'*64)) -or $marker.recipient_proof -cne $request.RecipientProof -or
                (Get-LtVersion $arguments) -cne (Get-LtVersion $marker.arguments) -or
                $claimed.message_id -cne $key -or $private.state_directory -cne $root) { throw 'Invalid submission boundary' }
            $fake=New-ValidationAckFixture
            $fake.Marker.arguments[4]=$fake.Marker.arguments[4].Replace($fake.Marker.message_id,$key).Replace($fake.Record.payload_hash,$claimed.payload_hash)
            $wanted=$fake.Marker.arguments
            if (!$localCase) { $wanted+=@('--remote','unix://') }
            if ((Get-LtVersion $arguments) -cne (Get-LtVersion $wanted)) {
                throw 'Unexpected CLI route'
            }
            $fake.Response.stdout=$fake.Result.stdout
            $fake.Response | Add-Member started_at_utc ([DateTime]::UtcNow.ToString('o'))
            if ($Case -cin 'timeout','local unconfirmed') { $fake.Response.timed_out=$true }
            if ($Case -ceq 'lost reply') { return }
            $fake.Response
        }
    }
    if ($Case -cne 'no desktop') {
        $params.ConnectDesktop={
            param($privateConfig)
            if ($privateConfig.destinations.Count -ne 1 -or $privateConfig.destinations[0].task_id -cne $fixturePin.task_id -and $Case -cne 'wrong pin') {
                throw 'Unexpected Desktop scope'
            }
            if ($Case -ceq 'no listener') { throw 'DesktopControlUnavailable' }
            New-PrDesktopContext -SessionId ('f'*64) -Pins @($fixturePin) -Exchange $mockExchange -Open {
                $ctx.opens++; throw 'Validation must never activate a recipient'
            }
        }
    }
    if ($Case -ceq 'no budget') { $params.RemainingMilliseconds={ 0 } }
    if ($localCase) {
        $params.Run.Permit=[pscustomobject]@{
            scope='SingleSyntheticWithActivation';desktop_transport='LockedLocalQueue';activation_policy='OnceAfterAcknowledgment'
            machine=$fixturePin.machine;activation_task_id=$fixturePin.task_id;project_id=$fixturePin.project_id
            message_id=$key;payload_hash=$target.payload_hash;dispatcher_task_id=$sample.DispatcherTaskId
            approved=$true;business_action_authorized=$false;build='a'*64;manifest_sha256='b'*64
        }
        $params.ReadOwner={
            $fresh=$ownerFixture.PSObject.Copy()
            if ($Case -ceq 'local owner changed') { $fresh.generation='wrong' }
            $fresh
        }
        $params.ConnectDesktop={
            @{target=$fixturePin;verify_host={
                $ctx.hosts++
                if ($Case -ceq 'local unlocked') { throw 'ActivationSessionNotLocked' }
                if ($Case -ceq 'local host changed' -and $ctx.hosts -ge 5) { return 'a'*64 }
                'b'*64
            }}
        }
    }
    try {
        $failure=$null
        try { $out=@(Invoke-PrIsolatedValidation @params) } catch { $failure=$_.Exception.Message }
        if ($failure -cne $Expected -and ($failure -or $Expected)) { throw "$Case expected [$Expected], got [$failure]" }
        if ($ctx.opens -ne $expectedOpens -or $ctx.invalid -or $baseline -cne (Get-LtVersion @($sample,$base,$ownerFixture,$fixturePin))) {
            throw "Unexpected Desktop operation or input mutation during $Case"
        }
        if ($DeferredReason) {
            if ($out.Count -ne 1 -or $out[0].status -cne 'Deferred' -or $out[0].reason -cne $DeferredReason -or
                $out[0].claimed -isnot [bool] -or $out[0].claimed -or $out[0].submitted -isnot [bool] -or $out[0].submitted -or
                $ctx.claims -or $ctx.submissions -or (Test-Path -LiteralPath $root) -or
                ($Case -cin 'no budget','wrong pin' -and $ctx.requests)) {
                throw "$Case expected untouched deferral [$DeferredReason], got [$($out[0].reason)]"
            }
            return
        }
        $j=Read-LtJson "$root\journal.json"
        $reservation=Read-LtJson "$root\guard.json"
        $beforeClaim=$Expected -clike 'Validation readiness before claim:*'
        if ($reservation.RecipientProof -isnot [string] -or $reservation.RecipientProof -cnotmatch '^[a-f0-9]{64}\z' -or
            $j.entries.Count -ne 1 -or $j.entries[0].message_id -cne $key -or $ctx.claims -ne [int](!$beforeClaim) -or
            $ctx.submissions -ne $Submissions) { throw "Unexpected effects during $Case" }
        if ($Expected -clike 'Validation readiness before *' -or $Case -ceq 'changed claim') {
            $phase=if ($beforeClaim) { 'planned' } else { 'claimed' }
            $entry=$j.entries[0]
            if ($entry.phase -cne $phase -or $entry.submission_started_at_utc -or $entry.submission_completed_at_utc -or
                $entry.outcome -or $entry.submission_evidence -or (Test-Path -LiteralPath "$root\last-cli-result.json") -or
                (Test-Path -LiteralPath "$root\claim.json") -eq $beforeClaim -or
                [IO.Directory]::GetFileSystemEntries("$root\submissions").Length) { throw "Incorrect guarded stop during $Case" }
        }
        if ($Expected) {
            if ((Test-Path -LiteralPath "$root\proof.json") -or ($Submissions -and $j.entries[0].outcome -cne 'SubmissionUncertain')) {
                throw "Unjustified success during $Case"
            }
        } else {
            $proof=Read-LtJson "$root\proof.json"
            $delivered=$Case -cin 'local received','local reservation race','local accepted after link','local completed'
            $status=if ($delivered) { 'Delivered' } else { 'QueuedAwaitingReceipt' }
            if ($out.Count -ne 1 -or $out[0].status -cne $status -or $ctx.checks -lt 4 -or
                $out[0].proof_sha256 -cne (Get-FileHash -LiteralPath "$root\proof.json").Hash -or
                $proof.notification_count -ne 1 -or $proof.delivery_verified -ne $false -or $proof.accepted -ne $false -or
                $proof.queue_message_id -cne $j.entries[0].submission_evidence.queue_message_id -or
                $proof.attempt_id -cne $j.entries[0].attempt_id) { throw 'Incomplete queue evidence' }
            Assert-WorkerProofRoundTrip $out[0] $ctx.saved $sample.Manifests[0].messaging_readiness
            if ($localCase) {
                $expectedActivation=switch ($Case) {
                    'local timeout' { 'ActivationUnconfirmed' }
                    'local owner changed' { 'ActivationOwnerChanged' }
                    {$_ -cin 'local received','local completed'} { 'AlreadyAccepted' }
                    {$_ -cin 'local wrong receipt','local wrong state','local wrong actor','local missing completion','local unsafe result'} { 'Deferred' }
                    'local read lost after guard' { 'ActivationReservationUnused' }
                    'local reservation race' { 'ActivationReservationUnused' }
                    'local host changed' { 'ActivationReservationUnused' }
                    default { 'ActivationRequested' }
                }
                $savedReport=Read-LtJson "$root\activation-result.json"
                $reserved=Test-Path -LiteralPath "$root\activation-$($proof.attempt_id).json"
                if ($savedReport.activation -cne $expectedActivation -or $out[0].activation -cne $expectedActivation -or
                    $out[0].delivery_verified -ne $delivered -or $savedReport.delivery_verified -ne $delivered -or
                    $reserved -ne [bool]($expectedOpens -or $expectedActivation -ceq 'ActivationReservationUnused') -or
                    $ctx.gets -gt 11 -or $ctx.queues -or ($Case -cin 'local lost read','local read lost after guard' -and $out[0].receipt -cne 'Unverified')) {
                    throw "Wrong activation result during $Case $($savedReport | ConvertTo-Json -Compress)"
                }
            }
        }
        $calls=Get-LtVersion $ctx
        $rejection=$null
        try { $null=Invoke-PrIsolatedValidation @params } catch { $rejection=$_.Exception.Message }
        if ($rejection -cne 'Invalid or previously used validation directory or pins' -or $calls -cne (Get-LtVersion $ctx) -or
            $baseline -cne (Get-LtVersion @($sample,$base,$ownerFixture,$fixturePin))) { throw "Replay or input mutation during $Case" }
    } finally { Remove-SyntheticValidationFiles $root $key }
}

Test-IsolatedTick 'no desktop' '' 0 'ObserverUnavailable'
Test-IsolatedTick 'no listener' '' 0 'DesktopControlUnavailable'
Test-IsolatedTick 'wrong pin' '' 0 'RoomIdentityUnknown'
Test-IsolatedTick 'no budget' '' 0 'InsufficientBudget'
Test-IsolatedTick 'busy' '' 0 'Busy'
Test-IsolatedTick 'unloaded' '' 0 'ActivationRequired'
Test-IsolatedTick 'pending' '' 0 'PendingOrUnknown'
Test-IsolatedTick 'unavailable' '' 0 'ObservationUnavailable'
Test-IsolatedTick 'wrong project' '' 0 'ObservationUnavailable'
Test-IsolatedTick 'guard drift' 'Validation readiness before claim: ReadinessProofChanged' 0
Test-IsolatedTick 'guard unloaded' 'Validation readiness before claim: ActivationRequired' 0
Test-IsolatedTick 'claim drift' 'Validation readiness before submission: ReadinessProofChanged' 0
Test-IsolatedTick 'claim busy' 'Validation readiness before submission: Busy' 0
Test-IsolatedTick 'claim pending' 'Validation readiness before submission: PendingOrUnknown' 0
Test-IsolatedTick 'claim session changed' 'Validation readiness before submission: ObservationUnavailable' 0
Test-IsolatedTick 'changed claim' 'Validation claim changed before submission' 0
Test-IsolatedTick 'success' '' 1
Test-IsolatedTick 'denied' 'Fresh validation claim not confirmed' 0
Test-IsolatedTick 'lost claim' 'Fresh validation claim not confirmed' 0
Test-IsolatedTick 'conflict' 'Competing attempt or validation alias after claim' 0
Test-IsolatedTick 'timeout' 'Missing or unsuccessful adapter or CLI response' 1
Test-IsolatedTick 'lost reply' 'Missing or unsuccessful adapter or CLI response' 1
Test-IsolatedTick 'local unlocked' '' 0 'ActivationSessionNotLocked'
Test-IsolatedTick 'local unconfirmed' 'Missing or unsuccessful adapter or CLI response' 1
foreach ($case in 'local opens','local timeout','local received','local reservation race','local accepted after link',
    'local wrong state','local wrong actor','local missing completion','local completed','local unsafe result','local read lost after guard',
    'local wrong receipt','local owner changed','local host changed','local lost read') { Test-IsolatedTick $case '' 1 }
'PASS isolated validation, explicit one-use activation, receipt checks, independent work and replay protections. No live actions.'
