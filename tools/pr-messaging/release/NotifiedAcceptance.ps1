# Owner-only extension for the guarded development manager. The current
# production manager never imports this file. No implicit acceptance.
function Read-PrNotificationOwner {
    $path = Get-LtTransportOwnerPath $QueuePath 'OFFICEASSIST'
    $owner = Read-LtJson $path
    if ($owner.machine -cne 'OFFICEASSIST' -or $owner.owner -cne 'low-token-officeassist' -or
        $owner.task_id -cne '01a09d84-a309-7591-a790-e770fcb53dee' -or $owner.mode -cne 'Live' -or
        $owner.sid -cne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value -or
        $owner.generation -cne '0.4.0') { throw 'Unexpected notification transport owner' }
    Get-LtVersion $owner
}

function Assert-PrNotificationRoute($Record) {
    Assert-PrPickupOwner $ActorProjectRoom $ActorTaskId $env:COMPUTERNAME
    if (!$Record -or $Record.message_id -cne $MessageId -or $Record.payload_hash -cne $ExpectedHash -or
        $Record.dispatch_id -cne $DispatchId -or $Record.destination.task_id -cne $ActorTaskId -or
        $Record.destination.project_room -cne $ActorProjectRoom -or $Record.destination.machine -cne 'OFFICEASSIST') {
        throw 'Notification route changed'
    }
}

function Get-PrReviewedNotification($Rows,$Local) {
    $inputs = $Local.Inputs
    $excluded = @($BlockingMessageId) + @($Local.UnresolvedMessageIds | Where-Object { $_ -ine $MessageId })
    Get-PrNotifiedPickupReview -Records $Rows -Excluded $excluded @inputs
}

function Get-PrNotificationPlan($Rows,$Local,$Transport) {
    $matches = @($Rows | Where-Object message_id -CEQ $MessageId)
    if ($matches.Count -ne 1) { throw 'Missing or duplicate notification' }
    Assert-PrNotificationRoute $matches[0]
    $plan = Get-PrReviewedNotification $Rows $Local
    if ($plan.status -ceq 'SubmissionConfirmed') {
        $plan | Add-Member evidence (Get-LtVersion @($Transport,$Local.Digest,@($BlockingMessageId)))
    }
    $plan
}

