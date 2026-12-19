# Windows PowerShell 5.1. Only materialize the fixture subset of the reviewed Git tree.
$ErrorActionPreference='Stop'
$revision='9a70cca0fbe46718a99b995d8f913fafafd05882'
if($MyInvocation.InvocationName -eq '.' -or $PSVersionTable.PSVersion.Major -ne 5){throw 'Run in a new Windows PowerShell process'}
$repo=(& git -C $PSScriptRoot rev-parse --show-toplevel)
if($LASTEXITCODE -ne 0 -or !$repo){throw 'Git checkout required'}
Set-Location -LiteralPath $repo
$scratch=Join-Path (Get-Location).Path ('retire-'+[guid]::NewGuid().ToString('N')+'.tmp')
git check-ignore -q -- ([IO.Path]::GetFileName($scratch))
if($LASTEXITCODE -ne 0){throw 'Scratch must be ignored'}
New-Item -ItemType Directory -Path $scratch | Out-Null
$env:TEMP=$scratch
$env:TMP=$scratch
$base=Join-Path ([IO.Path]::GetTempPath()) ('retirement-'+[guid]::NewGuid().ToString('N'))
$pkg=Join-Path $base 'low-token'
New-Item -ItemType Directory -Path "$pkg\tests","$pkg\installer" -Force | Out-Null
$utf=[Text.UTF8Encoding]::new($true)
function Export-FixtureSource($name,$target){
    $lines=git show ("{0}:tools/pr-messaging/{1}" -f $revision,$name)
    if($LASTEXITCODE -ne 0 -or !$lines){throw "Missing source $name"}
    [IO.File]::WriteAllLines($target,$lines,$utf)
}
Export-FixtureSource 'Message-Integrity.ps1' "$base\Message-Integrity.ps1"
foreach($name in 'Common','Process','Invoke-LowTokenWorker','Invoke-ManagerCommand',
  'Manage-ProjectRoomMessage.Development','Canary.Guards','Manager.Extensions',
  'tests/Test-LowTokenWorker','tests/HoldFixtures','tests/FakeAdapter'){
    Export-FixtureSource "low-token/$name.ps1" "$pkg\$name.ps1"
}
function Replace-Once($path,$from,$to){
    $s=[IO.File]::ReadAllText($path)
    if($s.IndexOf($from) -lt 0 -or $s.IndexOf($from) -ne $s.LastIndexOf($from)){throw "Revision mismatch $from"}
    [IO.File]::WriteAllText($path,$s.Replace($from,$to),$utf)
}
# Same development CLI stub as the protected release's Test-PersistentHolds.
[IO.File]::WriteAllText("$pkg\installer\CliReview.ps1",'function Open-LtVerifiedCli { @{file=[IO.MemoryStream]::new()} };function Assert-LtCurrentCli {}',$utf)
$common="$pkg\Common.ps1"
$workerFile="$pkg\Invoke-LowTokenWorker.ps1"
$policy=@'
function Get-FixtureRetirement {
    $root=$env:RETIRE_TEST_ROOT
    if(!$root -or !$env:RETIRE_TEST_DIGEST){return}
    Assert-LtFixture $root @("$root\config.json")
    $c=Read-LtJson "$root\config.json"
    Assert-LtFixture $root @($c.queue_path,$c.state_directory,$c.adapter_path)
    if($c.fixture_root -cne $root -or $c.adapter_kind -cne 'Fixture' -or $c.release -cne '0.2.0' -or
       $c.validation_message_id -cne 'test-synthetic-001'){throw 'FixtureOnly'}
    $file="$root\decision.json"
    if((Get-FileHash -LiteralPath $file).Hash -cne $env:RETIRE_TEST_DIGEST){throw 'DecisionDrift'}
    $d=Read-LtJson $file
    $rows=@(Read-LtHolds $c $root)
    $row=$rows[0]
    if($d.kind -cne 'simulation-only' -or $row.disposition -cne 'claim outcome unknown' -or
       $d.register -cne $c.hold_register_sha256 -or $d.config -cne (Get-FileHash "$root\config.json").Hash){throw 'BindingDrift'}
    $j=Read-LtJson "$root\state\journal.json"
    $records=foreach($h in $rows){Read-LtJson "$root\queue\records\$($h.message_id).json"}
    Assert-LtHoldEvidence $c $rows $j $records
    $old=@($j.entries|Where-Object attempt_id -EQ $row.attempt_id)
    if($records[0].attempt_count -ne 0 -or (Get-LtVersion $records[0]) -cne $d.record -or
       (Get-LtVersion $old[0]) -cne $d.entry -or (Get-LtSubmissionConflict $c.state_directory $old[0])){throw 'EvidenceDrift'}
    $peer=Read-LtJson "$root\queue\records\test-synthetic-001.json"
    if($peer.message_id -cne $c.validation_message_id -or $peer.dispatch_id -cne $peer.message_id -or
       $peer.parent_message_id -or $peer.destination.task_id -cne $row.task_id -or
       $peer.destination.project_room -cne $row.project_room -or $peer.payload_hash -ceq $row.payload_hash -or
       $peer.payload_hash -cne $d.peer -or (Get-LtPayloadHash $peer) -cne $d.peer){throw 'PeerDrift'}
    return $row
}
function Test-RetiredPlan($Entry){
    if($Entry.phase -cne 'planned'){return $false}
    $row=Get-FixtureRetirement
    return ($row -and $row.attempt_id -ceq $Entry.attempt_id -and $row.message_id -ceq $Entry.message_id -and
        $Entry.destination_task_id -ceq $row.task_id -and (Get-LtVersion $Entry) -ceq (Read-LtJson "$env:RETIRE_TEST_ROOT\decision.json").entry)
}
'@
[IO.File]::AppendAllText($common,[Environment]::NewLine+$policy,[Text.Encoding]::UTF8)
Replace-Once $common 'if($h.task_id -ieq $Task -or $h.project_room -ieq $Room -or' @'
if($Id -ceq 'test-synthetic-001' -and $h.disposition -ceq 'claim outcome unknown' -and
          $h.task_id -ceq $Task -and (!$Room -or $Room -ceq $h.project_room) -and $Attempt -ine $h.attempt_id){
            $retired=Get-FixtureRetirement
            if($retired -and $h.payload_hash -ceq $retired.payload_hash -and $h.attempt_id -ceq $retired.attempt_id){continue}
        }
        if($h.task_id -ieq $Task -or $h.project_room -ieq $Room -or
'@
Replace-Once $common 'if($other.destination_task_id -ieq $Task -and' 'if(!(Test-RetiredPlan $other) -and $other.destination_task_id -ieq $Task -and'
Replace-Once $workerFile 'if($je.phase -ne ''closed''){[void]$outstandingTasks' 'if($je.phase -ne ''closed'' -and !(Test-RetiredPlan $je)){[void]$outstandingTasks'
Replace-Once $common '& $Config.manager_path -Action Get -MessageId $row.message_id' '& $Config.manager_path -FixtureRoot $Config.fixture_root -Action Get -MessageId $row.message_id'
$guard='. '''+$common.Replace("'","''")+''''
$guard+=[Environment]::NewLine+'Assert-LtAdapterHolds (Read-LtJson "$FixtureRoot\config.json") $FixtureRoot $MessageId $AttemptId $ThreadId'
Replace-Once "$pkg\tests\FakeAdapter.ps1" '# Each invocation' ($guard+[Environment]::NewLine+'# Each invocation')
. "$pkg\tests\Test-LowTokenWorker.ps1" -LibraryOnly
. "$pkg\tests\HoldFixtures.ps1"
$env:COMPUTERNAME='OFFICEASSIST'
$env:RETIRE_TEST_DIGEST=$null
foreach($fault in 'None','AfterAdapter'){
    $env:RETIRE_TEST_DIGEST=$null
    $f=Fixture
    Initialize-HoldFixture $f absent
    Add-FixtureManifests $f | Out-Null
    $env:RETIRE_TEST_ROOT=$f.root
    $row=$f.rows[0]
    $f.task=$row.task_id
    $peer=Record $f
    $peer.destination.task_id=$f.task
    $peer.destination.project_room=$row.project_room
    $peer.payload|Add-Member control 'unrelated'
    $peer.payload_hash=Get-LtPayloadHash $peer
    SaveRecord $f $peer
    $jp="$($f.state)\journal.json"
    $saved=Get-LtVersion (Read-LtJson $jp).entries
    $hashes=@{}
    foreach($p in $f.evidence){$hashes[$p]=(Get-FileHash $p).Hash}
    $cfg=Read-LtJson $f.config
    $decision="$($f.root)\decision.json"
    $held=Read-LtJson "$($f.queue)\records\$($row.message_id).json"
    $baseline=Tick $f
    Assert ($baseline.status -eq 'TickComplete' -and !$baseline.claims -and
      @($baseline.candidates|Where-Object reason -eq PersistentDestinationHold).Count -eq 1 -and $baseline.attention.Count -eq 2) ($baseline|ConvertTo-Json -Depth 4)
    Write-LtJson $decision @{kind='simulation-only';config=(Get-FileHash $f.config).Hash;register=$cfg.hold_register_sha256;
      record=(Get-LtVersion $held);entry=(Get-LtVersion (Read-LtJson $jp).entries[0]);peer=$peer.payload_hash}
    $env:RETIRE_TEST_DIGEST=(Get-FileHash $decision).Hash
    $holds=@(Read-LtHolds $cfg $f.root)
    Assert (Test-LtHeld $holds $row.message_id 'new-attempt' $row.task_id $row.project_room)
    Assert (Test-LtHeld $holds $f.id $row.attempt_id $row.task_id $row.project_room)
    Assert (Test-LtHeld $holds $f.id 'new-attempt' $holds[1].task_id $holds[1].project_room)
    Assert (Test-LtHeld $holds 'other-source' 'new-attempt' $row.task_id $row.project_room)
    if($fault -eq 'None'){
        $pin=$env:RETIRE_TEST_DIGEST
        $env:RETIRE_TEST_DIGEST='invalid'
        $blocked=Tick $f
        Assert ($blocked.status -eq 'Blocked' -and !$blocked.claims -and !(CountSubmissions $f)) 'Wrong decision accepted'
        $env:RETIRE_TEST_DIGEST=$pin
    }
    $first=Tick $f Validation $fault
    Assert ($first.claims -eq 1 -and $first.submissions -eq 1 -and (CountSubmissions $f) -eq 1) ($first|Select-Object status,claims,submissions,candidates,attention,error,failure_phase|ConvertTo-Json -Depth 5)
    $sent=Read-LtJson (Get-ChildItem $f.root -Filter 'submission-*.json').FullName
    $r=Record $f
    Assert ($sent.message_id -ceq $f.id -and $sent.thread_id -ceq $f.task -and $r.attempt_count -eq 1 -and $sent.attempt_id -ceq $r.attempts[0].attempt_id)
    if($fault -eq 'AfterAdapter'){
        Assert ($first.status -eq 'Blocked')
        $recovery=Tick $f
        Assert ((Record $f).state -eq 'Delivery Ambiguous' -and (CountSubmissions $f) -eq 1) ($recovery|ConvertTo-Json -Depth 5)
    }else{Assert ($first.status -eq 'TickComplete') ($first|Select-Object status,error,attention|ConvertTo-Json -Depth 5)}
    $argsForManager=@{FixtureRoot=$f.root;QueuePath=$f.queue;MessageId=$f.id;ActorTaskId=$f.task;ActorProjectRoom=$row.project_room}
    & $manager @argsForManager -Action Accept | Out-Null
    Assert ((Record $f).state -eq 'Accepted')
    & $manager @argsForManager -Action StartProcessing | Out-Null
    Assert ((Record $f).state -eq 'Processing')
    & $manager @argsForManager -Action Complete -ResultJson '{"fixture":true}' | Out-Null
    $end=Tick $f
    $final=Record $f
    Assert ($end.status -eq 'TickComplete' -and $final.state -eq 'Completed' -and $final.receipt -and $final.result -and
      $final.attempts[0].outcome -eq 'Delivered') ($end|ConvertTo-Json -Depth 6)
    $again=Tick $f
    Assert ($again.status -eq 'TickComplete' -and !$again.claims -and (CountSubmissions $f) -eq 1)
    $journal=Read-LtJson $jp
    Assert ($journal.entries.Count -eq 3 -and (Get-LtVersion $journal.entries[0..1]) -ceq $saved -and $journal.entries[2].phase -eq 'closed')
    foreach($p in $hashes.Keys){Assert ((Get-FileHash $p).Hash -ceq $hashes[$p]) $p}
    if($fault -eq 'AfterAdapter'){
        $late=Get-LtSubmissionMarkerPath $f.state $row.message_id $row.attempt_id
        Write-LtJson $late @{message_id=$row.message_id;attempt_id=$row.attempt_id}
        $blocked=Tick $f
        Assert ($blocked.status -eq 'Blocked' -and !$blocked.claims -and (CountSubmissions $f) -eq 1) 'Late evidence ignored'
    }
    Write-Output "PASS $fault one simulated submission, delivered and completed, both holds preserved"
}
