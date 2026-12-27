# Owner intake for OFFICEASSIST only. Loaded by the canonical manager.
# No wake-up, submission, external action, automatic retry or second queue.
function Get-PrPickupRooms {
    @{
        'Email Monitor' = '01a03956-fe55-7f62-9c0a-17c18f763320'
        'Invoice Entry' = '01a03956-fa4f-77c1-9ab7-f709e5f1174e'
    }
}

function Assert-PrPickupOwner($Room,$Task,$Machine) {
    $rooms = Get-PrPickupRooms
    if ($Machine -cne 'OFFICEASSIST' -or $Room -cnotin $rooms.Keys -or !$Task -or
        $Task -cne $rooms[$Room] -or $Task -cne $env:CODEX_THREAD_ID -or $Machine -cne $env:COMPUTERNAME) {
        throw 'Pickup requires the registered owner in its existing OFFICEASSIST chat.'
    }
    foreach ($name in $rooms.Keys) {
        $slug = $name.Replace(' ','-').ToLowerInvariant()
        $manifest = Read-LtJson "$PSScriptRoot\..\..\config\pr-messaging-manifests\$slug.json"
        if ($manifest.project_room -cne $name -or $manifest.task_id -cne $rooms[$name] -or
            $manifest.execution_machine -cne $Machine -or $manifest.dispatchable -isnot [bool] -or
            !$manifest.dispatchable -or $manifest.messaging_readiness.status -cne 'ready' -or
            @('request','decision','result' | Where-Object { $_ -cnotin $manifest.accepted_message_types }).Count) {
            throw 'Pickup manifest changed'
        }
    }
}

function Test-PrPickupAuthority($r) {
    $a = $r.authorization
    foreach ($name in 'authorized_by','instruction','scope','evidence_reference') {
        if ($a.$name -isnot [string] -or !$a.$name.Trim()) { return $false }
    }
    if ($a.business_action_authorized -isnot [bool] -or $r.references -isnot [array] -or
        $r.payload -isnot [pscustomobject] -or !@($r.payload.psobject.Properties).Count) { return $false }
    $match = $null
    $ids = @{}
    foreach ($ref in $r.references) {
        if ($ref.reference_id -isnot [string] -or !$ref.reference_id.Trim() -or $ids.ContainsKey($ref.reference_id)) { return $false }
        $ids[$ref.reference_id] = $true
        $locator = $false
        foreach ($key in 'outlook_message_id','outlook_link','message_id','task_turn_id','path','uri','value','item_id') {
            if ($ref.$key -is [string] -and $ref.$key.Trim() -and
                $ref.$key.Trim() -inotmatch '^(unavailable|none|unknown|n/a)$') { $locator = $true; break }
        }
        if (!$locator) { return $false }
        if ($ref.reference_id -ceq $a.evidence_reference) { $match = $ref }
    }
    if (!$match) { return $false }
    $who = if ($match.authorizer -and ([string]$match.authorizer).Trim()) { $match.authorizer }
           elseif ($match.sender) { $match.sender } else { $match.authorized_by }
    return ($who -is [string] -and $who -ieq $a.authorized_by)
}

function Get-PrPickupKeys($r) {
    # A dispatch identity must not be reused, even for a result.
    if ($r.dispatch_id -is [string]) { "dispatch/$($r.dispatch_id.ToLowerInvariant())" }
    # A verified return reports the parent's disposition. It does not request
    # a second send merely because it references the original source.
    if ($r.message_type -ceq 'result') {
        "return/$($r.parent_message_id)"
        "return-hash/$($r.payload_hash)"
        if ($r.payload.delivery_request_id) { "return-delivery/$($r.payload.delivery_request_id)" }
        return
    }
    Get-PrOwnerWorkKeys $r
    if ($r.payload.delivery_request_id) { "delivery/$($r.payload.delivery_request_id)" }
    foreach ($source in @($r.payload) + @($r.references)) {
        foreach ($id in $source.source_message_ids) { if ($id -is [string] -and $id.Trim()) { "mail/$($id.Trim())" } }
        if ($source.invoice_no) { "invoice/$(([string]$source.vendor).Trim().ToLowerInvariant())/$($source.invoice_no)" }
        if ($source.invoice_id) { "invoice-id/$($source.invoice_id)" }
        if ($source.invoice_period -and $source.vendor) {
            "period/$(([string]$source.vendor).Trim().ToLowerInvariant())/$($source.invoice_period)"
        }
    }
}

