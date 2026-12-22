'use strict'

// Parse generated files in memory. Exercise only the named pure guard functions
// against synthetic inputs. Never run a worker, adapter, CLI or manager.
const assert = require('node:assert/strict')
const {spawnSync} = require('node:child_process')
const {loadBaseline} = require('../release/baseline.cjs')
const {applyMachineGuards} = require('../release/machine-guards.cjs')

const worker = 'low-token/Invoke-LowTokenWorker.ps1'
const common = 'low-token/Common.ps1'
const relay = 'low-token/Invoke-ManagerCommand.ps1'
const adapter = 'low-token/Invoke-CodexQueueAdapter.ps1'
const manager = 'manager-bundle/Manage-ProjectRoomMessage.ps1'
const extensions = 'manager-bundle/low-token/Manager.Extensions.ps1'
const files = loadBaseline()
for (const name of [worker, adapter, extensions])
  files[name] = Buffer.from(files[name].toString().replaceAll('0.4.16', '0.4.17-review'))
const inputs = {...files}
applyMachineGuards(files)
assert.deepEqual(files[common], files['manager-bundle/' + common])
assert.deepEqual(Object.keys(files).sort(), Object.keys(inputs).sort())
assert.throws(() => applyMachineGuards({...inputs, [common]: Buffer.from('drift')}), /inputs differ/)
const drift = {...inputs, [adapter]: Buffer.from('drift')}
assert.throws(() => applyMachineGuards(drift), /guard boundary/)
assert.deepEqual(drift[worker], inputs[worker], 'never publish a partial transformation')
assert.throws(() => applyMachineGuards(files))

function ordered(name, ...markers) {
  const source = files[name].toString()
  let offset = 0
  for (const marker of markers) {
    const next = source.indexOf(marker, offset)
    assert.ok(next >= 0, name + ' missing or out of order ' + marker)
    offset = next + marker.length
  }
}
ordered(worker, 'UnsupportedSuccessorMode', 'Assert-LtMachineBinding', 'Read-LtBoundJournal',
  'Assert-LtHoldEvidence', 'Test-LtHeld $holds $r.message_id $null', '$health.candidates+=',
  'claim_nonce_sha256', 'Save-Journal', 'Assert-LtOfficeCliPin', "Invoke-Manager 'ConditionalClaim'",
  'Read-LtHolds', 'PersistentDestinationHold', 'Invoke-LtProcess $cfg.powershell_path $argv 60')
ordered(worker, 'ClaimNonce=$claimNonce', 'Invoke-LtProcess $cfg.powershell_path')
ordered(relay, 'if(!$bundled', 'Assert-LtManagerBundle', 'ManagerReleaseMismatch', 'UnsupportedSuccessorMode',
  'BYH_LT_CLAIM_NONCE', '& $ManagerPath @forward')
ordered(manager, 'UnsupportedSuccessorMode', 'Invoke-LtClaimWithProof', 'Assert-LtReservedTransport')
ordered(extensions, 'function Assert-LtLockedHolds', 'Assert-LtReservedTransport', 'Get-LtVerifiedWorkerConfig',
  'Read-LtHolds', 'Read-LtBoundJournal', 'Assert-LtHoldEvidence', 'Assert-LtJournalBinding', 'BYH_LT_CLAIM_NONCE')
ordered(extensions, 'function Invoke-LtClaimWithProof', 'Open-LtVerifiedCli', 'Invoke-WithQueueLock',
  'Assert-LtLockedHolds $r','Test-LtRecord $r', 'Assert-LtLockedHolds $r','Assert-LtCurrentCli', 'Write-JsonAtomic')
ordered(common, 'function Assert-LtAdapterHolds', 'Read-LtHolds', 'Test-LtHeld', 'Read-LtBoundJournal',
  'Assert-LtHoldEvidence', 'Assert-LtJournalBinding')
const holdCall = 'Assert-LtAdapterHolds $cfg $package $MessageId $AttemptId $ThreadId $PayloadHash $ExpectedWorkerConfigHash'
ordered(adapter, 'UnsupportedSuccessorMode', holdCall, 'LiveAdapterClaimMismatch', 'Assert-LtOfficeCliPin', holdCall,
  'Open-LtVerifiedCli', 'Assert-LtCurrentCli', 'New-LtCanarySubmissionMarker $marker',
  '$result=Invoke-ReviewedQueueSubmission', "('cli-'+$AttemptId+'.json')")
assert.doesNotMatch(files[adapter].toString(), /last-cli-result|hold_register_sha256|Assert-LtCanaryConfig/)
assert.doesNotMatch(files[relay].toString(), /Canary|Wiki Files/)
assert.doesNotMatch(files[extensions].toString(), /COMPUTERNAME -ieq 'OFFICEASSIST' -and \$Mode/)

