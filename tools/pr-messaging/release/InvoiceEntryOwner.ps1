# Development only. Importing this library performs no work. Only the offline
# fixture supplies a turn source. Never infer origin from a prompt or the clock.
. "$PSScriptRoot\InvoiceEntryGuard.ps1"
. "$PSScriptRoot\InvoiceEntryDesktop.ps1"
. "$PSScriptRoot\..\low-token\Common.ps1"
. "$PSScriptRoot\..\RecipientEvidence.ps1"
. "$PSScriptRoot\..\RecipientPickup.ps1"
Import-Module "$PSScriptRoot\..\ProjectRoomDeferrals.psm1" -Scope Local -ErrorAction Stop

# These two sources have different owners. One is an observation of the
# executing turn. The other is deployment policy. Neither comes from a prompt,
# an argument to Invoke-IeOwner, a guessed time, or a previous automation.
function Get-IeScheduleBinding {
    [pscustomobject]@{automation_id=$null; timing='InvocationWindow'}
}

function ConvertFrom-IeInvocationTime($Stamp) {
    if ($Stamp -isnot [string] -or
        $Stamp -cnotmatch '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,7})?(?:Z|[+-]\d\d:\d\d)\z') {
        throw 'Expected an offset-qualified event time'
    }
    [DateTimeOffset]::ParseExact($Stamp,[string[]]@('yyyy-MM-ddTHH:mm:ssK','yyyy-MM-ddTHH:mm:ss.FFFFFFFK'),
        [cultureinfo]::InvariantCulture,[Globalization.DateTimeStyles]::None).ToUniversalTime()
}

function Get-IeTurnOrigin {
    # The reader checks the active turn against the command and project.
    # The owner checks the independently configured schedule and time window.
    $turn = Read-IeDesktopTurn
    if ($turn -isnot [pscustomobject] -or $turn -is [array] -or
        $turn.status -isnot [string] -or $turn.status -cne 'inProgress' -or
        $turn.project -isnot [string] -or $turn.project -cne '3750c6a8-356e-41b1-b3af-3bdcec5543c3' -or
        $turn.thread -isnot [string] -or $turn.thread -cne (Get-PrPickupRooms)['Invoice Entry'] -or
        $turn.thread -cne $env:CODEX_THREAD_ID -or $turn.turn -isnot [string] -or
        $turn.command_history -isnot [string] -or $turn.command_history -cnotmatch '^[A-F0-9]{64}\z' -or
        $turn.turn -cnotmatch '^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\z' -or
        $turn.turn -ceq [guid]::Empty.ToString() -or $turn.event -isnot [string]) {
        throw 'Unverified Invoice Entry turn. No queue access.'
    }
    if ($turn.event -ceq 'userMessage') {
        if ($null -ne $turn.automation_id -or $null -ne $turn.due_utc -or $null -ne $turn.current_time_iso) {
            throw 'Ambiguous direct turn'
        }
        return [pscustomobject]@{mode='Direct';turn=$turn.turn;thread=$turn.thread
            previous_success=$turn.previous_success;command_history=$turn.command_history}
    }
    if ($turn.event -cne 'automation_run') { throw 'Unrecognized initiating event' }
    $binding = Get-IeScheduleBinding
    if ($binding -isnot [pscustomobject] -or $binding -is [array] -or
        $binding.timing -isnot [string] -or $binding.timing -cne 'InvocationWindow' -or
        $binding.automation_id -isnot [string] -or $binding.automation_id -cnotmatch '^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}\z' -or
        $binding.automation_id -ieq '9634fdf9-5f18-4e79-9156-a5f2f5531b97' -or
        $turn.automation_id -isnot [string] -or $turn.automation_id -cne $binding.automation_id) {
        throw 'Unbound or unexpected Invoice Entry schedule'
    }
    $decision = [ordered]@{mode='Scheduled';turn=$turn.turn;thread=$turn.thread;slot_utc=$null;invoked=$null}
    $decision.previous_success=$turn.previous_success
    $decision.command_history=$turn.command_history
    # The event's invocation fixes one window even if the helper runs later.
    # A due time alone cannot identify when this turn actually started.
    if ($null -eq $turn.current_time_iso) { return [pscustomobject]$decision }
    $invoked = ConvertFrom-IeInvocationTime $turn.current_time_iso
    $quarter = [TimeSpan]::FromMinutes(15).Ticks
    $start = [DateTimeOffset]::new(($invoked.UtcTicks - ($invoked.UtcTicks % $quarter)),[TimeSpan]::Zero)
    $decision.slot_utc = $start.ToString('yyyy-MM-ddTHH:mm:ssZ',[cultureinfo]::InvariantCulture)
    $decision.invoked = $invoked
    if ($null -ne $turn.due_utc -and ($turn.due_utc -isnot [string] -or $turn.due_utc -cne $decision.slot_utc)) {
        throw 'Conflicting occurrence evidence'
    }
    # Bind all subsequent operations to the original event and approved rule.
    $decision.event_binding = Get-IeDigest "$($turn.turn)/$($turn.automation_id)/$($binding.timing)/$($decision.slot_utc)/$($decision.invoked.UtcTicks)"
    [pscustomobject]$decision
}

