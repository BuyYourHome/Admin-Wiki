# Recipient work selection and a read-only Dashboard projection of the same records.
# No polling, second store, transport operation or business action.
. "$PSScriptRoot\low-token\Common.ps1"

$script:Reasons = @{
    MissingSource   = @('Source unavailable', 'Locate the original email or document and verify its identity.')
    Dependency      = @('Waiting for related work', 'Verify the prerequisite or correction with its owner.')
    DuplicateRisk   = @('Possible duplicate', 'Compare the original source and prior actions before continuing.')
    Approval        = @('Decision pending', 'Check the exact decision in the owning chat. Do not repeat the request.')
    Technical       = @('Technical blocker', 'Verify access or the required service before continuing.')
    UncertainAction = @('Action unconfirmed', 'Reconcile the evidence with the owner. Do not repeat the action.')
    Blocked         = @('Blocked result', 'Review the original request and final blocker in the owning room.')
    Transport       = @('Delivery unconfirmed', 'The dispatcher must reconcile this notification. Do not resend.')
    InFlight        = @('Awaiting a verified receipt', 'Allow the current attempt to finish. Reconcile before any further action.')
    Exhausted       = @('Attempt limit reached', 'Review delivery evidence with the dispatcher. Do not resend.')
    Evidence        = @('Evidence needs review', 'Check the original record, receipt and status history before proceeding.')
}

function ConvertTo-PrUtc($Value) {
    if ($null -eq $Value -or !$Value) { return }
    if ($Value -is [datetime]) {
        if ($Value.Kind -eq [DateTimeKind]::Unspecified) { throw 'Timestamp missing zone' }
        return $Value.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    }
    if ([string]$Value -cnotmatch '^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,7})?(?:Z|[+-]\d\d:\d\d)$') { throw 'Invalid timestamp' }
    ([datetimeoffset]::Parse($Value,[Globalization.CultureInfo]::InvariantCulture)).UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ')
}

function Get-PrControl($Record) {
    # Ordinary progress notes cannot dismiss a deferral. A resume names exactly
    # the open token. A stale concurrent resume cannot clear a newer deferral.
    if (!$Record.status_updates -and !$Record.events) { return }
    $updates = @($Record.status_updates | Where-Object { $_.detail -match '^\s*PR-(DEFER|RESUME|REVIEW)' })
    $events = @($Record.events | Where-Object { $_.event -ceq 'StatusUpdated' -and $_.detail -match '^\s*PR-(DEFER|RESUME|REVIEW)' })
    if ($updates.Count -ne $events.Count) { throw 'Unpaired deferral history' }
    $open = $null
    $seen = @{}
    $reviews = @{}
    for ($i=0; $i -lt $updates.Count; $i++) {
        $e = $events[$i]
        $actor = $e.actor
        $d = $Record.destination
        if ($e.detail -cne $updates[$i].detail -or $updates[$i].machine -cne $d.machine -or
            $actor.machine -cne $d.machine -or $actor.project_room -cne $d.project_room -or
            $actor.task_id -cne $d.task_id) { throw 'Deferral identity mismatch' }
        if ($e.detail -cmatch '^PR-DEFER/1 (MissingSource|Dependency|DuplicateRisk|Approval|Technical|UncertainAction) (\S+) ([0-9a-f]{32})\z') {
            $reason, $due, $token = $Matches[1], $Matches[2], $Matches[3]
            if ($open -or $seen.ContainsKey($token)) { throw 'Conflicting deferral history' }
            $seen[$token] = $true
            $open = [pscustomobject]@{reason=$reason; token=$token; dueAt=if ($due -ne '-') {ConvertTo-PrUtc $due}}
        } elseif ($e.detail -cmatch '^PR-REVIEW/1 ([0-9a-f]{32}) (Investigate|ReviewResume|RevisitLater|ReviewDismissal|Instructions) ([0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12})\z') {
            if (!$open -or $open.token -cne $Matches[1] -or $reviews.ContainsKey($Matches[3]) -or
                [guid]$Matches[3] -eq [guid]::Empty) { throw 'Unverified review history' }
            $reviews[$Matches[3]] = $true
        } elseif ($e.detail -cmatch '^PR-RESUME/1 ([0-9a-f]{32})\z') {
            if (!$open -or $open.token -cne $Matches[1]) { throw 'Stale resolution' }
            $open = $null
        } else { throw 'Invalid deferral control' }
    }
    $open
}