function Confirm-PrNotifiedPickup($Local,$Plan,$Inventory,$Transport) {
    # Run only under both locks, local first then central. The local worker
    # retains its journal until its next recovery pass sees the receipt.
    Assert-PrNotificationHost
    if ($Action -cne 'AcceptNotifiedPickup' -or !$Local.Lock -or !$EvidenceReviewed -or $Plan.status -cne 'SubmissionConfirmed' -or
        $Plan.message_id -cne $MessageId -or $Plan.attempt_id -cne $AttemptId -or
        $Plan.payload_hash -cne $ExpectedHash -or $Plan.dispatch_id -cne $DispatchId -or
        $Plan.evidence -cne $ExpectedConfigHash -or $Plan.record_version -cne $ExpectedVersion -or
        [string]$Plan.parent_version -cne [string]$ExpectedRecordVersion) { throw 'Stale or unreviewed notification' }

    $path = Get-RecordPath $QueuePath $MessageId
    $record = Read-Record $path
    Assert-PrNotificationRoute $record
    if (!$Transport -or (Read-PrNotificationOwner) -cne $Transport) { throw 'Notification owner changed' }
    Assert-PrNotifiedEvidenceCurrent $Local
    if ($record.receipt) {
        # Another turn may have finished while this one waited for the lock.
        $inputs = $Local.Inputs
        $late = Get-PrNotifiedPickupReview -Records @($record) @inputs
        if ($late.status -cne 'AlreadyReceived') { throw 'Unexpected receipt' }
        return $late
    }
    if ((Get-LtVersion $record) -cne $ExpectedVersion -or $record.attempt_count -ne 1) {
        throw 'Notification record changed'
    }
    # A busy queue can receive independent work between review and the lock.
    # Re-evaluate once against that inventory. Never switch to another item.
    $current = Read-PrPickupInventory
    if (!(Test-PrSameInventory $Inventory $current)) {
        $rows = @(Get-PrPickupRefresh $Inventory $current $record)
        $fresh = Get-PrReviewedNotification $rows $Local
        if ($fresh.status -cne 'SubmissionConfirmed' -or $fresh.record_version -cne $ExpectedVersion -or
            [string]$fresh.parent_version -cne [string]$Plan.parent_version) { throw 'Notification review changed' }
        Assert-PrPickupInventory $current
    }
    Assert-PrCurrentAttempt $Local.Inputs.Config $record $record $AttemptId
    if ($record.parent_message_id) {
        $parent = Read-Record (Get-RecordPath $QueuePath $record.parent_message_id)
        if ((Get-LtVersion $parent) -cne $Plan.parent_version) { throw 'Notification parent changed' }
    }

    # In-memory until both transitions and their serialization are verified.
    $attempt = $record.attempts[0]
    $attempt.completed_at_utc = Get-UtcTimestamp
    $attempt.outcome = 'Delivered'
    $attempt.detail = 'Destination wrote the authoritative acceptance receipt.'
    $Detail = 'Verified owner pickup after confirmed notification.'
    Write-Acceptance $record
    $expected = $record | ConvertTo-Json -Depth 30 | ConvertFrom-Json -ErrorAction Stop
    if ($expected.state -cne 'Accepted' -or !(Test-LtAcceptedNotification $expected) -or
        $expected.attempts[0].attempt_id -cne $AttemptId -or $expected.attempts[0].outcome -cne 'Delivered' -or
        $expected.events.Count -ne 3 -or $expected.events[-1].event -cne 'Accepted' -or
        $expected.events[-1].actor.task_id -cne $ActorTaskId -or
        (Get-PrActivationTime $attempt.completed_at_utc) -lt (Get-PrActivationTime $attempt.started_at_utc) -or
        (Get-PrActivationTime $expected.receipt.accepted_at_utc) -lt (Get-PrActivationTime $attempt.completed_at_utc)) {
        throw 'Notification receipt cannot round-trip'
    }
    $version = Get-LtVersion $expected
    try {
        Write-JsonAtomic $path $record
        $saved = Read-Record $path
        if ((Get-LtVersion $saved) -cne $version -or !(Test-LtAcceptedNotification $saved)) {
            throw 'Receipt readback mismatch'
        }
    } catch { throw 'Uncertain notification receipt. Reconcile the original ID. Do not retry or start work.' }
    [pscustomobject]@{
        status='Accepted'; state=$saved.state; receipt=$saved.receipt; attempt_id=$AttemptId
        version=$version; business_action_performed=$false
    }
}

function Assert-PrNotificationHost {
    if ($QueuePath -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$') { throw 'Notification requires the canonical queue' }
}

function Invoke-PrNotifiedPickup {
    $ErrorActionPreference = 'Stop'
    Assert-PrNotificationHost
    if ($Action -cnotin 'ReviewNotifiedPickup','AcceptNotifiedPickup') { throw 'Unsupported notification action' }
    Assert-LtId $MessageId
    Assert-LtId $DispatchId
    if ($ExpectedHash -cnotmatch '^[a-f0-9]{64}\z' -or $AttemptId -cnotmatch '^lt-[a-f0-9]{32}\z') {
        throw 'Missing notification identity'
    }
    $write = $Action -ceq 'AcceptNotifiedPickup'
    Assert-PrPickupOwner $ActorProjectRoom $ActorTaskId $env:COMPUTERNAME
    $local = Get-PrNotifiedEvidence -MessageId $MessageId -AttemptId $AttemptId -RetainLock:$write
    try {
        $transport = Read-PrNotificationOwner
        if (!$write) {
            return Read-PrPickupView {
                param($records)
                Get-PrNotificationPlan $records $local $transport
            }
        }
        $inventory = Read-PrPickupInventory
        $rows = @(Get-PrPickupRecords -Root $QueuePath -Inventory $inventory)
        $plan = Get-PrNotificationPlan $rows $local $transport
        if ($plan.status -cne 'SubmissionConfirmed') { return $plan }
        Invoke-WithQueueLock { Confirm-PrNotifiedPickup $local $plan $inventory $transport }
    } finally { if ($local.Lock) { $local.Lock.Dispose() } }
}