# One index for queued intake, the worker and already received work. Include
# prior tasks and completed records as duplicate evidence, never as candidates.
function New-PrPickupIndex([object[]]$Records) {
    $rooms = Get-PrPickupRooms
    $keys = [hashtable]::new([StringComparer]::Ordinal)
    $index = @{byId=@{}; conflicts=@{}}
    foreach ($item in $Records) {
        $id = $item.message_id
        if ($id -isnot [string] -or !$id.Trim() -or $index.byId.ContainsKey($id)) { throw 'UntrustedInventoryIdentity' }
        $index.byId.Add($id,$item)
        if ($item.destination.machine -ine 'OFFICEASSIST' -or $item.destination.project_room -notin $rooms.Keys) { continue }
        foreach ($key in (Get-PrPickupKeys $item)) {
            $name = $item.destination.project_room.ToLowerInvariant() + '/' + $key
            if (!$keys.ContainsKey($name)) { $keys.Add($name,$id) }
            elseif ($keys[$name] -cne $id) {
                $index.conflicts[$keys[$name]] = $true
                $index.conflicts[$id] = $true
            }
        }
    }
    $index
}

function Get-PrPickupProtection($r,$Held,$Blocks) {
    if ((Test-PrRetiredNotice $r.message_id $r.dispatch_id $null) -or
        $r.message_id -in $Blocks -or $r.dispatch_id -in $Blocks -or
        $r.message_id -in $Held -or $r.dispatch_id -in $Held) { return 'Protected' }
    foreach ($link in @($r.references) + @($r.payload)) {
        if ($link.message_id -in $Held -or $link.source_message_id -in $Held -or
            $link.parent_message_id -in $Held -or $link.dispatch_id -in $Held -or
            @($link.source_message_ids | Where-Object { $_ -in $Held }).Count) { return 'Dependency' }
    }
}

function Get-PrPickupDependency($r,$ById,$Held,$Conflicts) {
    $p = $r.payload
    if ($p.supersedes_delivery_request_id -or $p.supersedes_message_id -or
        ($p.parent_message_id -and $p.parent_message_id -cne $r.parent_message_id)) { return 'Dependency' }
    if (!$r.parent_message_id) {
        if ($r.message_type -ceq 'result' -or $p.parent_payload_hash) { return 'Dependency' }
        return
    }
    $parent = $ById[$r.parent_message_id]
    if (!$parent -or $parent.message_id -cne $r.parent_message_id -or $parent.message_id -in $Held -or
        $parent.dispatch_id -in $Held -or (Test-PrRetiredNotice $parent.message_id $parent.dispatch_id $null) -or
        $Conflicts.ContainsKey($parent.message_id) -or
        $parent.authoritative -isnot [bool] -or !$parent.authoritative -or $parent.administrative_closure -or
        $parent.payload.synthetic_test -or $parent.source.machine -cne 'OFFICEASSIST' -or
        $parent.destination.machine -cne 'OFFICEASSIST' -or
        ($p.parent_payload_hash -and $p.parent_payload_hash -cne $parent.payload_hash)) { return 'Dependency' }
    $reverse = $parent.destination.task_id -ceq $r.source.task_id -and $parent.source.task_id -ceq $r.destination.task_id -and
        $parent.destination.project_room -ceq $r.source.project_room -and $parent.source.project_room -ceq $r.destination.project_room
    $forward = $parent.destination.task_id -ceq $r.destination.task_id -and $parent.source.task_id -ceq $r.source.task_id -and
        $parent.destination.project_room -ceq $r.destination.project_room -and $parent.source.project_room -ceq $r.source.project_room
    if (!$reverse -and !$forward) { return 'Dependency' }
    if ($r.message_type -ceq 'result') {
        if (!$reverse -or $parent.message_type -cnotin 'request','decision' -or !(Test-LtReceipt $parent) -or
            !(Test-PrMessageTerminal $parent -IntegrityAlreadyValid) -or
            ($parent.payload.delivery_request_id -and $p.delivery_request_id -cne $parent.payload.delivery_request_id) -or
            ($p.delivery_request_id -and !$parent.payload.delivery_request_id)) { return 'Dependency' }
        $links = @($r.references | Where-Object { $_.message_id -ceq $parent.message_id })
        if ($links.Count -ne 1 -or $links[0].payload_hash -cne $parent.payload_hash) { return 'Dependency' }
        return
    }
    # A child delivery request can be necessary to finish an active parent.
    # Only the exact reversed route with an explicit parent hash can do so.
    if ($reverse -and $r.destination.project_room -ceq 'Email Monitor' -and $r.message_type -ceq 'request' -and
        $parent.state -ceq 'Processing' -and $parent.message_type -cin 'request','decision' -and $p.delivery_request_id -and
        $p.parent_payload_hash -ceq $parent.payload_hash -and (Test-LtAcceptedNotification $parent)) {
        if (!(Test-PrPickupParent $parent)) { return 'Dependency' }
        return
    }
    if (!(Test-LtCompleted $parent)) { return 'Dependency' }
}

