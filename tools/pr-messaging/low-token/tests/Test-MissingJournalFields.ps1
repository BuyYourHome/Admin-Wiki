[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Test-LowTokenWorker.ps1" -LibraryOnly
$fields=@('outcome','submission_started_at_utc','submission_completed_at_utc','submission_evidence')

# Isolate the retry clock in a temporary copy. No change to production time,
# the retry interval, or any evidence timestamp between recovery ticks.
$clockRoot=Join-Path ([IO.Path]::GetTempPath()) ('retry-clock-'+[guid]::NewGuid().ToString('N'))
$pkg=Join-Path $clockRoot 'low-token'
New-Item -ItemType Directory -Path $pkg -Force|Out-Null
Copy-Item (Join-Path $release '..\Message-Integrity.ps1') $clockRoot
foreach($file in @('Process.ps1','Invoke-LowTokenWorker.ps1','Invoke-ManagerCommand.ps1','Manage-ProjectRoomMessage.Development.ps1','Canary.Guards.ps1','Manager.Extensions.ps1')){
    Copy-Item (Join-Path $release $file) $pkg
}
$common=Get-Content -LiteralPath (Join-Path $release 'Common.ps1') -Raw
$needle='[DateTime]::UtcNow - [DateTime]::Parse($last.completed_at_utc)'
Assert ($common.Contains($needle))
$common=$common.Replace($needle,'[DateTime]::UtcNow.AddSeconds([int]$env:BYH_FIXTURE_OFFSET) - [DateTime]::Parse($last.completed_at_utc)')
[IO.File]::WriteAllText((Join-Path $pkg 'Common.ps1'),$common,[Text.UTF8Encoding]::new($true))
. (Join-Path $pkg 'Common.ps1')
$release=$pkg
$worker=Join-Path $pkg 'Invoke-LowTokenWorker.ps1'
$manager=Join-Path $pkg 'Manage-ProjectRoomMessage.Development.ps1'
$saved=$env:BYH_FIXTURE_OFFSET
try{
    foreach($phase in @('planned','claimed')){
        foreach($field in $fields){
            Check "$phase missing $field holds past retry delay" {
                $env:BYH_FIXTURE_OFFSET='0'
                $f=Fixture
                $h=Tick $f Validation AfterClaim
                Assert ($h.error -ceq 'InjectedAfterClaim') $h.error
                $jp=Join-Path $f.state 'journal.json'
                $j=Read-LtJson $jp;$entry=$j.entries[0];$entry.phase=$phase
                $r=Record $f;$r.max_attempts=3;$r.payload_hash=Get-LtPayloadHash $r
                SaveRecord $f $r;$entry.payload_hash=$r.payload_hash
                foreach($key in $fields){Assert ($null -ne $entry.PSObject.Properties[$key] -and $null -eq $entry.$key)}
                $entry.PSObject.Properties.Remove($field)
                Write-LtJson $jp $j
                $hash=(Get-FileHash $jp).Hash;$version=Get-LtVersion (Record $f)
                $a=ClaimArgs $f $entry.attempt_id
                $a.Action='ReconcileAttempt';$a.AttemptOutcome='NotDelivered'
                $a.WorkerConfigPath=$f.config;$a.ExpectedWorkerConfigHash=(Get-FileHash $f.config).Hash
                # A separate in-memory requeued control proves the clock crosses
                # the real Live eligibility threshold with budget remaining.
                $control=Record $f;$control.state='Queued';$control.attempts[0].outcome='NotDelivered'
                $control.attempts[0].completed_at_utc=[DateTime]::UtcNow.ToString('o')
                $client=Read-LtJson $f.client;$ms=@(Read-LtJson (Join-Path $f.manifests 'test.json'))
                foreach($offset in 0,901){
                    $env:BYH_FIXTURE_OFFSET=[string]$offset
                    $expected=if($offset){'Eligible'}else{'RetryDelay'}
                    $reason=Test-LtRecord $control $client $ms $env:COMPUTERNAME Live '' @($control)
                    Assert ($reason -ceq $expected) ("clock control: "+$reason)
                    $h=Tick $f
                    Assert ($h.status -ceq 'Blocked' -and $h.error -ceq 'JournalSubmissionEvidenceMissing') ($h|ConvertTo-Json -Compress)
                    Assert (!$h.claim_attempts -and !$h.claims -and !$h.submissions -and !(CountSubmissions $f))
                    try{& $manager @a|Out-Null;throw 'manager accepted incomplete journal'}
                    catch{Assert ($_.Exception.Message -ceq 'JournalSubmissionEvidenceMissing') $_.Exception.Message}
                    $after=Record $f
                    Assert ((Get-LtVersion $after) -ceq $version -and (Get-FileHash $jp).Hash -ceq $hash)
                    Assert ($after.state -ceq 'Delivery Attempted' -and $after.attempt_count -eq 1 -and $after.attempts[0].outcome -ceq 'Pending')
                    Assert (Test-LtDestinationOutstanding $after)
                    Assert ((Test-LtRecord $after $client $ms $env:COMPUTERNAME Live '' @($after)) -ceq 'StateNotEligible')
                }
            }
        }
    }
    Check 'false, zero and empty strings are never explicit nulls' {
        $f=Fixture
        $e=[pscustomobject]@{message_id=$f.id;attempt_id='probe-001';phase='claimed';outcome=$null;submission_started_at_utc=$null;submission_completed_at_utc=$null;submission_evidence=$null}
        Assert ($null -eq (Get-LtSubmissionConflict $f.state $e))
        foreach($field in $fields){
            foreach($value in @($false,0,'')){
                $e.$field=$value
                Assert ((Get-LtSubmissionConflict $f.state $e) -ceq 'JournalSubmissionEvidenceConflict')
            }
            $e.$field=$null
        }
    }
}finally{$env:BYH_FIXTURE_OFFSET=$saved}
$summary=@{passed=@($results|Where-Object passed).Count;failed=@($results|Where-Object {!$_.passed}).Count}
$summary|ConvertTo-Json
if($summary.failed){exit 1}
