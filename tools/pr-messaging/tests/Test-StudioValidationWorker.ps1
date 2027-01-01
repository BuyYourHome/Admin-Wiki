# Offline only. The entry can fingerprint sources, but no real worker, CLI,
# manager, task or queue is used. All process calls below are intercepted.
$ErrorActionPreference='Stop'
$tools=[IO.Path]::GetFullPath("$PSScriptRoot\..")
. "$tools\low-token\Common.ps1"
. "$tools\release\StudioValidationScope.ps1"
. "$tools\release\RoomValidationAck.ps1"
. "$tools\release\DesktopHost.ps1"
. "$tools\release\DesktopProject.ps1"
. "$tools\release\DesktopBinding.ps1"
. "$tools\release\RoomValidationActivation.ps1"
. "$tools\release\RoomValidationWorker.ps1"
. "$tools\release\RoomValidationCli.ps1"
. "$tools\release\Invoke-StudioValidationWorker.ps1"
function Confirm-StudioRejection([scriptblock]$Check,[string]$Pattern) {
    try { $null=& $Check } catch {
        if ($_.Exception.Message -notmatch $Pattern) { throw }
        return
    }
    throw "Expected refusal for $Pattern"
}
$info=& "$tools\release\Invoke-StudioValidationWorker.ps1" | ConvertFrom-Json
if ($info.scope -cne 'SourceOnly' -or $info.approved -ne $false -or $info.queue_access -ne $false -or
    $info.build -cnotmatch '^[0-9A-F]{64}\z') { throw 'Unsafe default operation' }
