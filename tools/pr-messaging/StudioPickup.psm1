# WESSTUDIO owner review. No file writes, notification or queue access here.
. "$PSScriptRoot\low-token\Common.ps1"
Import-Module "$PSScriptRoot\ProjectRoomWorkflow.psm1" -Scope Local
Import-Module "$PSScriptRoot\ProjectRoomDeferrals.psm1" -Scope Local
$script:pins = @{
    'Jean Wright'='019e8e54-f8c3-7233-88dd-e1dffd79c9a6'
    'Create PR'='019fdc5e-a1da-7e10-b388-a3be3830ac89'
}

function Assert-PrStudioManifests($Jean,$Create) {
    foreach ($m in $Jean,$Create) {
        $request = $m -eq $Create
        $name = if ($request) { 'Create PR' } else { 'Jean Wright' }
        $peer = if ($request) { 'Jean Wright' } else { 'Create PR' }
        $type = if ($request) { 'request' } else { 'result' }
        $route = $m.studio_pickup
        if ($m.project_room -cne $name -or $m.skill -cne $name.Replace(' ','-').ToLowerInvariant() -or
            $m.schema_version -ne 2 -or $m.task_id -cne $script:pins[$name] -or $m.execution_machine -cne 'WESSTUDIO' -or
            $m.dispatchable -isnot [bool] -or !$m.dispatchable -or $m.messaging_readiness.status -cne 'ready' -or
            !$m.messaging_readiness.validation_message_id -or $m.messaging_readiness.notification_count -ne 1 -or
            !$m.messaging_readiness.lifecycle_completed_at_utc -or $type -cnotin $m.accepted_message_types -or
            $route.from -cne $peer -or $route.type -cne $type -or $route.operation -cne 'CreateProjectRoom' -or
            $route.completion_owner -cne 'Jean Wright' -or $route.require_result -isnot [bool] -or
            $route.require_result -ne $request -or $route.business_action_authorized -isnot [bool] -or
            $route.business_action_authorized) { throw "Studio route unavailable for $name" }
    }
    $proof=$Jean.messaging_readiness
    if ($proof.manual_intervention -isnot [bool] -or $proof.manual_intervention -or
        !$proof.cross_machine_source -or $proof.cross_machine_source -ieq 'WESSTUDIO' -or
        $proof.dispatcher_task_id -cne '01a06337-1b59-7dc2-9586-6660eb7b5da7') { throw 'Jean unattended proof missing' }
}

function Assert-StudioText($Object,$Fields) {
    foreach ($field in $Fields) {
        if ($Object.$field -isnot [string] -or !$Object.$field.Trim()) { throw "Missing setup field $field" }
    }
}

function Assert-StudioRecord($r,[string]$From,[string]$To,[string]$Type) {
    if ($r.message_type -cne $Type -or $r.source.project_room -cne $From -or $r.destination.project_room -cne $To -or
        $r.source.task_id -cne $script:pins[$From] -or $r.destination.task_id -cne $script:pins[$To] -or
        $r.source.machine -cne 'WESSTUDIO' -or $r.destination.machine -cne 'WESSTUDIO' -or
        $r.schema_version -ne 1 -or $r.authoritative -isnot [bool] -or !$r.authoritative -or
        $r.administrative_closure -or $r.payload.synthetic_test -or $r.payload.business_action_authorized -or
        $r.authorization.business_action_authorized -isnot [bool] -or $r.authorization.business_action_authorized -or
        $r.authorization.authorized_by -cne 'Wes' -or $r.payload -isnot [pscustomobject] -or
        $r.references -isnot [array] -or $r.events -isnot [array] -or $r.events[0].event -cne 'Created' -or
        $r.events[0].actor.task_id -cne $script:pins[$From] -or $r.events[0].actor.project_room -cne $From -or
        $r.events[0].actor.machine -cne 'WESSTUDIO' -or !$r.created_at_utc -or
        [DateTimeOffset]$r.created_at_utc -ne [DateTimeOffset]$r.events[0].at_utc -or
        $r.status_updates -isnot [array] -or $r.attempts -isnot [array] -or $r.attempts.Count -or
        ($r.attempt_count -isnot [int] -and $r.attempt_count -isnot [long]) -or
        ($r.max_attempts -isnot [int] -and $r.max_attempts -isnot [long]) -or
        $r.attempt_count -ne 0 -or $r.max_attempts -ne 1) { throw 'Wrong setup authority, identity or transport history' }
    Assert-PrWorkflowMessage -Record $r -LocalOnly
    Assert-StudioText $r.authorization @('instruction','evidence_reference')
    $ids=@{}
    foreach ($ref in $r.references) {
        Assert-StudioText $ref @('reference_id')
        $ids.Add($ref.reference_id,$ref)
    }
    $link=$ids['pr-workflow-v1']
    if ($link.root_owner -cne 'Source' -or $link.require_result -ne ($Type -ceq 'request')) { throw 'Wrong completion owner' }
}

