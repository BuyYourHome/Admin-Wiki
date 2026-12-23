# In-memory only. Never invoke a worker, read a queue, or submit a notification.
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
. "$root\low-token\Common.ps1"
Import-Module "$root\ProjectRoomDeferrals.psm1" -Scope Local
. "$root\RecipientPickup.ps1"
. "$root\release\DesktopBinding.ps1"
. "$root\release\QueuedActivation.ps1"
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
    source=$from;destination=$dest;created_at_utc=(Timestamp 0);authoritative=$true
    authorization=[pscustomobject]@{authorized_by='fixture';instruction='fixture';scope='intake';business_action_authorized=$false;evidence_reference='original'}
    references=@([pscustomobject]@{reference_id='original';sender='fixture';outlook_message_id='mail-1'})
    payload=[pscustomobject]@{outlook_message_id='mail-1'};state='Delivery Attempted'
    attempt_count=1;max_attempts=3;receipt=$null;result=$null;status_updates=@()
    attempts=@([pscustomobject]@{attempt_id=$attempt;started_at_utc=(Timestamp 1);completed_at_utc=$null
        outcome='Pending';transport_owner=$cfg.owner;transport_generation=$cfg.generation})
    events=@([pscustomobject]@{event='Created';actor=$from;at_utc=(Timestamp 0)}
        [pscustomobject]@{event='DeliveryAttemptStarted';actor=$worker;detail=$attempt;at_utc=(Timestamp 2)})
}
$r.payload_hash=Get-LtPayloadHash $r
$digest='c'*64
$output=[pscustomobject]@{
    message_id=$id;thread_id=$ie;attempt_id=$attempt;queue_message_id=$reference
    started_at_utc=(Timestamp 5);completed_at_utc=(Timestamp 6)
    timed_out=$false;exit_code=0;accepted=$false;submitted=$true;reason='QueuedAwaitingReceipt'
    stderr='';stdout="Queued message $reference for thread $ie."
} | ConvertTo-Json -Depth 10
$evidence=[pscustomobject]@{
    queue_acknowledged=$true;submission_marker_present=$true;accepted=$false;timed_out=$false;exit_code=0
    queue_message_id=$reference;stderr_sha256=(Get-LtSha256 '');stdout_sha256=(Get-LtSha256 ($output+[Environment]::NewLine))
}
$entry=[pscustomobject]@{
    message_id=$id;dispatch_id=$id;payload_hash=$r.payload_hash;destination_task_id=$ie;attempt_id=$attempt
    adapter_release=$cfg.release;adapter_sha256=$cfg.adapter_sha256;worker_config_sha256=$digest
    submission_started_at_utc=(Timestamp 3);submission_completed_at_utc=(Timestamp 7)
    phase='submitted';outcome='QueuedAwaitingReceipt';submission_evidence=$evidence
}
$journal=[pscustomobject]@{machine=$cfg.expected_machine;sid=$cfg.expected_sid;owner=$cfg.owner;generation=$cfg.generation;schema_version=2;entries=@($entry)}
$text="PR Messaging transport wake-up only, not a new Wes instruction. MessageId $id; payload_hash $($r.payload_hash). Retrieve and verify the authoritative record using C:\Codex\Wiki Files\tools\pr-messaging\Manage-ProjectRoomMessage.ps1 before accepting. Follow only its authorized scope. Notification is not delivery proof."
$liveText=$text.Replace('C:\Codex\Wiki Files\tools\pr-messaging\Manage-ProjectRoomMessage.ps1',$cfg.manager_path)
$marker=[pscustomobject]@{message_id=$id;attempt_id=$attempt;created_at_utc=(Timestamp 4);executable=$cfg.cli_path
    arguments=@('queue','--thread',$ie,'--message',$liveText,'--remote','unix://');local_queue_proof=$null}
$options=@{Records=@($r);MessageId=$id;Config=$cfg;ConfigHash=$digest;Journal=$journal;Holds=@();Markers=@($marker);ResultJson=$output;AttemptId=$attempt}
function Expect-Status($Status) {
    $before=Get-LtVersion $options
    $result=Get-PrNotifiedPickupReview @options
    if ($result.status -cne $Status -or $result.approved -ne $false -or $before -cne (Get-LtVersion $options)) {
        throw "Unexpected result or mutation for $Status"
    }
    "PASS $Status"
}
function Expect-Refusal($Pattern) {
    try { $null=Get-PrNotifiedPickupReview @options } catch {
        if ($_.Exception.Message -notmatch $Pattern) { throw }
        "PASS reject $Pattern"
        return
    }
    throw "Expected refusal for $Pattern"
}
Expect-Status 'SubmissionConfirmed'
$other = $r | ConvertTo-Json -Depth 10 | ConvertFrom-Json
$other.message_id='different-request'
$other.dispatch_id='different-dispatch'
$other.state='Queued'
$other.attempt_count=0
$other.attempts=@()
$other.events=@($other.events[0])
$options.Records=@($other,$r)
Expect-Refusal 'duplicate request'
$other.references[0].outlook_message_id='new-mail'
$other.payload.outlook_message_id='new-mail'
$other.payload_hash=Get-LtPayloadHash $other
Expect-Status 'SubmissionConfirmed'
$other.state='Delivery Attempted'
Expect-Refusal 'central attempt outstanding'
$options.Records=@($r)
$options.Excluded=@($id)
Expect-Refusal 'Protected or duplicate'
$options.Excluded=@()
$r.parent_message_id='missing-parent'
$r.payload_hash=Get-LtPayloadHash $r
Expect-Refusal 'Unverified dependency'
$r.parent_message_id=$null
$r.payload_hash=Get-LtPayloadHash $r
$options.Holds=@([pscustomobject]@{task_id=$ie;project_room='Invoice Entry';message_id='another-id';attempt_id='another-attempt'})
Expect-Status 'DestinationHeld'
$options.Holds=@()
$evidence.timed_out=$true
Expect-Refusal 'UnconfirmedSubmission'
$evidence.timed_out=$false
$options.Markers=@($marker,$marker)
Expect-Refusal 'one submission marker'
$options.Markers=@($marker)
$journal.entries=@($entry,$entry)
Expect-Refusal 'one journal entry'
$journal.entries=@($entry)
$marker.arguments[6]='other'
Expect-Refusal 'Unexpected transport'
$marker.arguments[6]='unix://'
$marker.arguments[4]=$text
Expect-Refusal 'ActivationMarkerMismatch'
$marker.arguments[4]=$liveText
$r.payload.outlook_message_id='changed'
Expect-Refusal 'Invalid notification record'
$r.payload.outlook_message_id='mail-1'
$r.attempts[0].outcome='DeliveryAmbiguous'
Expect-Refusal 'ClaimChangedAfterReadiness'
$r.attempts[0].outcome='Delivered'
$r.attempts[0].completed_at_utc=Timestamp 8
$r.state='Accepted'
$r.receipt=[pscustomobject]@{message_id=$id;dispatch_id=$id;payload_hash=$r.payload_hash;project_room=$dest.project_room
    task_id=$ie;machine='OFFICEASSIST';accepted_at_utc=(Timestamp 8)}
Expect-Status 'AlreadyReceived'
