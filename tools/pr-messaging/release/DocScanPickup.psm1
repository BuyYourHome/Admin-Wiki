# Pure planning. No queue path, transport, receipt writer or scheduler entry point.
# Import the two-room checks privately. Never add a destination to the worker map.
. "$PSScriptRoot\..\low-token\Common.ps1"
. "$PSScriptRoot\..\RecipientPickup.ps1"
Import-Module "$PSScriptRoot\..\ProjectRoomDeferrals.psm1" -Scope Local
Import-Module "$PSScriptRoot\..\ProjectRoomWorkflow.psm1" -Scope Local

function Get-PrDocScanRooms {
    $pins = Get-PrPickupRooms
    $pins.Add('Doc Scan','01a07d59-9052-7623-a03c-f2b80b9116e0')
    foreach ($name in $pins.Keys) {
        $slug = $name.Replace(' ','-').ToLowerInvariant()
        $manifest = Read-LtJson "$PSScriptRoot\..\..\..\config\pr-messaging-manifests\$slug.json"
        if ($manifest.project_room -cne $name -or $manifest.task_id -cne $pins[$name] -or
            $manifest.execution_machine -cne 'OFFICEASSIST' -or $manifest.dispatchable -isnot [bool] -or
            !$manifest.dispatchable -or $manifest.messaging_readiness.status -cne 'ready' -or $manifest.accepted_message_types -isnot [array] -or
            'request' -cnotin $manifest.accepted_message_types -or 'result' -cnotin $manifest.accepted_message_types) {
            throw 'Doc Scan manifest mismatch'
        }
    }
    $pins
}

function Test-ScanEndpoint($Endpoint,$Pins) {
    $room = $Endpoint.project_room
    $room -is [string] -and $room -cin $Pins.Keys -and $Endpoint.task_id -is [string] -and
        $Endpoint.task_id -ceq $Pins[$room] -and $Endpoint.machine -is [string] -and $Endpoint.machine -ceq 'OFFICEASSIST'
}

function Get-ScanRoute($Record,$Pins) {
    if (!(Test-ScanEndpoint $Record.source $Pins) -or !(Test-ScanEndpoint $Record.destination $Pins) -or
        $Record.message_type -isnot [string]) { return }
    $from = $Record.source.project_room
    $to = $Record.destination.project_room
    switch -CaseSensitive ("$from/$to/$($Record.message_type)") {
        'Email Monitor/Doc Scan/request' { 'SplitCombinedScan' }
        'Doc Scan/Invoice Entry/request' { 'ReviewPacket' }
        'Invoice Entry/Doc Scan/result'  { 'PacketResult' }
        'Doc Scan/Email Monitor/result'  { 'ScanResult' }
    }
}

function Test-ScanText($Value) {
    $Value -is [string] -and $Value.Trim() -and $Value.Trim() -notmatch '^(unknown|unavailable|none|n/a)$'
}

function Test-ScanNumber($Value) {
    ($Value -is [int] -or $Value -is [long]) -and $Value -gt 0
}

function Test-ScanLocator($Locator) {
    if ($Locator.site_url -isnot [string] -or
        $Locator.site_url -notmatch '^https://lifeisanadventure\.sharepoint\.com/(sites|teams)/[a-z0-9][a-z0-9._-]*/?\z') { return $false }
    if ($null -ne $Locator.item_id -and (!(Test-ScanText $Locator.item_id) -or
        $Locator.item_id -notmatch '^[a-z0-9!_-][a-z0-9!._-]*\z')) { return $false }
    $path = $Locator.drive_relative_path
    if ($null -ne $path -and (!(Test-ScanText $path) -or $path -match '(^/|//|/$|[:\\?#%]|(^|/)\.{1,2}(/|$)|(^|/)\s|\s(/|$))')) { return $false }
    if ($null -ne $Locator.content_hash -and ($Locator.content_hash -isnot [string] -or
        $Locator.content_hash -notmatch '^[a-f0-9]{64}\z')) { return $false }
    [bool]($Locator.item_id -or $path)
}

function Get-ScanLocatorKeys($Locator) {
    if ($Locator.content_hash -is [string] -and $Locator.content_hash -match '^[a-f0-9]{64}\z') {
        "content/$($Locator.content_hash.ToLowerInvariant())"
    }
    if ($Locator.site_url -isnot [string]) { return }
    $site = $Locator.site_url.TrimEnd('/').ToLowerInvariant()
    if ($Locator.item_id -is [string] -and $Locator.item_id) { "item/$site/$($Locator.item_id)" }
    if ($Locator.drive_relative_path -is [string] -and $Locator.drive_relative_path) {
        "path/$site/$($Locator.drive_relative_path.Trim().ToLowerInvariant())"
    }
}

