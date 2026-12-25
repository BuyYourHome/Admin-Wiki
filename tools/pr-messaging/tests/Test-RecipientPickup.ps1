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
    $inventory = Read-PrPickupInventory
    $rows = @(Get-PrPickupRecords -Root $QueuePath -Inventory $inventory)
    Get-PrPickupPlan $rows $Room $evidence $Blocked
}
function Receive-One($Plan,$Inventory,$Owner=$ie,[switch]$NoReview,[string]$OverrideVersion) {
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
    Invoke-WithQueueLock { Confirm-PrPickup $Plan $Inventory }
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
    $before=Read-PrPickupInventory
    Assert-Case ($plan.candidates -eq 1 -and $plan.next_for_review.message_id -ceq 'ready-id' -and
        $plan.protected.Count -eq 3 -and ($plan|ConvertTo-Json -Depth 5) -notmatch 'private fixture detail|source-one') 'independent request beside local holds and duplicate'
    Assert-Case ((Read-Plan $ie @('ready-id')).candidates -eq 0) 'owner exclusion'
    Assert-Stopped { Receive-One $plan $before -NoReview } 'unreviewed'
    Assert-Stopped { Receive-One $plan $before -OverrideVersion ('0'*64) } 'selection changed'
    Assert-Stopped { Receive-One $plan $before $em } 'registered owner'
    $null=New-Request 'arrived-later' 'source-four'
    Assert-Stopped { Receive-One $plan $before } 'Inventory changed'
    $plan=Read-Plan
    $current=Read-PrPickupInventory
    Assert-Case ($plan.candidates -eq 2) 'late arrival discovered in same session'
    $accepted=Receive-One $plan $current
    $saved = & $manager -QueuePath $QueuePath -Action Get -MessageId $plan.next_for_review.message_id | ConvertFrom-Json
    Assert-Case ($accepted.state -eq 'Accepted' -and $accepted.receipt.payload_hash -ceq $saved.payload_hash -and
        (Test-LtAcceptedNotification $saved) -and $saved.events.Count -eq 2 -and $saved.attempt_count -eq 0 -and !$saved.result) 'owner receipt exactly once, zero attempts and no business action'
    Assert-Stopped { Receive-One $plan (Read-PrPickupInventory) } 'version or identity changed'
    $remaining=(Read-Plan).next_for_review
    $current=Read-PrPickupInventory
    $null=& $manager -QueuePath $QueuePath -Action StartAttempt -MessageId $remaining.message_id -AttemptId 'earlier-claim'
    Assert-Case ((Read-Plan).candidates -eq 0) 'earlier claim prevents pickup'
    $argsForSource=@{QueuePath=$QueuePath;MessageId=$saved.message_id;ActorProjectRoom=$ie;ActorTaskId=$rooms[$ie]}
    $parent = & $manager @argsForSource -Action StartProcessing | ConvertFrom-Json
    $child = New-Request 'child-email' 'source-five' $ie 'request' $parent
    $parent = & $manager @argsForSource -Action Update -Detail 'Awaiting child-email from Email Monitor' | ConvertFrom-Json
    Assert-Case ((Read-Plan $em).next_for_review.message_id -ceq 'child-email') 'monitored wait leaves one child available'
    $binding=@{QueuePath=$QueuePath;ProjectRoom=$ie;MessageId=$parent.message_id;ExpectedHash=$parent.payload_hash}
    $paused=Set-PrWorkDeferral @binding -Reason Approval
    Assert-Case ((Read-Plan $em).candidates -eq 0) 'unresolved parent deferral'
    $null=Set-PrWorkDeferral @binding -ResolvedToken $paused.resume_token -EvidenceReviewed
    $childPlan = Read-Plan $em
    Assert-Case ($childPlan.candidates -eq 1 -and (Read-Plan $em @($parent.message_id)).candidates -eq 0) 'verified resolution and explicit parent block'
    $env:CODEX_THREAD_ID=$rooms[$em]
    $null=Receive-One $childPlan (Read-PrPickupInventory) $em
    $done = & $manager -QueuePath $QueuePath -Action Block -MessageId $child.message_id -ActorProjectRoom $em -ActorTaskId $rooms[$em] | ConvertFrom-Json
    $env:CODEX_THREAD_ID=$rooms[$ie]
    $reply=New-Request 'reply-email' 'source-six' $em 'result' $done
    $callback=Read-Plan
    Assert-Case ($callback.next_for_review.message_id -ceq $reply.message_id) 'verified result of blocked delivery can return without repeating send'
    $badReturn = $reply | ConvertTo-Json -Depth 10 | ConvertFrom-Json
    $badReturn.references[1].payload_hash='a'*64
    $badReturn.payload_hash=Get-LtPayloadHash $badReturn
    $candidate=Get-PrPickupPlan @($held,$done,$badReturn) $ie $evidence
    Assert-Case (!$candidate.candidates -and 'Dependency' -in $candidate.protected.reason) 'unrelated parent fingerprint withheld'
    $null=New-Request 'duplicate-return' 'source-seven' $em 'result' $done
    Assert-Case ((Read-Plan).candidates -eq 0) 'multiple returns for one parent protected'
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
