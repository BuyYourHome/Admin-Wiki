# The existing transport still owns all notifications. This path can write
# one receipt for an independent never-attempted item in an active owner turn.
function Read-PrStudioOwner {
    if ($QueuePath -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$' -or
        $env:COMPUTERNAME -cne 'WESSTUDIO' -or [Environment]::MachineName -cne 'WESSTUDIO') {
        throw 'Require the canonical queue and local WESSTUDIO profile'
    }
    $owner=Read-LtJson (Get-LtTransportOwnerPath $QueuePath 'WESSTUDIO')
    if ($owner.machine -cne 'WESSTUDIO' -or $owner.owner -cne 'low-token-wesstudio' -or
        $owner.generation -cne '0.4.0' -or $owner.mode -cne 'Live' -or
        $owner.task_id -cne '01a06337-1b59-7dc2-9586-6660eb7b5da7' -or
        $owner.sid -cne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value) {
        throw 'WESSTUDIO transport owner mismatch'
    }
    $folder="$PSScriptRoot\..\..\config\pr-messaging-manifests"
    $jean=Read-LtJson "$folder\jean-wright.json"
    $create=Read-LtJson "$folder\create-pr.json"
    Assert-PrStudioManifests $jean $create
    if ($ActorTaskId -cne $env:CODEX_THREAD_ID -or
        !(($ActorProjectRoom -ceq 'Jean Wright' -and $ActorTaskId -ceq $jean.task_id) -or
          ($ActorProjectRoom -ceq 'Create PR' -and $ActorTaskId -ceq $create.task_id))) {
        throw 'Require the actual WESSTUDIO owner thread'
    }
    Get-LtVersion @($owner,$jean,$create)
}

function Confirm-PrStudioPickup($Inventory,$Plan) {
    Assert-PrReviewedPickup $Plan
    $item=$Plan.next_for_review
    if ($item.state -cne 'Queued' -or !$item.review_token -or $item.review_token -cne $ExpectedStudioReview) {
        throw 'Studio review changed'
    }
    if ($item.parent_message_id) {
        $parent=Read-Record (Get-RecordPath $QueuePath $item.parent_message_id)
        if ((Get-LtVersion $parent) -cne $item.parent_version) { throw 'Setup outcome changed' }
    }
    Assert-PrPickupInventory $Inventory
    Publish-PrPickupReceipt
}

function Invoke-PrStudioPickup {
    $write=$Action -ceq 'AcceptPickup'
    $binding=Read-PrStudioOwner
    $local=Get-PrStudioEvidence -RetainLock:$write
    try {
        $local.Digest=(Get-LtSha256 "$binding/$($local.Digest)").ToUpperInvariant()
        $review=@{
            Room=$ActorProjectRoom; Evidence=$local; Blocked=$BlockingMessageId
            PriorEffects=$PriorEffects; Received=$Received
        }
        if (!$write) {
            return Read-PrPickupView -Studio -Select {
                param($records)
                Get-PrStudioPlan -Records $records @review
            }
        }
        if (!$local.Lock) { throw 'Missing local guard' }
        $inventory=Read-PrPickupInventory
        $rows=@(Get-PrPickupRecords -Root $QueuePath -Inventory $inventory -Studio)
        $plan=Get-PrStudioPlan -Records $rows @review
        Invoke-WithQueueLock {
            if ((Read-PrStudioOwner) -cne $binding) { throw 'WESSTUDIO binding changed' }
            Confirm-PrStudioPickup $inventory $plan
        }
    } finally { if ($local.Lock) { $local.Lock.Dispose() } }
}
