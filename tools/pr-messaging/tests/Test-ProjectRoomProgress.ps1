# Offline fixtures only. No queue, task, mutable state or transport.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\low-token\Common.ps1"
$measure = "$PSScriptRoot\..\Measure-ProjectRoomProgress.ps1"

function Assert-Progress($Condition, $Label) {
    if (!$Condition) { throw "Progress assertion failed for $Label" }
}
function New-ProgressRecord($Id, $State, $Outcome = $null) {
    $owner = [pscustomobject]@{machine='LOCAL'; task_id='owner-task'; project_room='Private Room'}
    $r = [pscustomobject]@{
        message_id=$Id; dispatch_id="dispatch-$Id"; message_type='request'; parent_message_id=$null
        authoritative=$true; source=$owner; destination=$owner; references=@()
        authorization=[pscustomobject]@{instruction='private details'}; created_at_utc='2020-01-01T00:00:00Z'
        payload=[pscustomobject]@{memo='private@example.invalid'; synthetic_test=$false}; payload_hash=$null
        state=$State; receipt=$null; result=$null; attempts=@(); attempt_count=0; max_attempts=1
        events=@(); status_updates=@()
    }
    $r.payload_hash = Get-LtPayloadHash $r
    if ($Outcome) {
        $r.attempt_count = 1
        $r.attempts = @([pscustomobject]@{attempt_id="attempt-$Id"; outcome=$Outcome
            completed_at_utc=if ($Outcome -ne 'Pending') { '2020-01-01T01:00:00Z' }})
    }
    if ($State -in @('Accepted','Processing','Completed','Blocked','Needs Wes','Rejected as Wrong Room')) {
        $r.receipt = [pscustomobject]@{
            machine=$owner.machine; project_room=$owner.project_room; task_id=$owner.task_id
            message_id=$Id; dispatch_id=$r.dispatch_id; payload_hash=$r.payload_hash; accepted_at_utc='2020-01-01T02:00:00Z'
        }
        if ($State -notin @('Accepted','Processing')) {
            $r.result = [pscustomobject]@{machine=$owner.machine; state=$State; completed_at_utc='2020-01-01T03:00:00Z'
                data=[pscustomobject]@{business_action_performed=$false}}
        }
    }
    return $r
}
function Add-ProgressControl($Record, $Detail) {
    $Record.events += [pscustomobject]@{event='StatusUpdated'; detail=$Detail; actor=$Record.destination}
    $Record.status_updates += [pscustomobject]@{machine=$Record.destination.machine; detail=$Detail}
}

$empty = & $measure -Records @()
Assert-Progress ($empty.status -ceq 'available' -and !$empty.verified -and !$empty.backlog) 'empty supplied array'
Assert-Progress ($empty.intake.pending_awaiting_receipt -eq 0 -and $empty.intake.pending_with_receipt -eq 0 -and
    $empty.intake.queued_without_attempt -eq 0 -and $empty.intake.receipts_without_recorded_attempt -eq 0) 'empty intake'
