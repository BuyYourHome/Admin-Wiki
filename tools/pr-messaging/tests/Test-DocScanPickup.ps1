# In-memory fixtures only. No manager invocation, queue, schedule or file operations.
$ErrorActionPreference = 'Stop'
$tools = Split-Path -Parent $PSScriptRoot
. "$tools\low-token\Common.ps1"
. "$tools\RecipientPickup.ps1"
Import-Module "$tools\ProjectRoomDeferrals.psm1" -Scope Local
Import-Module "$tools\release\DocScanPickup.psm1" -Scope Local -Force

$em = 'Email Monitor'
$ds = 'Doc Scan'
$ie = 'Invoice Entry'
$pins = @{
    'Email Monitor' = '01a03956-fe55-7f62-9c0a-17c18f763320'
    'Doc Scan' = '01a07d59-9052-7623-a03c-f2b80b9116e0'
    'Invoice Entry' = '01a03956-fa4f-77c1-9ab7-f709e5f1174e'
}
$proof = [pscustomobject]@{Digest='A'*64; Holds=@(); BlockingMessageIds=@()}
function Assert-Case($Ok,$Label) {
    if (!$Ok) { throw "Doc Scan pickup failed $Label" }
    "PASS $Label"
}
function New-Endpoint($Room) {
    [pscustomobject]@{project_room=$Room; task_id=$pins[$Room]; machine='OFFICEASSIST'}
}
function New-Locator($Key) {
    [pscustomobject]@{
        site_url='https://lifeisanadventure.sharepoint.com/sites/SellYourHome'
        item_id=$Key; content_hash=Get-LtSha256 $Key
    }
}
function New-Message($Id,$From,$To,$Body,$Parent=$null) {
    $actor = New-Endpoint $From
    $refs = @([pscustomobject]@{reference_id='origin'; sender='fixture'; task_turn_id="turn-$Id"})
    $at = '2026-01-01T00:00:00.0000000Z'
    if ($Parent) {
        $at = '2026-01-01T00:00:10.0000000Z'
        $refs += [pscustomobject]@{reference_id='parent'; message_id=$Parent.message_id; payload_hash=$Parent.payload_hash}
    }
    $row = [pscustomobject]@{
        schema_version=1; authoritative=$true; message_id=$Id; dispatch_id="dispatch-$Id"
        message_type=if ($Parent) {'result'} else {'request'}
        parent_message_id=$Parent.message_id; source=$actor; destination=New-Endpoint $To
        authorization=[pscustomobject]@{
            authorized_by='fixture'; instruction='Review fixture'; scope='intake'
            evidence_reference='origin'; business_action_authorized=$false
        }
        references=$refs; payload=[pscustomobject]$Body; payload_hash=''
        created_at_utc=$at; updated_at_utc=$at; state='Queued'; attempts=@(); max_attempts=3
        attempt_count=0; receipt=$null; result=$null; status_updates=@()
        events=@([pscustomobject]@{event='Created'; at_utc=$at; actor=$actor; detail='Fixture'})
    }
    $row.payload_hash = Get-LtPayloadHash $row
    $row
}
function New-Scan($Id) {
    New-Message $Id $em $ds @{
        requested_operation='SplitCombinedScan'; summary='Review combined scan'
        completion_mode='route-and-monitor'; scan_reference=New-Locator "scan-$Id"
    }
}
function New-Packet($Id) {
    New-Message $Id $ds $ie @{
        requested_operation='ReviewPacket'; summary='Review scan packet'; source_workflow=$ds
        completion_mode='route-and-monitor'; packet_id="packet-$Id"; packet_version=1
        record_count=1; confidence_status='Ready'
        packet_reference=New-Locator "packet-$Id"; saved_document_reference=New-Locator "saved-$Id"
    }
}
function Complete-Fixture($Row) {
    $to = $Row.destination
    $Row.receipt = [pscustomobject]@{
        message_id=$Row.message_id; dispatch_id=$Row.dispatch_id; payload_hash=$Row.payload_hash
        project_room=$to.project_room; task_id=$to.task_id; machine=$to.machine
        accepted_at_utc='2026-01-01T00:00:01.0000000Z'; detail='Fixture'
    }
    $Row.state = 'Completed'
    $Row.updated_at_utc = '2026-01-01T00:00:03.0000000Z'
    $Row.result = [pscustomobject]@{
        state=$Row.state; machine=$to.machine; completed_at_utc=$Row.updated_at_utc
        detail='Fixture'; data=[pscustomobject]@{business_action_performed=$false}
    }
    $Row.events += @(
        [pscustomobject]@{event='Accepted'; actor=$to; at_utc=$Row.receipt.accepted_at_utc; detail='Fixture'}
        [pscustomobject]@{event='ProcessingStarted'; actor=$to; at_utc='2026-01-01T00:00:02.0000000Z'; detail='Fixture'}
        [pscustomobject]@{event='FinalResult'; actor=$to; at_utc=$Row.updated_at_utc; detail='Completed: Fixture'}
    )
    $Row
}
function New-Return($Id,$Parent) {
    New-Message $Id $Parent.destination.project_room $Parent.source.project_room @{
        parent_message_id=$Parent.message_id; parent_payload_hash=$Parent.payload_hash
        parent_dispatch_id=$Parent.dispatch_id; final_state=$Parent.result.state
        summary='Review completed'; business_action_performed=$false
    } $Parent
}
function Read-Plan($Room,[object[]]$Rows,[string[]]$Blocked=@(),[object[]]$Effects=@()) {
    $before = Get-LtVersion $Rows
    $plan = Get-PrDocScanPlan -Records $Rows -Room $Room -Evidence $proof -Blocked $Blocked -PriorEffects $Effects
    if ((Get-LtVersion $Rows) -cne $before -or $plan.review_only -isnot [bool] -or !$plan.review_only -or
        $plan.approved -isnot [bool] -or $plan.approved) {
        throw 'Expected read-only review with unchanged inputs'
    }
    $plan
}