Confirm-StudioRejection { & "$tools\release\Invoke-StudioValidationWorker.ps1" -InspectCli -Execute } 'cannot be combined'
Confirm-StudioRejection { & "$tools\release\Invoke-StudioValidationWorker.ps1" -InspectCli -ExpectedAuthorization 'unexpected' } 'cannot be combined'
Confirm-StudioRejection { & "$tools\release\Invoke-StudioValidationWorker.ps1" -InspectCli -ExpectedBuild 'wrong' } 'reviewed build'
$draft=& "$tools\release\Preview-StudioValidation.ps1" -IncludeDraft
$permit=[pscustomobject]@{
    scope='SingleUnattendedSynthetic';authorized_by='Wes';machine='WESSTUDIO'
    dispatcher_task_id='01a06337-1b59-7dc2-9586-6660eb7b5da7';build=$info.build
    project_id='local-179b46f1e14235c8cabe83ed20bc4ece';desktop_transport='ObservedDefaultSocket'
    message_id=$draft.validation_message_id;payload_hash=$draft.validation_payload_hash
    manifest_sha256=$draft.candidate_crlf.ToUpperInvariant()
    cli_package='OpenAI.Codex_1.2.3.4_x64__2p2nqsd0c76g0';cli_sha256=('E'*64);cli_signer=('A'*40);cli_bytes=4096
    starts_utc='2026-01-01T12:00:00Z';expires_utc='2026-01-01T12:05:00Z'
    reference='offline fixture';expected_version=('a'*64);approved=$true;business_action_authorized=$false
}
$now=[datetime]::new(2026,1,1,12,0,0,[DateTimeKind]::Utc)
Assert-StudioValidationPermit $permit $info.build $now
$studio=Get-PrStudioValidationPin
$activation=& "$tools\release\Preview-StudioValidation.ps1" -ActivationDraft -IncludeDraft
$message=$activation.proposed_message
$candidate=$activation.proposed_manifest_lf | ConvertFrom-Json
$ready=$candidate.messaging_readiness
if ($activation.scope -cne 'OfflineDraft' -or $activation.approved -ne $false -or $activation.reserved -ne $false -or
    $activation.validation_message_id -ceq $draft.validation_message_id -or
    $message.message_id -cne $activation.validation_message_id -or $message.dispatch_id -cne $message.message_id -or
    $message.payload.validation_message_id -cne $message.message_id -or !$message.payload.synthetic_test -or
    $message.max_attempts -ne 1 -or $message.authorization.business_action_authorized -or
    (Get-LtPayloadHash $message) -cne $activation.validation_payload_hash -or
    $candidate.dispatchable -ne $false -or $candidate.task_id -cne $studio.task_id -or $ready.status -cne 'validation_ready' -or
    $ready.validation_message_id -cne $message.message_id -or $ready.validation_payload_hash -cne $activation.validation_payload_hash -or
    (Get-LtSha256 $activation.proposed_manifest_lf) -cne $activation.candidate_lf -or
    (Get-LtSha256 ($activation.proposed_manifest_lf.Replace("`n","`r`n"))) -cne $activation.candidate_crlf) {
    throw 'Activation draft and review manifest disagree'
}
$localPermit=$permit.PSObject.Copy()
$localPermit.scope='SingleSyntheticWithActivation'
$localPermit.desktop_transport='LockedLocalQueue'
$localPermit.message_id=$activation.validation_message_id
$localPermit.payload_hash=$activation.validation_payload_hash
$localPermit.manifest_sha256=$activation.candidate_crlf.ToUpperInvariant()
$localPermit | Add-Member activation_task_id $studio.task_id
$localPermit | Add-Member activation_policy 'OnceAfterAcknowledgment'
Assert-StudioValidationPermit $localPermit $info.build $now
foreach ($field in 'scope','desktop_transport','message_id','payload_hash','manifest_sha256') {
    $mixed=$localPermit.PSObject.Copy()
    $mixed.$field=$permit.$field
    Confirm-StudioRejection { Assert-StudioValidationPermit $mixed $info.build $now } 'authorization'
    $mixed=$permit.PSObject.Copy()
    $mixed.$field=$localPermit.$field
    Confirm-StudioRejection { Assert-StudioValidationPermit $mixed $info.build $now } 'authorization'
}
foreach ($field in 'activation_task_id','activation_policy') {
    $mixed=$localPermit.PSObject.Copy()
    $mixed.$field=if ($field -ceq 'activation_task_id') { $localPermit.dispatcher_task_id } else { 'BeforeSubmission' }
    Confirm-StudioRejection { Assert-StudioValidationPermit $mixed $info.build $now } 'authorization'
    $mixed.PSObject.Properties.Remove($field)
    Confirm-StudioRejection { Assert-StudioValidationPermit $mixed $info.build $now } 'authorization'
    $mixed=$permit.PSObject.Copy()
    $mixed | Add-Member $field $localPermit.$field
    Confirm-StudioRejection { Assert-StudioValidationPermit $mixed $info.build $now } 'authorization'
}
if (!(Test-PrDesktopProjectPin $studio) -or $studio.project_id -cne $permit.project_id -or
    $studio.task_id -cne '019e8e54-f8c3-7233-88dd-e1dffd79c9a6' -or $studio.machine -cne 'WESSTUDIO' -or
    $studio.project_room -cne 'Jean Wright' -or $studio.workspace -cne 'C:\Codex\Wiki Files') { throw 'Wrong Studio project' }