function Get-PrPickupReason($r,$ById,$Held,$Blocks,$Conflicts) {
    $protected = Get-PrPickupProtection $r $Held $Blocks
    if ($protected) { return $protected }
    if ($r.state -cne 'Queued' -or $r.receipt -or $r.result -or $r.administrative_closure -or
        ($r.attempt_count -isnot [int] -and $r.attempt_count -isnot [long]) -or $r.attempt_count -ne 0 -or
        ($r.max_attempts -isnot [int] -and $r.max_attempts -isnot [long]) -or $r.max_attempts -lt 1 -or
        $r.attempts -isnot [array] -or $r.attempts.Count -or $r.status_updates -isnot [array] -or $r.status_updates.Count -or
        $r.events -isnot [array] -or $r.events.Count -ne 1 -or $r.events[0].event -cne 'Created') { return 'Transport' }
    $actor = $r.events[0].actor
    if ($r.message_id -like 'test-*' -or $r.payload.synthetic_test -or $r.schema_version -ne 1 -or
        $r.authoritative -isnot [bool] -or !$r.authoritative -or $r.message_type -cnotin 'request','decision','result' -or
        $r.message_id -isnot [string] -or $r.message_id -cnotmatch '^[a-zA-Z0-9][a-zA-Z0-9._-]{2,127}\z' -or
        $actor.project_room -cne $r.source.project_room -or $actor.machine -cne $r.source.machine -or
        $actor.task_id -cne $r.source.task_id -or $r.dispatch_id -isnot [string] -or
        $r.dispatch_id -cnotmatch '^[a-zA-Z0-9][a-zA-Z0-9._-]{2,127}\z' -or
        ($r.payload.dispatch_id -and $r.payload.dispatch_id -cne $r.dispatch_id) -or
        !(Test-PrMessageHashValid $r)) { return 'Evidence' }
    if (!$r.created_at_utc -or !$r.events[0].at_utc -or
        [DateTimeOffset]$r.created_at_utc -ne [DateTimeOffset]$r.events[0].at_utc) { return 'Evidence' }
    if (!(Test-PrPickupAuthority $r)) { return 'Approval' }
    if ($Conflicts.ContainsKey($r.message_id)) { return 'DuplicateRisk' }
    if ($r.destination.project_room -ceq 'Email Monitor' -and $r.message_type -ceq 'request' -and
        (!$r.payload.delivery_request_id -or $r.payload.originating_project_room -cne $r.source.project_room -or
        $r.payload.originating_task_thread_id -cne $r.source.task_id -or
        $r.payload.callback_project_room -cne $r.source.project_room -or
        $r.payload.callback_task_thread_id -cne $r.source.task_id -or
        ($r.payload.callback_machine -and $r.payload.callback_machine -cne $r.source.machine) -or
        ($r.payload.callback_task_id -and $r.payload.callback_task_id -cne $r.source.task_id))) { return 'DeliveryPackage' }
    Get-PrPickupDependency $r $ById $Held $Conflicts
}

