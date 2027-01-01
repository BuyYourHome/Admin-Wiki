# Offline. Immutable dummy evidence, a real exclusive reservation in TEMP and
# no live Codex, scheduled task, manager, profile or queue operation.
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. "$root\low-token\Common.ps1"
. "$root\low-token\Canary.Guards.ps1"
. "$root\release\DesktopBinding.ps1"
. "$root\release\MessageSelection.ps1"
. "$root\release\LocalQueue.ps1"
. "$root\release\QueuedActivation.ps1"
# The frozen release initializes these before the adapter imports CliReview.
$script:PrHashMetrics=$script:PrIntegritySnapshot=$null
$number=0
function Confirm-Fixture([bool]$Value,$Description) {
    if (!$Value) { throw "Failed $Description" }
    $script:number++
}
function Confirm-Refusal([scriptblock]$Action,$Description) {
    $refused=$false
    try { $null=& $Action } catch { $refused=$true }
    Confirm-Fixture $refused $Description
}
$qb='01a05967-9a05-7081-a62e-616b2d8e61fd'
$em='01a03956-fe55-7f62-9c0a-17c18f763320'
$ie='01a03956-fa4f-77c1-9ab7-f709e5f1174e'
$machine=[Environment]::MachineName
if ($machine -ceq 'WES-VIDEOEDITOR') { $task=$qb;$room='Quickbooks' }
elseif ($machine -ceq 'OFFICEASSIST') { $task=$em;$room='Email Monitor' }
else { throw 'Only offline test on a pinned machine' }
$dir=Join-Path ([IO.Path]::GetTempPath()) ('pr-open-'+[guid]::NewGuid().ToString('N'))
$pin=[pscustomobject]@{task_id=$task;machine=$machine;project_room=$room}
$id='sample-message'
$attempt='lt-'+('4'*32)
$refId='11111111-2222-4333-8444-555555555555'
$cfg=[pscustomobject]@{
    release='fixture';adapter_kind='CodexQueue';expected_machine=$machine;dispatcher_task_id='dispatcher'
    owner='owner';generation='fixture';destinations=@($pin);local_queue_task_id=$task
    manager_path='fixture-manager';cli_path='fixture-cli';adapter_sha256='a'*64;state_directory=$dir
    queued_receipt_warning_seconds=600
}
$now=[datetime]::UtcNow
function Stamp($Seconds) { $now.AddSeconds(-$Seconds).ToString('o') }
$source=[pscustomobject]@{project_room='Fixture';task_id='22222222-2222-4333-8444-555555555555';machine='fixture'}
$record=[pscustomobject]@{
    message_id=$id;dispatch_id='dispatch-fixture';message_type='request';source=$source;destination=$pin
    parent_message_id=$null;attempts=@();attempt_count=0;receipt=$null;result=$null;authoritative=$true
    payload=[pscustomobject]@{sample='fixture'};authorization=@{authorized_by='Fixture';instruction='Fixture'}
    references=@();state='Queued';payload_hash=''
}
$record.payload_hash=Get-LtPayloadHash $record
$digest='c'*64
$script:hostDigest='b'*64
$script:changeAfterReservation=$false
function Get-PrActivationHost {
    if ($script:changeAfterReservation -and (Test-Path -LiteralPath $script:guard -PathType Leaf)) {
        $script:changedHostReads++
        return 'e'*64
    }
    $script:hostDigest
}
function Test-LtHeld { [bool]$args[0] }
function Invoke-Manager($Action,$Extra) {
    if ($Action -cne 'Get' -or $Extra.MessageId -cne $id -or $Extra.Count -ne 1) { throw 'Expected a single read' }
    $script:gets++
    return $script:freshRecord
}
function Open-PrActivationCli { [pscustomobject]@{file=[IO.MemoryStream]::new()} }
function Invoke-PrLocalThreadLink($ThreadId) {
    if ($ThreadId -cne $task -or !(Test-Path -LiteralPath $guard -PathType Leaf)) { throw 'No durable reservation' }
    $script:opens++
    if ($script:failOpen) { throw 'Simulated launch timeout' }
    return $true
}
function Get-PrActivationProof($Config,$Record,$Verified,$Entry,$Checks) {
    $roomProof=Get-PrLocalQueueProof $Config $Record $Verified -Claimed
    Get-PrAttemptReadinessProof $roomProof $Record $Entry.attempt_id $Checks.digest
}
function Invoke-Probe {
    Invoke-PrQueuedActivation $cfg $entry $checks { $script:left }
}
function Invoke-SharedProbe {
    Invoke-PrAcknowledgedActivation $cfg $entry $record $freshRecord $proof { $script:left } {
        $script:rechecks++
        $proof
    }
}
function Confirm-Status($Expected) {
    $actual=Invoke-Probe
    Confirm-Fixture ($actual -ceq $Expected) "expected $Expected got $actual"
}
$default=[pscustomobject]@{expected_machine=$machine}
Confirm-Fixture (!(Test-PrLocalQueueRoute $default $record)) 'default proxy'
foreach ($pair in @(@('OFFICEASSIST',$em),@('WES-VIDEOEDITOR',$qb))) {
    $testCfg=[pscustomobject]@{expected_machine=$pair[0];local_queue_task_id=$pair[1]}
    $testRecord=[pscustomobject]@{destination=@{task_id=$pair[1]}}
    Confirm-Fixture (Test-PrLocalQueueRoute $testCfg $testRecord) 'selected task'
    $testRecord.destination.task_id=$ie
    Confirm-Fixture (!(Test-PrLocalQueueRoute $testCfg $testRecord)) 'Invoice Entry excluded'
    $testCfg.local_queue_task_id=$ie
    Confirm-Refusal { Test-PrLocalQueueRoute $testCfg $testRecord } 'cannot configure Invoice Entry'
}
$pre=& { Set-StrictMode -Version 2; Get-PrLocalQueueProof $cfg $record $null }
$proof=Get-PrAttemptReadinessProof $pre $record $attempt $digest
$pass=@{opened=@{};deferred=@{};controlUnavailable=$true}
$source.project_room='Email Monitor'
$decision=Get-PrWorkerReadiness $cfg $record @{byId=@{$id=$record};conflicts=@{}} $pass {300000}
Confirm-Fixture ($decision -ceq 'LocalQueueRequiresObservedIdle' -and !$pass.deferred.Count) 'independent route policy still evaluated after missing control'
$source.project_room='Fixture'
foreach ($case in @(@('source','project_room','Email Monitor'),@('source','task_id',$em),
    @('record','parent_message_id','parent'),@('record','attempt_count',1),@('record','receipt',$true))) {
    $item=if ($case[0] -eq 'record') { $record } else { $source }
    $key=$case[1];$save=$item.$key;$item.$key=$case[2]
    Confirm-Refusal { Get-PrLocalQueueProof $cfg $record $null } "excluded $key"
    $item.$key=$save
}
$record.attempts=@([pscustomobject]@{attempt_id=$attempt;started_at_utc=Stamp 100;completed_at_utc=$null
    outcome='Pending';transport_owner='owner';transport_generation='fixture'})
