# Development fixtures only. No queue, worker, Codex, Desktop or scheduler calls.
$ErrorActionPreference = 'Stop'
$tools = Split-Path -Parent $PSScriptRoot
. "$tools\low-token\Common.ps1"
Import-Module "$tools\ProjectRoomDeferrals.psm1" -Scope Local
. "$tools\RecipientPickup.ps1"
foreach ($part in 'MessageSelection','WorkerPickup','DesktopProject','RecipientReadiness','RecipientObserver','DispatchReadiness') {
    . "$tools\release\$part.ps1"
}
# Use the same conflict check for the second pre-observation gate as the
# in-memory worker. The release builder asserts the same single replacement.
$dispatchBody=(Get-Command Get-PrDispatchReadiness).ScriptBlock.ToString()
Set-Item -Path Function:Get-PrDispatchReadiness -Value ([scriptblock]::Create(
    $dispatchBody.Replace('Get-PrConflictReason $Record $Index','Get-PrPickupConflictReason $Record $Index')))
function Assert-Case($Ok,$Label) {
    if (!$Ok) { throw "Worker pickup failed $Label" }
    "PASS $Label"
}
function Assert-Stop([scriptblock]$Action,$Reason) {
    try { $null = & $Action } catch {
        if ($_.Exception.Message -ceq $Reason) { "PASS $Reason"; return }
        throw
    }
    throw "Expected refusal $Reason"
}

$rooms = Get-PrPickupRooms
$em = [pscustomobject]@{project_room='Email Monitor';task_id=$rooms['Email Monitor'];machine='OFFICEASSIST'}
$ie = [pscustomobject]@{project_room='Invoice Entry';task_id=$rooms['Invoice Entry'];machine='OFFICEASSIST'}
$cfg = [pscustomobject]@{
    expected_machine='OFFICEASSIST';expected_sid='fixture';owner='low-token-officeassist';generation='0.4.0'
    dispatcher_task_id='01a09d84-a309-7591-a790-e770fcb53dee';destinations=@($em,$ie);adapter_kind='CodexQueue'
    release='fixture';adapter_sha256='a'*64;hold_register_sha256=$null;state_directory=$null
}
$client = [pscustomobject]@{machine='OFFICEASSIST';registrations=@($ie,$em)}
$manifests = @(foreach ($room in $em,$ie) {
    [pscustomobject]@{
        project_room=$room.project_room;task_id=$room.task_id;execution_machine='OFFICEASSIST'
        dispatchable=$true;messaging_readiness=[pscustomobject]@{status='ready'}
        accepted_message_types=@('request','decision','result')
    }
})
$journal = [pscustomobject]@{machine='OFFICEASSIST';sid='fixture';owner=$cfg.owner;generation=$cfg.generation;schema_version=2;entries=@()}
$proof = @{Journal=$journal;Holds=@();Markers=@();ConfigHash='b'*64}
function Set-FixtureHoldHash {
    $cfg.hold_register_sha256 = Get-LtSha256 (([ordered]@{schema_version=1;holds=$proof.Holds}) | ConvertTo-Json -Depth 5 -Compress)
}
function New-Delivery($Id,$Second,$Mail,[switch]$Return) {
    $from,$to = if ($Return) { $ie,$em } else { $em,$ie }
    $time = '2026-01-01T00:00:{0:D2}.0000000Z' -f $Second
    $body = [ordered]@{outlook_message_id=$Mail;outlook_link='unavailable'}
    if ($Return) {
        $body.delivery_request_id = 'delivery-'+$Id
        $body.originating_project_room = $ie.project_room
        $body.originating_task_thread_id = $ie.task_id
        $body.callback_project_room = $ie.project_room
        $body.callback_task_thread_id = $ie.task_id
    }
    $record = [pscustomobject]@{
        schema_version=1;message_id=$Id;dispatch_id=$Id;payload_hash='';message_type='request';parent_message_id=$null
        source=$from;destination=$to;created_at_utc=$time;authoritative=$true
        authorization=[pscustomobject]@{authorized_by='fixture';instruction='fixture';scope='intake';business_action_authorized=$false;evidence_reference='ref'}
        references=@([pscustomobject]@{reference_id='ref';sender='fixture';outlook_message_id=$Mail})
        payload=[pscustomobject]$body;state='Queued';attempt_count=0;max_attempts=3;receipt=$null;result=$null
        status_updates=@();attempts=@();events=@([pscustomobject]@{event='Created';actor=$from;at_utc=$time})
    }
    $record.payload_hash = Get-LtPayloadHash $record
    $record
}
function New-Plan($Row) {
    [pscustomobject]@{
        phase='planned';message_id=$Row.message_id;dispatch_id=$Row.dispatch_id;payload_hash=$Row.payload_hash
        attempt_id='lt-'+[guid]::NewGuid().ToString('N');destination_task_id=$Row.destination.task_id
        adapter_release=$cfg.release;adapter_sha256=$cfg.adapter_sha256;worker_config_sha256=$proof.ConfigHash
        submission_evidence=$null;submission_started_at_utc=$null;submission_completed_at_utc=$null;outcome=$null
    }
}

