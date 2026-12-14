[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Test-LowTokenWorker.ps1" -LibraryOnly

# Run the installed Live entry point against a local List-only fixture. The
# production relay refuses mutations outside its canonical share. No real CLI.
$originalMachine=$env:COMPUTERNAME
try{
    $env:COMPUTERNAME='OFFICEASSIST'
    foreach($fault in @('untrusted','missing','changed','unsigned','unregistered','not-store','trusted')){
        Check ('Office Store pin '+$fault) {
            $f=Fixture
            $pkg=Join-Path $f.root 'low-token'
            New-Item -ItemType Directory -Path $pkg|Out-Null
            foreach($file in @('Common.ps1','Process.ps1','Canary.Guards.ps1','Invoke-LowTokenWorker.ps1','Invoke-CodexQueueAdapter.ps1','Invoke-ManagerCommand.ps1','Invoke-LowTokenWorkerHidden.vbs')){
                Copy-Item -LiteralPath (Join-Path $release $file) -Destination $pkg
            }
            $source=Split-Path $release -Parent
            Copy-Item -LiteralPath (Join-Path $source 'Message-Integrity.ps1') -Destination $f.root
            $bundle=Install-LtManagerBundle $source $f.root
            $review=Join-Path $pkg 'CliReview.ps1'
            Copy-Item -LiteralPath (Join-Path $release 'installer\CliReview.ps1') -Destination $review
            $full='OpenAI.Codex_26.1111.2228.0_x64__2p2nqsd0c76g0'
            $dir=Join-Path 'C:\Program Files\WindowsApps' $full
            $storePath=Join-Path $dir 'app\resources\codex.exe'
            $publisher='CN=50BDFD77-8903-4850-9FFE-6E8522F64D5B'
            $package=[pscustomobject]@{Name='OpenAI.Codex';Publisher=$publisher;PackageFamilyName='OpenAI.Codex_2p2nqsd0c76g0';Architecture='X64';PackageFullName=$full;InstallLocation=$dir;Version='26.1111.2228.0';SignatureKind='Store'}
            if($fault -eq 'not-store'){$package.SignatureKind='Developer'}
            $binary=Join-Path $f.root 'fixture.bin'
            [IO.File]::WriteAllText($binary,'fixture only')
            $pin=(Get-FileHash $binary).Hash
            if($fault -eq 'changed'){[IO.File]::AppendAllText($binary,'drift')}
            $cfg=Read-LtJson $f.config
            $cfg.release='0.4.14';$cfg.manager_path=$bundle.path;$cfg.manager_sha256=(Get-FileHash $bundle.path).Hash
            $cfg|Add-Member manager_bundle_sha256 $bundle.sha256
            $cfg|Add-Member cli_path $storePath
            $cfg|Add-Member cli_package_full_name $full
            $cfg|Add-Member cli_sha256 $pin
            $cfg|Add-Member cli_trust_model 'RegisteredSignedOpenAICodexPackage'
            if($fault -eq 'untrusted'){$cfg.cli_trust_model='ReviewedLocalCodexBin'}
            $cfg|Add-Member destinations @((Record $f).destination)
            $set=Get-LtSha256 ('test.json:'+(Get-FileHash (Join-Path $f.manifests 'test.json')).Hash)
            Install-LtManifestSnapshot $cfg $pkg $f.manifests $set
            $version=Get-LtVersion (Record $f)
            # Scope mocks to the isolated review helper, leaving worker and relay I/O intact.
            $mock=@'
function Get-Command {throw 'UnexpectedPathLookup'}
function Get-AppxPackage {if($fault -ne 'unregistered'){$package}}
function Get-AppxPackageManifest {[pscustomobject]@{Package=@{Identity=@{Name='OpenAI.Codex';Publisher=$publisher;ProcessorArchitecture='x64';Version='26.1111.2228.0'}}}}
function Get-AuthenticodeSignature {[pscustomobject]@{Status=if($fault -eq 'unsigned'){'NotSigned'}else{'Valid'};SignerCertificate=@{Subject='CN="OpenAI OpCo, LLC", O="OpenAI OpCo, LLC", L=San Francisco, S=California, C=US'}}}
function Test-Path($LiteralPath){if($LiteralPath -cne $storePath){throw 'UnexpectedCliPath'};$fault -ne 'missing'}
function Get-Item {[pscustomobject]@{Name='codex.exe';Attributes=0}}
function Get-FileHash {Microsoft.PowerShell.Utility\Get-FileHash -LiteralPath $binary}
'@
            Add-Content -LiteralPath $review -Value $mock
            $cfg.package_sha256=Get-LtPackageHash $pkg;Write-LtJson $f.config $cfg
            if($fault -eq 'trusted'){ & { . $review; Assert-LtOfficeCliPin $cfg };return }
            $h=& (Join-Path $pkg 'Invoke-LowTokenWorker.ps1') -ConfigPath $f.config -Mode Live | ConvertFrom-Json
            $expected=@{untrusted='UntrustedCliPin';missing='CliExecutableMissing';changed='CliReleaseMismatch';unsigned='UnreviewedCliSignature';unregistered='CliExecutableMissing';'not-store'='UnreviewedCliStoreRegistration'}
            Assert ($h.status -eq 'Blocked' -and $h.error -ceq $expected[$fault]) ($h|ConvertTo-Json -Depth 5 -Compress)
            Assert ($h.candidates[0].reason -eq 'Eligible' -and !$h.claim_attempts -and !$h.claims -and !$h.submissions)
            Assert (@($h.diagnostics.manager_calls|Where-Object action -eq ConditionalClaim).Count -eq 0)
            Assert ((Get-LtVersion (Record $f)) -ceq $version -and (Record $f).attempt_count -eq 0 -and !(CountSubmissions $f))
        }
    }
}finally{$env:COMPUTERNAME=$originalMachine}

foreach($phase in @('planned','claimed')){
    foreach($case in @('marker','unreadable','record','journal','matching-result','overwritten-result','unreadable-result','consistent')){
        Check ("$phase recovery $case twice") {
            $f=Fixture
            $h=Tick $f Validation AfterClaim
            Assert ($h.error -eq 'InjectedAfterClaim')
            $jp=Join-Path $f.state 'journal.json'
            $j=Read-LtJson $jp;$entry=$j.entries[0];$entry.phase=$phase
            $marker=Get-LtSubmissionMarkerPath $f.state $f.id $entry.attempt_id
            $r=Record $f
            # Leave two attempts available so exhaustion cannot explain a hold.
            $r.max_attempts=3;$r.payload_hash=Get-LtPayloadHash $r
            $entry.payload_hash=$r.payload_hash;SaveRecord $f $r
            if($case -eq 'marker'){Write-LtJson $marker @{attempt_id=$entry.attempt_id;message_id=$f.id};$markerHash=(Get-FileHash $marker).Hash}
            if($case -eq 'unreadable'){[IO.File]::WriteAllText((Split-Path $marker -Parent),'inaccessible marker directory')}
            if($case -eq 'record'){$r.state='Queued';SaveRecord $f $r}
            if($case -eq 'journal'){$entry.submission_evidence=@{queue_acknowledged=$true}}
            if($case -like '*-result'){
                $last=Join-Path $f.state 'last-cli-result.json'
                $id=if($case -eq 'overwritten-result'){'different-attempt'}else{$entry.attempt_id}
                if($case -eq 'unreadable-result'){[IO.File]::WriteAllText($last,'{')}
                else{Write-LtJson $last @{message_id=$f.id;thread_id=$f.task;attempt_id=$id;submitted=$true;queue_message_id=[guid]::NewGuid().ToString()}}
                $digest=(Get-FileHash $last).Hash
            }
            if($case -eq 'consistent'){Write-LtJson ($marker+'.other') @{unrelated=$true}}
            Write-LtJson $jp $j
            $journalHash=(Get-FileHash $jp).Hash;$before=Get-LtVersion (Record $f)
            foreach($n in 1,2){
                $h=Tick $f;$after=Record $f
                Assert (!$h.claim_attempts -and !$h.claims -and !$h.submissions -and !(CountSubmissions $f))
                Assert ($after.attempt_count -eq 1 -and $after.attempts[0].attempt_id -ceq $entry.attempt_id)
                if($case -eq 'consistent'){
                    Assert ($h.status -eq 'TickComplete' -and $after.state -eq 'Queued' -and $after.attempts[0].outcome -eq 'NotDelivered') ($h|ConvertTo-Json -Compress)
                    Assert ((Read-LtJson $jp).entries[0].phase -eq 'closed')
                }else{
                    Assert ($h.status -eq 'Blocked' -and $after.attempts[0].outcome -eq 'Pending')
                    Assert ($after.max_attempts -eq 3 -and (Test-LtDestinationOutstanding $after))
                    $reason=Test-LtRecord $after (Read-LtJson $f.client) @((Read-LtJson (Join-Path $f.manifests 'test.json'))) $env:COMPUTERNAME Live '' @($after)
                    Assert ($reason -in @('PendingAttempt','StateNotEligible')) $reason
                    Assert ((Get-LtVersion $after) -ceq $before -and (Get-FileHash $jp).Hash -ceq $journalHash)
                    if($case -like '*-result'){Assert ((Get-FileHash $last).Hash -ceq $digest)}
                    if($case -eq 'marker'){Assert ((Get-FileHash $marker).Hash -ceq $markerHash)}
                }
            }
        }
    }
}
Check 'recovery refuses concurrent record change under lock' {
    $f=Fixture;$a=ClaimArgs $f;Claim $f|Out-Null;$r=Record $f
    $a.Action='ReconcileAttempt';$a.ExpectedVersion=Get-LtVersion $r;$a.AttemptOutcome='NotDelivered'
    $r.updated_at_utc='2026-10-01T00:00:00Z';SaveRecord $f $r
    try{& $manager @a|Out-Null;throw 'stale recovery accepted'}catch{Assert ($_.Exception.Message -ceq 'RecoveryRecordChanged') $_.Exception.Message}
    Assert ((Record $f).attempts[0].outcome -eq 'Pending')
}
$summary=@{passed=@($results|Where-Object passed).Count;failed=@($results|Where-Object {!$_.passed}).Count}
$summary|ConvertTo-Json
if($summary.failed){exit 1}
