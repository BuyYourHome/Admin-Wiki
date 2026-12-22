# Exercises the real 0.4.15 transition block using the completed 0803bcf5
# package just created by the historical OA success fixture. No partial recovery.
function Test-NextRelease($case){
    $priorRoot=$root
    $priorPkg=$pkg
    $priorAction=$script:fixtureAction
    $parent=Split-Path $root
    $root=Join-Path $parent '0.4.15'
    $release='0.4.15'
    $pkg=Join-Path $root 'low-token'
    $configPath=Join-Path $pkg 'config.json'
    $nextAction=New-LtWorkerTaskAction $pkg $configPath Live
    $ExpectedOwnerGeneration=$installed.generation
    $ExpectedConfigSha256=(Get-FileHash (Join-Path $priorPkg 'config.json')).Hash
    $saved=@{}
    foreach($p in $evidence.Keys){$saved[$p]=$evidence[$p]}
    foreach($item in (Get-ChildItem $priorRoot -Recurse -File)){$saved[$item.FullName]=(Get-FileHash $item.FullName).Hash}
    $ip=Join-Path $parent '0.4.14.upgrading.json'
    $saved[$ip]=(Get-FileHash $ip).Hash
    $lockFile=Join-Path $state 'worker.lock'
    Assert (Test-Path $lockFile)
    $script:operations.Clear()
    function Assert-LtOfficeCliPin($cfg){
        Assert ($cfg.cli_path -ceq $newCli -and $cfg.cli_sha256 -ceq $reviewedHash)
    }
    function Assert-Preserved($expected){
        Assert-LtDisabledAction $task $expected
        foreach($p in $saved.Keys){Assert ((Get-FileHash $p).Hash -ceq $saved[$p]) $p}
        Assert (@(Read-LtHolds $installed $priorPkg).Count -eq 2)
        Assert (!$script:fixtureStarts -and !$script:fixtureEnabled -and !(CountSubmissions $f))
        Assert (!@($script:operations|Where-Object {$_.enabled -or $_.operation -in 'Enable','Register','Start'}).Count)
    }
    $ReviewedFiles=$ReviewedFiles.Clone()
    foreach($key in @($ReviewedFiles.Keys)){
        $path=$key -replace '^manager-bundle\\',''
        if($path -eq 'low-token\CliReview.ps1'){$path='low-token\installer\CliReview.ps1'}
        $ReviewedFiles[$key]=(Get-FileHash (Join-Path $codeSource $path)).Hash
    }
    $lt=Join-Path $codeSource 'low-token'
    $text=Get-Content (Join-Path $lt 'Install-LowTokenWorker.ps1') -Raw
    $start=$text.IndexOf("if("+[char]36+"Action -in @('UpgradeLive','RecoverUpgrade'))")
    $end=$text.IndexOf("if("+[char]36+"Action -eq 'Rollback')",$start)
    Assert ($start -gt 0 -and $end -gt $start)
    $code=$text.Substring($start,$end-$start).Replace('$PSScriptRoot',("'"+$lt+"'"))
    function Run-Transition($body){
        Set-StrictMode -Version 2
        & ([scriptblock]::Create($body))
    }
    $Action='UpgradeLive'
    $InspectStoreUpdate=$false
    $ApproveStoreUpdate=$false
    $ExpectedOldCliSha256=$ReplacementSha256=$ApprovedCliVersion=$ApprovedFileIdentity=''
    if($case -like 'store-*'){
        # Scope the WindowsApps root and version command to synthetic data.
        # Keep the file handle, file ID, hashes and package checks real.
        $code=$code.Replace('C:\Program Files\WindowsApps',$appsRoot)
        $reviewText=[IO.File]::ReadAllText((Join-Path $lt 'installer\CliReview.ps1')).Replace('C:\Program Files\WindowsApps',$appsRoot)
        $reviewText=$reviewText.Replace('& $path --version 2>&1','Invoke-FixtureVersion').Replace('$evidence.version_exit_code=$LASTEXITCODE','$evidence.version_exit_code=0')
        Assert (!$reviewText.Contains('& $path --version'))
        . ([scriptblock]::Create($reviewText))
        $full='OpenAI.Codex_26.1212.2500.0_x64__2p2nqsd0c76g0'
        $publisher='CN=50BDFD77-8903-4850-9FFE-6E8522F64D5B'
        $dir=Join-Path $appsRoot $full
        $binary=Join-Path $dir 'app\resources\codex.exe'
        New-Item -ItemType Directory -Path (Split-Path $binary) -Force|Out-Null
        [IO.File]::WriteAllText($binary,'synthetic replacement')
        $registration=[pscustomobject]@{Name='OpenAI.Codex';Publisher=$publisher;PackageFamilyName='OpenAI.Codex_2p2nqsd0c76g0'
            Architecture='X64';PackageFullName=$full;Version='26.1212.2500.0';InstallLocation=$dir;SignatureKind='Store';Status='Ok'}
        function Get-AppxPackage {
            if($case -eq 'store-postswitch' -and $script:fixtureAction.config -ceq $configPath){$registration.Status='Changed'}
            $registration
        }
        function Get-AppxPackageManifest {[pscustomobject]@{Package=@{Identity=@{Name='OpenAI.Codex';Publisher=$publisher;ProcessorArchitecture='x64';Version=$registration.Version}}}}
        function Get-AuthenticodeSignature {[pscustomobject]@{Status='Valid';SignerCertificate=@{Subject='CN="OpenAI OpCo, LLC", O="OpenAI OpCo, LLC", L=San Francisco, S=California, C=US'}}}
        function Invoke-FixtureVersion {
            $denied=$false
            try{[IO.File]::OpenWrite($binary).Dispose()}catch{$denied=$_.Exception.GetBaseException() -is [IO.IOException]}
            Assert $denied 'Unprotected version probe'
            if($case -eq 'store-drift'){$registration.PackageFullName='OpenAI.Codex_26.1213.1.0_x64__2p2nqsd0c76g0'}
            'codex-cli 1.0.0-fixture'
        }
        $ExpectedOldCliSha256=$reviewedHash
        $ReplacementSha256=(Get-FileHash $binary).Hash
        $InspectStoreUpdate=$true
        $why=switch($case){
            'store-sid' {'StoreWorkerSidMismatch'}
            'store-baseline' {$ExpectedOldCliSha256='0'*64;'StoreBaselineMismatch'}
            'store-drift' {'CliRegistrationChanged'}
            'store-unapproved' {$InspectStoreUpdate=$false;'StoreTransitionNotAuthorized'}
            'store-hash' {$ReplacementSha256='F'*64;'CliReleaseMismatch'}
        }
        $err=''
        try{$inspected=Run-Transition $code|ConvertFrom-Json}catch{$err=$_.Exception.Message}
        Assert-Preserved $priorAction
        Assert (!(Test-Path $root) -and !(Test-Path (Join-Path $parent '0.4.15.upgrading.json')))
        [IO.File]::OpenWrite($binary).Dispose()
        if($why){Assert ($err -ceq $why) ("Expected $why got $err");return}
        Assert (!$err -and $inspected.status -ceq 'InspectedOnly' -and !$inspected.approved) $err
        Assert ($inspected.proposal.sha256 -ceq $ReplacementSha256 -and $inspected.proposal.path -ceq $binary)
        $ApprovedFileIdentity=$inspected.proposal.identity
        $ApprovedCliVersion=$inspected.proposal.version
        $InspectStoreUpdate=$false
        $ApproveStoreUpdate=$true
        if($case -in 'store-later','store-identity','store-version','store-reappeared','store-postswitch'){
            $why=switch($case){
                'store-later' {$registration.PackageFullName='OpenAI.Codex_26.1213.1.0_x64__2p2nqsd0c76g0';$registration.InstallLocation=Join-Path $appsRoot $registration.PackageFullName;'CliRegistrationChanged'}
                'store-identity' {[IO.File]::Move($binary,($binary+'.previous'));[IO.File]::Copy(($binary+'.previous'),$binary);'StoreApprovalIdentityMismatch'}
                'store-reappeared' {
                    New-Item -ItemType Directory -Path (Split-Path $installed.cli_path) -Force|Out-Null
                    [IO.File]::WriteAllText($installed.cli_path,'old CLI returned')
                    'OldCliStillPresent'
                }
                'store-postswitch' {'CliRegistrationChanged'}
                'store-version' {$ApprovedCliVersion='codex-cli 0.0.1';'StoreApprovalMismatch'}
            }
            try{Run-Transition $code|Out-Null}catch{$err=$_.Exception.Message}
            Assert ($err -ceq $why) ("Expected $why got $err")
            Assert-Preserved $priorAction
            if($case -eq 'store-postswitch'){
                Assert (!(Test-Path (Join-Path $root 'upgrade-verified.json')))
                Assert (@($script:operations|Where-Object operation -eq SetAction).Count -eq 2)
            }else{Assert (!(Test-Path $root))}
            [IO.File]::OpenWrite($binary).Dispose()
            return
        }
        if($case -eq 'store-interrupted'){$case='after'}
    }
    if($case -in 'unexpected','busy','draining','unverified','collision','no-intent'){
        $expected='UnexpectedUpgradeTarget'
        $held=$null
        if($case -eq 'no-intent'){$Action='recoverupgrade';$expected='UpgradeIntentMissing'}
        if($case -eq 'unexpected'){
            New-Item -ItemType Directory -Path $root|Out-Null
            $sentinel=Join-Path $root 'unknown.txt'
            [IO.File]::WriteAllText($sentinel,'keep')
        }
        if($case -eq 'unverified'){$ExpectedConfigSha256='0'*64;$expected='SourceVerificationMismatch'}
        if($case -eq 'draining'){$scenario='idle-failure';$expected='InjectedIdleFailure'}
        if($case -in 'busy','collision'){
            if($case -eq 'collision'){$lockFile=Join-Path $parent '0.4.15.upgrade.lock'}
            $held=[IO.File]::Open($lockFile,'OpenOrCreate','ReadWrite','None')
        }
        $err=$null
        try{Run-Transition $code|Out-Null}catch{$err=$_}finally{if($held){$held.Dispose()}}
        if($held){Assert ($err.Exception.GetBaseException() -is [IO.IOException])}else{Assert ($err.Exception.Message -ceq $expected) $err.Exception.Message}
        if($case -eq 'unexpected'){Assert ([IO.File]::ReadAllText($sentinel) -ceq 'keep')}else{Assert (!(Test-Path $root))}
        Assert-Preserved $priorAction
        return
    }
    if($case -in 'before','after','copy','tamper'){
        $cut=switch($case){
            'after' {'                Assert-LtDisabledAction $task $taskAction'}
            'copy' {'                Install-LtManagerBundle '}
            default {'                    Set-ScheduledTask -TaskName $task -Action $taskAction'}
        }
        $offset=$code.IndexOf($cut)
        Assert ($offset -gt 0)
        Assert ((Run-Transition ($code.Insert($offset,"return 'cut'"+[char]10))) -ceq 'cut')
        Assert (!(Test-Path (Join-Path $root 'upgrade-verified.json')))
        if($case -eq 'after'){Assert-Preserved $nextAction}else{Assert-Preserved $priorAction}
        $Action='RecoverUpgrade'
        if($case -eq 'tamper'){
            [IO.File]::AppendAllText((Join-Path $pkg 'Invoke-LowTokenWorker.ps1'),'#tamper')
            $err=''
            try{Run-Transition $code|Out-Null}catch{$err=$_.Exception.Message}
            Assert ($err -like 'InstalledReleaseMismatch*') $err
            Assert-Preserved $priorAction
            return
        }
    }
    if($case -in 'wrong-action','wrong-state'){
        $scenario=$case
        $err=''
        try{Run-Transition $code|Out-Null}catch{$err=$_.Exception.Message}
        $why=if($case -eq 'wrong-action'){'LiveTaskActionMismatch'}else{'LiveTaskNotDisabled'}
        Assert ($err -ceq $why) $err
        Assert (!(Test-Path (Join-Path $root 'upgrade-verified.json')))
        Assert-Preserved $priorAction
        return
    }
    $result=Run-Transition $code|ConvertFrom-Json
    Assert ($result.status -ceq 'LiveUpgraded' -and !$result.task_enabled -and $result.resume_requires_authorization)
    Assert-Preserved $nextAction
    Assert (@($script:operations|Where-Object operation -eq SetAction).Count -eq 1)
    $new=Read-LtJson $configPath
    if($ApproveStoreUpdate){
        Assert ($new.cli_path -ceq $binary -and $new.cli_sha256 -ceq $ReplacementSha256 -and $new.cli_package_full_name -ceq $full)
        Assert ($installed.cli_path -ceq $newCli -and $installed.cli_sha256 -ceq $ExpectedOldCliSha256)
        [IO.File]::OpenWrite($binary).Dispose()
    }
    Assert ($new.release -ceq '0.4.15' -and $new.state_directory -ceq $state -and $new.generation -ceq $installed.generation)
    Assert ($new.manifest_set_sha256 -ceq $ReviewedSet -and $new.hold_register_sha256 -ceq $ExpectedHoldSha256)
    Assert (@(Read-LtHolds $new $pkg).Count -eq 2)
    Assert-LtInstalledMedia $root $ReviewedFiles
    Assert-LtManagerBundle $new $pkg
    Assert ((Read-LtJson (Join-Path $root 'upgrade-verified.json')).config_sha256 -ceq (Get-FileHash $configPath).Hash)
}
