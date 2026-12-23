# Build a synthetic record in memory. No network or worker calls.
param([switch]$ToEmailMonitor)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. "$root\low-token\Common.ps1"
Import-Module "$root\ProjectRoomDeferrals.psm1" -Scope Local
. "$root\RecipientPickup.ps1"
. "$root\release\DesktopBinding.ps1"
. "$root\release\QueuedActivation.ps1"
. "$root\release\WorkerPickup.ps1"
. "$root\release\NotifiedPickup.ps1"

$rooms=Get-PrPickupRooms
$ie=$rooms['Invoice Entry']
$dispatcher='01a09d84-a309-7591-a790-e770fcb53dee'
$id='sample-incoming'
$attempt='lt-'+('4'*32)
$reference='11111111-2222-4333-8444-555555555555'
$cfg=[pscustomobject]@{
    expected_machine='OFFICEASSIST'; expected_sid='fixture-sid'; dispatcher_task_id=$dispatcher
    owner='low-token-officeassist'; generation='0.4.0'; release='fixture'
    adapter_kind='CodexQueue'; adapter_sha256='a'*64; cli_path='fixture-cli'
    manager_path='fixture-bundle\manager.ps1'
}
function Timestamp([int]$Second) { '2026-01-01T00:00:{0:D2}.0000000Z' -f $Second }
$from=[pscustomobject]@{machine='OFFICEASSIST';task_id=$rooms['Email Monitor'];project_room='Email Monitor'}
$dest=[pscustomobject]@{machine='OFFICEASSIST';task_id=$ie;project_room='Invoice Entry'}
$worker=[pscustomobject]@{machine='OFFICEASSIST';task_id=$dispatcher;project_room='PR Messaging Dispatcher'}
$r=[pscustomobject]@{
    schema_version=1;message_id=$id;dispatch_id=$id;payload_hash='';message_type='request';parent_message_id=$null
    updated_at_utc=(Timestamp 2);source=$from;destination=$dest;created_at_utc=(Timestamp 0);authoritative=$true
    authorization=[pscustomobject]@{authorized_by='fixture';instruction='fixture';scope='intake';business_action_authorized=$false;evidence_reference='original'}
    references=@([pscustomobject]@{reference_id='original';sender='fixture';outlook_message_id='mail-1'})
    payload=[pscustomobject]@{outlook_message_id='mail-1'};state='Delivery Attempted'
    attempt_count=1;max_attempts=3;receipt=$null;result=$null;status_updates=@()
    attempts=@([pscustomobject]@{attempt_id=$attempt;started_at_utc=(Timestamp 1);completed_at_utc=$null
        outcome='Pending';detail=$null;transport_owner=$cfg.owner;transport_generation=$cfg.generation})
    events=@([pscustomobject]@{event='Created';actor=$from;at_utc=(Timestamp 0)}
        [pscustomobject]@{event='DeliveryAttemptStarted';actor=$worker;detail=$attempt;at_utc=(Timestamp 2)})
}
if ($ToEmailMonitor) {
    $r.source=$dest
    $r.destination=$from
    $r.events[0].actor=$dest
    $r.payload=[pscustomobject]@{delivery_request_id='delivery-sample';originating_project_room='Invoice Entry'
        originating_task_thread_id=$dest.task_id;callback_project_room='Invoice Entry';callback_task_thread_id=$dest.task_id}
}
$target=$r.destination.task_id
$r.payload_hash=Get-LtPayloadHash $r
$digest='c'*64
$output=[pscustomobject]@{
    message_id=$id;thread_id=$target;attempt_id=$attempt;queue_message_id=$reference
    started_at_utc=(Timestamp 5);completed_at_utc=(Timestamp 6)
    timed_out=$false;exit_code=0;accepted=$false;submitted=$true;reason='QueuedAwaitingReceipt'
    stderr='';stdout="Queued message $reference for thread $target."
} | ConvertTo-Json -Depth 10
$evidence=[pscustomobject]@{
    queue_acknowledged=$true;submission_marker_present=$true;accepted=$false;timed_out=$false;exit_code=0
    queue_message_id=$reference;stderr_sha256=(Get-LtSha256 '');stdout_sha256=(Get-LtSha256 ($output+[Environment]::NewLine))
}
$entry=[pscustomobject]@{
    message_id=$id;dispatch_id=$id;payload_hash=$r.payload_hash;destination_task_id=$target;attempt_id=$attempt
    adapter_release=$cfg.release;adapter_sha256=$cfg.adapter_sha256;worker_config_sha256=$digest
    submission_started_at_utc=(Timestamp 3);submission_completed_at_utc=(Timestamp 7)
    phase='submitted';outcome='QueuedAwaitingReceipt';submission_evidence=$evidence
}
$journal=[pscustomobject]@{machine=$cfg.expected_machine;sid=$cfg.expected_sid;owner=$cfg.owner;generation=$cfg.generation;schema_version=2;entries=@($entry)}
$text="PR Messaging transport wake-up only, not a new Wes instruction. MessageId $id; payload_hash $($r.payload_hash). Retrieve and verify the authoritative record using C:\Codex\Wiki Files\tools\pr-messaging\Manage-ProjectRoomMessage.ps1 before accepting. Follow only its authorized scope. Notification is not delivery proof."
$liveText=$text.Replace('C:\Codex\Wiki Files\tools\pr-messaging\Manage-ProjectRoomMessage.ps1',$cfg.manager_path)
$marker=[pscustomobject]@{message_id=$id;attempt_id=$attempt;created_at_utc=(Timestamp 4);executable=$cfg.cli_path
    arguments=@('queue','--thread',$target,'--message',$liveText,'--remote','unix://');local_queue_proof=$null}
$options=@{Records=@($r);MessageId=$id;Config=$cfg;ConfigHash=$digest;Journal=$journal;Holds=@();Markers=@($marker);ResultJson=$output;AttemptId=$attempt}