$record.attempt_count=1;$record.state='Delivery Attempted'
& { Set-StrictMode -Version 2; Assert-PrLocalQueueProof $cfg $record $null $attempt $digest $proof }
Confirm-Refusal { Assert-PrLocalQueueProof $cfg $record $null $attempt ('0'*64) $proof } 'config changed'
Confirm-Refusal { Assert-PrLocalQueueProof $cfg $record $null ('lt-'+('5'*32)) $digest $proof } 'different attempt'
$entry=[pscustomobject]@{message_id=$id;attempt_id=$attempt;phase='submitted';outcome='QueuedAwaitingReceipt'
    payload_hash=$record.payload_hash;dispatch_id=$record.dispatch_id;destination_task_id=$task
    adapter_release=$cfg.release;adapter_sha256=$cfg.adapter_sha256;worker_config_sha256=$digest
    submission_started_at_utc=Stamp 90;submission_completed_at_utc=Stamp 70
    submission_evidence=[pscustomobject]@{timed_out=$false;accepted=$false;exit_code=0
        queue_message_id=$refId;queue_acknowledged=$true;submission_marker_present=$true}}
$checks=@{index=@{byId=@{$id=$record};conflicts=@{}};unknown=@{};destinations=@{$task=@($id)};holds=@();digest=$digest}
$notice="PR Messaging transport wake-up only, not a new Wes instruction. MessageId $id; payload_hash $($record.payload_hash). Retrieve and verify the authoritative record using fixture-manager before accepting. Follow only its authorized scope. Notification is not delivery proof."
$marker=[pscustomobject]@{message_id=$id;attempt_id=$attempt;executable=$cfg.cli_path;created_at_utc=Stamp 85
    arguments=@('queue','--thread',$task,'--message',$notice);local_queue_proof=$proof}