function Get-PrPickupPlan {
    param([object[]]$Records, [string]$Room, $Evidence, [string[]]$Blocked = @())
    $rooms = Get-PrPickupRooms
    if ($Room -cnotin $rooms.Keys -or !$Evidence.Digest -or $Evidence.Holds -isnot [array]) { throw 'Incomplete pickup evidence' }
    $other = if ($Room -ceq 'Invoice Entry') { 'Email Monitor' } else { 'Invoice Entry' }
    $index = New-PrPickupIndex $Records
    $byId = $index.byId
    $conflicts = $index.conflicts
    $pending = [Collections.Generic.List[object]]::new()
    $protected = [Collections.Generic.List[object]]::new()
    $eligible = [Collections.Generic.List[object]]::new()
    $held = @($Evidence.Holds | ForEach-Object { $_.message_id }) + @($Blocked) + @(Get-PrRetiredNoticeId) + @(Get-PrRetiredRepairId)
    $blocks = @($Evidence.BlockingMessageIds) + @($Blocked)
    foreach ($r in $Records) {
        if ($r.destination.task_id -is [string] -and $r.destination.machine -is [string] -and
            $r.source.task_id -is [string] -and $r.source.machine -is [string] -and
            $r.destination.project_room -is [string] -and $r.source.project_room -is [string] -and
            $r.destination.task_id -ceq $rooms[$Room] -and $r.destination.machine -ceq 'OFFICEASSIST' -and
            $r.destination.project_room -ceq $Room -and $r.state -ceq 'Queued' -and
            $r.source.project_room -ceq $other -and $r.source.task_id -ceq $rooms[$other] -and
            $r.source.machine -ceq 'OFFICEASSIST') { $pending.Add($r) }
    }
    foreach ($hold in $Evidence.Holds) {
        if ($hold.project_room -cne $Room) { continue }
        $h = $byId[$hold.message_id]
        if (!$h -or $h.message_id -cne $hold.message_id -or $h.dispatch_id -cne $hold.message_id -or
            $h.destination.task_id -cne $rooms[$Room] -or $h.destination.project_room -cne $Room -or
            $h.destination.machine -cne 'OFFICEASSIST' -or $h.authoritative -isnot [bool] -or !$h.authoritative -or
            $h.state -cne 'Queued' -or $h.receipt -or $h.result -or $h.administrative_closure -or
            $h.attempt_count -ne 0 -or $h.attempts -isnot [array] -or $h.attempts.Count -or
            $h.payload_hash -cne $hold.payload_hash -or !(Test-PrMessageHashValid $h)) { throw 'Unverified local hold identity' }
    }
    foreach ($r in $pending) {
        try { $reason = Get-PrPickupReason $r $byId $held $blocks $conflicts }
        catch { $reason = 'Evidence' }
        if ($reason) {
            $protected.Add([pscustomobject]@{ref=(Get-PrMessageDigest $r.message_id).Substring(0,16); reason=$reason})
            continue
        }
        $parent = if ($r.parent_message_id) { $byId[$r.parent_message_id] }
        $eligible.Add([pscustomobject]@{
            message_id=$r.message_id; dispatch_id=$r.dispatch_id; message_type=$r.message_type
            payload_hash=$r.payload_hash; version=(Get-LtVersion $r); created_at_utc=$r.created_at_utc
            # In 5.1 a missing else produces AutomationNull, which can differ
            # from an empty [string] parameter despite identical JSON.
            parent_message_id=$r.parent_message_id; parent_version=if ($parent) { Get-LtVersion $parent } else { $null }
        })
    }
    $order = @($eligible | Sort-Object @{Expression={ [DateTimeOffset]$_.created_at_utc }},message_id)
    [pscustomobject]@{
        review_only=$true; room=$Room; candidates=$order.Count; next_for_review=$order[0]
        evidence=$Evidence.Digest; protected=$protected.ToArray()
    }
}

function Read-PrPickupInventory {
    $folder = Join-Path $QueuePath 'records'
    $entries = @(Get-ChildItem -LiteralPath $folder -Filter '*.json' -Force -ErrorAction Stop)
    $index = @{}
    foreach ($f in $entries) {
        if ($f.PSIsContainer -or $f.Attributes -band [IO.FileAttributes]::ReparsePoint -or
            $f.BaseName -cnotmatch '^[a-zA-Z0-9][a-zA-Z0-9._-]{2,127}\z') { throw 'Invalid pickup inventory entry' }
        $index.Add($f.BaseName,"$($f.Length)/$($f.CreationTimeUtc.Ticks)/$($f.LastWriteTimeUtc.Ticks)")
    }
    if (!$index.Count) { throw 'Missing production inventory' }
    $index
}

function Test-PrSameInventory($Before,$Current) {
    if ($Current.Count -ne $Before.Count) { return $false }
    foreach ($id in $Current.Keys) {
        if ($Before[$id] -cne $Current[$id]) { return $false }
    }
    return $true
}

function Assert-PrPickupInventory($Before) {
    if (!(Test-PrSameInventory $Before (Read-PrPickupInventory))) { throw 'Inventory changed. Refresh pickup.' }
}

