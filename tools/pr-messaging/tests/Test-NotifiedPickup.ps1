. "$PSScriptRoot\NotifiedPickupFixture.ps1"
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
$options.AttemptId='lt-c6c8cb86d9e64488a05fbb9504ffa46a'
Expect-Refusal 'RetiredNoticeNoReplay'
$options.AttemptId='lt-785d0632b11d428481c2ba172bf04e4c'
Expect-Refusal 'RetiredNoticeNoReplay'
$options.AttemptId=$attempt
$r.dispatch_id=Get-PrRetiredRepairId
Expect-Refusal 'RetiredNoticeNoReplay'
$r.dispatch_id=Get-PrRetiredNoticeId
Expect-Refusal 'RetiredNoticeNoReplay'
$r.dispatch_id=$id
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
$options.Excluded=@($r.dispatch_id)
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
$options.AttemptId='lt-'+('3'*32)
Expect-Refusal 'Conflicting receipt'
. "$PSScriptRoot\NotifiedPickupFixture.ps1" -ToEmailMonitor
Expect-Status 'SubmissionConfirmed'
$r.payload.callback_task_thread_id=$from.task_id
$r.payload_hash=Get-LtPayloadHash $r
Expect-Refusal 'Unverified delivery package'
