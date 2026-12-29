# Create PR helper for separately approved OFFLINE manifest copies. No entry point.
# The owner verifies the source and approved bytes, the normal local profile,
# and exclusion from synchronization, backups and operational paths before calling.
function Assert-PrReviewAccess([string]$Path,[string]$UserSid,[bool]$Directory) {
    $ErrorActionPreference='Stop'
    $attributes=[IO.File]::GetAttributes($Path)
    if (($attributes -band [IO.FileAttributes]::ReparsePoint) -or
        [bool]($attributes -band [IO.FileAttributes]::Directory) -ne $Directory) { throw 'Unexpected review path' }
    $acl=Get-Acl -LiteralPath $Path
    $sidType=[Security.Principal.SecurityIdentifier]
    $rules=$acl.GetAccessRules($true,$true,$sidType)
    if ($acl.GetOwner($sidType).Value -cne $UserSid -or $rules.Count -ne 2 -or
        ($Directory -and !$acl.AreAccessRulesProtected)) { throw 'Review owner or access list changed' }
    foreach ($trustee in $UserSid,'S-1-5-18') {
        $match=@($rules | Where-Object { $_.IdentityReference.Value -ceq $trustee })
        if ($match.Count -ne 1 -or $match[0].AccessControlType -ne 'Allow' -or
            $match[0].FileSystemRights -ne [Security.AccessControl.FileSystemRights]::FullControl -or
            $match[0].PropagationFlags -ne 'None' -or
            ($Directory -and ($match[0].IsInherited -or [int]$match[0].InheritanceFlags -ne 3)) -or
            (!$Directory -and (!$match[0].IsInherited -or [int]$match[0].InheritanceFlags -ne 0))) {
            throw 'Expected access for only the current user and SYSTEM'
        }
    }
}

function New-PrReviewDirectory([IO.DirectoryInfo]$Directory,[switch]$Validation) {
    $ErrorActionPreference='Stop'
    $namePattern=if ($Validation -and $Directory.Parent -and $Directory.Parent.FullName -ieq [IO.Path]::GetTempPath().TrimEnd('\')) {
        '^test-[a-f0-9]{16}\z'
    } elseif ($Validation) { '^BYH-RoomValidation-[a-f0-9]{64}\z' } else { '^BYH-RoomReview-[a-f0-9]{64}\z' }
    if (!$Directory.Parent -or !$Directory.Parent.Exists -or $Directory.FullName.StartsWith('\\') -or
        $Directory.Name -cnotmatch $namePattern) { throw 'Expected a fresh local review directory' }
    for ($item=$Directory.Parent; $item; $item=$item.Parent) {
        if ([IO.File]::GetAttributes($item.FullName) -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked review parent' }
    }
    if (Test-Path -LiteralPath $Directory.FullName) { throw 'Preserve existing review directory' }
    $user=[Security.Principal.WindowsIdentity]::GetCurrent().User
    if ($user.Value -eq 'S-1-5-18') { throw 'Expected normal user' }
    $acl=[Security.AccessControl.DirectorySecurity]::new()
    $acl.SetAccessRuleProtection($true,$false)
    foreach ($sid in $user,[Security.Principal.SecurityIdentifier]::new('S-1-5-18')) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new(
            $sid,'FullControl','ContainerInherit, ObjectInherit','None','Allow'))
    }
    # Apply protection during creation. Never create a public folder and fix it later.
    if ($PSVersionTable.PSEdition -eq 'Desktop' -and $PSVersionTable.PSVersion.ToString(2) -eq '5.1') {
        $Directory.Create($acl)
    } elseif ($PSVersionTable.PSVersion.Major -eq 7) {
        [IO.FileSystemAclExtensions]::Create($Directory,$acl)
    } else { throw 'Unsupported review host' }
    Assert-PrReviewAccess $Directory.FullName $user.Value $true
    if ($Directory.GetFileSystemInfos().Count) { throw 'Review directory is not empty' }
}

function New-PrReviewCopy {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][byte[]]$Bytes,
        [Parameter(Mandatory)][string]$ExpectedSha256
    )
    $root=[Environment]::GetFolderPath('LocalApplicationData')
    Write-PrReviewCandidate $Bytes $ExpectedSha256 $root
}

function Write-PrReviewCandidate([byte[]]$Bytes,[string]$ExpectedSha256,[string]$Root) {
    $ErrorActionPreference='Stop'
    $profile=[Environment]::GetFolderPath('LocalApplicationData')
    $temp=[IO.Path]::GetTempPath()
    if ($Root -ine $profile -and $Root -ine $temp) { throw 'Unexpected review root' }
    if ($ExpectedSha256 -cnotmatch '^[0-9A-Fa-f]{64}\z') { throw 'Expected reviewed SHA-256' }
    $sha=[Security.Cryptography.SHA256]::Create()
    try { $digest=[BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
    if ($digest -ine $ExpectedSha256) { throw 'Unreviewed candidate bytes' }
    $manifest=[Text.UTF8Encoding]::new($false,$true).GetString($Bytes) | ConvertFrom-Json
    $proof=$manifest.messaging_readiness
    if ($manifest -isnot [pscustomobject] -or $manifest.schema_version -ne 2 -or
        $manifest.dispatchable -isnot [bool] -or $manifest.dispatchable -or
        $proof.status -cne 'validation_ready' -or !$proof.validation_message_id -or
        $proof.validation_payload_hash -cnotmatch '^[a-f0-9]{64}\z' -or
        ($proof.notification_count -isnot [int] -and $proof.notification_count -isnot [long]) -or
        $proof.notification_count -ne 0 -or !$proof.PSObject.Properties['manual_intervention'] -or
        !$proof.PSObject.Properties['lifecycle_completed_at_utc'] -or
        $null -ne $proof.manual_intervention -or $null -ne $proof.lifecycle_completed_at_utc) {
        throw 'Expected a disabled and unused validation candidate'
    }
    if (!$root -or ![IO.Path]::IsPathRooted($root)) { throw 'Local review root unavailable' }
    $directory=[IO.DirectoryInfo]::new([IO.Path]::Combine($root,"BYH-RoomReview-$digest"))
    $file=[IO.Path]::Combine($directory.FullName,'manifest.json')
    New-PrReviewDirectory $directory
    $stream=[IO.File]::Open($file,'CreateNew','Write','None')
    try { $stream.Write($Bytes,0,$Bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
    $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    Assert-PrReviewAccess $directory.FullName $sid $true
    Assert-PrReviewAccess $file $sid $false
    $actual=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
    if ($actual -ine $digest -or [IO.FileInfo]::new($file).Length -ne $Bytes.Length) { throw 'Review readback mismatch' }
    [pscustomobject]@{path=$file;sha256=$actual;bytes=$Bytes.Length;dispatchable=$false;installed=$false}
}