function Test-PrOwnedWork($Record) {
    if ($Record.authoritative -isnot [bool] -or !$Record.authoritative -or $Record.administrative_closure -or
        !$Record.destination.task_id -or !$Record.destination.machine -or !$Record.destination.project_room -or
        $Record.state -cnotin @('Accepted','Processing') -or $Record.result -or
        $Record.payload.synthetic_test -eq $true -or $Record.payload_hash -cnotmatch '^[0-9a-f]{64}$') { return $false }
    # Compare the ordinary immutable serialization first. Only older cross-runtime
    # records need the manager's slower legacy escaping and date checks.
    if ($Record.payload_hash -cne (Get-LtPayloadHash $Record) -and !(Test-PrMessageHashValid $Record)) { return $false }
    if (!(Test-LtAcceptedNotification $Record -IntegrityAlreadyValid)) { return $false }
    $attempts = @($Record.attempts)
    if ($attempts.Count -ne $Record.attempt_count -or $attempts.Count -gt $Record.max_attempts) { return $false }
    $attemptIds = @{}
    for ($i=0; $i -lt $attempts.Count; $i++) {
        $a = $attempts[$i]
        if (!$a.attempt_id -or $attemptIds.ContainsKey($a.attempt_id) -or !$a.completed_at_utc -or ($a.outcome -cne 'NotDelivered' -and
            !($a.outcome -ceq 'Delivered' -and $i -eq $attempts.Count-1))) { return $false }
        $attemptIds[$a.attempt_id] = $true
    }
    return $true
}

function Test-PrClosedException($Record) {
    if (!$Record.administrative_closure) { return $false }
    try { return (Test-PrAdministrativeClosure $Record) } catch { return $false }
}

function Get-PrDeferredAttention {
    param([AllowNull()][object[]]$Records, $TrackedEmailRecords)
    $items = [Collections.Generic.List[object]]::new()
    $status = 'available'
    $seen = @{}
    foreach ($r in $Records) {
        if (!$r -or !$r.message_id -or !$r.state) { $status = 'partial'; continue }
        # Quick exit for ordinary traffic. No payload verification on every historical completion.
        if ($r.state -in @('Completed','Rejected as Wrong Room')) { continue }
        if ($r.state -eq 'Queued' -and !$r.attempt_count -and !$r.attempts -and !$r.receipt -and !$r.result -and $r.max_attempts -gt 0) { continue }
        if ($r.payload.synthetic_test -eq $true -or $r.result.data.synthetic_test -eq $true) { continue }
        $room = [string]$r.destination.project_room
        $machine = [string]$r.destination.machine
        if ($room -cnotmatch '^[A-Za-z0-9][A-Za-z0-9 .&()/,_-]{0,79}\z' -or $machine -cnotmatch '^[A-Za-z0-9][A-Za-z0-9-]{0,62}\z') {
            $status = 'partial'; continue
        }
        if ($room -eq 'Email Monitor' -and $machine -eq 'OFFICEASSIST' -and $r.state -ne 'Delivery Ambiguous' -and
            $null -ne $TrackedEmailRecords -and $TrackedEmailRecords.Contains("$($r.message_id):$($r.payload_hash)")) { continue }
        $due = $null
        $created = $null
        $scope = 'item'
        try {
            if ($r.administrative_closure) {
                if (Test-PrClosedException $r) { continue }
                throw 'Unverified closure'
            }
            if ($r.state -in @('Accepted','Processing')) {
                $control = Get-PrControl $r
                if (!$control) { continue }
                if (!(Test-PrOwnedWork $r)) { throw 'Unverified deferral' }
                $code = $control.reason
                $due = $control.dueAt
            } elseif ($r.state -eq 'Delivery Ambiguous') {
                $code = 'Transport'
                $scope = 'destination'
            } elseif ($r.state -eq 'Delivery Attempted') {
                $code = 'InFlight'
                $scope = 'destination'
            } elseif ($r.state -eq 'Queued') {
                if ($r.max_attempts -lt 1) { throw 'Invalid attempt limit' }
                if ($r.receipt -or $r.result -or $r.attempt_count -ne @($r.attempts).Count -or
                    @($r.attempts | Where-Object { $_.outcome -cne 'NotDelivered' -or !$_.attempt_id -or !$_.completed_at_utc }).Count) {
                    $code = 'Transport'
                    $scope = 'destination'
                } elseif ($r.attempt_count -ge $r.max_attempts) { $code = 'Exhausted' }
                else { continue }
            } elseif ($r.state -eq 'Blocked') { $code = 'Blocked' }
            elseif ($r.state -eq 'Needs Wes') { $code = 'Approval' }
            else { $status = 'partial'; continue }
        } catch { $status = 'partial'; $code = 'Evidence' }
        try {
            $created = ConvertTo-PrUtc $r.created_at_utc
            if (!$due) { $due = ConvertTo-PrUtc $r.payload.due_at_utc }
        } catch { $status = 'partial' }
        $ref = (Get-PrMessageDigest $r.message_id).Substring(0,16)
        if ($seen.ContainsKey($ref)) { $status = 'partial'; continue }
        $seen[$ref] = $true
        $items.Add([pscustomobject]@{
            room=$room; machine=$machine; ref=$ref; count=1; scope=$scope
            reason=$script:Reasons[$code][0]; nextAction=$script:Reasons[$code][1]
            createdAt=$created; dueAt=$due
            priority=if ($due -or $r.payload.time_sensitive -eq $true) {'time-sensitive'} else {'routine'}
        })
    }
    [pscustomobject]@{status=$status; total=$items.Count; items=$items.ToArray()}
}

