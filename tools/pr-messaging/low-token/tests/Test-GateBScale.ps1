[CmdletBinding()]
param([string]$EvidenceDirectory,[switch]$Profile)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Test-LowTokenWorker.ps1" -LibraryOnly
. "$PSScriptRoot\HoldFixtures.ps1"
$original=$env:COMPUTERNAME
$source=Split-Path $release -Parent
$env:COMPUTERNAME='OFFICEASSIST'
function Replace-InFixture($path,$find,$replace){
    Assert-LtUnder $path $f.root
    $s=[IO.File]::ReadAllText($path)
    Assert ($s.Contains($find)) $find
    [IO.File]::WriteAllText($path,$s.Replace($find,$replace))
}
function Write-Data($path,$obj){[IO.File]::WriteAllText($path,($obj|ConvertTo-Json -Depth 30 -Compress))}
function New-Workload($eligible,$emptyPhase=''){
    $f=Fixture
    Initialize-HoldFixture $f conflict
    $set=Add-FixtureManifests $f
    $cfg=Read-LtJson $f.config
    $owner=Read-LtJson (Join-Path $f.queue '.transport-owner.json')
    $owner.mode='Live';Write-LtJson (Get-LtTransportOwnerPath $f.queue) $owner
    $seed=Record $f
    $seed.created_at_utc='2026-01-01T01:00:00Z';$seed.updated_at_utc=$seed.created_at_utc
    if(!$eligible){$seed.authorization.authorized_by='';$seed.payload_hash=Get-LtPayloadHash $seed}
    SaveRecord $f $seed
    $jp=Join-Path $f.state 'journal.json'
    $j=Read-LtJson $jp
    if(!$emptyPhase){$j.entries+=@(foreach($i in 1..10352){
        [ordered]@{message_id="history-$i";dispatch_id="history-$i";attempt_id="archived-$i";phase='closed';outcome='Delivered';destination_task_id=$f.task;payload_hash=('a'*64);adapter_release='0.4.13';submission_evidence=@{queue_acknowledged=$true};created_at_utc='2026-01-01T00:00:00Z'}
    })}
    Write-Data $jp $j
    $history=Get-LtVersion (Read-LtJson $jp).entries
    $records=Join-Path $f.queue 'records'
    if(!$emptyPhase){foreach($i in 1..997){
        $r=$seed|ConvertTo-Json -Depth 20|ConvertFrom-Json
        $r.message_id="fixture-$i";$r.dispatch_id=$r.message_id
        $r.created_at_utc='2026-02-01T02:00:00Z';$r.updated_at_utc=$r.created_at_utc
        $r.authorization.authorized_by='Wes'
        if($i -le 250){
            $row=$f.rows[$i%2];$r.destination.task_id=$row.task_id;$r.destination.project_room=$row.project_room
        }elseif($i -gt 370){$r.destination.machine='REMOTE-FIXTURE'}
        $r.payload_hash=Get-LtPayloadHash $r
        if($i -gt 250 -and $i -le 370){
            $r.state='Accepted'
            $r.receipt=@{message_id=$r.message_id;dispatch_id=$r.dispatch_id;payload_hash=$r.payload_hash;accepted_at_utc='2026-02-02T00:00:00Z';task_id=$f.task;machine=$env:COMPUTERNAME;project_room='Test Recipient'}
        }
        Write-Data (Join-Path $records ($r.message_id+'.json')) $r
    }}
    $root=Join-Path $f.root 'p';$pkg=Join-Path $root 'low-token'
    New-Item -ItemType Directory -Path $pkg -Force|Out-Null
    foreach($file in 'Common.ps1','Process.ps1','Canary.Guards.ps1','Invoke-LowTokenWorker.ps1','Invoke-ManagerCommand.ps1','Invoke-LowTokenWorkerHidden.vbs'){
        Copy-Item (Join-Path $release $file) $pkg
    }
    Copy-Item (Join-Path $source 'Message-Integrity.ps1') $root
    Copy-Item (Join-Path $f.root 'holds.json') $pkg
    $bundle=Install-LtManagerBundle $source $root
    # Only disposable copies use literal fixture paths. Never launch Codex.
    $mgr=$bundle.path;$bundleDir=Split-Path $mgr
    $relay=Join-Path $pkg 'Invoke-ManagerCommand.ps1'
    foreach($p in $relay,$mgr){Replace-InFixture $p '\\WES-VIDEOEDITOR\BYH-PRMessaging$' $f.queue}
    Replace-InFixture $mgr '$ErrorActionPreference = "Stop"' ('$ErrorActionPreference = "Stop";$FixtureRoot='''+$f.root+''';if($QueuePath -cne '''+$f.queue+'''){throw "WrongQueue"}')
    $stub='function Assert-LtOfficeCliPin {};function Open-LtVerifiedCli { @{file=[IO.MemoryStream]::new()} };function Assert-LtCurrentCli {}'
    foreach($path in (Join-Path $pkg 'CliReview.ps1'),(Join-Path $bundleDir 'low-token\installer\CliReview.ps1')){[IO.File]::WriteAllText($path,$stub)}
    $cfg.release='0.4.15';$cfg.max_tick_seconds=180;$cfg.manager_path=$mgr
    $cfg.adapter_kind='CodexQueue'
    $cfg|Add-Member cli_path 'fake';$cfg|Add-Member cli_sha256 ('a'*64)
    $fake=Join-Path $f.root 'FakeAdapter.ps1'
    Replace-InFixture $fake 'param([string]$FixtureRoot,' ('param([string]$LiveConfigPath,[string]$ExpectedWorkerConfigHash,[string]$DispatcherTaskId,[string]$PayloadHash,[string]$CliPath,[string]$ExpectedCliHash,[string]$TimeoutSeconds,[string]$FixtureRoot='''+$f.root+''',')
    $cfg.adapter_sha256=(Get-FileHash $fake).Hash
    $scriptPath=Join-Path $pkg 'Invoke-LowTokenWorker.ps1'
    if($Profile){
        Replace-InFixture $scriptPath '$jp=Join-Path' '$health.readStart=$watch.ElapsedMilliseconds;$jp=Join-Path'
        Replace-InFixture $scriptPath '        Assert-LtHoldEvidence' '        $health.readEnd=$watch.ElapsedMilliseconds;Assert-LtHoldEvidence'
        Replace-InFixture $scriptPath '        $keys=@{}' '        $health.holdEnd=$watch.ElapsedMilliseconds;$keys=@{}'
        Replace-InFixture $scriptPath '        foreach($entry in @($activeJournalEntries))' '        $health.validEnd=$watch.ElapsedMilliseconds;foreach($entry in @($activeJournalEntries))'
        Replace-InFixture $scriptPath '    foreach($r in @(Get-LtOrderedCandidates' '    $health.loopStart=$watch.ElapsedMilliseconds;$health.ck=0;$health.ckBytes=0;$health.ckMs=0;foreach($r in @(Get-LtOrderedCandidates'
        Replace-InFixture $scriptPath '        Save-LtCheckpoint' '        $ct=$watch.ElapsedMilliseconds;Save-LtCheckpoint;if($script:phase -eq "candidate_evaluation"){$health.ck++;$health.ckMs+=$watch.ElapsedMilliseconds-$ct;$health.ckBytes+=[IO.FileInfo]::new((Join-Path $cfg.state_directory "health.json")).Length}'
        Replace-InFixture $scriptPath '    $health.status=''Blocked''' '    $health.testError=$_.Exception.Message;$health.status=''Blocked'''
        Replace-InFixture $mgr 'if ($Action -eq "List") {' 'if ($Action -eq "List") {$lt=[Diagnostics.Stopwatch]::StartNew()'
        Replace-InFixture $mgr '    if (-not [string]::IsNullOrWhiteSpace($DestinationMachine))' '    [IO.File]::WriteAllText((Join-Path $FixtureRoot "read.ms"),[string]$lt.ElapsedMilliseconds);if (-not [string]::IsNullOrWhiteSpace($DestinationMachine))'
    }
    if($emptyPhase){
        $f.empty=Join-Path $records 'fixture-empty.json'
        if($emptyPhase -eq 'List'){[IO.File]::WriteAllText($f.empty,'')}
        else{
            # The record appears only once the worker has a plan and List has returned.
            Replace-InFixture $scriptPath '        $health.claim_attempts++' ('        [IO.File]::WriteAllText('''+$f.empty+''','''');$health.claim_attempts++')
        }
    }
    $cfg.manager_sha256=(Get-FileHash $mgr).Hash
    $cfg|Add-Member manager_bundle_sha256 (Get-LtManagerBundleHash $bundleDir)
    Install-LtManifestSnapshot $cfg $pkg $f.manifests $set
    $cfg.package_sha256=Get-LtPackageHash $pkg
    $f.config=Join-Path $pkg 'config.json';Write-LtJson $f.config $cfg
    $f.pkg=$pkg;$f.jp=$jp;$f.history=$history;$f.data=$records
    $f
}
function Measure-Tick($f){
    $vbs=Join-Path $f.pkg 'Invoke-LowTokenWorkerHidden.vbs'
    $scriptPath=Join-Path $f.pkg 'Invoke-LowTokenWorker.ps1'
    $argsLine=@($vbs,$ps,$scriptPath,$f.config,'Live')|ForEach-Object {ConvertTo-LtWindowsArgument $_}
    if($Profile){
        $inventory=Get-ChildItem $f.data -File | Measure-Object Length -Sum
        $cache=Join-Path $f.state 'integrity-cache.json'
        $cacheBytes=if(Test-Path $cache){(Get-Item $cache).Length}else{0}
    }
    $sw=[Diagnostics.Stopwatch]::StartNew()
    $proc=Start-Process -FilePath "$env:windir\System32\wscript.exe" -ArgumentList $argsLine -WindowStyle Hidden -PassThru
    $child=$null
    if($Profile){
        foreach($n in 1..8){
            $child=Get-CimInstance Win32_Process -Filter "ParentProcessId=$($proc.Id) AND Name='powershell.exe'"|Select-Object -First 1
            if($child -or $proc.HasExited){break}
            Start-Sleep -Milliseconds 200
        }
        if($child){$cp=Get-Process -Id $child.ProcessId; $null=$cp.Handle}
    }
    Assert ($proc.WaitForExit(190000)) 'Fixture did not exit'
    $h=Read-LtJson (Join-Path $f.state 'health.json')
    if($Profile){
        $list=$h.diagnostics.phases|Where-Object name -eq List
        $cand=$h.diagnostics.phases|Where-Object name -eq candidate_evaluation
        $recon=$h.diagnostics.phases|Where-Object name -eq journal_reconciliation
        $aux=@($f.client,(Join-Path $f.pkg 'holds.json'))+@($f.evidence|Where-Object {$_ -like '*\submissions\*'})
        $row=[ordered]@{root=$f.root;status=$h.status;error=$h.testError;launcher=$proc.Id;wall=$sw.ElapsedMilliseconds;child=$h.diagnostics.pid;elapsed=$h.elapsed_ms;list=$list.elapsed_ms;read_ms=[int](Get-Content (Join-Path $f.root 'read.ms'));files=$inventory.Count;bytes=$inventory.Sum;cacheBytes=$cacheBytes;returned=$h.diagnostics.inventory_count;journal=$recon.elapsed_ms;parse=$h.readEnd-$h.readStart;holds=$h.holdEnd-$h.readEnd;validation=$h.validEnd-$h.holdEnd;aux=(Get-Item $aux|Measure-Object Length -Sum).Sum;candidates=$h.candidates.Count;eval=$cand.elapsed_ms;checks=@($list.hash_checks,$recon.hash_checks,$cand.hash_checks);ck=$h.ck;ckMs=$h.ckMs;ckBytes=$h.ckBytes;calls=$h.claim_attempts;claims=$h.claims;subs=$h.submissions}
        if($child){$row.pidMatch=$child.ProcessId -eq $h.diagnostics.pid;$row.startLag=($child.CreationDate-$proc.StartTime).TotalMilliseconds;$row.endLag=($proc.ExitTime-$cp.ExitTime).TotalMilliseconds}
        Write-Host ($row|ConvertTo-Json -Compress)
    }
    Assert ($proc.ExitCode -eq 0 -and $h.status -eq 'TickComplete') $h.error
    $h
}
try{
    if(!$Profile){
        foreach($phase in 'List','claim_and_submission'){
            Check ('empty file stops '+$phase+' with filename and unchanged records'){
                $f=New-Workload $true $phase
                $before=@{}
                foreach($file in Get-ChildItem $f.data -File){$before[$file.FullName]=(Get-FileHash $file.FullName).Hash}
                $process=Invoke-LtProcess $ps @('-NoProfile','-ExecutionPolicy','Bypass','-File',(Join-Path $f.pkg 'Invoke-LowTokenWorker.ps1'),'-ConfigPath',$f.config,'-Mode','Live') 55
                Assert (!$process.timed_out -and !$process.exit_code) $process.stderr
                $h=Read-LtJson (Join-Path $f.state 'health.json')
                Assert ($h.status -ceq 'Blocked' -and $h.failure_phase -ceq $phase -and $h.error -ceq 'EmptyQueueRecord' -and $h.record_file -ceq 'fixture-empty.json') ($h|ConvertTo-Json -Depth 3 -Compress)
                Assert (!$h.claims -and !$h.submissions -and !(CountSubmissions $f) -and !$h.model_requests)
                Assert ($h.claim_attempts -eq [int]($phase -ne 'List'))
                Assert ((Get-Item $f.empty).Length -eq 0)
                foreach($p in $before.Keys){Assert ((Get-FileHash $p).Hash -ceq $before[$p])}
            }
        }
    }
    foreach($eligible in @($false,$true)){
        Check ("10354 journal entries, both permanent holds, eligible="+$eligible){
            $f=New-Workload $eligible
            $e=@{}
            foreach($p in $f.evidence){$e[$p]=(Get-FileHash $p).Hash}
            if($Profile){Write-Host ("journal bytes "+(Get-Item $f.jp).Length)}
            $h=Measure-Tick $f
            Assert ($h.diagnostics.inventory_count -eq 373 -and $h.candidates.Count -eq 252)
            Assert ($h.claims -eq [int]$eligible -and $h.submissions -eq $h.claims -and $h.claim_attempts -eq $h.claims)
            Assert (@($h.candidates|Where-Object reason -eq PersistentDestinationHold).Count -eq 251)
            if($eligible){
                $again=Measure-Tick $f
                Assert (!$again.claim_attempts -and !$again.submissions)
                $submitted=Read-LtJson (Get-ChildItem $f.root -Filter 'submission-*.json').FullName
                Assert ($submitted.message_id -ceq $f.id -and $submitted.thread_id -ceq $f.task -and $submitted.attempt_id -ceq (Record $f).attempts[0].attempt_id)
            }
            Assert ((CountSubmissions $f) -eq [int]$eligible)
            $j=Read-LtJson $f.jp
            Assert ($j.entries.Count -eq (10354+[int]$eligible) -and (Get-LtVersion $j.entries[0..10353]) -ceq $f.history)
            foreach($p in $e.Keys){Assert ((Get-FileHash $p).Hash -ceq $e[$p])}
            foreach($p in Get-ChildItem $f.data -Filter 'fixture-*.json'){Assert (!(Read-LtJson $p.FullName).attempt_count)}
        }
    }
}finally{$env:COMPUTERNAME=$original}
if(@($results|Where-Object {!$_.passed}).Count){exit 1}