$rejected = $false
try { & $measure -Records $null | Out-Null } catch { $rejected = $_.Exception.Message -like 'A snapshot is required*' }
Assert-Progress $rejected 'snapshot absence distinct from a verified empty count'
$completed = New-ProgressRecord 'private-001' Completed Delivered
$action = New-ProgressRecord 'private-002' Completed
$action.result.data.business_action_performed = $true
$deferred = New-ProgressRecord 'private-003' Processing Delivered
$resumed = New-ProgressRecord 'private-004' Processing
$token = 'a'*32
Add-ProgressControl $deferred "PR-DEFER/1 Dependency - $token"
Add-ProgressControl $resumed "PR-DEFER/1 Approval - $token"
Add-ProgressControl $resumed "PR-RESUME/1 $token"
$synthetic = New-ProgressRecord 'private-005' Queued
$synthetic.payload.synthetic_test = $true
$synthetic.payload_hash = Get-LtPayloadHash $synthetic
$closed = New-ProgressRecord 'private-006' 'Delivery Ambiguous' DeliveryAmbiguous
$closed | Add-Member administrative_closure ([pscustomobject]@{
    schema_version=1; message_id=$closed.message_id; payload_hash=$closed.payload_hash; authorized_by='Wes'
    actor_task_id='dispatcher-task'; transport_owner_task_id='dispatcher-task'; actor_machine='LOCAL'
    actor_project_room='PR Messaging Dispatcher'; transport_owner='low-token-local'; transport_generation='fixture'
    disposition='ExhaustedAmbiguousUndelivered'; authorization_reference='offline fixture'
    closed_at_utc='2020-01-01T05:00:00Z'; delivery_claimed=$false; business_completion_claimed=$false
})
$records = @(
    $completed; $completed; $action; $deferred; $resumed; $synthetic; $closed
    New-ProgressRecord 'test-fixture' Completed
    New-ProgressRecord 'private-007' Queued
    New-ProgressRecord 'private-008' Accepted
    New-ProgressRecord 'private-009' 'Delivery Attempted' Pending
    New-ProgressRecord 'private-010' 'Delivery Ambiguous' DeliveryAmbiguous
    New-ProgressRecord 'private-011' Queued NotDelivered
    New-ProgressRecord 'private-012' 'Needs Wes'
    New-ProgressRecord 'private-013' Blocked
    New-ProgressRecord 'private-014' 'Rejected as Wrong Room'
)
$before = $records | ConvertTo-Json -Depth 30 -Compress
$report = & $measure -Records $records
Assert-Progress (($records | ConvertTo-Json -Depth 30 -Compress) -ceq $before) 'input unchanged'
Assert-Progress ($report.status -ceq 'available' -and $report.verified -eq 12 -and
    $report.completed -eq 2 -and $report.completed_reporting_business_action -eq 1) 'verified completions and distinct action reports'
Assert-Progress ($report.backlog -eq 10 -and $report.pending -eq 4 -and $report.deferred -eq 1 -and
    $report.exceptions -eq 5) 'exclusive counts'
Assert-Progress ($report.intake.pending_awaiting_receipt -eq 2 -and $report.intake.pending_with_receipt -eq 2 -and
    $report.intake.queued_without_attempt -eq 1 -and $report.intake.receipts_without_recorded_attempt -eq 6) 'intake and terminal receipts'
foreach ($key in 'queued','accepted','in_flight','processing','ambiguous','exhausted','wrong_room','blocked','needs_wes','closed','duplicate_rows') {
    Assert-Progress ($report.breakdown.$key -eq 1) $key
}
Assert-Progress ($report.breakdown.synthetic -eq 2 -and ($report | ConvertTo-Json -Depth 10) -notmatch
    'private|dispatcher-task|@|[a-f0-9]{32}') 'non-test counts and privacy'

$acceptedLater = New-ProgressRecord 'received-later' Accepted NotDelivered
$acceptedLater.attempt_count = [long]1
$newlyDeferred = New-ProgressRecord 'newly-deferred' Accepted
Add-ProgressControl $newlyDeferred "PR-DEFER/1 Approval - $token"
$queuedAgain = New-ProgressRecord 'returned-to-queue' Queued NotDelivered
$queuedAgain.max_attempts = [long]2
$unattempted = New-ProgressRecord 'no-attempt' Queued
$cohort = & $measure -Records @($acceptedLater,$newlyDeferred,$newlyDeferred,$queuedAgain,$unattempted,$unattempted)
Assert-Progress ($cohort.status -ceq 'available' -and $cohort.intake.pending_awaiting_receipt -eq 2 -and
    $cohort.intake.pending_with_receipt -eq 1 -and $cohort.intake.queued_without_attempt -eq 1 -and
    $cohort.intake.receipts_without_recorded_attempt -eq 1 -and $cohort.pending -eq 3 -and $cohort.deferred -eq 1) 'deferred, repeated and earlier attempts'