function Get-ScanKeys($Payload,$References) {
    foreach ($part in @($Payload) + @($References)) {
        if ($part.packet_id -is [string] -and $part.packet_id.Trim()) { "packet/$($part.packet_id.Trim().ToLowerInvariant())" }
        foreach ($locator in $part,$part.scan_reference,$part.packet_reference,$part.saved_document_reference) {
            Get-ScanLocatorKeys $locator
        }
    }
}

function New-ScanIndex($Records,$Pins,$PriorEffects) {
    # Include former threads, completed work and other sources to the same room.
    # A linked result reports an effect. It is never another request to perform it.
    $index = @{byId=@{}; conflicts=@{}; effects=@{}; children=@{}}
    $dispatches = @{}
    $seen = [hashtable]::new([StringComparer]::Ordinal)
    $effects = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($effect in $PriorEffects) {
        $keys = @(Get-ScanKeys $effect @())
        if ($effect.room -isnot [string] -or $effect.room -cnotin $Pins.Keys -or !$keys.Count) { throw 'Incomplete prior effect evidence' }
        foreach ($key in $keys) { [void]$effects.Add("$($effect.room.ToLowerInvariant())/$key") }
    }
    foreach ($row in $Records) {
        $id = $row.message_id
        if ($id -isnot [string] -or !$id.Trim() -or $index.byId.ContainsKey($id)) { throw 'Untrusted inventory identity' }
        $index.byId.Add($id,$row)
        if ($row.dispatch_id -is [string] -and $row.dispatch_id) {
            if ($dispatches.ContainsKey($row.dispatch_id)) {
                $index.conflicts[$dispatches[$row.dispatch_id]] = $true
                $index.conflicts[$id] = $true
            }
            $dispatches[$row.dispatch_id] = $id
        }
        if ($row.parent_message_id -is [string] -and $row.parent_message_id) {
            if (!$index.children.ContainsKey($row.parent_message_id)) {
                $index.children[$row.parent_message_id] = [Collections.Generic.List[object]]::new()
            }
            $index.children[$row.parent_message_id].Add($row)
        }
        $room = $row.destination.project_room
        if ($row.destination.machine -ine 'OFFICEASSIST' -or $room -isnot [string] -or $room -notin $Pins.Keys) { continue }
        $keys = @(Get-PrPickupKeys $row)
        if ($row.message_type -cne 'result') { $keys += @(Get-ScanKeys $row.payload $row.references) }
        foreach ($key in $keys) {
            $name = "$($room.ToLowerInvariant())/$key"
            if ($effects.Contains($name)) { $index.effects[$id] = $true }
            if (!$seen.ContainsKey($name)) { $seen.Add($name,$id); continue }
            $prior = $seen[$name]
            if ($prior -ceq $id) { continue }
            if ($prior) { $index.conflicts[$prior] = $true }
            $index.conflicts[$id] = $true
        }
    }
    $index
}

function Get-ScanRequestIssue($Record,$Route) {
    $p = $Record.payload
    if ($p.requested_operation -isnot [string] -or $p.requested_operation -cne $Route -or
        $p.completion_mode -isnot [string] -or $p.completion_mode -cnotin 'route-and-return','route-and-monitor' -or
        !(Test-ScanText $p.summary)) { return 'Scope' }
    if ($p.supersedes -or $p.supersedes_message_id -or $p.supersedes_delivery_request_id -or
        (!$Record.parent_message_id -and ($p.parent_message_id -or $p.parent_payload_hash -or $p.parent_dispatch_id))) { return 'Dependency' }
    if ($Route -ceq 'SplitCombinedScan') {
        if ($Record.parent_message_id -or !(Test-ScanLocator $p.scan_reference)) { return 'MissingSource' }
        return
    }
    if ($p.source_workflow -isnot [string] -or $p.source_workflow -cne 'Doc Scan' -or !(Test-ScanText $p.packet_id) -or
        !(Test-ScanNumber $p.packet_version) -or !(Test-ScanNumber $p.record_count) -or
        !(Test-ScanLocator $p.packet_reference) -or !(Test-ScanLocator $p.saved_document_reference)) { return 'MissingSource' }
    if ($p.packet_version -ne 1) { return 'Dependency' }
    if ($p.confidence_status -isnot [string] -or $p.confidence_status -cne 'Ready') { return 'PacketReview' }
    $packetKeys = @(Get-ScanLocatorKeys $p.packet_reference)
    foreach ($key in (Get-ScanLocatorKeys $p.saved_document_reference)) {
        if ($key -cin $packetKeys) { return 'DuplicateRisk' }
    }
}

