[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Test-LowTokenWorker.ps1" -LibraryOnly
. "$PSScriptRoot\HoldFixtures.ps1"
# Advance only the retry clock in disposable copies. Stub Store discovery
# and final CLI check for the development manager, never run a real CLI.
$oldMachine=$env:COMPUTERNAME
$clock=Join-Path ([IO.Path]::GetTempPath()) ('h'+[guid]::NewGuid().ToString('N'))
$pkg=Join-Path $clock 'low-token'
New-Item -ItemType Directory -Path (Join-Path $pkg 'installer') -Force|Out-Null
Copy-Item (Join-Path $release '..\Message-Integrity.ps1') $clock
foreach($file in @('Process.ps1','Invoke-LowTokenWorker.ps1','Invoke-ManagerCommand.ps1','Manage-ProjectRoomMessage.Development.ps1','Canary.Guards.ps1','Manager.Extensions.ps1')){
    Copy-Item (Join-Path $release $file) $pkg
}
$common=Get-Content -LiteralPath (Join-Path $release 'Common.ps1') -Raw
$needle='[DateTime]::UtcNow - [DateTime]::Parse($last.completed_at_utc)'
Assert ($common.Contains($needle))
$common=$common.Replace($needle,'[DateTime]::UtcNow.AddSeconds([int]$env:BYH_FIXTURE_OFFSET) - [DateTime]::Parse($last.completed_at_utc)')
[IO.File]::WriteAllText((Join-Path $pkg 'Common.ps1'),$common,[Text.UTF8Encoding]::new($true))
[IO.File]::WriteAllText((Join-Path $pkg 'installer\CliReview.ps1'),'function Open-LtVerifiedCli { @{file=[IO.MemoryStream]::new()} };function Assert-LtCurrentCli {}')
$release=$pkg
$worker=Join-Path $pkg 'Invoke-LowTokenWorker.ps1'
$manager=Join-Path $pkg 'Manage-ProjectRoomMessage.Development.ps1'
$saved=$env:BYH_FIXTURE_OFFSET
function Assert-Denied($f,$id,$att,$action,$reason){
    $a=ClaimArgs $f
    $r=Read-LtJson (Join-Path $f.queue ('records\'+$id+'.json'))
    $a.ExpectedConfigHash=Get-LtConfigHash (Read-LtJson $f.client) @(Get-ChildItem $f.manifests -File|ForEach-Object {Read-LtJson $_.FullName})
    $a.Mode='Live';$a.Action=$action;$a.MessageId=$id;$a.AttemptId=$att
    $a.ExpectedHash=$r.payload_hash;$a.ExpectedVersion=Get-LtVersion $r
    $a.TransportOwner='low-token-officeassist';$a.Generation='0.4.0'
    $a.WorkerConfigPath=$f.config;$a.ExpectedWorkerConfigHash=(Get-FileHash $f.config).Hash
    if($action -eq 'ReconcileAttempt'){$a.AttemptOutcome='NotDelivered'}
    $errorText=''
    try{& $manager @a|Out-Null}catch{$errorText=$_.Exception.Message}
    Assert ($errorText -ceq $reason) ("$action $id expected $reason got "+$errorText)
}
try{
    $env:COMPUTERNAME='OFFICEASSIST'
    foreach($variant in 'absent','pending','conflict'){
        Check ("persistence and independent progress "+$variant){
            $f=Fixture;Initialize-HoldFixture $f $variant
            Add-FixtureManifests $f|Out-Null
            $cfg=Read-LtJson $f.config
            $o=Read-LtJson (Join-Path $f.queue '.transport-owner.json')
            $o.mode='Live';Write-LtJson (Get-LtTransportOwnerPath $f.queue) $o
            $jp=Join-Path $f.state 'journal.json'
            $baseline=Get-LtVersion (Read-LtJson $jp).entries
            $before=@{}
            foreach($row in $f.rows){
                $peer=Record $f;$peer.message_id='peer-'+$row.task_id;$peer.dispatch_id=$peer.message_id
                $peer.destination.task_id=$row.task_id;$peer.destination.project_room=$row.project_room
                $peer.payload_hash=Get-LtPayloadHash $peer
                $p=Join-Path $f.queue ('records\'+$peer.message_id+'.json')
                Write-LtJson $p $peer;$f.evidence+=@($p)
            }
            foreach($p in $f.evidence){$before[$p]=(Get-FileHash $p).Hash}
            foreach($offset in 0,601,86400){
                $env:BYH_FIXTURE_OFFSET=[string]$offset
                $d=Tick $f Drain
                Assert ($d.status -eq 'DrainComplete') ($d|ConvertTo-Json -Compress -Depth 4)
                Assert (@($d.candidates|Where-Object {$_.message_id -like 'peer-*' -and $_.reason -eq 'PersistentDestinationHold'}).Count -eq 2)
                $h=Tick $f
                Assert ($h.status -ceq 'TickComplete' -and $h.claims -eq [int]($offset -eq 0) -and $h.submissions -eq $h.claims) ($h|ConvertTo-Json -Compress -Depth 5)
                Assert (@($h.attention|Where-Object reason -eq PersistentDestinationHold).Count -eq 2)
                foreach($row in $f.rows){
                    Assert-Denied $f $row.message_id $row.attempt_id ReconcileAttempt PersistentDestinationHold
                    Assert-Denied $f $row.message_id 'fresh-attempt' ConditionalClaim PersistentDestinationHold
                    Assert-Denied $f ('peer-'+$row.task_id) 'peer-attempt' ConditionalClaim PersistentDestinationHold
                    $why=''
                    try{Assert-LtAdapterHolds $cfg $f.root 'fresh-peer' 'new-attempt' $row.task_id.ToUpperInvariant()}catch{$why=$_.Exception.Message}
                    Assert ($why -ceq 'PersistentDestinationHold')
                }
                foreach($p in $before.Keys){Assert ((Get-FileHash $p).Hash -ceq $before[$p]) $p}
                $j=Read-LtJson $jp
                Assert ($j.entries.Count -eq 3 -and (Get-LtVersion $j.entries[0..1]) -ceq $baseline)
                Assert ((CountSubmissions $f) -eq 1)
                $s=Read-LtJson (Get-ChildItem $f.root -Filter 'submission-*.json').FullName
                $r=Record $f
                Assert ($r.attempt_count -eq 1 -and $s.message_id -ceq $f.id -and $s.thread_id -ceq $f.task -and $r.attempts[0].attempt_id -ceq $s.attempt_id)
            }
        }
    }
    foreach($phase in 'planned','claimed'){
        Check ("preserved unrelated CLI result isolates interrupted "+$phase){
            $f=Fixture;Initialize-HoldFixture $f conflict
            $cfg=Read-LtJson $f.config
            $dest='44444444-4444-4444-8444-444444444444'
            $fourth=Record $f
            $fourth.message_id='interrupted-other';$fourth.dispatch_id=$fourth.message_id
            $fourth.destination.task_id=$dest;$fourth.destination.project_room='Interrupted'
            $fourth.payload_hash=Get-LtPayloadHash $fourth
            $cfg.destinations+=@($fourth.destination)
            Write-LtJson $f.config $cfg
            $client=Read-LtJson $f.client
            $client.registrations+=@(@{task_id=$dest;project_room='Interrupted'})
            Write-LtJson $f.client $client
            $m=Read-LtJson (Join-Path $f.manifests 'test.json')
            $m.task_id=$dest;$m.project_room='Interrupted'
            Write-LtJson (Join-Path $f.manifests 'other.json') $m
            $peer=$fourth|ConvertTo-Json -Depth 30|ConvertFrom-Json
            $peer.message_id='interrupted-peer';$peer.dispatch_id=$peer.message_id
            $peerFile=Join-Path $f.queue 'records\interrupted-peer.json'
            Write-LtJson $peerFile $peer
            if($phase -ceq 'claimed'){
                $fourth.attempts=@(@{attempt_id='interrupted-id';transport_owner=$cfg.owner;transport_generation=$cfg.generation;outcome='Pending'})
                $fourth.state='Delivery Attempted';$fourth.attempt_count=1
            }
            $file=Join-Path $f.queue 'records\interrupted-other.json'
            Write-LtJson $file $fourth
            $o=Read-LtJson (Join-Path $f.queue '.transport-owner.json')
            $o.mode='Live';Write-LtJson (Get-LtTransportOwnerPath $f.queue) $o
            $jp=Join-Path $f.state 'journal.json'
            $j=Read-LtJson $jp
            $j.entries+=@(@{phase=$phase;claim_nonce_sha256=(Get-LtSha256 ([guid]::NewGuid().ToString('N')));message_id=$fourth.message_id;dispatch_id=$fourth.dispatch_id;destination_task_id=$dest;attempt_id='interrupted-id';payload_hash=$fourth.payload_hash;outcome=$null;submission_started_at_utc=$null;submission_completed_at_utc=$null;submission_evidence=$null})
            Write-LtJson $jp $j
            $before=Get-LtVersion (Read-LtJson $jp).entries
            $hashes=@{}
            foreach($p in @($file,$peerFile)+$f.evidence){$hashes[$p]=(Get-FileHash $p).Hash}
            foreach($offset in 0,86400){
                $env:BYH_FIXTURE_OFFSET=[string]$offset
                $d=Tick $f Drain
                Assert ($d.status -ceq 'DrainComplete' -and @($d.candidates|Where-Object {$_.message_id -ceq $peer.message_id -and $_.reason -ceq 'DestinationOutstanding'}).Count -eq 1)
                Assert-Denied $f $peer.message_id 'peer-attempt' ConditionalClaim DestinationOutstanding
                Assert-Denied $f $peer.message_id 'peer-attempt' conditionalclaim DestinationOutstanding
                $sameError=if($phase -ceq 'planned'){'UnprovenCurrentPlan'}else{'ClaimJournalMismatch'}
                Assert-Denied $f $fourth.message_id 'interrupted-id' CONDITIONALCLAIM $sameError
                $h=Tick $f
                Assert ($h.status -ceq 'TickComplete' -and @($h.attention|Where-Object reason -ceq SubmissionResultInconclusive).Count -eq 1) ($h|ConvertTo-Json -Depth 4 -Compress)
                Assert ((CountSubmissions $f) -eq 1 -and (Record $f).attempt_count -eq 1)
                Assert ((Get-LtVersion (Read-LtJson $jp).entries[0..2]) -ceq $before)
                foreach($p in $hashes.Keys){Assert ((Get-FileHash $p).Hash -ceq $hashes[$p]) $p}
            }
        }
    }
    Check 'legacy manager cannot reclassify or start reserved work' {
        $f=Fixture;Initialize-HoldFixture $f pending
        foreach($row in $f.rows){
            $file=Join-Path $f.queue ('records\'+$row.message_id+'.json')
            $before=(Get-FileHash $file).Hash
            foreach($action in 'StartAttempt','MarkAttempt','ReconcileProvenPreSubmissionFailure'){
                $why=''
                try{& $legacy -QueuePath $f.queue -Action $action -MessageId $row.message_id -AttemptId $row.attempt_id -AttemptOutcome NotDelivered|Out-Null}catch{$why=$_.Exception.Message}
                Assert ($why -ceq 'PersistentDestinationHold' -and (Get-FileHash $file).Hash -ceq $before) $why
            }
        }
    }
    $errors=@{marker='HoldMarkerMismatch';receipt='HoldCentralConflict';phase='HoldSubmissionConflict';missing='HoldRegisterMissing';damaged='HoldDigestMismatch';pin='HoldPinRequired';generation='HoldRegisterMismatch';hash='HoldJournalMismatch';expiry='HoldRegisterMismatch';identity='HoldRegisterMismatch';payload='HoldRecordMismatch'}
    foreach($fault in $errors.Keys){
        Check ("register blocks dispatch "+$fault){
            $f=Fixture;Initialize-HoldFixture $f
            $cfg=Read-LtJson $f.config;$reg=Join-Path $f.root 'holds.json'
            $o=Read-LtJson (Join-Path $f.queue '.transport-owner.json')
            $o.mode='Live';Write-LtJson (Get-LtTransportOwnerPath $f.queue) $o
            $data=Read-LtJson $reg
            switch($fault){
                marker {
                    $row=$f.rows[1]
                    Write-LtJson (Get-LtSubmissionMarkerPath $f.state $row.message_id $row.attempt_id) @{attempt_id='wrong'}
                }
                receipt {
                    $p=Join-Path $f.queue ('records\'+$data.holds[1].message_id+'.json')
                    $r=Read-LtJson $p;$r.receipt=@{invalid=$true};Write-LtJson $p $r
                }
                phase {
                    $p=Join-Path $f.state 'journal.json'
                    $j=Read-LtJson $p;$j.entries[1].phase='planned';Write-LtJson $p $j
                }
                missing {[IO.File]::Move($reg,$reg+'.saved')}
                damaged {[IO.File]::AppendAllText($reg,'!')}
                pin {$cfg.PSObject.Properties.Remove('hold_register_sha256')}
                generation {$data.holds[1].generation='other'}
                identity {$data.holds[0].attempt_id='wrong-id'}
                expiry {$data.holds[0]|Add-Member expires '2099-01-01'}
                hash {$data.holds[0].payload_hash='f'*64}
                payload {
                    $p=Join-Path $f.queue ('records\'+$data.holds[1].message_id+'.json')
                    $r=Read-LtJson $p;$r.payload.synthetic_test=$false;Write-LtJson $p $r
                }
            }
            if($fault -in @('generation','hash','expiry','identity')){
                [IO.File]::WriteAllText($reg,($data|ConvertTo-Json -Depth 5 -Compress))
                $cfg.hold_register_sha256=(Get-FileHash $reg).Hash.ToLowerInvariant()
            }
            Write-LtJson $f.config $cfg
            $jp=Join-Path $f.state 'journal.json';$before=(Get-FileHash $jp).Hash
            $h=Tick $f
            Assert ($h.status -ceq 'Blocked' -and $h.error -ceq $errors[$fault] -and !$h.claim_attempts) ($h|ConvertTo-Json -Depth 4 -Compress)
            Assert-Denied $f $f.id 'fresh-attempt' ConditionalClaim $errors[$fault]
            Assert ((Get-FileHash $jp).Hash -ceq $before -and !(CountSubmissions $f) -and !(Record $f).attempt_count)
        }
    }
}finally{$env:COMPUTERNAME=$oldMachine;$env:BYH_FIXTURE_OFFSET=$saved}
$summary=@{passed=@($results|Where-Object passed).Count;failed=@($results|Where-Object {!$_.passed}).Count}
$summary|ConvertTo-Json
if($summary.failed){exit 1}