# Opt-in correlation on existing messages. These functions never open the queue.
. "$PSScriptRoot\low-token\Common.ps1"

function Get-WorkflowId([string]$RootId) {
    Assert-LtId $RootId
    'wf-' + (Get-PrMessageDigest "pr-workflow-v1/$RootId")
}

function Get-WorkflowRef($Row) {
    $links = @($Row.references | Where-Object { $_.reference_id -ieq 'pr-workflow-v1' })
    if ($links.Count -ne 1) { throw 'WorkflowReferenceMissingOrRepeated' }
    $links[0]
}

function New-PrWorkflowReference {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$MessageId,
        [Parameter(Mandatory)][string]$DispatchId,
        [Parameter(Mandatory,ParameterSetName='Root')][ValidateSet('Source','Destination',IgnoreCase=$false)][string]$RootCompletionOwner,
        [Parameter(Mandatory,ParameterSetName='Child')]$ParentRecord,
        [Parameter(Mandatory,ParameterSetName='Child')][string]$WorkflowId,
        [switch]$RequireResult
    )
    $ErrorActionPreference = 'Stop'
    Assert-LtId $MessageId
    Assert-LtId $DispatchId
    if (Test-PrRetiredNotice $MessageId $DispatchId $null) { throw 'RetiredNoticeNoReplay' }
    $rootId = $MessageId
    $previous = $null
    $hash = $null
    if ($PSCmdlet.ParameterSetName -eq 'Child') {
        Assert-PrWorkflowMessage -Record $ParentRecord -LocalOnly
        $link = Get-WorkflowRef $ParentRecord
        if ($link.workflow_id -cne $WorkflowId -or $ParentRecord.authoritative -isnot [bool] -or !$ParentRecord.authoritative -or
            $ParentRecord.administrative_closure -or $MessageId -ieq $ParentRecord.message_id -or
            $MessageId -ieq $link.root_message_id -or $DispatchId -ieq $ParentRecord.dispatch_id) {
            throw 'UnexpectedWorkflowParent'
        }
        $rootId = $link.root_message_id
        $RootCompletionOwner = $link.root_owner
        $previous = $ParentRecord.dispatch_id
        $hash = $ParentRecord.payload_hash
    } else {
        $WorkflowId = Get-WorkflowId $rootId
        if ($RootCompletionOwner -ceq 'Source' -and !$RequireResult) { throw 'SourceOwnerNeedsReturn' }
    }
    # value is a locator for the sender contract. No business or mail duplicate key.
    [pscustomobject][ordered]@{
        reference_id='pr-workflow-v1'; value=$WorkflowId; workflow_id=$WorkflowId
        root_message_id=$rootId; root_owner=$RootCompletionOwner
        bound_message_id=$MessageId; bound_dispatch_id=$DispatchId
        parent_dispatch_id=$previous; parent_hash=$hash; require_result=[bool]$RequireResult
    }
}

function Test-WorkflowEndpoint($A,$B) {
    $A.project_room -ceq $B.project_room -and $A.task_id -ceq $B.task_id -and $A.machine -ceq $B.machine
}

function Assert-PrWorkflowMessage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Record,
        [Parameter(Mandatory,ParameterSetName='Local')][switch]$LocalOnly,
        [Parameter(ParameterSetName='Linked')]$ParentRecord,
        [Parameter(ParameterSetName='Linked')]$RootRecord
    )
    $ErrorActionPreference = 'Stop'
    Assert-WorkflowLink $Record $ParentRecord $RootRecord $LocalOnly.IsPresent $false
}

