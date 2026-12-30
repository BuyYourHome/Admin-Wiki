# Offline only. The entry can fingerprint sources, but no real worker, CLI,
# manager, task or queue is used. All process calls below are intercepted.
$ErrorActionPreference='Stop'
$tools=[IO.Path]::GetFullPath("$PSScriptRoot\..")
. "$tools\low-token\Common.ps1"
. "$tools\release\StudioValidationScope.ps1"
. "$tools\release\RoomValidationWorker.ps1"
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
$draft=& "$tools\release\Preview-StudioValidation.ps1" -IncludeDraft
$permit=[pscustomobject]@{
    scope='SingleUnattendedSynthetic';authorized_by='Wes';machine='WESSTUDIO'
    dispatcher_task_id='01a06337-1b59-7dc2-9586-6660eb7b5da7';build=$info.build
    message_id=$draft.validation_message_id;payload_hash=$draft.validation_payload_hash
    manifest_sha256=$draft.candidate_crlf.ToUpperInvariant()
    starts_utc='2026-01-01T12:00:00Z';expires_utc='2026-01-01T12:05:00Z'
    reference='offline fixture';expected_version=('a'*64);approved=$true;business_action_authorized=$false
}
$now=[datetime]::new(2026,1,1,12,0,0,[DateTimeKind]::Utc)
Assert-StudioValidationPermit $permit $info.build $now
Confirm-StudioRejection { Assert-StudioValidationPermit $permit $info.build ($now.AddTicks(-1)) } 'window'
Confirm-StudioRejection { Assert-StudioValidationPermit $permit $info.build ($now.AddMinutes(5)) } 'window'
foreach ($key in 'build','message_id','manifest_sha256','dispatcher_task_id','expected_version','approved','business_action_authorized') {
    $wrong=$permit.PSObject.Copy()
    $wrong.$key='wrong'
    Confirm-StudioRejection { Assert-StudioValidationPermit $wrong $info.build $now } 'authorization'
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
$null=Submit-StudioValidation $plan $config $draft.proposed_message
Assert-StudioArgument '-LiveConfigPath' 'fixture-private\config.json'
Assert-StudioArgument '-ThreadId' $review.task_id
Assert-StudioArgument '-AttemptId' $plan.AttemptId
Assert-StudioArgument '-MessageId' $plan.MessageId
Assert-StudioArgument '-PayloadHash' $plan.ExpectedHash
Assert-StudioArgument '-ExpectedCliHash' $config.cli_sha256
Assert-StudioArgument '-TimeoutSeconds' '10'
if ($script:calls -ne 5 -or $script:timeout -ne 20) { throw 'Unexpected calls or timeout' }
"PASS source-only default, permit, $($set.Files.Count) manifests, full list, claim and isolated adapter arguments. Build $($info.build)"
