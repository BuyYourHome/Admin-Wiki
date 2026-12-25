# Offline. No production calls, account impersonation or real task inspection.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot\..\RecipientEvidence.ps1"
function Assert-Refusal([scriptblock]$Check, [string]$Expected) {
    try { & $Check | Out-Null } catch {
        if ($_.Exception.Message -match $Expected) { return }
        throw
    }
    throw "Expected refusal $Expected"
}
function New-EvidenceRow([string]$Id, [string]$Phase='closed', [string]$Outcome='NotClaimed') {
    [pscustomobject]@{
        message_id=$Id; dispatch_id=$Id; attempt_id="try-$Id"; destination_task_id="task-$Id"; payload_hash='a'*64
        phase=$Phase; outcome=$Outcome; submission_started_at_utc=$null; submission_completed_at_utc=$null; submission_evidence=$null
    }
}
$journal = @{entries=@(
    (New-EvidenceRow 'first' 'closed' 'RetiredFixture')
    (New-EvidenceRow 'second' 'submitted' 'QueuedAwaitingReceipt')
    (New-EvidenceRow 'prior' 'closed' 'Delivered')
    (New-EvidenceRow 'plan-only')
    (New-EvidenceRow 'claim-evidence')
    (New-EvidenceRow 'prior-marker')
)}
$journal.entries[4].submission_evidence=@{timed_out=$true}
$holds = @(foreach ($row in $journal.entries[1]) {
    @{message_id=$row.message_id; attempt_id=$row.attempt_id; payload_hash=$row.payload_hash; task_id=$row.destination_task_id}
})
$markers = @(@{message_id='prior-marker'},@{message_id='prior'})
$last = @{message_id='prior-result'}
$ids = @(Get-PrEvidenceBlocks $journal $holds $markers $last)
if ($ids.Count -ne 6 -or ($ids | Sort-Object) -join '/' -cne 'claim-evidence/first/prior/prior-marker/prior-result/second') {
    throw 'Wrong protected record set'
}
$journal.entries[4].submission_evidence=$false
if ('claim-evidence' -notin @(Get-PrEvidenceBlocks $journal $holds $markers $last)) {
    throw 'Malformed submission evidence must remain protected'
}
Assert-Refusal { Get-PrEvidenceBlocks $journal $holds $markers @{} } 'message_id|Unidentified'
Assert-Refusal { Get-PrEvidenceBlocks $journal @() $markers $last } 'Unreconciled'
Assert-Refusal { Get-PrEvidenceBlocks $journal @($holds[0],$holds[0]) $markers $last } 'Unreconciled'
$journal.entries[0].phase='planned'
Assert-Refusal { Get-PrEvidenceBlocks $journal $holds $markers $last } 'Unreconciled'
$journal.entries[0].phase='closed'
$holds[0].payload_hash = ('f'*64)
Assert-Refusal { Get-PrEvidenceBlocks $journal $holds $markers $last } 'disagree'
'PASS isolated holds, open attempts, submission evidence and prior deliveries. Closed NotClaimed alone is clear.'

$config = @{
    destinations=@(
        @{project_room='One';task_id='id-1'}
        @{project_room='Two';task_id='id-2'}
        @{project_room='Three';task_id='id-3'}
    )
    state_directory='C:\Fixture\low-token\production'; client_path='C:\Fixture\client.json'
    queue_path='\\WES-VIDEOEDITOR\BYH-PRMessaging$'
}
$client = @{schema_version=1; machine='OFFICEASSIST'; queue_path=$config.queue_path; registrations=$config.destinations}
Assert-PrEvidenceClient $config $client 'C:\Fixture'
$registered = ConvertFrom-PrEvidenceJson ([Text.Encoding]::UTF8.GetBytes(($client | ConvertTo-Json -Depth 8)))
Assert-PrEvidenceClient $config $registered 'C:\Fixture'
$registered.registrations[1].task_id = @('id-2')
Assert-Refusal { Assert-PrEvidenceClient $config $registered 'C:\Fixture' } 'Malformed'
$registered.schema_version = $true
Assert-Refusal { Assert-PrEvidenceClient $config $registered 'C:\Fixture' } 'Unexpected'
$registered.schema_version = 1
$registered.queue_path = @($config.queue_path)
Assert-Refusal { Assert-PrEvidenceClient $config $registered 'C:\Fixture' } 'Unexpected'
$client.registrations += @{project_room='Other'; task_id='id-2'}
Assert-Refusal { Assert-PrEvidenceClient $config $client 'C:\Fixture' } 'conflicting'
Assert-Refusal { Assert-PrEvidenceClient $config $client 'C:\Untrusted' } 'Unexpected'
Assert-Refusal { Assert-PrEvidencePath 'C:\Fixture\outside.json' @{} } 'Nonlocal'
$sets = (Get-Command Get-PrRecipientEvidence).ParameterSets
if ($sets.Count -ne 2 -or 'RetainLock' -in ($sets | Where-Object Name -eq 'Review').Parameters.Name) {
    throw 'Unexpected dispatcher lock authority'
}
'PASS registration, path and Dispatcher review boundaries.'

