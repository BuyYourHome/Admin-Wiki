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
// The reviewed predecessor stays byte-identical. Only the pickup candidate
// consumes the new OA evidence and the canonical manager's retirement rules.
function checkRetirementCoverage(canonical,bundled) {
  // The worker inherits the start of its closure validator from the frozen
  // baseline. Do not silently omit new canonical checks before the first
  // imported retirement, or accept helpers that exist only in the owner.
  const closure = 'function Test-PrAdministrativeClosure($Record) {'
  const first = "    if($c.disposition -ceq 'DocScanWakeRetired'){"
  if (part(canonical,closure,first) !== part(bundled,closure,first))
    throw Error('Unbundled retirement check before DocScanWakeRetired')
  const definitions = new Set([...bundled.matchAll(/^function\s+([A-Za-z]+-Pr\w+)/gm)].map(m=>m[1]))
  const guards = part(canonical,'function Get-PrRetiredNoticeId',
    "    if($c.disposition -ceq 'SupersededSyntheticRetired'){")
  for (const [name] of guards.matchAll(/\b[A-Za-z]+-Pr\w+\b/g)) {
    if (!definitions.has(name)) throw Error('Unbundled retirement helper '+name)
  }
}

function applyPickupRetirement(files,manager) {
  const evidence = source('../RecipientEvidence.ps1')
  const integrity = source('../Message-Integrity.ps1')
  const canonical = source('../Manage-ProjectRoomMessage.ps1')
  const hold = evidence.match(/'low-token\/holds\.json' = '([A-F0-9]{64})'/)?.[1]
  const journal = evidence.match(/\$journalPin = '([A-F0-9]{64})'/)?.[1]
  const config = evidence.match(/'low-token\/config\.json' = '([A-F0-9]{64})'/)?.[1]
  if (hold !== 'A597491A5F871B70418B7CC04925310894D0B6587025DF3A4355E2786A5BB5E6' ||
      !journal || !config || !source('WorkerPickupBaseline.ps1').includes("'"+journal+"'") ||
      !source('NotifiedEvidence.ps1').includes("Journal='"+journal+"'") ||
      !source('NotifiedEvidence.ps1').includes("Config='"+config+"'")) throw Error('Pickup evidence pins disagree')
  const closure = 'function Test-PrAdministrativeClosure($Record) {'
  const helpers = part(integrity,'function Get-PrRetiredNoticeId',closure)
  const retired = part(integrity,"    if($c.disposition -ceq 'DocScanWakeRetired'){",
    "    if($c.disposition -ceq 'SupersededSyntheticRetired'){")
  if (!retired.includes("if($c.disposition -ceq 'CapitalOneNoticeRetired'){") ||
      !helpers.includes('function Get-PrRetiredRepairId')) throw Error('Missing retirement guard')
  const legacy = "    if($c.disposition -ceq 'ObsoleteRollbackRetired'){"
  for (const file of ['Message-Integrity.ps1','manager-bundle/Message-Integrity.ps1']) {
    patch(files,file,closure,helpers+closure)
    patch(files,file,legacy,retired+legacy)
    checkRetirementCoverage(integrity,files[file].toString())
  }
  const first = "    if (!$Record) { return 'MissingTarget' }"
  const noReplay = part(source('../low-token/Common.ps1'),first,'    if ($MessageId -and $Record.message_id')
  for (const file of ['low-token/Common.ps1','manager-bundle/low-token/Common.ps1']) {
    const reservation = part(files[file].toString(),'function Get-LtReservations {',
      'function Test-LtHeld(')
    if (!reservation.includes("attempt_id='lt-785d0632b11d428481c2ba172bf04e4c'") ||
        !reservation.includes("attempt_id='lt-c6c8cb86d9e64488a05fbb9504ffa46a'") ||
        reservation.split('[pscustomobject]').length !== 3) throw Error('Unexpected predecessor reservations')
    patch(files,file,reservation,'function Get-LtReservations { }\n')
    patch(files,file,'62d75169b867bfd6d5c61b9e8f209fde972d7b5a6c47ea692f75d2e9cbaf3fea',hold.toLowerCase())
    patch(files,file,first+'\n',noReplay)
    const held = 'function Test-LtHeld($Holds,$Id,$Attempt,$Task,$Room){'
    patch(files,file,held,held+'\n    if(Test-PrRetiredNotice $Id $null $Attempt){return $true}')
  }
  // Send and sync occur before the manager's ordinary record switch.
  // Preserve the read-only Get path, including access to retired evidence.
  for (const [start,end] of [
    ['$ErrorActionPreference = "Stop"', 'function Get-UtcTimestamp'],
    ['function Write-CentralMessage {', '    Invoke-WithQueueLock {'],
    ['if ($Action -eq "Send") {','    $record = New-MessageRecord'],
    ['        $spooled = Read-Record -Path $_.FullName','        $central = Write-CentralMessage -Record $spooled']
  ]) {
    const before = part(files[manager].toString(),start,end)
    // The frozen worker does not create workflow messages or sync owner spools.
    const ownerEnd = start.includes('$spooled =') ? '        # Isolate only known reference failures' : end
    patch(files,manager,before,part(canonical,start,ownerEnd))
  }
  const get = '    if ($Action -eq "Get") { $record | ConvertTo-Json -Depth 30; return }'
  patch(files,manager,get+'\n',part(canonical,get,"    if($record.administrative_closure.disposition -ceq 'SupersededSyntheticRetired' -and"))
  return {config, journal, hold}
}
function buildPickupReview() {
  const {files,summary} = buildReview('OFFICEASSIST')
  if (summary.candidate_sha256 !== previous.candidate_sha256 || summary.enabled || summary.approved)
    throw Error('Unexpected dispatcher input')
  const worker = 'low-token/Invoke-LowTokenWorker.ps1'
  const extensions = 'manager-bundle/low-token/Manager.Extensions.ps1'
  const manager = 'manager-bundle/Manage-ProjectRoomMessage.ps1'
  const baseline = applyPickupRetirement(files,manager)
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
    'ProjectRoomWorkflow.psm1','ProgressEvidence.ps1','Measure-ProjectRoomProgress.ps1',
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
  // This inert two-room notification build does not carry the scan owner module.
  patch(owners,canonical,'    if ($DocScanPickup) {',"    if ($DocScanPickup) { throw 'ScanPickupOutsideNotificationReview'")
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
  patch(owners,'RecipientPickup.ps1','$excluded = @($BlockingMessageId)','$excluded = @($BlockingMessageId) + @($local.UnresolvedMessageIds)')
  patch(owners,'RecipientPickup.ps1','            Confirm-PrPickup $plan $inventory',
    '            Assert-PrNotifiedEvidenceCurrent $local\n            Confirm-PrPickup $plan $inventory')

  return {files,owners,summary:{machine:'OFFICEASSIST',base:summary.candidate,scope:'AutomaticPickupReview',
    worker_inventory:sha(inventory(files)),owner_inventory:sha(inventory(owners)),...payloadPins(files),
    baseline,guards:6,enabled:false,approved:false,deployable:false}}
}
if (require.main === module) console.log(JSON.stringify(buildPickupReview().summary))
module.exports = {buildPickupReview,checkRetirementCoverage}
