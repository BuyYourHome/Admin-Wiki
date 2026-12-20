param([Parameter(Mandatory)][string]$Package,[Parameter(Mandatory)][string]$ExpectedInventory,[string]$Diagnostic,
      [ValidateSet('Original','Profile','Timeout','Backlog','OuterTimeout','LateClaim','Deferred','Malformed','Slow','TaskDrift')][string]$Scenario='Original')
$phaseO=$Scenario -in 'Backlog','OuterTimeout','LateClaim','Deferred','Malformed','Slow','TaskDrift'
$ErrorActionPreference='Stop'
if($env:COMPUTERNAME -ieq 'OFFICEASSIST' -or $PSVersionTable.PSVersion.Major -ne 5 -or $MyInvocation.InvocationName -eq '.'){throw 'Development host only'}
& "$Package\Invoke-Phase6J.ps1" -ExpectedInventory $ExpectedInventory
. "$Package\Phase6J.ps1"
. "$Package\media\low-token\Common.ps1"
function Refuse([scriptblock]$Run,$Why){
    try{& $Run}catch{if($_.Exception.Message -match $Why){return};throw}
    throw "Missing refusal $Why"
}
$now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
. "$PSScriptRoot\Publish-Phase6J.ps1"
Refuse {& "$PSScriptRoot\New-Phase6JStatus.ps1"} 'Separate WVE approval'
$d=New-PilotDecision $now
$pin=Get-LtVersion $d
Refuse {Assert-PilotStart $d $pin ($now-1)} 'No current'
Refuse {Assert-PilotStart $d $pin ($now+300)} 'No current'
Refuse {Assert-PilotStart $d ('a'*64) $now} 'No current'
$root=Join-Path (Get-Item "$PSScriptRoot\..\..\..").FullName ('phase6j-'+[guid]::NewGuid().ToString('N')+'.tmp')
if($root -notmatch '^[A-Za-z]:\\' -or $root.Contains("'")){throw 'Local scratch required'}
New-Item -ItemType Directory -Path $root | Out-Null
$env:TEMP=$root;$env:TMP=$root
$env:COMPUTERNAME='OFFICEASSIST'
$env:LOCALAPPDATA=$root
if($Scenario -ne 'Original'){$env:BYH_PHASE6N_FIXTURE='local-only'}
$base="$root\BuyYourHome\PRMessaging"
$q="$root\queue"
$prior="$root\prior"
$target="$base\low-token\pilot-5de7a039"
$state="$target\state"
$pkg="$target\low-token"
$id=$d.id
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
$actor='01a09d84-a309-7591-a790-e770fcb53dee'
New-Item -ItemType Directory -Path "$q\records","$q\.transport-owners","$prior\submissions",$base -Force|Out-Null
$manager="$PSScriptRoot\..\Manage-ProjectRoomMessage.ps1"
$s=Read-LtJson "$Package\pilot-status.json"
$peer=Publish-SingleStatus $s $d $manager $q
Refuse {Publish-SingleStatus $s $d $manager $q} 'Already exists'
Assert-QueuedStatus $peer $d
$owner=@{owner='low-token-officeassist';machine='OFFICEASSIST';generation='0.4.0';task_id=$actor;mode='Live';sid=$sid}
Write-LtJson "$q\.transport-owners\OFFICEASSIST.json" $owner
$set='39f94a58c21a8e3a852e17251e09649e2e89530d712e3c9650162efee4d4f57f'
$dest=@($s.destination,$s.source,@{task_id='01a07d59-9052-7623-a03c-f2b80b9116e0';project_room='Doc Scan';machine='OFFICEASSIST'})
Write-LtJson "$base\client.json" @{machine='OFFICEASSIST';registrations=$dest}
$rows=@();$entries=@()
foreach($h in Get-LtReservations){
    $r=Read-LtJson "$q\records\$id.json"
    $r.message_id=$h.message_id;$r.dispatch_id=$h.message_id;$r.max_attempts=3
    $r.destination.task_id=$h.task_id;$r.destination.project_room=$h.project_room
    $r.payload.pilot_id=$h.message_id
    $r.payload_hash=Get-LtPayloadHash $r
    $rows+=[ordered]@{message_id=$h.message_id;attempt_id=$h.attempt_id;payload_hash=$r.payload_hash;task_id=$h.task_id
        project_room=$h.project_room;machine='OFFICEASSIST';owner=$owner.owner;generation='0.4.0';disposition=$h.disposition}
    $j=[ordered]@{message_id=$h.message_id;dispatch_id=$h.message_id;attempt_id=$h.attempt_id;payload_hash=$r.payload_hash
        destination_task_id=$h.task_id;phase='planned';outcome=$null;submission_started_at_utc=$null;submission_completed_at_utc=$null;submission_evidence=$null}
    if($h.project_room -ceq 'Doc Scan'){
        $j.phase='submitted';$j.outcome='QueuedAwaitingReceipt'
        $j.submission_evidence=@{queue_acknowledged=$true;accepted=$false;submission_marker_present=$true}
        $r.state='Delivery Attempted';$r.attempt_count=1
        $r.attempts=@(@{attempt_id=$h.attempt_id;outcome='Pending';transport_owner=$owner.owner;transport_generation='0.4.0';completed_at_utc=$null})
        Write-LtJson (Get-LtSubmissionMarkerPath $prior $h.message_id $h.attempt_id) @{message_id=$h.message_id;attempt_id=$h.attempt_id;arguments=@('queue','--thread',$h.task_id,'--message',$r.payload_hash)}
    }
    $entries+=$j
    Write-LtJson "$q\records\$($h.message_id).json" $r
}
if($Scenario -eq 'Backlog'){
    $entries+=@(foreach($i in 1..10352){
        @{phase='closed';attempt_id="lt-closed-$i";message_id="test-history-$i";dispatch_id="test-history-$i"
          destination_task_id=$s.destination.task_id;payload_hash=$d.payload;outcome='NotClaimed'}
    })
    foreach($i in 1..303){
        $other=Read-LtJson "$q\records\$id.json"
        $other.message_id="test-waiting-$i";$other.dispatch_id=$other.message_id
        $other.payload.pilot_id=$other.message_id;$other.payload_hash=Get-LtPayloadHash $other
        Write-LtJson "$q\records\$($other.message_id).json" $other
    }
}
1..35|ForEach-Object {Write-LtJson "$prior\submissions\marker-$_.json" @{fixture=$_}}
Write-LtJson "$prior\journal.json" @{schema_version=2;machine='OFFICEASSIST';owner=$owner.owner;generation='0.4.0';sid=$sid;entries=$entries}
Write-LtJson "$prior\last-cli-result.json" @{message_id='other';attempt_id='old';thread_id='other'}
[IO.File]::WriteAllText("$prior\holds.json",([ordered]@{schema_version=1;holds=$rows}|ConvertTo-Json -Depth 6 -Compress))
$holds=(Get-FileHash "$prior\holds.json").Hash.ToLowerInvariant()
$d.previous=(Get-FileHash "$prior\last-cli-result.json").Hash
$d.entry=Get-LtVersion (Read-LtJson "$prior\journal.json").entries[0]
$d.record=Get-LtVersion (Read-LtJson "$q\records\$($rows[0].message_id).json")
$d.path="$root\fake.txt"
[IO.File]::WriteAllText($d.path,'never executable')
$d.cli=(Get-FileHash $d.path).Hash
$pin=Get-LtVersion $d
Write-LtJson "$prior\config.json" @{schema_version=1;release='0.4.15';state_directory=$prior;manifest_set_sha256=$set
   manager_path='';manager_bundle_sha256='';manager_sha256='';adapter_path='';adapter_sha256='';cli_path='';cli_sha256=''
   cli_package_full_name='';package_sha256='';manifest_directory='';dispatcher_task_id=$actor;expected_machine='OFFICEASSIST'
   expected_sid=$sid;owner=$owner.owner;generation='0.4.0';queue_path=$q;client_path="$base\client.json";destinations=$dest
   powershell_path="$PSHOME\powershell.exe";hold_register_sha256=$holds;max_tick_seconds=180;queued_receipt_warning_seconds=120;adapter_kind='CodexQueue'}
