# Offline release tests. No production entry, Windows tasks, CLI, queue or remote access.
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath("$PSScriptRoot\..")
. "$root\release\Preview-StudioUpgrade.ps1"
. "$root\release\Install-StudioSideBySide.ps1"
. "$root\StudioEvidence.ps1"
. "$root\low-token\Common.ps1"

function Confirm-StudioRefusal([scriptblock]$Run,[string]$Expected) {
    try { $null = & $Run } catch {
        if ($_.Exception.Message -notmatch $Expected) { throw }
        return
    }
    throw "Expected rejection of $Expected"
}

$pins = Get-StudioInstallPins
$report = [pscustomobject]@{
    scope='DisabledPreviewOnly'; approved=$false; enabled=$false; instances=0; current='0.4.8'; proposed='0.4.13'
    task_seconds=390; worker_seconds=180; adapter_seconds=20; cli_seconds=10; pins=4; jean_pinned=$false
    skills_current=$false; readiness='Pending'; journal=22; markers=9; matching_backup_contents=25
    baseline=$pins.baseline; inventory=$pins.inventory; local_evidence=$pins.local_evidence
    previous_config=$pins.previous_config; candidate_config=$pins.candidate_config
    cli=$pins.cli; signer=$pins.signer; source=$pins.source.PSObject.Copy(); task=$pins.task.PSObject.Copy()
    postcheck='PASS'; reverse_exact=$true; service_restored=$false
}
$report.task | Add-Member NoteProperty com_xml $pins.task.xml
$report.task | Add-Member NoteProperty export_xml $pins.task.xml
Assert-StudioInstallReview $report $pins
foreach ($key in 'previous_config','candidate_config','cli','signer','baseline','inventory','local_evidence','enabled','instances') {
    $changed = $report.PSObject.Copy()
    $changed.$key = 'changed'
    Confirm-StudioRefusal { Assert-StudioInstallReview $changed $pins } 'changed|state'
}
foreach ($group in 'source','task') {
    foreach ($field in $report.$group.PSObject.Properties.Name) {
        $changed = $report.PSObject.Copy()
        $changed.$group = $report.$group.PSObject.Copy()
        $changed.$group.$field = 'wrong'
        Confirm-StudioRefusal { Assert-StudioInstallReview $changed $pins } 'changed'
    }
}
Confirm-StudioRefusal { Invoke-StudioSideBySide 'NO' } 'Exact previewed config'
$locks = [pscustomobject]@{ Handles=[Collections.Generic.List[IO.FileStream]]::new(); Checked=@{}; Sid='offline' }
try {
    $current = Get-StudioPreviewSources $root
    if ((Get-StudioInstallSource $root $locks) -cne $current.inventory) { throw 'Source inventory mismatch' }
} finally { foreach ($handle in $locks.Handles) { $handle.Dispose() } }
foreach ($name in 'adapter','manager','jean','create') {
    if ($current.$name -cne $pins.source.$name) { throw "Reviewed WVE mismatch at $name" }
}
# Test local bytes separately from the fixed WESSTUDIO pins. No production paths.
$fixture = [pscustomobject][ordered]@{
    release='0.4.13'; package_sha256=$current.package; adapter_sha256=$current.adapter; fixture=$true
}
$local = [pscustomobject]@{ candidate_config=Get-StudioPreviewHash ($fixture | ConvertTo-Json -Depth 30); source=$current }
Confirm-StudioRefusal { Get-StudioInstallPayload $root $fixture $pins } 'Candidate byte'
$payload = Get-StudioInstallPayload $root $fixture $local
$wrong = [pscustomobject]@{ candidate_config=$local.candidate_config; source=$current.PSObject.Copy() }
$wrong.source.package = '0'*64
Confirm-StudioRefusal { Get-StudioInstallPayload $root $fixture $wrong } 'Package byte'

$parent = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$name = 'StudioOffline-' + [guid]::NewGuid().ToString('N')
$lab = [IO.Path]::Combine($parent,$name)
$null = New-Item -ItemType Directory -Path $lab -ErrorAction Stop
try {
    $pkg = "$lab\low-token"
    $null = New-Item -ItemType Directory -Path $pkg
    foreach ($item in Get-StudioInstallFiles) { [IO.File]::Copy("$root\$item","$lab\$item",$false) }
    Confirm-StudioRefusal { Assert-StudioInstallTree $lab $payload } 'Incomplete release'
    [IO.File]::WriteAllText("$pkg\config.json",$payload.Config,[Text.UTF8Encoding]::new($false))
    Assert-StudioInstallTree $lab $payload
    [IO.File]::WriteAllText("$pkg\extra.ps1",'unexpected')
    Confirm-StudioRefusal { Assert-StudioInstallTree $lab $payload } 'Unexpected release item'
    [IO.File]::Delete("$pkg\extra.ps1")
    [IO.File]::AppendAllText("$pkg\config.json","`n")
    Confirm-StudioRefusal { Assert-StudioInstallTree $lab $payload } 'Unexpected release item'
} finally {
    $actual = Get-Item -LiteralPath $lab -Force
    if ($actual.Parent.FullName -ine $parent -or $actual.Name -cne $name -or
        $actual.FullName -ine $lab -or ($actual.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected test path' }
    Remove-Item -LiteralPath $actual.FullName -Recurse -Force
}
'PASS offline Studio install review, 20 sources, staged nine-file fixture, rejections for drift, missing and extra files.'