foreach ($field in 'machine','task_id','project_room','workspace','project_id') {
    $other=$studio.PSObject.Copy()
    $other.$field+='x'
    if (Test-PrDesktopProjectPin $other) { throw "Changed pin accepted for $field" }
}
foreach ($badProject in '11111111-2222-4333-8444-555555555555','local-179b46f1e14235c8cabe83ed20bc4ecf',
        $permit.project_id.ToUpperInvariant(),($permit.project_id+[char]10),$permit.project_id.Substring(6),@($permit.project_id)) {
    $wrong=$permit.PSObject.Copy()
    $wrong.project_id=$badProject
    Confirm-StudioRejection { Assert-StudioValidationPermit $wrong $info.build $now } 'authorization'
    if (Test-PrDesktopProjectId $badProject $studio.task_id) { throw 'Wrong local identifier accepted' }
}
function Get-PrDesktopHost { throw 'Must reject activation before host access' }
Confirm-StudioRejection { Connect-PrVerifiedDesktop @{expected_machine='WESSTUDIO'} $studio $null -AllowActivation } 'DesktopPinMismatch'
Confirm-StudioRejection { Assert-StudioValidationPermit $permit $info.build ($now.AddTicks(-1)) } 'window'
Confirm-StudioRejection { Assert-StudioValidationPermit $permit $info.build ($now.AddMinutes(5)) } 'window'
foreach ($key in 'build','message_id','manifest_sha256','dispatcher_task_id','expected_version','approved','business_action_authorized',
        'cli_package','cli_sha256','cli_signer','cli_bytes','project_id','desktop_transport') {
    $wrong=$permit.PSObject.Copy()
    $wrong.$key='wrong'
    Confirm-StudioRejection { Assert-StudioValidationPermit $wrong $info.build $now } 'authorization'
}
$legacy=$permit.PSObject.Copy()
$legacy.PSObject.Properties.Remove('project_id')
Confirm-StudioRejection { Assert-StudioValidationPermit $legacy $info.build $now } 'authorization'
$legacy=$permit.PSObject.Copy()
$legacy.project_id=[guid]::Empty.ToString()
Confirm-StudioRejection { Assert-StudioValidationPermit $legacy $info.build $now } 'authorization'
$legacy=$permit.PSObject.Copy()
foreach ($key in 'cli_package','cli_sha256','cli_signer','cli_bytes') { $legacy.PSObject.Properties.Remove($key) }
Confirm-StudioRejection { Assert-StudioValidationPermit $legacy $info.build $now } 'authorization'
$extra=$permit.PSObject.Copy()
$extra | Add-Member -NotePropertyName cli_path -NotePropertyValue 'C:\untrusted.exe'
Confirm-StudioRejection { Assert-StudioValidationPermit $extra $info.build $now } 'authorization'
foreach ($size in '4096',4096.0,0,-1,$true) {
    $wrong=$permit.PSObject.Copy()
    $wrong.cli_bytes=$size
    Confirm-StudioRejection { Assert-StudioValidationPermit $wrong $info.build $now } 'authorization'
}
$observed=[pscustomobject]@{
    cli_package=$permit.cli_package;cli_sha256=$permit.cli_sha256;cli_signer=$permit.cli_signer;cli_bytes=[long]4096
    path='C:\Program Files\WindowsApps\OpenAI.Codex_1.2.3.4_x64__2p2nqsd0c76g0\app\resources\codex.exe'
}
Assert-PrValidationCliMatch $permit $observed
$changes=@{cli_package='OpenAI.Codex_1.2.3.5_x64__2p2nqsd0c76g0';cli_sha256=('F'*64);cli_signer=('B'*40)
    cli_bytes=4097;path='C:\fixture\codex.exe'}
foreach ($key in $changes.Keys) {
    $wrong=$observed.PSObject.Copy()
    $wrong.$key=$changes[$key]
    Confirm-StudioRejection { Assert-PrValidationCliMatch $permit $wrong } 'mismatch'
}

