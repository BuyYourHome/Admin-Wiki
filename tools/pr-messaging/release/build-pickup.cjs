'use strict'
// Build an inert OFFICEASSIST-only review in memory. The older disabled
// dispatcher and deployed checkout keep their exact files and inventories.
const fs = require('node:fs')
const path = require('node:path')
const {createHash} = require('node:crypto')
const {buildReview,inventory} = require('./build.cjs')
const {payloadPins} = require('./profile.cjs')
const previous = require('./review.json').OFFICEASSIST
const sha = value => createHash('sha256').update(value).digest('hex')
function source(name) {
  const file = path.resolve(__dirname,name)
  if (!fs.lstatSync(file).isFile() || fs.realpathSync.native(file) !== file) throw Error('Unexpected input ' + name)
  return fs.readFileSync(file,'utf8').replaceAll('\r\n','\n')
}
function part(text,start,end) {
  const parts = text.split(start)
  if (parts.length !== 2 || parts[1].split(end).length !== 2) throw Error('Review source boundaries ' + start)
  return start + parts[1].split(end)[0]
}
function patch(files,name,anchor,replacement) {
  const parts = files[name].toString().split(anchor)
  if (parts.length !== 2) throw Error('Review source change in ' + name + ' near ' + anchor.slice(0,60))
  files[name] = Buffer.from(parts.join(replacement))
}
function buildPickupReview() {
  const {files,summary} = buildReview('OFFICEASSIST')
  if (summary.candidate_sha256 !== previous.candidate_sha256 || summary.enabled || summary.approved)
    throw Error('Unexpected dispatcher input')
  const worker = 'low-token/Invoke-LowTokenWorker.ps1'
  const extensions = 'manager-bundle/low-token/Manager.Extensions.ps1'
  const manager = 'manager-bundle/Manage-ProjectRoomMessage.ps1'
  const pickup = source('../RecipientPickup.ps1')
  const controls = source('../ProjectRoomDeferrals.psm1')
  const evidence = source('NotifiedEvidence.ps1')
  const common = [
    part(controls,'function ConvertTo-PrUtc(', 'function Test-PrClosedException('),
    part(controls,'function Test-PrPickupParent(', 'function Get-PrPickupRecords'),
    part(controls,'function Get-PrOwnerWorkKeys(', 'function Get-PrWorkKeys('),
    part(pickup,'function Get-PrPickupRooms', 'function Assert-PrPickupOwner'),
    part(pickup,'function Test-PrPickupAuthority', 'function Get-PrPickupPlan'),
    part(evidence,'function Assert-PrNotifiedJournalPrefix', 'function Get-PrNotifiedContext'),
    source('WorkerPickup.ps1'),
    source('WorkerPickupBaseline.ps1')
  ].join('\n')
  for (const file of ['low-token/Common.ps1','manager-bundle/low-token/Common.ps1'])
    files[file] = Buffer.from(files[file].toString()+'\n'+common+'\n')
  for (const check of ['$check = ', '$reason='])
    patch(files,worker,check+'Get-PrConflictReason $Record $Index',check+'Get-PrPickupConflictReason $Record $Index')

  // A single worker pass and a single snapshot. No per-room timer. The
  // existing worker owns recovery, ordering, budget and one submission.
  patch(files,worker,'    $health.release=$cfg.release',`    if($cfg.expected_machine -cne 'OFFICEASSIST' -or $cfg.PSObject.Properties['local_queue_task_id']){
        throw 'ObservedOfficeRouteRequired'
    }
    $health.release=$cfg.release`)
  patch(files,worker,'        Assert-LtHoldEvidence $cfg $holds $journal $records',
    '        Assert-PrWorkerPickupBaseline $cfg $journal\n        Assert-LtHoldEvidence $cfg $holds $journal $records')
  patch(files,worker,'    $conflicts=New-PrConflictIndex -Records $snapshot',`    $conflicts=if($Mode -ceq 'Live' -and $scoped.Count){
        New-PrWorkerPickupIndex -Records $snapshot -Journal $journal -Holds $holds -ConfigHash $health.config_sha256 -Markers @(Read-PrWorkerPickupMarkers $cfg) -LastResult (Read-PrWorkerPickupLast $cfg)
    }else{New-PrConflictIndex -Records $snapshot}`)
  patch(files,worker,'            else{$reason=Get-PrWorkerReadiness $cfg $r $conflicts $tick $remaining}',`            else{
                $reason=Get-PrWorkerPickupReason $r $conflicts $cfg $client $manifests
                if($reason -ceq 'Eligible'){$reason=Get-PrWorkerReadiness $cfg $r $conflicts $tick $remaining}
            }`)
  patch(files,worker,'        $attemptProof=$null',`        if($r.parent_message_id){
            $entry|Add-Member pickup_parent_version (Get-LtVersion $conflicts.byId[$r.parent_message_id])
        }
        $attemptProof=$null`)

  // Use the initial manager check for fresh local proof under worker.lock
  // and queue.lock. Preserve the second hold check just before publication.
  patch(files,extensions,'function Assert-LtLockedHolds($Target){','function Assert-LtLockedHolds($Target,[switch]$Capture){')
  const nonce = "        Assert-LtJournalBinding $config $journal $Target.message_id $AttemptId $Target.destination.task_id $Target.payload_hash $ExpectedWorkerConfigHash 'planned' $Target.dispatch_id $env:BYH_LT_CLAIM_NONCE"
  patch(files,extensions,nonce,nonce+'\n        if($Capture){return @{config=$config;journal=$journal;holds=$rows}}')
  patch(files,extensions,'    Assert-LtLockedHolds $r\n    $existing', '    $localPickup=Assert-LtLockedHolds $r -Capture\n    $existing')
  patch(files,extensions,"            if($Mode -ceq 'Live' -and $reason -ceq 'Eligible'){$reason=Get-PrConflictReason $r (New-PrConflictIndex -Records $all)}",`            if($Mode -ceq 'Live' -and $reason -ceq 'Eligible'){
                if(!$localPickup -or $localPickup.config.expected_machine -cne 'OFFICEASSIST'){throw 'MissingPickupBinding'}
                $check=New-PrWorkerPickupIndex -Records $all -Journal $localPickup.journal -Holds $localPickup.holds -ConfigHash $ExpectedWorkerConfigHash -PlannedAttemptId $AttemptId -Markers @(Read-PrWorkerPickupMarkers $localPickup.config) -LastResult (Read-PrWorkerPickupLast $localPickup.config)
                $reason=Get-PrWorkerPickupReason $r $check $localPickup.config $client $manifests
            }`)
  // Never allow an ordinary Accept through either manager for a claimed
  // EM / IE notification. Owner review uses the dedicated checkout actions.
  const accept = '        "Accept" {'
  const requireReview = accept+`
            if ($record.destination.machine -ieq 'OFFICEASSIST' -and
                $record.destination.project_room -in 'Email Monitor','Invoice Entry' -and
                $record.source.project_room -in 'Email Monitor','Invoice Entry' -and
                ($record.attempt_count -or $record.attempts.Count)) { throw 'OwnerNotificationReviewRequired' }`
  patch(files,manager,accept,requireReview)

  const owners = {}
  const canonical = 'Manage-ProjectRoomMessage.ps1'
  for (const n of [canonical,'ProjectRoomDeferrals.psm1','low-token/Common.ps1','Message-Integrity.ps1',
    'RecipientPickup.ps1','RecipientEvidence.ps1','release/NotifiedEvidence.ps1',
    'release/NotifiedAcceptance.ps1','release/NotifiedPickup.ps1'])
    owners[n] = Buffer.from(source('../'+n))
  // Include only pure evidence checks in the recipient. No activation or CLI.
  const desktop = source('DesktopBinding.ps1')
  const queued = source('QueuedActivation.ps1')
  owners['release/NotificationChecks.ps1'] = Buffer.from([
    part(source('WorkerPickup.ps1'),'function New-PrWorkerPickupIndex', 'function Get-PrPickupConflictReason'),
    part(desktop,'function Test-PrReadinessIdentity(', 'function Get-PrAttemptReadinessProof('),
    part(desktop+'\n# EndBinding','function Assert-PrCurrentAttempt(', '# EndBinding'),
    part(queued,'function Get-PrActivationTime(', 'function Test-PrActivationWindow('),
    part(queued,'function Assert-PrQueuedEvidence(', 'function Assert-PrQueuedTarget(')
  ].join('\n'))
  patch(owners,canonical,'$ErrorActionPreference = "Stop"', "throw 'UnboundOwnerReview'\n$ErrorActionPreference = \"Stop\"")
  patch(owners,canonical,accept,requireReview)
  patch(owners,canonical,'"ReviewPickup", "AcceptPickup"', '"ReviewPickup", "AcceptPickup", "ReviewNotifiedPickup", "AcceptNotifiedPickup"')
  patch(owners,canonical,"if ($Action -in 'ReviewPickup','AcceptPickup') {",
    "if ($Action -in 'ReviewPickup','AcceptPickup','ReviewNotifiedPickup','AcceptNotifiedPickup') {")
  const action = '    Invoke-PrPickup | ConvertTo-Json -Depth 8 -Compress'
  patch(owners,canonical,action,String.raw`    . "$PSScriptRoot\release\NotifiedEvidence.ps1"
    if ($Action -in 'ReviewNotifiedPickup','AcceptNotifiedPickup') {
        foreach ($scriptName in 'NotificationChecks','NotifiedPickup','NotifiedAcceptance') {
            . "$PSScriptRoot\release\$scriptName.ps1"
        }
        Invoke-PrNotifiedPickup | ConvertTo-Json -Depth 8 -Compress
        return
    }
`+action)
  patch(owners,'RecipientPickup.ps1','Get-PrRecipientEvidence -RetainLock:$write','Get-PrNotifiedEvidence -ForNormalPickup -RetainLock:$write')
  patch(owners,'RecipientPickup.ps1','-Blocked $BlockingMessageId','-Blocked (@($BlockingMessageId)+@($local.UnresolvedMessageIds))')
  patch(owners,'RecipientPickup.ps1','            Confirm-PrPickup $plan $inventory',
    '            Assert-PrNotifiedEvidenceCurrent $local\n            Confirm-PrPickup $plan $inventory')

  return {files,owners,summary:{machine:'OFFICEASSIST',base:summary.candidate,scope:'AutomaticPickupReview',
    worker_inventory:sha(inventory(files)),owner_inventory:sha(inventory(owners)),...payloadPins(files),
    guards:6,enabled:false,approved:false,deployable:false}}
}
if (require.main === module) console.log(JSON.stringify(buildPickupReview().summary))
module.exports = {buildPickupReview}
