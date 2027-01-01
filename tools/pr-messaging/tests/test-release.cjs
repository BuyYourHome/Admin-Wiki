'use strict'
// No writing, staging, or invoking the produced payload. Parse source over stdin.
const assert = require('node:assert/strict')
const {spawnSync} = require('node:child_process')
const {buildReview, inventory} = require('../release/build.cjs')
const {loadBaseline} = require('../release/baseline.cjs')
const review = require('../release/review.json')
const {reviewConfiguration, payloadPins, localQueuePreview} = require('../release/profile.cjs')
const {planOfficeTask} = require('../release/inspect-dispatcher.cjs')
const {files, summary} = buildReview()
const wve = buildReview('WES-VIDEOEDITOR')
assert.equal(summary.machine, 'OFFICEASSIST')
assert.equal(summary.candidate_sha256,review.OFFICEASSIST.candidate_sha256)
assert.equal(wve.summary.candidate_sha256,review['WES-VIDEOEDITOR'].candidate_sha256)
assert.equal(wve.summary.manager_bundle_sha256,review['WES-VIDEOEDITOR'].candidate_manager_bundle_sha256)
assert.equal(wve.summary.package_sha256,summary.package_sha256)
assert.equal(wve.summary.manager_bundle_sha256,summary.manager_bundle_sha256)
assert.equal(wve.summary.files,16)
assert.equal(wve.summary.approved,false)
assert.equal(wve.summary.enabled,false)
assert.notEqual(wve.summary.manifest_set_sha256,summary.manifest_set_sha256)
assert.deepEqual(Object.keys(wve.files).filter(n=>n.startsWith('manifests/')),
  ['manifests/'+wve.summary.manifest_set_sha256+'/quickbooks.json'])
for (const name of Object.keys(files).filter(n=>!n.startsWith('manifests/')))
  assert.deepEqual(files[name],wve.files[name])
assert.throws(()=>buildReview('WESSTUDIO'),/Unreviewed machine/)
assert.throws(()=>reviewConfiguration('OFFICEASSIST',Buffer.from('{}')),/Unverified predecessor/)
assert.throws(()=>planOfficeTask('<Task/>',summary.candidate),/Unexpected OfficeAssist/)
assert.throws(()=>payloadPins({...files,extra:Buffer.from('extra')}),/Unexpected manifest/)
assert.equal(summary.approved, false)
assert.equal(summary.enabled, false)
assert.equal(summary.desktop_binding, 'LocalDesktopProxyReview')
assert.equal(summary.local_queue, 'OptInFirstAttemptOnly')
for (const build of [{files,summary},wve]) {
  const machine = build.summary.machine
  const destinations = Object.keys(build.files).filter(n=>n.startsWith('manifests/')).map(n=>{
    const manifest = JSON.parse(build.files[n].toString().replace(/^\uFEFF/, ''))
    return {machine:manifest.execution_machine, project_room:manifest.project_room, task_id:manifest.task_id}
  })
  const candidate = {expected_machine:machine,destinations}
  const preview = localQueuePreview(machine,candidate)
  assert.equal(preview.room,machine === 'OFFICEASSIST' ? 'Email Monitor' : 'Quickbooks')
  assert.equal(preview.approved,false)
  assert.equal(preview.selected,false)
  assert.equal(Object.hasOwn(candidate,'local_queue_task_id'),false)
  assert.throws(()=>localQueuePreview(machine,{...candidate,local_queue_task_id:'other'}))
  assert.throws(()=>localQueuePreview(machine,{...candidate,destinations:[]}))
}
assert.equal(summary.candidate, '0.4.17-review')
assert.equal(summary.baseline_sha256,'94cbf5d1aabf53b22989873326937d2646c4ff7713d087534c650a910b00a082')
assert.equal(inventory(files),inventory(buildReview().files))
const baseline = loadBaseline()
assert.deepEqual(Object.keys(files).sort(),Object.keys(baseline).sort())
assert.equal(Object.keys(files).length,18)
const worker = 'low-token/Invoke-LowTokenWorker.ps1'
const adapter = 'low-token/Invoke-CodexQueueAdapter.ps1'
const relay = 'low-token/Invoke-ManagerCommand.ps1'
const manager = 'manager-bundle/Manage-ProjectRoomMessage.ps1'
const wrapper = 'low-token/Invoke-LowTokenWorkerHidden.vbs'
const extension = 'manager-bundle/low-token/Manager.Extensions.ps1'
const guarded = [worker,adapter,relay,manager]
for (const name of Object.keys(files)) {
  if (![...guarded,wrapper,extension,'low-token/Common.ps1','manager-bundle/low-token/Common.ps1'].includes(name))
    assert.deepEqual(files[name],baseline[name])
}
assert.equal(files['low-token/Common.ps1'].toString(), files['manager-bundle/low-token/Common.ps1'].toString())
assert.match(files[wrapper].toString(),/^Option Explicit\nWScript\.Quit 87\n/)
function ordered(name, ...anchors) {
  const source = files[name].toString()
  let end = 0
  for (const needle of anchors) {
    const pos = source.indexOf(needle, end)
    assert.ok(pos >= 0, name+' missing or out of order '+needle)
    end=pos+needle.length
  }
}
ordered(worker,'Assert-LtHoldEvidence', 'UnjournaledAttempt', '$unknownTasks[$r.destination.task_id]=$true',
  '$conflicts=New-PrConflictIndex', '$reason=Test-LtRecord', 'DestinationNotPinned','DestinationOutstanding',
  'PersistentDestinationHold','ValidationBindingRequired','Get-PrWorkerReadiness $cfg', '$health.claims -ge 1', 'Test-LtTickBudget Plan',
  '$entry=New-JournalEntry', '$attemptProof=Get-PrAttemptReadinessProof', '$journal.entries+=@($entry);Save-Journal',
  "Invoke-Manager 'ConditionalClaim'", 'Test-LtTickBudget Adapter', 'Invoke-LtProcess $cfg.powershell_path $argv 60')