$unattempted.attempt_count = $false
$newlyDeferred.attempt_count = '0'
$invalidCounts = & $measure -Records @($unattempted,$newlyDeferred)
Assert-Progress ($invalidCounts.breakdown.unverified -eq 2 -and !$invalidCounts.intake.queued_without_attempt -and
    !$invalidCounts.intake.receipts_without_recorded_attempt) 'malformed counts cannot establish zero attempts'

$conflict = New-ProgressRecord 'private-001' Accepted
$badReceipt = New-ProgressRecord 'invalid-receipt' Completed
$badReceipt.receipt.dispatch_id = 'unrelated'
$badResult = New-ProgressRecord 'invalid-result' Completed
$badResult.result.completed_at_utc = '2019-01-01T00:00:00Z'
$badPayload = New-ProgressRecord 'invalid-body' Queued
$badPayload.payload.memo = 'changed'
$spooled = New-ProgressRecord 'unconfirmed' Accepted
$spooled.authoritative = $false
$closed.administrative_closure.delivery_claimed = $true
$deferred.events = @()
$badRows = @($action,$conflict,$completed,$badReceipt,$badResult,$badPayload,$spooled,$closed,$deferred,$null)
$partial = & $measure -Records $badRows
Assert-Progress ($partial.status -ceq 'partial' -and $partial.verified -eq 1 -and $partial.completed -eq 1 -and
    $partial.breakdown.unverified -eq 8 -and $partial.breakdown.duplicate_rows -eq 1) 'missing row, invalid evidence and conflicting versions excluded'
Assert-Progress ($partial.intake.pending_with_receipt -eq 0 -and $partial.intake.pending_awaiting_receipt -eq 0 -and
    $partial.intake.queued_without_attempt -eq 0 -and $partial.intake.receipts_without_recorded_attempt -eq 1) 'intake excludes corrupt or conflicting records'
[array]::Reverse($badRows)
Assert-Progress ((& $measure -Records $badRows | ConvertTo-Json) -ceq ($partial | ConvertTo-Json)) 'order independence'
'PASS offline progress and intake counts, integrity, duplicates, deferral controls, closure, privacy and snapshot preservation.'

$cutoff = '2020-01-02T00:00:00Z'
$start = @(
    New-ProgressRecord 'old-queue' Queued
    New-ProgressRecord 'old-flight' 'Delivery Attempted' Pending
    New-ProgressRecord 'was-queued' Queued
    New-ProgressRecord 'was-accepted' Accepted
    New-ProgressRecord 'decision' 'Needs Wes'
    New-ProgressRecord 'was-blocked' Blocked
    New-ProgressRecord 'already-done' Completed
    New-ProgressRecord 'test-item' Queued
)
$start[1].created_at_utc='2020-01-01T00:30:00+00:00'
$finish = @(
    $start[0]; $start[0]; $start[1]; $start[4]; $start[6]
    New-ProgressRecord 'was-queued' Completed
    New-ProgressRecord 'was-accepted' Completed
    New-ProgressRecord 'was-blocked' Blocked
    New-ProgressRecord 'arrived' Completed
    New-ProgressRecord 'another' Queued
)
$finish[5].result.data.business_action_performed=$true
$finish[8].result.data.business_action_performed=$true
$inputBefore = @($start,$finish) | ConvertTo-Json -Depth 30
$pair = & $measure -BaselineRecords $start -Records $finish -AsOfUtc $cutoff
$c = $pair.comparison
Assert-Progress ($c.status -ceq 'available' -and $c.original_backlog -eq 6 -and $c.newly_completed -eq 2 -and
    $c.newly_completed_reporting_business_action -eq 1 -and $c.new_arrivals -eq 2 -and $c.new_arrivals_completed -eq 1) 'separate arrivals and actions'
Assert-Progress ($c.still_awaiting_receipt -eq 2 -and $c.oldest_wait_seconds -eq 86400 -and
    $c.remaining.needs_wes -eq 1 -and $c.remaining.blocked -eq 1 -and $c.remaining.queued -eq 1) 'original exceptions and waiting age'