# Only the private projection can reuse the immutable checks already performed
# by Get-ProgressIndex on its own snapshot. Send always validates the bytes.
function Assert-WorkflowLink($Record,$ParentRecord,$RootRecord,$LocalOnly,$Indexed) {
    $r = $Record
    $w = Get-WorkflowRef $r
    foreach ($name in 'reference_id','value','workflow_id','root_message_id','root_owner','bound_message_id','bound_dispatch_id') {
        if ($w.$name -isnot [string]) { throw 'InvalidWorkflowField' }
    }
    if (@($w.PSObject.Properties).Count -ne 10 -or !$w.PSObject.Properties['parent_hash'] -or
        !$w.PSObject.Properties['parent_dispatch_id']) { throw 'UnexpectedWorkflowFields' }
    foreach ($id in $r.message_id,$r.dispatch_id,$w.root_message_id) {
        if ($id -isnot [string]) { throw 'InvalidWorkflowIdentity' }
        Assert-LtId $id
    }
    foreach ($endpoint in $r.source,$r.destination) {
        if ($endpoint.project_room -isnot [string] -or
            $endpoint.project_room -cnotmatch '^[A-Za-z0-9][A-Za-z0-9 .&()/,_-]{0,79}\z' -or
            $endpoint.task_id -isnot [string] -or !$endpoint.task_id.Trim() -or
            $endpoint.machine -isnot [string] -or !$endpoint.machine.Trim()) { throw 'InvalidWorkflowEndpoint' }
    }
    if ($w.reference_id -cne 'pr-workflow-v1' -or $w.workflow_id -isnot [string] -or
        $w.workflow_id -cne (Get-WorkflowId $w.root_message_id) -or $w.value -cne $w.workflow_id -or
        $w.bound_message_id -cne $r.message_id -or $w.bound_dispatch_id -cne $r.dispatch_id -or
        $w.root_owner -cnotin 'Source','Destination' -or $w.require_result -isnot [bool] -or
        $r.authorization.evidence_reference -isnot [string] -or !$r.authorization.evidence_reference.Trim() -or
        $r.authorization.evidence_reference -ieq 'pr-workflow-v1' -or
        $r.authorization.evidence_reference -cnotin $r.references.reference_id -or
        $r.message_type -cnotin 'request','decision','result' -or
        ($r.message_type -ceq 'result' -and $w.require_result) -or
        ($r.message_type -ceq 'request' -and $r.destination.project_room -ceq 'Email Monitor' -and
         $r.payload.delivery_request_id -and !$w.require_result) -or
        (Test-PrRetiredNotice $r.message_id $r.dispatch_id $null) -or
        (!$Indexed -and !(Test-PrMessageHashValid $r))) { throw 'InvalidWorkflowBinding' }
    if ($r.receipt -and ($r.receipt.message_id -cne $r.message_id -or
        !(Test-LtReceipt $r -IntegrityAlreadyValid))) { throw 'InvalidWorkflowReceipt' }
    if (!$r.parent_message_id) {
        if ($r.message_id -cne $w.root_message_id -or $r.message_type -cne 'request' -or
            $null -ne $w.parent_hash -or $null -ne $w.parent_dispatch_id -or
            ($w.root_owner -ceq 'Source' -and !$w.require_result)) { throw 'InvalidWorkflowRoot' }
        return
    }
    Assert-LtId $r.parent_message_id
    Assert-LtId $w.parent_dispatch_id
    if ($r.parent_message_id -isnot [string] -or $w.parent_hash -isnot [string] -or $w.parent_dispatch_id -isnot [string] -or
        $r.message_id -ieq $w.root_message_id -or $r.message_id -ieq $r.parent_message_id -or
        $r.dispatch_id -ieq $w.parent_dispatch_id -or $w.parent_hash -cnotmatch '^[a-f0-9]{64}\z' -or
        ($r.payload.parent_message_id -and $r.payload.parent_message_id -cne $r.parent_message_id) -or
        ($r.payload.parent_payload_hash -and $r.payload.parent_payload_hash -cne $w.parent_hash)) {
        throw 'InvalidWorkflowParent'
    }
    if ($LocalOnly) { return }
    if (!$ParentRecord -or !$RootRecord -or $RootRecord.message_id -cne $w.root_message_id -or
        $RootRecord.parent_message_id -or $ParentRecord.message_id -cne $r.parent_message_id -or
        $ParentRecord.dispatch_id -cne $w.parent_dispatch_id -or $ParentRecord.payload_hash -cne $w.parent_hash) {
        throw 'WorkflowParentMismatch'
    }
    foreach ($prior in $RootRecord,$ParentRecord) {
        if (!$Indexed) { Assert-WorkflowLink $prior $null $null $true $false }
        $ref = Get-WorkflowRef $prior
        if ($prior.authoritative -isnot [bool] -or !$prior.authoritative -or $prior.administrative_closure -or
            $ref.workflow_id -cne $w.workflow_id -or $ref.root_owner -cne $w.root_owner -or
            $prior.dispatch_id -ieq $r.dispatch_id) { throw 'WorkflowChainMismatch' }
    }
    $reverse = (Test-WorkflowEndpoint $ParentRecord.destination $r.source) -and
        (Test-WorkflowEndpoint $ParentRecord.source $r.destination)
    if ($r.message_type -ceq 'result') {
        $links = @($r.references | Where-Object { $_.message_id -ceq $r.parent_message_id })
        if (!$reverse -or $ParentRecord.message_type -ceq 'result' -or
            !(Test-PrMessageTerminal $ParentRecord -IntegrityAlreadyValid) -or $links.Count -ne 1 -or
            $links[0].payload_hash -cne $w.parent_hash -or
            $r.payload.delivery_request_id -cne $ParentRecord.payload.delivery_request_id) {
            throw 'WorkflowReturnMismatch'
        }
        if (($ParentRecord.source.project_room -ceq 'Doc Scan' -and $ParentRecord.destination.project_room -ceq 'Invoice Entry') -or
            ($ParentRecord.source.project_room -ceq 'Email Monitor' -and $ParentRecord.destination.project_room -ceq 'Doc Scan')) {
            if (!(Get-WorkflowRef $ParentRecord).require_result -or $ParentRecord.payload.completion_mode -cne 'route-and-monitor' -or
                $r.payload.parent_dispatch_id -cne $ParentRecord.dispatch_id -or $r.payload.parent_payload_hash -cne $ParentRecord.payload_hash -or
                $r.payload.final_state -cne $ParentRecord.result.state -or $r.payload.business_action_performed -isnot [bool] -or
                $ParentRecord.result.data.business_action_performed -isnot [bool] -or
                $r.payload.business_action_performed -ne $ParentRecord.result.data.business_action_performed -or
                $r.authorization.business_action_authorized -isnot [bool] -or $r.authorization.business_action_authorized) {
                throw 'WorkflowScanReturnMismatch'
            }
        }
    } elseif ($r.message_type -ceq 'decision' -and !$reverse) {
        throw 'WorkflowDecisionRouteMismatch'
    } elseif (!(Test-WorkflowEndpoint $ParentRecord.destination $r.source) -and
              !(Test-WorkflowEndpoint $ParentRecord.source $r.source)) {
        throw 'WorkflowSourceMismatch'
    }
}