$scan = New-Scan 'split-01'
$packet = New-Packet 'invoice-01'
$packet.payload.completion_mode = 'route-and-return'
$packet.payload_hash = Get-LtPayloadHash $packet
$rows = @($scan,$packet)
Assert-Case ((Read-Plan $ds $rows).next_for_review.message_id -ceq $scan.message_id) 'Email Monitor requests a split'
Assert-Case ((Read-Plan $ie $rows).next_for_review.message_id -ceq $packet.message_id) 'Invoice Entry receives a packet'

$tampered = New-Scan 'tampered'
$tampered.payload.summary = 'Changed after hashing'
$plan = Read-Plan $ds @($tampered,$scan)
Assert-Case ($plan.candidates -eq 1 -and $plan.next_for_review.message_id -ceq $scan.message_id -and
    $plan.protected.Count -eq 1 -and $plan.protected[0].reason) 'bad item cannot stop an independent scan'
Assert-Case (!(Read-Plan $ds @($scan) @($scan.dispatch_id)).candidates) 'dispatch exclusion'
$former = New-Scan 'former'
$former.destination.task_id = '01a029bf-8534-7b73-a330-55015eb2a722'
$former.payload_hash = Get-LtPayloadHash $former
Assert-Case (!(Read-Plan $ds @($former)).candidates) 'former thread'
$wrong = New-Message 'wrong-route' $ie $ds $scan.payload
Assert-Case (!(Read-Plan $ds @($wrong)).candidates) 'split request from a different owner'
$retired = New-Scan 'alias'
$retired.dispatch_id = Get-PrRetiredRepairId
Assert-Case (!(Read-Plan $ds @($retired)).candidates) 'retired notification under a new message ID'

$old = New-Packet 'historic'
$old.destination.task_id = '01a05967-9a05-7081-a62e-616b2d8e61fd'
$old.payload.packet_id = $packet.payload.packet_id
$old.payload_hash = Get-LtPayloadHash $old
$old = Complete-Fixture $old
Assert-Case (!(Read-Plan $ie @($old,$packet)).candidates) 'packet ID already handled on a former thread'
$copy = New-Scan 'copy'
$copy.payload.scan_reference.content_hash = $scan.payload.scan_reference.content_hash
$copy.payload_hash = Get-LtPayloadHash $copy
Assert-Case (!(Read-Plan $ds @($copy,$scan)).candidates) 'same scan bytes under different item IDs'
$effect = [pscustomobject]@{room=$ds;scan_reference=$scan.payload.scan_reference}
$other = New-Scan 'independent'
$plan = Read-Plan $ds @($scan,$other) -Effects @($effect)
Assert-Case ($plan.candidates -eq 1 -and $plan.next_for_review.message_id -ceq 'independent' -and
    $plan.protected[0].reason -ceq 'DuplicateRisk') 'prior filing protects only the related source'