function Assert-StudioRequest($r) {
    Assert-StudioRecord $r 'Jean Wright' 'Create PR' 'request'
    $p=$r.payload
    if ($r.parent_message_id -or $p.parent_message_id -or $p.supersedes_message_id -or $p.business_action_performed) {
        throw 'Independent setup root required'
    }
    Assert-StudioText $p @('title','request','limits','return_contract')
    $ref=$r.references | Where-Object reference_id -CEQ $r.authorization.evidence_reference
    Assert-StudioText $ref @('value')
    # This immutable pre-rollout request stored scope and source in its
    # instruction and references. Never generalize its missing field exception.
    if ($r.message_id -ceq 'prmsg-jean-createpr-devqa-kickoff-20261226-001') {
        if ($r.dispatch_id -cne 'devqa-kickoff-20261226-001' -or
            $r.payload_hash -cne '8ff51267ff244e02ebbfad5691c68d42669c673cfc32221cd5c18d402e6d4e31') {
            throw 'Unexpected Development & QA binding'
        }
        return
    }
    Assert-StudioText $p @('room_name')
    if ($p.requested_operation -cne 'CreateProjectRoom' -or $p.completion_mode -cne 'route-and-monitor' -or
        $r.authorization.scope -cne 'CreateProjectRoom' -or $ref.authorizer -cne 'Wes') { throw 'Unverified setup scope' }
}

function Get-StudioOutcome($Data,$State) {
    $fields='summary','room_name','owner_task_id','readiness','package_reference','pilot_reference','remaining_gate'
    Assert-StudioText $Data $fields
    if ($Data.business_action_performed -isnot [bool] -or $Data.readiness -cnotin 'ready','pending','blocked' -or
        ($Data.readiness -ceq 'ready' -and ($Data.owner_task_id -ceq 'pending' -or $State -cne 'Completed' -or
            $Data.remaining_gate -ine 'none')) -or
        $Data.owner_task_id -ceq [guid]::Empty.ToString() -or
        ($Data.remaining_gate -ieq 'none' -and $Data.readiness -cne 'ready')) { throw 'Incomplete setup disposition' }
    if ($Data.owner_task_id -cne 'pending') { Assert-LtUuid $Data.owner_task_id }
    $result=[ordered]@{business_action_performed=$Data.business_action_performed}
    foreach ($field in $fields) { $result[$field]=$Data.$field }
    $result
}

function Assert-PrStudioOutcome($Record,$Data,$State) {
    if ($Record.message_type -ceq 'result') {
        if ($Data.business_action_performed -isnot [bool] -or $Data.business_action_performed -or
            $Data.verified_parent_hash -cne $Record.payload.parent_payload_hash) { throw 'Require verified setup result, no new work' }
        return
    }
    Assert-StudioRequest $Record
    $null=Get-StudioOutcome $Data $State
    $requested=Get-StudioRoomName $Record
    if ($Data.room_name -cne $requested) { throw 'Unexpected room in outcome' }
}

function Get-StudioRoomName($r) {
    if ($r.message_id -ceq 'prmsg-jean-createpr-devqa-kickoff-20261226-001') { return 'Development & QA' }
    $r.payload.room_name
}

