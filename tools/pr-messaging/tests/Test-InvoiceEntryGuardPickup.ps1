# Offline integration only. No production evidence, scheduler or external actions.
$ErrorActionPreference = 'Stop'
$toolRoot = Split-Path -Parent $PSScriptRoot
$manager = "$toolRoot\Manage-ProjectRoomMessage.ps1"
. "$toolRoot\low-token\Common.ps1"
. "$toolRoot\RecipientPickup.ps1"
. "$toolRoot\release\InvoiceEntryGuard.ps1"
Import-Module "$toolRoot\ProjectRoomDeferrals.psm1" -Scope Local -Force

# Import the actual lock/receipt code and the existing offline test bindings.
# Never run the entry points while loading functions.
foreach ($source in $manager,"$PSScriptRoot\Test-RecipientPickup.ps1") {
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile($source,[ref]$null,[ref]$errors)
    if ($errors.Count) { throw "Cannot load fixture functions from $source" }
    foreach ($node in $ast.EndBlock.Statements) {
        if ($node -is [Management.Automation.Language.FunctionDefinitionAst] -and
            ($source -eq $manager -or $node.Name -in 'Read-Plan','Receive-One','Assert-Case','Assert-Stopped','New-Request')) {
            . ([scriptblock]::Create($node.Extent.Text))
        }
    }
}