# Index explicit identities, never full email text or fuzzy subject matches.
# The owner still checks unstructured references and business dependencies.
function Get-PrOwnerWorkKeys($r) {
    # Preserve the pre-workflow duplicate key across different workflow IDs and
    # historical untracked work. The stored message hash still covers the link.
    if ('pr-workflow-v1' -in $r.references.reference_id) {
        $withoutLink = [ordered]@{
            message_type=$r.message_type; parent_message_id=$r.parent_message_id
            source=$r.source; destination=$r.destination; authorization=$r.authorization
            references=@($r.references | Where-Object { $_.reference_id -ine 'pr-workflow-v1' })
            payload=$r.payload
        }
        "hash/$(Get-LtPayloadHash $withoutLink)"
    }
    # The transport review build uses the unchanged Get-PrWorkKeys below.
    # Only these owners can treat a missing link with a real ID as display text.
    $mailId = $false
    if ($r.destination.machine -ceq 'OFFICEASSIST' -and $r.destination.project_room -cin 'Email Monitor','Invoice Entry') {
        foreach ($source in @($r.payload) + @($r.references)) {
            $id = $source.outlook_message_id
            if ($id -is [string] -and $id.Trim() -and $id.Trim() -inotmatch '^(unavailable|none|unknown|n/a)$') {
                $mailId = $true
                break
            }
        }
    }
    foreach ($key in (Get-PrWorkKeys $r)) {
        if (!$mailId -or $key -ine 'outlook_link/unavailable') { $key }
    }
}

function Get-PrWorkKeys($r) {
    if ($r.dispatch_id) { "dispatch/$($r.dispatch_id)" }
    if ($r.payload_hash) { "hash/$($r.payload_hash)" }
    foreach ($source in @($r.payload) + @($r.references)) {
        foreach ($name in 'outlook_message_id','outlook_link','internet_message_id','source_message_id','source_reference','transaction_id') {
            $v = $source.$name
            if ($v -is [string] -and $v.Trim()) {
                if ($name -in 'source_message_id','outlook_message_id') { "mail/$($v.Trim())" }
                else { "$name/$($v.Trim())" }
            }
        }
        if ($source.invoice_number) {
            $vendor = ([string]$source.vendor).Trim().ToLowerInvariant()
            "invoice/$vendor/$($source.invoice_number)"
        }
    }
    foreach ($ref in $r.references) {
        if ($ref.message_id) { "mail/$($ref.message_id)" }
    }
}