function Test-ScanParent($Parent,$Pins,$ProtectedIds) {
    # Only previously accepted, unattempted owner work can continue this way.
    if (!$Parent -or $Parent.authoritative -isnot [bool] -or !$Parent.authoritative -or $Parent.administrative_closure -or
        $Parent.message_id -like 'test-*' -or $Parent.payload.synthetic_test -or $Parent.message_type -cne 'request' -or
        $Parent.attempts -isnot [array] -or $Parent.attempts.Count -or
        ($Parent.attempt_count -isnot [int] -and $Parent.attempt_count -isnot [long]) -or $Parent.attempt_count -ne 0 -or
        $Parent.schema_version -ne 1 -or ($Parent.payload.dispatch_id -and $Parent.payload.dispatch_id -cne $Parent.dispatch_id) -or
        $Parent.receipt.message_id -cne $Parent.message_id -or $Parent.receipt.dispatch_id -cne $Parent.dispatch_id -or
        $Parent.receipt.payload_hash -cne $Parent.payload_hash -or !(Test-LtReceipt $Parent) -or
        !(Test-PrPickupAuthority $Parent) -or (Get-PrPickupProtection $Parent $ProtectedIds @())) { return $false }
    $route = Get-ScanRoute $Parent $Pins
    if (!$route -or (Get-ScanRequestIssue $Parent $route)) { return $false }
    $requiredEvents = @('Created','Accepted')
    if ($Parent.state -ceq 'Processing') {
        if (@($Parent.events | Where-Object { $_.event -ceq 'FinalResult' }).Count) { return $false }
        $requiredEvents += 'ProcessingStarted'
    } else { $requiredEvents += 'FinalResult' }
    foreach ($name in $requiredEvents) {
        $events = @($Parent.events | Where-Object { $_.event -ceq $name })
        $owner = if ($name -ceq 'Created') { $Parent.source } else { $Parent.destination }
        if ($events.Count -ne 1 -or !(Test-ScanEndpoint $events[0].actor $Pins) -or
            $events[0].actor.task_id -cne $owner.task_id) { return $false }
    }
    $true
}

function Test-ScanForwardLink($Packet,$Index,$Pins,$ProtectedIds) {
    # The two-room manager only recognizes a reversed child. For this specific
    # third-room edge the original scan must still be in Doc Scan's custody.
    $p = $Packet.payload
    $parent = $Index.byId[$Packet.parent_message_id]
    if (!$parent -or $parent.message_id -cne $Packet.parent_message_id -or
        $parent.state -cne 'Processing' -or (Get-ScanRoute $parent $Pins) -cne 'SplitCombinedScan' -or
        $Index.conflicts.ContainsKey($parent.message_id) -or $p.parent_payload_hash -isnot [string] -or
        $p.parent_payload_hash -cne $parent.payload_hash -or $p.parent_dispatch_id -isnot [string] -or
        $p.parent_dispatch_id -cne $parent.dispatch_id -or
        ($p.parent_message_id -and $p.parent_message_id -cne $Packet.parent_message_id) -or
        [DateTimeOffset]$Packet.created_at_utc -lt [DateTimeOffset]$parent.receipt.accepted_at_utc -or
        (Get-PrPickupProtection $Packet $ProtectedIds @()) -or
        !(Test-ScanParent $parent $Pins $ProtectedIds) -or !(Test-PrPickupParent $parent)) { return $false }
    $start = $parent.events | Where-Object { $_.event -ceq 'ProcessingStarted' }
    $start.at_utc -and [DateTimeOffset]$Packet.created_at_utc -ge [DateTimeOffset]$start.at_utc
}