function Assert-IeCurrentOrigin($Expected) {
    $current = Get-IeTurnOrigin
    if ($current.mode -cne $Expected.mode -or $current.thread -cne $Expected.thread -or
        $current.turn -cne $Expected.turn -or $current.event_binding -cne $Expected.event_binding -or
        $current.previous_success -cne $Expected.previous_success -or
        $current.command_history -cne $Expected.command_history) {
        throw 'Invoice Entry turn changed during review'
    }
}

function Get-IeOwnerDirectory {
    $user = [Security.Principal.WindowsIdentity]::GetCurrent()
    if ([Environment]::MachineName -cne 'OFFICEASSIST' -or
        $user.Name -ine 'OfficeAssist\OfficeAssistLogin' -or
        $user.User.Value -cne 'S-1-5-21-2400897705-814644915-876046736-1010' -or
        [Security.Principal.WindowsPrincipal]::new($user).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
        $PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or ![Environment]::Is64BitProcess -or
        (Get-Location).Path -ine 'C:\Codex\Wiki Files' -or
        $PSScriptRoot -ine 'C:\Codex\Wiki Files\tools\pr-messaging\release') { throw 'Wrong Invoice Entry context' }
    $dir = 'C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging\InvoiceEntry'
    $checked = @{}
    Assert-IeDirectory $dir
    Assert-PrEvidencePath $dir $checked
    Assert-PrEvidencePath "$dir\owner.lock" $checked
    $dir
}

function Assert-IeOwnerFiles($Directory) {
    # Only inspect transient files while holding the short transition lock.
    $checked = @{}
    foreach ($file in [IO.Directory]::GetFileSystemEntries($Directory)) {
        if ([IO.Path]::GetFileName($file) -cnotin 'owner.lock','owner.state','owner.previous') {
            throw 'Unexpected owner files. Check for an interrupted write.'
        }
        Assert-PrEvidencePath $file $checked
        Assert-IeFile $file
    }
}

function Invoke-IeManager([string]$Action,[hashtable]$Arguments) {
    if ($Action -cnotin 'ReviewPickup','Get','AcceptPickup','StartProcessing') { throw 'Unexpected owner operation' }
    $params = @{ActorProjectRoom='Invoice Entry'; ActorTaskId=$env:CODEX_THREAD_ID}
    & "$PSScriptRoot\..\Manage-ProjectRoomMessage.ps1" -Action $Action @params @Arguments |
        ConvertFrom-Json -ErrorAction Stop
}

function Read-IeInventory {
    $QueuePath = '\\WES-VIDEOEDITOR\BYH-PRMessaging$'
    $inventory = Read-PrPickupInventory
    $rows = @(Get-PrPickupRecords -Root $QueuePath -Inventory $inventory)
    Assert-PrPickupInventory $inventory
    $rows
}

function Test-IeRoute($Record) {
    $rooms = Get-PrPickupRooms
    $Record.source.machine -ceq 'OFFICEASSIST' -and $Record.source.project_room -ceq 'Email Monitor' -and
        $Record.source.task_id -ceq $rooms['Email Monitor'] -and
        $Record.destination.machine -ceq 'OFFICEASSIST' -and $Record.destination.project_room -ceq 'Invoice Entry' -and
        $Record.destination.task_id -ceq $rooms['Invoice Entry'] -and
        $Record.message_type -cin 'request','decision','result' -and !$Record.administrative_closure -and
        $Record.message_id -notlike 'test-*' -and !$Record.payload.synthetic_test
}