function Get-PrWorkPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Records,
        [Parameter(Mandatory)][string]$ProjectRoom,
        [Parameter(Mandatory)][string]$TaskId,
        [Parameter(Mandatory)][string]$Machine,
        [string[]]$BlockingMessageId = @(),
        [string[]]$ExcludeCandidateId = @()
    )
    # Return review candidates only. Never claim, accept, resume, send, or perform an action.
    $pending = [Collections.Generic.List[object]]::new()
    $review = [Collections.Generic.List[object]]::new()
    $byKey = [hashtable]::new([StringComparer]::Ordinal)
    $byId = @{}
    $eligible = [Collections.Generic.List[object]]::new()
    $pair = $Machine -ceq 'OFFICEASSIST' -and $ProjectRoom -cin 'Invoice Entry','Email Monitor'
    if ($pair) {
        # Keep this import local to the review. Other rooms and Dashboard
        # continue to use the general selector without loading pickup code.
        . "$PSScriptRoot\RecipientPickup.ps1"
        $rooms = Get-PrPickupRooms
        $pair = $TaskId -ceq $rooms[$ProjectRoom]
    }
    if ($pair) {
        $peer = if ($ProjectRoom -ceq 'Email Monitor') { 'Invoice Entry' } else { 'Email Monitor' }
        $index = New-PrPickupIndex $Records
        $held = @($BlockingMessageId) + @(Get-PrRetiredNoticeId) + @(Get-PrRetiredRepairId)
    }
    foreach ($r in $Records) {
        if ($r.destination.machine -cne $Machine -or $r.destination.task_id -cne $TaskId -or
            $r.destination.project_room -cne $ProjectRoom) { continue }
        if (!$r.message_id -or $byId.ContainsKey($r.message_id)) { throw 'Missing or duplicate record identity' }
        $byId[$r.message_id] = $r
        if (Test-PrClosedException $r) { continue }
        $keys = @(Get-PrOwnerWorkKeys $r)
        foreach ($key in $keys) {
            if (!$byKey.ContainsKey($key)) { $byKey[$key] = $r.message_id }
            elseif ($byKey[$key] -ne $r.message_id) { $byKey[$key] = $null }
        }
        if ($r.state -notin @('Accepted','Processing')) { continue }
        $code = $null
        $control = $null
        $created = $null
        try {
            if (!(Test-PrOwnedWork $r)) { throw 'Invalid receipt or attempts' }
            $created = ConvertTo-PrUtc $r.created_at_utc
            if (!$created) { throw 'No creation timestamp' }
            $control = Get-PrControl $r
            if ($control) { $code = $control.reason }
            elseif ($Machine -ceq 'WESSTUDIO' -and (Test-LtStudioHandoff $r)) {
                # The monitored setup pair resumes through its owner-specific review.
                $code = 'Dependency'
            }
            elseif ($Machine -ceq 'OFFICEASSIST' -and 'pr-workflow-v1' -in $r.references.reference_id -and
                (($ProjectRoom -ceq 'Doc Scan' -and $r.source.project_room -cin 'Email Monitor','Invoice Entry') -or
                 ($r.source.project_room -ceq 'Doc Scan' -and $ProjectRoom -cin 'Email Monitor','Invoice Entry'))) {
                # These owners resume through the scan-specific dependency and filing checks.
                $code = 'Dependency'
            }
            elseif ([string]::IsNullOrWhiteSpace($r.authorization.authorized_by) -or
                [string]::IsNullOrWhiteSpace($r.authorization.instruction)) { $code = 'Approval' }
        } catch { $code = 'Evidence' }
        $row = [pscustomobject]@{
            message_id=$r.message_id; ref=(Get-PrMessageDigest $r.message_id).Substring(0,16)
            state=$r.state; created=$created; reason=$code
            resume_token=if ($control -and $code -ne 'Evidence') { $control.token }
        }
        if ($code) { $review.Add($row) }
        else { $pending.Add([pscustomobject]@{row=$row; record=$r; keys=$keys}) }
    }
    foreach ($p in $pending) {
        $r = $p.record
        $row = $p.row
        if ($r.message_id -in $ExcludeCandidateId -or $r.dispatch_id -in $ExcludeCandidateId -or
            $r.message_id -in $BlockingMessageId) {
            $row.reason = 'Dependency'
        } elseif ($pair -and $r.source.project_room -ieq $peer) {
            # A result shares its source with the original request. Compare
            # returns by their parent and delivery instead of treating the
            # returned evidence as a second request to perform the action.
            try {
                if ($r.source.machine -cne $Machine -or $r.source.project_room -cne $peer -or
                    $r.source.task_id -cne $rooms[$peer] -or $r.message_type -cnotin 'request','decision','result') {
                    $row.reason = 'Evidence'
                } elseif (Get-PrPickupProtection $r $held @()) { $row.reason = 'Dependency' }
                elseif ($index.conflicts.ContainsKey($r.message_id)) { $row.reason = 'DuplicateRisk' }
                elseif (Get-PrPickupDependency $r $index.byId $held $index.conflicts) { $row.reason = 'Dependency' }
                elseif (!(Test-PrPickupAuthority $r)) { $row.reason = 'Approval' }
            } catch { $row.reason = 'Evidence' }
        } else {
            foreach ($key in $p.keys) {
                if ($byKey[$key] -ne $r.message_id) { $row.reason = 'DuplicateRisk'; break }
            }
            if ($r.parent_message_id -and $byId.ContainsKey($r.parent_message_id) -and
                !(Test-LtCompleted $byId[$r.parent_message_id])) { $row.reason = 'Dependency' }
        }
        if ($row.reason) { $review.Add($row) } else { $eligible.Add($row) }
    }
    $ordered = @($eligible | Sort-Object @{Expression={if ($_.state -ceq 'Processing') {0} else {1}}},created,message_id)
    [pscustomobject]@{
        review_only=$true; next_for_review=$ordered[0]
        independent_candidates=$ordered.Count; deferred_or_protected=@($review | Sort-Object created,message_id)
    }
}

