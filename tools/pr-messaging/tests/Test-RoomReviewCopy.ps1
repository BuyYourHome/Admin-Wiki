# Synthetic review in the local TEMP directory only. Never read installed state.
$ErrorActionPreference='Stop'
. "$PSScriptRoot\..\release\RoomReviewCopy.ps1"
$temp=[IO.Path]::GetTempPath()
$test=[pscustomobject]@{
    schema_version=2; project_room='Fixture Archive'; dispatchable=$false
    messaging_readiness=[pscustomobject]@{
        status='validation_ready'; validation_message_id=('fixture-'+[guid]::NewGuid().ToString('N'))
        validation_payload_hash='e'*64; notification_count=0; manual_intervention=$null; lifecycle_completed_at_utc=$null
    }
}
$bytes=[Text.Encoding]::UTF8.GetBytes(($test | ConvertTo-Json -Depth 6))
$sha=[Security.Cryptography.SHA256]::Create()
try { $digest=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant() }
finally { $sha.Dispose() }
$path=[IO.Path]::GetFullPath([IO.Path]::Combine($temp,"BYH-RoomReview-$digest"))
$file=[IO.Path]::Combine($path,'manifest.json')
if ($temp.StartsWith('\\') -or [IO.Path]::GetDirectoryName($path) -ine $temp.TrimEnd('\') -or
    (Test-Path -LiteralPath $path)) { throw 'Expected unused local test path' }
try {
    $failure=$null
    try { Write-PrReviewCandidate $bytes ('0'*64) $temp } catch { $failure=$_.Exception.Message }
    if ($failure -cne 'Unreviewed candidate bytes') { throw 'Changed bytes not rejected' }
    $result=Write-PrReviewCandidate $bytes $digest $temp
    if ($result.sha256 -ine $digest -or $result.path -ine $file -or $result.bytes -ne $bytes.Length -or
        $result.installed -or $result.dispatchable) { throw 'Wrong review output' }
    $failure=$null
    try { Write-PrReviewCandidate $bytes $digest $temp } catch { $failure=$_.Exception.Message }
    if ($failure -cne 'Preserve existing review directory' -or
        (Get-FileHash -LiteralPath $file).Hash -ine $digest) { throw 'Expected duplicate refusal and unchanged file' }
    'PASS protected directory, file readback, hash rejection and duplicate refusal.'
} finally {
    if ([IO.Directory]::Exists($path) -and !([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint)) {
        if ([IO.File]::Exists($file) -and !([IO.File]::GetAttributes($file) -band [IO.FileAttributes]::ReparsePoint) -and
            (Get-FileHash -LiteralPath $file).Hash -ieq $digest) { [IO.File]::Delete($file) }
        [IO.Directory]::Delete($path,$false)
    }
}
if (Test-Path -LiteralPath $path) { throw 'Temporary directory remains' }
