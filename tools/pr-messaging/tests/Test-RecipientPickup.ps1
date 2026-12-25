# Offline only. Run the manager's own functions against isolated message files.
$ErrorActionPreference = 'Stop'
$toolRoot = Split-Path -Parent $PSScriptRoot
$manager = "$toolRoot\Manage-ProjectRoomMessage.ps1"
. "$toolRoot\low-token\Common.ps1"
. "$toolRoot\RecipientPickup.ps1"
Import-Module "$toolRoot\ProjectRoomDeferrals.psm1" -Scope Local -Force
$ast = [Management.Automation.Language.Parser]::ParseFile($manager,[ref]$null,[ref]$null)
foreach ($node in $ast.EndBlock.Statements) {
    if ($node -is [Management.Automation.Language.FunctionDefinitionAst]) {
        . ([scriptblock]::Create($node.Extent.Text))
    }
}
$tempRoot = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
$QueuePath = Join-Path $tempRoot "byh-pickup-$([guid]::NewGuid().ToString('N'))"
$oldMachine = $env:COMPUTERNAME
$oldThread = $env:CODEX_THREAD_ID
$rooms = Get-PrPickupRooms
$ie = 'Invoice Entry'
$em = 'Email Monitor'
function Assert-Case($Condition,$Label) {
    if (!$Condition) { throw "Failed $Label" }
    "PASS $Label"
}
function Assert-Stopped([scriptblock]$Call,$Pattern) {
    try { & $Call | Out-Null } catch {
        if ($_.Exception.Message -match $Pattern) { "PASS refusal $Pattern"; return }
        throw
    }
    throw "Expected refusal $Pattern"
}
function New-Request($Id,$Mail,$Source=$em,$Type='request',$Parent=$null) {
    $destination = if ($Source -eq $em) { $ie } else { $em }
    $body = [ordered]@{outlook_message_id=$Mail; outlook_link='unavailable'; summary='private fixture detail'}
    $refs = @(@{reference_id='origin'; sender='example'; outlook_message_id=$Mail})
    if ($Parent) {
        $body.parent_payload_hash=$Parent.payload_hash
        $refs += @{reference_id='parent'; message_id=$Parent.message_id; payload_hash=$Parent.payload_hash}
    }
    if ($destination -eq $em) {
        $body.delivery_request_id = "delivery-$Id"
        $body.originating_project_room=$ie
        $body.originating_task_thread_id=$rooms[$ie]
        $body.callback_project_room=$ie
        $body.callback_task_thread_id=$rooms[$ie]
    } elseif ($Type -eq 'result') { $body.delivery_request_id=$Parent.payload.delivery_request_id }
    $argsForMessage = @{
        QueuePath=$QueuePath; MessageId=$Id; DispatchId=$Id; MessageType=$Type; ParentMessageId=$Parent.message_id
        SourceProjectRoom=$Source; SourceTaskId=$rooms[$Source]; SourceMachine='OFFICEASSIST'
        DestinationProjectRoom=$destination; DestinationTaskId=$rooms[$destination]; DestinationMachine='OFFICEASSIST'
        AuthorizationJson='{"authorized_by":"example","instruction":"fixture only","scope":"intake","business_action_authorized":false,"evidence_reference":"origin"}'
        ReferencesJson=(ConvertTo-Json -InputObject $refs -Compress); PayloadJson=($body | ConvertTo-Json -Compress)
    }
    & $manager @argsForMessage -Action Send | ConvertFrom-Json
}
function Read-Plan($Room=$ie,[string[]]$Blocked=@()) {
    Read-PrPickupView {
        param($records)
        Get-PrPickupPlan $records $Room $evidence $Blocked
    }
}
function Read-DuringChange($First,$Second,$Last=$Second,$Room=$ie) {
    # Only the directory listing changes. Use the manager's real reader
    # and confirm that no intermediate selection escapes the review.
    $listings = [Collections.Queue]::new()
    foreach ($listing in $First,$Second,$Last) { $listings.Enqueue($listing) }
    function Read-PrPickupInventory { $listings.Dequeue() }
    $output = @(Read-Plan $Room)
    if ($listings.Count -or $output.Count -ne 1) { throw 'Expected exactly one refreshed report' }
    $output[0]
}
function Receive-One($Plan,$Inventory,$Owner=$ie,[switch]$NoReview,[string]$OverrideVersion,[string[]]$Excluded=@()) {
    $ActorProjectRoom=$Owner
    $ActorTaskId=$rooms[$Owner]
    $item=$Plan.next_for_review
    $MessageId=$item.message_id
    $DispatchId=$item.dispatch_id
    $ExpectedVersion=if ($OverrideVersion) { $OverrideVersion } else { $item.version }
    $ExpectedHash=$item.payload_hash
    $ExpectedConfigHash=$Plan.evidence
    $ExpectedRecordVersion=$item.parent_version
    $EvidenceReviewed=!$NoReview
    Invoke-WithQueueLock { Confirm-PrPickup $Plan $Inventory $evidence $Excluded }
}
try {
    & $manager -QueuePath $QueuePath -Action Initialize | Out-Null
    Assert-Stopped { & $manager -Action AcceptPickup -QueuePath $QueuePath } 'canonical queue'
    $env:COMPUTERNAME='OFFICEASSIST'
    $env:CODEX_THREAD_ID=$rooms[$ie]
    $retired=Get-PrRetiredNoticeId
    $repair=Get-PrRetiredRepairId
    Assert-Stopped { New-Request $repair 'no-repair-replay' } 'RetiredNoticeNoReplay'
    Assert-Stopped { & $manager -Action Send -ForceOffline -MessageId 'repair-alias' -DispatchId $repair -QueuePath $QueuePath -SpoolPath "$QueuePath\spool" } 'RetiredNoticeNoReplay'
    Assert-Stopped { New-Request $retired 'no-replay' } 'RetiredNoticeNoReplay'
    Assert-Stopped { & $manager -Action Send -ForceOffline -MessageId 'copy-id' -DispatchId $retired -QueuePath $QueuePath -SpoolPath "$QueuePath\spool" } 'RetiredNoticeNoReplay'
    Assert-Case (!(Test-Path -LiteralPath "$QueuePath\spool")) 'retired dispatch cannot enter the offline spool'
    $held = New-Request 'held-id' 'source-one'
    $hold = @{project_room=$ie; message_id=$held.message_id; payload_hash=$held.payload_hash}
    $evidence = @{Digest='D'*64; Holds=@($hold); BlockingMessageIds=@('unknown-id')}
    $null=New-Request 'unknown-id' 'source-two'
    $null=New-Request 'duplicate-id' 'source-one'
    $ready=New-Request 'ready-id' 'source-three'
    $stale=$ready.PSObject.Copy()
    $stale.message_id=$stale.dispatch_id=$retired
    Assert-Case ((Get-PrPickupReason $stale @{} @() @() @{}) -ceq 'Protected') 'owner refuses a queued copy even without a room hold'
    $spool = Join-Path $QueuePath 'spool'
    # Keep the disposable path within Windows PowerShell 5.1 limits and
    # prove that the record itself, not the filename, prevents replay.
    $stalePath=Join-Path $spool 'stale.json'
    Write-JsonAtomic $stalePath $stale
    $staleRepair=$ready.PSObject.Copy()
    $staleRepair.message_id=$staleRepair.dispatch_id=$repair
    $repairPath=Join-Path $spool 'repair.json'
    Write-JsonAtomic $repairPath $staleRepair
    Write-JsonAtomic (Join-Path $spool 'ready-id.json') $ready
    $sync = & $manager -Action SyncSpool -SpoolPath $spool -QueuePath $QueuePath 3>$null | ConvertFrom-Json
    Assert-Case ((Test-Path -LiteralPath $repairPath) -and !(Test-Path -LiteralPath (Get-RecordPath $QueuePath $repair))) 'retired repair preserved without replay'
    Assert-Case ($sync.count -eq 1 -and $sync.message_ids[0] -ceq 'ready-id' -and
        (Test-Path -LiteralPath $stalePath) -and !(Test-Path -LiteralPath (Get-RecordPath $QueuePath $retired))) 'preserve retired spool evidence and continue unrelated sync'
    $missing = $ready | ConvertTo-Json -Depth 10 | ConvertFrom-Json
    $missing.references[0].outlook_message_id='unavailable'
    Assert-Case (!(Test-PrPickupAuthority $missing)) 'display-only Outlook placeholder cannot prove authority'
    Assert-Case ('outlook_link/unavailable' -notin @(Get-PrOwnerWorkKeys $ready)) 'distinct Outlook IDs despite unavailable link'
    $plan=Read-Plan
    $emptyProof=@{Digest='D'*64; Holds=@(); BlockingMessageIds=@('unknown-id')}
    $cleanPlan=Get-PrPickupPlan -Records @($ready) -Room $ie -Evidence $emptyProof
    Assert-Case ($cleanPlan.next_for_review.message_id -ceq 'ready-id') 'empty hold register permits unrelated pickup'
    $alias=$ready.PSObject.Copy()
    $alias.dispatch_id='unknown-id'
    Assert-Case ((Get-PrPickupPlan @($alias) $ie $emptyProof).protected[0].reason -ceq 'Protected') 'new message ID cannot reuse a protected dispatch'
    $alias.dispatch_id='held-alias'
    Assert-Case ((Get-PrPickupPlan @($alias) $ie $emptyProof @('held-alias')).candidates -eq 0) 'dispatch exclusion applies to owner pickup'
    $before=Read-PrPickupInventory
    Assert-Case ($plan.candidates -eq 1 -and $plan.next_for_review.message_id -ceq 'ready-id' -and
        $plan.protected.Count -eq 3 -and ($plan|ConvertTo-Json -Depth 5) -notmatch 'private fixture detail|source-one') 'independent request beside local holds and duplicate'
    Assert-Case ((Read-Plan $ie @('ready-id')).candidates -eq 0) 'owner exclusion'
    Assert-Stopped { Receive-One $plan $before -NoReview } 'unreviewed'
    Assert-Stopped { Receive-One $plan $before -OverrideVersion ('0'*64) } 'selection changed'
    Assert-Stopped { Receive-One $plan $before $em } 'registered owner'
    $null=New-Request 'arrived-later' 'source-four'
    Assert-Case ((Read-Plan).candidates -eq 2) 'late arrival discovered in same session'
    $now=Read-PrPickupInventory
    $during=Read-DuringChange $before $now
    Assert-Case ($during.candidates -eq 2 -and $during.next_for_review.message_id -ceq 'ready-id') 'arrival during review counted once and original remains first'
    $emptyBefore=$before.Clone()
    $emptyBefore.Remove('ready-id')
    $during=Read-DuringChange $emptyBefore $before
    Assert-Case ($during.candidates -eq 1 -and $during.next_for_review.message_id -ceq 'ready-id') 'arrival during empty review is visible'
    Assert-Stopped { Read-DuringChange $emptyBefore $before $now } 'Inventory changed'
    Assert-Stopped { Read-DuringChange $now $before } 'history missing'
    $delta=@(Get-PrPickupRefresh $before $now $plan.next_for_review $evidence.Holds -Queued)
    Assert-Case ($delta.Count -eq 3 -and 'ready-id' -cin $delta.message_id -and 'arrived-later' -cin $delta.message_id -and
        'held-id' -cin $delta.message_id) 'confirmation reads only the selection, hold and addition'
    $ActorProjectRoom=$ie
    $earlier=$plan.next_for_review.PSObject.Copy()
    $earlier.created_at_utc=$delta.Where({$_.message_id -ceq 'arrived-later'})[0].created_at_utc
    Assert-Stopped { Get-PrPickupRefresh $before $now $earlier $evidence.Holds -Queued } 'selection changed'
    $changedHistory=$before.Clone()
    $changedHistory['duplicate-id']='changed'
    Assert-Stopped { Receive-One $plan $changedHistory } 'selection changed'
    $missingHistory=$before.Clone()
    $missingHistory['lost-history']='old'
    Assert-Stopped { Receive-One $plan $missingHistory } 'history missing'
    Assert-Stopped { Receive-One $plan $before -Excluded @('ready-id') } 'selection changed'
    $accepted=Receive-One $plan $before
    $later = Read-Record (Get-RecordPath $QueuePath 'arrived-later')
    Assert-Case ($accepted.receipt.message_id -ceq 'ready-id' -and $later.state -ceq 'Queued' -and !$later.receipt) 'independent arrival does not displace the reviewed record'
    $saved = & $manager -QueuePath $QueuePath -Action Get -MessageId $plan.next_for_review.message_id | ConvertFrom-Json
    Assert-Case ($accepted.state -eq 'Accepted' -and $accepted.receipt.payload_hash -ceq $saved.payload_hash -and
        (Test-LtAcceptedNotification $saved) -and $saved.events.Count -eq 2 -and $saved.attempt_count -eq 0 -and !$saved.result) 'owner receipt exactly once, zero attempts and no business action'
    Assert-Stopped { Receive-One $plan (Read-PrPickupInventory) } 'version or identity changed'
    $workArgs=@{ProjectRoom=$ie;Machine='OFFICEASSIST';TaskId=$rooms[$ie]}
    $selector=Join-Path $toolRoot 'Get-ProjectRoomWork.ps1'
    $renamed=$saved | ConvertTo-Json -Depth 20 | ConvertFrom-Json
    $renamed.dispatch_id=$renamed.receipt.dispatch_id='different-dispatch'
    $renamed.payload_hash=Get-LtPayloadHash $renamed
    $renamed.receipt.payload_hash=$renamed.payload_hash
    $resumable=Get-PrWorkPlan @workArgs -Records @($renamed)
    $reserved=Get-PrWorkPlan @workArgs -Records @($renamed) -ExcludeCandidateId @($renamed.dispatch_id)
    Assert-Case ($resumable.next_for_review.message_id -ceq $saved.message_id -and !$reserved.next_for_review -and
        $reserved.deferred_or_protected[0].reason -ceq 'Dependency') 'dispatch exclusion protects a receipt with a different message ID'
    foreach ($field in 'invoice_id','invoice_period','invoice_no','delivery_request_id','source_message_ids') {
        $active=$saved | ConvertTo-Json -Depth 20 | ConvertFrom-Json
        $old=$later | ConvertTo-Json -Depth 20 | ConvertFrom-Json
        $old.destination.task_id=[guid]::NewGuid().ToString()
        foreach ($row in $active,$old) {
            $row.payload | Add-Member vendor 'fixture'
            $row.payload | Add-Member $field 'same-value'
            $row.payload_hash=Get-LtPayloadHash $row
        }
        $active.receipt.payload_hash=$active.payload_hash
        $prior=Get-PrWorkPlan @workArgs -Records @($active,$old)
        Assert-Case (!$prior.next_for_review -and $prior.deferred_or_protected.Count -eq 1 -and
            $prior.deferred_or_protected[0].reason -ceq 'DuplicateRisk') "former task duplicate protected by $field"
    }
    $blockedWork=$saved | ConvertTo-Json -Depth 20 | ConvertFrom-Json
    $blockedWork.payload | Add-Member source_message_id $repair
    $blockedWork.payload_hash=Get-LtPayloadHash $blockedWork
    $blockedWork.receipt.payload_hash=$blockedWork.payload_hash
    $protectedWork=Get-PrWorkPlan @workArgs -Records @($blockedWork)
    Assert-Case (!$protectedWork.next_for_review -and $protectedWork.deferred_or_protected[0].reason -ceq 'Dependency') 'accepted work linked to retired repair stays protected'
    $unclaimed=Read-Plan
    $remaining=$unclaimed.next_for_review
    $current=Read-PrPickupInventory
    $null=& $manager -QueuePath $QueuePath -Action StartAttempt -MessageId $remaining.message_id -AttemptId 'earlier-claim'
    $afterClaim=Read-DuringChange $current (Read-PrPickupInventory)
    Assert-Case (!$afterClaim.next_for_review -and !$afterClaim.candidates) 'claim during review removes stale suggestion'
    Assert-Stopped { Receive-One $unclaimed $current } 'selection changed'
    Assert-Case ((Read-Plan).candidates -eq 0) 'earlier claim prevents pickup'
    $argsForSource=@{QueuePath=$QueuePath;MessageId=$saved.message_id;ActorProjectRoom=$ie;ActorTaskId=$rooms[$ie]}
    $parent = & $manager @argsForSource -Action StartProcessing | ConvertFrom-Json
    $child = New-Request 'child-email' 'source-five' $ie 'request' $parent
    $originalChild=Read-Plan $em
    $childInventory=Read-PrPickupInventory
    $parent = & $manager @argsForSource -Action Update -Detail 'Awaiting child-email from Email Monitor' | ConvertFrom-Json
    $env:CODEX_THREAD_ID=$rooms[$em]
    Assert-Stopped { Receive-One $originalChild $childInventory $em } 'selection changed|dependency changed'
    $env:CODEX_THREAD_ID=$rooms[$ie]
    Assert-Case ((Read-Plan $em).next_for_review.message_id -ceq 'child-email') 'monitored wait leaves one child available'
    $binding=@{QueuePath=$QueuePath;ProjectRoom=$ie;MessageId=$parent.message_id;ExpectedHash=$parent.payload_hash}
    $paused=Set-PrWorkDeferral @binding -Reason Approval
    Assert-Case ((Read-Plan $em).candidates -eq 0) 'unresolved parent deferral'
    $null=Set-PrWorkDeferral @binding -ResolvedToken $paused.resume_token -EvidenceReviewed
    $childPlan = Read-Plan $em
    Assert-Case ($childPlan.candidates -eq 1 -and (Read-Plan $em @($parent.message_id)).candidates -eq 0) 'verified resolution and explicit parent block'
    $env:CODEX_THREAD_ID=$rooms[$em]
    $null=Receive-One $childPlan (Read-PrPickupInventory) $em
    $emailWork=& $selector -ProjectRoom $em -QueuePath $QueuePath | ConvertFrom-Json
    Assert-Case ($emailWork.next_for_review.message_id -ceq $child.message_id -and $emailWork.independent_candidates -eq 1) 'only the current owner sees the verified child'
    $done = & $manager -QueuePath $QueuePath -Action Block -MessageId $child.message_id -ActorProjectRoom $em -ActorTaskId $rooms[$em] | ConvertFrom-Json
    $env:CODEX_THREAD_ID=$rooms[$ie]
    $reply=New-Request 'reply-email' 'source-three' $em 'result' $done
    $callback=Read-Plan
    Assert-Case ($callback.next_for_review.message_id -ceq $reply.message_id) 'verified result of blocked delivery can return without repeating send'
    $badReturn = $reply | ConvertTo-Json -Depth 10 | ConvertFrom-Json
    $badReturn.references[1].payload_hash='a'*64
    $badReturn.payload_hash=Get-LtPayloadHash $badReturn
    $candidate=Get-PrPickupPlan @($held,$done,$badReturn) $ie $evidence
    Assert-Case (!$candidate.candidates -and 'Dependency' -in $candidate.protected.reason) 'unrelated parent fingerprint withheld'
    $callbackInventory=Read-PrPickupInventory
    $null=New-Request 'duplicate-return' 'source-seven' $em 'result' $done
    $afterDuplicate=Read-DuringChange $callbackInventory (Read-PrPickupInventory)
    Assert-Case (!$afterDuplicate.next_for_review -and 'DuplicateRisk' -in $afterDuplicate.protected.reason) 'new callback invalidates original selection before review returns'
    Assert-Stopped { Receive-One $callback $callbackInventory } 'selection changed'
    Assert-Case (!(Read-Record (Get-RecordPath $QueuePath 'reply-email')).receipt) 'late duplicate leaves the original unaccepted'
    Assert-Case ((Read-Plan).candidates -eq 0) 'multiple returns for one parent protected'
    $acceptedReply= & $manager -QueuePath $QueuePath -Action Accept -MessageId $reply.message_id -ActorProjectRoom $ie -ActorTaskId $rooms[$ie] | ConvertFrom-Json
    $withoutParent=Get-PrWorkPlan @workArgs -Records @($acceptedReply)
    Assert-Case (!$withoutParent.next_for_review -and $withoutParent.deferred_or_protected[0].reason -ceq 'Dependency') 'a result requires its parent during received-work review'
    $valid=Get-PrWorkPlan @workArgs -Records @($acceptedReply,$parent,$done) -BlockingMessageId @($parent.message_id)
    Assert-Case ($valid.next_for_review.message_id -ceq $reply.message_id -and $valid.independent_candidates -eq 1) 'verified callback sharing the original email is not a repeat send'
    $heldParent=Get-PrWorkPlan @workArgs -Records @($acceptedReply,$done) -BlockingMessageId @($done.message_id)
    Assert-Case (!$heldParent.next_for_review) 'explicitly excluded delivery parent protects the callback'
    $withDuplicate=& $selector -ProjectRoom $ie -QueuePath $QueuePath | ConvertFrom-Json
    Assert-Case ($withDuplicate.next_for_review.message_id -ceq $parent.message_id -and
        $withDuplicate.deferred_or_protected.Count -eq 1 -and $withDuplicate.deferred_or_protected[0].reason -ceq 'DuplicateRisk') 'same-parent return held without hiding healthy processing'
    Assert-Case ((Get-LtVersion $held) -ceq (Get-LtVersion (Read-Record (Get-RecordPath $QueuePath $held.message_id)))) 'original hold unchanged'
} finally {
    $env:COMPUTERNAME=$oldMachine
    $env:CODEX_THREAD_ID=$oldThread
    if (Test-Path -LiteralPath $QueuePath) {
        $resolved=(Resolve-Path -LiteralPath $QueuePath).Path
        if ((Split-Path -Parent $resolved) -eq $tempRoot -and (Split-Path -Leaf $resolved) -cmatch '^byh-pickup-[0-9a-f]{32}$') {
            Remove-Item -LiteralPath $resolved -Recurse -Force
        }
    }
}