New-PilotTree "$Package\templates" $target $prior $d $pin
New-PrivateState $prior $state
Refuse {New-PilotTree "$Package\templates" $target $prior $d $pin} 'already exists'
$worker="$pkg\Invoke-LowTokenWorker.ps1"
$config="$pkg\config.json"
Refuse {& $worker -ConfigPath $config -Mode Live -MessageId $id} 'OutsidePilotWindow'
'PASS canonical synthetic hash, start window, private copy and repeat refusal'
# Substitute machine bindings only in the newly created local tree. The
# nonexecutable CLI fixture and local queue are mandatory even on test failure.
$bundle="$target\manager-bundle"
$fakeCli=@'
function Assert-LtOfficeCliPin($Config){if($Config.cli_path -notlike '*\fake.txt'){throw 'Test CLI only'}}
function Open-LtVerifiedCli($Pin){Assert-LtOfficeCliPin $Pin;@{file=[IO.MemoryStream]::new()}}
function Assert-Phase6Cli($Config,$Proof){Assert-LtOfficeCliPin $Config}
'@
foreach($file in Get-ChildItem -LiteralPath $target -Recurse -File -Filter '*.ps1'){
    $text=[IO.File]::ReadAllText($file.FullName)
    $text=$text.Replace('\\WES-VIDEOEDITOR\BYH-PRMessaging$',$q).Replace('S-1-5-21-2400897705-814644915-876046736-1010',$sid)
    $text=$text.Replace('62d75169b867bfd6d5c61b9e8f209fde972d7b5a6c47ea692f75d2e9cbaf3fea',$holds)
    switch($file.Name){
        'CliReview.ps1' {$text=$fakeCli}
        'Common.ps1' {
            $text=$text.Replace('function Assert-Phase6Disabled {','function Assert-Phase6Disabled { return;')
            if($phaseO){
                $text=$text.Replace('function Assert-Phase6Disabled { return;',@'
function Assert-Phase6Disabled {
    if($env:OA_TEST_ADAPTER -eq 'yes'){
        [IO.File]::AppendAllText("$env:TEMP\task-checks.txt",'x')
        if($env:OA_TEST_DRIFT -eq 'yes' -and [IO.File]::ReadAllText("$env:TEMP\task-checks.txt").Length -eq 3){throw 'PilotSchedulerActive'}
    }
    return;
'@)
            }
            $text=$text.Replace('C:\Program Files\WindowsApps\$name\app\resources\codex.exe',$d.path).Replace('EEC68E349BE489DAE916A63C8D63DED1E5ED4467D8938672F48FD8FCD3F47E57',$d.cli)
        }
        'Manager.Extensions.ps1' {$text=$text.Replace('$QueuePath.StartsWith(''\\'')','($QueuePath -ceq '''+$q+''')')}
        'Invoke-LowTokenWorker.ps1' {
            if($Scenario -in 'Timeout','OuterTimeout'){
                $text=$text -replace '(?m)^ +\$answer=Invoke-LtProcess .+$','        $answer=@{timed_out=$true;exit_code=$null;stdout="";stderr="ChildTimeout; submission may have happened"}'
                if($text.Contains('$answer=Invoke-LtProcess')){throw 'Missing timeout fixture'}
            }
            if($Scenario -in 'LateClaim','Deferred'){
                $stage=if($Scenario -eq 'LateClaim'){'Adapter'}else{'Claim'}
                $text=$text.Replace('$tickLeft=[math]::Floor($cfg.max_tick_seconds-$watch.Elapsed.TotalSeconds)',
                    ('$tickLeft=if($Stage -eq '''+$stage+'''){$required-1}else{[math]::Floor($cfg.max_tick_seconds-$watch.Elapsed.TotalSeconds)}'))
            }
            $text=$text.Replace("throw ('ManagerFailed: '+`$p.stderr)","Write-Warning `$p.stderr;throw ('ManagerFailed: '+`$p.stderr)").Replace('if(!$answer.timed_out -and','if($answer.stderr){Write-Warning $answer.stderr};if(!$answer.timed_out -and')
        }
        'Invoke-CodexQueueAdapter.ps1' {
            if($phaseO){
                $prefix='$env:OA_TEST_ADAPTER="yes";'
                if($Scenario -eq 'TaskDrift'){$prefix+='$env:OA_TEST_DRIFT="yes";'}
                if($Scenario -eq 'Slow'){$prefix+='Start-Sleep -Seconds 26;'}
                $text=$text.Replace('Assert-LtId $AttemptId',($prefix+'Assert-LtId $AttemptId'))
            }
            $text=$text.Replace("[Environment]::GetFolderPath('LocalApplicationData')","'$root'")
            $stub=@'
if($CliPath -notlike '*\fake.txt' -or $argv.Count -ne 5 -or $argv[2] -cne $ThreadId -or !$argv[4].Contains($PayloadHash)){throw 'Bad test submission'}
    New-LtCanarySubmissionMarker "$env:TEMP\one.json" @{attempt=$AttemptId;thread=$ThreadId;message=$argv[4]}
    $p=@{exit_code=0;timed_out=$false;stdout="Queued message 11111111-1111-4111-8111-111111111111 for thread $ThreadId.";stderr=''}
'@
            $text=$text.Replace('$p=Invoke-LtProcess $CliPath $argv $TimeoutSeconds',$stub)
            if($Scenario -eq 'Malformed'){$text=$text.Replace('Queued message 11111111','Unknown reply 11111111')}
            if($text.Contains('Invoke-LtProcess')){throw 'Real CLI reachable'}
        }
    }
    [IO.File]::WriteAllText($file.FullName,$text,[Text.UTF8Encoding]::new($true))
}
$cfg=Read-LtJson $config
if($phaseO){
    if(![IO.File]::ReadAllText($worker).Contains('Test-PilotBudget')){throw 'Phase 6O package required'}
    $cfg.max_tick_seconds=300
}
$cfg.adapter_sha256=(Get-FileHash $cfg.adapter_path).Hash
$cfg.manager_sha256=(Get-FileHash $cfg.manager_path).Hash
$cfg.manager_bundle_sha256=Get-LtManagerBundleHash $bundle
$cfg.package_sha256=Get-LtPackageHash $pkg
Write-LtJson $config $cfg
$env:BYH_PHASE6J=$pin
function Run-TestWorker {
    $answer=& $worker -Mode Live -MessageId $id -ConfigPath $config | ConvertFrom-Json
    $expected=switch($Scenario){
        'Deferred' {'DeferredBeforeClaim'}
        'LateClaim' {'ReconciliationRequired'}
        'OuterTimeout' {'ReconciliationRequired'}
        'Malformed' {'ReconciliationRequired'}
        'TaskDrift' {'ReconciliationRequired'}
        default {'TickComplete'}
    }
    if($answer.status -cne $expected){throw ($answer|ConvertTo-Json -Depth 5)}
    $answer
}
if($Scenario -eq 'Deferred'){
    $cfg.max_tick_seconds=180
    Write-LtJson $config $cfg
    $before=(Get-FileHash "$state\journal.json").Hash
    $early=& $worker -Mode Live -MessageId $id -ConfigPath $config|ConvertFrom-Json
    if($early.status -cne 'DeferredBeforePlan' -or $early.claim_attempts -or $early.adapter_attempts -or
        (Get-FileHash "$state\journal.json").Hash -cne $before){throw 'Early deferral failed'}
    $cfg.max_tick_seconds=300
    Write-LtJson $config $cfg
}
$first=Run-TestWorker
if($phaseO){
    $last=(Read-LtJson "$state\journal.json").entries[-1]
    $targetRecord=Read-LtJson "$q\records\$id.json"
    if($first.diagnostics.budget_Claim.required -ne 215){throw 'Missing reservation'}
    if($Scenario -eq 'Deferred'){
        if($first.claim_attempts -or $first.claims -or $first.adapter_attempts -or $first.submissions -or
           $last.phase -cne 'closed' -or $last.outcome -cne 'NotClaimed' -or $targetRecord.attempt_count -or
           $targetRecord.state -cne 'Queued' -or (Test-Path "$root\one.json")){throw 'Late deferral failed'}
        'PASS short tick and pre-claim deferral, queued with zero attempts'
        return
    }
    if($first.claim_attempts -ne 1 -or $first.claims -ne 1 -or $targetRecord.attempt_count -ne 1 -or
       $first.diagnostics.budget_Adapter.required -ne 70){throw 'Claim or adapter reservation drift'}
    if($Scenario -eq 'LateClaim'){
        if($first.adapter_attempts -or $first.submissions -or (Test-Path "$root\one.json") -or
           $last.phase -eq 'closed' -or $targetRecord.attempts[0].outcome -ne 'Pending'){throw 'Post-claim overrun'}
        'PASS post-claim overrun held for reconciliation without adapter launch'
        return
    }
    if($Scenario -eq 'Backlog'){
        if($first.diagnostics.inventory_count -ne 306 -or $first.journal_closed_skipped -ne 10352){throw 'Incomplete load'}
        "PASS 306 records, 10352 closed entries, worker elapsed $($first.elapsed_ms) ms"
    }
    if($Scenario -in 'Backlog','Slow','Malformed','TaskDrift'){
        if([IO.File]::ReadAllText("$root\task-checks.txt") -cne 'xxx'){throw 'Scheduler check count'}
        if($Scenario -eq 'TaskDrift'){
            if($first.submissions -or $first.adapter_attempts -ne 1 -or (Test-Path "$root\one.json") -or
               @(Get-ChildItem "$state\submissions").Count -ne 36){throw 'Scheduler drift allowed submission'}
            'PASS final scheduler drift prevented marker creation and simulated submission'
            return
        }
        if($Scenario -eq 'Slow' -and $first.elapsed_ms -lt 26000){throw 'Missing delay'}
    }
    if($Scenario -eq 'Malformed'){
        if($first.adapter_attempts -ne 1 -or $first.submissions -or $last.outcome -ne 'SubmissionUncertain' -or
           !$last.submission_evidence.submission_marker_present -or $last.submission_evidence.queue_acknowledged){throw 'Malformed acknowledgment'}
        'PASS unrecognized CLI reply, marker retained, no confirmed submission'
        return
    }
}
if($Scenario -ne 'Original' -and $first.adapter_attempts -ne 1){throw 'Attempt count'}
if($Scenario -in 'Timeout','OuterTimeout'){
    $e=(Read-LtJson "$state\journal.json").entries[-1]
    if($first.claims -ne 1 -or $first.submissions -ne 0 -or $e.outcome -cne 'SubmissionUncertain' -or
       !$e.submission_evidence.timed_out -or $e.submission_evidence.queue_acknowledged -or
       $e.submission_evidence.submission_marker_present -or (Test-Path "$root\one.json")){throw 'Timeout reporting failure'}
    'PASS one adapter attempt, zero acknowledged submissions, uncertainty retained'
    if(!$phaseO){& "$PSScriptRoot\Test-Phase6N.ps1" -FixtureRoot $root -Media "$Package\media"}
    if($phaseO -and $Diagnostic){& "$PSScriptRoot\Test-Phase6N.ps1" -FixtureRoot $root -Media "$Package\media" -Diagnostic $Diagnostic}
    return
}
if($first.submissions -ne 1 -or $first.claims -ne 1){throw ($first|ConvertTo-Json -Depth 4)}
$sent=Read-LtJson "$root\one.json"
if($sent.thread -cne $s.destination.task_id -or !$sent.message.Contains($id)){throw 'Wrong recipient'}
$recipient=@{ActorProjectRoom=$s.destination.project_room;ActorTaskId=$s.destination.task_id;MessageId=$id;QueuePath=$q}
& $manager -Action Accept @recipient | Out-Null
& $manager -Action StartProcessing @recipient | Out-Null
$result=@{pilot_id=$id;business_action_performed=$false}|ConvertTo-Json -Compress
$final=& $manager -Action Complete @recipient -ResultJson $result | ConvertFrom-Json
Assert-FinalStatus $final $d $sent.attempt
Refuse {Assert-QueuedStatus $final $d} 'already used'
$final.result.data.business_action_performed=$true
Refuse {Assert-FinalStatus $final $d $sent.attempt} 'Unverified'
$final.result.data.business_action_performed=$false
$final.receipt.task_id=$s.source.task_id
Refuse {Assert-FinalStatus $final $d $sent.attempt} 'Unverified'
$again=Run-TestWorker
if($again.claims -or $again.submissions -or (Read-LtJson "$state\journal.json").entries[-1].phase -cne 'closed'){throw 'Repeat or closure failure'}
if(@(Get-ChildItem "$prior\submissions").Count -ne 36 -or @(Get-ChildItem "$state\submissions").Count -ne 37){throw 'Marker count'}
'PASS local locked claim, adapter, one simulated submission, acceptance, processing, completion and replay refusal'