$dir=[IO.Path]::GetFullPath("$tools\..\..\config\pr-messaging-manifests")
$original=(Get-FileHash -LiteralPath "$dir\jean-wright.json").Hash
$file=[IO.Path]::Combine([IO.Path]::GetTempPath(),'ws-'+[guid]::NewGuid().ToString('N')+'.json')
$bytes=[Text.Encoding]::UTF8.GetBytes($draft.proposed_manifest_lf.Replace([string][char]10,[Environment]::NewLine))
Write-PrValidationFile $file $bytes
try {
    $set=Get-PrValidationManifestSet $dir 'jean-wright.json' $file $original $permit.manifest_sha256
    $manifest=$set.Files['jean-wright.json']
    $review=[Text.Encoding]::UTF8.GetString($manifest) | ConvertFrom-Json
    if ($manifest.Length -ne 1621 -or $review.dispatchable -ne $false -or
        $review.messaging_readiness.status -cne 'validation_ready' -or
        $set.Files.Count -ne [IO.Directory]::GetFiles($dir,'*.json').Length -or
        (Get-FileHash -LiteralPath "$dir\jean-wright.json").Hash -cne $original) { throw 'Wrong private inventory' }
    Confirm-StudioRejection { Get-PrValidationManifestSet $dir 'jean-wright.json' $file $original ('0'*64) } 'Review copy'
    Confirm-StudioRejection { Get-PrValidationManifestSet $dir 'jean-wright.json' $file $original $localPermit.manifest_sha256 } 'Review copy'
} finally {
    if ((Get-FileHash -LiteralPath $file).Hash -ceq $permit.manifest_sha256) { [IO.File]::Delete($file) }
}

$config=[pscustomobject]@{
    powershell_path='fixture-host';adapter_path='C:\fixture\Invoke-CodexQueueAdapter.ps1'
    manager_path='fixture-manager';manager_sha256=('B'*64);queue_path='C:\fixture'
    owner='low-token-wesstudio';generation='0.4.0';dispatcher_task_id=$permit.dispatcher_task_id
    client_path='fixture-client';manifest_directory='fixture-private-manifests'
    state_directory='fixture-private';cli_path='fixture-cli';cli_sha256=('C'*64)
}
$plan=[pscustomobject]@{
    MessageId=$permit.message_id;AttemptId=('lt-'+('e'*32));ExpectedHash=$permit.payload_hash
    ExpectedVersion=$permit.expected_version;ExpectedConfigHash=('d'*64)
}
$script:calls=0
function Get-StudioRecordNames { @{($permit.message_id+'.json')=$true;'test-other.json'=$true} }
function Invoke-LtProcess($Executable,$Arguments,$TimeoutSeconds) {
    if ($Executable -cne 'fixture-host') { throw 'Unexpected host' }
    $script:calls++
    $script:argv=$Arguments
    $script:timeout=$TimeoutSeconds
    [pscustomobject]@{stdout=$script:reply;timed_out=$false;exit_code=0}
}
function Assert-StudioArgument([string]$Name,[string]$Value) {
    $index=[array]::IndexOf($script:argv,$Name)
    if ($index -lt 0 -or $script:argv[$index+1] -cne $Value -or @($script:argv -ceq $Name).Count -ne 1) {
        throw "Wrong argument $Name"
    }
}
$one='{"message_id":"'+$plan.MessageId+'"}'
$script:reply='['+$one+',{"message_id":"test-other"}]'
$rows=@(Read-StudioValidationRecords $config)
if ($rows.Count -ne 2 -or $script:timeout -ne 60 -or '-MessageId' -in $script:argv) { throw 'Filtered listing' }
Assert-StudioArgument '-Action' 'List'
$script:reply='['+$one+']'
Confirm-StudioRejection { Read-StudioValidationRecords $config } 'Incomplete central inventory'
$script:reply='['+$one+','+$one+']'
Confirm-StudioRejection { Read-StudioValidationRecords $config } 'Duplicate'
$script:reply='{"claimed":true}'
$claim=Read-StudioValidationRecords $config $plan
if (!$claim.claimed -or $script:timeout -ne 120) { throw 'Claim response' }
Assert-StudioArgument '-Action' 'ConditionalClaim'
Assert-StudioArgument '-Mode' 'Live'
Assert-StudioArgument '-ManifestDirectory' $config.manifest_directory
Assert-StudioArgument '-ExpectedConfigHash' $plan.ExpectedConfigHash
Assert-StudioArgument '-ExpectedVersion' $plan.ExpectedVersion
Assert-StudioArgument '-ExpectedHash' $plan.ExpectedHash
Assert-StudioArgument '-ActorTaskId' $config.dispatcher_task_id
Assert-StudioArgument '-TransportOwner' $config.owner
Assert-StudioArgument '-AttemptId' $plan.AttemptId
Assert-StudioArgument '-MessageId' $plan.MessageId
$private=Copy-PrValidationCliConfig $config $permit $observed
if ($config.cli_path -cne 'fixture-cli' -or $config.cli_sha256 -cne ('C'*64) -or
    $private.cli_path -cne $observed.path -or $private.cli_sha256 -cne $permit.cli_sha256) { throw 'Private CLI binding leaked' }