$tempRoot = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
$fixture = Join-Path $tempRoot ('byh-evidence-'+[guid]::NewGuid().ToString('N'))
try {
    [void][IO.Directory]::CreateDirectory("$fixture\production")
    [void][IO.Directory]::CreateDirectory("$fixture\releases")
    $upgrade = "$fixture\releases\0.4.15.upgrade.lock"
    $worker = "$fixture\production\worker.lock"
    $clientFile = "$fixture\client.json"
    $release = "$fixture\releases\0.4.16"
    $skillFiles = @()
    # Exercise the real file operations with a temporary ACL boundary only.
    function Assert-PrEvidencePath([string]$Path,[hashtable]$Checked) {
        # PowerShell 7 can return the package folder's actual case instead of the spelling in TEMP.
        if ($Path -inotin $skillFiles -and $Path -inotin $upgrade,$worker,$clientFile,$release,"$release\low-token","$release\low-token\extra") {
            throw "Outside fixture $Path (expected $release)"
        }
    }
    foreach ($name in 'email-monitor','invoice-entry') {
        [void][IO.Directory]::CreateDirectory("$fixture\source\$name")
        [void][IO.Directory]::CreateDirectory("$fixture\installed\$name")
        $skillFiles += "$fixture\installed\$name\SKILL.md"
        [IO.File]::WriteAllText("$fixture\source\$name\SKILL.md","$name release\recipient-operations.md")
        [IO.File]::WriteAllText($skillFiles[-1],'prior')
    }
    $testPair = { Assert-PrInstalledPickup "$fixture\source" "$fixture\installed" @{} }
    Assert-Refusal $testPair 'changed'
    [IO.File]::Copy("$fixture\source\email-monitor\SKILL.md",$skillFiles[0],$true)
    Assert-Refusal $testPair 'changed'
    [IO.File]::Copy("$fixture\source\invoice-entry\SKILL.md",$skillFiles[1],$true)
    if ((& $testPair) -cnotmatch '^[0-9A-F]{64}/[0-9A-F]{64}$') { throw 'Missing pair' }
    'PASS source-only and partial installation disabled, both installed copies verified.'
    [void][IO.Directory]::CreateDirectory("$release\low-token")
    Assert-Refusal { Assert-PrEvidenceRelease $release @{} } 'Incomplete'
    [void][IO.Directory]::CreateDirectory("$release\low-token\extra")
    Assert-Refusal { Assert-PrEvidenceRelease $release @{} } 'Unexpected release directory'
    [IO.File]::WriteAllText($clientFile,'abc')
    [IO.File]::WriteAllText($upgrade,'upgrade')
    Assert-Refusal { Open-PrEvidenceLock $fixture @{} } 'Open|find'
    if ([IO.File]::Exists($worker)) { throw 'Missing file was created' }
    [IO.File]::WriteAllText($worker,'abc')
    $sha = 'BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD'
    if ((Read-PrEvidenceBytes $worker @{} $sha).Length -ne 3) { throw 'Evidence bytes changed' }
    Assert-Refusal { Read-PrEvidenceBytes $worker @{} ('0'*64) } 'Local evidence changed'
    $lock = Open-PrEvidenceLock $fixture @{}
    try {
        $lock.Client = [IO.File]::Open($clientFile,'Open','Read','Read')
        $null = Read-PrEvidenceBytes $clientFile @{} $sha
        $second = Open-PrEvidenceLock $fixture @{}
        $second.Dispose()
        foreach ($path in $upgrade,$worker,$clientFile) {
            Assert-Refusal { [IO.File]::Open($path,'Open','ReadWrite','None').Dispose() } 'Open|access'
        }
    } finally { $lock.Dispose() }
    [IO.File]::Open($clientFile,'Open','ReadWrite','None').Dispose()
    $writer = [IO.File]::Open($worker,'Open','ReadWrite','None')
    try {
        Assert-Refusal { Open-PrEvidenceLock $fixture @{} } 'Open|access'
        [IO.File]::Open($upgrade,'Open','ReadWrite','None').Dispose()
    } finally { $writer.Dispose() }
    if ([IO.File]::ReadAllText($worker) -cne 'abc' -or [IO.File]::ReadAllText($upgrade) -cne 'upgrade') {
        throw 'Lock file modified'
    }
    'PASS read-only shared lock, exact digest, contention and release on error.'
} finally {
    $resolved = (Resolve-Path -LiteralPath $fixture).Path
    if ((Split-Path -Parent $resolved) -eq $tempRoot -and (Split-Path -Leaf $resolved) -cmatch '^byh-evidence-[0-9a-f]{32}$') {
        Remove-Item -LiteralPath $resolved -Recurse -Force
    }
}
