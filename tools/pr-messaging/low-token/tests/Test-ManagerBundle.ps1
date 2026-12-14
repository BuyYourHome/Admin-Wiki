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
    Install-LtManifestSnapshot $cfg $pkg $f.manifests $testPin
    $cfg.package_sha256=Get-LtPackageHash $pkg
    $path=Join-Path $pkg 'config.json';Write-LtJson $path $cfg
    [pscustomobject]@{root=$root;pkg=$pkg;cfg=$cfg;config=$path}
}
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
    $end=$installerText.IndexOf("if(`$Action -eq 'UpgradeLive')",$start)
    $block=[scriptblock]::Create($installerText.Substring($start,$end-$start))
    [string]$Action='RestorePrevious'
    $configPath=$current.config;$PreviousConfigPath=$previous.config
    $DispatcherTaskId=$f.source;$ExpectedMachine=$env:COMPUTERNAME;$task='isolated fixture task'
    $ownerPath=Join-Path $f.root 'restore-owner.json'
    Write-LtJson $ownerPath @{mode='Live';owner=$current.cfg.owner;generation=$current.cfg.generation;task_id=$f.source;sid=$current.cfg.expected_sid}
    function Assert-LtUnder($Path,$Root){Assert ([IO.Path]::GetFullPath($Path).StartsWith($f.root))}
    function Get-ScheduledTask($TaskName){[pscustomobject]@{Actions=[pscustomobject]@{config='current'}}}
    $fixtureCliPath=$previous.cfg.cli_path;$fixtureCliHash=$previous.cfg.cli_sha256
    function Assert-LtOfficeCliPin($cfg){Assert ($cfg.cli_path -ceq $fixtureCliPath -and $cfg.cli_sha256 -ceq $fixtureCliHash)}
    function Get-LtReviewedCli{[pscustomobject]@{path=$fixtureCliPath;sha256=$fixtureCliHash}}
    $script:restoreEnabled=$false;$script:restoreCalls=@();$script:restoreSetCount=0
    function Disable-ScheduledTask($TaskName){$script:restoreDisabled=$true;$script:restoreCalls+='Disable'}
    function Enable-ScheduledTask($TaskName){$script:restoreEnabled=$true;$script:restoreCalls+='Enable'}
    function Register-ScheduledTask{$script:restoreEnabled=$true;$script:restoreCalls+='Register'}
    function Start-ScheduledTask{$script:restoreCalls+='Start'}
    function Wait-LtWorkerTaskIdle($TaskName){$script:restoreWaited=$true}
    function New-LtWorkerTaskAction($Package,$WorkerConfig,$Mode){[pscustomobject]@{package=$Package;config=$WorkerConfig;mode=$Mode}}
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
