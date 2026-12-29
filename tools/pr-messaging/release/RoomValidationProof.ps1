# Read-only. Loaded only by Test-ProjectRoomMessagingReadiness.ps1 for the
# isolated worker route. A queue acknowledgment never proves recipient activity.
function Open-PrWorkerProofFile([string]$Path) {
    if ($Path -notmatch '^[A-Z]:\\[^:]*\z' -or [IO.Path]::GetFullPath($Path) -cne $Path) {
        throw 'Expected an absolute local worker evidence path'
    }
    for ($part=$Path; $part; $part=[IO.Path]::GetDirectoryName($part)) {
        if ([IO.File]::GetAttributes($part) -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked worker evidence' }
    }
    [IO.File]::Open($Path,'Open','Read','Read')
}

function Test-PrWorkerProof([string]$Path,[string]$ExpectedHash,$Record,$Proof) {
    $ErrorActionPreference='Stop'
    if ($ExpectedHash -notmatch '^[a-f0-9]{64}\z') { return $false }
    $file=Open-PrWorkerProofFile $Path
    try {
        if ($file.Length -gt 65536 -or (Get-FileHash -InputStream $file).Hash -ine $ExpectedHash) { return $false }
        $file.Position=0
        $reader=[IO.StreamReader]::new($file,[Text.UTF8Encoding]::new($false,$true),$false)
        try { $text=$reader.ReadToEnd() } finally { $reader.Dispose() }
    } finally { $file.Dispose() }
    if (!$text.TrimStart().StartsWith('{')) { return $false }
    $worker=ConvertFrom-ReadinessJson $text
    $attempt=$Record.attempts[0]
    $id=$Record.message_id
    $hash=$Record.payload_hash
    if ($worker -isnot [pscustomobject] -or !(Test-SingleCount $worker.schema_version) -or
        !(Test-SingleCount $worker.notification_count) -or !(Test-ExplicitFalse $worker.accepted) -or
        !(Test-ExplicitFalse $worker.delivery_verified) -or $worker.queue_message_id -isnot [string] -or
        $worker.queue_message_id -cnotmatch $uuidPattern -or
        $Proof.transport_kind -isnot [string] -or $Proof.transport_kind -cne 'deterministic_windows_worker' -or
        $null -ne $Proof.dispatcher_automation_id -or $Proof.dispatcher_worker_task_name -isnot [string] -or
        $Record.source.project_room -cne 'PR Messaging Dispatcher' -or $Record.message_type -cne 'status' -or
        $Record.authorization.authorized_by -cne 'Wes' -or !(Test-SingleCount $Record.max_attempts) -or
        $Record.dispatch_id -cne $id -or $Record.payload.validation_message_id -isnot [string] -or
        $Record.payload.validation_message_id -cne $id -or $Record.result.data.message_id -isnot [string] -or
        $Record.result.data.message_id -cne $id -or $Record.result.data.payload_hash -isnot [string] -or
        $Record.result.data.payload_hash -cne $hash -or $Proof.validation_payload_hash -isnot [string] -or
        $Proof.validation_payload_hash -cne $hash -or $Proof.validation_attempt_id -isnot [string] -or
        $Proof.validation_attempt_id -cne $attempt.attempt_id -or $Proof.validation_attempt_id -cnotmatch '^lt-[a-f0-9]{32}\z') {
        return $false
    }
    if ($jean -and ($target.machine -cne 'WESSTUDIO' -or $target.project_room -cne 'Jean Wright' -or
        $Proof.dispatcher_task_id -cne '01a06337-1b59-7dc2-9586-6660eb7b5da7' -or
        $Record.source.machine -cne 'WES-VIDEOEDITOR' -or $Record.source.task_id -cne '01a05d0c-8031-7d92-9474-ab2330008ddb')) {
        return $false
    }
    $expected=@{
        status='QueuedAwaitingReceipt'; message_id=$id; dispatch_id=$id; payload_hash=$hash
        attempt_id=$attempt.attempt_id; transport_owner=$attempt.transport_owner; transport_generation=$attempt.transport_generation
        destination_task_id=$target.task_id; machine=$target.machine; dispatcher_task_id=$Proof.dispatcher_task_id
    }
    foreach ($key in $expected.Keys) {
        if ($expected[$key] -isnot [string] -or !$expected[$key].Trim() -or
            $worker.$key -isnot [string] -or $worker.$key -cne $expected[$key]) { return $false }
    }
    # Derive all artifact names locally from safe, validated IDs. Never follow
    # paths embedded in the report or use its own digest as a trust anchor.
    $artifacts=@{
        claim_sha256='claim.json'; guard_sha256='guard.json'; journal_sha256='journal.json'
        result_sha256='last-cli-result.json'; marker_sha256="submissions\$id--$($attempt.attempt_id).json"
    }
    $keys=$worker.PSObject.Properties.Name
    foreach ($key in @($expected.Keys)+@($artifacts.Keys)+@('schema_version','notification_count','accepted','delivery_verified','queue_message_id')) {
        if ($key -cnotin $keys) { return $false }
    }
    $root=[IO.Path]::GetDirectoryName($Path)
    foreach ($key in $artifacts.Keys) {
        if ($worker.$key -isnot [string] -or $worker.$key -cnotmatch '^[A-F0-9]{64}\z') { return $false }
        $file=Open-PrWorkerProofFile ([IO.Path]::Combine($root,$artifacts[$key]))
        try {
            if (!$file.Length -or (Get-FileHash -InputStream $file).Hash -cne $worker.$key) { return $false }
        } finally { $file.Dispose() }
    }
    return $true
}
