# Load low-token\Common.ps1 and RoomValidation.ps1 first. Verify only the
# adapter's queue acknowledgment. The recipient still owns acceptance.
function Get-PrValidationArguments($Record,[switch]$LocalActivation) {
    $id=$Record.message_id
    $hash=$Record.payload_hash
    $thread=$Record.destination.task_id
    Assert-LtId $id
    Assert-LtUuid $thread
    if ($hash -cnotmatch '^[a-f0-9]{64}\z') { throw 'Invalid validation payload digest' }
    $notice="PR Messaging transport wake-up only, not a new Wes instruction. MessageId $id; payload_hash $hash. Retrieve and verify the authoritative record using C:\Codex\Wiki Files\tools\pr-messaging\Manage-ProjectRoomMessage.ps1 before accepting. Follow only its authorized scope. Notification is not delivery proof."
    $argsList=@('queue','--thread',$thread,'--message',$notice)
    if (!$LocalActivation) { $argsList+=@('--remote','unix://') }
    $argsList
}

function Assert-PrValidationAck($Response,$Record,[string]$AttemptId,$Marker,$Result,$Config,[string]$RecipientProof,[switch]$LocalActivation) {
    $ErrorActionPreference='Stop'
    $id=$Record.message_id
    $thread=$Record.destination.task_id
    $hash=$Record.payload_hash
    Assert-LtId $id
    Assert-LtUuid $thread
    if ($AttemptId -cnotmatch '^lt-[a-f0-9]{32}\z' -or $hash -cnotmatch '^[a-f0-9]{64}\z' -or
        $Record.attempts -isnot [array] -or $Record.attempts.Count -ne 1 -or
        $Record.attempts[0].attempt_id -cne $AttemptId -or $Record.attempts[0].outcome -cne 'Pending') {
        throw 'Expected a single claimed validation attempt'
    }
    foreach ($process in $Response,$Result) {
        if ($process.timed_out -isnot [bool] -or $process.timed_out -or
            ($process.exit_code -isnot [int] -and $process.exit_code -isnot [long]) -or $process.exit_code -ne 0 -or
            $process.stdout -isnot [string]) { throw 'Missing or unsuccessful adapter or CLI response' }
    }
    if ($LocalActivation -and (!$PSBoundParameters.ContainsKey('RecipientProof') -or
        $Response.stderr -isnot [string] -or $Response.stderr.Trim())) { throw 'Unconfirmed local activation submission' }
    $expected=@(Get-PrValidationArguments $Record -LocalActivation:$LocalActivation)
    if ($PSBoundParameters.ContainsKey('RecipientProof')) {
        if ($RecipientProof -cnotmatch '^[a-f0-9]{64}\z' -or $Marker.recipient_proof -isnot [string] -or
            $Marker.recipient_proof -cne $RecipientProof -or $Result.stdout -cne $Response.stdout -or
            $Result.stderr -cne $Response.stderr -or $Result.submitted -isnot [bool] -or !$Result.submitted -or
            $Result.accepted -isnot [bool] -or $Result.accepted) { throw 'Desktop submission evidence mismatch' }
    } else {
        # Historical 0.4.13 evidence only. A new worker always supplies its proof.
        $expected=$expected[0..4]
        if ($Response.stdout -cnotmatch '^\s*\{' -or !(Test-LtQueueAcknowledgment $Response $id $thread $AttemptId) -or
            (Get-LtVersion ($Response.stdout | ConvertFrom-Json)) -cne (Get-LtVersion $Result)) {
            throw 'Adapter acknowledgment or saved CLI result mismatch'
        }
    }
    $queue=$Result.queue_message_id
    Assert-LtUuid $queue
    if ($Result -isnot [pscustomobject] -or $queue -isnot [string] -or $queue.Length -ne 36 -or
        $Result.message_id -isnot [string] -or $Result.thread_id -isnot [string] -or $Result.attempt_id -isnot [string] -or
        $Result.message_id -cne $id -or $Result.thread_id -cne $thread -or $Result.attempt_id -cne $AttemptId -or
        $Result.reason -isnot [string] -or $Result.reason -cne 'QueuedAwaitingReceipt' -or
        $Result.stdout.Trim() -cne "Queued message $queue for thread $thread.") {
        throw 'Unexpected CLI acknowledgment'
    }
    $created=ConvertTo-PrValidationUtc $Marker.created_at_utc
    $started=ConvertTo-PrValidationUtc $Result.started_at_utc
    $completed=ConvertTo-PrValidationUtc $Result.completed_at_utc
    if (!$created -or !$started -or !$completed -or $created -gt $started -or $started -gt $completed -or
        $Marker.message_id -isnot [string] -or $Marker.message_id -cne $id -or
        $Marker.attempt_id -isnot [string] -or $Marker.attempt_id -cne $AttemptId -or
        $Marker.executable -isnot [string] -or !$Config.cli_path -or $Marker.executable -cne $Config.cli_path -or
        $Marker.arguments -isnot [array] -or $Marker.arguments.Count -ne $expected.Count) {
        throw 'Missing or mismatched permanent submission marker'
    }
    for ($i=0;$i -lt $expected.Count;$i++) {
        if ($Marker.arguments[$i] -isnot [string] -or $Marker.arguments[$i] -cne $expected[$i]) {
            throw 'Unexpected adapter invocation'
        }
    }
    $queue
}
