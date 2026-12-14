[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Test-LowTokenWorker.ps1" -LibraryOnly
$source=Split-Path $release -Parent
$f=Fixture
$checkout=Join-Path $f.root 'checkout'
Copy-Item -LiteralPath $source -Destination $checkout -Recurse
function Package([string]$Name){
    $root=Join-Path $f.root $Name;$pkg=Join-Path $root 'low-token'
    New-Item -ItemType Directory -Path $pkg -Force|Out-Null
    foreach($file in @('Common.ps1','Process.ps1','Canary.Guards.ps1','Invoke-LowTokenWorker.ps1','Invoke-CodexQueueAdapter.ps1','Invoke-ManagerCommand.ps1','Invoke-LowTokenWorkerHidden.vbs')){
        Copy-Item -LiteralPath (Join-Path $release $file) -Destination (Join-Path $pkg $file)
    }
    Copy-Item -LiteralPath (Join-Path $source 'Message-Integrity.ps1') -Destination (Join-Path $root 'Message-Integrity.ps1')
    $bundle=Install-LtManagerBundle $checkout $root
    $cfg=Read-LtJson $f.config;$cfg.release='0.4.14';$cfg.manager_path=$bundle.path
    $cfg.manager_sha256=(Get-FileHash $bundle.path).Hash
    $cfg|Add-Member manager_bundle_sha256 $bundle.sha256
    $cfg.adapter_path=Join-Path $pkg 'Invoke-CodexQueueAdapter.ps1';$cfg.adapter_sha256=(Get-FileHash $cfg.adapter_path).Hash
    # Harmless local executable placeholder: the test never executes this CLI.
    $cfg|Add-Member cli_path (Join-Path $f.root 'cli-fixture.exe')
    $cfg|Add-Member cli_sha256 ((Get-FileHash -LiteralPath $cfg.cli_path).Hash)
    $testPin=Get-LtSha256 ('test.json:'+(Get-FileHash (Join-Path $f.manifests 'test.json')).Hash)
    if($f.rows){$testPin=$allPin}
    Install-LtManifestSnapshot $cfg $pkg $f.manifests $testPin
    $cfg.package_sha256=Get-LtPackageHash $pkg
    $path=Join-Path $pkg 'config.json';Write-LtJson $path $cfg
    [pscustomobject]@{root=$root;pkg=$pkg;cfg=$cfg;config=$path}
}
[IO.File]::WriteAllText((Join-Path $f.root 'cli-fixture.exe'),'not an executable; never invoked')
# Local-only copy. Substitute the OS profile and queue constants, and replace
# process launch with a counter. The actual adapter checks and marker run.
$live=Package 'sandbox'
$ad=$live.cfg.adapter_path
$body=Get-Content -LiteralPath $ad -Raw
$body=$body.Replace("[Environment]::GetFolderPath('LocalApplicationData')",'$f.root')
$body=$body.Replace("'BuyYourHome\PRMessaging'","'sandbox'").Replace("'low-token\releases\0.4.14\low-token'","'low-token'")
$body=$body.Replace("'\\WES-VIDEOEDITOR\BYH-PRMessaging$'",'$f.queue')
$body=$body.Replace("(Join-Path `$base 'client.json')",'$f.client').Replace("(Join-Path `$base 'low-token\production')",'$f.state')
Assert (!$body.Contains('BYH-PRMessaging$'))
[IO.File]::WriteAllText($ad,$body)
[IO.File]::WriteAllText((Join-Path $live.pkg 'Process.ps1'),'function Invoke-LtProcess {$probe.calls++;throw "StubReached"}')
$cfg=$live.cfg
$cfg.adapter_kind='CodexQueue'
$cfg.adapter_sha256=(Get-FileHash $ad).Hash
$cfg.package_sha256=Get-LtPackageHash $live.pkg
$cfg.owner='low-token-'+$env:COMPUTERNAME.ToLowerInvariant()
$r=Record $f
$cfg|Add-Member destinations @($r.destination)
$r.attempts=@(@{attempt_id='live-test';outcome='Pending';transport_owner=$cfg.owner;transport_generation=$cfg.generation})
$r.attempt_count=1;$r.state='Delivery Attempted';SaveRecord $f $r
Write-LtJson $live.config $cfg
$entry=@{worker_config_sha256=(Get-FileHash $live.config).Hash;adapter_release=$cfg.release;phase='submission_started';message_id=$f.id;attempt_id='live-test';dispatch_id=$r.dispatch_id;payload_hash=$r.payload_hash;destination_task_id=$f.task;adapter_sha256=$cfg.adapter_sha256;submission_started_at_utc='2026-12-14T00:00:00Z';submission_evidence=$null;submission_completed_at_utc=$null;outcome=$null}
Write-LtJson (Join-Path $f.state 'journal.json') @{schema_version=2;owner=$cfg.owner;generation=$cfg.generation;sid=$cfg.expected_sid;machine=$env:COMPUTERNAME;entries=@($entry)}
$marker=Get-LtSubmissionMarkerPath $f.state $f.id 'live-test'
$probe=@{calls=0}
$cases=[ordered]@{
    legacy='BundledReleaseRequired';assisted='BundledReleaseRequired';redirect='LiveAdapterConfigPathMismatch'
    missing='WorkerConfigPinMissing';stale='WorkerConfigChanged';bundle='ManagerBundleIdentityMismatch'
    manifests='ManifestPinRequired';adapter='AdapterReleaseMismatch';mixed='AmbiguousAdapterMode'
    repinned='LiveAdapterJournalMismatch';valid='StubReached';repeat='LiveSubmissionAlreadyMarked'
}
foreach($fault in $cases.Keys){
    Check ('standalone Live adapter '+$fault){
        $c=$cfg|ConvertTo-Json -Depth 20|ConvertFrom-Json
        switch($fault){
            legacy {$c.release='0.4.13'}
            assisted {$c.release='0.3.0-assisted'}
            bundle {$c.manager_bundle_sha256=$null}
            manifests {$c.manifest_set_sha256=$null}
            adapter {$c.adapter_sha256='A'*64}
            repinned {$c.max_tick_seconds=170}
        }
        Write-LtJson $live.config $c
        $params=@{ThreadId=$f.task;DispatcherTaskId=$f.source;MessageId=$f.id;AttemptId='live-test';PayloadHash=$r.payload_hash;CliPath=$c.cli_path;ExpectedCliHash=$c.cli_sha256;LiveConfigPath=$live.config;ExpectedWorkerConfigHash=(Get-FileHash $live.config).Hash}
        switch($fault){
            redirect {$params.LiveConfigPath=$f.config}
            missing {$params.Remove('ExpectedWorkerConfigHash')}
            stale {$params.ExpectedWorkerConfigHash='B'*64}
            mixed {$params.CanaryConfigPath=$f.config}
        }
        $errorText=''
        try{& $ad @params|Out-Null}catch{$errorText=$_.Exception.Message}
        Assert ($errorText -ceq $cases[$fault]) $errorText
        if($fault -in @('valid','repeat')){Assert ((Test-Path $marker) -and $probe.calls -eq 1)}
        else{Assert (!(Test-Path $marker) -and !$probe.calls)}
    }
}
Check 'standalone Live adapter vetoes held peers before marker or process' {
    . "$PSScriptRoot\HoldFixtures.ps1"
    $originalMachine=$env:COMPUTERNAME
    try{
        $env:COMPUTERNAME='OFFICEASSIST'
        $f=Fixture;Initialize-HoldFixture $f conflict
        [IO.File]::WriteAllText((Join-Path $f.root 'cli-fixture.exe'),'never invoke')
        $allPin=Add-FixtureManifests $f
        $oa=Package 'sandbox'
        $cfg=$oa.cfg
        $ad=$cfg.adapter_path
        [IO.File]::WriteAllText($ad,$body)
        [IO.File]::WriteAllText((Join-Path $oa.pkg 'Process.ps1'),'function Invoke-LtProcess {$probe.calls++;@{timed_out=$false;exit_code=0;stdout=("Queued message 33333333-3333-4333-8333-333333333333 for thread "+$ThreadId+".");stderr=""}}')
        [IO.File]::WriteAllText((Join-Path $oa.pkg 'CliReview.ps1'),'function Assert-LtOfficeCliPin {}')
        Copy-Item (Join-Path $f.root 'holds.json') $oa.pkg
        $cfg.adapter_kind='CodexQueue'
        $cfg.adapter_sha256=(Get-FileHash $ad).Hash
        $cfg.package_sha256=Get-LtPackageHash $oa.pkg
        Write-LtJson $oa.config $cfg
        $probe=@{calls=0}
        foreach($row in $f.rows){
            $why=''
            try{
                & $ad -ThreadId $row.task_id -DispatcherTaskId $f.source -MessageId 'new-peer' -AttemptId 'test-peer' -PayloadHash $row.payload_hash -CliPath $cfg.cli_path -ExpectedCliHash $cfg.cli_sha256 -LiveConfigPath $oa.config -ExpectedWorkerConfigHash (Get-FileHash $oa.config).Hash|Out-Null
            }catch{$why=$_.Exception.Message}
            Assert ($why -ceq 'PersistentDestinationHold' -and !$probe.calls -and !(Test-Path (Get-LtSubmissionMarkerPath $f.state 'new-peer' 'test-peer'))) $why
        }
        $last=Join-Path $f.state 'last-cli-result.json'
        $original=(Get-FileHash $last).Hash
        $other=Record $f
        $other.attempts=@(@{attempt_id='oa-test';outcome='Pending';transport_owner=$cfg.owner;transport_generation=$cfg.generation})
        $other.attempt_count=1;$other.state='Delivery Attempted';SaveRecord $f $other
        $jpath=Join-Path $f.state 'journal.json'
        $j=Read-LtJson $jpath
        $j.entries+=@(@{worker_config_sha256=(Get-FileHash $oa.config).Hash;adapter_release=$cfg.release;phase='submission_started';message_id=$f.id;attempt_id='oa-test';dispatch_id=$other.dispatch_id;payload_hash=$other.payload_hash;destination_task_id=$f.task;adapter_sha256=$cfg.adapter_sha256;submission_started_at_utc='2026-12-14T00:00:00Z';submission_evidence=$null;submission_completed_at_utc=$null;outcome=$null})
        Write-LtJson $jpath $j
        $reply=& $ad -ThreadId $f.task -DispatcherTaskId $f.source -MessageId $f.id -AttemptId 'oa-test' -PayloadHash $other.payload_hash -CliPath $cfg.cli_path -ExpectedCliHash $cfg.cli_sha256 -LiveConfigPath $oa.config -ExpectedWorkerConfigHash (Get-FileHash $oa.config).Hash|ConvertFrom-Json
        Assert ($reply.submitted -and $probe.calls -eq 1 -and (Get-FileHash $last).Hash -ceq $original)
        Assert ((Read-LtJson (Join-Path $f.state 'cli-oa-test.json')).attempt_id -ceq 'oa-test')
    }finally{$env:COMPUTERNAME=$originalMachine}
}
$f=Fixture
[IO.File]::WriteAllText((Join-Path $f.root 'cli-fixture.exe'),'not an executable; never invoked')
$previous=Package 'previous';$current=Package 'current'
function List($p){
    & (Join-Path $p.pkg 'Invoke-ManagerCommand.ps1') -ManagerPath $p.cfg.manager_path -ExpectedManagerHash $p.cfg.manager_sha256 -ExpectedManagerBundleHash $p.cfg.manager_bundle_sha256 -Action List -QueuePath $f.queue|Out-String
}
function PausedTick($p){& (Join-Path $p.pkg 'Invoke-LowTokenWorker.ps1') -ConfigPath $p.config -Mode Paused|ConvertFrom-Json}
Check 'worker stops before List on damaged protected manifest' {
    $file=Join-Path $current.cfg.manifest_directory 'test.json'
    $saved=[IO.File]::ReadAllBytes($file)
    try{
        [IO.File]::AppendAllText($file,' ')
        $r=PausedTick $current
        Assert ($r.status -ceq 'Blocked' -and !$r.queue_reachable -and !$r.claims -and !$r.submissions)
    }finally{[IO.File]::WriteAllBytes($file,$saved)}
}
Check 'packaged manager ignores mutable checkout changes' {
    $before=List $current
    [IO.File]::WriteAllText((Join-Path $checkout 'Manage-ProjectRoomMessage.ps1'),"throw 'MUTABLE CHECKOUT EXECUTED'")
    [IO.File]::WriteAllText((Join-Path $checkout 'low-token\Manager.Extensions.ps1'),"throw 'MUTABLE DEPENDENCY EXECUTED'")
    Assert ((List $current) -ceq $before)
    Assert ((PausedTick $current).status -ceq 'Paused')
}
foreach($relative in @('Manage-ProjectRoomMessage.ps1','Message-Integrity.ps1','low-token\Common.ps1','low-token\Canary.Guards.ps1','low-token\Manager.Extensions.ps1','low-token\installer\CliReview.ps1')){
    foreach($fault in @('changed','missing')){
        Check ('installed bundle blocks before claims '+$relative+' '+$fault) {
            $path=Join-Path (Join-Path $current.root 'manager-bundle') $relative
            $bytes=[IO.File]::ReadAllBytes($path)
            try{
                if($fault -eq 'missing'){Remove-Item -LiteralPath $path}else{[IO.File]::AppendAllText($path,"`r`n# changed")}
                $r=& (Join-Path $current.pkg 'Invoke-LowTokenWorker.ps1') -ConfigPath $current.config -Mode Live|ConvertFrom-Json
                Assert ($r.status -ceq 'Blocked' -and $r.claims -eq 0 -and $r.submissions -eq 0 -and $r.queue_reachable -eq $false)
                $caught=$false;try{List $current|Out-Null}catch{$caught=$true};Assert $caught
            }finally{[IO.File]::WriteAllBytes($path,$bytes)}
        }
    }
}
Check 'rollback selects previous verified package and preserves runtime state' {
    $recordHash=(Get-FileHash (Join-Path $f.queue ('records\'+$f.id+'.json'))).Hash
    $before=List $previous
    $currentDependency=Join-Path $current.root 'manager-bundle\low-token\Manager.Extensions.ps1'
    [IO.File]::AppendAllText($currentDependency,"`r`n# damaged current bundle")
    $restored=Get-LtVerifiedPreviousPackage $previous.config $current.cfg
    Assert ($restored.manager_path -ceq $previous.cfg.manager_path)
    Assert ((List $previous) -ceq $before)
    Assert ((PausedTick $previous).status -ceq 'Paused')
    Assert ((Get-FileHash (Join-Path $f.queue ('records\'+$f.id+'.json'))).Hash -ceq $recordHash)
}
foreach($restoreFault in @($false,$true)){
Check ('RestorePrevious never enables scheduling failure='+$restoreFault) {
    $installerText=Get-Content -Raw -LiteralPath (Join-Path $release 'Install-LowTokenWorker.ps1')
    $start=$installerText.IndexOf("if(`$Action -eq 'RestorePrevious')")
    $end=$installerText.IndexOf("if(`$Action -in @('UpgradeLive','RecoverUpgrade'))",$start)
    $block=[scriptblock]::Create($installerText.Substring($start,$end-$start))
    [string]$Action='RestorePrevious'
    $configPath=$current.config;$PreviousConfigPath=$previous.config
    $DispatcherTaskId=$f.source;$ExpectedMachine=$env:COMPUTERNAME;$task='isolated fixture task'
    $ownerPath=Join-Path $f.root 'restore-owner.json'
    Write-LtJson $ownerPath @{mode='Live';owner=$current.cfg.owner;generation=$current.cfg.generation;task_id=$f.source;sid=$current.cfg.expected_sid}
    function Assert-LtUnder($Path,$Root){Assert ([IO.Path]::GetFullPath($Path).StartsWith($f.root))}
    $script:restoredMockAction=[pscustomobject]@{config='current';Execute='host';Arguments='current'}
    function Get-ScheduledTask($TaskName){[pscustomobject]@{Actions=$script:restoredMockAction;Settings=@{Enabled=$false};State='Disabled'}}
    $fixtureCliPath=$previous.cfg.cli_path;$fixtureCliHash=$previous.cfg.cli_sha256
    function Assert-LtOfficeCliPin($cfg){Assert ($cfg.cli_path -ceq $fixtureCliPath -and $cfg.cli_sha256 -ceq $fixtureCliHash)}
    function Get-LtReviewedCli{[pscustomobject]@{path=$fixtureCliPath;sha256=$fixtureCliHash}}
    $script:restoreEnabled=$false;$script:restoreCalls=@();$script:restoreSetCount=0
    function Disable-ScheduledTask($TaskName){$script:restoreDisabled=$true;$script:restoreCalls+='Disable'}
    function Enable-ScheduledTask($TaskName){$script:restoreEnabled=$true;$script:restoreCalls+='Enable'}
    function Register-ScheduledTask{$script:restoreEnabled=$true;$script:restoreCalls+='Register'}
    function Start-ScheduledTask{$script:restoreCalls+='Start'}
    function Wait-LtWorkerTaskIdle($TaskName){$script:restoreWaited=$true}
    function New-LtWorkerTaskAction($Package,$WorkerConfig,$Mode){[pscustomobject]@{package=$Package;config=$WorkerConfig;mode=$Mode;Execute='host';Arguments=$WorkerConfig}}
    function Set-ScheduledTask($TaskName,$Action){
        Assert ($Action -is [pscustomobject]);$script:restoreCalls+='SetAction';$script:restoreSetCount++
        if($restoreFault -and $script:restoreSetCount -eq 1){throw 'InjectedRestoreSwitchFailure'}
        $script:restoredMockAction=$Action
    }
    $restoreError=$null
    try{$answer=(& $block)|ConvertFrom-Json}catch{$restoreError=$_.Exception.Message}
    if($restoreFault){Assert ($restoreError -ceq 'InjectedRestoreSwitchFailure');Assert ($script:restoredMockAction.config -ceq 'current')}
    else{Assert (!$restoreError -and $answer.status -ceq 'PreviousPackageRestored');Assert ($script:restoredMockAction.config -ceq $previous.config -and $script:restoredMockAction.mode -ceq 'Live')}
    Assert ($script:restoreDisabled -and $script:restoreWaited -and !$script:restoreEnabled)
    Assert (@($script:restoreCalls|Where-Object {$_ -in @('Enable','Register','Start')}).Count -eq 0)
}
}
Check 'rollback rejects corrupt previous dependency' {
    [IO.File]::AppendAllText((Join-Path $previous.root 'manager-bundle\Message-Integrity.ps1'),"`r`n# damaged")
    $caught=$false;try{Get-LtVerifiedPreviousPackage $previous.config $current.cfg|Out-Null}catch{$caught=$true};Assert $caught
}
$summary=@{passed=@($results|Where-Object passed).Count;failed=@($results|Where-Object {!$_.passed}).Count;production_queue_accessed=$false;submissions=0}
$summary|ConvertTo-Json
if($summary.failed){exit 1}
