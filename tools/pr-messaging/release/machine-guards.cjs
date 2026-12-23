'use strict'

// Successor-only transforms. Keep the frozen predecessor byte-for-byte intact.
// Both hosts use the same code. Only OFFICEASSIST owns the two hold records.
function applyMachineGuards(files) {
  const worker = 'low-token/Invoke-LowTokenWorker.ps1'
  const adapter = 'low-token/Invoke-CodexQueueAdapter.ps1'
  const relay = 'low-token/Invoke-ManagerCommand.ps1'
  const extensions = 'manager-bundle/low-token/Manager.Extensions.ps1'
  const manager = 'manager-bundle/Manage-ProjectRoomMessage.ps1'
  const common = 'low-token/Common.ps1'
  const peer = 'manager-bundle/' + common
  if (!files[common].equals(files[peer])) throw Error('Worker and manager guard inputs differ')
  const edits = new Map()
  const read = name => edits.get(name) ?? files[name].toString()
  function replace(name, from, to, count = 1) {
    if (!from || read(name).split(from).length !== count + 1)
      throw Error('Unexpected machine guard source in ' + name + ' at ' + from.slice(0, 65))
    edits.set(name, read(name).replaceAll(from, () => to))
  }
  function section(name, start, end, text) {
    const source = read(name)
    const left = source.indexOf(start)
    const right = source.indexOf(end, left + start.length)
    if (left < 0 || right < 0 || source.lastIndexOf(start) !== left) throw Error('Unexpected guard boundary ' + name)
    replace(name, source.slice(left, right), text)
  }

  // Reservations apply even to a cross-machine routing error. An absent WVE
  // register is expected, but an unreviewed one must never be silently ignored.
  replace(common, 'function Test-LtHeld($Holds,$Id,$Attempt,$Task,$Room){',
    `function Test-LtHeld($Holds,$Id,$Attempt,$Task,$Room){
    if(!$Holds){$Holds=@(Get-LtReservations)}`)
  section(common, 'function Read-LtHolds(', '    $path=Join-Path $Directory \'holds.json\'', String.raw`function Assert-LtMachineBinding($Config,$Machine,$Sid){
    if($Machine -cnotin @('WES-VIDEOEDITOR','OFFICEASSIST') -or $Machine -cne $Config.expected_machine -or
        !$Sid -or $Sid -cne $Config.expected_sid -or $Config.owner -cne ('low-token-'+$Machine.ToLowerInvariant()) -or
        $Config.generation -cne '0.4.0'){throw 'HoldOwnerMismatch'}
    $pinProperty=$Config.PSObject.Properties['hold_register_sha256']
    if($Machine -ceq 'WES-VIDEOEDITOR'){
        if($Config.dispatcher_task_id -cne '01a05d0c-8031-7d92-9474-ab2330008ddb' -or
            ($null -ne $pinProperty -and $null -ne $pinProperty.Value)){throw 'UnexpectedWveHoldBinding'}
        return
    }
    if($Config.dispatcher_task_id -cne '01a09d84-a309-7591-a790-e770fcb53dee' -or
        $null -eq $pinProperty -or $pinProperty.Value -isnot [string] -or
        $pinProperty.Value -cne '62d75169b867bfd6d5c61b9e8f209fde972d7b5a6c47ea692f75d2e9cbaf3fea'){throw 'HoldPinRequired'}
}
function Read-LtHolds($Config,[string]$Directory){
    Assert-LtMachineBinding $Config $env:COMPUTERNAME ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value)
    if($Config.expected_machine -ceq 'WES-VIDEOEDITOR'){
        if([IO.Directory]::GetFileSystemEntries($Directory,'holds.json').Length){throw 'UnexpectedWveHoldRegister'}
        return
    }
    $pin=$Config.hold_register_sha256
`)
  // Verify journal identity independently of whether this machine has a hold
  // file. No production path can synthesize an empty replacement journal.
  section(common, 'function Assert-LtAdapterHolds(', 'function Get-LtSubmissionConflict(', String.raw`function Read-LtBoundJournal($Config){
    $base=[Environment]::GetFolderPath('LocalApplicationData')
    if($Config.state_directory -cne (Join-Path $base 'BuyYourHome\PRMessaging\low-token\production')){throw 'JournalPathMismatch'}
    $path=Join-Path $Config.state_directory 'journal.json'
    Assert-LtUnder $path $base
    $journal=Read-LtJson $path
    if($journal.schema_version -ne 2 -or $journal.machine -cne $Config.expected_machine -or
        $journal.sid -cne $Config.expected_sid -or $journal.owner -cne $Config.owner -or
        $journal.generation -cne $Config.generation -or $journal.entries -isnot [array]){throw 'JournalIdentityOrSchemaMismatch'}
    return $journal
}
function Assert-LtJournalBinding($Config,$Journal,$Id,$Attempt,$Task,$Hash,$ConfigHash,$Phase,$Dispatch,$Nonce){
    Assert-LtJournalDestination $Journal $Attempt $Task
    $same=@($Journal.entries|Where-Object attempt_id -IEQ $Attempt)
    if($same.Count -ne 1 -or $same[0].attempt_id -cne $Attempt -or $same[0].message_id -cne $Id -or
        $same[0].phase -cne $Phase -or $same[0].payload_hash -cne $Hash -or $Hash -cnotmatch '^[a-f0-9]{64}$' -or
        $same[0].destination_task_id -cne $Task -or $same[0].adapter_release -cne $Config.release -or
        $same[0].adapter_sha256 -ine $Config.adapter_sha256 -or $ConfigHash -notmatch '^[a-f0-9]{64}$' -or
        $same[0].worker_config_sha256 -ine $ConfigHash){throw 'ClaimJournalMismatch'}
    foreach($name in 'outcome','submission_evidence','submission_completed_at_utc','submission_started_at_utc'){
        $p=$same[0].PSObject.Properties[$name]
        if(!$p){throw 'JournalSubmissionEvidenceMissing'}
        if($Phase -ceq 'submission_started' -and $name -ceq 'submission_started_at_utc'){
            if(!$p.Value){throw 'JournalSubmissionEvidenceMissing'}
        }elseif($null -ne $p.Value){throw 'JournalSubmissionEvidenceConflict'}
    }
    if($Phase -ceq 'planned'){
        if($same[0].dispatch_id -cne $Dispatch -or !$Nonce -or $Nonce -cnotmatch '^[a-f0-9]{32}$' -or
            $same[0].claim_nonce_sha256 -cne (Get-LtSha256 $Nonce)){throw 'UnprovenCurrentPlan'}
    }elseif($Phase -cne 'submission_started'){throw 'InvalidJournalPhase'}
}
function Assert-LtAdapterHolds($Config,$Directory,$Id,$Attempt,$Task,$Hash,$ConfigHash){
    $rows=@(Read-LtHolds $Config $Directory)
    $pins=@($Config.destinations|Where-Object {$_.task_id -ceq $Task -and $_.machine -ceq $Config.expected_machine})
    if($pins.Count -ne 1){throw 'LiveDestinationNotPinned'}
    if(Test-LtHeld $rows $Id $Attempt $Task $pins[0].project_room){throw 'PersistentDestinationHold'}
    $journal=Read-LtBoundJournal $Config
    if($rows.Count){
        $records=foreach($row in $rows){& $Config.manager_path -Action Get -MessageId $row.message_id -QueuePath $Config.queue_path|ConvertFrom-Json}
        Assert-LtHoldEvidence $Config $rows $journal $records
    }
    Assert-LtJournalBinding $Config $journal $Id $Attempt $Task $Hash $ConfigHash 'submission_started'
}

`)

  replace(worker, "    $cfg=Read-LtJson $ConfigPath", `    $cfg=Read-LtJson $ConfigPath
    if($Mode -cnotin @('Live','Shadow','Paused')){throw 'UnsupportedSuccessorMode'}
    Assert-LtMachineBinding $cfg $env:COMPUTERNAME $health.sid
    if($Mode -ceq 'Live'){
        $null=Read-LtBoundJournal $cfg
    }`)
  section(worker, "        $jp=Join-Path $cfg.state_directory 'journal.json'", '        Assert-LtHoldEvidence $cfg $holds $journal $records',
    '        $journal=Read-LtBoundJournal $cfg\n')
  replace(worker, '        if($holds.Count){\n            $claimNonce=', "        if($Mode -ceq 'Live'){\n            $claimNonce=")
  replace(worker, "        if($Mode -eq 'Live' -and $env:COMPUTERNAME -ieq 'OFFICEASSIST'){", "        if($Mode -ceq 'Live'){")
  replace(worker, '        if($holds.Count){\n            $fresh=', "        if($Mode -ceq 'Live'){\n            $fresh=")

  section(extensions, 'function Assert-LtLockedHolds(', 'function Assert-LtLockedRecovery(', String.raw`function Assert-LtLockedHolds($Target){
    if($Mode -cne 'Live' -or $Target.destination.machine -cne $env:COMPUTERNAME){throw 'HoldOwnerMismatch'}
    Assert-LtReservedTransport $Target $AttemptId
    $config=Get-LtVerifiedWorkerConfig
    $rows=@(Read-LtHolds $config (Split-Path -Parent $WorkerConfigPath))
    $journal=Read-LtBoundJournal $config
    if($rows.Count){
        $records=foreach($row in $rows){Read-Record (Get-RecordPath -Root $QueuePath -Id $row.message_id)}
        Assert-LtHoldEvidence $config $rows $journal $records
    }
    if($Action -ceq 'ConditionalClaim'){
        Assert-LtJournalBinding $config $journal $Target.message_id $AttemptId $Target.destination.task_id $Target.payload_hash $ExpectedWorkerConfigHash 'planned' $Target.dispatch_id $env:BYH_LT_CLAIM_NONCE
    }
}
`)
  replace(extensions, "if($env:COMPUTERNAME -ieq 'OFFICEASSIST' -and $Mode -in @('Live','Validation')){",
    "if($Mode -ceq 'Live'){", 2)
  replace(manager, 'Assert-MessageId -Id $MessageId\nif($Action -eq \'ConditionalClaim\'',
    `Assert-MessageId -Id $MessageId
if($Action -in @('ConditionalClaim','ReconcileAttempt') -and $Mode -cne 'Live'){throw 'UnsupportedSuccessorMode'}
if($Action -eq 'ConditionalClaim'`)
  replace(manager, " -and $record.destination.machine -ieq 'OFFICEASSIST'){", '){')

  section(relay, 'if($bundled){', '$forward=@{}', String.raw`if(!$bundled -or $QueuePath -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$' -or
    ![string]::IsNullOrWhiteSpace($FixtureRoot)){throw 'LiveRelayScopeMismatch'}
. "$PSScriptRoot\Common.ps1"
Assert-LtManagerBundle ([pscustomobject]@{manager_path=$ManagerPath;manager_bundle_sha256=$ExpectedManagerBundleHash}) $PSScriptRoot
if((Get-FileHash -LiteralPath $ManagerPath).Hash -ine $ExpectedManagerHash){throw 'ManagerReleaseMismatch'}
if($Action -ne 'List'){
    if($Mode -cne 'Live' -or $ActorProjectRoom -cne 'PR Messaging Dispatcher'){throw 'UnsupportedSuccessorMode'}
    if($Action -ceq 'ConditionalClaim' -and $env:BYH_LT_CLAIM_NONCE -cnotmatch '^[a-f0-9]{32}$'){throw 'UnprovenCurrentPlan'}
}
`)
  section(adapter, 'if($CanaryConfigPath -and $LiveConfigPath)', 'if($LiveConfigPath){',
    "if($CanaryConfigPath){throw 'UnsupportedSuccessorMode'}\n")
  replace(adapter, "    if($env:COMPUTERNAME -ieq 'OFFICEASSIST'){\n        & { . \"$PSScriptRoot\\CliReview.ps1\"; Assert-LtOfficeCliPin $cfg }\n    }",
    '    & { . "$PSScriptRoot\\CliReview.ps1"; Assert-LtOfficeCliPin $cfg }')
  const call = 'Assert-LtAdapterHolds $cfg $package $MessageId $AttemptId $ThreadId'
  replace(adapter, call, call + ' $PayloadHash $ExpectedWorkerConfigHash', 2)
  section(adapter, '    if($cfg.hold_register_sha256){', '    $result|ConvertTo-Json', `    # Never overwrite historical CLI evidence on either host.
    New-LtCanarySubmissionMarker (Join-Path $cfg.state_directory ('cli-'+$AttemptId+'.json')) $result
`)
  edits.set(peer, read(common))
  for (const [name, text] of edits) files[name] = Buffer.from(text)
}

module.exports = {applyMachineGuards}
