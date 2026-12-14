# Run only after the operator independently checks this verifier's SHA-256.
# Reviewer computes both pins on independent media. Never infer a missing pin.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ExpectedCodeSha256,
    [Parameter(Mandatory)][string]$ExpectedSetSha256,
    [hashtable]$InstallArguments
)
$ErrorActionPreference='Stop'
function Assert-TrustedPath([string]$Path) {
    $profileRoot=[Environment]::GetFolderPath('UserProfile')
    $trusted=@('S-1-5-18','S-1-5-32-544',[Security.Principal.WindowsIdentity]::GetCurrent().User.Value)
    $item=[IO.Path]::GetFullPath($Path)
    if($item -match '^[^:]+:.*:'){throw 'UnexpectedDataStream'}
    if(!$item.StartsWith($profileRoot+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'ProtectedProfileRequired'}
    while($item.Length -ge $profileRoot.Length){
        if((Get-Item -LiteralPath $item -Force).Attributes -band 1024){throw 'ReleaseLinkRejected'}
        $acl=Get-Acl -LiteralPath $item
        if($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $trusted){throw "ReleaseOwnerRejected $item"}
        foreach($ace in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])){
            if($ace.AccessControlType -eq 'Allow' -and $ace.IdentityReference.Value -notin $trusted -and
                ($ace.FileSystemRights -band 0x500d0156)){throw "ReleaseWritable $item"}
        }
        $item=Split-Path -Parent $item
    }
}
$code=Split-Path -Parent $PSScriptRoot
$media=Join-Path $PSScriptRoot 'approved-manifests'
$installer=Join-Path $PSScriptRoot 'Install-LowTokenWorker.ps1'
$mapping=[ordered]@{}
foreach($file in @('Common.ps1','Process.ps1','Canary.Guards.ps1','Invoke-LowTokenWorker.ps1',
    'Invoke-CodexQueueAdapter.ps1','Invoke-ManagerCommand.ps1','Invoke-LowTokenWorkerHidden.vbs')){
    $mapping["low-token\$file"]="low-token\$file"
}
$mapping['Message-Integrity.ps1']='Message-Integrity.ps1'
$mapping['low-token\CliReview.ps1']='low-token\installer\CliReview.ps1'
foreach($file in @('Manage-ProjectRoomMessage.ps1','Message-Integrity.ps1','low-token\Common.ps1',
    'low-token\Canary.Guards.ps1','low-token\Manager.Extensions.ps1','low-token\installer\CliReview.ps1')){
    $mapping["manager-bundle\$file"]=$file
}
$paths=[string[]]@(@($mapping.Values)+@('low-token\Install-LowTokenWorker.ps1',
    'low-token\installer\Enrollment.ps1','low-token\Verify-Release.ps1')|Select-Object -Unique)
[Array]::Sort($paths,[StringComparer]::Ordinal)
$hashes=@{}
$lines=foreach($path in $paths){
    $source=Join-Path $code $path
    Assert-TrustedPath $source
    $hashes[$path]=(Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
    $path+':'+$hashes[$path]
}
$sha=[Security.Cryptography.SHA256]::Create()
try{$digest=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($lines -join [char]10)))).Replace('-','')}
finally{$sha.Dispose()}
if($digest -ine $ExpectedCodeSha256){throw 'UnreviewedReleaseCode'}
Assert-TrustedPath $media
foreach($entry in Get-ChildItem -LiteralPath $media -Force){Assert-TrustedPath $entry.FullName}
. (Join-Path $PSScriptRoot 'Common.ps1')
Get-LtManifestSnapshot $media $ExpectedSetSha256|Out-Null
$reviewedFiles=@{}
foreach($key in $mapping.Keys){$reviewedFiles[$key]=$hashes[$mapping[$key]]}
if(!$InstallArguments){return [pscustomobject]@{verified=$true;code=$digest;set=$ExpectedSetSha256}}
if($InstallArguments.Action -notin @('Stage','UpgradeLive','RecoverUpgrade','StartValidation','PromoteLive','EnrollValidationDestination','RefreshManifests')){
    throw 'UnsupportedReviewedAction'
}
$releaseRoot=Join-Path $env:LOCALAPPDATA 'BuyYourHome\PRMessaging\low-token\releases\0.4.14'
$ancestor=$releaseRoot
while(!(Test-Path -LiteralPath $ancestor)){$ancestor=Split-Path -Parent $ancestor}
Assert-TrustedPath $ancestor
if($InstallArguments.Action -in @('Stage','UpgradeLive') -and (Test-Path -LiteralPath $releaseRoot)){throw 'ReleaseDirectoryExists'}
$intent=Join-Path (Split-Path -Parent $releaseRoot) '0.4.14.upgrading.json'
if((Test-Path -LiteralPath $intent) -and !(Test-Path -LiteralPath (Join-Path $releaseRoot 'upgrade-verified.json')) -and
    $InstallArguments.Action -ne 'RecoverUpgrade'){throw 'UpgradeRecoveryRequired'}
& $installer @InstallArguments -ReviewedFiles $reviewedFiles -ReviewedSet $ExpectedSetSha256
