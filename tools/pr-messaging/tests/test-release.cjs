'use strict'
// No writing, staging, or invoking the produced payload. Parse source over stdin.
const assert = require('node:assert/strict')
const {spawnSync} = require('node:child_process')
const {buildReview, inventory} = require('../release/build.cjs')
const {loadBaseline} = require('../release/baseline.cjs')
const {files, summary} = buildReview()
assert.equal(summary.approved, false)
assert.equal(summary.enabled, false)
assert.equal(summary.desktop_binding, 'Unbound')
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
  'PersistentDestinationHold','Get-PrDispatchReadiness $reason', '$health.claims -ge 1', 'Test-LtTickBudget Plan',
  '$entry=New-JournalEntry', "Invoke-Manager 'ConditionalClaim'", 'Test-LtTickBudget Adapter', 'Invoke-LtProcess $cfg.powershell_path $argv 60')
assert.ok(!files[worker].toString().includes("New-JournalEntry $r $a.attempt_id 'submission_started'"))
ordered(extension,'$all=@(Get-ChildItem', '$freshIntegrity=@{}', '$reason=Test-LtRecord', 'New-PrConflictIndex -Records $all', 'if ($reason -cne', "outcome='Pending'")
ordered(adapter,'$adapterClock=', 'LiveAdapterClaimMismatch','Test-Path -LiteralPath $marker','Get-PrDispatchReadiness ', '-BeforeSubmission',
  'Assert-LtAdapterHolds','Assert-LtCurrentCli','FinalVerificationFailed','New-LtCanarySubmissionMarker $marker','Invoke-ReviewedQueueSubmission')
ordered(manager,'Status updates require','Deferral snapshot or owner changed','$updates +=','StatusUpdated')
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