function Read-PrPickupView([scriptblock]$Select,[switch]$IncludeDocScan,[switch]$Studio) {
    # Read-only selectors only. Never repeat acceptance, a lock or a business
    # operation. Keep the first result private until its inventory is stable.
    $inventory = Read-PrPickupInventory
    $rows = @(Get-PrPickupRecords -Root $QueuePath -Inventory $inventory -IncludeDocScan:$IncludeDocScan -Studio:$Studio)
    $view = & $Select $rows
    $current = Read-PrPickupInventory
    if (Test-PrSameInventory $inventory $current) { return $view }

    # Reuse unchanged rows. Recalculate the entire selection so an arrival
    # that matches an old invoice or parent cannot slip past the full index.
    foreach ($id in $inventory.Keys) {
        if (!$current.ContainsKey($id)) { throw 'Pickup history missing. Refresh pickup.' }
    }
    $changed = @{}
    foreach ($id in $current.Keys) {
        if ($inventory[$id] -cne $current[$id]) { $changed[$id] = $current[$id] }
    }
    $updated = @(foreach ($row in $rows) {
        if (!$changed.ContainsKey($row.message_id)) { $row }
    }) + @(Get-PrPickupRecords -Root $QueuePath -Inventory $changed -Partial -IncludeDocScan:$IncludeDocScan -Studio:$Studio)
    $view = & $Select $updated
    Assert-PrPickupInventory $current
    $view
}

function Get-PrPickupRefresh($Before,$Current,$Item,[object[]]$Holds=@(),[switch]$Queued) {
    # The complete plan already checked every older record. Only a pure
    # addition can reuse it. A new duplicate can affect the item or its parent.
    foreach ($id in $Before.Keys) {
        if (!$Current.ContainsKey($id)) { throw 'Pickup history missing. Refresh pickup.' }
        if ($Before[$id] -cne $Current[$id]) { throw 'Pickup selection changed. Refresh pickup.' }
    }
    $scope = @{}
    foreach ($id in @($Item.message_id,$Item.parent_message_id) + @($Holds | ForEach-Object { $_.message_id })) {
        if ($id -and $Before.ContainsKey($id)) { $scope[$id] = $Current[$id] }
    }
    foreach ($id in $Current.Keys) {
        if (!$Before.ContainsKey($id)) { $scope[$id] = $Current[$id] }
    }
    foreach ($row in (Get-PrPickupRecords -Root $QueuePath -Inventory $scope -Partial)) {
        # A newly visible active or completed parent could unblock older work.
        # A backdated arrival could require its own parent to determine order.
        if ($Queued -and !$Before.ContainsKey($row.message_id) -and
            ($row.state -cne 'Queued' -or ($row.destination.project_room -ceq $ActorProjectRoom -and
            [DateTimeOffset]$row.created_at_utc -le [DateTimeOffset]$Item.created_at_utc))) {
            throw 'Pickup selection changed. Refresh pickup.'
        }
        $row
    }
}

function Assert-PrReviewedPickup($Plan) {
    $item = $Plan.next_for_review
    if (!$EvidenceReviewed -or !$item -or $Plan.room -cne $ActorProjectRoom -or $MessageId -cne $item.message_id -or
        $ExpectedHash -cne $item.payload_hash -or $DispatchId -cne $item.dispatch_id -or
        $ExpectedVersion -cne $item.version -or $ExpectedConfigHash -cne $Plan.evidence -or
        [string]$ExpectedRecordVersion -cne [string]$item.parent_version) { throw 'Pickup selection changed or unreviewed' }
}

function Confirm-PrPickup($Plan,$Inventory,$LocalEvidence,[string[]]$Excluded=@()) {
    # Already inside the manager's exclusive lock. Recheck at most once,
    # before the write, and never substitute the new head of the queue.
    Assert-PrPickupOwner $ActorProjectRoom $ActorTaskId $env:COMPUTERNAME
    Assert-PrReviewedPickup $Plan
    $item = $Plan.next_for_review
    $current = Read-PrPickupInventory
    if (!(Test-PrSameInventory $Inventory $current)) {
        if (!$LocalEvidence -or $LocalEvidence.Digest -cne $Plan.evidence) { throw 'Inventory changed. Refresh pickup.' }
        $freshRows = @(Get-PrPickupRefresh $Inventory $current $item $LocalEvidence.Holds -Queued)
        $fresh = Get-PrPickupPlan -Records $freshRows -Room $ActorProjectRoom -Evidence $LocalEvidence -Blocked $Excluded
        Assert-PrReviewedPickup $fresh
        Assert-PrPickupInventory $current
    }
    if ($item.parent_message_id) {
        $parent = Read-Record (Get-RecordPath $QueuePath $item.parent_message_id)
        if ((Get-LtVersion $parent) -cne $item.parent_version) { throw 'Pickup dependency changed' }
    }
    Publish-PrPickupReceipt
}

