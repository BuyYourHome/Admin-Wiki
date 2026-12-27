# Offline owner integration. The manager operates only on this temporary queue.
$ErrorActionPreference='Stop'
$tools=Split-Path -Parent $PSScriptRoot
$manager=Join-Path $tools 'Manage-ProjectRoomMessage.ps1'
. "$tools\low-token\Common.ps1"
. "$tools\RecipientPickup.ps1"
. "$tools\StudioOwner.ps1"
Import-Module "$tools\StudioPickup.psm1" -Force
Import-Module "$tools\ProjectRoomDeferrals.psm1" -Force
Import-Module "$tools\ProjectRoomWorkflow.psm1" -Force
$ast=[Management.Automation.Language.Parser]::ParseFile($manager,[ref]$null,[ref]$null)
foreach ($node in $ast.EndBlock.Statements) {
    if ($node -is [Management.Automation.Language.FunctionDefinitionAst]) { . ([scriptblock]::Create($node.Extent.Text)) }
}
$tmp=(Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
if ($tmp.StartsWith('\\')) {throw 'Local fixture only'}
$QueuePath=Join-Path $tmp ('ws-'+[guid]::NewGuid().ToString('N').Substring(0,10))
$paths=@{QueuePath=$QueuePath;SpoolPath="$QueuePath\spool"}
$machine=$env:COMPUTERNAME
$thread=$env:CODEX_THREAD_ID
$jean='Jean Wright'
$create='Create PR'
$pins=@{'Jean Wright'='019e8e54-f8c3-7233-88dd-e1dffd79c9a6';'Create PR'='019fdc5e-a1da-7e10-b388-a3be3830ac89'}
$proof=[pscustomobject]@{Digest='A'*64;BlockingMessageIds=@('old-smart-house');UnresolvedMessageIds=@('old-smart-house')}
$manifestDir="$tools\..\..\config\pr-messaging-manifests"
function Check($Ok,$Name) {
    if (!$Ok) { throw "Failed $Name" }
    Write-Output "PASS $Name"
}
function Refuse([scriptblock]$Run,$Pattern) {
    $caught=''
    try { $null=& $Run } catch { $caught=$_.Exception.Message }
    Check ($caught -match $Pattern) "refusal $Pattern ($caught)"
}
function RequestArgs($id,$room) {
    $dispatch="dispatch-$id"
    $refs=@(
        [ordered]@{reference_id='origin';value="source-$id";authorizer='Wes'}
        New-PrWorkflowReference -MessageId $id -DispatchId $dispatch -RootCompletionOwner Source -RequireResult
    )
    $body=[ordered]@{title='Set up a room';request='Set up fixture';limits='No live work';room_name=$room
        requested_operation='CreateProjectRoom';completion_mode='route-and-monitor';return_contract='Proof to Jean'}
    @{
        MessageId=$id;DispatchId=$dispatch;MaxAttempts=1;MessageType='request'
        SourceProjectRoom=$jean;SourceTaskId=$pins[$jean];SourceMachine='WESSTUDIO'
        DestinationProjectRoom=$create;DestinationTaskId=$pins[$create];DestinationMachine='WESSTUDIO'
        AuthorizationJson='{"instruction":"fixture","authorized_by":"Wes","scope":"CreateProjectRoom","evidence_reference":"origin","business_action_authorized":false}'
        PayloadJson=($body|ConvertTo-Json -Compress);ReferencesJson=(ConvertTo-Json -InputObject $refs -Depth 12 -Compress)
    }
}
function Review($room,[switch]$Received,[string[]]$effects=@(),[string[]]$excluded=@()) {
    Read-PrPickupView -Studio -Select {
        param($rows)
        Get-PrStudioPlan -Records $rows -Room $room -Evidence $proof -PriorEffects $effects -Blocked $excluded -Received:$Received
    }
}
function Claim($plan,$inventory=$null) {
    $row=$plan.next_for_review
    $ActorProjectRoom=$plan.room
    $ActorTaskId=$pins[$ActorProjectRoom]
    $MessageId=$row.message_id; $DispatchId=$row.dispatch_id
    $ExpectedVersion=$row.version; $ExpectedHash=$row.payload_hash; $ExpectedConfigHash=$plan.evidence
    $ExpectedRecordVersion=$row.parent_version; $ExpectedStudioReview=$row.review_token
    $EvidenceReviewed=$true
    if (!$inventory) { $inventory=Read-PrPickupInventory }
    $fresh=Review $ActorProjectRoom
    Invoke-WithQueueLock { Confirm-PrStudioPickup $inventory $fresh }
}
function Row($id) { Read-Record (Get-RecordPath $QueuePath $id) }
function Change($r,$verb,$data='{}') {
    $args1=@{ActorProjectRoom=$r.destination.project_room;ActorTaskId=$r.destination.task_id;MessageId=$r.message_id
        ExpectedHash=$r.payload_hash;ExpectedVersion=(Get-LtVersion $r);RequireReviewedStart=($verb -ceq 'StartProcessing')}
    & $manager @paths @args1 -Action $verb -ResultJson $data | ConvertFrom-Json
}

[void](New-Item -ItemType Directory -Path $QueuePath)
try {
    $env:COMPUTERNAME='WESSTUDIO'
    $env:CODEX_THREAD_ID=$pins[$create]
    $null=& $manager @paths -Action Initialize
    $j=Read-LtJson "$manifestDir\jean-wright.json"; $c=Read-LtJson "$manifestDir\create-pr.json"
    $j.dispatchable=$false
    Refuse { Assert-PrStudioManifests $j $c } 'unavailable'
    $j.dispatchable=$true; $j.messaging_readiness.status='ready'
    $j.messaging_readiness.validation_message_id='fixture-validation'
    $j.messaging_readiness.lifecycle_completed_at_utc='2026-01-01T12:00:00Z'
    $j.messaging_readiness.notification_count=1
    $j.messaging_readiness.cross_machine_source='WES-VIDEOEDITOR'
    $j.messaging_readiness.manual_intervention=$false
    Assert-PrStudioManifests $j $c
    Check $true 'verified fixture manifests'
    $j.studio_pickup.operation='DeleteRoom'
    Refuse { Assert-PrStudioManifests $j $c } 'unavailable'
    $old=RequestArgs 'old-smart-house' 'Old Room'
    Refuse { & $manager @paths @old -Action Send } 'Noncanonical studio path'
    [void](New-Item -ItemType File -Path "$QueuePath\.studio-fixture")
    $old.AuthorizationJson='{"instruction":"old","authorized_by":"Wes","business_action_authorized":false}'
    $old.PayloadJson='{"title":"Old unrelated setup"}'
    $old.ReferencesJson='[{"reference_id":"origin","value":"older"}]'
    $null=& $manager @paths @old -Action Send
    $null=& $manager @paths -MessageId $old.MessageId -Action StartAttempt -AttemptId 'old-attempt'
    $null=& $manager @paths -MessageId $old.MessageId -Action MarkAttempt -AttemptId 'old-attempt' -AttemptOutcome DeliveryAmbiguous
    $oldVersion=Get-LtVersion (Row $old.MessageId)
    $one=RequestArgs 'fixture-studio-root' 'Fixture Room'
    $bad=$one.Clone()
    $bad.ReferencesJson=$old.ReferencesJson
    Refuse { & $manager @paths @bad -Action Send } 'WorkflowReference'
    $bad=$one.Clone()
    $bad.AuthorizationJson=$bad.AuthorizationJson.Replace('false','true')
    Refuse { & $manager @paths @bad -Action Send } 'authority'
    $root=& $manager @paths @one -Action Send | ConvertFrom-Json
    Check ((Test-LtRecord $root @{machine='WESSTUDIO'} @() 'WESSTUDIO' 'Live' '' @()) -ceq 'StudioOwnerPickup') 'worker leaves the monitored pair to its owners'
    $unlinked=Row $one.MessageId
    $unlinked.references=@()
    $unlinked.payload_hash=Get-LtPayloadHash $unlinked
    Check ((Test-LtRecord $unlinked @{machine='WESSTUDIO'} @() 'WESSTUDIO' 'Live' '' @()) -ceq 'StudioOwnerPickup') 'unlinked setup does not fall back to notification'
    $unlinked.source.project_room='Other'
    Check (!(Test-LtStudioHandoff $unlinked)) 'other sources retain their own route'
    Refuse { Change $root Accept } 'reviewed studio'
    Refuse { & $manager @paths -Action StartAttempt -MessageId $root.message_id } 'reviewed studio'
    Refuse { & $manager @paths -StudioPickup -Action ReviewPickup } 'arguments'
    Refuse { & $manager @paths -Action ReviewPickup -StudioPickup -PriorEffects @() } 'canonical queue'
    $p=Review $create
    Check ($p.candidates -eq 1 -and $p.protected.Count -eq 1 -and $p.next_for_review.message_id -ceq $root.message_id) 'independent setup despite older ambiguity'
    Check ((Review $create -effects 'fixture room').candidates -eq 0) 'existing package'
    Check ((Review $create -excluded $root.dispatch_id).candidates -eq 0) 'explicit exclusions'
    $snapshot=Read-PrPickupInventory
    $stale=RequestArgs 'newer-arrival' 'Different Room'
    $null=& $manager @paths @stale -Action Send
    Refuse { Claim $p $snapshot } 'Inventory changed'
    $savedDigest=$proof.Digest
    $proof.Digest='B'*64
    Refuse { Claim $p } 'changed'
    $proof.Digest=$savedDigest
    $proof.UnresolvedMessageIds+=@($root.message_id)
    Refuse { Claim $p } 'changed'
    $proof.UnresolvedMessageIds=@('old-smart-house')
    $r=Claim $p
    $accepted=Row $one.MessageId
    Check ((Test-LtReceipt $accepted) -and $r.version -ceq (Get-LtVersion $accepted) -and !$accepted.attempt_count) 'one owner receipt, no notification'
    Refuse { Claim $p } 'changed'
    Refuse { Change $accepted Complete } 'requires Processing'
    $env:CODEX_THREAD_ID=$pins[$jean]
    Refuse { Change $accepted StartProcessing } 'owner'
    $env:CODEX_THREAD_ID=$pins[$create]
    $hold=Set-PrWorkDeferral -QueuePath $QueuePath -MessageId $root.message_id -ExpectedHash $root.payload_hash -ProjectRoom $create -Reason Dependency
    Check ((Review $create -Received).candidates -eq 0) 'waiting before processing'
    $null=Set-PrWorkDeferral -QueuePath $QueuePath -MessageId $root.message_id -ExpectedHash $root.payload_hash -ProjectRoom $create -ResolvedToken $hold.resume_token -EvidenceReviewed
    $accepted=Row $root.message_id
    $processing=Change $accepted StartProcessing
    Refuse { Change $accepted StartProcessing } 'owner'
    $deferred=Set-PrWorkDeferral -QueuePath $QueuePath -MessageId $root.message_id -ExpectedHash $root.payload_hash -ProjectRoom $create -Reason Approval
    Check ((Review $create -Received).candidates -eq 0 -and (Review $create).candidates -eq 1) 'deferred setup leaves independent work available'
    $null=Set-PrWorkDeferral -QueuePath $QueuePath -MessageId $root.message_id -ExpectedHash $root.payload_hash -ProjectRoom $create -ResolvedToken $deferred.resume_token -EvidenceReviewed
    $processing=Row $root.message_id
    Check ((Review $create -Received -effects 'Fixture Room').next_for_review.reconcile_only) 'resume without repeating work'
    Refuse { Change $processing Complete } 'Missing setup'
    $result='{"business_action_performed":false,"summary":"Fixture only","room_name":"Fixture Room","owner_task_id":"pending","readiness":"pending","package_reference":"fixture-package","pilot_reference":"fixture-brief","remaining_gate":"Dedicated room pending"}'
    $done=Change $processing Complete $result
    $out=New-PrStudioReturn -ParentRecord $done
    $inconsistent=Row $one.MessageId
    $inconsistent.status_updates=@()
    Refuse { New-PrStudioReturn -ParentRecord $inconsistent } 'terminal setup'
    $before=Get-PrWorkflowStatus -Records @($done)
    Check ($before.workflows[0].status -ceq 'AwaitingResult') 'source still waiting'
    $bad=$out.Clone()
    $bad.PayloadJson=$out.PayloadJson.Replace('Fixture only','substitution')
    Refuse { & $manager @paths @bad -Action Send } 'Unverified'
    $response=& $manager @paths @out -Action Send | ConvertFrom-Json
    $again=& $manager @paths @out -Action Send | ConvertFrom-Json
    Check ($again.message_id -ceq $response.message_id -and $out.DispatchId -cne $one.DispatchId) 'idempotent correlated return'
    $env:CODEX_THREAD_ID=$pins[$jean]
    $next=Review $jean
    Check ($next.candidates -eq 1 -and $next.next_for_review.reconcile_only) 'Jean sees exact setup outcome'
    $null=Claim $next
    $read=Change (Row $response.message_id) StartProcessing
    Refuse { Change $read Complete '{"business_action_performed":true}' } 'no new work'
    $closed=Change $read Complete (@{business_action_performed=$false;verified_parent_hash=$done.payload_hash}|ConvertTo-Json -Compress)
    $summary=Get-PrWorkflowStatus -Records @($done,$closed)
    Check ($summary.workflows[0].status -ceq 'Completed' -and $summary.workflows[0].message_count -eq 2) 'one workflow, two independently verified receipts'
    Check ((Review $jean).candidates -eq 0 -and $oldVersion -ceq (Get-LtVersion (Row $old.MessageId))) 'no repeated return or changed old ambiguity'
    $dup=RequestArgs 'conflict-with-past' 'Fixture Room'
    $null=& $manager @paths @dup -Action Send
    Check ((Review $create).candidates -eq 1 -and (Review $create).next_for_review.message_id -ceq $stale.MessageId) 'historical conflict excludes only duplicate'
} finally {
    $env:COMPUTERNAME=$machine
    $env:CODEX_THREAD_ID=$thread
    $resolved=(Resolve-Path -LiteralPath $QueuePath).Path
    if ((Split-Path -Parent $resolved) -eq $tmp -and (Split-Path -Leaf $resolved) -cmatch '^ws-[0-9a-f]{10}$' -and
        !((Get-Item -LiteralPath $resolved).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