# In-process observer stands in for an already authenticated Desktop channel.
$stats = @{busy=$null;unloaded=$null;opens=0;reads=0;pending=$null}
$desktop = @{
    session_id='fixture'
    pins=@(foreach ($room in $em,$ie) {
        [pscustomobject]@{machine='OFFICEASSIST';project_room=$room.project_room;task_id=$room.task_id
            project_id='3750c6a8-356e-41b1-b3af-3bdcec5543c3';workspace='C:\Codex\Wiki Files'}
    })
    verify_room={
        param($id,$budget,$session)
        $stats.reads++
        $pin = $desktop.pins | Where-Object task_id -CEQ $id
        [pscustomobject]@{task_id=$id;project_room=$pin.project_room;machine=$pin.machine;workspace=$pin.workspace
            project_id=$pin.project_id;archived=$false;session_id=$session;total_turns=0;completed_turns=0
            active_turns=[int]($id -ceq $stats.busy);latest_turn_id=$null;history_complete=$true;history_sha256='a'*64}
    }
    exchange={
        param($req,$budget,$session)
        $id = $req.params.threadId
        $answer = if ($req.method -ceq 'thread/read') {
            $runtime = if ($id -ceq $stats.unloaded) { 'notLoaded' } else { 'idle' }
            [pscustomobject]@{thread=[pscustomobject]@{id=$id;cwd='C:\Codex\Wiki Files';status=[pscustomobject]@{type=$runtime}}}
        } elseif ($req.method -ceq 'thread/queue/list') {
            [pscustomobject]@{data=@(if ($id -ceq $stats.pending) { 'existing' });nextCursor=$null}
        } else { throw 'ReadOnlyFixture' }
        [pscustomobject]@{id=$req.id;session_id=$session;result=$answer}
    }
    open={
        param($target)
        if ($target.task_id -cne $stats.unloaded) { throw 'WrongFixture' }
        $stats.opens++
        $stats.unloaded=$null
        $true
    }
}
function Select-One([object[]]$Rows) {
    $index = New-PrWorkerPickupIndex -Records $Rows @proof
    $holds = Get-LtDestinationHoldIndex $Rows
    $tick = @{deferred=@{};opened=@{}}
    foreach ($row in (Get-LtOrderedCandidates $Rows)) {
        $reason = Test-LtRecord $row $client $manifests 'OFFICEASSIST' 'Live' $null $Rows $null $holds
        if ($reason -ceq 'Eligible') { $reason = Get-PrWorkerPickupReason $row $index $cfg $client $manifests }
        if ($reason -ceq 'Eligible') { $reason = Get-PrDispatchReadiness $reason $row $index $tick $desktop { 355000 } }
        if ($reason -ceq 'Eligible') { return $row.message_id }
    }
}
function Get-ClaimCheck($Record,[object[]]$Rows) {
    $index = New-PrWorkerPickupIndex -Records $Rows @proof -PlannedAttemptId $plan.attempt_id
    Get-PrWorkerPickupReason $Record $index $cfg $client $manifests
}