function Get-ScanReturnIssue($Record,$Parent,$Pins,$ProtectedIds,$Index) {
    # The shared dependency check already required a reverse link, a receipt,
    # a terminal result and exactly one reference to the immutable parent hash.
    $p = $Record.payload
    if (!(Test-ScanParent $Parent $Pins $ProtectedIds) -or $Parent.payload.completion_mode -cne 'route-and-monitor' -or
        ($Parent.parent_message_id -and !(Test-ScanForwardLink $Parent $Index $Pins $ProtectedIds)) -or
        $p.parent_dispatch_id -isnot [string] -or $p.parent_dispatch_id -cne $Parent.dispatch_id -or
        $p.parent_payload_hash -isnot [string] -or $p.parent_payload_hash -cne $Parent.payload_hash -or
        $p.final_state -isnot [string] -or $p.final_state -cne $Parent.result.state -or $p.business_action_performed -isnot [bool] -or
        $Parent.result.data.business_action_performed -isnot [bool] -or
        $p.business_action_performed -ne $Parent.result.data.business_action_performed -or
        $Record.authorization.business_action_authorized -or !(Test-ScanText $p.summary) -or
        [DateTimeOffset]$Record.created_at_utc -lt [DateTimeOffset]$Parent.result.completed_at_utc) { return 'Dependency' }
}

# A preview of an untracked historical record is never a receipt candidate.
# Dashboard also uses this check for a single row, independent of its state.
function Test-PrDocScanRoute($Record,$Pins) {
    try {
        $route = Get-ScanRoute $Record $Pins
        if (!$route -or !(Test-PrPickupAuthority $Record)) { return $false }
        Assert-PrWorkflowMessage -Record $Record -LocalOnly
        $link = $Record.references | Where-Object { $_.reference_id -ceq 'pr-workflow-v1' }
        $p = $Record.payload
        if ($Record.message_type -ceq 'result') {
            return [bool]($Record.parent_message_id -and !$Record.authorization.business_action_authorized -and
                $p.business_action_performed -is [bool] -and (Test-ScanText $p.summary) -and
                (Test-ScanText $p.final_state) -and $p.parent_dispatch_id -ceq $link.parent_dispatch_id -and
                $p.parent_payload_hash -ceq $link.parent_hash)
        }
        if (Get-ScanRequestIssue $Record $route) { return $false }
        $monitor = $p.completion_mode -ceq 'route-and-monitor'
        if ($link.require_result -ne $monitor) { return $false }
        if ($Record.parent_message_id) {
            if (!$monitor -or $route -cne 'ReviewPacket' -or $p.parent_dispatch_id -cne $link.parent_dispatch_id -or
                $p.parent_payload_hash -cne $link.parent_hash) { return $false }
        } elseif (($link.root_owner -ceq 'Source') -ne $monitor) { return $false }
        if ($route -ceq 'SplitCombinedScan') { return [bool]$p.scan_reference.content_hash }
        return [bool]($p.packet_reference.content_hash -and $p.saved_document_reference.content_hash)
    } catch { return $false }
}

function Get-ScanLineage($Record,$Index,$Pins) {
    $cursor = $Record
    for ($depth=0; $depth -lt 3; $depth++) {
        if (!(Test-PrDocScanRoute $cursor $Pins)) { throw 'Invalid scan workflow' }
        if (!$cursor.parent_message_id) { return }
        $parent = $Index.byId[$cursor.parent_message_id]
        $link = $cursor.references | Where-Object { $_.reference_id -ceq 'pr-workflow-v1' }
        Assert-PrWorkflowMessage -Record $cursor -ParentRecord $parent -RootRecord $Index.byId[$link.root_message_id]
        [pscustomobject]@{message_id=$parent.message_id;version=Get-LtVersion $parent}
        $cursor = $parent
    }
    throw 'Unexpected scan workflow depth'
}

