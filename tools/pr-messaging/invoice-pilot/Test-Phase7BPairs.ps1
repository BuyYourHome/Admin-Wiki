#requires -Version 5.1
# Offline contract tests for two independent source/recipient pairs.
[CmdletBinding()]
param([string]$Media)
$ErrorActionPreference='Stop'
if ($MyInvocation.InvocationName -eq '.') { throw 'Run as a dedicated test script.' }
. (Join-Path $PSScriptRoot 'Test-Phase7BHold.ps1') -Media $Media

$first=New-FixtureRecord 'test-pair-a-001' (New-FixtureRoute 'Fixture recipient A') (New-FixtureRoute 'Fixture source A')
$second=New-FixtureRecord 'test-pair-b-001' (New-FixtureRoute 'Fixture recipient B') (New-FixtureRoute 'Fixture source B')
$cfg=@{destinations=@($first.destination,$second.destination)}
$journal=@{entries=@()}
$root=Join-Path $PSScriptRoot ('phase7b-'+[guid]::NewGuid().ToString('N')+'.tmp')
$markerDir=Join-Path $root 'submissions'
$created=[Collections.Generic.List[string]]::new()
Assert-LtUnder $root ([IO.Path]::GetPathRoot($root))
$null=New-Item -Path $root -ItemType Directory
try {
    $null=New-Item -Path $markerDir -ItemType Directory
    foreach ($record in $first,$second) {
        $other=if ($record -eq $first) { $second } else { $first }
        $task=$record.destination.task_id
        $wrong=$record.destination.PSObject.Copy()
        $wrong.task_id=$other.destination.task_id
        if (!(Test-LtPinnedDestination $cfg $record.destination) -or (Test-LtPinnedDestination $cfg $wrong)) {
            throw 'Cross-room pin mismatch'
        }

        $attempt='lt-'+[guid]::NewGuid().ToString('N')
        $binding=@{message_id=$record.message_id;task_id=$task;attempt_id=$attempt;payload_hash=$record.payload_hash}
        $entry=New-FixtureEntry $binding 'claimed' $null
        # The second pair can proceed even while the first pair's local entry remains open.
        Assert-LtJournalDestination $journal $attempt $task
        $journal.entries+=@($entry)
        Assert-Blocked 'DestinationOutstanding' { Assert-LtJournalDestination $journal ('lt-'+[guid]::NewGuid().ToString('N')) $task }
        if ($null -ne (Get-LtSubmissionConflict $root $entry)) { throw 'Unexpected pre-submission evidence' }
        Write-FixtureMarker $binding $record.payload_hash
        if ((Get-LtSubmissionConflict $root $entry) -cne 'SubmissionMarkerConflict') { throw 'Replay allowed' }

        $ack=@{submitted=$true;accepted=$false;thread_id=$task;attempt_id=$attempt;message_id=$record.message_id
            queue_message_id=[guid]::NewGuid().ToString()}
        $reply=@{timed_out=$false;exit_code=0;stdout=($ack | ConvertTo-Json -Compress)}
        if (!(Test-LtQueueAcknowledgment $reply $record.message_id $task $attempt) -or
            (Test-LtQueueAcknowledgment $reply $other.message_id $task $attempt) -or
            (Test-LtQueueAcknowledgment $reply $record.message_id $other.destination.task_id $attempt) -or
            (Test-LtQueueAcknowledgment $reply $record.message_id $task 'lt-wrong')) { throw 'Queue reference binding' }
        $record.state='Accepted'
        $record.receipt=[pscustomobject]@{
            project_room=$record.destination.project_room;task_id=$task;machine=$record.destination.machine
            accepted_at_utc='2026-01-01T00:00:00Z';message_id=$record.message_id
            dispatch_id=$record.dispatch_id;payload_hash=$record.payload_hash
        }
        if (!(Test-LtAcceptedNotification $record) -or (Test-LtCompleted $record)) { throw 'Acceptance classification' }
        $record.state='Completed'
        $record.result=@{machine=$record.destination.machine;state='Completed';completed_at_utc='2026-01-01T00:00:01Z'}
        if (!(Test-LtCompleted $record)) { throw 'Bound receipt rejected' }
        $record.receipt.payload_hash=$other.payload_hash
        if (Test-LtCompleted $record) { throw 'Cross-pair receipt accepted' }
        $record.receipt.payload_hash=$record.payload_hash
    }
    foreach ($entry in $journal.entries) {
        Assert-Blocked 'DestinationOutstanding' { Assert-LtJournalDestination $journal 'lt-next' $entry.destination_task_id }
        $entry.phase='closed'
        Assert-LtJournalDestination $journal 'lt-next' $entry.destination_task_id
    }
} finally {
    foreach ($file in $created) { Assert-LtUnder $file $root; [IO.File]::Delete($file) }
    Assert-LtUnder $markerDir $root
    if ([IO.Directory]::Exists($markerDir)) { [IO.Directory]::Delete($markerDir) }
    [IO.Directory]::Delete($root)
}
'PASS Two independent offline pairs. Wrong targets, mixed receipts and duplicate attempts rejected. Same-room attempts wait for journal closure.'
