[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
$testRoot = Join-Path $env:TEMP ("byh-prmsg-claim-" + [guid]::NewGuid().ToString("N"))
$queuePath = Join-Path $testRoot "queue"
$manifestDirectory = Join-Path $testRoot "manifests"
$clientConfigPath = Join-Path $testRoot "client.json"
$healthPath = Join-Path $testRoot "dispatcher-health.json"
$managerPath = Join-Path $PSScriptRoot "Manage-ProjectRoomMessage.ps1"
$helperPath = Join-Path $PSScriptRoot "Claim-ProjectRoomDispatch.ps1"
$destinationRoom = "Test Destination"
$destinationTaskId = "test-destination-task"
$claimArgs = @{
    ManagerPath = $managerPath
    QueuePath = $queuePath
    ManifestDirectory = $manifestDirectory
    ClientConfigPath = $clientConfigPath
    HealthPath = $healthPath
    ActorTaskId = "test-dispatcher-task"
}
$sendArgs = @{
    Action = "Send"
    QueuePath = $queuePath
    SpoolPath = (Join-Path $testRoot "spool")
    MessageType = "request"
    SourceProjectRoom = "Test Source"
    SourceTaskId = "test-source-task"
    DestinationMachine = $env:COMPUTERNAME
    PayloadJson = '{"synthetic_test":true}'
}

function Assert-Equal {
    param($Expected, $Actual, [string]$Message)
    if ($Expected -ne $Actual) {
        throw "$Message Expected '$Expected', received '$Actual'."
    }
}

try {
    New-Item -ItemType Directory -Path $queuePath, $manifestDirectory -Force | Out-Null

    [ordered]@{
        schema_version = 1
        machine = $env:COMPUTERNAME
        queue_path = $queuePath
        spool_path = (Join-Path $testRoot "spool")
        registrations = @(
            [ordered]@{
                project_room = $destinationRoom
                task_id = $destinationTaskId
                registered_at_utc = [DateTime]::UtcNow.ToString("o")
            }
            [ordered]@{
                project_room = "Other Destination"
                task_id = "other-task"
                registered_at_utc = [DateTime]::UtcNow.ToString("o")
            }
        )
    } | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $clientConfigPath -Encoding UTF8

    $manifest = [ordered]@{
        schema_version = 2
        project_room = $destinationRoom
        task_id = $destinationTaskId
        dispatchable = $true
        execution_machine = $env:COMPUTERNAME
        accepted_message_types = @("request")
    }
    $manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $manifestDirectory "test-destination.json") -Encoding UTF8
    $manifest.project_room = "Other Destination"
    $manifest.task_id = "other-task"
    $manifest | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $manifestDirectory "other.json") -Encoding UTF8

    & $managerPath @sendArgs -MessageId "test-older-message" -DispatchId "test-older-message" `
        -DestinationProjectRoom $destinationRoom -DestinationTaskId $destinationTaskId | Out-Null
    Start-Sleep -Milliseconds 20
    & $managerPath @sendArgs -MessageId "test-target-message" -DispatchId "test-target-message" `
        -DestinationProjectRoom $destinationRoom -DestinationTaskId $destinationTaskId | Out-Null

    $claim = & $helperPath @claimArgs -MessageId "test-target-message" | ConvertFrom-Json

    Assert-Equal $true $claim.claimed "Exact-message run must claim a record."
    Assert-Equal "test-target-message" $claim.message_id "Exact-message run claimed the wrong record."
    Assert-Equal "test-target-message" $claim.requested_message_id "Claim output omitted the requested message id."

    $older = & $managerPath -Action Get -QueuePath $queuePath -MessageId "test-older-message" | ConvertFrom-Json
    $target = & $managerPath -Action Get -QueuePath $queuePath -MessageId "test-target-message" | ConvertFrom-Json
    Assert-Equal 0 $older.attempt_count "Older eligible record must remain untouched."
    Assert-Equal 1 $target.attempt_count "Target record must receive exactly one StartAttempt."

    $missing = & $helperPath @claimArgs -MessageId "test-missing-message" | ConvertFrom-Json
    Assert-Equal $false $missing.claimed "Missing exact message must fail closed."
    Assert-Equal $false $missing.target_filter.record_found "Missing exact message must be reported as not found."

    $pending = & $helperPath @claimArgs -MessageId "test-older-message" | ConvertFrom-Json
    Assert-Equal $false $pending.claimed "A targeted claim must respect another pending notification."
    Assert-Equal 1 $pending.skip_counts.destination_outstanding "The pending task must explain the skip."

    & $managerPath -Action MarkAttempt -QueuePath $queuePath -MessageId $claim.message_id `
        -AttemptId $claim.attempt_id -AttemptOutcome DeliveryAmbiguous | Out-Null
    $ambiguous = & $helperPath @claimArgs -MessageId $claim.message_id | ConvertFrom-Json
    Assert-Equal $false $ambiguous.claimed "A targeted claim must not replay an ambiguous attempt."
    Assert-Equal $true $ambiguous.target_filter.record_found "Ambiguous target must remain visible."
    $held = & $helperPath @claimArgs | ConvertFrom-Json
    Assert-Equal $false $held.claimed "Neither message in the held room may be claimed."
    Assert-Equal 2 $held.candidate_count "Both candidates must be accounted for."
    Assert-Equal 1 $held.skip_counts.submission_unresolved "Ambiguous attempt must be reported."
    Assert-Equal 1 $held.skip_counts.destination_outstanding "Sibling must be held separately."

    & $managerPath @sendArgs -MessageId "test-independent" -DispatchId "test-independent" `
        -DestinationProjectRoom "Other Destination" -DestinationTaskId "other-task" | Out-Null
    $independent = & $helperPath @claimArgs | ConvertFrom-Json
    Assert-Equal "test-independent" $independent.message_id "An unrelated destination must remain available."
    & $managerPath -Action MarkAttempt -QueuePath $queuePath -MessageId $independent.message_id `
        -AttemptId $independent.attempt_id -AttemptOutcome NotDelivered | Out-Null

    & $managerPath -Action Accept -QueuePath $queuePath -MessageId $claim.message_id `
        -ActorProjectRoom $destinationRoom -ActorTaskId $destinationTaskId | Out-Null
    $unfiltered = & $helperPath @claimArgs | ConvertFrom-Json
    Assert-Equal $true $unfiltered.claimed "Normal unfiltered run must still claim an eligible record."
    Assert-Equal "test-older-message" $unfiltered.message_id "Acceptance must release the task and preserve oldest-first selection."
    $retry = & $helperPath @claimArgs -MessageId "test-independent" | ConvertFrom-Json
    Assert-Equal 2 $retry.attempt_count "A proven NotDelivered attempt may retry under its original budget."

    # Simulate an incomplete reconciliation in this disposable queue only.
    $fixturePath = Join-Path $queuePath "records\test-independent.json"
    $incomplete = Get-Content -Raw -LiteralPath $fixturePath -Encoding UTF8 | ConvertFrom-Json
    $incomplete.state = "Queued"
    $incomplete.attempts[-1].outcome = "NotDelivered"
    $incomplete | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $fixturePath -Encoding UTF8
    $blocked = & $helperPath @claimArgs -MessageId "test-independent" | ConvertFrom-Json
    Assert-Equal $false $blocked.claimed "NotDelivered without a completion timestamp must not be retried."
    Assert-Equal 1 $blocked.skip_counts.destination_outstanding "Incomplete history must hold the destination."

    [pscustomobject][ordered]@{
        passed = $true
        targeted_message = $claim.message_id
        targeted_attempt_count = $target.attempt_count
        older_attempt_count = $older.attempt_count
        missing_message_claimed = $missing.claimed
        unfiltered_message = $unfiltered.message_id
    } | ConvertTo-Json
}
finally {
    if (Test-Path -LiteralPath $testRoot) {
        $scratch = Get-Item -LiteralPath $testRoot -Force
        if ($scratch.Parent.FullName -ne (Get-Item -LiteralPath $env:TEMP).FullName -or
            $scratch.Name -cnotmatch '^byh-prmsg-claim-[0-9a-f]{32}$' -or
            ($scratch.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Unexpected test directory." }
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}