function Get-IeDirectKeys([string[]]$Keys) {
    # A new dispatch or today's turn ID alone must never count as a business key.
    if (!$Keys.Count) { throw 'Missing verified direct references' }
    foreach ($key in $Keys) {
        if ($key -notmatch '^(mail|outlook_link|internet_message_id|source_reference|transaction_id|invoice-id|packet|delivery)/\S' -and
            $key -notmatch '^(period|invoice)/[^/\s][^/]*/\S') { throw 'Unexpected direct reference' }
    }
    Get-IeGuardKeys $Keys
}

function Read-IePickupPlan([string[]]$Excluded) {
    $plan = Invoke-IeManager ReviewPickup @{BlockingMessageId=$Excluded}
    if ($plan -isnot [pscustomobject] -or $plan.review_only -isnot [bool] -or !$plan.review_only -or
        $plan.room -isnot [string] -or $plan.room -cne 'Invoice Entry' -or $plan.protected -isnot [array] -or
        $plan.evidence -isnot [string] -or $plan.evidence -cnotmatch '^[A-F0-9]{64}\z' -or
        ($plan.candidates -isnot [long] -and $plan.candidates -isnot [int]) -or $plan.candidates -lt 0 -or
        [bool]$plan.next_for_review -ne ($plan.candidates -gt 0)) { throw 'Incomplete pickup review' }
    $plan
}

function Read-IeSelection($Directory,[string[]]$Blocked,[string[]]$DirectKeys,[string]$AcceptedMessageId) {
    # ReviewPickup already checks the complete inventory, pinned local evidence,
    # holds and duplicates. Only expand aliases or rank resumptions if needed.
    $plan = $null
    if (!$DirectKeys.Count -and !$AcceptedMessageId) {
        $snapshot = Invoke-IeGuard -Directory $Directory -Action Snapshot
        if ($snapshot.status -cne 'Snapshot' -or $snapshot.keys -isnot [array]) { throw 'Owner state unavailable' }
        if (!$snapshot.keys.Count) {
            $plan = Read-IePickupPlan $Blocked
            if ($plan.next_for_review) {
                return Read-IeExactSelection -Plan $plan -Next $plan.next_for_review -Excluded $Blocked
            }
        }
    }
    $local = Get-PrRecipientEvidence
    $rows = @(Read-IeInventory)
    $excluded = @($Blocked) + @(Get-IeGuardExclusions -Directory $Directory -Records $rows)
    $held = @($local.Holds | ForEach-Object { $_.message_id })
    $byId = @{}
    $resumeBlocks = @($excluded) + $held + @($local.BlockingMessageIds)
    if ($DirectKeys.Count) { $wanted = @(Get-IeDirectKeys $DirectKeys) }
    $deniedLinks = @($held + $excluded)
    foreach ($row in $rows) {
        $byId.Add($row.message_id,$row)
        if ($row.destination.project_room -ine 'Invoice Entry') { continue }
        if ($DirectKeys.Count) {
            # Include prior tasks and terminal records in direct duplicate checks.
            $aliases = @(Get-PrPickupKeys $row) + @(Get-PrOwnerWorkKeys $row)
            if ($row.destination.task_id -ceq (Get-PrPickupRooms)['Invoice Entry']) {
                $aliases += @(Get-IeRecordKeys $row)
            }
            foreach ($key in $aliases) {
                if ((Get-IeDigest $key.Trim().ToLowerInvariant()) -cin $wanted) {
                    return [pscustomobject]@{status='ReviewExisting';evidence=$local.Digest;message_id=$row.message_id}
                }
            }
        }
        if ($row.state -cin 'Accepted','Processing' -and !(Test-IeRoute $row)) { $resumeBlocks += $row.message_id }
    }
    if ($DirectKeys.Count) {
        return [pscustomobject]@{status='Review';kind='Direct';keys=$DirectKeys;evidence=$local.Digest}
    }
    # Resolve protected parents before choosing resumable work. Keep unrelated
    # records in the duplicate index even when they can never be selected.
    foreach ($row in $rows) {
        if ($row.state -cnotin 'Accepted','Processing' -or !(Test-IeRoute $row)) { continue }
        try {
            if (!(Test-PrPickupAuthority $row) -or
                (Get-PrPickupDependency $row $byId $deniedLinks @{})) { $resumeBlocks += $row.message_id }
            foreach ($link in @($row.references) + @($row.payload)) {
                if ($link.message_id -in $deniedLinks -or $link.source_message_id -in $deniedLinks -or
                    $link.parent_message_id -in $deniedLinks -or $link.dispatch_id -in $deniedLinks -or
                    @($link.source_message_ids | Where-Object { $_ -in $deniedLinks }).Count) {
                    $resumeBlocks += $row.message_id
                    break
                }
            }
        } catch { $resumeBlocks += $row.message_id }
    }
    if (!$plan -or $excluded.Count -ne $Blocked.Count) { $plan = Read-IePickupPlan $excluded }
    if ($plan.evidence -cne $local.Digest) { throw 'Changed local pickup evidence' }
    $next = $plan.next_for_review
    if ($AcceptedMessageId) {
        # Keep every row in the duplicate index. A new arrival must not
        # substitute for the one exact receipt this token can resume.
        $resumeBlocks += @($rows | Where-Object {
            $_.state -cin 'Accepted','Processing' -and $_.message_id -cne $AcceptedMessageId
        } | ForEach-Object { $_.message_id })
        $next = $null
    }
    if (!$next) {
        $work = Get-PrWorkPlan -Records $rows -ProjectRoom 'Invoice Entry' -Machine OFFICEASSIST -TaskId $env:CODEX_THREAD_ID -BlockingMessageId $resumeBlocks
        $next = $work.next_for_review
        if (!$next) {
            return [pscustomobject]@{status='NoSelection';evidence=$plan.evidence;protected=$plan.protected.Count;set_aside=$work.deferred_or_protected.Count}
        }
    }
    if ($AcceptedMessageId -and ($next.message_id -cne $AcceptedMessageId -or $next.state -cne 'Accepted')) {
        throw 'Receipt no longer eligible'
    }
    Read-IeExactSelection $plan $next $excluded $byId $held $resumeBlocks -Resume:([bool]$AcceptedMessageId -or !$plan.next_for_review)
}