function Test-ScanHistory($Row,$Pins) {
    if ($Row.message_id -like 'test-*' -or $Row.payload.synthetic_test -or $Row.schema_version -ne 1 -or
        $Row.authoritative -isnot [bool] -or !$Row.authoritative -or $Row.administrative_closure -or
        $Row.events -isnot [array] -or $Row.attempts -isnot [array] -or $Row.attempts.Count -or
        ($Row.attempt_count -isnot [int] -and $Row.attempt_count -isnot [long]) -or $Row.attempt_count -ne 0 -or
        $Row.receipt.message_id -cne $Row.message_id -or $Row.receipt.dispatch_id -cne $Row.dispatch_id -or
        $Row.receipt.payload_hash -cne $Row.payload_hash -or !(Test-LtReceipt $Row) -or
        ($Row.payload.dispatch_id -and $Row.payload.dispatch_id -cne $Row.dispatch_id)) { return $false }
    $expected = @('Created','Accepted')
    if ($Row.state -cne 'Accepted') { $expected += 'ProcessingStarted' }
    if ($Row.state -cnotin 'Accepted','Processing') { $expected += 'FinalResult' }
    $i = 0
    $at = [DateTimeOffset]$Row.created_at_utc
    foreach ($e in $Row.events) {
        $owner = if ($i) { $Row.destination } else { $Row.source }
        if (!(Test-ScanEndpoint $e.actor $Pins) -or $e.actor.task_id -cne $owner.task_id -or
            !$e.at_utc -or [DateTimeOffset]$e.at_utc -lt $at) { return $false }
        $at = [DateTimeOffset]$e.at_utc
        if ($e.event -ceq 'StatusUpdated' -and $i -ge 2 -and $i -le 3) { continue }
        if ($e.event -ceq 'Created' -and $at -ne [DateTimeOffset]$Row.created_at_utc) { return $false }
        if ($e.event -ceq 'Accepted' -and ($at -lt [DateTimeOffset]$Row.receipt.accepted_at_utc -or
            [DateTimeOffset]$Row.receipt.accepted_at_utc -lt [DateTimeOffset]$Row.created_at_utc)) { return $false }
        if ($e.event -cne $expected[$i]) { return $false }
        $i++
    }
    $i -eq $expected.Count
}

function Get-ReceivedScanIssue($Row,$Index,$Pins,$ProtectedIds) {
    $protection = Get-PrPickupProtection $Row $ProtectedIds @()
    if ($protection) { return $protection }
    if (!(Test-ScanHistory $Row $Pins) -or !(Test-PrPickupParent $Row)) { return 'Evidence' }
    if ($Index.conflicts.ContainsKey($Row.message_id)) { return 'DuplicateRisk' }
    Get-PrPickupDependency $Row $Index.byId $ProtectedIds $Index.conflicts
}

# Keep the split out of ordinary work while any packet or its return is
# unresolved. Never suppress the return itself or another independent scan.
function Test-ScanPacketsClosed($Split,$Index,$Pins,$ProtectedIds) {
    foreach ($packet in $Index.children[$Split.message_id]) {
        if ($packet.message_type -ceq 'result') {
            # Only a terminal split can already have a direct return.
            if ($Split.state -cin 'Queued','Accepted','Processing' -or
                (Get-ScanRoute $packet $Pins) -cne 'ScanResult') { return $false }
            continue
        }
        if ((Get-ScanRoute $packet $Pins) -cne 'ReviewPacket' -or !(Test-LtCompleted $packet) -or
            !(Test-ScanHistory $packet $Pins) -or $Index.conflicts.ContainsKey($packet.message_id) -or
            (Get-PrPickupProtection $packet $ProtectedIds @())) { return $false }
        $returns = $Index.children[$packet.message_id]
        if ($returns.Count -ne 1) { return $false }
        $reply = $returns[0]
        if ((Get-ScanRoute $reply $Pins) -cne 'PacketResult' -or !(Test-LtCompleted $reply) -or
            !(Test-ScanHistory $reply $Pins) -or $Index.conflicts.ContainsKey($reply.message_id) -or
            (Get-PrPickupProtection $reply $ProtectedIds @())) { return $false }
        $null = Get-ScanLineage $reply $Index $Pins
    }
    $true
}