function Test-DeliveryConfirmation($Payload) {
    if ($Payload.status -cne 'Sent and Verified' -or @($Payload.PSObject.Properties).Count -ne 7) { return $false }
    foreach ($key in 'delivery_request_id','sent_message_id','subject') {
        if ($Payload.$key -isnot [string] -or !$Payload.$key.Trim()) { return $false }
    }
    try { $null = Get-ProgressTime $Payload.sent_timestamp } catch { return $false }
    return ($Payload.recipients.to -and $Payload.recipients.PSObject.Properties['cc'] -and
        $Payload.recipients.PSObject.Properties['bcc'] -and $Payload.attachment_verification)
}

# A wait is a reporting signal from the owning room. Never infer intent from a
# subject, delivery timestamp or free text. Only a linked decision ends the wait.
function Get-WorkflowWait($Root,$Rows,$Returns,$Decisions,$Buckets) {
    $waiting = $false
    $events = @($Root.events | Where-Object { $_.event -ceq 'StatusUpdated' -and $_.detail -imatch '^\s*PR-WORKFLOW/' })
    $updates = @($Root.status_updates | Where-Object { $_.detail -imatch '^\s*PR-WORKFLOW/' })
    if ($events.Count -ne $updates.Count) { throw 'UnpairedWorkflowWait' }
    for ($i = 0; $i -lt $updates.Count; $i++) {
        $update = $updates[$i]
        if ($update.detail -cnotmatch '^PR-WORKFLOW/1 WaitingForWes ([A-Za-z0-9][A-Za-z0-9._-]{2,127})\z') {
            throw 'UnknownWorkflowUpdate'
        }
        $id = $Matches[1]
        $delivery = $Rows[$id]
        $callback = $Returns[$id]
        $event = $events[$i]
        if (!$event -or $event.detail -cne $update.detail -or !(Test-WorkflowEndpoint $event.actor $Root.destination) -or
            $update.machine -cne $Root.destination.machine -or !$delivery -or $delivery.message_id -cne $id -or
            !(Test-WorkflowEndpoint $delivery.source $Root.destination) -or
            $Buckets[$id] -cne 'completed' -or !$callback -or $Buckets[$callback.message_id] -cne 'completed' -or
            !(Test-DeliveryConfirmation $callback.payload) -or
            (Get-ProgressTime $event.at_utc) -lt (Get-ProgressTime $update.at_utc) -or
            (Get-ProgressTime $update.at_utc) -lt (Get-ProgressTime $callback.result.completed_at_utc)) {
            throw 'UnverifiedWorkflowWait'
        }
        if (!$Decisions.ContainsKey($id)) { $waiting = $true; continue }
        $decision = $Decisions[$id]
        if ((Get-ProgressTime $decision.created_at_utc) -lt (Get-ProgressTime $event.at_utc)) {
            throw 'StaleWorkflowDecision'
        }
    }
    $waiting
}