$effect = [pscustomobject]@{room=$ie;packet_id=$packet.payload.packet_id.ToUpperInvariant()}
Assert-Case (!(Read-Plan $ie @($packet) -Effects @($effect)).candidates) 'prior packet handoff'
$changed = New-Packet 'adjusted'
$changed.payload.packet_version=2
$changed.payload_hash=Get-LtPayloadHash $changed
Assert-Case (!(Read-Plan $ie @($changed)).candidates) 'correction is not a new obligation'
$bad = New-Packet 'no-locator'
$bad.payload.packet_reference=[pscustomobject]@{site_url='https://lifeisanadventure.sharepoint.com/sites/SellYourHome';drive_relative_path='C:\scratch\copy.json'}
$bad.payload_hash=Get-LtPayloadHash $bad
Assert-Case (!(Read-Plan $ie @($bad)).candidates) 'local path cannot identify a retained packet'
$bad.payload.packet_reference.drive_relative_path='Office Admin/Packets/review.json'
$bad.payload.confidence_status='Needs Review'
$bad.payload_hash=Get-LtPayloadHash $bad
Assert-Case ((Read-Plan $ie @($bad)).protected[0].reason -ceq 'PacketReview') 'uncertain packet stays in review'
$bad.payload.confidence_status='Ready'
$bad.payload_hash=Get-LtPayloadHash $bad
Assert-Case ((Read-Plan $ie @($bad)).candidates -eq 1) 'portable site and drive path'

# A monitored scan that needs a packet reviewed must not wait for its own completion.
$root = Complete-Fixture (New-Scan 'combined')
$root.state='Processing'
$root.events=$root.events[0..2]
$root.updated_at_utc=$root.events[2].at_utc
$root.result=$null
$child = New-Packet 'split-packet'
$child.parent_message_id=$root.message_id
$child.payload | Add-Member parent_dispatch_id $root.dispatch_id
$child.payload | Add-Member parent_payload_hash $root.payload_hash
$child.created_at_utc=$child.events[0].at_utc=$child.updated_at_utc=$root.updated_at_utc
$child.payload_hash=Get-LtPayloadHash $child
$plan=Read-Plan $ie @($root,$child)
Assert-Case ($plan.candidates -eq 1 -and $plan.next_for_review.parent_version -ceq (Get-LtVersion $root)) 'active scan permits exact IE child'
$proof.BlockingMessageIds=@($root.dispatch_id)
Assert-Case (!(Read-Plan $ie @($root,$child)).candidates) 'local evidence excludes a dependent child'
$proof.BlockingMessageIds=@()
$child.payload.parent_payload_hash='a'*64
$child.payload_hash=Get-LtPayloadHash $child
Assert-Case (!(Read-Plan $ie @($root,$child)).candidates) 'wrong original scan hash'
$child.payload.parent_payload_hash=$root.payload_hash
$child.payload_hash=Get-LtPayloadHash $child
$child=Complete-Fixture $child
$child.receipt.accepted_at_utc=$child.events[1].at_utc=$child.created_at_utc
$returned=New-Return 'split-result' $child
Assert-Case ((Read-Plan $ds @($root,$child,$returned)).candidates -eq 1) 'packet result returns to the waiting scan owner'
Assert-Case (!(Read-Plan $ds @($child,$returned)).candidates) 'missing original scan blocks the dependent result'
$detail='PR-DEFER/1 Approval - ' + ('a'*32)
$root.status_updates=@([pscustomobject]@{detail=$detail;machine='OFFICEASSIST'})
$root.events+= [pscustomobject]@{actor=$root.destination;detail=$detail;event='StatusUpdated'}
Assert-Case (!(Read-Plan $ds @($root,$child,$returned)).candidates) 'unresolved scan decision protects related work'

foreach ($parent in (New-Scan 'parent-split'),(New-Packet 'parent-packet')) {
    $parent = Complete-Fixture $parent
    $owner = $parent.source.project_room
    $reply = New-Return 'callback' $parent
    $plan = Read-Plan $owner @($parent,$reply)
    Assert-Case ($plan.candidates -eq 1 -and $plan.next_for_review.message_id -ceq $reply.message_id) "bound result for $owner"
    Assert-Case (!(Read-Plan $owner @($reply)).candidates) "missing parent for $owner"
    $second = New-Return 'other-callback' $parent
    Assert-Case (!(Read-Plan $owner @($parent,$reply,$second)).candidates) "competing returns for $owner"
    $reply.payload.final_state = 'Blocked'
    $reply.payload_hash = Get-LtPayloadHash $reply
    Assert-Case (!(Read-Plan $owner @($parent,$reply)).candidates) "mismatched disposition for $owner"
    $parent.receipt.dispatch_id = 'another-dispatch'
    Assert-Case (!(Read-Plan $owner @($parent,$second)).candidates) "unbound receipt for $owner"
}

$ordinary = New-Message 'ordinary' $em $ie @{summary='Existing owner review'; outlook_message_id='fixture-mail'}
$mixed = @($ordinary,$scan,$packet)
$current = Get-PrPickupPlan -Records $mixed -Room $ie -Evidence $proof
Assert-Case ((Get-PrPickupRooms).Count -eq 2 -and $current.candidates -eq 1 -and
    $current.next_for_review.message_id -ceq $ordinary.message_id -and
    (Read-Plan $ie $mixed).next_for_review.message_id -ceq $packet.message_id) 'existing pickup remains separate'
