# Static review only. A registration or a valid signature cannot authorize a CLI.
# The reviewed values must also match the independently pinned permit.
function Assert-PrValidationCliPin($Pin) {
    if ($Pin.cli_package -isnot [string] -or
        $Pin.cli_package -cnotmatch '^OpenAI\.Codex_[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+_x64__2p2nqsd0c76g0\z' -or
        $Pin.cli_sha256 -isnot [string] -or $Pin.cli_sha256 -cnotmatch '^[A-F0-9]{64}\z' -or
        $Pin.cli_signer -isnot [string] -or $Pin.cli_signer -cnotmatch '^[A-F0-9]{40}\z' -or
        ($Pin.cli_bytes -isnot [long] -and $Pin.cli_bytes -isnot [int]) -or $Pin.cli_bytes -le 0) {
        throw 'Invalid validation CLI authorization fields'
    }
}

function Assert-PrValidationCliMatch($Permit,$Evidence) {
    Assert-PrValidationCliPin $Permit
    Assert-PrValidationCliPin $Evidence
    foreach ($field in 'cli_package','cli_sha256','cli_signer','cli_bytes') {
        if ($Evidence.$field -cne $Permit.$field) { throw "Validation CLI mismatch: $field" }
    }
    if ($Evidence.path -isnot [string] -or
        $Evidence.path -cne ('C:\Program Files\WindowsApps\'+$Permit.cli_package+'\app\resources\codex.exe')) {
        throw 'Validation CLI path mismatch'
    }
}

function Get-PrValidationCliRegistration {
    . "$PSScriptRoot\..\low-token\installer\CliReview.ps1"
    $apps=@(Get-AppxPackage -Name OpenAI.Codex -ErrorAction Stop)
    if ($apps.Count -ne 1 -or [string]$apps[0].Status -cne 'Ok') { throw 'Unexpected CLI registration' }
    $app=$apps[0]
    $path=Get-LtRegisteredPackagedCliPath $apps
    if ($app.PackageFullName -cne ('OpenAI.Codex_'+[string]$app.Version+'_x64__2p2nqsd0c76g0') -or
        $path -cne ('C:\Program Files\WindowsApps\'+$app.PackageFullName+'\app\resources\codex.exe')) {
        throw 'Unexpected registered CLI location or version'
    }
    [pscustomobject]@{App=$app;Path=$path}
}

function Get-PrValidationCliEvidence {
    $ErrorActionPreference='Stop'
    . "$PSScriptRoot\..\low-token\installer\CliReview.ps1"
    $registration=Get-PrValidationCliRegistration
    $app=$registration.App
    $path=$registration.Path
    for ($p=$path;$p;$p=[IO.Path]::GetDirectoryName($p)) {
        if ([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked validation CLI' }
    }
    $handle=[IO.File]::Open($path,'Open','Read','Read')
    try {
        $first=(Get-FileHash -InputStream $handle -Algorithm SHA256).Hash
        $manifest=(Get-AppxPackageManifest -Package $app.PackageFullName -ErrorAction Stop).Package.Identity
        $file=Get-Item -LiteralPath $path -Force
        $sig=Get-AuthenticodeSignature -LiteralPath $path
        if (!$sig.SignerCertificate) { throw 'Unsigned validation CLI' }
        Assert-LtPackagedCliStaticEvidence ([pscustomobject]@{
            exists=$file.Exists;file_name=$file.Name;path=$path
            is_reparse=[bool]($file.Attributes -band [IO.FileAttributes]::ReparsePoint)
            package_name=[string]$app.Name;package_publisher=[string]$app.Publisher
            package_family_name=[string]$app.PackageFamilyName;package_architecture=[string]$app.Architecture
            package_version=[string]$app.Version;package_full_name=[string]$app.PackageFullName
            install_location=[string]$app.InstallLocation;manifest_name=[string]$manifest.Name
            manifest_publisher=[string]$manifest.Publisher;manifest_architecture=[string]$manifest.ProcessorArchitecture
            manifest_version=[string]$manifest.Version;signature_status=[string]$sig.Status
            signer_subject=[string]$sig.SignerCertificate.Subject;sha256_before=$first
        })
        if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -cne $first -or
            (Get-PrValidationCliRegistration).Path -cne $path) { throw 'CLI changed during static review' }
        $evidence=[pscustomobject]@{
            cli_package=[string]$app.PackageFullName;cli_sha256=$first
            cli_signer=$sig.SignerCertificate.Thumbprint;cli_bytes=$handle.Length;path=$path
        }
        Assert-PrValidationCliPin $evidence
        $evidence
    } finally { $handle.Dispose() }
}

function Copy-PrValidationCliConfig($Config,$Permit,$Evidence) {
    Assert-PrValidationCliMatch $Permit $Evidence
    $copy=$Config.PSObject.Copy()
    $copy.cli_path=$Evidence.path
    $copy.cli_sha256=$Evidence.cli_sha256
    $copy
}
