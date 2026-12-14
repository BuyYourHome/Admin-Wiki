[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Test-LowTokenWorker.ps1" -LibraryOnly
# Use the protected candidate parent for executable copies. The default
# Temp directory can allow writes from other accounts.
$fixtureRoot=Join-Path (Split-Path -Parent ([IO.Path]::GetFullPath((Join-Path $release '..\..\..')))) ('m'+[guid]::NewGuid().ToString('N').Substring(0,9))
$f=@{root=$fixtureRoot}
$code=Join-Path $f.root 'pr-messaging'
$lt=Join-Path $code 'low-token'
$inputSet=Join-Path $lt 'approved-manifests'
New-Item -ItemType Directory -Path $inputSet,(Join-Path $lt 'installer')|Out-Null
$paths=[string[]]@('Manage-ProjectRoomMessage.ps1','Message-Integrity.ps1','low-token\Verify-Release.ps1',
    'low-token\Install-LowTokenWorker.ps1','low-token\Invoke-LowTokenWorker.ps1','low-token\Invoke-ManagerCommand.ps1',
    'low-token\Invoke-CodexQueueAdapter.ps1','low-token\Invoke-LowTokenWorkerHidden.vbs','low-token\Process.ps1',
    'low-token\Common.ps1','low-token\Canary.Guards.ps1','low-token\Manager.Extensions.ps1',
    'low-token\installer\Enrollment.ps1','low-token\installer\CliReview.ps1')
[Array]::Sort($paths,[StringComparer]::Ordinal)
$lines=foreach($p in $paths){
    $original=Join-Path (Split-Path -Parent $release) $p
    Copy-Item -LiteralPath $original -Destination (Join-Path $code $p)
    $p+':'+(Get-FileHash $original).Hash
}
$digest=Get-LtSha256 ($lines -join [char]10)
$verifier=Join-Path $lt 'Verify-Release.ps1'
$catalog=[IO.Path]::GetFullPath((Join-Path $release '..\..\..\config\pr-messaging-manifests'))
foreach($name in 'email-monitor','invoice-entry','doc-scan'){
    Copy-Item -LiteralPath (Join-Path $catalog ($name+'.json')) -Destination $inputSet
}
# Raw blobs at 164d846528e73886554076a3d1ba066fa6a34a88, obtained via GitHub independently.
$approved='39f94a58c21a8e3a852e17251e09649e2e89530d712e3c9650162efee4d4f57f'
Check 'independent three-manifest baseline and matching media' {
    Assert ((& $verifier $digest $approved).verified)
}
Check 'stage the reviewed three files under a protected versioned fixture root' {
    $pkg=Join-Path $fixtureRoot 'isolated\releases\0.4.14\low-token'
    New-Item -ItemType Directory -Path $pkg|Out-Null
    $cfg=[pscustomobject]@{manifest_directory=$null;destinations=@(
        @{project_room='Doc Scan';task_id='01a07d59-9052-7623-a03c-f2b80b9116e0';machine='OFFICEASSIST'},
        @{project_room='Email Monitor';task_id='01a03956-fe55-7f62-9c0a-17c18f763320';machine='OFFICEASSIST'},
        @{project_room='Invoice Entry';task_id='01a03956-fa4f-77c1-9ab7-f709e5f1174e';machine='OFFICEASSIST'}
    )}
    Install-LtManifestSnapshot $cfg $pkg $inputSet $approved
    Assert (@(Read-LtPinnedManifests $cfg $pkg).Count -eq 3)
    Write-Host ('Fixture snapshot '+$cfg.manifest_directory)
}
foreach($change in 'Install-LowTokenWorker.ps1','Invoke-LowTokenWorkerHidden.vbs','Common.ps1','installer\CliReview.ps1','approved-manifests\invoice-entry.json'){
    Check ("reject damaged input "+$change) {
        $path=Join-Path $lt $change
        $saved=[IO.File]::ReadAllBytes($path)
        try{
            [IO.File]::AppendAllText($path,' ')
            $failed=''
            try{& $verifier $digest $approved|Out-Null}catch{$failed=$_.Exception.Message}
            Assert ($failed -in @('UnreviewedReleaseCode','ManifestSetMismatch')) "unexpected error $failed"
        }finally{[IO.File]::WriteAllBytes($path,$saved)}
    }
}
if(@($results|Where-Object {!$_.passed}).Count){exit 1}