function Set-PrWorkDeferral {
    [CmdletBinding(DefaultParameterSetName='Defer')]
    param(
        [Parameter(Mandatory)][string]$MessageId,
        [Parameter(Mandatory)][string]$ProjectRoom,
        [Parameter(Mandatory)][ValidatePattern('^[0-9a-f]{64}$')][string]$ExpectedHash,
        [Parameter(Mandatory,ParameterSetName='Defer')]
        [ValidateSet('MissingSource','Dependency','DuplicateRisk','Approval','Technical','UncertainAction')][string]$Reason,
        [Parameter(ParameterSetName='Defer')][string]$DueUtc,
        [Parameter(Mandatory,ParameterSetName='Resume')][ValidatePattern('^[0-9a-f]{32}$')][string]$ResolvedToken,
        [Parameter(Mandatory,ParameterSetName='Review')][ValidatePattern('^[0-9a-f]{32}$')][string]$ReviewToken,
        [Parameter(Mandatory,ParameterSetName='Review')][guid]$OwnerTurn,
        [Parameter(Mandatory,ParameterSetName='Review')][string]$ReviewAction,
        [Parameter(Mandatory,ParameterSetName='Review')]
        [Parameter(Mandatory,ParameterSetName='Resume')][switch]$EvidenceReviewed,
        [string]$QueuePath = '\\WES-VIDEOEDITOR\BYH-PRMessaging$'
    )
    $ErrorActionPreference = 'Stop'
    $token = $null
    $manager = Join-Path $PSScriptRoot 'Manage-ProjectRoomMessage.ps1'
    $identity = @{QueuePath=$QueuePath; MessageId=$MessageId}
    $r = & $manager @identity -Action Get | ConvertFrom-Json
    if (!$env:CODEX_THREAD_ID -or !$env:COMPUTERNAME -or $r.message_id -cne $MessageId -or
        $r.payload_hash -cne $ExpectedHash -or $r.destination.task_id -cne $env:CODEX_THREAD_ID -or
        $r.destination.machine -cne $env:COMPUTERNAME -or $r.destination.project_room -cne $ProjectRoom -or
        !(Test-PrOwnedWork $r)) { throw 'Verified owning room and accepted message required' }
    $open = Get-PrControl $r
    if ($PSCmdlet.ParameterSetName -eq 'Review') {
        # The owner checks the actual turn. A GUID, Dashboard click or copy is
        # never authority to resolve, dismiss, replay or perform business work.
        if (!$EvidenceReviewed -or !$open -or $ReviewToken -cne $open.token -or $OwnerTurn -eq [guid]::Empty -or
            $ReviewAction -cnotin @('Investigate','ReviewResume','RevisitLater','ReviewDismissal','Instructions')) {
            throw 'Verify the owner instruction and current deferral'
        }
        $token = $open.token
        $detail = "PR-REVIEW/1 $token $ReviewAction $OwnerTurn"
        foreach ($u in $r.status_updates) {
            if ($u.detail -clike "PR-REVIEW/1 * $OwnerTurn") {
                if ($u.detail -cne $detail) { throw 'Owner turn already recorded for another decision' }
                return [pscustomobject]@{message_id=$MessageId; state=$r.state; deferred=$true; reason=$open.reason; resume_token=$token; changed=$false}
            }
        }
    } elseif ($PSCmdlet.ParameterSetName -eq 'Resume') {
        if (!$EvidenceReviewed -or !$open -or $ResolvedToken -cne $open.token) { throw 'Review the current deferral before resuming' }
        $detail = "PR-RESUME/1 $ResolvedToken"
    } else {
        if ($open) { throw 'Already deferred' }
        if ($Reason -cnotin $script:Reasons.Keys) { throw 'Use the exact reason code' }
        $due = if ($DueUtc) { ConvertTo-PrUtc $DueUtc } else { '-' }
        $token = [guid]::NewGuid().ToString('N')
        $detail = "PR-DEFER/1 $Reason $due $token"
    }
    # The existing queue manager serializes each status append. Verify the
    # resulting history. If an append raced another writer, never auto-retry.
    $after = & $manager @identity -Action Update -ActorTaskId $env:CODEX_THREAD_ID -ActorProjectRoom $ProjectRoom -ExpectedHash $ExpectedHash -ExpectedVersion (Get-LtVersion $r) -Detail $detail | ConvertFrom-Json
    $current = Get-PrControl $after
    if ($after.message_id -cne $MessageId -or $after.dispatch_id -cne $r.dispatch_id -or
        $after.payload_hash -cne $ExpectedHash -or !(Test-PrOwnedWork $after) -or
        $after.status_updates[-1].detail -cne $detail -or
        ($ResolvedToken -and $current) -or (!$ResolvedToken -and $current.token -cne $token)) {
        throw 'Unconfirmed status update. Reconcile the original message. Do not retry.'
    }
    [pscustomobject]@{message_id=$MessageId; state=$after.state; deferred=[bool]$current; reason=$current.reason; resume_token=$current.token; changed=$true}
}