$machine = $env:COMPUTERNAME
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('worker-pickup-'+[guid]::NewGuid().ToString('N'))
try {
    $env:COMPUTERNAME = 'OFFICEASSIST'
    Set-FixtureHoldHash
    $one = New-Delivery 'first-id' 1 'mail-one'
    $two = New-Delivery 'second-id' 2 'mail-two'
    $back = New-Delivery 'return-id' 0 'mail-back' -Return
    $shadow = New-Delivery 'former-id' 3 'mail-two'
    $shadow.destination=$ie.PSObject.Copy()
    $shadow.destination.task_id=[guid]::NewGuid().ToString()
    $shadow.payload_hash=Get-LtPayloadHash $shadow
    Assert-Case (!(Select-One @()) -and !$stats.reads -and !$stats.opens) 'empty pass makes no Desktop requests'
    $retiredId = Get-PrRetiredNoticeId
    $stale = New-Delivery $retiredId 3 'old-notice'
    $alias = New-Delivery 'dispatch-alias' 4 'different-mail'
    $alias.dispatch_id=$retiredId
    $linked = New-Delivery 'linked-request' 5 'source-correction'
    $linked.payload | Add-Member source_message_id $retiredId
    $linked.payload_hash=Get-LtPayloadHash $linked
    Assert-Case (!(Select-One @($stale,$alias,$linked)) -and !$stats.reads) 'retired notice, reused dispatch and dependency never reach Desktop'
    Assert-Stop { New-PrWorkerPickupIndex -Records @($one) @proof -PlannedAttemptId 'lt-785d0632b11d428481c2ba172bf04e4c' } 'ReservedWorkerAttempt'
    Assert-Stop { New-PrWorkerPickupIndex -Records @($one) @proof -PlannedAttemptId 'lt-c6c8cb86d9e64488a05fbb9504ffa46a' } 'ReservedWorkerAttempt'
    $repair = New-Delivery (Get-PrRetiredRepairId) 4 'old-doc-scan'
    $dependent = New-Delivery 'dependent-request' 5 'doc-scan-correction'
    $dependent.payload | Add-Member source_message_id $repair.message_id
    $dependent.payload_hash=Get-LtPayloadHash $dependent
    Assert-Case (!(Select-One @($repair,$dependent)) -and !$stats.reads) 'retired repair and its dependency never reach Desktop'
    $stats.busy=$ie.task_id
    Assert-Case (!(Select-One @($one,$two)) -and $stats.reads -eq 1 -and !$stats.opens) 'busy room deferred once, no opening'
    Assert-Case ((Select-One @($one,$two,$back)) -ceq $back.message_id) 'independent reverse route survives busy recipient'
    $stats.busy=$null
    $stats.pending=$ie.task_id
    $stats.unloaded=$ie.task_id
    Assert-Case (!(Select-One @($one)) -and !$stats.opens) 'pending notification prevents opening'
    $stats.pending=$null
    $prior = New-Plan $stale
    $prior.phase='closed'
    $prior.outcome='RetiredFixture'
    $doc = New-Plan $stale
    $doc.message_id=$doc.dispatch_id='held-doc'
    $doc.destination_task_id='01a07d59-9052-7623-a03c-f2b80b9116e0'
    $doc.phase='submitted'
    $journal.entries=@($prior,$doc)
    $proof.Holds=@([pscustomobject]@{message_id=$doc.message_id;attempt_id=$doc.attempt_id;project_room='Doc Scan';task_id=$doc.destination_task_id})
    Set-FixtureHoldHash
    Assert-Case ((Select-One @($one,$two,$stale,$linked)) -ceq $two.message_id -and $stats.opens -eq 1) 'sole Doc Scan hold preserves independent IE pickup and opens only once'
    $journal.entries=@()
    $proof.Holds=@()
    Set-FixtureHoldHash
    Assert-Case ((Select-One @($one,$two,$shadow)) -ceq $one.message_id) 'prior thread duplicate blocked without stalling independent request'
    Assert-Stop { New-PrWorkerPickupIndex -Records @($one,(New-Delivery 'FIRST-ID' 4 'other')) } 'UntrustedInventoryIdentity'
    $held = New-Plan $two
    $journal.entries = @($held)
    $proof.Holds = @([pscustomobject][ordered]@{message_id=$two.message_id;attempt_id=$held.attempt_id;project_room=$ie.project_room;task_id=$ie.task_id})
    Set-FixtureHoldHash
    $stats.unloaded=$ie.task_id
    Assert-Case ((Select-One @($one,$two,$back)) -ceq $back.message_id -and $stats.opens -eq 1) 'permanent hold bars whole destination without blocking reverse direction'
    $proof.Holds=@()
    Assert-Stop { Select-One @($one,$two) } 'UnverifiedWorkerPickupBinding'
    Set-FixtureHoldHash
    Assert-Case ((Select-One @($one,$two,$back)) -ceq $back.message_id -and $stats.opens -eq 1) 'open journal veto survives absent central attempt'
    $stats.unloaded=$null
    $held.phase='closed'
    $held.outcome='NotClaimed'
    Assert-Case ((Select-One @($one,$two)) -ceq $two.message_id) 'clean rejected claim does not imply submission'
    $proof.Markers=@([pscustomobject]@{attempt_id=$held.attempt_id;message_id=$held.message_id;arguments=@('queue','--thread',$ie.task_id,'--message','sample')})
    Assert-Case ((Select-One @($one,$two)) -ceq $one.message_id) 'prior permanent marker protects that message'
    $alias = New-Delivery 'reused-alias' 4 'other-mail'
    $alias.dispatch_id = $two.dispatch_id
    Assert-Case ((Select-One @($one,$alias)) -ceq $one.message_id) 'a legacy marker protects the same dispatch under a new message ID'
    $proof.Markers=@()
    $proof.LastResult=$held
    Assert-Case ((Select-One @($one,$two)) -ceq $one.message_id) 'prior CLI result protects that message'
    $proof.Remove('LastResult')
    $held.submission_started_at_utc='2026-01-01T00:00:07Z'
    Assert-Case ((Select-One @($one,$two)) -ceq $one.message_id) 'positive submission evidence overrides NotClaimed'
    $late = New-Delivery 'parent-link' 5 'mail-linked' -Return
    $late.parent_message_id=$two.message_id
    $late.payload_hash=Get-LtPayloadHash $late
    Assert-Case ((Select-One @($one,$two,$late)) -ceq $one.message_id) 'nonterminal parent waits'
    $journal.entries=@()
    $rejected=New-Delivery 'retry-id' 6 'mail-retry'
    $rejected.attempts=@([pscustomobject]@{attempt_id='retry-attempt';outcome='NotDelivered';completed_at_utc='2025-01-01T00:00:00Z'})
    $rejected.attempt_count=1
    Assert-Case ((Select-One @($one,$rejected)) -ceq $one.message_id) 'first-attempt-only contract'
    $plan = New-Plan $two
    $journal.entries=@($plan)
    Assert-Case ((Get-ClaimCheck $two @($one,$two)) -ceq 'Eligible') 'fresh under-lock review binds one planned attempt'
    Assert-Case ((Get-ClaimCheck $one @($one,$two)) -ceq 'PickupPlanChanged') 'another ID cannot reuse the plan'
    Assert-Case ((Get-ClaimCheck $two @($one,$two,$shadow)) -ceq 'DuplicateRisk') 'new conflict before claim'
    $two.receipt=[pscustomobject]@{message_id=$two.message_id}
    Assert-Case ((Get-ClaimCheck $two @($one,$two)) -cne 'Eligible') 'owner receipt wins race'
    $two.receipt=$null
    $plan.submission_started_at_utc='2026-01-01T00:00:09Z'
    Assert-Stop { Get-ClaimCheck $two @($one,$two) } 'InvalidCurrentPlan'
    $plan.submission_started_at_utc=$null
    $plan.psobject.Properties.Remove('submission_evidence')
    Assert-Stop { Get-ClaimCheck $two @($one,$two) } 'InvalidCurrentPlan'
    $plan = New-Plan $late
    $journal.entries=@($plan)
    $two.state='Completed'
    $two.receipt=[pscustomobject]@{machine=$ie.machine;task_id=$ie.task_id;project_room=$ie.project_room
        message_id=$two.message_id;dispatch_id=$two.dispatch_id;payload_hash=$two.payload_hash;accepted_at_utc='2026-01-01T00:00:03Z'}
    $two.result=[pscustomobject]@{machine=$ie.machine;state='Completed';completed_at_utc='2026-01-01T00:00:04Z'}
    $plan | Add-Member pickup_parent_version (Get-LtVersion $two)
    Assert-Case ((Get-ClaimCheck $late @($two,$late)) -ceq 'Eligible') 'completed parent version bound to reverse request'
    $two.result.completed_at_utc='2026-01-01T00:00:04.100Z'
    Assert-Case ((Get-ClaimCheck $late @($two,$late)) -ceq 'PickupPlanChanged') 'changed parent blocks stale plan'
    $rejected.attempts[0].attempt_id=$plan.attempt_id
    Assert-Stop { Get-ClaimCheck $late @($two,$late,$rejected) } 'ReusedWorkerAttempt'
    $journal.entries=@()
    $two.state='Processing'
    $two.result=$null
    Assert-Case (!(Select-One @($two,$late))) 'processing parent requires explicit fingerprint'
    $late.payload | Add-Member parent_payload_hash $two.payload_hash
    $late.payload_hash=Get-LtPayloadHash $late
    Assert-Case ((Select-One @($two,$late)) -ceq $late.message_id) 'reviewed invoice can request draft delivery before completion'
    $plan = New-Plan $late
    $plan | Add-Member pickup_parent_version (Get-LtVersion $two)
    $journal.entries=@($plan)
    Assert-Case ((Get-ClaimCheck $late @($two,$late)) -ceq 'Eligible') 'eligible reverse link checked again under lock'
    $control='PR-DEFER/1 Approval - '+('1'*32)
    $two.status_updates=@([pscustomobject]@{machine='OFFICEASSIST';detail=$control})
    $two.events+=@([pscustomobject]@{event='StatusUpdated';actor=$ie;detail=$control})
    Assert-Case ((Get-ClaimCheck $late @($two,$late)) -ceq 'Dependency') 'fresh approval deferral protects the linked draft'
    $journal.entries=@()
    $back.payload.delivery_request_id=' '
    $back.payload_hash=Get-LtPayloadHash $back
    Assert-Case (!(Select-One @($back))) 'blank delivery identity cannot start a turn'

    # Verify local evidence reading only in a new random temporary fixture.
    $cfg.state_directory=$tmp
    $folder = Join-Path $tmp 'submissions'
    $null = New-Item -ItemType Directory -Path $folder
    $marker = [pscustomobject]@{attempt_id=$plan.attempt_id;message_id=$two.message_id;arguments=@('queue','--thread',$ie.task_id,'--message','sample')}
    $result = [pscustomobject]@{attempt_id=$plan.attempt_id;message_id=$two.message_id;thread_id=$ie.task_id}
    $markerPath=Get-LtSubmissionMarkerPath $tmp $two.message_id $plan.attempt_id
    $resultPath=Join-Path $tmp ('cli-'+$plan.attempt_id+'.json')
    $lastPath=Join-Path $tmp 'last-cli-result.json'
    Write-LtJson $markerPath $marker
    Write-LtJson $resultPath $result
    Write-LtJson $lastPath $result
    Assert-Case (@(Read-PrWorkerPickupMarkers $cfg).Count -eq 1 -and (Read-PrWorkerPickupLast $cfg).message_id -ceq $two.message_id) 'read bound marker and CLI identities'
    $result.message_id=$one.message_id
    Write-LtJson $resultPath $result
    Assert-Stop { Read-PrWorkerPickupMarkers $cfg } 'SubmissionResultConflict'
    $marker.message_id=$one.message_id
    Write-LtJson $markerPath $marker
    Assert-Stop { Read-PrWorkerPickupMarkers $cfg } 'SubmissionMarkerConflict'
} finally {
    $env:COMPUTERNAME=$machine
    if (Test-Path -LiteralPath $tmp) {
        $full = (Resolve-Path -LiteralPath $tmp).Path
        if ($full -cne $tmp -or (Split-Path -Leaf $full) -cnotmatch '^worker-pickup-[0-9a-f]{32}$') { throw 'Unexpected fixture path' }
        Remove-Item -LiteralPath $full -Recurse -Force
    }
}
