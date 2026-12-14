[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Test-LowTokenWorker.ps1" -LibraryOnly
$original=$env:COMPUTERNAME
try {
    # Process-local fixture identity. No Store, scheduler, SMB or real CLI.
    $env:COMPUTERNAME='SYNTHETIC'
    foreach($case in 'edit','add','remove','damage','extra','missing','redirect','no-pin','refresh'){
        Check ("protected Live routing "+$case) {
            $f=Fixture
            $a=ClaimArgs $f
            $a.Mode='Live'
            $owner=Read-LtJson (Join-Path $f.queue '.transport-owner.json')
            $owner.mode='Live'
            Write-LtJson (Get-LtTransportOwnerPath $f.queue) $owner
            $root=Join-Path $f.root 'release'
            $pkg=Join-Path $root 'low-token'
            New-Item -ItemType Directory -Path $pkg|Out-Null
            $bundle=Install-LtManagerBundle (Split-Path $release -Parent) $root
            # Use the local-only manager harness to host the bundled operation.
            $harness=Join-Path $root 'manager-bundle\low-token\Fixture.ps1'
            Copy-Item -LiteralPath $manager -Destination $harness
            $pin=Read-LtJson $f.config
            $pin.release='0.4.14'
            $pin.manager_path=$bundle.path
            $pin|Add-Member manager_bundle_sha256 $bundle.sha256
            $pin|Add-Member destinations @((Record $f).destination)
            $wiki=Join-Path $f.manifests 'test.json'
            $expected=Get-LtSha256 ('test.json:'+(Get-FileHash $wiki).Hash)
            Install-LtManifestSnapshot $pin $pkg $f.manifests $expected
            $file=Join-Path $pin.manifest_directory 'test.json'
            $a.WorkerConfigPath=Join-Path $pkg 'config.json'
            $a.ManifestDirectory=$pin.manifest_directory
            Write-LtJson $a.WorkerConfigPath $pin
            $a.ExpectedWorkerConfigHash=(Get-FileHash $a.WorkerConfigPath).Hash
            $client=Read-LtJson $pin.client_path
            $r=Record $f
            $seen=@(Read-LtPinnedManifests $pin $pkg)
            $a.ExpectedConfigHash=Get-LtConfigHash $client $seen
            $before=(Get-FileHash (Join-Path $f.queue ('records\'+$f.id+'.json'))).Hash
            switch($case){
                edit {Write-LtJson $wiki @{dispatchable=$false}}
                add {Copy-Item $wiki (Join-Path $f.manifests 'duplicate.json')}
                remove {Remove-Item -LiteralPath $wiki}
                damage {[IO.File]::AppendAllText($file,' ')}
                extra {Copy-Item $file (Join-Path $pin.manifest_directory 'extra.json')}
                missing {Remove-Item -LiteralPath $file}
                redirect {$a.ManifestDirectory=$f.manifests}
                no-pin {
                    $pin.manifest_set_sha256=$null
                    Write-LtJson $a.WorkerConfigPath $pin
                    $a.ExpectedWorkerConfigHash=(Get-FileHash $a.WorkerConfigPath).Hash
                }
                refresh {
                    $new=Read-LtJson $wiki
                    $new.dispatchable=$false
                    Write-LtJson $wiki $new
                    $digest=Get-LtSha256 ('test.json:'+(Get-FileHash $wiki).Hash)
                    $result=Update-LtManifestSnapshot $a.WorkerConfigPath $a.ExpectedWorkerConfigHash $f.manifests $digest
                    $next=Read-LtJson $a.WorkerConfigPath
                    Assert ($result.status -eq 'ManifestSetUpdated' -and $next.manifest_directory -cne $pin.manifest_directory)
                    Assert (!(Read-LtPinnedManifests $next $pkg).dispatchable -and (Read-LtPinnedManifests $pin $pkg).dispatchable)
                }
            }
            if($case -in @('edit','add','remove')){
                $seen=@(Read-LtPinnedManifests $pin $pkg)
                Assert ((Test-LtRecord $r $client $seen $env:COMPUTERNAME 'Live' '' @($r)) -ceq 'Eligible')
                $result=(& $harness @a)|ConvertFrom-Json
                Assert ($result.claimed -and $result.may_submit)
                $again=(& $harness @a)|ConvertFrom-Json
                Assert ($again.idempotent -and !$again.may_submit -and (Record $f).attempt_count -eq 1)
            }else{
                $errorText=''
                try{& $harness @a|Out-Null}catch{$errorText=$_.Exception.Message}
                Assert ($errorText -in @('EmptyManifestSet','ManifestSetMismatch','ManifestPinRequired','ClaimRoutingIdentityMismatch','WorkerConfigChanged')) "unexpected rejection $errorText"
                Assert ((Get-FileHash (Join-Path $f.queue ('records\'+$f.id+'.json'))).Hash -ceq $before)
            }
            Assert ((CountSubmissions $f) -eq 0)
        }
    }
    foreach($bad in 'missing','old','future','text','null'){
        Check ("schema rejected by snapshot and direct claim "+$bad) {
            $f=Fixture
            $file=Join-Path $f.manifests 'test.json'
            $m=Read-LtJson $file
            if($bad -eq 'missing'){$m.PSObject.Properties.Remove('schema_version')}
            else{$m.schema_version=@{old=1;future=3;text='2';null=$null}[$bad]}
            Write-LtJson $file $m
            $pin=Get-LtSha256 ('test.json:'+(Get-FileHash $file).Hash)
            $a=ClaimArgs $f
            $before=Get-LtVersion (Record $f)
            foreach($path in 'snapshot','claim'){
                $errorText=''
                try{
                    if($path -eq 'snapshot'){Get-LtManifestSnapshot $f.manifests $pin|Out-Null}
                    else{& $manager @a|Out-Null}
                }catch{$errorText=$_.Exception.Message}
                Assert ($errorText -ceq 'UnsupportedManifestSchema') "$path $bad $errorText"
            }
            Assert ((Get-LtVersion (Record $f)) -ceq $before -and (Record $f).attempt_count -eq 0 -and (CountSubmissions $f) -eq 0)
        }
    }
}finally{$env:COMPUTERNAME=$original}
if(@($results|Where-Object {!$_.passed}).Count){exit 1}