function Read-IeExactSelection($Plan,$Next,[string[]]$Excluded,$ById,$Held,$ResumeBlocks,[switch]$Resume) {
    if ($next -isnot [pscustomobject] -or $next.message_id -isnot [string] -or
        $next.message_id -cnotmatch '^[a-zA-Z0-9][a-zA-Z0-9._-]{2,127}\z' -or
        $next.message_id -in $excluded -or ($Resume -and !$byId)) { throw 'Invalid pickup candidate' }
    $r = Invoke-IeManager Get @{MessageId=$next.message_id}
    if ($r -isnot [pscustomobject] -or !(Test-IeRoute $r) -or $r.message_id -cne $next.message_id -or
        ($byId -and (!$byId[$r.message_id] -or (Get-LtVersion $r) -cne (Get-LtVersion $byId[$r.message_id]))) -or
        !(Test-PrMessageHashValid $r) -or !(Test-PrPickupAuthority $r)) { throw 'Changed owner record' }
    $parentVersion = ''
    if ($r.parent_message_id) {
        $parent = Invoke-IeManager Get @{MessageId=$r.parent_message_id}
        $parentVersion = Get-LtVersion $parent
        if ($parent -isnot [pscustomobject] -or $parent.message_id -cne $r.parent_message_id -or
            ($byId -and (!$byId[$r.parent_message_id] -or $parentVersion -cne (Get-LtVersion $byId[$r.parent_message_id]))) -or
            $r.parent_message_id -in (@($held) + @($excluded)) -or !(Test-PrMessageHashValid $parent)) { throw 'Changed owner dependency' }
    }
    $binding = @{
        MessageId=$r.message_id; DispatchId=$r.dispatch_id; ExpectedHash=$r.payload_hash
        ExpectedVersion=(Get-LtVersion $r); ExpectedConfigHash=$plan.evidence
        ExpectedRecordVersion=$parentVersion; BlockingMessageId=$excluded
    }
    if (!$Resume) {
        if ($r.state -cne 'Queued' -or $next.version -isnot [string] -or $next.version -cne $binding.ExpectedVersion -or
            $next.message_type -cne $r.message_type -or [string]$next.parent_message_id -cne [string]$r.parent_message_id -or
            $r.dispatch_id -cne $next.dispatch_id -or $r.payload_hash -cne $next.payload_hash -or
            "$($next.parent_version)" -cne "$parentVersion") { throw 'Changed queue selection' }
    } elseif ($next.state -cne $r.state -or $r.message_id -in $resumeBlocks -or
        !(Test-PrPickupParent $r) -or !(Test-LtAcceptedNotification $r)) { throw 'Unverified resumption' }
    [pscustomobject]@{status='Review';kind=$r.state;keys=@(Get-IeRecordKeys $r);evidence=$plan.evidence;binding=$binding;record=$r}
}