$tempRoot = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
Assert-IeDirectory $tempRoot
$fixture = Join-Path $tempRoot "byh-ie-pickup-$([guid]::NewGuid().ToString('N'))"
$QueuePath = Join-Path $fixture 'queue'
$guard = Join-Path $fixture 'guard'
$rooms = Get-PrPickupRooms
$ie = 'Invoice Entry'
$em = 'Email Monitor'
$oldMachine = $env:COMPUTERNAME
$oldThread = $env:CODEX_THREAD_ID
$oldCall = $env:CODEX_TOOL_CALL_ID
function Get-IeUtcNow { $script:clock }
$script:clock = [DateTimeOffset]'2027-01-04T14:59:00Z'
$null = New-Item -ItemType Directory -Path $fixture
try {
    $null = New-Item -ItemType Directory -Path $guard
    Initialize-IeGuard -Directory $guard
    # Identity simulation exists only in this disposable test process.
    $env:COMPUTERNAME = 'OFFICEASSIST'
    $env:CODEX_THREAD_ID = $rooms[$ie]
    $local = @{QueuePath=$QueuePath; SpoolPath="$fixture\spool"}
    & $manager @local -Action Initialize | Out-Null
    $binding = @{MessageId='fixture-invoice'; ActorProjectRoom=$ie; ActorTaskId=$rooms[$ie]}
    & $manager @local -Action Send -MessageId $binding.MessageId -DispatchId $binding.MessageId -MessageType request `
        -SourceProjectRoom $em -SourceTaskId $rooms[$em] -SourceMachine OFFICEASSIST `
        -DestinationProjectRoom $ie -DestinationTaskId $rooms[$ie] -DestinationMachine OFFICEASSIST `
        -AuthorizationJson '{"authorized_by":"fixture","scope":"intake","instruction":"offline","business_action_authorized":false,"evidence_reference":"origin"}' `
        -ReferencesJson '[{"reference_id":"origin","sender":"fixture","outlook_message_id":"mock-mail"}]' `
        -PayloadJson '{"outlook_message_id":"mock-mail","vendor":"Sample","invoice_number":"123"}' | Out-Null
    $evidence = @{Digest='D'*64; Holds=@(@{project_room=$em;message_id='other-hold'}); BlockingMessageIds=@()}
    $plan = Read-Plan
    $inventory = Read-PrPickupInventory
    $record = & $manager @local @binding -Action Get | ConvertFrom-Json
    Assert-Case ($plan.candidates -eq 1 -and $plan.next_for_review.version -ceq (Get-LtVersion $record)) 'local selection matches exact review'
    $work = @{Directory=$guard; WorkKeys=@(Get-IeRecordKeys $record)}
    $owner = Invoke-IeGuard @work -Action Enter -Mode Direct
    Assert-Case ($owner.status -ceq 'Acquired' -and (Invoke-IeGuard @work -Action Begin -Token $owner.token).status -ceq 'Started') 'direct acquisition before receipt'
    $accepted = Receive-One $plan $inventory
    $saved = & $manager @local @binding -Action Get | ConvertFrom-Json
    Assert-Case ($accepted.version -ceq (Get-LtVersion $saved) -and (Test-LtAcceptedNotification $saved) -and
        $saved.state -ceq 'Accepted' -and !$accepted.business_action_performed) 'canonical receipt verified'
    $null = & $manager @local @binding -Action StartProcessing
    $processing = & $manager @local @binding -Action Get | ConvertFrom-Json
    $digest = Get-LtVersion $processing
    Assert-Case ($processing.state -ceq 'Processing' -and $processing.events.Count -eq 3 -and
        $processing.events[-1].event -ceq 'ProcessingStarted' -and
        $processing.receipt.accepted_at_utc -ceq $saved.receipt.accepted_at_utc) 'one acceptance and one processing transition'

    $script:clock = [DateTimeOffset]'2027-01-04T15:00:01Z'
    $scheduled = @{Mode='Scheduled'; SlotUtc='2027-01-04T15:00:00Z'; Invoked=$script:clock}
    Assert-Case ((Invoke-IeGuard @work -Action Enter -Mode Direct).status -ceq 'Busy' -and
        (Invoke-IeGuard @work -Action Enter @scheduled).status -ceq 'Busy') 'work stays exclusive after queue lock release'
    Assert-Case ((Invoke-IeGuard -Directory $guard -Action Checkpoint -Token $owner.token -Evidence $digest).status -ceq 'Released' -and
        (Invoke-IeGuard @work -Action Enter @scheduled).status -ceq 'SkipSlot') 'checkpoint releases owner without replaying missed slot'

    $script:clock = [DateTimeOffset]'2027-01-04T15:15:01Z'
    $scheduled.SlotUtc = '2027-01-04T15:15:00Z'
    $scheduled.Invoked=$script:clock
    $resume = & $manager @local @binding -Action Get | ConvertFrom-Json
    Assert-Case ((Test-LtAcceptedNotification $resume) -and (Get-LtVersion $resume) -ceq $digest -and
        (Read-Plan).candidates -eq 0) 'validated existing receipt, no fresh pickup'
    $work.WorkKeys = @(Get-IeRecordKeys $resume)
    $turn = Invoke-IeGuard @work -Action Enter @scheduled
    Assert-Case ($turn.status -ceq 'Acquired' -and $turn.token -cne $owner.token -and
        (Invoke-IeGuard @work -Action Begin -Token $turn.token).status -ceq 'Started') 'next scheduled turn can resume existing work'
    $isolated = Invoke-IeGuard -Directory $guard -Action Isolate -Token $turn.token -Evidence $digest
    foreach ($key in 'invoice/sample/123','mail/mock-mail') {
        $alias = Invoke-IeGuard -Directory $guard -Action Enter -Mode Direct -WorkKeys @('dispatch/other',$key)
        Assert-Case ($isolated.status -ceq 'Isolated' -and $alias.status -ceq 'Protected' -and
            $alias.reference -ceq $isolated.reference) "new dispatch protected by $key"
    }
    $held = Invoke-IeGuard -Directory $guard -Action Enter -Mode Direct -WorkKeys 'mail/pending'
    $null = Invoke-IeGuard -Directory $guard -Action Isolate -Token $held.token -Evidence ('C'*64)
    $null = New-Request 'first-pending' 'pending'
    $null = New-Request 'next-independent' 'unrelated'
    $inventory = Read-PrPickupInventory
    $rows = @(Get-PrPickupRecords -Root $QueuePath -Inventory $inventory)
    $excluded = @(Get-IeGuardExclusions -Directory $guard -Records $rows)
    $available = Get-PrPickupPlan $rows $ie $evidence $excluded
    Assert-Case ($excluded.Count -eq 2 -and 'first-pending' -in $excluded -and $binding.MessageId -in $excluded -and
        $available.candidates -eq 1 -and $available.next_for_review.message_id -ceq 'next-independent') 'one pass skips isolated queued and processing records'
    $independent = $rows | Where-Object { $_.message_id -ceq $available.next_for_review.message_id }
    $other = Invoke-IeGuard -Directory $guard -Action Enter -Mode Direct -WorkKeys @(Get-IeRecordKeys $independent)
    $final = & $manager @local @binding -Action Get | ConvertFrom-Json
    Assert-Case ($other.status -ceq 'Acquired' -and (Get-LtVersion $final) -ceq $digest -and
        !$final.attempt_count -and !$final.result) 'unrelated work available and original record unchanged'

    $null = Invoke-IeGuard $guard Checkpoint -Token $other.token -Evidence $digest
    # Exercise the development owner path. All manager calls stay inside the
    # fixture. The normal host binding rejects both modes until implemented.
    . "$toolRoot\release\InvoiceEntryOwner.ps1"
    function Get-IeUtcNow { $script:clock }
    Assert-Stopped { Invoke-IeOwner Review } 'Unverified Invoice Entry turn'
    $script:fixtureGuard = $guard
    $script:fixtureEvidence = $evidence
    $script:fixtureQueue = $local
    $script:fixtureReads = 0
    $script:fixturePlans = 0
    $script:fixtureAccepts = 0
    $script:fixtureStarts = 0
    $script:loseReply = $false
    $script:direct = [pscustomobject]@{
        event='userMessage';status='inProgress';thread=$rooms[$ie]
        project='3750c6a8-356e-41b1-b3af-3bdcec5543c3';turn=[guid]::NewGuid().ToString()
    }
    $script:policyFixture = Get-IeScheduleBinding
    Assert-Case ($policyFixture.timing -ceq 'InvocationWindow' -and $null -eq $policyFixture.automation_id) 'development timing selected with no live schedule'
    $policyFixture.automation_id='offline-ie'
    $script:timer = [pscustomobject]@{
        event='automation_run';status='inProgress';thread=$rooms[$ie];project=$direct.project
        turn=[guid]::NewGuid().ToString();due_utc=$null;automation_id='offline-ie';current_time_iso=$null
    }
    # Simulate the host boundary only. Exercise the real result decoder and
    # owner checks on both routes, including the command correlation.
    function New-IeTestHook($Tool,$Id,$InputFields,$Body) {
        $event = [pscustomobject]@{
            hook_event_name='PostToolUse';session_id=$script:originFixture.thread
            turn_id=$script:originFixture.turn;cwd='C:\Codex\Wiki Files'
            tool_name=$Tool;tool_use_id=$Id;tool_input=[pscustomobject]$InputFields
        }
        if ($Tool -ceq 'Bash') { $event.hook_event_name='PreToolUse' }
        else {
            $event | Add-Member -NotePropertyName tool_response -NotePropertyValue ([pscustomobject]@{
                isError=$false
                content=@([pscustomobject]@{type='text';text=(ConvertTo-Json -InputObject $Body -Compress -Depth 12)})
            })
        }
        $event
    }
    $script:inject = ''
    $env:CODEX_TOOL_CALL_ID = 'fixture-command'
    function New-IeFixtureEvents {
        $f = $script:originFixture
        $room = @{id=$f.thread;hostId='local';kind='codex';cwd='C:\Codex\Wiki Files'}
        $listed = $room + @{projectId=$f.project;status='active'}
        $readArgs = @{hostId='local';threadId=$f.thread;includeOutputs=$false;includeTurns=$true;turnLimit=1}
        $listArgs = @{hostId='local';mode='history';source='codex';archived=$false}
        if ($f.event -ceq 'automation_run') {
            $fields = "<automation_id>$($f.automation_id)</automation_id>"
            if ($null -ne $f.current_time_iso) { $fields += "<current_time_iso>$($f.current_time_iso)</current_time_iso>" }
            $initial = @{
                id='trigger';type='toolCall';namespace='agent';name='automation_run'
                output=@{text="<automation_run>$fields<instructions>untrusted fixture text</instructions></automation_run>"}
            }
        } else {
            $initial = @{id='trigger';type=$f.event;content=@(@{type='text';text='untrusted fixture text'})}
            if ($f.automation_id) { $initial.automation_id=$f.automation_id }
        }
        $part = @{id=$f.turn;status=$f.status;items=@($initial,@{id='other';type='reasoning'})}
        foreach ($oldId in @($script:earlierCommands)) {
            if ($oldId) { $part.items+=@(@{type='commandExecution';id=$oldId;status='completed';exitCode=0;cwd=$room.cwd}) }
        }
        if ($script:previousCommand) {
            $prior=@{type='commandExecution';id=$script:previousCommand;cwd='C:\Codex\Wiki Files';status='completed';exitCode=0}
            if ($script:inject -ceq 'prior-incomplete') { $prior.status='inProgress' }
            if ($script:inject -ceq 'prior-failed') { $prior.exitCode=1 }
            if ($script:inject -ceq 'prior-no-exit') { $prior.Remove('exitCode') }
            if ($script:inject -ceq 'prior-other-path') { $prior.cwd='C:\Other' }
            if ($script:inject -ceq 'prior-extra-before') {
                $part.items+=@(@{type='commandExecution';id='unexpected';cwd=$prior.cwd;status='completed';exitCode=0})
            }
            $part.items+=@($prior)
            if ($script:inject -ceq 'prior-intervening') {
                $part.items+=@(@{type='commandExecution';id='intervening';cwd=$prior.cwd;status='completed';exitCode=1})
            }
        }
        $result = @{
            schemaVersion=1;thread=($room+@{status=@{type='active'}})
            page=@{order='newest_first'};turns=@($part)
        }
        $command = New-IeTestHook Bash $env:CODEX_TOOL_CALL_ID @{} $null
        $tail = @()
        switch ($script:inject) {
            'remote' { $listed.hostId='remote' }
            'wrong-command' { $command.tool_use_id='old-command' }
            'wrong-turn' { $part.id=[guid]::NewGuid().ToString() }
            'nested-time' { $initial.current_time_iso=@{text='untrusted fixture text'} }
            'wrong-namespace' { $initial.namespace='other' }
            'wrong-name' { $initial.name='other' }
            'message-with-tags' { $initial.type='agentMessage' }
            'user-with-tags' { $initial.type='userMessage' }
            'due-property' { $initial.due_utc='2026-12-24T20:45:00Z' }
            'missing-body' { $initial.output=$null }
            'truncated' { $initial.output.truncated=$true }
            'flat' { $initial.Remove('type'); $initial.output.text=$fields }
            'bad-xml' { $initial.output.text='<automation_run>private fixture detail' }
            'doctype' { $initial.output.text='<!DOCTYPE test>'+$fields }
            'dup-id' { $initial.output.text=$fields+'<automation_id>offline-ie</automation_id>' }
            'dup-time' { $initial.output.text=$fields+'<current_time_iso>2027-01-04T15:30:00Z</current_time_iso>' }
            'prompt-tag' { $initial.output.text="<instructions>$fields</instructions>" }
            'mixed-time' { $initial.output.text=$fields+'<instructions><current_time_iso>ignore</current_time_iso></instructions>' }
            'wrong-wrapper' { $initial.output.text="<userMessage>$fields</userMessage>" }
            'namespaced' { $initial.output.text='<automation_id xmlns="example">offline-ie</automation_id>' }
            'legacy' { $part.items[0]=@{id='trigger';type='automation_run';automation_id='offline-ie'} }
            'extra-output' { $readArgs.includeOutputs=$true }
            'misplaced' { $part.items=@($part.items[1],$initial) }
            'wrong-project' { $listed.projectId=[guid]::NewGuid().ToString() }
            'two-events' { $part.items+=@{id='second';type='userMessage'} }
            'text-only' {
                $part.items[0]=@{id='trigger';type='agentMessage';content=@(@{type='text';text=$initial.output.text})}
            }
            'paged' { $part.items=@($part.items[1]); $part.nextItemCursor='earlier' }
            'gap' { $part.nextItemCursor='missing' }
            'wrong-page' { $part.items=@($part.items[1]); $part.nextItemCursor='earlier' }
        }
        if ($script:inject -ceq 'repaginate') {
            $older=@{threadId=$f.thread;turnId=$f.turn;items=@($part.items[0..2]);nextItemCursor=$null}
            $part.items=@($part.items[3..($part.items.Count-1)])
            $part.nextItemCursor='prior-commands'
            $tail=@(New-IeTestHook mcp__codex_app__read_thread 'earlier-commands' ($readArgs+@{itemCursor='prior-commands'}) $older)
        }
        $list = New-IeTestHook mcp__codex_app__list_threads 'list' $listArgs @{threads=@($listed)}
        $read = New-IeTestHook mcp__codex_app__read_thread 'read' $readArgs $result
        if ($script:inject -ceq 'read-error') { $read.tool_response.isError=$true }
        if ($script:inject -cin 'paged','wrong-page') {
            $previous = @{threadId=$f.thread;turnId=$f.turn;items=@($initial);nextItemCursor=$null}
            if ($script:inject -ceq 'wrong-page') { $previous.turnId='other' }
            $olderArgs=$readArgs+@{itemCursor='earlier';itemLimit=1}
            $olderArgs.includeOutputs=$true
            $tail = @(New-IeTestHook mcp__codex_app__read_thread 'previous' $olderArgs $previous)
        }
        [pscustomobject]@{command=$command;listing=$list;reads=(@($read)+$tail)}
    }
    function Start-IeTestCommand($Events) {
        $state = New-IeHostTurn $script:originFixture.turn
        Receive-IeHostEvent $state $Events.listing
        foreach ($page in $Events.reads) { Receive-IeHostEvent $state $page }
        Receive-IeHostEvent $state $Events.command
        $state
    }
    function Read-IeHostEvidence {
        if ($script:hostFixture) {
            return Get-IeHostObservation $script:hostFixture $env:CODEX_TOOL_CALL_ID
        }
        $events = New-IeFixtureEvents
        $state = Start-IeTestCommand $events
        Get-IeHostObservation $state $events.command.tool_use_id
    }
    function Get-IeScheduleBinding { $script:policyFixture }
    function Get-IeOwnerDirectory { $script:fixtureGuard }
    function Assert-IeOwnerFiles($Directory) {
        if ($Directory -cne $script:fixtureGuard) { throw 'Fixture directory changed' }
    }
    function Get-PrRecipientEvidence { $script:fixtureEvidence }
    function Read-IeInventory {
        $script:fixtureReads++
        if ($script:inject -ceq 'swap-during-read') { $script:originFixture=$script:timer }
        if ($script:inject -ceq 'interrupt-during-read') {
            Receive-IeHostEvent $script:hostFixture ([pscustomobject]@{
                session_id=$script:originFixture.thread;turn_id=$script:originFixture.turn;hook_event_name='Interrupt'
            })
        }
        Get-PrPickupRecords -Root $QueuePath -Inventory (Read-PrPickupInventory)
    }
    function Invoke-IeManager($Action,$Arguments) {
        $evidence = $script:fixtureEvidence
        $localQueue = $script:fixtureQueue
        if ($Action -eq 'ReviewPickup') {
            $script:fixturePlans++
            $view=Read-Plan $ie $Arguments.BlockingMessageId
            if ($script:inject -ceq 'plan-drift') { $view.next_for_review.version='0'*64 }
            if ($script:inject -ceq 'plan-parent') { $view.next_for_review.parent_message_id='unrelated-parent' }
            if ($script:inject -ceq 'plan-evidence') { $view.evidence='invalid' }
            if ($script:inject -ceq 'plan-room') { $view.room='Other' }
            return $view
        }
        if ($Action -eq 'AcceptPickup') {
            $script:fixtureAccepts++
            $view = Read-Plan $ie $Arguments.BlockingMessageId
            if (!$Arguments.EvidenceReviewed -or $view.next_for_review.message_id -cne $Arguments.MessageId -or
                $view.next_for_review.version -cne $Arguments.ExpectedVersion -or $Arguments.ExpectedConfigHash -cne $view.evidence) {
                throw 'Mismatched fixture binding'
            }
            # Feed the actual owner binding through the same parameter types
            # and lock as the canonical action. Do not reconstruct from $view.
            $ActorProjectRoom=$ie
            $ActorTaskId=$rooms[$ie]
            $MessageId=$Arguments.MessageId
            $DispatchId=$Arguments.DispatchId
            $ExpectedHash=$Arguments.ExpectedHash
            $ExpectedVersion=$Arguments.ExpectedVersion
            $ExpectedConfigHash=$Arguments.ExpectedConfigHash
            [string]$ExpectedRecordVersion=$Arguments.ExpectedRecordVersion
            $EvidenceReviewed=$Arguments.EvidenceReviewed
            $beforeWrite=Read-PrPickupInventory
            $received = Invoke-WithQueueLock { Confirm-PrPickup $view $beforeWrite }
            if ($script:inject -ceq 'direct-during-accept') {
                $busy=Invoke-IeGuard $script:fixtureGuard Reserve -Mode Direct
                if ($busy.status -cne 'Busy' -or !$busy.yield_recorded) { throw 'Missing direct priority' }
            }
            if ($script:inject -ceq 'swap-after-receipt') { $script:originFixture=$script:timer }
            if ($script:loseReply) { throw 'Lost reply after receipt' }
            return $received
        }
        if ($Action -eq 'StartProcessing') {
            if (!$Arguments.RequireReviewedStart) { throw 'Missing processing version guard' }
            $script:fixtureStarts++
            if ($script:inject -ceq 'expire-during-start') { $script:clock=$script:clock.AddMinutes(15) }
        }
        if ($Action -notin 'Get','StartProcessing') { throw 'Unexpected fixture action' }
        & $manager @localQueue -Action $Action @Arguments -ActorProjectRoom $ie -ActorTaskId $rooms[$ie] | ConvertFrom-Json
    }
    $script:originFixture = $timer
    # The deleted diagnostic supplies a timestamp and field paths only.
    # An active synthetic turn checks the projection, never replay the old turn.
    $timer.current_time_iso='2026-12-24T20:52:20.008Z'
    $timer.automation_id='9634fdf9-5f18-4e79-9156-a5f2f5531b97'
    $observed=Read-IeDesktopTurn
    Assert-Case ($observed.event -ceq 'automation_run' -and $observed.automation_id -ceq $timer.automation_id -and
        $observed.current_time_iso -ceq $timer.current_time_iso -and
        (ConvertFrom-IeInvocationTime $observed.current_time_iso).Millisecond -eq 8) 'OFFICEASSIST field paths and UTC milliseconds'
    Assert-Stopped { Invoke-IeOwner Review } 'Unbound or unexpected'
    $timer.automation_id='offline-ie'
    $script:inject='flat'
    $parsed=Get-IeTurnOrigin
    Assert-Case ($parsed.slot_utc -ceq '2026-12-24T20:45:00Z') 'actual timestamp selects the original quarter, not an index'
    $script:clock=$parsed.invoked
    Assert-Case ((Invoke-IeOwner Review).status -ceq 'SkipSlot') 'diagnostic time outside first five minutes'
    # Exercise the real owner checks in a separate noninteractive process.
    # Only the host in this fixture can supply the synthetic command view.
    $timer.current_time_iso='2027-01-04T15:30:01.008Z'
    foreach ($test in @(
        @('scheduled',5,0), @('direct',5,0), @('interrupt',2,12), @('disconnect',2,12),
        @('silent',2,12), @('different-turn',3,13), @('stale-view',2,12), @('wrong-process',0,10),
        @('replay',1,11), @('malformed',1,11), @('after-start',4,14), @('stale-read',2,12)
    )) {
        $fault=$test[0]
        $mode='Scheduled'
        $script:originFixture=$timer
        $script:inject='paged'
        if ($fault -ceq 'direct') { $mode='Direct'; $script:originFixture=$direct; $script:inject='' }
        $state=Start-IeTestCommand (New-IeFixtureEvents)
        $child=[Diagnostics.Process]::new()
        $session=$null
        try {
            $info=$child.StartInfo
            $info.FileName="$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
            $info.Arguments='-NoProfile -NoLogo -NonInteractive -ExecutionPolicy RemoteSigned -File "' +
                "$PSScriptRoot\Test-InvoiceEntryCommandChild.ps1" + '" -Mode ' + $mode
            $info.CreateNoWindow=$true
            $info.UseShellExecute=$false
            $info.WindowStyle=[Diagnostics.ProcessWindowStyle]::Hidden
            $info.RedirectStandardInput=$true
            $info.RedirectStandardOutput=$true
            $info.RedirectStandardError=$true
            if (!$child.Start()) { throw 'Fixture child unavailable' }
            $discard=$child.StandardError.BaseStream.CopyToAsync([IO.Stream]::Null)
            $session=New-IeCommandSession $state $child
            if ($fault -ceq 'scheduled') {
                Assert-Stopped { New-IeCommandSession $state $child } 'already bound command'
            }
            $fixtureNow={
                param($challenge)
                $observed=New-IeFixtureEvents
                $list=$observed.listing
                $read=$observed.reads[0]
                $list.tool_use_id="list-$challenge"
                $read.tool_use_id="read-$challenge"
                $read.tool_input | Add-Member -NotePropertyName itemLimit -NotePropertyValue 1
                $read.tool_input | Add-Member -NotePropertyName maxOutputCharsPerItem -NotePropertyValue 0
                [pscustomobject]@{challenge=$challenge;listing=$list;read=$read}
            }
            for ($n=1;$n -le $test[1];$n++) {
                # Service revocations between checks without abandoning the
                # first read when a review takes longer than a poll.
                $watch=[Diagnostics.Stopwatch]::StartNew()
                while (!(Answer-IeCommandQuery $state $session $fixtureNow 50)) {
                    if ($session.link.closed -or $watch.ElapsedMilliseconds -gt 8000) { throw "Missing $fault observation $n" }
                }
            }
            $faultNow={
                param($challenge)
                $snapshot=& $fixtureNow $challenge
                switch ($fault) {
                    'interrupt' {
                        Receive-IeHostEvent $state ([pscustomobject]@{
                            session_id=$state.thread;turn_id=$state.turn;hook_event_name='Interrupt'
                        })
                    }
                    'different-turn' {
                        $body=Read-IeToolResult $snapshot.read
                        $body.turns[0].id=$direct.turn
                        $snapshot.read.tool_response.content[0].text=ConvertTo-Json $body -Depth 12 -Compress
                    }
                    'stale-read' { $snapshot.read.tool_use_id='read' }
                    'stale-view' { $snapshot.challenge='old' }
                    'after-start' {
                        $body=Read-IeToolResult $snapshot.read
                        $body.turns[0].status='completed'
                        $snapshot.read.tool_response.content[0].text=ConvertTo-Json $body -Depth 12 -Compress
                    }
                    default { throw 'Unexpected observation' }
                }
                $snapshot
            }
            switch ($fault) {
                'scheduled' {}
                'direct' {}
                'silent' {}
                'wrong-process' {
                    $session.child=[Diagnostics.Process]::GetCurrentProcess()
                    try {
                        if ((Answer-IeCommandQuery $state $session $fixtureNow 8000) -or !$session.link.closed) { throw 'Unrelated process admitted' }
                    } finally { $session.child.Dispose() }
                }
                'disconnect' { Close-IeCommandChannel $session.link }
                'replay' {
                    $deadline=@{watch=[Diagnostics.Stopwatch]::StartNew();limit=3000}
                    $request=Read-IeFrame $session.link $deadline
                    $old=$request.Replace('IE1|2|','IE1|1|')
                    $view=$state.active
                    Write-IeFrame $session.link (@($old,$view.command_id,$view.thread,$view.turn,
                        $view.project,$view.event,$view.automation_id,$view.current_time_iso) -join '|') $deadline
                }
                'malformed' {
                    $deadline=@{watch=[Diagnostics.Stopwatch]::StartNew();limit=3000}
                    $request=Read-IeFrame $session.link $deadline
                    Write-IeFrame $session.link ($request+'|unexpected') $deadline
                }
                default {
                    if ((Answer-IeCommandQuery $state $session $faultNow 3000) -or !$session.link.closed) {
                        throw 'Missed host revocation'
                    }
                }
            }
            if (!$child.WaitForExit(5000)) { throw "Fixture child did not exit on $fault" }
            Assert-Case ($child.ExitCode -eq $test[2]) "child $fault boundary exit $($child.ExitCode)"
        } finally {
            if ($session) { Close-IeCommandChannel $session.link }
            if ($session -and !$child.HasExited -and !$child.WaitForExit(3000)) { $child.Kill(); $child.WaitForExit() }
            $child.Dispose()
        }
    }
    $script:originFixture=$timer
    foreach ($fault in @{
        'wrong-command'='Wrong owner command'; 'wrong-turn'='Unverified Invoice Entry turn'
        'nested-time'='Invalid initiating event metadata'
        'wrong-namespace'='Incomplete heartbeat event'; 'wrong-name'='Incomplete initiating event'
        'message-with-tags'='Incomplete heartbeat event'; 'user-with-tags'='Ambiguous direct turn'
        'due-property'='Invalid initiating event metadata'
        'missing-body'='Incomplete heartbeat event'; 'truncated'='Incomplete heartbeat event'
        'legacy'='Invalid initiating event metadata'; 'extra-output'='Unexpected Desktop output'
        'misplaced'='Incomplete initiating event'
        'remote'='Wrong Desktop room'; 'wrong-project'='Wrong Desktop project'
        'two-events'='Ambiguous initiating event'; 'text-only'='Incomplete initiating event'
        'gap'='Incomplete initiating event'; 'wrong-page'='Wrong turn page'; 'read-error'='Incomplete Desktop result'
    }.GetEnumerator()) {
        $script:inject=$fault.Key
        Assert-Stopped { Invoke-IeOwner Review } $fault.Value
    }
    foreach ($badXml in 'bad-xml','doctype','dup-id','dup-time','prompt-tag','mixed-time','wrong-wrapper','namespaced') {
        $script:inject=$badXml
        Assert-Stopped { Invoke-IeOwner Review } '^Invalid heartbeat envelope$'
    }
    $timer.current_time_iso=$null
    $script:inject=''
    Assert-Case (!$fixtureReads -and !$fixtureAccepts -and !$fixtureStarts) 'invalid host evidence refused before queue access'

    $events = New-IeFixtureEvents
    $state = Start-IeTestCommand $events
    $id = $events.command.tool_use_id
    $view = Get-IeHostObservation $state $id
    $view.turn='changed-by-reader'
    Assert-Case ((Get-IeHostObservation $state $id).turn -ceq $timer.turn -and
        !(Get-IeHostObservation $state 'another-command') -and !$state.listing -and !$state.reads.Count -and
        (ConvertTo-Json -InputObject $state -Depth 6) -notmatch 'fixture text|tool_response') 'one command can recheck without retaining tool results'
    $finished=$events.command.PSObject.Copy()
    $finished.hook_event_name='PostToolUse'
    Receive-IeHostEvent $state $finished
    Assert-Case (!(Get-IeHostObservation $state $id)) 'command completion revoked evidence'
    Assert-Stopped { Receive-IeHostEvent $state $events.listing } 'Repeated Desktop call'
    $state=Start-IeTestCommand $events
    Receive-IeHostEvent $state $finished
    $another=$events.command.PSObject.Copy()
    $another.tool_use_id='another-command'
    $fresh=New-IeFixtureEvents
    $fresh.listing.tool_use_id='new-list'
    $fresh.reads[0].tool_use_id='new-read'
    Receive-IeHostEvent $state $fresh.listing
    Receive-IeHostEvent $state $fresh.reads[0]
    Receive-IeHostEvent $state $another
    Assert-Case ((Get-IeHostObservation $state 'another-command').turn -ceq $timer.turn -and
        !(Get-IeHostObservation $state $id)) 'fresh observation permits next command in the same turn'
    $state=Start-IeTestCommand $events
    Receive-IeHostEvent $state $finished
    Assert-Stopped { Receive-IeHostEvent $state $another } 'Missing fresh Desktop evidence'
    foreach ($ending in 'Stop','Interrupt','SessionEnd','changed-turn') {
        $state=Start-IeTestCommand $events
        $last=[pscustomobject]@{session_id=$timer.thread;turn_id=$timer.turn;hook_event_name=$ending}
        if ($ending -ceq 'changed-turn') { $last.turn_id=$direct.turn; $last.hook_event_name='PostToolUse' }
        Receive-IeHostEvent $state $last
        Assert-Case ($state.closed -and !(Get-IeHostObservation $state $id)) "owner revoked on $ending"
    }
    $state=Start-IeTestCommand $events
    Assert-Stopped { Receive-IeHostEvent $state $another } 'Competing owner command'
    Assert-Case ($state.closed -and !(Get-IeHostObservation $state $id)) 'competing command invalidates current observation'
    Assert-Case ((Invoke-IeOwner Review).status -ceq 'SkipSlot') 'no invocation time, no fallback to direct'
    $script:clock = [DateTimeOffset]'2027-01-04T15:30:01Z'
    $timer.current_time_iso='2027-01-04T15:15:00Z'
    Assert-Case ((Invoke-IeOwner Review).status -ceq 'SkipSlot' -and !$fixtureReads) 'skip late turn before queue access'
    $timer.current_time_iso='2027-01-04T15:30:00Z'
    Assert-Stopped { Invoke-IeOwner Review -DirectKeys 'mail/one' } 'cannot start a direct'
    $script:inject='paged'
    $one = Invoke-IeOwner Review
    $script:inject=''
    Assert-Case ($one.status -ceq 'Review' -and $one.message_id -ceq 'next-independent') 'scheduled review excludes isolated aliases'
    $count = $fixtureReads
    Assert-Case ((Invoke-IeOwner Review).status -ceq 'SkipSlot' -and $count -eq $fixtureReads) 'no duplicate scan'
    $script:originFixture = $direct
    Assert-Case ((Invoke-IeOwner Review -DirectKeys 'mail/direct').status -ceq 'Busy' -and $count -eq $fixtureReads) 'direct priority without second scan'
    $script:originFixture = $timer
    Assert-Case ((Invoke-IeOwner Begin -Token $one.token -EvidenceReviewed).status -ceq 'Yielded' -and !$fixtureAccepts) 'yield before acceptance'

    $script:originFixture = $direct
    Assert-Case ((Invoke-IeOwner Review -DirectKeys 'mail/unrelated').status -ceq 'ReviewExisting') 'direct route identifies prior work'
    $two = Invoke-IeOwner Review -DirectKeys 'mail/direct'
    Assert-Stopped { Invoke-IeOwner Begin -Token $two.token -DirectKeys 'mail/direct' } 'Missing owner review'
    Assert-Stopped { Invoke-IeOwner Begin -Token $two.token -EvidenceReviewed -DirectKeys 'mail/changed' } 'Different work'
    Assert-Case ((Invoke-IeOwner Begin -Token $two.token -EvidenceReviewed -DirectKeys 'mail/direct').status -ceq 'InFlight' -and !$fixtureAccepts) 'direct work bound without new receipt'
    $script:originFixture = $timer
    $timer.current_time_iso='2027-01-04T15:45:00Z'
    $timer.turn = [guid]::NewGuid().ToString()
    $script:clock = [DateTimeOffset]'2027-01-04T15:45:02Z'
    $count = $fixtureReads
    Assert-Case ((Invoke-IeOwner Review).status -ceq 'Busy' -and $count -eq $fixtureReads) 'busy scheduled turn does not read queue'
    Assert-Stopped { Invoke-IeOwner Checkpoint -Token $two.token -Evidence $digest } 'Wrong owner turn'
    $script:originFixture = $direct
    $three = Invoke-IeOwner Continue -Token $two.token -Evidence $digest
    Assert-Case ($three.status -ceq 'Review' -and $three.kind -ceq 'Queued') 'fresh selection after checkpoint'
    $script:hostFixture=Start-IeTestCommand (New-IeFixtureEvents)
    $script:inject='interrupt-during-read'
    Assert-Stopped { Invoke-IeOwner Begin -Token $three.token -EvidenceReviewed } 'Unverified Invoice Entry turn'
    Assert-Case ($script:hostFixture.closed -and !$fixtureAccepts -and !$fixtureStarts) 'interrupted command cannot start work'
    $script:hostFixture=$null
    $script:inject='swap-during-read'
    Assert-Stopped { Invoke-IeOwner Begin -Token $three.token -EvidenceReviewed } 'turn changed during review'
    Assert-Case (!$fixtureAccepts -and !$fixtureStarts -and (Invoke-IeGuard $guard Inspect).phase -ceq 'Review') 'turn change preserved review without receipt'
    $script:inject=''
    $script:originFixture=$direct
    $earlierCommands=@('prior-review','prior-source')
    $receipt = Invoke-IeOwner Begin -Token $three.token -EvidenceReviewed
    Assert-Case ($receipt.status -ceq 'ReceiptVerified' -and $receipt.token -cne $three.token -and
        $fixtureAccepts -eq 1 -and !$fixtureStarts -and !$receipt.business_action_performed) 'receipt ends command before processing'
    Assert-Stopped { Invoke-IeOwner Begin -Token $three.token -EvidenceReviewed } 'Wrong owner token'
    Assert-Stopped { Invoke-IeOwner Begin -Token $receipt.token -AcceptedMessageId $receipt.message_id -EvidenceReviewed } 'fresh command'
    $previousCommand=$env:CODEX_TOOL_CALL_ID
    $env:CODEX_TOOL_CALL_ID='fixture-after-receipt'
    $noReads=$fixtureReads
    foreach ($priorFault in 'prior-failed','prior-incomplete','prior-no-exit','prior-other-path','prior-intervening','prior-extra-before') {
        $script:inject=$priorFault
        Assert-Stopped { Invoke-IeOwner Begin -Token $receipt.token -AcceptedMessageId $receipt.message_id -EvidenceReviewed } 'fresh command'
    }
    $script:inject=''
    foreach ($ids in @(@('prior-source','prior-review'),@('prior-review'))) {
        $earlierCommands=$ids
        Assert-Stopped { Invoke-IeOwner Begin -Token $receipt.token -AcceptedMessageId $receipt.message_id -EvidenceReviewed } 'fresh command'
    }
    $earlierCommands=@('prior-review','prior-source')
    Assert-Case ($fixtureReads -eq $noReads -and !$fixtureStarts) 'missing completion proof stops before another queue read'
    Assert-Stopped { Invoke-IeOwner Begin -Token $receipt.token -EvidenceReviewed } 'same receipt'
    Assert-Stopped { Invoke-IeOwner Begin -Token $receipt.token -AcceptedMessageId 'wrong-message' -EvidenceReviewed } 'same receipt'
    $script:inject='repaginate'
    $queued = Invoke-IeOwner Begin -Token $receipt.token -AcceptedMessageId $receipt.message_id -EvidenceReviewed
    $script:inject=''
    Assert-Case ($queued.status -ceq 'InFlight' -and $fixtureAccepts -eq 1 -and $fixtureStarts -eq 1) 'queued item accepted and started once'
    Assert-Case ($receipt.command -ceq $previousCommand -and $queued.command -ceq $env:CODEX_TOOL_CALL_ID -and
        $receipt.readback.state -ceq 'Accepted' -and $queued.readback.state -ceq 'Processing' -and
        $receipt.readback.receipt.message_id -ceq $queued.message_id -and $receipt.readback.receipt.task_id -ceq $rooms[$ie] -and
        $receipt.receipt_version -cmatch '^[a-f0-9]{64}$' -and $receipt.receipt_version -ceq $queued.receipt_version -and
        $receipt.dispatch_id -and $queued.dispatch_id -ceq $receipt.dispatch_id -and $queued.payload_hash -ceq $receipt.payload_hash -and
        $queued.state -ceq 'Processing' -and $queued.version -cne $receipt.version) 'same receipt carried across the two verified command results'
    Assert-Stopped { Invoke-IeOwner Begin -Token $receipt.token -AcceptedMessageId $receipt.message_id -EvidenceReviewed } 'Unexpected review phase'
    Assert-Case ((Invoke-IeOwner Checkpoint -Token $receipt.token -Evidence $queued.version).status -ceq 'Released') 'release after verified processing'

    $earlierCommands=@()
    $previousCommand=$null
    $script:originFixture = $timer
    $timer.current_time_iso='2027-01-04T16:00:00Z'
    $timer.turn = [guid]::NewGuid().ToString()
    $script:clock = [DateTimeOffset]'2027-01-04T16:00:01Z'
    $idle = Invoke-IeOwner Review -BlockingMessageId 'next-independent'
    $count = $fixtureReads
    Assert-Case ($idle.status -ceq 'NoSelection' -and (Invoke-IeOwner Review).status -ceq 'SkipSlot' -and $count -eq $fixtureReads) 'empty review consumes slot'
    $timer.current_time_iso='2027-01-04T16:15:00Z'
    $timer.turn = [guid]::NewGuid().ToString()
    $script:clock = [DateTimeOffset]'2027-01-04T16:15:01Z'
    $resume = Invoke-IeOwner Review
    $resumed = Invoke-IeOwner Begin -Token $resume.token -EvidenceReviewed
    Assert-Case ($resumed.kind -ceq 'Processing' -and $resumed.version -ceq $queued.version -and $fixtureAccepts -eq 1 -and $fixtureStarts -eq 1) 'resume without repeating acceptance or processing'
    $null = Invoke-IeOwner Checkpoint -Token $resume.token -Evidence $resumed.version
    $null = New-Request 'reply-lost' 'last-one'
    $script:originFixture = $direct
    $risk = Invoke-IeOwner Review
    $script:loseReply = $true
    Assert-Stopped { Invoke-IeOwner Begin -Token $risk.token -EvidenceReviewed } 'Lost reply after receipt'
    Assert-Case ((Invoke-IeOwner Review).status -ceq 'Busy' -and $fixtureAccepts -eq 2 -and $fixtureStarts -eq 1) 'uncertainty retains ownership without replay'
    $confirmed = Invoke-IeManager Get @{MessageId='reply-lost'}
    Assert-Case ($confirmed.state -ceq 'Accepted' -and (Test-LtAcceptedNotification $confirmed)) 'original receipt recovered by exact read'
    Assert-Stopped {
        & $manager @local -Action StartProcessing -RequireReviewedStart -MessageId $confirmed.message_id -ActorProjectRoom $ie -ActorTaskId $rooms[$ie] -ExpectedHash $confirmed.payload_hash -ExpectedVersion ('0'*64)
    } 'Processing snapshot or owner changed'
    Assert-Case ((Get-LtVersion (Invoke-IeManager Get @{MessageId='reply-lost'})) -ceq (Get-LtVersion $confirmed)) 'stale start refused under lock without writing'
    $null = Invoke-IeOwner Checkpoint -Token $risk.token -Evidence (Get-LtVersion $confirmed)
    $prior = Invoke-IeOwner Review -BlockingMessageId 'next-independent'
    $again = Invoke-IeOwner Begin -Token $prior.token -BlockingMessageId 'next-independent' -EvidenceReviewed
    Assert-Case ($again.kind -ceq 'Accepted' -and $fixtureAccepts -eq 2 -and $fixtureStarts -eq 2) 'accepted item only needs processing'
    $null = Invoke-IeOwner Isolate -Token $prior.token -Evidence $again.version
    $nextReview = Invoke-IeOwner Review
    Assert-Case ($nextReview.message_id -ceq 'next-independent') 'independent work remains available after isolation'
    $null = Invoke-IeOwner Cancel -Token $nextReview.token -Evidence $digest
    $directA = Invoke-IeOwner Review -DirectKeys 'mail/alpha'
    $null = Invoke-IeOwner Begin -Token $directA.token -DirectKeys 'mail/alpha' -EvidenceReviewed
    $null = Invoke-IeOwner Isolate -Token $directA.token -Evidence $digest
    Assert-Case ((Invoke-IeOwner Review -DirectKeys 'mail/alpha').status -ceq 'Protected') 'protect affected direct request'
    $directB = Invoke-IeOwner Review -DirectKeys 'mail/bravo'
    Assert-Case ($directB.status -ceq 'Review') 'direct isolation leaves independent direct request eligible'
    $null = Invoke-IeOwner Cancel -Token $directB.token -Evidence $digest
    $null = New-Request 'pending-owner-decision' 'awaiting-review'
    $null = New-Request 'eligible-after-wait' 'independent-mail'
    $script:originFixture = $timer
    $timer.current_time_iso='2027-01-04T16:30:00Z'
    $timer.turn = [guid]::NewGuid().ToString()
    $script:clock = [DateTimeOffset]'2027-01-04T16:30:01Z'
    $first = Invoke-IeOwner Review
    $second = Invoke-IeOwner Skip -Token $first.token -BlockingMessageId $first.message_id -Evidence $first.version
    Assert-Case ($first.kind -ceq 'Queued' -and $second.kind -ceq 'Queued' -and $second.message_id -cne $first.message_id -and
        $fixtureAccepts -eq 2) 'skip one pending decision and review another request in the same slot'
    Assert-Stopped { Invoke-IeOwner Begin -Token $second.token -EvidenceReviewed } 'Different work'
    # Only the most recent ID is supplied. Reconsidering the first wait here
    # would starve the independent processing item or stop on a related key.
    $third = Invoke-IeOwner Skip -Token $second.token -BlockingMessageId $second.message_id -Evidence $second.version
    Assert-Case ($third.status -ceq 'Review' -and $third.message_id -ceq 'next-independent' -and
        $third.kind -ceq 'Processing') 'two consecutive waits leave an independent resumption eligible'
    $resumed = Invoke-IeOwner Begin -Token $third.token -BlockingMessageId $second.message_id -EvidenceReviewed
    Assert-Case ($resumed.status -ceq 'InFlight' -and $fixtureAccepts -eq 2 -and $fixtureStarts -eq 2) 'fresh Begin respects the full opportunity without repeating transitions'
    $empty = Invoke-IeOwner Continue -Token $third.token -Evidence $resumed.version
    Assert-Case ($empty.status -ceq 'NoSelection' -and (Invoke-IeGuard $guard Inspect).status -ceq 'Idle') 'no cycling back to earlier items'
    $script:originFixture=$direct
    $later = Invoke-IeOwner Review
    Assert-Case ($later.message_id -ceq $first.message_id) 'temporary exclusions expire with the opportunity'
    $null = Invoke-IeOwner Cancel -Token $later.token -Evidence $later.version
    $script:originFixture=$timer

    # Only trusted invocation timestamps can admit scheduled sessions.
    $count = $fixtureReads
    $timer.turn = [guid]::NewGuid().ToString()
    $script:clock = [DateTimeOffset]'2027-01-04T16:46:00Z'
    $timer.current_time_iso = $null
    Assert-Case ((Invoke-IeOwner Review).status -ceq 'SkipSlot' -and $count -eq $fixtureReads) 'no admission from clock without invocation'
    $timer.current_time_iso = '2027-01-04T11:45:20.008-05:00'
    $policyFixture.timing='OriginalDue'
    Assert-Stopped { Invoke-IeOwner Review } 'Unbound or unexpected'
    $policyFixture.timing='InvocationWindow'
    $timer.status = 'completed'
    Assert-Stopped { Invoke-IeOwner Review } 'Unverified Invoice Entry turn'
    $timer.status = 'inProgress'
    $timer.event = 'userMessage'
    Assert-Stopped { Invoke-IeOwner Review } 'Ambiguous direct turn'
    $timer.event = 'automation_run'
    $timer.automation_id = 'unrelated'
    Assert-Stopped { Invoke-IeOwner Review } 'Unbound or unexpected'
    $timer.automation_id = $policyFixture.automation_id = '9634fdf9-5f18-4e79-9156-a5f2f5531b97'
    Assert-Stopped { Invoke-IeOwner Review } 'Unbound or unexpected'
    $timer.automation_id = $policyFixture.automation_id = 'offline-ie'
    $timer.current_time_iso = '2027-01-04T16:45:20'
    Assert-Stopped { Invoke-IeOwner Review } 'offset-qualified'
    foreach ($stamp in $null,'2027-01-04T16:47:00Z','2027-01-04T16:30:01Z') {
        $timer.current_time_iso = $stamp
        Assert-Case ((Invoke-IeOwner Review).status -ceq 'SkipSlot' -and $count -eq $fixtureReads) 'missing, future or old invocation skipped before reads'
    }
    $timer.current_time_iso = '2027-01-04T11:45:20.008-05:00'
    $slot = Invoke-IeOwner Review
    Assert-Case ($slot.status -ceq 'Review' -and $fixtureReads -eq $count+1) 'one new review for current Eastern invocation'
    $timer.current_time_iso = '2027-01-04T11:45:21.008-05:00'
    Assert-Stopped { Invoke-IeOwner Begin -Token $slot.token -EvidenceReviewed } 'Wrong heartbeat event'
    $timer.current_time_iso = '2027-01-04T16:45:20.008Z'
    $null = Invoke-IeOwner Cancel -Token $slot.token -Evidence $slot.version
    $lastTurn = $timer.turn
    $timer.turn = [guid]::NewGuid().ToString()
    $timer.current_time_iso = '2027-01-04T16:46:00Z'
    Assert-Case ((Invoke-IeOwner Review).status -ceq 'SkipSlot' -and $fixtureReads -eq $count+1) 'different event cannot reuse a consumed window'
    $timer.current_time_iso = '2027-01-04T17:00:03Z'
    $timer.turn = $lastTurn
    $script:clock = [DateTimeOffset]'2027-01-04T17:00:10Z'
    Assert-Case ((Invoke-IeOwner Review).status -ceq 'SkipSlot' -and $fixtureReads -eq $count+1) 'same turn cannot acquire the next window with a changed event time'
    $timer.turn = [guid]::NewGuid().ToString()
    $script:clock = [DateTimeOffset]'2027-01-04T17:05:00Z'
    Assert-Case ((Invoke-IeOwner Review).status -ceq 'SkipSlot' -and $fixtureReads -eq $count+1) 'late admission refused five minutes into a new window'
    $timer.current_time_iso = '2027-01-04T17:15:00Z'
    $script:clock = [DateTimeOffset]'2027-01-04T17:19:59Z'
    $window = Invoke-IeOwner Review
    $script:clock = [DateTimeOffset]'2027-01-04T17:30:00Z'
    Assert-Case ($window.status -ceq 'Review' -and (Invoke-IeOwner Begin -Token $window.token -EvidenceReviewed).status -ceq 'Yielded' -and
        $fixtureAccepts -eq 2 -and $fixtureStarts -eq 2) 'expired review yields without writing or rolling into another window'
    $timer.current_time_iso = '2027-01-05T04:00:02Z'
    $timer.turn = [guid]::NewGuid().ToString()
    $script:clock = [DateTimeOffset]'2027-01-05T04:01:00Z'
    Assert-Case ((Invoke-IeOwner Review).status -ceq 'SkipSlot') 'closing window retains one-minute cutoff'
    $timer.current_time_iso = '2027-07-04T07:45:00.000-04:00'
    $timer.turn = [guid]::NewGuid().ToString()
    $script:clock = [DateTimeOffset]'2027-07-04T11:45:01Z'
    $summer = Invoke-IeOwner Review
    Assert-Case ($summer.status -ceq 'Review') 'summer window uses Eastern daylight time'
    $null = Invoke-IeOwner Cancel -Token $summer.token -Evidence $summer.version

    # A direct arrival while accepting leaves one receipt ready to resume.
    $script:loseReply=$false
    $timer.turn=[guid]::NewGuid().ToString()
    $timer.current_time_iso='2027-07-04T12:00:01Z'
    $script:clock=[DateTimeOffset]$timer.current_time_iso
    $beforeAccepts=$fixtureAccepts
    $beforeStarts=$fixtureStarts
    $exclude=@('eligible-after-wait','next-independent')
    $pending=Invoke-IeOwner Review -BlockingMessageId $exclude
    $script:inject='direct-during-accept'
    $paused=Invoke-IeOwner Begin -Token $pending.token -EvidenceReviewed -BlockingMessageId $exclude
    $kept=Invoke-IeManager Get @{MessageId=$pending.message_id}
    Assert-Case ($paused.status -ceq 'Yielded' -and $kept.state -ceq 'Accepted' -and
        $paused.version -ceq (Get-LtVersion $kept) -and (Test-LtAcceptedNotification $kept) -and
        $fixtureAccepts -eq ($beforeAccepts+1) -and $fixtureStarts -eq $beforeStarts -and
        (Invoke-IeGuard $guard Inspect).status -ceq 'Idle') 'direct arrival yields at saved receipt before processing'
    $timer.turn=[guid]::NewGuid().ToString()
    $timer.current_time_iso='2027-07-04T12:15:01Z'
    $script:clock=[DateTimeOffset]$timer.current_time_iso
    $script:inject='expire-during-start'
    $pending=Invoke-IeOwner Review -BlockingMessageId $exclude
    $paused=Invoke-IeOwner Begin -Token $pending.token -EvidenceReviewed -BlockingMessageId $exclude
    $kept=Invoke-IeManager Get @{MessageId=$pending.message_id}
    Assert-Case ($paused.status -ceq 'Yielded' -and $kept.state -ceq 'Processing' -and
        $paused.version -ceq (Get-LtVersion $kept) -and !$paused.business_action_performed -and
        $fixtureAccepts -eq ($beforeAccepts+1) -and $fixtureStarts -eq ($beforeStarts+1) -and
        (Invoke-IeGuard $guard Inspect).status -ceq 'Idle') 'resume once and yield on expiry before business work'

    # Clean guard in the same isolated fixture. Previous isolated items are
    # explicitly blocked here. Neither production state nor its holds are used.
    $cleanGuard=Join-Path $fixture 'clean'
    $null=New-Item -ItemType Directory -Path $cleanGuard
    $script:fixtureGuard=$cleanGuard
    Initialize-IeGuard $cleanGuard
    $timer.turn=[guid]::NewGuid().ToString()
    $timer.current_time_iso='2027-07-04T12:45:01Z'
    $script:clock=[DateTimeOffset]$timer.current_time_iso
    $blocked=@('first-pending','eligible-after-wait','reply-lost','fixture-invoice','next-independent','pending-owner-decision')
    $null=New-Request 'single-intake' 'single-source'
    $count=$fixtureReads
    $plans=$fixturePlans
    $beforeAccepts=$fixtureAccepts
    $beforeStarts=$fixtureStarts
    $script:inject=''
    $plain=Invoke-IeOwner Review -BlockingMessageId $blocked
    Assert-Case ($plain.message_id -ceq 'single-intake' -and $fixtureReads -eq $count -and
        $fixturePlans -eq ($plans+1)) 'one canonical review with no redundant inventory'
    foreach ($fault in 'plan-evidence','plan-room','plan-parent','plan-drift') {
        $script:inject=$fault
        $expectedError=if ($fault -cin 'plan-room','plan-evidence') { 'Incomplete pickup review' } else { 'Changed queue selection' }
        Assert-Stopped { Invoke-IeOwner Begin -Token $plain.token -EvidenceReviewed -BlockingMessageId $blocked } $expectedError
    }
    $script:inject=''
    $plans=$fixturePlans
    $step=Invoke-IeOwner Begin -Token $plain.token -EvidenceReviewed -BlockingMessageId $blocked
    Assert-Case ($step.status -ceq 'ReceiptVerified' -and $fixtureAccepts -eq ($beforeAccepts+1) -and
        $fixtureStarts -eq $beforeStarts -and $fixturePlans -eq ($plans+1) -and
        $fixtureReads -eq $count) 'one recheck and one locked acceptance with no owner rescan'
    $null=New-Request 'new-arrival' 'other-source'
    $previousCommand=$env:CODEX_TOOL_CALL_ID
    $env:CODEX_TOOL_CALL_ID='fixture-next-command'
    $run=Invoke-IeOwner Begin -Token $step.token -AcceptedMessageId $step.message_id -BlockingMessageId $blocked -EvidenceReviewed
    $fresh=Invoke-IeManager Get @{MessageId='new-arrival'}
    Assert-Case ($run.status -ceq 'InFlight' -and $run.message_id -ceq 'single-intake' -and
        $fixtureAccepts -eq ($beforeAccepts+1) -and $fixtureStarts -eq ($beforeStarts+1) -and
        $fresh.state -ceq 'Queued' -and !$fresh.receipt) 'new arrival cannot replace the verified receipt'
    $null=Invoke-IeOwner Checkpoint -Token $step.token -Evidence $run.version
    $script:fixtureGuard=$guard
    # Revocation after a receipt must leave that exact attempt for inspection.
    $script:originFixture=$direct
    $script:loseReply=$false
    $beforeAccepts=$fixtureAccepts
    $beforeStarts=$fixtureStarts
    $late=Invoke-IeOwner Review -BlockingMessageId 'pending-owner-decision'
    Assert-Case ($late.message_id -ceq 'eligible-after-wait') 'review independent item for revocation check'
    $script:inject='swap-after-receipt'
    Assert-Stopped { Invoke-IeOwner Begin -Token $late.token -EvidenceReviewed -BlockingMessageId 'pending-owner-decision' } 'turn changed during review'
    $retained = Invoke-IeManager Get @{MessageId=$late.message_id}
    Assert-Case ($fixtureAccepts -eq ($beforeAccepts+1) -and $fixtureStarts -eq $beforeStarts -and
        $retained.state -ceq 'Accepted' -and (Test-LtAcceptedNotification $retained) -and
        (Invoke-IeGuard $guard Inspect).phase -ceq 'InFlight') 'turn change after receipt retains ownership and prevents processing'
} finally {
    $env:CODEX_TOOL_CALL_ID = $oldCall
    $env:COMPUTERNAME = $oldMachine
    $env:CODEX_THREAD_ID = $oldThread
    $resolved = (Resolve-Path -LiteralPath $fixture).Path
    if ($resolved -cne $fixture -or (Split-Path -Parent $resolved) -ine $tempRoot -or
        (Split-Path -Leaf $resolved) -cnotmatch '\Abyh-ie-pickup-[0-9a-f]{32}\z' -or
        ([IO.File]::GetAttributes($resolved) -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe fixture cleanup' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
}
