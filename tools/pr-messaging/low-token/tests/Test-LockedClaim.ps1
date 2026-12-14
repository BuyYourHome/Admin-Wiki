[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Test-LowTokenWorker.ps1" -LibraryOnly
. "$PSScriptRoot\HoldFixtures.ps1"
$originalMachine=$env:COMPUTERNAME
function OfficeFixture($cli) {
    $f=Fixture
    Initialize-HoldFixture $f
    $cfg=Read-LtJson $f.config
    $cfg|Add-Member cli_path $cli.path
    $cfg|Add-Member cli_sha256 $cli.sha256
    $cfg|Add-Member cli_package_full_name $cli.package_full_name
    $cfg|Add-Member cli_trust_model 'RegisteredSignedOpenAICodexPackage'
    Write-LtJson $f.config $cfg
    $owner=Read-LtJson (Join-Path $f.queue '.transport-owner.json')
    $owner.mode='Live';Write-LtJson (Get-LtTransportOwnerPath $f.queue) $owner
    $f
}
function LiveArgs($f){
    $a=ClaimArgs $f;$a.Mode='Live';$a.TransportOwner='low-token-officeassist';$a.Generation='0.4.0';$a.WorkerConfigPath=$f.config
    $a.ExpectedWorkerConfigHash=(Get-FileHash $f.config).Hash
    $a
}
try{
    $env:COMPUTERNAME='OFFICEASSIST'
    foreach($fault in @('registration','identity','write','rename')){
    Check ("CLI "+$fault+" during inventory leaves record byte-identical") {
        $fake=[pscustomobject]@{path='fixture';sha256=(Get-LtSha256 'approved');package_full_name='fixture'}
        $f=OfficeFixture $fake
        $binary=Join-Path $f.root 'fixture.bin'
        [IO.File]::WriteAllText($binary,'approved',[Text.UTF8Encoding]::new($false))
        $cfg=Read-LtJson $f.config;$cfg.cli_path=$binary;Write-LtJson $f.config $cfg
        $replacement=Join-Path $f.root 'different-file.bin'
        Copy-Item $binary $replacement
        $copy=Join-Path $f.root 'low-token'
        New-Item -ItemType Directory -Path (Join-Path $copy 'installer') -Force|Out-Null
        Copy-Item (Join-Path $release '..\Message-Integrity.ps1') $f.root
        foreach($file in @('Common.ps1','Manager.Extensions.ps1','installer\CliReview.ps1')){
            Copy-Item (Join-Path $release $file) (Join-Path $copy $file)
        }
        # Stub only Store discovery. Keep the actual pin comparison and hash a real fixture file.
        $review=Join-Path $copy 'installer\CliReview.ps1'
        Add-Content $review @'
function Get-LtCurrentStorePath($Pin){
    if($fault -eq 'identity' -and (Test-Path -LiteralPath ($binary+'.swapped'))){return $replacement}
    if(Test-Path -LiteralPath ($binary+'.deregistered')){throw 'CliRegistrationChanged'}
    return $binary
}
function Get-LtReviewedCli([switch]$StoreOnly,[switch]$StaticOnly,[IO.FileStream]$HeldFile){
    if(!$StoreOnly -or !$StaticOnly -or !$HeldFile){throw 'IncorrectReviewMode'}
    [pscustomobject]@{path=$binary;package_full_name='fixture';sha256=(Get-FileHash -InputStream $HeldFile).Hash}
}
'@

        $a=LiveArgs $f
        $target=Join-Path $f.queue ('records\'+$f.id+'.json')
        $before=(Get-FileHash $target).Hash
        $other=Record $f;$other.message_id='inventory-trigger';$other.dispatch_id=$other.message_id
        Write-LtJson (Join-Path $f.queue 'records\inventory-trigger.json') $other
        $hook=@'
    if($Action -eq 'ConditionalClaim' -and $Path.EndsWith('inventory-trigger.json')){
        if(!$stream -or !$stream.CanWrite){throw 'InventoryOutsideLock'}
        if(!$proof.file.CanRead){throw 'HandleNotHeld'}
        if($fault -eq 'identity'){[IO.File]::WriteAllText($binary+'.swapped','changed')}
        if($fault -eq 'registration'){[IO.File]::WriteAllText($binary+'.deregistered','changed')}
        if($fault -in @('write','rename')){
            try{
                if($fault -eq 'write'){[IO.File]::AppendAllText($binary,'changed')}
                else{[IO.File]::Move($binary,$binary+'.renamed')}
            }catch [IO.IOException]{
                if(($_.Exception.GetBaseException().HResult -band 65535) -ne 32){throw}
                throw 'SharingDenied'
            }
            throw 'ReplacementAllowed'
        }
    }
'@
        $testManager=Join-Path $copy 'Manage-ProjectRoomMessage.Development.ps1'
        $source=Get-Content -Raw $manager
        $at=$source.IndexOf('    Get-Content -Raw -LiteralPath $Path -Encoding UTF8',$source.IndexOf('function Read-Record'))
        [IO.File]::WriteAllText($testManager,$source.Insert($at,$hook+[char]10))
        $caught=$null
        try{& $testManager @a|Out-Null}catch{$caught=$_.Exception.Message}
        $expected=@{registration='CliRegistrationChanged';identity='CliFileIdentityChanged';write='SharingDenied';rename='SharingDenied'}
        Assert ($caught -ceq $expected[$fault]) ("Unexpected decision: "+$caught)
        Assert ((Get-FileHash $target).Hash -ceq $before -and (Record $f).attempt_count -eq 0 -and !(CountSubmissions $f))
    }
    }
    Check 'registration switches to a different approved Store version' {
        & {
            . "$release\installer\CliReview.ps1"
            $old=Get-AppxPackage -Name OpenAI.Codex -ErrorAction Stop
            $pin=[pscustomobject]@{cli_package_full_name=$old.PackageFullName;cli_path=(Get-LtRegisteredPackagedCliPath @($old));cli_trust_model='RegisteredSignedOpenAICodexPackage'}
            function Get-AppxPackage {
                [pscustomobject]@{Name=$old.Name;Publisher=$old.Publisher;PackageFamilyName=$old.PackageFamilyName;Architecture=$old.Architecture;PackageFullName='OpenAI.Codex_99.0.0.0_x64__2p2nqsd0c76g0';InstallLocation='C:\Program Files\WindowsApps\OpenAI.Codex_99.0.0.0_x64__2p2nqsd0c76g0';SignatureKind='Store'}
            }
            try{Get-LtCurrentStorePath $pin|Out-Null;throw 'RegistrationChangeAccepted'}catch{Assert ($_.Exception.Message -ceq 'CliRegistrationChanged') $_.Exception.Message}
        }
    }
    Check 'measure locked verification with local signed Store CLI, no invocation' {
        $cli=& { . "$release\installer\CliReview.ps1"; Get-LtReviewedCli -StoreOnly -StaticOnly }
        foreach($i in 1..5){
            $f=OfficeFixture $cli;$a=LiveArgs $f
            $result=& $manager @a|ConvertFrom-Json
            $hold=$global:CCMetrics.lock_hold_ms
            Assert ($result.claimed -and $result.cli_check_ms -gt 0 -and $hold -ge $result.cli_check_ms -and !(CountSubmissions $f))
            Write-Host ('LOCK sample={0} check_ms={1:F2} hold_ms={2:F2}' -f $i,$result.cli_check_ms,$hold)
        }
    }
}finally{$env:COMPUTERNAME=$originalMachine}

foreach($case in @('matching','overwritten','unreadable','marker','missing')){
    Check ("immediate adapter failure $case holds through two restarts") {
        $f=Fixture
        Write-LtJson (Join-Path $f.root 'adapter-control.json') @{behavior='evidence-failure';evidence=$case}
        $first=Tick $f
        $r=Record $f
        Assert ($first.claims -eq 1 -and $first.submissions -eq 1 -and (CountSubmissions $f) -eq 1)
        Assert ($r.attempts[0].outcome -in @('Pending','DeliveryAmbiguous')) $first.error
        $last=Join-Path $f.state 'last-cli-result.json'
        if($case -in @('matching','overwritten','unreadable')){$digest=(Get-FileHash $last).Hash}
        foreach($i in 1,2){
            $h=Tick $f;$r=Record $f
            Assert (!$h.claim_attempts -and !$h.submissions -and (CountSubmissions $f) -eq 1)
            Assert ($r.attempt_count -eq 1 -and $r.attempts[0].outcome -ceq 'DeliveryAmbiguous' -and (Test-LtDestinationOutstanding $r))
            if($case -in @('matching','overwritten','unreadable')){Assert ((Get-FileHash $last).Hash -ceq $digest)}
        }
    }
}
Check 'late result after worker inspection vetoes NotDelivered under lock' {
    $f=Fixture
    $h=Tick $f Validation AfterClaim
    Assert ($h.error -ceq 'InjectedAfterClaim')
    $entry=(Read-LtJson (Join-Path $f.state 'journal.json')).entries[0]
    Assert (!(Get-LtSubmissionConflict $f.state $entry))
    $a=ClaimArgs $f $entry.attempt_id
    $a.Action='ReconcileAttempt';$a.AttemptOutcome='NotDelivered'
    $a.WorkerConfigPath=$f.config;$a.ExpectedWorkerConfigHash=(Get-FileHash $f.config).Hash
    Write-LtJson (Join-Path $f.state 'last-cli-result.json') @{message_id=$f.id;thread_id=$f.task;attempt_id=$entry.attempt_id;submitted=$true}
    try{& $manager @a|Out-Null;throw 'late result ignored'}catch{Assert ($_.Exception.Message -ceq 'SubmissionResultConflict') $_.Exception.Message}
    Assert ((Get-LtVersion (Record $f)) -ceq $a.ExpectedVersion -and !(CountSubmissions $f))
}
$summary=@{passed=@($results|Where-Object passed).Count;failed=@($results|Where-Object {!$_.passed}).Count}
$summary|ConvertTo-Json
if($summary.failed){exit 1}