$context=[pscustomobject]@{Permit=$permit.PSObject.Copy();Build=$info.build;Cli=$observed}
$context.Permit.starts_utc=[datetime]::UtcNow.AddMinutes(-1).ToString('o')
$context.Permit.expires_utc=[datetime]::UtcNow.AddMinutes(1).ToString('o')
$script:registeredPath=$observed.path
function Get-PrValidationCliRegistration { [pscustomobject]@{Path=$script:registeredPath} }
Assert-StudioValidationLaunch $context $private
Confirm-StudioRejection { Connect-StudioValidationDesktop $context $private } 'InsufficientBudget'
Confirm-StudioRejection { Assert-StudioValidationLaunch $context $config } 'binding changed'
$script:registeredPath='C:\fixture\changed.exe'
Confirm-StudioRejection { Assert-StudioValidationLaunch $context $private } 'binding changed'
$script:registeredPath=$observed.path
$context.Permit.expires_utc=[datetime]::UtcNow.AddSeconds(-1).ToString('o')
Confirm-StudioRejection { Assert-StudioValidationLaunch $context $private } 'window'
if ($script:calls -ne 4) { throw 'Unexpected manager calls' }

# No CLI, socket or live state. Exercise the final boundary, including the
# default endpoint, command order and an exclusive single-use test marker.
$context.Permit.expires_utc=[datetime]::UtcNow.AddMinutes(10).ToString('o')
$context | Add-Member TaskId $review.task_id
$context | Add-Member Directory $private.state_directory
$plan | Add-Member RecipientProof ('c'*64)
$row=$draft.proposed_message.PSObject.Copy()
$row | Add-Member state 'Delivery Attempted'
$row | Add-Member payload_hash $permit.payload_hash
$row | Add-Member attempts @([pscustomobject]@{attempt_id=$plan.AttemptId;outcome='Pending'})
$private | Add-Member destinations @($row.destination)
$fixturePin=$row.destination.PSObject.Copy()
$fixturePin | Add-Member project_id $permit.project_id
$fixturePin | Add-Member workspace 'C:\Codex\Wiki Files'
$fixtureDesktop=@{session_id=('e'*64);binding=@{target=$fixturePin;allow_open=$false;opened=$false;closed=$false
    endpoint=@{session_id=('e'*64)}}}
