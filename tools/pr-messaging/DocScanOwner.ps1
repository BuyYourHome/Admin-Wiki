# Loaded only by the canonical manager's explicit Doc Scan owner path.
function Assert-PrScanOwner {
    $pins = Get-PrDocScanRooms
    if ($env:COMPUTERNAME -cne 'OFFICEASSIST' -or $ActorProjectRoom -cnotin $pins.Keys -or
        $ActorTaskId -cne $pins[$ActorProjectRoom] -or $ActorTaskId -cne $env:CODEX_THREAD_ID) {
        throw 'Doc Scan review requires the registered owner thread'
    }
}

function Read-PrScanPlan($Evidence,[object[]]$PriorEffects,[switch]$Received) {
    Assert-PrScanOwner
    Read-PrPickupView -IncludeDocScan -Select {
        param($rows)
        Get-PrDocScanPlan -OwnerReview -Records $rows -Room $ActorProjectRoom -Evidence $Evidence -Blocked $BlockingMessageId -PriorEffects $PriorEffects -Received:$Received
    }
}

function Confirm-PrScanPickup($Evidence,$Inventory,$Plan) {
    # Inside the manager lock. Do not reuse a selection across any inventory
    # change. Reading the full index normally takes place before the lock.
    Assert-PrScanOwner
    if (!$Inventory -or !$Plan) { throw 'Missing scan review snapshot' }
    Assert-PrReviewedPickup $Plan
    $item = $Plan.next_for_review
    if (!$item.review_token -or $ExpectedScanReview -cne $item.review_token -or
        $Evidence.Digest -cne $Plan.evidence -or $item.state -cne 'Queued') {
        throw 'Doc Scan review changed. Refresh the original selection.'
    }
    # Reopen the entire reviewed chain independently of inventory metadata.
    foreach ($link in $item.ancestors) {
        $prior = Read-Record (Get-RecordPath $QueuePath $link.message_id)
        if ((Get-LtVersion $prior) -cne $link.version) { throw 'Reviewed scan ancestor changed' }
    }
    Assert-PrPickupInventory $Inventory
    Publish-PrPickupReceipt
}

function Invoke-PrScanPickup {
    if ($QueuePath -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$') { throw 'Pickup requires the canonical queue' }
    Assert-PrScanOwner
    $write = $Action -ceq 'AcceptPickup'
    $local = Get-PrRecipientEvidence -DocScanPickup -RetainLock:$write
    try {
        $owner = Read-PrPickupTransportOwner
        if (!$write) { return Read-PrScanPlan -Evidence $local -PriorEffects $PriorEffects -Received:$Received }
        if (!$local.Lock) { throw 'Missing local evidence lock' }
        $inventory = Read-PrPickupInventory
        $rows = @(Get-PrPickupRecords -Root $QueuePath -Inventory $inventory -IncludeDocScan)
        $plan = Get-PrDocScanPlan -OwnerReview -Records $rows -Room $ActorProjectRoom -Evidence $local -Blocked $BlockingMessageId -PriorEffects $PriorEffects
        Invoke-WithQueueLock {
            if ((Get-LtVersion (Read-PrPickupTransportOwner)) -cne (Get-LtVersion $owner)) { throw 'Transport owner changed' }
            Confirm-PrScanPickup -Evidence $local -Inventory $inventory -Plan $plan
        }
    } finally { if ($local.Lock) { $local.Lock.Dispose() } }
}