function Get-WorkflowSummary($Id,$Group,$Index,$Conflicts) {
    $rows = @{}
    $returns = @{}
    $decisions = @{}
    $blocked = @()
    $missing = @()
    $active = @()
    $buckets = $Index.buckets
    $first = Get-WorkflowRef $Group[0]
    $root = $Index.rows[$first.root_message_id]
    if (!$root -or $root.parent_message_id -or $root.message_id -cne $first.root_message_id) { throw 'MissingWorkflowRoot' }
    $rootLink = Get-WorkflowRef $root
    if ($rootLink.workflow_id -cne $Id) { throw 'WrongWorkflowRoot' }
    foreach ($r in $Group) {
        $key = $r.message_id
        $bucket = $buckets[$key]
        if ($Conflicts.ContainsKey($key) -or $bucket -cin 'unverified','synthetic','closed' -or !$bucket) {
            throw 'UnverifiedWorkflowMember'
        }
        $rows.Add($key,$r)
        $parent = $null
        if ($r.parent_message_id) {
            $parent = $Index.rows[$r.parent_message_id]
        }
        Assert-WorkflowLink $r $parent $root $false $true
        if ($r.message_type -ceq 'result') {
            $returns.Add($r.parent_message_id,$r)
            if ($bucket -ceq 'completed' -and $parent.destination.project_room -ceq 'Email Monitor' -and
                $parent.payload.delivery_request_id -and !(Test-DeliveryConfirmation $r.payload)) {
                $blocked += $r
            }
        }
        if ($r.message_type -ceq 'decision') { $decisions.Add($r.parent_message_id,$r) }
        if ($bucket -cin 'ambiguous','exhausted','blocked','wrong_room','needs_wes','deferred') {
            $blocked += $r
        }
    }
    # Follow immutable parent links once per member. Reject cycles and gaps.
    $reached = @{}
    $reached[$root.message_id] = $true
    foreach ($r in $Group) {
        $cursor = $r
        $trail = @{}
        while (!$reached.ContainsKey($cursor.message_id)) {
            $trail.Add($cursor.message_id,$true)
            $cursor = $rows[$cursor.parent_message_id]
            if (!$cursor) { throw 'MissingWorkflowAncestor' }
        }
        foreach ($key in $trail.Keys) { $reached[$key] = $true }
        if ($buckets[$r.message_id] -ceq 'completed') {
            if ((Get-WorkflowRef $r).require_result -and !$returns.ContainsKey($r.message_id)) { $missing += $r }
        } else { $active += $r }
    }
    $owner = $root.source.project_room
    if ($rootLink.root_owner -ceq 'Destination' -and $root.receipt) { $owner = $root.destination.project_room }
    $wait = Get-WorkflowWait $root $rows $returns $decisions $buckets
    $rooms = @()
    $attention = $true
    if ($blocked.Count) {
        $status = 'Exception'
        $rooms = @($blocked | ForEach-Object {
            if ($buckets[$_.message_id] -ceq 'needs_wes') { 'Wes' } else { $_.destination.project_room }
        })
    } elseif ($missing.Count) {
        $status = 'AwaitingResult'
        $rooms = @($missing | ForEach-Object { $_.destination.project_room })
    } elseif ($wait) {
        $status = 'WaitingForWes'
        $rooms = @('Wes')
    } elseif (!$active.Count) {
        # Require final evidence from the selected owner after its dependencies.
        # A source-owned root closes through its verified return to the source.
        $closure = if ($rootLink.root_owner -ceq 'Source') { $returns[$root.message_id] } else { $root }
        $closedAt = Get-ProgressTime $closure.result.completed_at_utc
        foreach ($item in $Group) {
            if ((Get-ProgressTime $item.result.completed_at_utc) -gt $closedAt) { throw 'PrematureWorkflowClosure' }
        }
        $status = 'Completed'
        $attention = $false
    } else {
        # A child may be the only next action while its parent stays Processing.
        $openParents = @{}
        foreach ($item in $active) {
            while ($item.parent_message_id -and !$openParents.ContainsKey($item.parent_message_id)) {
                $openParents[$item.parent_message_id] = $true
                $item = $rows[$item.parent_message_id]
            }
        }
        $leaves = @($active | Where-Object { !$openParents.ContainsKey($_.message_id) })
        $rooms = @($leaves | ForEach-Object { $_.destination.project_room })
        $status = if ($leaves.Count -eq 1) { $leaves[0].state } else { 'InProgress' }
        $attention = $false
    }
    [pscustomobject][ordered]@{
        workflow_id=$Id; root_ref=(Get-PrMessageDigest $root.message_id).Substring(0,16)
        root_room=$root.destination.project_room; root_machine=$root.destination.machine
        origin_room=$root.source.project_room; completion_owner=$owner
        responsible_rooms=@($rooms | Sort-Object -Unique)
        status=$status; attention=$attention; message_count=$rows.Count
        outstanding_count=$active.Count; missing_results=$missing.Count; exceptions=$blocked.Count
    }
}