$fixtureArgs=@(Get-PrValidationArguments $row)
$script:fixtureChecks=0
$script:fixtureMarkers=0
function Assert-PrDesktopConnection($Binding) {
    if ($Binding.endpoint.session_id -cne ('e'*64)) { throw 'Unexpected server' }
    $script:fixtureChecks++
}
function New-PrValidationMarker($Plan,$Config,$Record,$Arguments) {
    if ($script:fixtureMarkers) { throw 'Duplicate marker' }
    if (!$script:fixtureChecks -or $Plan.RecipientProof -cne ('c'*64) -or
        $Record.message_id -cne $Plan.MessageId -or $Config.cli_path -cne $observed.path) { throw 'Wrong marker' }
    $script:fixtureMarkers++
}
function Invoke-LtProcess($Executable,$Arguments,$TimeoutSeconds) {
    if ($Executable -cne $observed.path -or $TimeoutSeconds -ne 10 -or $script:fixtureMarkers -ne 1 -or
        $Arguments.Count -ne 7 -or $Arguments[0] -cne 'queue' -or $Arguments[1] -cne '--thread' -or
        $Arguments[2] -cne $review.task_id -or $Arguments[3] -cne '--message' -or
        $Arguments[5] -cne '--remote' -or $Arguments[6] -cne 'unix://') { throw 'Unexpected endpoint or command' }
    $script:calls++
    [pscustomobject]@{timed_out=$true;exit_code=$null;stdout='';stderr='Fixture'}
}
$send={ Submit-StudioValidation $context $plan $private $row $fixtureDesktop $fixtureArgs }
$row.state='Completed'
Confirm-StudioRejection $send 'Unverified'
$row.state='Delivery Attempted'
$fixtureDesktop.binding.endpoint.session_id='changed'
Confirm-StudioRejection $send 'Unverified'
$fixtureDesktop.binding.endpoint.session_id=$fixtureDesktop.session_id
$fixtureArgs[6]='wrong'
Confirm-StudioRejection $send 'Unverified'
$fixtureArgs[6]='unix://'
$fixtureDesktop.binding.allow_open=$true
Confirm-StudioRejection $send 'Unverified'
$fixtureDesktop.binding.allow_open=$false
if ($script:fixtureMarkers -or $script:fixtureChecks -or $script:calls -ne 4) { throw 'Unsafe boundary' }
$sent=& $send
Confirm-StudioRejection $send 'Duplicate marker'
if ($script:calls -ne 5 -or !$sent.timed_out -or !(ConvertTo-PrValidationUtc $sent.started_at_utc)) { throw 'Unexpected submission' }
# Separate opt-in submission. Keep the historical permit, row and marker intact.
$localContext=$context.PSObject.Copy()
$localContext.Permit=$localPermit.PSObject.Copy()
$localContext.Permit.starts_utc=$context.Permit.starts_utc
$localContext.Permit.expires_utc=$context.Permit.expires_utc
$localRow=$message.PSObject.Copy()
$localRow | Add-Member state 'Delivery Attempted'
$localRow | Add-Member payload_hash $localPermit.payload_hash
$localRow | Add-Member attempts @([pscustomobject]@{attempt_id=('lt-'+('f'*32));outcome='Pending'})
$localPlan=[pscustomobject]@{
    MessageId=$localPermit.message_id;AttemptId=$localRow.attempts[0].attempt_id;ExpectedHash=$localPermit.payload_hash
    DispatcherTaskId=$localPermit.dispatcher_task_id;ExpectedConfigHash=('a'*64);OwnerVersion=('b'*64);RecipientProof=('f'*64)
}
$localConfig=$private.PSObject.Copy()
$localConfig | Add-Member expected_machine 'WESSTUDIO'
$channel=@{target=$studio.PSObject.Copy();context=$localContext;verify_host={ throw 'Unexpected host access' }}
$localArgs=@(Get-PrValidationArguments $localRow -LocalActivation)
$submitLocal={ Submit-StudioValidation $localContext $localPlan $localConfig $localRow $channel $localArgs }
$channel.target.machine='WES-VIDEOEDITOR'
Confirm-StudioRejection $submitLocal 'ActivationBindingMismatch'
$channel.target.machine='WESSTUDIO'
$channel.binding=$fixtureDesktop.binding
Confirm-StudioRejection $submitLocal 'ActivationBindingMismatch'
$channel.Remove('binding')
$channel.context=$context
Confirm-StudioRejection $submitLocal 'Unverified local validation submission'
$channel.context=$localContext