function New-PrStudioReturn {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$ParentRecord)
    $ErrorActionPreference='Stop'
    $p=$ParentRecord
    Assert-StudioRequest $p
    if (!(Test-PrMessageTerminal $p) -or !(Test-LtReceipt $p) -or
        ($p.events.event -join '/') -cnotmatch '^Created/Accepted(/StatusUpdated)*/ProcessingStarted(/StatusUpdated)*/FinalResult\z' -or
        $p.status_updates.Count -ne ($p.events.Count - 4) -or
        (Get-PrControl $p)) { throw 'Verified terminal setup required' }
    foreach ($event in $p.events | Select-Object -Skip 1) {
        if ($event.actor.project_room -cne 'Create PR' -or $event.actor.task_id -cne $script:pins['Create PR'] -or
            $event.actor.machine -cne 'WESSTUDIO') { throw 'Wrong setup actor' }
    }
    Assert-PrStudioOutcome $p $p.result.data $p.state
    $link=$p.references | Where-Object reference_id -CEQ 'pr-workflow-v1'
    $token=(Get-PrMessageDigest ("studio-return/"+$link.workflow_id)).Substring(0,32)
    $id="prmsg-setup-$token"
    $dispatch="setup-result-$token"
    $body=Get-StudioOutcome $p.result.data $p.state
    $body.final_state=$p.state
    $body.parent_dispatch_id=$p.dispatch_id
    $body.parent_payload_hash=$p.payload_hash
    $body.parent_version=Get-LtVersion $p
    $refs=@(
        [ordered]@{reference_id='setup';message_id=$p.message_id;payload_hash=$p.payload_hash}
        New-PrWorkflowReference -MessageId $id -DispatchId $dispatch -ParentRecord $p -WorkflowId $link.workflow_id
    )
    @{
        MessageId=$id; DispatchId=$dispatch; MessageType='result'; ParentMessageId=$p.message_id; MaxAttempts=1
        SourceProjectRoom='Create PR'; SourceTaskId=$script:pins['Create PR']; SourceMachine='WESSTUDIO'
        DestinationProjectRoom='Jean Wright'; DestinationTaskId=$script:pins['Jean Wright']; DestinationMachine='WESSTUDIO'
        AuthorizationJson='{"authorized_by":"Wes","scope":"ReportSetup","instruction":"Return the verified setup outcome only.","evidence_reference":"setup","business_action_authorized":false}'
        ReferencesJson=(ConvertTo-Json -InputObject $refs -Depth 12 -Compress)
        PayloadJson=($body|ConvertTo-Json -Depth 12 -Compress)
    }
}

function Assert-PrStudioMessage($Record,$Parent) {
    if ($Record.message_type -ceq 'request') { Assert-StudioRequest $Record; return }
    Assert-StudioRecord $Record 'Create PR' 'Jean Wright' 'result'
    Assert-PrWorkflowMessage -Record $Record -RootRecord $Parent -ParentRecord $Parent
    $expected=New-PrStudioReturn -ParentRecord $Parent
    # Compare the complete allowlisted callback with its authoritative source.
    if ($Record.message_id -cne $expected.MessageId -or $Record.dispatch_id -cne $expected.DispatchId -or
        [DateTimeOffset]$Record.created_at_utc -lt [DateTimeOffset]$Parent.result.completed_at_utc -or
        ($Record.payload|ConvertTo-Json -Depth 12 -Compress) -cne $expected.PayloadJson -or
        (ConvertTo-Json -InputObject $Record.references -Depth 12 -Compress) -cne $expected.ReferencesJson -or
        ($Record.authorization|ConvertTo-Json -Depth 12 -Compress) -cne $expected.AuthorizationJson) {
        throw 'Unverified or repeated setup result'
    }
}

# Compare dispatch IDs across both directions. Historical source references
# and room names protect a setup even if someone gave a duplicate a new ID.
function Get-StudioKeys($r) {
    if ($r.dispatch_id) { "dispatch/$($r.dispatch_id)" }
    if ($r.message_type -eq 'result') {
        if ($r.parent_message_id) { "return/$($r.parent_message_id)" }
        return
    }
    if ($r.destination.project_room -ine 'Create PR') { return }
    Get-PrOwnerWorkKeys $r
    $room=Get-StudioRoomName $r
    if ($room -is [string] -and $room.Trim()) { 'room/'+($room.Trim() -replace '\s+',' ') }
    $key=$r.authorization.evidence_reference
    if ($key -and $key -ine 'pr-workflow-v1') {
        foreach ($source in $r.references | Where-Object reference_id -EQ $key) {
            if ($source.value -is [string] -and $source.value.Trim()) { 'evidence/'+$source.value.Trim() }
            if ($source.task_turn_id) { 'turn/'+$source.task_turn_id }
        }
    }
}

