'use strict'
// Produce inert source in memory. No Git history, host access or installation.
const fs = require('node:fs')
const path = require('node:path')
const { createHash } = require('node:crypto')
const { applyMachineGuards } = require('./machine-guards.cjs')
const { selectManifests, payloadPins } = require('./profile.cjs')
const sha = bytes => createHash('sha256').update(bytes).digest('hex')
const version = '0.4.17-review'
const stop = "throw 'UnboundDispatcherReview'"
function read(name) {
  const p = path.resolve(__dirname, name)
  if (!fs.lstatSync(p).isFile() || fs.realpathSync.native(p) !== p) throw Error('Unexpected input ' + name)
  return fs.readFileSync(p, 'utf8').replaceAll('\r\n', '\n')
}
function once(text, exact, replacement) {
  if (!exact || text.split(exact).length !== 2) throw Error('Unexpected source shape ' + exact.slice(0, 72))
  return text.replace(exact, () => replacement)
}
function section(text, start, end) {
  const content = text.split(start)
  if (content.length !== 2 || !content[1].includes(end)) throw Error('Missing section ' + start)
  return start + content[1].split(end)[0]
}
function inventory(files) {
  return Object.keys(files).sort().map(n => sha(files[n]) + '  ' + n + '\n').join('')
}
function buildReview(machine = 'OFFICEASSIST') {
  if (sha(read('baseline.cjs')) !== 'd936a2768e5d82117340413f493f198fc1cccaab4be62dd2195966180eb9c69d')
    throw Error('Unreviewed baseline loader')
  const files = require('./baseline.cjs').loadBaseline()
  const original = sha(inventory(files))
  const worker = 'low-token/Invoke-LowTokenWorker.ps1'
  const adapter = 'low-token/Invoke-CodexQueueAdapter.ps1'
  const relay = 'low-token/Invoke-ManagerCommand.ps1'
  const manager = 'manager-bundle/Manage-ProjectRoomMessage.ps1'
  const extensions = 'manager-bundle/low-token/Manager.Extensions.ps1'
  const wrapper = 'low-token/Invoke-LowTokenWorkerHidden.vbs'
  const gate = ['DesktopProject.ps1', 'RecipientObserver.ps1', 'RecipientReadiness.ps1', 'DesktopMetadata.ps1', 'DispatchReadiness.ps1',
    'DesktopHost.ps1', 'DesktopProxy.ps1', 'DesktopBinding.ps1', 'LocalActivationHost.ps1', 'LocalQueue.ps1'].map(read).join('\n')
  const controls = read('../ProjectRoomDeferrals.psm1')
  const index = section(controls, 'function Get-PrWorkKeys(', 'function Get-PrWorkPlan') + read('MessageSelection.ps1')
  for (const [name, count] of [[worker, 13], [adapter, 2], [extensions, 1]]) {
    const parts = files[name].toString().split('0.4.16')
    if (parts.length !== count + 1) throw Error('Review release checks in ' + name)
    files[name] = Buffer.from(parts.join(version))
  }
  applyMachineGuards(files)
  selectManifests(machine, files, read)
  // The two decision points share exactly one set of collision rules.
  for (const name of ['low-token/Common.ps1','manager-bundle/low-token/Common.ps1'])
    files[name] = Buffer.from(files[name].toString() + '\n' + index + '\n')

  let w = files[worker].toString()
  w = once(w, "if($holds.Count -and $conflict -ceq 'SubmissionResultInconclusive'){",
    "if($conflict -ceq 'SubmissionResultInconclusive'){")
  w = once(w, "'-TimeoutSeconds','10')", "'-TimeoutSeconds','10','-ExpectedProof',$attemptProof)")
  // Ask for parents within the same listing. Foreign parents never enter
  // local recovery, candidate selection, or the task's journal.
  const listing = "$records=@(Invoke-Manager 'List' @{DestinationMachine=$env:COMPUTERNAME})"
  if (w.split(listing).length !== 3) throw Error('Unexpected worker listing count')
  w = w.replaceAll(listing, () => listing.replace('$records=', '$snapshot=') +
    '; $records=@($snapshot | Where-Object {$_.destination.machine -ceq $env:COMPUTERNAME})')
  w = once(w, 'function Save-Journal {', gate + '\n' + read('QueuedActivation.ps1') + '\nfunction Save-Journal {')
  // Never reconstruct private pilots as production journal writes. Unknown
  // delivery remains a veto on that task until its owner reconciles evidence.
  const reconstruct = section(w, '                # Unknown journal is uncertainty', '\n            }')
  w = once(w, '    $configurationHash=Get-LtConfigHash', '    $unknownTasks=@{}\n    $configurationHash=Get-LtConfigHash')
  w = once(w, reconstruct, '                $unknownTasks[$r.destination.task_id]=$true')
  const missing = '            if(!$keys.ContainsKey($a.attempt_id)){'
  w = once(w, missing, missing + '\n                if(Test-PrPrivateHistory $r){continue}')
  // Isolate recognized local conflicts before any recovery writes. Keep the
  // open entry and its destination veto. Shared faults and I/O failures stop.
  const recover = '            Recover-Entry $entry ($match|Select-Object -First 1)'
  w = once(w, recover, `            try {
    ${recover}
            } catch {
                $reason=$_.Exception.Message
                if($reason -cnotin @('JournalRecordMissing','JournalHashOrDestinationMismatch','RecoveryRecordConflict',
                    'SubmissionResultConflict','SubmissionMarkerConflict','JournalSubmissionEvidenceConflict',
                    'JournalAttemptMissing','JournalAttemptMismatch','JournalAttemptOwnerMismatch','RecipientStateRequiresReview')){throw}
                $health.attention+=@{message_id=$entry.message_id;attempt_id=$entry.attempt_id;reason=$reason}
                $unknownTasks[$entry.destination_task_id]=$true
                foreach($item in $match){if($item.destination.task_id){$unknownTasks[$item.destination.task_id]=$true}}
            }`)
  const begin = '    $nextCheckpoint=0'
  w = once(w, begin, `    $conflicts=New-PrConflictIndex -Records $snapshot
    $tick=@{opened=@{};deferred=@{}}
    $remaining={($cfg.max_tick_seconds * 1000L) - $watch.ElapsedMilliseconds}
` + begin)
  const candidates = '        $health.candidates+='
  w = once(w, candidates, `        # This review binds live pins only. Do not create an unprovable
        # validation claim for the live adapter.
        if($Mode -ceq 'Validation' -and $reason -ceq 'Eligible' -and $cfg.adapter_kind -ceq 'CodexQueue'){
            $reason='ValidationBindingRequired'
        }
        if($Mode -ceq 'Live' -and $reason -ceq 'Eligible' -and !$health.claims){
            if($unknownTasks.ContainsKey($r.destination.task_id)){$reason='UnjournaledAttempt'}
            else{$reason=Get-PrWorkerReadiness $cfg $r $conflicts $tick $remaining}
        }
` + candidates)
  w = once(w, '# codex queue serializes behind an existing turn. No desktop status connection.',
    '# Eligibility and room evidence were checked before planning.')
  const journalPlan = '        $journal.entries+=@($entry);Save-Journal'
  w = once(w, journalPlan, `        $attemptProof=$null
        if($Mode -ceq 'Live'){$attemptProof=Get-PrAttemptReadinessProof $tick.proofs[$r.destination.task_id] $r $entry.attempt_id $health.config_sha256}
` + journalPlan)
  const finish = '    $health.status=if($health.adapter_attempts'
  w = once(w, finish, `    # Give new work at independent destinations priority. No additional
    # scans or claims, and never open a room during a scoped invocation.
    if($Mode -ceq 'Live' -and !$MessageId -and !$health.claim_attempts -and
        $cfg.PSObject.Properties['local_queue_task_id'] -and !$tick.opened.Count){
        $checks=@{index=$conflicts;unknown=$unknownTasks;destinations=$destinationHoldIndex
            holds=$holds;path=$ConfigPath;digest=$health.config_sha256}
        foreach($pending in $activeJournalEntries){
            if($pending.phase -cne 'submitted' -or $pending.destination_task_id -cne $cfg.local_queue_task_id){continue}
            Set-LtPhase 'queued_activation'
            $reason=Invoke-PrQueuedActivation $cfg $pending $checks $remaining
            $health.attention+=@{message_id=$pending.message_id;attempt_id=$pending.attempt_id;reason=$reason}
            break
        }
    }
` + finish)
  w = once(w, '$callWatch=[Diagnostics.Stopwatch]::StartNew()', `if($Action -ceq 'Get'){$managerBound=15}
    $callWatch=[Diagnostics.Stopwatch]::StartNew()`)
  files[worker] = Buffer.from(w)
  let relayText = once(files[relay].toString(), "ValidateSet('List','ConditionalClaim'", "ValidateSet('List','Get','ConditionalClaim'")
  relayText = once(relayText, '$forward=@{}', String.raw`if($Action -ceq 'Get'){
    . (Join-Path (Split-Path -Parent $ManagerPath) 'low-token\Manager.Extensions.ps1')
    Assert-LtOwner
}
$forward=@{}`)
  files[relay] = Buffer.from(relayText)
  const locked = '            $reason=Test-LtRecord $r $client $manifests $env:COMPUTERNAME $Mode $MessageId $all $freshIntegrity $destinationHoldIndex'
  files[extensions] = Buffer.from(once(files[extensions].toString(), locked, locked +
    "\n            if($Mode -ceq 'Live' -and $reason -ceq 'Eligible'){$reason=Get-PrConflictReason $r (New-PrConflictIndex -Records $all)}"))

  // Include the canonical owner's compare-and-append check in the isolated
  // manager, without importing its unrelated historical admin operations.
  const update = '            $updates = @($record.status_updates)'
  const compare = section(read('../Manage-ProjectRoomMessage.ps1'), '            # Structured controls must still', update)
  files[manager] = Buffer.from(once(files[manager].toString(), update, compare + update))
  const localOnly = '    if (-not [string]::IsNullOrWhiteSpace($DestinationMachine)) { $items = @($items | Where-Object { $_.destination.machine -eq $DestinationMachine }) }'
  files[manager] = Buffer.from(once(files[manager].toString(), localOnly,
    read('LocalSnapshot.ps1') + `
    if ($Mode -ceq 'Live' -and $ActorProjectRoom -ceq 'PR Messaging Dispatcher' -and
        $DestinationMachine -ceq $env:COMPUTERNAME -and $TransportOwner -ceq ('low-token-'+$DestinationMachine.ToLowerInvariant())) {
        $items = @(Select-PrLocalSnapshot -Items $items -Machine $DestinationMachine)
    } else {
` + localOnly + '\n    }'))
  const before = '        New-LtCanarySubmissionMarker $marker @{message_id=$MessageId;attempt_id=$AttemptId;created_at_utc='
  const adapterStart = 'Assert-LtUuid $ThreadId; Assert-LtUuid $DispatcherTaskId; Assert-LtId $MessageId'
  let a = once(files[adapter].toString(), adapterStart,
    '$adapterClock=[Diagnostics.Stopwatch]::StartNew()\n' + gate + '\n' + adapterStart)
  a = once(a, '    [string]$ExpectedWorkerConfigHash\n', '    [string]$ExpectedProof,\n    [string]$ExpectedWorkerConfigHash\n')
  a = once(a, '    $proof=Open-LtVerifiedCli $cfg', '    $desktopLink=$null\n    $proof=Open-LtVerifiedCli $cfg')
  a = once(a, '    }finally{$proof.file.Dispose()}', '    }finally{try{Close-PrBoundDesktop $desktopLink}finally{$proof.file.Dispose()}}')
  a = once(a, before, `        $left={55000L - $adapterClock.ElapsedMilliseconds}
        if((& $left) -le 20000){throw 'InsufficientReadinessTime'}
        $localRoute=Test-PrLocalQueueRoute $cfg $r
        if(!$localRoute){$desktopLink=Get-PrBoundDesktop $cfg $r.destination $proof}
        Assert-LtAdapterHolds $cfg $package $MessageId $AttemptId $ThreadId $PayloadHash $ExpectedWorkerConfigHash
        Assert-LtCurrentCli $cfg $proof
        $latest=(& $cfg.manager_path -Action Get -MessageId $MessageId -QueuePath $cfg.queue_path | ConvertFrom-Json)
        Assert-PrCurrentAttempt $cfg $r $latest $AttemptId
        $localProof=$null
        if($localRoute){
            Assert-PrLocalQueueProof $cfg $latest $proof $AttemptId $digest $ExpectedProof
            $localProof=$ExpectedProof
        }else{
            $finalGate=Get-PrDispatchReadiness 'Eligible' $latest $null @{} $desktopLink $left -BeforeSubmission -ExpectedProof $ExpectedProof -AttemptId $AttemptId -ConfigHash $digest
            if($finalGate -cne 'Eligible'){throw 'ReadinessLostAfterClaim'}
            Assert-PrDesktopConnection $desktopLink.binding
            $argv+=@('--remote','unix://')
        }
        if((Get-FileHash -LiteralPath $LiveConfigPath).Hash -ine $digest -or (& $left) -le 15000){throw 'FinalVerificationFailed'}
` + before.replace('created_at_utc=', 'local_queue_proof=$localProof;created_at_utc='))
  files[adapter] = Buffer.from(a)
  for (const n of [worker,adapter,relay,manager]) {
    const text = files[n].toString()
    const first = n === manager ? '$ErrorActionPreference = "Stop"' : "$ErrorActionPreference='Stop'"
    files[n] = Buffer.from(once(text, '\n' + first, '\n' + stop + '\n' + first))
  }
  files[wrapper] = Buffer.from(once(files[wrapper].toString(), 'Option Explicit\n', 'Option Explicit\nWScript.Quit 87\n'))
  const candidate = sha(inventory(files))
  const support = {}
  for (const n of ['Manage-ProjectRoomMessage.ps1','ProjectRoomDeferrals.psm1','Get-ProjectRoomWork.ps1',
    'ProjectRoomWorkflow.psm1','ProgressEvidence.ps1',
    'Measure-ProjectRoomProgress.ps1','low-token/Common.ps1','Message-Integrity.ps1',
    'RecipientPickup.ps1','RecipientEvidence.ps1','DocScanOwner.ps1','release/DocScanPickup.psm1'])
    support[n] = read('../' + n)
  return {files, summary:{machine, candidate:version, baseline_sha256:original, candidate_sha256:candidate, ...payloadPins(files),
    owner_tools_sha256:sha(inventory(support)), files:Object.keys(files).length, guards:5,
    desktop_binding:'LocalDesktopProxyReview',local_queue:'OptInFirstAttemptOnly',enabled:false,approved:false}}
}
if (require.main === module) console.log(JSON.stringify(buildReview(process.argv[2]).summary))
module.exports = { buildReview, inventory }