const verify = String.raw`
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
$functions = @('Get-LtSha256','Get-LtReservations','Test-LtHeld','Assert-LtMachineBinding','Assert-LtJournalDestination','Assert-LtJournalBinding')
$loaded = @()
foreach($item in ([Console]::In.ReadToEnd() | ConvertFrom-Json)){
    $errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseInput($item.source,[ref]$null,[ref]$errors)
    if($errors.Count){throw ($item.name+' '+$errors[0].Message)}
    if($item.name -cne 'low-token/Common.ps1'){continue}
    foreach($definition in $ast.EndBlock.Statements){
        if($definition -is [Management.Automation.Language.FunctionDefinitionAst] -and $definition.Name -cin $functions){
            $loaded+=$definition.Name
            . ([scriptblock]::Create($definition.Extent.Text))
        }
    }
}
if($loaded.Count -ne $functions.Count){throw 'Guard definition missing'}
function Denied([scriptblock]$Test,[string]$Expected){
    try { & $Test } catch { if($_.Exception.Message -ceq $Expected){return};throw }
    throw ('Expected '+$Expected)
}
$machine='WES-VIDEOEDITOR'
$config=[pscustomobject]@{
    expected_machine=$machine;expected_sid='sid';owner='low-token-wes-videoeditor';generation='0.4.0'
    dispatcher_task_id='01a05d0c-8031-7d92-9474-ab2330008ddb';release='0.4.17-review';adapter_sha256='a'*64
}
Assert-LtMachineBinding $config $machine sid
$config|Add-Member hold_register_sha256 $null
Assert-LtMachineBinding $config $machine sid
Denied {Assert-LtMachineBinding $config $machine other} 'HoldOwnerMismatch'
Denied {Assert-LtMachineBinding $config OTHER sid} 'HoldOwnerMismatch'
$pin='62d75169b867bfd6d5c61b9e8f209fde972d7b5a6c47ea692f75d2e9cbaf3fea'
$config.hold_register_sha256=$pin
Denied {Assert-LtMachineBinding $config $machine sid} 'UnexpectedWveHoldBinding'
$config.expected_machine='OFFICEASSIST';$config.owner='low-token-officeassist'
$config.dispatcher_task_id='01a09d84-a309-7591-a790-e770fcb53dee'
Assert-LtMachineBinding $config OFFICEASSIST sid
$config.hold_register_sha256=$null
Denied {Assert-LtMachineBinding $config OFFICEASSIST sid} 'HoldPinRequired'
if(Test-LtHeld @() ok ok ok Quickbooks){throw 'Unrelated work blocked'}
foreach($h in Get-LtReservations){
    if(!(Test-LtHeld @() $h.message_id ok ok ok) -or !(Test-LtHeld @() ok $h.attempt_id ok ok) -or
        !(Test-LtHeld @() ok ok $h.task_id ok) -or !(Test-LtHeld @() ok ok ok $h.project_room)){throw 'Missing reservation'}
}
$nonce='1'*32
$row=[pscustomobject]@{
    message_id='mock';attempt_id='attempt';payload_hash='b'*64;dispatch_id='dispatch';destination_task_id='target'
    phase='planned';worker_config_sha256='c'*64;adapter_release=$config.release;adapter_sha256=$config.adapter_sha256
    submission_started_at_utc=$null;submission_completed_at_utc=$null;outcome=$null;submission_evidence=$null
    claim_nonce_sha256=Get-LtSha256 $nonce
}
$journal=[pscustomobject]@{entries=@()}
$call=@{Config=$config;Journal=$journal;Id='mock';Attempt='attempt';Task='target';Hash='b'*64;ConfigHash='c'*64;Phase='planned';Dispatch='dispatch';Nonce=$nonce}
Denied {Assert-LtJournalBinding @call} 'ClaimJournalMismatch'
$journal.entries=@($row,$row)
Denied {Assert-LtJournalBinding @call} 'ClaimJournalMismatch'
$journal.entries=@($row)
Assert-LtJournalBinding @call
$call.Nonce='2'*32
Denied {Assert-LtJournalBinding @call} 'UnprovenCurrentPlan'
$call.Nonce=$null
Denied {Assert-LtJournalBinding @call} 'UnprovenCurrentPlan'
$call.Nonce=$nonce
$row.worker_config_sha256='d'*64
Denied {Assert-LtJournalBinding @call} 'ClaimJournalMismatch'
$row.worker_config_sha256='c'*64
$row.outcome=$false
Denied {Assert-LtJournalBinding @call} 'JournalSubmissionEvidenceConflict'
$row.outcome=$null
$row.phase='submission_started';$call.Phase='submission_started';$call.Nonce=$null
Denied {Assert-LtJournalBinding @call} 'JournalSubmissionEvidenceMissing'
$row.submission_started_at_utc='2026-12-20T01:00:00Z'
Assert-LtJournalBinding @call
$journal.entries+=@([pscustomobject]@{attempt_id='other';destination_task_id='target';phase='submitted'})
Denied {Assert-LtJournalBinding @call} 'DestinationOutstanding'
$journal.entries[1].destination_task_id='other'
Assert-LtJournalBinding @call
$row.PSObject.Properties.Remove('submission_evidence')
Denied {Assert-LtJournalBinding @call} 'JournalSubmissionEvidenceMissing'
'PASS machine binding, preserved holds and journal/nonce validation'
`
const scripts = [common, worker, relay, manager, extensions, adapter].map(name =>
  ({name, source:files[name].toString().replace(/^\uFEFF/, '')}))
for (const host of process.platform === 'win32' ? ['powershell.exe', 'pwsh.exe'] : ['pwsh']) {
  const result = spawnSync(host, ['-NoProfile','-NonInteractive','-Command', verify],
    {input:JSON.stringify(scripts), encoding:'utf8', windowsHide:true})
  if (result.error || result.status !== 0) throw Error(String(result.error || result.stderr))
  assert.match(result.stdout, /^PASS machine binding/)
  console.log(host, result.stdout.trim())
}
