'use strict'
// Parse inert output over stdin. No release files or operational entry points.
const assert = require('node:assert/strict')
const {spawnSync} = require('node:child_process')
const {buildPickupReview} = require('../release/build-pickup.cjs')
const {buildReview, inventory} = require('../release/build.cjs')
const {files, owners, summary} = buildPickupReview()
const again = buildPickupReview()
assert.deepEqual(again.summary,summary)
assert.deepEqual(inventory(files),inventory(again.files))
assert.deepEqual(inventory(owners),inventory(again.owners))
assert.equal(summary.machine,'OFFICEASSIST')
assert.equal(summary.base,'0.4.17-review')
for (const field of ['enabled','approved','deployable']) assert.equal(summary[field],false)
const worker = 'low-token/Invoke-LowTokenWorker.ps1'
const adapter = 'low-token/Invoke-CodexQueueAdapter.ps1'
const relay = 'low-token/Invoke-ManagerCommand.ps1'
const manager = 'manager-bundle/Manage-ProjectRoomMessage.ps1'
const local = 'Manage-ProjectRoomMessage.ps1'
const extension = 'manager-bundle/low-token/Manager.Extensions.ps1'
const guarded = [worker,adapter,relay,manager]
const original = buildReview('OFFICEASSIST').files
assert.deepEqual(Object.keys(files),Object.keys(original))
for (const name of Object.keys(files)) {
  if (![worker,manager,extension,'low-token/Common.ps1','manager-bundle/low-token/Common.ps1'].includes(name))
    assert.deepEqual(files[name],original[name])
}
assert.match(files['low-token/Invoke-LowTokenWorkerHidden.vbs'].toString(),/^Option Explicit\nWScript\.Quit 87\n/)
assert.equal(guarded.length+2,summary.guards)
assert.deepEqual(files['low-token/Common.ps1'],files['manager-bundle/low-token/Common.ps1'])
function ordered(buffer,...anchors) {
  const source = buffer.toString()
  let cursor = 0
  for (const part of anchors) {
    const offset = source.indexOf(part,cursor)
    assert.ok(offset >= 0,'Missing or out of order '+part)
    cursor = offset + part.length
  }
}
ordered(files[worker],'ObservedOfficeRouteRequired','Assert-PrWorkerPickupBaseline $cfg $journal',
  'Assert-LtHoldEvidence $cfg','New-PrWorkerPickupIndex -Records $snapshot','Get-LtOrderedCandidates $scoped',
  'Test-LtRecord $r','Test-LtHeld $holds','Get-PrWorkerPickupReason $r','Get-PrWorkerReadiness $cfg',
  'pickup_parent_version','$journal.entries+=@($entry);Save-Journal',"$claim=Invoke-Manager 'ConditionalClaim'")
assert.equal(files[worker].toString().split('Get-PrPickupConflictReason $Record $Index').length,3)
ordered(files[extension],'Assert-LtLockedHolds $r -Capture','Test-LtRecord $r',
  'New-PrWorkerPickupIndex -Records $all','-PlannedAttemptId $AttemptId','Get-PrWorkerPickupReason $r',
  "Add-Event $r 'DeliveryAttemptStarted'",'Assert-LtLockedHolds $r','Write-JsonAtomic $path $r')
ordered(owners[local],'"ReviewNotifiedPickup", "AcceptNotifiedPickup"', "throw 'UnboundOwnerReview'",
  'NotifiedEvidence.ps1',"'NotificationChecks','NotifiedPickup','NotifiedAcceptance'",'Invoke-PrNotifiedPickup |','return','Invoke-PrPickup |')
for (const entry of [files[manager],owners[local]]) ordered(entry,'"Accept" {','OwnerNotificationReviewRequired','Assert-DestinationActor -Record $record','$attempts[$index].outcome = "Delivered"')
ordered(owners['RecipientPickup.ps1'],'Get-PrNotifiedEvidence -ForNormalPickup','@($local.UnresolvedMessageIds)',
  'Invoke-WithQueueLock','Assert-PrNotifiedEvidenceCurrent $local','Confirm-PrPickup $plan $inventory')
ordered(owners['release/NotifiedAcceptance.ps1'],'Assert-PrNotifiedEvidenceCurrent $Local',
  'Get-PrReviewedNotification $rows','Assert-PrPickupInventory $current','Assert-PrCurrentAttempt','Write-Acceptance $record','Write-JsonAtomic $path $record',
  '$saved = Read-Record $path','Receipt readback mismatch')
assert.doesNotMatch(owners['release/NotificationChecks.ps1'].toString(),/Open-LtVerifiedCli|LaunchUriAsync|Invoke-PrQueuedActivation/)
const items=[]
for (const [scope,group] of Object.entries({files,owners})) {
  for (const [name,b] of Object.entries(group)) {
    if (!/\.ps(m)?1$/.test(name)) continue
    const guard = guarded.includes(name) ? 'UnboundDispatcherReview' : name===local ? 'UnboundOwnerReview' : null
    items.push({name,scope,guard,source:b.toString('base64')})
  }
}
const parse = [
  "$ErrorActionPreference='Stop'",
  "$items=[Console]::In.ReadToEnd()|ConvertFrom-Json",
  "$defs=@{files=@{};owners=@{}}",
  "$calls=@{files=@{};owners=@{}}",
  "foreach($item in $items){",
  "  $errors=$null",
  "  $s=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($item.source)).TrimStart([char]0xFEFF)",
  "  $ast=[Management.Automation.Language.Parser]::ParseInput($s,[ref]$null,[ref]$errors)",
  "  if($errors.Count){throw ($item.name+' '+$errors[0].Message)}",
  "  if($item.guard -and $ast.EndBlock.Statements[0].Extent.Text -cne (\"throw '\"+$item.guard+\"'\")){throw $item.name}",
  "  foreach($fn in $ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst]},$true)){",
  "    $defs[$item.scope][$fn.Name]=$true",
  "    if($fn.Name -notmatch '^[a-z]+-Pr' -or ($item.scope -eq 'owners' -and $item.name -notmatch '^release/')){continue}",
  "    foreach($cmd in $fn.Body.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst]},$true)){",
  "      $name=$cmd.GetCommandName()",
  "      if($name -match '^[a-z]+-(Pr|Lt)'){$calls[$item.scope][$name]=$true}",
  "    }",
  "  }",
  "}",
  "foreach($scope in $calls.Keys){foreach($name in $calls[$scope].Keys){if(!$defs[$scope][$name]){throw ('Unresolved '+$scope+' '+$name)}}}",
  "Write-Output ('PASS '+$items.Count+' scripts, helper dependencies and six launch guards')"
].join('\n')
for (const host of process.platform==='win32' ? ['powershell.exe','pwsh.exe'] : ['pwsh']) {
  const p=spawnSync(host,['-NoProfile','-NonInteractive','-Command',parse],{input:JSON.stringify(items),encoding:'utf8',windowsHide:true})
  if(p.error || p.status !== 0) throw Error(String(p.error||p.stderr))
  assert.match(p.stdout,/^PASS 24 scripts/)
  console.log(host,p.stdout.trim())
}
console.log('PASS guarded worker and recipient integration')