$result=[pscustomobject]@{message_id=$id;attempt_id=$attempt;thread_id=$task;queue_message_id=$refId
    submitted=$true;accepted=$false;timed_out=$false;exit_code=0;stdout="Queued message $refId for thread $task."
    stderr='';reason='QueuedAwaitingReceipt';started_at_utc=Stamp 83;completed_at_utc=Stamp 78}
function Assert-PrActivationBindings($Config,$Record,$Entry,$Checks) {
    Assert-PrQueuedEvidence $Config $Record $Entry $script:marker $script:result
    return $script:marker.local_queue_proof
}
$left=300000;$opens=0;$gets=0;$failOpen=$false
$freshRecord=$record.PSObject.Copy()
$guard=Join-Path $dir "activation-$attempt.json"
$null=New-Item -ItemType Directory -Path $dir
$saved=Join-Path $dir 'cli.json'
try {
    New-LtCanarySubmissionMarker $saved $result
    $ev=[pscustomobject]@{stderr_sha256=(Get-LtSha256 '');stdout_sha256=(Get-LtSha256 (($result|ConvertTo-Json -Depth 10)+[Environment]::NewLine))}
    $answer=Read-PrActivationResult $saved $ev
    Confirm-Fixture ($answer.queue_message_id -ceq $refId) 'retained output digest'
    $ev.stderr_sha256=Get-LtSha256 'warning'
    Confirm-Refusal { Read-PrActivationResult $saved $ev } 'adapter warning'
    $ev.stderr_sha256=Get-LtSha256 ''
    $ev.stdout_sha256='0'*64
    Confirm-Refusal { Read-PrActivationResult $saved $ev } 'different adapter result'
    & { Set-StrictMode -Version 2; Assert-PrQueuedTarget $cfg $record $entry $checks }
    # Exercise the common last gate directly, without the local route's earlier checks.
    $rechecks=0
    foreach ($case in @(@($entry.submission_evidence,'queue_message_id',($refId+'/other')),
        @($entry.submission_evidence,'queue_acknowledged','true'),@($entry.submission_evidence,'timed_out',$true),
        @($entry.submission_evidence,'accepted',$true),@($entry.submission_evidence,'exit_code',1),
        @($entry,'outcome','SubmissionUncertain'),@($entry,'dispatch_id','different'),
        @($entry,'destination_task_id',$ie),@($cfg,'dispatcher_task_id',$task))) {
        $item=$case[0];$key=$case[1];$save=$item.$key;$item.$key=$case[2]
        $failure=$null
        try { $null=Invoke-SharedProbe } catch { $failure=$_.Exception.Message }
        $item.$key=$save
        Confirm-Fixture ($failure -ceq 'UnconfirmedSubmission') "shared gate refused $key"
    }
    Confirm-Fixture (!$rechecks -and !$opens -and !(Test-Path -LiteralPath $guard)) 'no reservation for suspect evidence'
    $entry.submission_evidence.queue_message_id='33333333-2222-4333-8444-555555555555'
    Confirm-Status 'UnconfirmedSubmission'
    $entry.submission_evidence.queue_message_id=$refId
    foreach ($case in @(@($entry.submission_evidence,'timed_out',$true),@($entry.submission_evidence,'queue_acknowledged',$false),
        @($entry.submission_evidence,'submission_marker_present',$false),@($result,'exit_code',$null),@($result,'timed_out','false'),
        @($result,'queue_message_id','wrong'),@($result,'stderr','warning'),@($result,'stdout','wrong'),@($marker,'attempt_id','wrong'),
        @($marker,'executable','alternate'),@($entry,'adapter_release','prior'),@($record,'receipt',$true),@($record,'result',$true),
        @($entry,'outcome','SubmissionUncertain'),@($record,'state','Delivery Ambiguous'),@($record.attempts[0],'outcome','Delivered'))) {
        $item=$case[0];$key=$case[1];$save=$item.$key;$item.$key=$case[2]
        Confirm-Fixture ((Invoke-Probe) -cne 'ActivationRequested') "blocked $key"
        $item.$key=$save
    }
    $marker.arguments[4]='alternate';Confirm-Status 'ActivationMarkerMismatch';$marker.arguments[4]=$notice
    $checks.holds=@('hold');Confirm-Status 'QueuedActivationExcluded';$checks.holds=@()
    $checks.unknown[$task]=$true;Confirm-Status 'QueuedActivationExcluded';$checks.unknown.Clear()
    $checks.index.conflicts[$id]=$true;Confirm-Status 'QueuedActivationExcluded';$checks.index.conflicts.Clear()
    $checks.destinations[$task]=@($id,'another');Confirm-Status 'QueuedActivationExcluded';$checks.destinations[$task]=@($id)
    $left=5000;Confirm-Status 'InsufficientBudget';$left=300000
    $record.attempts[0].started_at_utc=Stamp 601;Confirm-Status 'OutsideActivationWindow';$record.attempts[0].started_at_utc=Stamp 100
    $entry.submission_completed_at_utc=Stamp 2;Confirm-Status 'OutsideActivationWindow';$entry.submission_completed_at_utc=Stamp 70
    $hostDigest='e'*64;Confirm-Status 'ActivationHostChanged';$hostDigest='b'*64
    Confirm-Fixture ($opens -eq 0 -and $gets -eq 0 -and !(Test-Path -LiteralPath $guard)) 'excluded without calls'
    $freshRecord.receipt=$true;Confirm-Status 'ActivationEvidenceUnverified';$freshRecord.receipt=$null
    Confirm-Fixture ($opens -eq 0 -and $gets -eq 1 -and !(Test-Path -LiteralPath $guard)) 'late receipt'
    $freshRecord.state='Accepted';$freshRecord.receipt=[pscustomobject]@{task_id=$task;message_id=$id}
    Confirm-Status 'ActivationEvidenceUnverified'
    $freshRecord=$record.PSObject.Copy()
    $freshRecord.attempts=@($record.attempts[0].PSObject.Copy())
    $freshRecord.attempts[0].attempt_id='lt-'+('5'*32)
    Confirm-Status 'ActivationEvidenceUnverified'
    $freshRecord.attempts[0].attempt_id=$attempt
    $freshRecord.attempts[0].started_at_utc=Stamp 101
    Confirm-Status 'ActivationDeferred'
    Confirm-Fixture (!$opens -and $gets -eq 4 -and !(Test-Path -LiteralPath $guard)) 'late acceptance or fresh claim drift'
    $freshRecord=$record.PSObject.Copy()
    Confirm-Status 'ActivationRequested'
    Confirm-Status 'ActivationAlreadyReserved'
    Confirm-Fixture ($opens -eq 1 -and $gets -eq 5) 'one launch across polls'
    $reservation=Get-Content -LiteralPath $guard -Raw | ConvertFrom-Json
    Confirm-Fixture ($reservation.message_id -ceq $id -and $reservation.dispatch_id -ceq $record.dispatch_id -and
        $reservation.attempt_id -ceq $attempt -and $reservation.thread_id -ceq $task -and
        $reservation.queue_message_id -ceq $refId -and $reservation.payload_hash -ceq $record.payload_hash -and
        $reservation.local_queue_proof -ceq $proof) 'reservation identifies the original wake'
    Confirm-Refusal { New-LtCanarySubmissionMarker $guard @{} } 'exclusive create'
    $dir2=Join-Path $dir 'independent-fixture'
    $null=New-Item -ItemType Directory -Path $dir2
    $cfg.state_directory=$dir2;$guard=Join-Path $dir2 "activation-$attempt.json"
    $failOpen=$true;Confirm-Status 'ActivationUnconfirmed';Confirm-Status 'ActivationAlreadyReserved'
    Confirm-Fixture ($opens -eq 2 -and $gets -eq 6 -and $record.state -ceq 'Delivery Attempted') 'uncertain launch consumes reservation'
    $dir3=Join-Path $dir 'host-change'
    $null=New-Item -ItemType Directory -Path $dir3
    $cfg.state_directory=$dir3;$guard=Join-Path $dir3 "activation-$attempt.json"
    $failOpen=$false;$changeAfterReservation=$true;$changedHostReads=0
    Confirm-Status 'ActivationReservationUnused'
    $changeAfterReservation=$false
    Confirm-Status 'ActivationAlreadyReserved'
    Confirm-Fixture ((Invoke-SharedProbe) -ceq 'ActivationAlreadyReserved') 'shared gate honors spent reservation'
    Confirm-Fixture ($changedHostReads -eq 1 -and !$rechecks -and $opens -eq 2 -and $gets -eq 7 -and
        (Test-Path -LiteralPath $guard -PathType Leaf)) 'host changed after reservation, never reopened'
    "PASS $number offline local queue and activation checks"
} finally {
    if (Test-Path -LiteralPath $saved) { [IO.File]::Delete($saved) }
    foreach ($path in @((Join-Path $dir 'host-change'),(Join-Path $dir 'independent-fixture'),$dir)) {
        if (Test-Path -LiteralPath $path) {
            $file=Join-Path $path "activation-$attempt.json"
            if (Test-Path -LiteralPath $file) { [IO.File]::Delete($file) }
            [IO.Directory]::Delete($path)
        }
    }
}