function Get-IeBindingKeys($Item,[string[]]$Blocked) {
    # Selection evidence stays bound to the original token across shell calls.
    # A changed version, exclusions, policy or parent requires a new decision.
    $b = $Item.binding
    $identity = @($Item.kind,$Item.evidence,@(Get-IeGuardKeys $Item.keys),$b.MessageId,$b.DispatchId,$b.ExpectedHash,
        $b.ExpectedVersion,$b.ExpectedRecordVersion,@($Blocked | Sort-Object -Unique),
        @($b.BlockingMessageId | Sort-Object -Unique))
    "review/$(Get-IeDigest (ConvertTo-Json -InputObject $identity -Depth 5 -Compress))"
    $Item.keys
}

function Test-IeWorkBoundary($Guard,[string]$Token,$Record) {
    # Only after a verified selection or exact readback. No external work has
    # been authorized yet. A missing/uncertain manager reply never gets here.
    $version=Get-LtVersion $Record
    $gate=Invoke-IeGuard @Guard -Action Boundary -Token $Token -ExpectedPhase InFlight -Evidence $version
    if ($gate.status -ceq 'Current') { return }
    if ($gate.status -cne 'Yielded') { throw 'Check owner checkpoint. No business authority.' }
    [pscustomobject]@{
        status='Yielded'; message_id=$Record.message_id; state=$Record.state
        version=$version; business_action_performed=$false
    }
}

function Start-IeReviewedItem($Item,$Origin,$Guard,[string]$Token) {
    if ($Item.kind -ceq 'Direct') { return }
    $b = $Item.binding
    $r = $Item.record
    $exact = @{MessageId=$b.MessageId}
    if ($Item.kind -ceq 'Queued') {
        $b.EvidenceReviewed = $true
        Assert-IeCurrentOrigin $Origin
        $stop=Test-IeWorkBoundary $Guard $Token $r
        if ($stop) { return $stop }
        $confirmation = Invoke-IeManager AcceptPickup $b
        $r = Invoke-IeManager Get $exact
        if ($confirmation.state -cne 'Accepted' -or $r.state -cne 'Accepted' -or
            !$confirmation.receipt -or $confirmation.business_action_performed -isnot [bool] -or
            $confirmation.business_action_performed -or $r.payload_hash -cne $b.ExpectedHash -or
            $r.message_id -cne $b.MessageId -or $r.dispatch_id -cne $b.DispatchId -or
            $confirmation.version -cne (Get-LtVersion $r) -or
            (Get-LtVersion $confirmation.receipt) -cne (Get-LtVersion $r.receipt) -or
            !(Test-PrPickupParent $r) -or !(Test-LtAcceptedNotification $r)) { throw 'Reconcile exact receipt' }
        return $r
    }
    if ($r.state -ceq 'Accepted') {
        Assert-IeCurrentOrigin $Origin
        $stop=Test-IeWorkBoundary $Guard $Token $r
        if ($stop) { return $stop }
        $started = Invoke-IeManager StartProcessing @{
            RequireReviewedStart=$true
            MessageId=$r.message_id; ExpectedHash=$r.payload_hash; ExpectedVersion=(Get-LtVersion $r)
        }
        $saved = Invoke-IeManager Get $exact
        if ($saved.state -cne 'Processing' -or (Get-LtVersion $started) -cne (Get-LtVersion $saved) -or
            $saved.message_id -cne $b.MessageId -or $saved.dispatch_id -cne $b.DispatchId -or
            $saved.payload_hash -cne $b.ExpectedHash -or $saved.events.Count -ne ($r.events.Count + 1) -or
            $saved.events[-1].event -cne 'ProcessingStarted' -or
            (Get-LtVersion $saved.receipt) -cne (Get-LtVersion $r.receipt) -or
            !(Test-PrPickupParent $saved) -or !(Test-LtAcceptedNotification $saved)) { throw 'Reconcile processing' }
        return $saved
    }
    if ($r.state -cne 'Processing') { throw 'Unexpected work state' }
    $r
}