function Get-PrDocScanPlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Records,
        [Parameter(Mandatory)][string]$Room,
        [Parameter(Mandatory)]$Evidence,
        [string[]]$Blocked=@(),
        [object[]]$PriorEffects=@(),
        [switch]$OwnerReview,
        [switch]$Received
    )
    $ErrorActionPreference = 'Stop'
    $pins = Get-PrDocScanRooms
    $strict = $OwnerReview -or $Received
    $states = if ($Received) { 'Accepted','Processing' } else { 'Queued' }
    if ($strict -and (!$PSBoundParameters.ContainsKey('PriorEffects') -or $null -eq $PriorEffects)) {
        throw 'Review prior filing and handoff evidence before owner pickup'
    }
    if ($Room -cnotin $pins.Keys -or $Evidence.Digest -isnot [string] -or $Evidence.Digest -cnotmatch '^[A-F0-9]{64}\z' -or
        $Evidence.Holds -isnot [array] -or $Evidence.Holds.Count -or $Evidence.BlockingMessageIds -isnot [array]) {
        throw 'Incomplete or changed recipient evidence'
    }
    $index = New-ScanIndex $Records $pins $PriorEffects
    $protectedIds = @($Blocked) + @($Evidence.BlockingMessageIds) + @(Get-PrRetiredNoticeId) + @(Get-PrRetiredRepairId) +
        @('prmsg-dispatcher-doc-scan-capitalone-6426-202612-location-review-001')
    $excluded = [Collections.Generic.List[object]]::new()
    $ready = [Collections.Generic.List[object]]::new()
    foreach ($row in $Records) {
        if ($row.destination.project_room -cne $Room -or $row.state -cnotin $states -or
            ($strict -and $Room -ceq 'Doc Scan' -and $row.source.project_room -notin 'Email Monitor','Invoice Entry') -or
            ($Room -cne 'Doc Scan' -and $row.source.project_room -ine 'Doc Scan')) { continue }
        try {
            $route = Get-ScanRoute $row $pins
            $issue = if (!$route) { 'Route' }
                elseif ($Received) { Get-ReceivedScanIssue $row $index $pins $protectedIds }
                else { Get-PrPickupReason $row $index.byId $protectedIds @() $index.conflicts }
            $parent = if ($row.parent_message_id) { $index.byId[$row.parent_message_id] }
            if ($route -ceq 'ReviewPacket' -and $row.parent_message_id -and (!$issue -or $issue -ceq 'Dependency')) {
                $issue = if (!(Test-ScanForwardLink $row $index $pins $protectedIds)) { 'Dependency' }
            }
            # A processing owner may already have filed the scan that led to
            # a packet. It can reconcile that evidence, never repeat the filing.
            $reconcileOnly = $Received -and $row.state -ceq 'Processing' -and $index.effects.ContainsKey($row.message_id)
            if (!$issue -and !$reconcileOnly -and $index.effects.ContainsKey($row.message_id)) { $issue = 'DuplicateRisk' }
            if (!$issue) {
                $issue = if ($row.message_type -ceq 'result') { Get-ScanReturnIssue $row $parent $pins $protectedIds $index }
                    else { Get-ScanRequestIssue $row $route }
            }
            if (!$issue -and $strict) {
                $ancestors = @(Get-ScanLineage $row $index $pins)
                foreach ($link in $ancestors) {
                    if (!(Test-ScanHistory $index.byId[$link.message_id] $pins)) { $issue = 'Dependency' }
                }
                $split = if ($route -ceq 'SplitCombinedScan') { $row } elseif ($route -ceq 'ScanResult') { $parent }
                if ($split -and !(Test-ScanPacketsClosed $split $index $pins $protectedIds)) { $issue = 'Dependency' }
            }
            if (!$issue) {
                $item = [ordered]@{
                    message_id=$row.message_id; dispatch_id=$row.dispatch_id; route=$route
                    parent_message_id=$row.parent_message_id; message_type=$row.message_type; state=$row.state
                    created_at_utc=[DateTimeOffset]$row.created_at_utc
                    payload_hash=$row.payload_hash; version=Get-LtVersion $row
                    parent_version=if ($parent) { Get-LtVersion $parent } else { $null }
                }
                if ($strict) {
                    $item.reconcile_only = [bool]($reconcileOnly -or $row.message_type -ceq 'result')
                    $item.ancestors = $ancestors
                    $item.review_token = Get-LtVersion ([ordered]@{
                        version=$item.version; ancestors=$ancestors; evidence=$Evidence.Digest
                        blocked=$protectedIds; prior_effects=$PriorEffects; received=[bool]$Received
                    })
                }
                $ready.Add([pscustomobject]$item)
                continue
            }
        } catch { $issue = 'Evidence' }
        $excluded.Add([pscustomobject]@{ref=(Get-PrMessageDigest $row.message_id).Substring(0,16);reason=$issue})
    }
    $order = @($ready | Sort-Object created_at_utc,message_id)
    [pscustomobject]@{
        review_only=$true; approved=$false; room=$Room; candidates=$order.Count
        next_for_review=$order[0]; protected=$excluded.ToArray(); evidence=$Evidence.Digest
    }
}

Export-ModuleMember -Function Get-PrDocScanPlan,Get-PrDocScanRooms,Test-PrDocScanRoute