function Find-PrWorkReference {
    param([AllowEmptyCollection()][object[]]$Records, [ValidatePattern('^[0-9a-f]{16}$')][string]$Reference)
    $found = @($Records | Where-Object { (Get-PrMessageDigest $_.message_id).Substring(0,16) -ceq $Reference })
    if ($found.Count -ne 1 -or $found[0].authoritative -isnot [bool] -or !$found[0].authoritative -or
        !(Test-PrMessageHashValid $found[0])) { throw 'Reference not uniquely verified in this room' }
    [pscustomobject]@{review_only=$true; message_id=$found[0].message_id; state=$found[0].state}
}

function Test-PrPickupParent($Record) {
    (Test-PrOwnedWork $Record) -and !(Get-PrControl $Record)
}

# Cache only in this process and invalidate on any file change. Never reuse a
# caller's objects or treat cached data as authority to write a receipt.
function Get-PrPickupRecords {
    param([string]$Root, [hashtable]$Inventory, [switch]$Partial, [switch]$IncludeDocScan, [switch]$Studio)
    $next = @{}
    if (!$Partial -and $script:pickupRoot -cne $Root) { $script:pickupCache = @{} }
    foreach ($id in $Inventory.Keys) {
        Assert-LtId $id
        $prior = if (!$Partial) { $script:pickupCache[$id] }
        if (!$prior -or $prior.stamp -cne $Inventory[$id]) {
            $path = Join-Path (Join-Path $Root 'records') "$id.json"
            $prior = @{stamp=$Inventory[$id]; text=[IO.File]::ReadAllText($path,[Text.UTF8Encoding]::new($false,$true))}
        }
        $record = $prior.text | ConvertFrom-Json -ErrorAction Stop
        if ($record -isnot [pscustomobject] -or $record.message_id -isnot [string] -or
            $record.message_id -cne $id) { throw 'Record identity differs from filename' }
        $next.Add($id,$prior)
        if ($Studio) {
            # Historical task and machine changes must remain visible for deduplication.
            if ($record.destination.project_room -in 'Jean Wright','Create PR' -or
                $record.source.project_room -in 'Jean Wright','Create PR') { $record }
        } elseif ($record.destination.machine -ieq 'OFFICEASSIST' -and
            ($record.destination.project_room -in 'Email Monitor','Invoice Entry' -or
             ($IncludeDocScan -and $record.destination.project_room -ieq 'Doc Scan'))) { $record }
    }
    # A narrow confirmation must neither trust nor evict the full snapshot.
    if (!$Partial) {
        $script:pickupCache = $next
        $script:pickupRoot = $Root
    }
}

Export-ModuleMember -Function Get-PrDeferredAttention, Get-PrWorkPlan, Set-PrWorkDeferral, Find-PrWorkReference, Test-PrClosedException, Get-PrWorkKeys, Get-PrOwnerWorkKeys, Get-PrPickupRecords, Test-PrPickupParent, Get-PrControl, Test-PrOwnedWork