# Project only fields from the exact manager Get performed after the write.
# No email, invoice, authorization details or free text in the handoff.
function Get-IeStepReadback($Record) {
    if (!$Record) { return }
    $receipt=$Record.receipt
    if (!$env:CODEX_TOOL_CALL_ID -or !$receipt -or $Record.result -or $Record.administrative_closure -or
        $receipt.message_id -cne $Record.message_id -or $receipt.dispatch_id -cne $Record.dispatch_id -or
        $receipt.payload_hash -cne $Record.payload_hash) { throw 'Missing exact pickup readback' }
    [pscustomobject]@{
        message_id=$Record.message_id; dispatch_id=$Record.dispatch_id; payload_hash=$Record.payload_hash
        state=$Record.state; version=Get-LtVersion $Record; receipt_version=Get-LtVersion $receipt
        result=$null; administrative_closure=$null
        receipt=[pscustomobject]@{
            message_id=$receipt.message_id; dispatch_id=$receipt.dispatch_id; payload_hash=$receipt.payload_hash
            project_room=$receipt.project_room; machine=$receipt.machine; task_id=$receipt.task_id
            accepted_at_utc=$receipt.accepted_at_utc
        }
    }
}

function Invoke-IeOwner {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][ValidateSet('Review','Begin','Cancel','Skip','Checkpoint','Continue','Isolate')][string]$Action,
        [string[]]$DirectKeys, [string[]]$BlockingMessageId=@(), [string]$Token, [string]$Evidence,
        [string]$AcceptedMessageId,
        [switch]$EvidenceReviewed
    )
    $ErrorActionPreference = 'Stop'
    $origin = Get-IeTurnOrigin
    if ($origin.mode -ceq 'Scheduled') {
        if ($DirectKeys.Count) { throw 'Scheduled work cannot start a direct request' }
        if (!$origin.slot_utc) { return [pscustomobject]@{status='SkipSlot'} }
    }
    if ($Action -ceq 'Review' -and $Token) { throw 'Finish or cancel the original review first' }
    if ($Action -cne 'Review' -and !$Token) { throw 'Expected original token' }
    if ($Action -ceq 'Begin' -and !$EvidenceReviewed) { throw 'Missing owner review' }
    if ($AcceptedMessageId -and ($Action -cne 'Begin' -or $DirectKeys.Count)) { throw 'Unexpected receipt continuation' }
    Assert-PrPickupOwner 'Invoice Entry' $origin.thread $env:COMPUTERNAME
    $guard = @{Directory=(Get-IeOwnerDirectory); Mode=$origin.mode; SlotUtc=$origin.slot_utc; TurnId=$origin.turn}
    if ($origin.previous_success) { $guard.PreviousSuccess=$origin.previous_success }
    $guard.CommandHistory=$origin.command_history
    if ($origin.mode -ceq 'Scheduled') { $guard.EventBinding=$origin.event_binding }
    if ($null -ne $origin.invoked) { $guard.Invoked=$origin.invoked }
    if ($Action -cin 'Checkpoint','Isolate','Cancel') {
        $phase = if ($Action -eq 'Cancel') { 'Review' } else { 'InFlight' }
        $end = if ($Action -eq 'Cancel') { 'Checkpoint' } else { $Action }
        return Invoke-IeGuard @guard -Action $end -Token $Token -ExpectedPhase $phase -Evidence $Evidence
    }
    if ($Action -cin 'Continue','Skip') {
        $phase = if ($Action -ceq 'Skip') { 'Review' } else { 'InFlight' }
        if ($Action -ceq 'Skip' -and !$BlockingMessageId.Count) { throw 'Supply the set-aside IDs' }
        $scan = Invoke-IeGuard @guard -Action Continue -Token $Token -ExpectedPhase $phase -Evidence $Evidence
    } elseif ($Action -ceq 'Review') {
        $scan = Invoke-IeGuard @guard -Action Reserve
    } else {
        $check = Invoke-IeGuard @guard -Action Check -Token $Token -AcceptedMessageId $AcceptedMessageId
        if ($check.status -cne 'Current') { return $check }
    }
    if ($Action -cne 'Begin' -and $scan.status -cne 'Reserved') { return $scan }

    # Only the read-only scan may be discarded on failure. Once Begin is
    # attempted, never release ownership on an exception or uncertain reply.
    try {
        $selection = Read-IeSelection $guard.Directory $BlockingMessageId $DirectKeys $AcceptedMessageId
        # The queue read can take time. Recheck outside both locks before
        # binding a selection or advancing an existing review to InFlight.
        Assert-IeCurrentOrigin $origin
        if ($selection.status -ceq 'Review') {
            $keys = @(Get-IeBindingKeys $selection $BlockingMessageId)
            $null = Get-IeGuardKeys $keys
        } elseif ($Action -ceq 'Begin') {
            throw 'Selection no longer eligible. Cancel the unchanged review.'
        }
    } catch {
        if ($Action -cne 'Begin') {
            $release = Invoke-IeGuard @guard -Action Checkpoint -Token $scan.token -ExpectedPhase Scanning -Evidence (Get-IeDigest 'Scan failed before action')
            if ($release.status -cne 'Released') { throw 'Inspect interrupted scan' }
        }
        throw
    }
    if ($Action -cne 'Begin') {
        if ($selection.status -cne 'Review') {
            $release = Invoke-IeGuard @guard -Action Checkpoint -Token $scan.token -ExpectedPhase Scanning -Evidence $selection.evidence
            if ($release.status -cne 'Released') { throw 'Inspect incomplete scan' }
            return $selection
        }
        $bound = Invoke-IeGuard @guard -Action Bind -Token $scan.token -WorkKeys $keys
        if ($bound.status -ceq 'Busy') {
            throw "Scan bind busy. Inspect stopped scan $($scan.reference)."
        }
        if ($bound.status -cne 'Acquired') { return $bound }
        # Keep this reference in the owner's private turn. Read business data
        # via the exact manager Get only, never in a scheduler summary.
        return [pscustomobject]@{
            status='Review'; kind=$selection.kind; token=$bound.token; reference=$bound.reference
            message_id=$selection.binding.MessageId; version=$selection.binding.ExpectedVersion
            state=$selection.record.state; dispatch_id=$selection.binding.DispatchId; payload_hash=$selection.binding.ExpectedHash
            parent_version=$selection.binding.ExpectedRecordVersion; evidence=$selection.evidence
        }
    }
    $begin = Invoke-IeGuard @guard -Action Begin -Token $Token -WorkKeys $keys -AcceptedMessageId $AcceptedMessageId
    if ($begin.status -cne 'Started') { return $begin }
    $current = Start-IeReviewedItem $selection $origin $guard $Token
    if ($current.status -ceq 'Yielded') { return $current }
    Assert-IeCurrentOrigin $origin
    if ($selection.kind -ceq 'Queued') {
        if ($current.state -cne 'Accepted') { throw 'Expected receipt checkpoint' }
        $readback=Get-IeStepReadback $current
        $version=Get-LtVersion $current
        $selection.kind='Accepted'
        $selection.binding.ExpectedVersion=$version
        $selection.keys=@(Get-IeRecordKeys $current)
        $acceptedKeys=@(Get-IeBindingKeys $selection $BlockingMessageId)
        $next=Invoke-IeGuard @guard -Action Receipt -Token $Token -ExpectedPhase InFlight -Evidence $version -WorkKeys $acceptedKeys -AcceptedMessageId $current.message_id
        if ($next.status -cnotin 'Acquired','Yielded') { throw 'Reconcile recorded receipt before continuing' }
        return [pscustomobject]@{
            status=if ($next.status -ceq 'Acquired') { 'ReceiptVerified' } else { 'Yielded' }
            token=$next.token; reference=$next.reference; message_id=$current.message_id
            state='Accepted'; version=$version; business_action_performed=$false
            dispatch_id=$current.dispatch_id; payload_hash=$current.payload_hash
            receipt_version=Get-LtVersion $current.receipt
            command=$env:CODEX_TOOL_CALL_ID; readback=$readback
        }
    }
    if ($current) {
        $stop=Test-IeWorkBoundary $guard $Token $current
        if ($stop) { return $stop }
    }
    [pscustomobject]@{
        status='InFlight'; kind=$selection.kind; message_id=$current.message_id
        business_action_performed=$false
        state=$current.state; dispatch_id=$current.dispatch_id; payload_hash=$current.payload_hash
        receipt_version=$(if ($current) { Get-LtVersion $current.receipt })
        command=$env:CODEX_TOOL_CALL_ID
        readback=$(if ($AcceptedMessageId) { Get-IeStepReadback $current })
        version=if ($current) { Get-LtVersion $current }
    }
}