function Get-PrWorkflowStatus {
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Records)
    $ErrorActionPreference = 'Stop'
    . "$PSScriptRoot\ProgressEvidence.ps1"
    $groups = @{}
    $conflicts = @{}
    $dispatches = @{}
    $legacy = @{}
    $children = @{}
    $membership = @{}
    $marked = [Collections.Generic.List[object]]::new()
    $untracked = 0
    $invalid = 0
    foreach ($r in $Records) {
        if (!$r -or $r.message_id -isnot [string] -or !$r.message_id) { $invalid++; continue }
        if ($r.dispatch_id -is [string] -and $r.dispatch_id) {
            $prior = $dispatches[$r.dispatch_id]
            if ($prior -and $prior -cne $r.message_id) {
                $conflicts[$prior] = $true
                $conflicts[$r.message_id] = $true
            }
            $dispatches[$r.dispatch_id] = $r.message_id
        }
        if ('pr-workflow-v1' -in $r.references.reference_id) {
            $marked.Add($r)
            $membership[$r.message_id] = $true
        } else {
            $untracked++
            $legacy[$r.message_id] = $true
            if ($r.parent_message_id -is [string] -and $r.parent_message_id) { $children[$r.parent_message_id] = $true }
        }
    }
    # A legacy child on a tracked parent leaves coverage uncertain. A different
    # workflow's child cannot silently disappear from its real parent's view.
    foreach ($key in $membership.Keys) {
        if ($legacy.ContainsKey($key) -or $children.ContainsKey($key)) { $conflicts[$key] = $true }
    }
    $index = Get-ProgressIndex $marked.ToArray()
    $invalid += $index.invalid_ids
    foreach ($row in $marked) {
        if ($row.parent_message_id -isnot [string] -or !$row.parent_message_id) { continue }
        try {
            $parent = Get-WorkflowRef $index.rows[$row.parent_message_id]
            $child = Get-WorkflowRef $index.rows[$row.message_id]
            if ($child.workflow_id -cne $parent.workflow_id) { throw 'CrossWorkflowChild' }
        } catch {
            $conflicts[$row.message_id] = $true
            $conflicts[$row.parent_message_id] = $true
        }
    }
    foreach ($key in $index.rows.Keys) {
        $r = $index.rows[$key]
        try {
            $link = Get-WorkflowRef $r
            $id = $link.workflow_id
            if ($id -isnot [string] -or $id -cnotmatch '^wf-[a-f0-9]{64}\z') { throw 'InvalidWorkflowId' }
            if (!$groups.ContainsKey($id)) { $groups[$id] = [Collections.Generic.List[object]]::new() }
            $groups[$id].Add($r)
        } catch { $invalid++ }
    }
    $views = @(foreach ($id in ($groups.Keys | Sort-Object)) {
        $group = $groups[$id].ToArray()
        try {
            Get-WorkflowSummary $id $group $index $conflicts
        } catch {
            $invalid++
            [pscustomobject]@{workflow_id=$id; status='Unverified'; attention=$true; message_count=$group.Count
                root_ref=$null; root_room=$null; root_machine=$null
                origin_room=$null; completion_owner=$null; responsible_rooms=@()
                outstanding_count=$null; missing_results=$null; exceptions=$null}
        }
    })
    [pscustomobject][ordered]@{
        status=if ($invalid) { 'partial' } else { 'available' }
        workflows=$views; count=$views.Count; untracked_rows=$untracked
        unverified=$invalid; duplicate_rows=$index.duplicates
    }
}