# The real host proof is machine-local. Simulate just its return value here
# so these command and marker checks also run away from WESSTUDIO.
$script:localChecks=0
$script:localMarkers=0
$script:localProof='a'*64
$script:latestOwner=[pscustomobject]@{owner='fixture'}
$localPlan.OwnerVersion=Get-LtVersion $script:latestOwner
$script:latestRow=$localRow.PSObject.Copy()
$script:sessionLocked=$true
function Read-StudioValidationOwner($Config) { $script:latestOwner }
function Read-StudioValidationClaim($Plan,$Config) { $script:latestRow }
function Assert-PrActivationSession { if (!$script:sessionLocked) { throw 'ActivationSessionNotLocked' } }
function Get-PrValidationLocalProof($Permit,$Channel,$Config,$Record,$Plan) {
    if (![object]::ReferenceEquals($Permit,$localContext.Permit) -or $Channel.target.task_id -cne $studio.task_id -or
        $Config.expected_machine -cne $studio.machine -or $Record.message_id -cne $localPermit.message_id -or
        $Plan.AttemptId -cne $localRow.attempts[0].attempt_id) { throw 'Wrong proof inputs' }
    $script:localChecks++
    $script:localProof
}
function New-PrValidationMarker($Plan,$Config,$Record,$Arguments) {
    if ($script:localMarkers) { throw 'Duplicate local marker' }
    if (!$script:localChecks -or $Plan.RecipientProof -cne $script:localProof -or
        $Record.message_id -cne $localPermit.message_id -or $Config.cli_path -cne $observed.path -or
        (Get-LtVersion $Arguments) -cne (Get-LtVersion $localArgs)) { throw 'Wrong local marker' }
    $script:localMarkers++
}
function Invoke-LtProcess($Executable,$Arguments,$TimeoutSeconds) {
    if ($Executable -cne $observed.path -or $TimeoutSeconds -ne 10 -or $script:localMarkers -ne 1 -or
        $Arguments.Count -ne 5 -or $Arguments[0] -cne 'queue' -or $Arguments[1] -cne '--thread' -or
        $Arguments[2] -cne $studio.task_id -or $Arguments[3] -cne '--message' -or
        !$Arguments[4].Contains("MessageId $($localPermit.message_id); payload_hash $($localPermit.payload_hash).")) {
        throw 'Unexpected local queue invocation'
    }
    $script:calls++
    [pscustomobject]@{timed_out=$false;exit_code=0;stdout='fixture';stderr=''}
}
Confirm-StudioRejection $submitLocal 'Unverified local validation submission'
$script:localProof=$localPlan.RecipientProof
$localArgs=@(Get-PrValidationArguments $localRow)
Confirm-StudioRejection $submitLocal 'Unverified validation submission'
foreach ($index in 2,4) {
    $localArgs=@(Get-PrValidationArguments $localRow -LocalActivation)
    $localArgs[$index]=if ($index -eq 2) { $localPermit.dispatcher_task_id } else { $fixtureArgs[4] }
    Confirm-StudioRejection $submitLocal 'Unverified validation submission'
}
if ($script:localChecks -ne 1 -or $script:localMarkers -or $script:calls -ne 5) { throw 'Unsafe local submission' }
$localArgs=@(Get-PrValidationArguments $localRow -LocalActivation)
$script:latestOwner.owner='changed'
Confirm-StudioRejection $submitLocal 'SubmissionOwnerChanged'
$script:latestOwner.owner='fixture'
$script:latestRow.state='Accepted'
Confirm-StudioRejection $submitLocal 'SubmissionClaimChanged'
$script:latestRow.state='Delivery Attempted'
$script:sessionLocked=$false
Confirm-StudioRejection $submitLocal 'ActivationSessionNotLocked'
$script:sessionLocked=$true
if ($script:localMarkers -or $script:calls -ne 5) { throw 'Unexpected submission after a change in readiness' }
$localSent=& $submitLocal
Confirm-StudioRejection $submitLocal 'Duplicate local marker'
if ($script:localMarkers -ne 1 -or $script:calls -ne 6 -or $localSent.timed_out -or
    !(ConvertTo-PrValidationUtc $localSent.started_at_utc)) { throw 'Unexpected local submission' }
"PASS source-only default, separate permits, $($set.Files.Count) manifests, full list, claim and both isolated queue commands. Build $($info.build)"
