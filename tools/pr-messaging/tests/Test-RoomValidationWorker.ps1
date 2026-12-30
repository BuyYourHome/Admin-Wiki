# Offline integration using one synthetic room and a private TEMP directory per case.
$ErrorActionPreference='Stop'
$tools=Split-Path -Parent $PSScriptRoot
. "$tools\low-token\Common.ps1"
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

function Test-IsolatedTick([string]$Case,[string]$Expected,[int]$Submissions) {
    $sample=New-RoomValidationFixture
    $key='test-'+[guid]::NewGuid().ToString('N').Substring(0,16)
    $target=$sample.Records[0]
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
        schema_version=1; package_sha256='a'*64
        owner=$ownerFixture.owner; generation=$ownerFixture.generation; dispatcher_task_id=$ownerFixture.task_id
        expected_machine=$ownerFixture.machine; expected_sid=$ownerFixture.sid; cli_path='C:\fixture\codex.exe'
        state_directory='fixture-only'; manifest_directory='fixture-only'; destinations=@($other.destination)
    }
    $baseline=Get-LtVersion @($sample,$base,$ownerFixture)
    $temp=[IO.Path]::GetTempPath()
    $root=[IO.Path]::Combine($temp,'test-'+(Get-LtSha256 $key).Substring(0,16))
    if ($temp.StartsWith('\\') -or (Test-Path -LiteralPath $root)) { throw 'Expected unused local test path' }
    $ctx=@{claims=0; submissions=0; reads=0; checks=0; saved=$null}
    $params=@{
        Run=@{Directory=$root; ExpectedVersion=(Get-LtVersion $target); Config=$base; MessageId=$key
            PayloadHash=$target.payload_hash; Client=$null; ManifestCount=0}
        VerifyBinding={ $ctx.checks++ }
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
            if ($ctx.claims -ne 1 -or $request.MessageId -cne $key -or $private.state_directory -cne $root -or
                $private.schema_version -or $private.package_sha256 -or $private.destinations.Count -ne 1 -or
                $private.destinations[0].task_id -cne $sample.Destination.task_id -or
                $private.manifest_directory -cne "$root\manifests" -or $intent.entries.Count -ne 1 -or
                $intent.entries[0].phase -cne 'planned' -or $intent.entries[0].attempt_id -cne $request.AttemptId -or
                (Get-LtVersion $reservation) -cne (Get-LtVersion $request)) { throw 'Invalid claim boundary' }
            if ($Case -ceq 'denied') { return [pscustomobject]@{claimed=$false} }
            $utc='"2026-01-01T00:03:00.1234567Z"' | ConvertFrom-Json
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
        Submit={ param($request,$private,$claimed)
            $ctx.submissions++
            $intent=Read-LtJson "$root\journal.json"
            if ($ctx.submissions -ne 1 -or $ctx.reads -ne 2 -or $intent.entries[0].phase -cne 'submission_started' -or
                $claimed.message_id -cne $key -or $private.state_directory -cne $root) { throw 'Invalid submission boundary' }
            $fake=New-ValidationAckFixture
            $fake.Marker.arguments[4]=$fake.Marker.arguments[4].Replace($fake.Marker.message_id,$key).Replace($fake.Record.payload_hash,$claimed.payload_hash)
            $fake.Marker.message_id=$key; $fake.Marker.attempt_id=$request.AttemptId
            $fake.Result.message_id=$key; $fake.Result.attempt_id=$request.AttemptId
            $fake.Response.stdout=$fake.Result | ConvertTo-Json
            Save-PrValidationArtifact (Get-LtSubmissionMarkerPath $root $key $request.AttemptId) $fake.Marker
            Save-PrValidationArtifact "$root\last-cli-result.json" $fake.Result
            if ($Case -ceq 'timeout') { $fake.Response.timed_out=$true }
            if ($Case -ceq 'lost reply') { return }
            $fake.Response
        }
    }
    try {
        $failure=$null
        try { $out=@(Invoke-PrIsolatedValidation @params) } catch { $failure=$_.Exception.Message }
        if ($failure -cne $Expected -and ($failure -or $Expected)) { throw "$Case expected [$Expected], got [$failure]" }
        $j=Read-LtJson "$root\journal.json"
        if ($j.entries.Count -ne 1 -or $j.entries[0].message_id -cne $key -or $ctx.claims -ne 1 -or
            $ctx.submissions -ne $Submissions) { throw "Unexpected effects during $Case" }
        if ($Expected) {
            if ((Test-Path -LiteralPath "$root\proof.json") -or ($Submissions -and $j.entries[0].outcome -cne 'SubmissionUncertain')) {
                throw "Unjustified success during $Case"
            }
        } else {
            $proof=Read-LtJson "$root\proof.json"
            if ($out.Count -ne 1 -or $out[0].status -cne 'QueuedAwaitingReceipt' -or $ctx.checks -lt 4 -or
                $out[0].proof_sha256 -cne (Get-FileHash -LiteralPath "$root\proof.json").Hash -or
                $proof.notification_count -ne 1 -or $proof.delivery_verified -ne $false -or $proof.accepted -ne $false -or
                $proof.queue_message_id -cne $j.entries[0].submission_evidence.queue_message_id -or
                $proof.attempt_id -cne $j.entries[0].attempt_id) { throw 'Incomplete queue evidence' }
            Assert-WorkerProofRoundTrip $out[0] $ctx.saved $sample.Manifests[0].messaging_readiness
        }
        $calls=Get-LtVersion $ctx
        $rejection=$null
        try { $null=Invoke-PrIsolatedValidation @params } catch { $rejection=$_.Exception.Message }
        if ($rejection -cne 'Invalid or previously used validation directory or pins' -or $calls -cne (Get-LtVersion $ctx) -or
            $baseline -cne (Get-LtVersion @($sample,$base,$ownerFixture))) { throw "Replay or input mutation during $Case" }
    } finally { Remove-SyntheticValidationFiles $root $key }
}

Test-IsolatedTick 'success' '' 1
Test-IsolatedTick 'denied' 'Fresh validation claim not confirmed' 0
Test-IsolatedTick 'lost claim' 'Fresh validation claim not confirmed' 0
Test-IsolatedTick 'conflict' 'Competing attempt or validation alias after claim' 0
Test-IsolatedTick 'timeout' 'Missing or unsuccessful adapter or CLI response' 1
Test-IsolatedTick 'lost reply' 'Missing or unsuccessful adapter or CLI response' 1
'PASS isolated validation, uncertain outcomes, untouched unrelated evidence and replay refusal. No live actions.'