# Link a verified reply only to the outstanding draft. The caller checks the
# actual mailbox, attachment and packet. A link grants no business authority.
function New-PrTimecardDecisionReference {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object[]]$Records,
        [Parameter(Mandatory)][string]$WorkflowId,
        [Parameter(Mandatory)][string]$DeliveryMessageId,
        [Parameter(Mandatory)][string]$VerifiedSentMessageId,
        [Parameter(Mandatory)][string]$ReplySender,
        [Parameter(Mandatory)][ValidatePattern('^[a-fA-F0-9]{64}\z')][string]$SentDraftHash,
        [Parameter(Mandatory)][ValidatePattern('^[a-fA-F0-9]{64}\z')][string]$CurrentDraftHash,
        [Parameter(Mandatory)][string]$MessageId,
        [Parameter(Mandatory)][string]$DispatchId
    )
    $ErrorActionPreference = 'Stop'
    if ($ReplySender -notin 'WesWill@BuyYourHomeLLC.com','Wes@myBrowning.net' -or
        $SentDraftHash -ine $CurrentDraftHash) { throw 'TimecardReplyEvidenceMismatch' }
    $view = Get-PrWorkflowStatus -Records $Records
    $case = @($view.workflows | Where-Object { $_.workflow_id -ceq $WorkflowId })
    if ($case.Count -ne 1 -or $case[0].status -cne 'WaitingForWes' -or
        $case[0].completion_owner -cne 'Invoice Entry') { throw 'NoVerifiedTimecardWait' }

    $drafts = @($Records | Where-Object { $_.message_id -ceq $DeliveryMessageId })
    if ($drafts.Count -ne 1) { throw 'TimecardDraftNotUnique' }
    $draft = $drafts[0]
    $link = Get-WorkflowRef $draft
    $roots = @($Records | Where-Object { $_.message_id -ceq $link.root_message_id })
    $returns = @($Records | Where-Object { $_.parent_message_id -ceq $DeliveryMessageId -and $_.message_type -ceq 'result' })
    $prior = @($Records | Where-Object {
        ($_.parent_message_id -ceq $DeliveryMessageId -and $_.message_type -ceq 'decision') -or
        $_.message_id -ieq $MessageId -or $_.dispatch_id -ieq $DispatchId
    })
    . "$PSScriptRoot\RecipientPickup.ps1"
    $rooms = Get-PrPickupRooms
    $root = $roots[0]
    $waits = @($root.status_updates | Where-Object { $_.detail -cmatch '^PR-WORKFLOW/' })
    if ($roots.Count -ne 1 -or $root.state -cne 'Processing' -or $link.workflow_id -cne $WorkflowId -or
        $draft.message_type -cne 'request' -or !$link.require_result -or
        $root.source.project_room -cne 'Email Monitor' -or $root.destination.project_room -cne 'Invoice Entry' -or
        $root.source.machine -cne 'OFFICEASSIST' -or $root.destination.machine -cne 'OFFICEASSIST' -or
        $root.source.task_id -cne $rooms['Email Monitor'] -or $root.destination.task_id -cne $rooms['Invoice Entry'] -or
        !(Test-WorkflowEndpoint $draft.destination $root.source) -or !(Test-WorkflowEndpoint $draft.source $root.destination) -or
        !$waits.Count -or $waits[-1].detail -cne "PR-WORKFLOW/1 WaitingForWes $DeliveryMessageId" -or
        $prior.Count -or $returns.Count -ne 1 -or $returns[0].payload.sent_message_id -cne $VerifiedSentMessageId) {
        throw 'TimecardDraftLinkMismatch'
    }
    New-PrWorkflowReference -MessageId $MessageId -DispatchId $DispatchId -ParentRecord $draft -WorkflowId $WorkflowId
}

Export-ModuleMember -Function New-PrWorkflowReference, New-PrTimecardDecisionReference, Assert-PrWorkflowMessage, Get-PrWorkflowStatus