assert.ok(!files[worker].toString().includes("New-JournalEntry $r $a.attempt_id 'submission_started'"))
ordered(extension,'$all=@(Get-ChildItem', '$freshIntegrity=@{}', '$reason=Test-LtRecord', 'New-PrConflictIndex -Records $all', 'if ($reason -cne', "outcome='Pending'")
ordered(adapter,'$adapterClock=', 'LiveAdapterClaimMismatch','Test-Path -LiteralPath $marker',
  '$desktopLink=Get-PrBoundDesktop $cfg $r.destination $proof','Assert-LtAdapterHolds','Assert-LtCurrentCli',
  'Assert-PrCurrentAttempt $cfg $r $latest $AttemptId','Get-PrDispatchReadiness ', '-BeforeSubmission',
  'Assert-PrDesktopConnection $desktopLink.binding',"$argv+=@('--remote','unix://')",
  'FinalVerificationFailed','New-LtCanarySubmissionMarker $marker','Invoke-ReviewedQueueSubmission')
ordered(manager,'Status updates require','Deferral snapshot or owner changed','$updates +=','StatusUpdated')
ordered(worker, '$snapshot=@(Invoke-Manager', '$records=@($snapshot | Where-Object',
  'if(Test-PrPrivateHistory $r){continue}', 'New-PrConflictIndex -Records $snapshot',
  'Get-PrWorkerReadiness $cfg', "'-ExpectedProof',$attemptProof")
ordered(adapter, '[string]$ExpectedProof,','function Get-PrDesktopMetadata',
  'Assert-LtAdapterHolds $cfg $package $MessageId $AttemptId $ThreadId $PayloadHash $ExpectedWorkerConfigHash',
  '-BeforeSubmission -ExpectedProof $ExpectedProof -AttemptId $AttemptId -ConfigHash $digest',
  'New-LtCanarySubmissionMarker $marker')
ordered(manager,'function Select-PrLocalSnapshot', '$items = @(Select-PrLocalSnapshot', 'ConvertTo-Json -InputObject @($items')
ordered(worker,'function Invoke-PrQueuedActivation(', 'Assert-PrQueuedTarget', 'Assert-PrActivationBindings',
  "Invoke-Manager 'Get'",'Invoke-PrAcknowledgedActivation $Config $Entry $record $latest $expected $Remaining {',
  'Get-PrActivationProof $Config $latest $verified $Entry $Checks',
  'function Invoke-PrAcknowledgedActivation(', 'Assert-PrCurrentAttempt $Config $Record $Latest',
  'Get-LtVersion $Latest', 'New-LtCanarySubmissionMarker $guard', '$actual=& $Recheck',
  '$actual -cne $Expected', 'Invoke-PrLocalThreadLink $thread')
ordered(worker,'$health.candidates+=', 'Invoke-LtProcess $cfg.powershell_path $argv 60',
  "if($Mode -ceq 'Live' -and !$MessageId -and !$health.claim_attempts", 'Invoke-PrQueuedActivation $cfg')
ordered(adapter,'$localRoute=Test-PrLocalQueueRoute','if(!$localRoute)', 'Assert-PrCurrentAttempt',
  'if($localRoute)', 'Assert-PrLocalQueueProof', '$localProof=$ExpectedProof','}else{',
  '$finalGate=Get-PrDispatchReadiness', 'local_queue_proof=$localProof', 'Invoke-ReviewedQueueSubmission')
ordered(relay, "if($Action -ceq 'Get')", 'Assert-LtOwner', '& $ManagerPath @forward')
for (const name of [worker,adapter]) {
  ordered(name, 'function Get-PrBoundDesktop(', 'function Get-PrDesktopHost(', 'function Start-PrDesktopProxy ',
    'function Connect-PrRecipientDesktop(', 'function Invoke-PrLocalThreadLink(',
    'Assert-PrActivationSession\n    $operation=[Windows.System.Launcher]::LaunchUriAsync(')
  assert.equal(files[name].toString().split('::LaunchUriAsync(').length,2)
  assert.ok(!files[name].toString().includes('--resume'))
}
const parse = [
  "$ErrorActionPreference='Stop'",
  "$items=[Console]::In.ReadToEnd()|ConvertFrom-Json",
  "foreach($item in $items){",
  "  $errors=$null",
  "  $s=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($item.source)).TrimStart([char]0xFEFF)",
  "  $ast=[Management.Automation.Language.Parser]::ParseInput($s,[ref]$null,[ref]$errors)",
  "  if($errors.Count){throw ($item.name+' '+$errors[0].Message)}",
  "  if($item.guard -and $ast.EndBlock.Statements[0].Extent.Text -cne \"throw 'UnboundDispatcherReview'\"){throw $item.name}",
  "}",
  "Write-Output ('PASS '+$items.Count+' scripts, four PowerShell guards and disabled wrapper')"
].join('\n')
const scripts = Object.keys(files).filter(n=>n.endsWith('.ps1')).map(name=>({
  name,guard:guarded.includes(name),source:files[name].toString('base64')
}))
for (const host of process.platform==='win32' ? ['powershell.exe','pwsh.exe'] : ['pwsh']) {
  const p = spawnSync(host, ['-NoProfile','-NonInteractive','-Command',parse],{input:JSON.stringify(scripts),encoding:'utf8',windowsHide:true})
  if (p.error || p.status !== 0) throw Error(String(p.error||p.stderr))
  assert.match(p.stdout, /^PASS 14 scripts/)
  console.log(host,p.stdout.trim())
}
console.log(summary)