function Get-PrStudioPlan {
    [CmdletBinding()]
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Records,
        [string]$Room,$Evidence,[string[]]$Blocked=@(),
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$PriorEffects,[switch]$Received)
    $ErrorActionPreference='Stop'
    if ($Room -cnotin $script:pins.Keys -or $Evidence.Digest -cnotmatch '^[A-F0-9]{64}\z' -or
        $Evidence.BlockingMessageIds -isnot [array] -or $Evidence.UnresolvedMessageIds -isnot [array]) {
        throw 'Missing studio review evidence'
    }
    $byId=@{}; $keys=@{}; $conflicts=@{}; $effects=@{}
    $peer=if ($Room -ceq 'Create PR') { 'Jean Wright' } else { 'Create PR' }
    foreach ($effect in $PriorEffects) {
        if ($effect -isnot [string] -or !$effect.Trim()) { throw 'Supply only confirmed prior room names or message IDs' }
        $effects[($effect.Trim() -replace '\s+',' ')]=$true
    }
    foreach ($r in $Records) {
        Assert-LtId $r.message_id
        $byId.Add($r.message_id,$r)
        foreach ($key in Get-StudioKeys $r) {
            if (!$keys.ContainsKey($key)) { $keys[$key]=$r.message_id }
            elseif ($keys[$key] -cne $r.message_id) {
                $conflicts[$keys[$key]]=$true
                $conflicts[$r.message_id]=$true
            }
        }
    }
    $held=@($Blocked)+@($Evidence.UnresolvedMessageIds)+@(Get-PrRetiredNoticeId)+@(Get-PrRetiredRepairId)
    foreach ($row in $Records) {
        if ($row.state -in 'Delivery Attempted','Delivery Ambiguous' -or $row.administrative_closure) {
            $held += @($row.message_id,$row.dispatch_id)
        }
    }
    $held=@($held | Where-Object {$_} | Sort-Object -Unique)
    $ready=[Collections.Generic.List[object]]::new()
    $protected=[Collections.Generic.List[object]]::new()
    foreach ($row in $Records) {
        if ($row.destination.project_room -ine $Room -or $row.source.project_room -ine $peer -or
            $row.state -notin 'Queued','Accepted','Processing','Delivery Attempted','Delivery Ambiguous') { continue }
        if ($Received -ne ($row.state -in 'Accepted','Processing')) { continue }
        $reason='Evidence'
        try {
            $parent=if ($row.parent_message_id) { $byId[$row.parent_message_id] }
            $isReturn=$Room -ceq 'Jean Wright'
            $reason='Transport'
            if ($row.message_id -in $held -or $row.dispatch_id -in $held -or
                $row.message_id -in $Evidence.BlockingMessageIds -or $row.dispatch_id -in $Evidence.BlockingMessageIds) { throw 'Held' }
            $reason='Dependency'
            if ($row.message_type -cne $(if ($isReturn) {'result'} else {'request'}) -or
                ($parent -and ($parent.message_id -in $held -or $parent.dispatch_id -in $held -or
                    $conflicts[$parent.message_id]))) { throw 'Invalid route or dependency' }
            foreach ($ref in @($row.references)+@($row.payload)) {
                foreach ($key in 'message_id','parent_message_id','dispatch_id','source_message_id','supersedes_message_id','parent_dispatch_id','value') {
                    if ($ref.$key -and $ref.$key -in $held) { throw 'Unresolved reference' }
                }
                if (@($ref.source_message_ids | Where-Object {$_ -in $held}).Count) { throw 'Unresolved sources' }
            }
            $reason='DuplicateRisk'
            if ($conflicts[$row.message_id]) { throw 'Duplicate setup or result' }
            $prior=$effects[$row.message_id] -or $effects[$row.dispatch_id] -or
                (!$isReturn -and $effects[(([string](Get-StudioRoomName $row)).Trim() -replace '\s+',' ')])
            if ($prior -and $row.state -cne 'Processing') { throw 'Existing effect' }
            $reason='Evidence'
            Assert-PrStudioMessage $row $parent
            if ($Received) {
                if (!(Test-PrOwnedWork $row)) { throw 'Bad receipt' }
                $reason='Deferred'
                if (Get-PrControl $row) { throw 'Deferred' }
            } elseif ($row.state -cne 'Queued' -or $row.receipt -or $row.result -or
                    $row.events.Count -ne 1 -or $row.status_updates.Count) { throw 'Not a pristine queue entry' }
            $item=[ordered]@{
                message_id=$row.message_id;dispatch_id=$row.dispatch_id;payload_hash=$row.payload_hash
                state=$row.state;version=Get-LtVersion $row;created_at_utc=[DateTimeOffset]$row.created_at_utc
                parent_message_id=$row.parent_message_id;parent_version=if ($parent) { Get-LtVersion $parent } else { $null }
                reconcile_only=[bool]($isReturn -or $prior)
            }
            $item.review_token=Get-LtVersion ([ordered]@{item=$item;digest=$Evidence.Digest;excluded=$held;effects=$PriorEffects})
            $ready.Add([pscustomobject]$item)
        } catch {
            $protected.Add([pscustomobject]@{ref=(Get-PrMessageDigest $row.message_id).Substring(0,16);reason=$reason})
        }
    }
    $ordered=@($ready | Sort-Object created_at_utc,message_id)
    [pscustomobject]@{
        review_only=$true;approved=$false;room=$Room;candidates=$ordered.Count;next_for_review=$ordered[0]
        evidence=$Evidence.Digest;protected=$protected.ToArray()
    }
}

Export-ModuleMember -Function Assert-PrStudioManifests, Assert-PrStudioMessage, Assert-PrStudioOutcome, Get-PrStudioPlan, New-PrStudioReturn