# Only called after the exact reviewed selection has passed its locked checks.
function Publish-PrPickupReceipt {
    $path = Get-RecordPath $QueuePath $MessageId
    $record = Read-Record $path
    if (Test-PrRetiredNotice $record.message_id $record.dispatch_id $null) { throw 'RetiredNoticeNoReplay' }
    if ($record.message_id -cne $MessageId -or $record.dispatch_id -cne $DispatchId -or
        $record.destination.task_id -cne $ActorTaskId -or $record.destination.project_room -cne $ActorProjectRoom -or
        $record.destination.machine -cne $env:COMPUTERNAME -or $record.state -cne 'Queued' -or
        $record.attempt_count -ne 0 -or $record.attempts.Count -or $record.receipt -or $record.result -or
        (Get-LtVersion $record) -cne $ExpectedVersion -or $record.payload_hash -cne $ExpectedHash -or
        !(Test-PrMessageHashValid $record)) { throw 'Pickup version or identity changed' }
    $Detail = 'Verified owner pickup from the existing queue.'
    Write-Acceptance $record
    # PS 7 can parse round-trip UTC strings to DateTime, then trim trailing
    # fractional zeros. Compare on the same reader on both sides of the write.
    $expected = $record | ConvertTo-Json -Depth 30 | ConvertFrom-Json -ErrorAction Stop
    if (!(Test-LtAcceptedNotification $expected)) { throw 'Receipt cannot round-trip before publication' }
    try {
        Write-JsonAtomic $path $record
        $saved = Read-Record $path
        if ((Get-LtVersion $expected) -cne (Get-LtVersion $saved) -or !(Test-LtAcceptedNotification $saved)) {
            throw 'Readback mismatch'
        }
    } catch { throw 'Uncertain pickup write. Reconcile the original record before continuing. Do not retry.' }
    [pscustomobject]@{ state=$saved.state; receipt=$saved.receipt; version=(Get-LtVersion $saved); business_action_performed=$false }
}

function Read-PrPickupTransportOwner {
    $owner = Read-LtJson (Get-LtTransportOwnerPath $QueuePath 'OFFICEASSIST')
    if ($owner.machine -cne 'OFFICEASSIST' -or $owner.owner -cne 'low-token-officeassist' -or
        $owner.task_id -cne '01a09d84-a309-7591-a790-e770fcb53dee' -or $owner.mode -cne 'Live' -or
        $owner.sid -cne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value -or
        $owner.generation -cne '0.4.0') { throw 'Unexpected transport ownership' }
    $owner
}

function Invoke-PrPickup {
    if ($QueuePath -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$') { throw 'Pickup requires the canonical queue' }
    Assert-PrPickupOwner $ActorProjectRoom $ActorTaskId $env:COMPUTERNAME
    $write = $Action -ceq 'AcceptPickup'
    if (!$write -and $Action -cne 'ReviewPickup') { throw 'Unexpected pickup operation' }
    $local = Get-PrRecipientEvidence -RetainLock:$write
    try {
        $path = Get-LtTransportOwnerPath $QueuePath 'OFFICEASSIST'
        $owner = Read-PrPickupTransportOwner
        $excluded = @($BlockingMessageId)
        if (!$write) {
            return Read-PrPickupView {
                param($records)
                Get-PrPickupPlan -Records $records -Room $ActorProjectRoom -Evidence $local -Blocked $excluded
            }
        }
        $inventory = Read-PrPickupInventory
        $rows = @(Get-PrPickupRecords -Root $QueuePath -Inventory $inventory)
        $plan = Get-PrPickupPlan -Records $rows -Room $ActorProjectRoom -Evidence $local -Blocked $excluded
        if (!$local.Lock) { throw 'Missing local evidence lock' }
        Invoke-WithQueueLock {
            if ((Get-LtVersion (Read-LtJson $path)) -cne (Get-LtVersion $owner)) { throw 'Transport owner changed' }
            Confirm-PrPickup $plan $inventory $local $excluded
        }
    } finally { if ($local.Lock) { $local.Lock.Dispose() } }
}