Assert-Progress ($c.newly_received -eq 1 -and $c.longest_time_to_receipt_seconds -eq 7200) 'elapsed time to first receipt excludes prior receipts and new arrivals'
Assert-Progress ((@($start,$finish) | ConvertTo-Json -Depth 30) -ceq $inputBefore -and
    ($c | ConvertTo-Json -Depth 10) -notmatch 'old-queue|old-flight|was-|private|@|[a-f0-9]{32}') 'comparison preserves inputs and privacy'
Assert-Progress (!$report.PSObject.Properties['comparison']) 'single view remains unchanged'

$badStart = @(foreach ($id in 'missing-id','receipt','payload','creation','dispatch','collision','broken') {
    New-ProgressRecord $id Accepted
})
$badStart += @((New-ProgressRecord 'conflicting-origin' Accepted),(New-ProgressRecord 'conflicting-origin' Completed))
$badFinish = @(foreach ($id in 'receipt','payload','creation','dispatch','collision','broken','conflicting-origin') {
    New-ProgressRecord $id Completed
})
$badFinish[0].receipt.accepted_at_utc='2020-01-01T02:01:00Z'
$badFinish[1].payload.memo='modified'
$badFinish[1].payload_hash=Get-LtPayloadHash $badFinish[1]
$badFinish[1].receipt.payload_hash=$badFinish[1].payload_hash
$badFinish[2].created_at_utc='2019-12-31T23:59:59Z'
$badFinish[3].dispatch_id=$badFinish[3].receipt.dispatch_id='different'
$badFinish += New-ProgressRecord 'collision' Accepted
$badFinish[5].result.completed_at_utc='2020-01-04T00:00:00Z'
$c = (& $measure -BaselineRecords $badStart -Records $badFinish -AsOfUtc $cutoff).comparison
Assert-Progress ($c.status -ceq 'partial' -and $c.original_backlog -eq 7 -and !$c.newly_completed -and
    $c.conflicts -eq 5 -and $c.missing -eq 1 -and $c.invalid -eq 1 -and $c.baseline_unverified -eq 1 -and
    !$c.new_arrivals -and $null -eq $c.oldest_wait_seconds) 'missing, conflicting and invalid rows never counted as completed'
$c = (& $measure -BaselineRecords @() -Records @($finish[8])).comparison
Assert-Progress (!$c.original_backlog -and !$c.newly_completed -and $c.new_arrivals -eq 1) 'empty baseline'
Assert-Progress (!$c.newly_received -and $null -eq $c.longest_time_to_receipt_seconds) 'no receipt has no measured latency'
$lost = New-ProgressRecord 'old-flight' Completed
$lost.created_at_utc=$start[1].created_at_utc
$c = (& $measure -BaselineRecords @($start[1]) -Records @($lost) -AsOfUtc ([datetimeoffset]$cutoff)).comparison
Assert-Progress ($c.conflicts -eq 1 -and !$c.newly_completed) 'missing attempt history'
$closed.administrative_closure.delivery_claimed = $false
$original = New-ProgressRecord 'private-006' 'Delivery Ambiguous' DeliveryAmbiguous
$c = (& $measure -BaselineRecords @($original) -Records @($closed) -AsOfUtc $cutoff).comparison
Assert-Progress ($c.administratively_closed -eq 1 -and !$c.newly_completed) 'closure is separate from completion'
$rejected = $false
try { & $measure -Records @() -BaselineRecords $null | Out-Null } catch { $rejected = $_.Exception.Message -like 'A baseline*' }
Assert-Progress $rejected 'missing baseline is not an empty backlog'
$rejected = $false
try { & $measure -Records @() -BaselineRecords @() -AsOfUtc '2020-01-01T12:00:00' | Out-Null } catch { $rejected = $_.Exception.Message -like 'Expected an ISO*' }
Assert-Progress $rejected 'cutoff requires a timezone'
'PASS fixed cohort, arrivals, waiting age, action reports, continuity and missing evidence.'
