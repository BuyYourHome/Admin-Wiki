[CmdletBinding()]
param([switch]$GateOnly,[switch]$NextOnly,[switch]$StoreOnly)
. "$PSScriptRoot\NextReleaseFixture.ps1"
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Test-LowTokenWorker.ps1" -LibraryOnly
. "$PSScriptRoot\HoldFixtures.ps1"
$actualMachine=$env:COMPUTERNAME
$codeSource=Split-Path $release -Parent
# The 0.4.13 transition belongs to the historical 0.4.14 installer only.
$installerText=(& git -C $release show '0803bcf575423ce1ae7e6acf438a57f78020ad8a:tools/pr-messaging/low-token/Install-LowTokenWorker.ps1') -join [char]10
Assert ($LASTEXITCODE -eq 0) 'Historical installer unavailable'
$blockStart=$installerText.IndexOf("if(`$Action -in @('UpgradeLive','RecoverUpgrade'))")
$blockEnd=$installerText.IndexOf("if(`$Action -eq 'Rollback')",$blockStart)
$guardStart=$installerText.IndexOf('if(($RecoverB0Partial -or $ExpectedPriorIntentSha256)')
$guardEnd=$installerText.IndexOf("if("+[char]36+"Action -eq 'RefreshManifests'){",$guardStart)
Assert ($guardStart -gt 0 -and $guardEnd -gt $guardStart)
$upgradeBlock=$installerText.Substring($guardStart,$guardEnd-$guardStart)+$installerText.Substring($blockStart,$blockEnd-$blockStart)
$script:transitionEvidence=@()
Check 'strict first hash preserves existing counters and snapshot across load' {
    $f=Fixture;$record=Record $f
    Set-StrictMode -Version 2
    Assert ($PSVersionTable.PSVersion.Major -eq 5 -and $PSVersionTable.PSVersion.Minor -eq 1)
    Assert (Get-PrMessageHashEvidence $record).valid
    $script:PrHashMetrics=@{calls=9;calculations=8;cache_hits=1;elapsed_ms=5.0}
    try{
        Start-PrIntegritySnapshot
        Assert (Get-PrMessageHashEvidence $record).valid
        . (Join-Path $codeSource 'Message-Integrity.ps1')
        Assert (Get-PrMessageHashEvidence $record).valid
        Assert ($script:PrHashMetrics.calls -eq 11 -and $script:PrHashMetrics.calculations -eq 9 -and
            $script:PrHashMetrics.cache_hits -eq 2 -and $script:PrHashMetrics.elapsed_ms -ge 5)
        $record.payload.synthetic_test=$false
        Assert (!(Get-PrMessageHashEvidence $record).valid)
    }finally{Stop-PrIntegritySnapshot;$script:PrHashMetrics=$null}
}
$nextCases=@('store-success','store-unapproved','store-drift','store-interrupted','store-baseline','store-hash','store-later','store-identity','store-version','store-reappeared','store-sid','store-postswitch','success','before','after','copy','unexpected','tamper','busy','draining','unverified','collision','no-intent','wrong-action','wrong-state')|ForEach-Object {'next-'+$_}
foreach($scenario in $nextCases+@('gate-a','gate-restart','oa-success','interrupted-oa','success','bundle-failure','post-action-failure','idle-failure','interrupted-copy','interrupted-switch','wrong-action','wrong-state','restore-failure')){
    if($StoreOnly -and $scenario -notlike 'next-store-*'){continue}
    if($GateOnly -and $scenario -notlike 'gate-*'){continue}
    $next=$scenario -like 'next-*'
    if($NextOnly -and !$next){continue}
    $label=if($next){'verified disabled 0.4.14 to 0.4.15 '}else{'first 0.4.13 upgrade has no trigger window '}
    Check ($label+$scenario) {
        if($next){$nextCase=$scenario.Substring(5)}
        if($next){$scenario='oa-success'}
        $gate=$scenario -like 'gate-*'
        $office=$scenario -in @('gate-restart','gate-a','oa-success','interrupted-oa')
        $env:COMPUTERNAME=if($office){'OFFICEASSIST'}else{$actualMachine}
        $f=Fixture
        $isStore=$next -and $nextCase -like 'store-*'
        if($isStore){$f.source='01a09d84-a309-7591-a790-e770fcb53dee'}
        $checkout=Join-Path $f.root 'changed-checkout'
        if($gate -or $next){
            # This specific b0 recovery is pinned to historical Gate A media.
            # Keep testing the installer guard against those exact bytes.
            $media=Join-Path $f.root 'gate.zip'
            git -C (Split-Path (Split-Path $codeSource -Parent) -Parent) archive --format=zip --output=$media '0803bcf575423ce1ae7e6acf438a57f78020ad8a:tools/pr-messaging' '*.ps1' '*.vbs' ':(exclude)**/tests/**'
            Assert ($LASTEXITCODE -eq 0) 'Gate A media unavailable'
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            [IO.Compression.ZipFile]::ExtractToDirectory($media,$checkout)
        }else{
            Copy-Item -LiteralPath $codeSource -Destination $checkout -Recurse
        }
        if(!$gate -and !$next){[IO.File]::AppendAllText((Join-Path $checkout 'low-token\Manager.Extensions.ps1'),"`r`n# checkout changed before upgrade")}
        $oldRoot=Join-Path $f.root 'BuyYourHome\PRMessaging\low-token\releases\0.4.13'
        $oldPkg=Join-Path $oldRoot 'low-token'
        New-Item -ItemType Directory -Path $oldPkg -Force|Out-Null
        $files=@('Common.ps1','Process.ps1','Canary.Guards.ps1','Invoke-LowTokenWorker.ps1','Invoke-CodexQueueAdapter.ps1','Invoke-ManagerCommand.ps1','Invoke-LowTokenWorkerHidden.vbs')
        # Materialize real 0.4.13 code; all runtime data and identities are synthetic.
        foreach($relative in @('Message-Integrity.ps1')+@($files|ForEach-Object{'low-token/'+$_})){
            $text=(& git -C (Split-Path (Split-Path $codeSource -Parent) -Parent) show ('ea6601a4c7b0936b9e815ffe06039e4faad3d615:tools/pr-messaging/'+$relative)) -join "`r`n"
            if($LASTEXITCODE){throw 'LegacyFixtureSourceMissing'}
            [IO.File]::WriteAllText((Join-Path $oldRoot $relative),$text,[Text.UTF8Encoding]::new($false))
        }
        if($office){
            Initialize-HoldFixture $f conflict
            $ExpectedHoldSha256=(Read-LtJson $f.config).hold_register_sha256
            Copy-Item (Join-Path $f.root 'holds.json') (Join-Path $checkout 'low-token')
        }
        $old=Read-LtJson $f.config;$old.release='0.4.13'
        if($next){$old.adapter_kind='CodexQueue';$old.dispatcher_task_id=$f.source}
        if($office){$old.PSObject.Properties.Remove('hold_register_sha256')}
        $old.manager_path=Join-Path $checkout 'Manage-ProjectRoomMessage.ps1';$old.manager_sha256=(Get-FileHash $old.manager_path).Hash
        $old|Add-Member cli_path (Join-Path $f.root 'missing-old-codex.exe')
        $old|Add-Member cli_sha256 ('A'*64)
        $old.package_sha256=Get-LtPackageHash $oldPkg
        $oldConfigPath=Join-Path $oldPkg 'config.json';Write-LtJson $oldConfigPath $old
        $ownerPath=Join-Path $f.root 'owner.json'
        Write-LtJson $ownerPath @{owner=$old.owner;generation=$old.generation;mode='Live';machine=$env:COMPUTERNAME;task_id=$f.source;sid=$old.expected_sid}
        $recordPath=Join-Path $f.queue ('records\'+$f.id+'.json')
        $r=Read-LtJson $recordPath;$r.state='Delivery Attempted';$r.attempt_count=1
        $r.attempts=@(@{attempt_id='original-uncertain';outcome='Pending'})
        Write-LtJson $recordPath $r
        $journalPath=Join-Path $f.state 'journal.json';$markerPath=Join-Path $f.state 'original-marker.json'
        if(!$office){Write-LtJson $journalPath @{entries=@(@{attempt_id='original-uncertain';phase='unresolved'})}}
        Write-LtJson $markerPath @{attempt_id='original-uncertain';submitted=$true}
        $evidence=@{};foreach($path in @($recordPath,$journalPath,$markerPath,$oldConfigPath,$ownerPath)){$evidence[$path]=(Get-FileHash $path).Hash}
        if($office){foreach($p in $f.evidence){$evidence[$p]=(Get-FileHash $p).Hash}}
        $newCli=Join-Path $f.root 'current-reviewed-cli.exe';[IO.File]::WriteAllText($newCli,'fixture only; never execute')
        $reviewedHash=(Get-FileHash $newCli).Hash
        $trust='fixture-review';$oldFull='fixture'
        if($isStore){
            $appsRoot=Join-Path $f.root 'apps'
            $trust='RegisteredSignedOpenAICodexPackage'
            $oldFull='OpenAI.Codex_26.1209.5187.0_x64__2p2nqsd0c76g0'
            $newCli=Join-Path $appsRoot ($oldFull+'\app\resources\codex.exe')
            Assert (!(Test-Path $newCli))
        }
        $script:operations=[System.Collections.Generic.List[object]]::new()
        $script:fixtureEnabled=$false;$script:fixtureStarts=0;$script:fixtureStructureReads=0
        $script:fixtureAction=[pscustomobject]@{config=$oldConfigPath;WorkingDirectory='';Execute='host';Arguments=$oldConfigPath}
        function Record-TaskOperation($Operation){
            $script:operations.Add([pscustomobject]@{operation=$Operation;enabled=$script:fixtureEnabled})
            if($script:fixtureEnabled){$script:fixtureStarts++}
        }
        function Get-ScheduledTask($TaskName){[pscustomobject]@{Principal=@{UserId=if($isStore -and $nextCase -eq 'store-sid'){'S-1-5-18'}else{$old.expected_sid}};Actions=$script:fixtureAction;State=$(if($scenario -eq 'wrong-state' -and $script:fixtureAction.config -ceq $configPath){'Ready'}else{'Disabled'});Settings=[pscustomobject]@{Enabled=$script:fixtureEnabled}}}
        function Get-LtTaskStructure($ScheduledTask){
            $script:fixtureStructureReads++
            if($scenario -in @('post-action-failure','restore-failure') -and $script:fixtureStructureReads -eq 2){throw 'InjectedPostActionFailure'}
            @{triggers='same';principal='same';settings='same'}
        }
        function Get-LtReviewedCli{[pscustomobject]@{path=$newCli;sha256=$reviewedHash;trust_model=$trust;package_full_name=$oldFull;version_output='fixture'}}
        function Disable-ScheduledTask($TaskName){$script:fixtureEnabled=$false;Record-TaskOperation 'Disable'}
        function Enable-ScheduledTask($TaskName){$script:fixtureEnabled=$true;Record-TaskOperation 'Enable'}
        function Register-ScheduledTask($TaskName,$Action,$Settings){
            $script:fixtureEnabled=if($Settings){[bool]$Settings.Enabled}else{$true};Record-TaskOperation 'Register'
        }
        function Set-ScheduledTask($TaskName,$Action){
            if($scenario -eq 'restore-failure' -and $Action.config -ceq $oldConfigPath){throw 'InjectedRestoreFailure'}
            if($scenario -ne 'wrong-action'){$script:fixtureAction=$Action}
            Record-TaskOperation 'SetAction'
        }
        function Start-ScheduledTask($TaskName){$script:fixtureStarts++;Record-TaskOperation 'Start'}
        function Wait-LtWorkerTaskIdle($TaskName){Record-TaskOperation 'WaitIdle';if($scenario -ceq 'idle-failure'){throw 'InjectedIdleFailure'}}
        function New-LtWorkerTaskAction($Package,$WorkerConfig,$Mode){[pscustomobject]@{config=$WorkerConfig;WorkingDirectory='';mode=$Mode;Execute='host';Arguments=$WorkerConfig}}
        $installBundleBody=${function:Install-LtManagerBundle}
        function Install-LtManagerBundle($Source,$ReleaseRoot){
            if($scenario -ceq 'bundle-failure'){throw 'InjectedBundleFailure'}
            & $installBundleBody $Source $ReleaseRoot
        }
        $media=$f.manifests
        $ReviewedSet=Get-LtSha256 ('test.json:'+(Get-FileHash (Join-Path $media 'test.json')).Hash)
        if($office){$ReviewedSet=Add-FixtureManifests $f}
        $ReviewedFiles=@{}
        foreach($file in $files){$ReviewedFiles["low-token\$file"]=(Get-FileHash (Join-Path $checkout "low-token\$file")).Hash}
        $ReviewedFiles['Message-Integrity.ps1']=(Get-FileHash (Join-Path $checkout 'Message-Integrity.ps1')).Hash
        $ReviewedFiles['low-token\CliReview.ps1']=(Get-FileHash (Join-Path $checkout 'low-token\installer\CliReview.ps1')).Hash
        foreach($file in 'Manage-ProjectRoomMessage.ps1','Message-Integrity.ps1','low-token\Common.ps1','low-token\Canary.Guards.ps1','low-token\Manager.Extensions.ps1','low-token\installer\CliReview.ps1'){
            $ReviewedFiles["manager-bundle\$file"]=(Get-FileHash (Join-Path $checkout $file)).Hash
        }
        # ACL integration is covered in Test-ReleaseMedia. This mock enforces containment.
        $mockRoot=$f.root
        function Assert-TrustedPath($path){Assert-LtUnder $path $mockRoot}
        $savedLocalAppData=$env:LOCALAPPDATA
        try{
            $env:LOCALAPPDATA=$f.root
            $release='0.4.14';$ExpectedMachine=$env:COMPUTERNAME;$DispatcherTaskId=$f.source;$task='fixture only';$state=$f.state;$queue=$f.queue
            $root=Join-Path $f.root 'BuyYourHome\PRMessaging\low-token\releases\0.4.14'
            $pkg=Join-Path $root 'low-token';$configPath=Join-Path $pkg 'config.json'
            $block=$upgradeBlock.Replace('$PSScriptRoot',("'"+(Join-Path $checkout 'low-token')+"'"))
            [string]$Action='UpgradeLive';$failure=$null;$answer=$null
            $RecoverB0Partial=$false;$ExpectedPriorIntentSha256=''
            if($gate){
                # Execute only the base upgrade block with the same local mocks.
                # Its .ps1 scope has no worker variables. Never run staged files.
                $base='b0bd5edc9878c1ff1d54efd3ddf8c9aa8c5cde35'
                $zip=Join-Path $f.root 'base.zip'
                git -C (Split-Path (Split-Path $codeSource -Parent) -Parent) archive --format=zip --output=$zip ($base+':tools/pr-messaging') Message-Integrity.ps1 low-token/Install-LowTokenWorker.ps1
                if($LASTEXITCODE){throw 'PriorSourceMissing'}
                $priorDir=Join-Path $f.root 'b'
                Add-Type -AssemblyName System.IO.Compression.FileSystem
                [IO.Compression.ZipFile]::ExtractToDirectory($zip,$priorDir)
                $priorText=Get-Content (Join-Path $priorDir 'low-token\Install-LowTokenWorker.ps1') -Raw
                $start=$priorText.IndexOf("if("+[char]36+"Action -in @('UpgradeLive','RecoverUpgrade'))")
                $end=$priorText.IndexOf("if("+[char]36+"Action -eq 'Rollback')",$start)
                Assert ($start -gt 0 -and $end -gt $start)
                $oldLib=Join-Path $priorDir 'Message-Integrity.ps1'
                $oldHash=(Get-FileHash $oldLib).Hash
                Assert ($oldHash -ceq '8FE83D18E06AE84919213B9B730736C6813FC3CD97F863DCA99BF650DF2BD3D9')
                $oldMedia=Join-Path $priorDir 'low-token'
                foreach($key in $ReviewedFiles.Keys){
                    if($key -like 'low-token\*'){
                        $p=Join-Path $priorDir $key
                        if($key -ne 'low-token\CliReview.ps1' -and !(Test-Path $p)){Copy-Item (Join-Path $checkout $key) $p}
                    }
                }
                Copy-Item (Join-Path $checkout 'Manage-ProjectRoomMessage.ps1') $priorDir
                Copy-Item (Join-Path $checkout 'low-token\installer') $oldMedia -Recurse
                Copy-Item (Join-Path $checkout 'low-token\Manager.Extensions.ps1') $oldMedia
                Copy-Item (Join-Path $checkout 'low-token\holds.json') $oldMedia
                $prelude='$script:fixtureAction=$fixtureAction;$script:fixtureEnabled=$fixtureEnabled;$script:fixtureStructureReads=0;$script:operations=$operations;$script:fixtureStarts=0'+[char]10+'. "$PSScriptRoot\Common.ps1"'+[char]10+'Set-StrictMode -Version 2'+[char]10
                $runner=Join-Path $oldMedia 'fixture.ps1'
                [IO.File]::WriteAllText($runner,$prelude+"try{"+[char]10+$priorText.Substring($start,$end-$start)+[char]10+'}finally{$probe.action=$script:fixtureAction;$probe.starts=$script:fixtureStarts;$probe.enabled=$script:fixtureEnabled}')
                $probe=@{}
                $priorError=$null
                try{
                    & {
                        $ReviewedFiles=$ReviewedFiles.Clone()
                        $ReviewedFiles['Message-Integrity.ps1']=$oldHash
                        $ReviewedFiles['manager-bundle\Message-Integrity.ps1']=$oldHash
                        & $runner
                    }|Out-Null
                }catch{$priorError=$_}
                Assert ($priorError.FullyQualifiedErrorId -like 'VariableIsUndefined*' -and $priorError.Exception.Message.Contains('PrHashMetrics')) ([string]$priorError)
                Assert (!$probe.enabled -and $probe.starts -eq 0 -and $probe.action.config -ceq $oldConfigPath)
                $script:fixtureAction=$probe.action
                $parent=Split-Path $root
                $intentPath=Join-Path $parent '0.4.14.upgrading.json'
                $originalIntentHash=(Get-FileHash $intentPath).Hash
                $ExpectedPriorIntentSha256=$originalIntentHash
                $preserved=@{}
                foreach($p in Get-ChildItem $root -Recurse -File){$preserved[$p.FullName.Substring($root.Length+1)]=(Get-FileHash $p.FullName).Hash}
                Assert ($preserved.Count -eq 16 -and $preserved['low-token\holds.json'] -ieq $ExpectedHoldSha256)
                Assert (!(Test-Path $configPath) -and !(Test-Path (Join-Path $root 'upgrade-verified.json')) -and !(Test-Path $old.cli_path))
                Assert-LtDisabledAction $task (New-LtWorkerTaskAction $oldPkg $oldConfigPath Live)
                $Action='RecoverUpgrade'
                foreach($fault in 'no-opt-in','pin-only','wrong-pin','wrong-set','changed-copy'){
                    $why=''
                    try{
                        & {
                            $RecoverB0Partial=$fault -notin @('no-opt-in','pin-only')
                            if($fault -eq 'no-opt-in'){$ExpectedPriorIntentSha256=''}
                            if($fault -eq 'wrong-pin'){$ExpectedPriorIntentSha256='0'*64}
                            if($fault -eq 'wrong-set'){$ReviewedSet='0'*64}
                            if($fault -eq 'changed-copy'){
                                $bad=Join-Path $root 'Message-Integrity.ps1'
                                $bytes=[IO.File]::ReadAllBytes($bad)
                                [IO.File]::AppendAllText($bad,'!')
                            }
                            try{& ([scriptblock]::Create($block))}finally{if($fault -eq 'changed-copy'){[IO.File]::WriteAllBytes($bad,$bytes)}}
                        }|Out-Null
                    }catch{$why=$_.Exception.Message}
                    $expected=switch($fault){'pin-only'{'InvalidPartialRecoveryMode'}'wrong-pin'{'PriorPartialStateMismatch'}'changed-copy'{'InstalledReleaseMismatch Message-Integrity.ps1'}default{'UpgradeRecoveryIdentityMismatch'}}
                    Assert ($why -ceq $expected) ("$fault rejected by "+$why)
                    Assert ((Get-FileHash $intentPath).Hash -ceq $ExpectedPriorIntentSha256 -and !(Test-Path $configPath))
                    Assert-LtDisabledAction $task (New-LtWorkerTaskAction $oldPkg $oldConfigPath Live)
                }
                $RecoverB0Partial=$true
                if($scenario -ceq 'gate-restart'){
                    # Simulate loss of the process immediately after the intent
                    # swap, before the legacy partial directory is archived.
                    $cut=$block.IndexOf('    if(!$recover){Write-LtJson $intentPath $intent}')
                    Assert ($cut -gt 0)
                    $partial=$block.Insert($cut,"return 'intent-swapped'"+[char]10)
                    Assert ((& {Set-StrictMode -Version 2;& ([scriptblock]::Create($partial))}) -ceq 'intent-swapped')
                    Assert ((Get-FileHash $intentPath).Hash -cne $ExpectedPriorIntentSha256 -and !(Test-Path $configPath))
                    Assert-LtDisabledAction $task (New-LtWorkerTaskAction $oldPkg $oldConfigPath Live)
                    $RecoverB0Partial=$false;$ExpectedPriorIntentSha256=''
                }
            }
            if($scenario -like 'interrupted-*'){
                # Exit the disposable installer scope without running its catch.
                # The exclusive handles are released. No rollback code runs.
                $cut=if($scenario -eq 'interrupted-copy'){'$managerBundle=Install-LtManagerBundle'}else{'Assert-LtDisabledAction $task $taskAction'}
                $stop=$block.IndexOf($cut)
                Assert ($stop -gt 0)
                $partial=$block.Insert($stop,"return 'interrupted'"+[char]10)
                Assert ((& ([scriptblock]::Create($partial))) -ceq 'interrupted')
                $evidencePath='low-token\Common.ps1'
                $partialHash=(Get-FileHash (Join-Path $root $evidencePath)).Hash
                Assert (!(Test-Path (Join-Path $root 'upgrade-verified.json')))
                Assert (($script:fixtureAction.config -ceq $configPath) -eq ($scenario -in @('interrupted-switch','interrupted-oa')))
                $Action='RecoverUpgrade'
                $priorSet=$ReviewedSet
                try{
                    $ReviewedSet='a'*64
                    $refusal=''
                    try{& ([scriptblock]::Create($block))|Out-Null}catch{$refusal=$_.Exception.Message}
                    Assert ($refusal -ceq 'UpgradeRecoveryIdentityMismatch') $refusal
                    Assert ((Get-FileHash (Join-Path $root $evidencePath)).Hash -ceq $partialHash)
                }finally{$ReviewedSet=$priorSet}
            }
            try{
                $answer=(& {
                    if($office){Set-StrictMode -Version 2}
                    & ([scriptblock]::Create($block))
                })|ConvertFrom-Json
            }catch{$failure=$_.Exception.Message;if($gate){throw ($failure+' '+$_.ScriptStackTrace)}}
            if($gate){
                Assert-LtDisabledAction $task (New-LtWorkerTaskAction $pkg $configPath Live)
                $archive=@(Get-ChildItem $parent -Directory -Filter 'p*')
                Assert ($archive.Count -eq 1 -and (Get-FileHash (Join-Path $parent '0.4.14.b0bd5edc.intent.json')).Hash -ceq $originalIntentHash)
                foreach($key in $preserved.Keys){Assert ((Get-FileHash (Join-Path $archive[0].FullName $key)).Hash -ceq $preserved[$key]) $key}
                foreach($key in $ReviewedFiles.Keys){Assert ((Get-FileHash (Join-Path $root $key)).Hash -ceq $ReviewedFiles[$key]) $key}
                Assert ((Read-LtJson (Join-Path $root 'upgrade-verified.json')).intent_sha256 -ceq (Get-FileHash $intentPath).Hash)
                Assert (!(CountSubmissions $f))
                Assert (($script:operations|Where-Object operation -eq SetAction|Select-Object -Last 1).enabled -eq $false)
            }
            if($scenario -in @('gate-restart','gate-a','success','oa-success') -or $scenario -like 'interrupted-*'){
                Assert (!$failure) ([string]$failure)
                Assert ($script:fixtureAction.config -ceq $configPath)
                Assert (Test-Path (Join-Path $root 'upgrade-verified.json'))
                if($scenario -like 'interrupted-*'){
                    $archived=@(Get-ChildItem (Split-Path $root) -Directory -Filter 'p*')
                    Assert ($archived.Count -eq 1 -and (Get-FileHash (Join-Path $archived[0].FullName $evidencePath)).Hash -ceq $partialHash)
                    $again=''
                    try{& ([scriptblock]::Create($block))|Out-Null}catch{$again=$_.Exception.Message}
                    Assert ($again -ceq 'ReleaseAlreadyInstalled')
                }
                Assert ($answer.status -ceq 'LiveUpgraded' -and !$answer.task_enabled -and $answer.resume_requires_authorization)
                $installed=Read-LtJson $configPath;Assert-LtManagerBundle $installed $pkg
                if($office){
                    Assert ($installed.hold_register_sha256 -ceq $ExpectedHoldSha256 -and @(Read-LtHolds $installed $pkg).Count -eq 2)
                }
                Assert ($installed.manifest_directory -cne $media)
                Assert ((Read-LtPinnedManifests $installed $pkg).project_room -ceq 'Test Recipient')
                Assert ($installed.cli_path -ceq $newCli -and $installed.cli_sha256 -ceq $reviewedHash)
            }else{
                $expectedFailure=switch($scenario){'bundle-failure'{'InjectedBundleFailure'}'post-action-failure'{'InjectedPostActionFailure'}'idle-failure'{'InjectedIdleFailure'}'wrong-action'{'LiveTaskActionMismatch'}'wrong-state'{'LiveTaskNotDisabled'}'restore-failure'{'TaskRestorationFailed: InjectedRestoreFailure; original failure: InjectedPostActionFailure'}}
                Assert ($failure -ceq $expectedFailure) ('Unexpected failure: '+$failure)
                if($scenario -ne 'restore-failure'){Assert ($script:fixtureAction.config -ceq $oldConfigPath)}
                Assert (!(Test-Path (Join-Path $root 'upgrade-verified.json')))
            }
            Assert (!$script:fixtureEnabled -and $script:fixtureStarts -eq 0)
            Assert (@($script:operations|Where-Object {$_.operation -in @('Enable','Register','Start') -or $_.enabled}).Count -eq 0) 'Trigger window opened'
            foreach($path in $evidence.Keys){Assert ((Get-FileHash $path).Hash -ceq $evidence[$path]) ('Evidence changed: '+$path)}
            Assert (!(Test-Path -LiteralPath $old.cli_path))
            if($next){
                try{Test-NextRelease $nextCase}catch{throw ($_.Exception.Message+' '+$_.ScriptStackTrace)}
            }
            $script:transitionEvidence+=@{scenario=$(if($next){'next-'+$nextCase}else{$scenario});operations=@($script:operations);trigger_windows=0;worker_starts=0;claim_evidence_unchanged=$true;old_cli_missing=$true;replays=0}
        }finally{$env:LOCALAPPDATA=$savedLocalAppData;$env:COMPUTERNAME=$actualMachine}
    }
}
$summary=@{passed=@($results|Where-Object passed).Count;failed=@($results|Where-Object {!$_.passed}).Count;evidence=$script:transitionEvidence;production_access=$false}
$summary|ConvertTo-Json -Depth 8
if($summary.failed){exit 1}
