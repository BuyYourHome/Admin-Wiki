# Disposable local fixture only. No Desktop, CLI, worker, or central reads.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$root = Split-Path -Parent $PSScriptRoot
. "$root\low-token\Common.ps1"
. "$root\RecipientEvidence.ps1"
. "$root\RecipientPickup.ps1"
. "$root\release\NotifiedEvidence.ps1"
function Assert-Refusal([scriptblock]$Action,[string]$Pattern) {
    try { $null = & $Action } catch {
        if ($_.Exception.Message -match $Pattern) { return }
        throw
    }
    throw "Expected refusal $Pattern"
}
function New-EvidenceRow($Pin,[string]$Tag,[string]$Phase) {
    [pscustomobject]@{
        message_id="message-$Tag"; dispatch_id="message-$Tag"; destination_task_id=$Pin.task_id
        payload_hash='a'*64; attempt_id=('lt-'+($Tag*32)); phase=$Phase
        adapter_release=$cfg.release; adapter_sha256=$cfg.adapter_sha256; worker_config_sha256=(Get-Digest $cfgJson)
        outcome=$null; submission_started_at_utc=$null; submission_completed_at_utc=$null; submission_evidence=$null
    }
}
function Get-Digest([string]$Text) { Get-PrEvidenceHash ([Text.Encoding]::UTF8.GetBytes($Text)) }
function Write-Fixture([string]$Path,[string]$Value) {
    Assert-PrEvidencePath $Path @{}
    [IO.File]::WriteAllText($Path,$Value,[Text.UTF8Encoding]::new($false))
}
$parent = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
$fixture = Join-Path $parent ('notice-'+[guid]::NewGuid().ToString('N'))
$work = "$fixture\low-token"
$production = "$work\production"
$frozen = "$work\notification-baseline\journal.json"
$original = "$work\releases\0.4.16.rollback\original.xml"
$journalPath = "$production\journal.json"
$rooms = Get-PrPickupRooms
$pins = @(
    [pscustomobject]@{project_room='Email Monitor'; task_id=$rooms['Email Monitor']}
    [pscustomobject]@{project_room='Invoice Entry'; task_id=$rooms['Invoice Entry']}
    [pscustomobject]@{project_room='Doc Scan'; task_id='fixture-docscan'}
)
$cfg = [pscustomobject]@{
    expected_machine='OFFICEASSIST'; expected_sid='fixture-sid'; owner='fixture'; generation='0.4.0'
    release='fixture'; adapter_sha256='a'*64
    state_directory=$production; client_path="$fixture\client.json"; destinations=$pins
    queue_path='\\WES-VIDEOEDITOR\BYH-PRMessaging$'
}
$cfgJson = $cfg | ConvertTo-Json -Depth 10
$clientData = [pscustomobject]@{schema_version=1; registrations=$pins; machine='OFFICEASSIST'; queue_path=$cfg.queue_path}
$old = [pscustomobject]@{
    schema_version=2; machine=$cfg.expected_machine; owner=$cfg.owner; generation=$cfg.generation; sid=$cfg.expected_sid
    created_at_utc='2026-01-01T00:00:00Z'; entries=@(
        (New-EvidenceRow $pins[1] '1' 'closed')
        (New-EvidenceRow $pins[2] '2' 'closed')
        (New-EvidenceRow $pins[0] '3' 'closed')
    )
}
$old.entries[0].outcome='RetiredFixture'
$old.entries[1].outcome='RetiredFixture'
$old.entries[2].outcome='NotClaimed'
$old.entries[2].dispatch_id='independent-alias'
$historic = New-EvidenceRow $pins[0] '7' 'closed'
$historic.outcome='NotClaimed'
$historic.dispatch_id='historic-alias'
$old.entries += $historic
$reservations = @()
$lastJson = '{"message_id":"prior-result","attempt_id":"prior-attempt","dispatch_id":"previous-alias"}'
$oldJson = $old | ConvertTo-Json -Depth 10
$oldMarker = $historic | Select-Object message_id,attempt_id | ConvertTo-Json
$oldName = $historic.message_id+'--'+$historic.attempt_id+'.json'
$testPins = [pscustomobject]@{
    Root=$fixture; Task=$pins[0].task_id; Config=(Get-Digest $cfgJson); Journal=(Get-Digest $oldJson); Rows=$old.entries.Count
    Last=(Get-Digest $lastJson); Original=(Get-Digest 'xml'); Markers=(Get-Digest ("xml"+[char]10+$oldName+':'+(Get-Digest $oldMarker)))
}
# Replace machine-only boundaries in this script scope. Real reader and file
# locks operate on fixture files. No arbitrary override exists on the reader.
function Get-PrNotifiedContext { $testPins }
function Assert-PrEvidencePath([string]$Path,[hashtable]$Checked) {
    if (![IO.Path]::GetFullPath($Path).StartsWith("$fixture\",[StringComparison]::OrdinalIgnoreCase)) {
        throw "Outside fixture $Path"
    }
}
function Assert-PrInstalledPickup { 'fixture-pair' }
function Assert-PrEvidenceTask { if (!$taskOK) { throw 'Task changed' } }
function Assert-PrEvidenceRelease {
    @{ 'low-token/config.json'=$cfg; 'low-token/holds.json'=[pscustomobject]@{holds=$reservations} }
}
$taskOK = $true
try {
    foreach ($dir in "$production\submissions","$work\notification-baseline","$work\releases\0.4.16.rollback","$work\releases\0.4.16\low-token") {
        [void][IO.Directory]::CreateDirectory($dir)
    }
    Write-Fixture "$work\releases\0.4.15.upgrade.lock" 'fixture'
    Write-Fixture "$production\worker.lock" 'fixture'
    $writer = [IO.File]::Open("$production\worker.lock",'Open','ReadWrite','None')
    try { Assert-Refusal { Open-PrNotificationReadLock $work 60 } 'Worker evidence busy' }
    finally { $writer.Dispose() }
    $reader = Open-PrNotificationReadLock $work 100
    $reader.Dispose()
    'PASS bounded lock wait and fresh read after release'
    Write-Fixture "$work\releases\0.4.16\low-token\config.json" $cfgJson
    Write-Fixture $cfg.client_path ($clientData | ConvertTo-Json -Depth 5)
    Write-Fixture $original 'xml'
    Write-Fixture "$production\last-cli-result.json" $lastJson
    Write-Fixture "$production\submissions\$oldName" $oldMarker
    Write-Fixture $journalPath $oldJson
    $base = Get-PrNotifiedEvidence -ForNormalPickup
    if ($base.approved -ne $false -or $base.Lock -or $base.Inputs -or $base.Holds.Count -ne 0 -or
        $base.UnresolvedMessageIds.Count -ne 0 -or
        ($base.BlockingMessageIds | Sort-Object) -join '/' -cne 'historic-alias/message-1/message-2/message-7/previous-alias/prior-result') { throw 'Wrong baseline' }
    Assert-Refusal { Assert-PrNotifiedEvidenceCurrent $base } 'Missing.*lock'
    $reservations = @([pscustomobject]@{project_room='Doc Scan'})
    Assert-Refusal { Get-PrNotifiedEvidence -ForNormalPickup } 'Unexpected permanent hold'
    $reservations = $null
    Assert-Refusal { Get-PrNotifiedEvidence -ForNormalPickup } 'Unexpected permanent hold'
    $reservations = @()
    'PASS both retirements stay protected and an explicit empty hold register is required'

    $added = New-EvidenceRow $pins[0] '4' 'submitted'
    $added.outcome = 'QueuedAwaitingReceipt'
    $added.dispatch_id='target-alias'
    $cliJson = [pscustomobject]@{message_id=$added.message_id; attempt_id=$added.attempt_id; thread_id=$added.destination_task_id} | ConvertTo-Json
    $added.submission_evidence = [pscustomobject]@{
        stderr_sha256=(Get-LtSha256 ''); stdout_sha256=(Get-LtSha256 ($cliJson+[Environment]::NewLine))
    }
    $current = $oldJson | ConvertFrom-Json
    $closed = New-EvidenceRow $pins[0] '6' 'closed'
    $closed.outcome='Delivered'
    $other = New-EvidenceRow $pins[1] '5' 'unresolved'
    $other.dispatch_id='other-alias'
    $current.entries += @($added,$other,$closed)
    $nowJson = $current | ConvertTo-Json -Depth 10
    Write-Fixture $journalPath $nowJson
    $argsForTarget = @{MessageId=$added.message_id; AttemptId=$added.attempt_id}
    Assert-Refusal { Get-PrNotifiedEvidence @argsForTarget } 'ReadAllBytes|not find'
    Write-Fixture $frozen $oldJson
    $markerPath = Get-LtSubmissionMarkerPath $production $added.message_id $added.attempt_id
    $markerJson = $added | Select-Object message_id,attempt_id | ConvertTo-Json
    $resultPath = "$production\cli-$($added.attempt_id).json"
    Write-Fixture $markerPath $markerJson
    Assert-Refusal { Get-PrNotifiedEvidence @argsForTarget } 'Unconfirmed'
    Write-Fixture $resultPath $cliJson
    Write-Fixture $markerPath ($markerJson | ConvertFrom-Json | Add-Member dispatch_id 'wrong-alias' -PassThru | ConvertTo-Json)
    Assert-Refusal { Get-PrNotifiedEvidence @argsForTarget } 'dispatch mismatch'
    Write-Fixture $markerPath $markerJson
    $retained = Get-PrNotifiedEvidence @argsForTarget -RetainLock
    try {
        if ($retained.approved -ne $false -or $retained.Digest -ceq $base.Digest -or
            $retained.Inputs.ResultJson -cne $cliJson -or $retained.Inputs.Markers.Count -ne 2 -or
            $retained.Inputs.Holds.Count -ne 0 -or $retained.Inputs.ConfigHash -cne $testPins.Config) { throw 'Invalid inputs' }
        Assert-PrNotifiedEvidenceCurrent $retained
        if (($retained.UnresolvedMessageIds | Sort-Object) -join '/' -cne 'message-4/message-5/other-alias') {
            throw 'Specific notification must retain unrelated exclusions without excluding its own dispatch'
        }
        $normal = Get-PrNotifiedEvidence -ForNormalPickup
        if ($normal.Digest -cne $retained.Digest -or $normal.Inputs -or
            ($normal.UnresolvedMessageIds | Sort-Object) -join '/' -cne 'message-4/message-5/other-alias/target-alias' -or
            ($normal.BlockingMessageIds | Sort-Object) -join '/' -cne 'historic-alias/message-1/message-2/message-4/message-5/message-6/message-7/other-alias/previous-alias/prior-result/target-alias') {
            throw 'Live extension lost a block'
        }
        Assert-Refusal { [IO.File]::Open("$production\worker.lock",'Open','ReadWrite','None').Dispose() } 'Open|access'
        $taskOK = $false
        Assert-Refusal { Assert-PrNotifiedEvidenceCurrent $retained } 'Task changed'
        $taskOK = $true
        Write-Fixture $resultPath ($cliJson+' ')
        Assert-Refusal { Assert-PrNotifiedEvidenceCurrent $retained } 'evidence changed'
        Assert-Refusal { Get-PrNotifiedEvidence @argsForTarget } 'Unconfirmed'
        Write-Fixture $resultPath $cliJson
        Assert-PrNotifiedEvidenceCurrent $retained
    } finally { $retained.Lock.Dispose() }
    Assert-Refusal { Assert-PrNotifiedEvidenceCurrent $retained } 'lock lost'
    'PASS appended work, raw result and marker binding, normal pickup exclusions, locked revalidation'

    $testPins.Task = $pins[1].task_id
    Assert-Refusal { Get-PrNotifiedEvidence @argsForTarget } 'Unconfirmed'
    $alternateCli = $cliJson.Replace($pins[0].task_id,$pins[1].task_id)
    $alternate = $nowJson | ConvertFrom-Json
    $alternate.entries[$testPins.Rows].destination_task_id = $pins[1].task_id
    $alternate.entries[$testPins.Rows].submission_evidence.stdout_sha256 = Get-LtSha256 ($alternateCli+[Environment]::NewLine)
    Write-Fixture $journalPath ($alternate | ConvertTo-Json -Depth 10)
    Write-Fixture $resultPath $alternateCli
    $alternateView = Get-PrNotifiedEvidence @argsForTarget
    if ($alternateView.approved -ne $false -or $alternateView.Holds.Count -ne 0 -or
        $alternateView.Inputs.ResultJson -cne $alternateCli) { throw 'Second owner did not preserve holds' }
    Write-Fixture $resultPath $cliJson
    Write-Fixture $journalPath ('['+$nowJson+']')
    Assert-Refusal { Get-PrNotifiedEvidence -ForNormalPickup } 'Invalid journal document'
    Write-Fixture $journalPath ($nowJson.Replace($cfg.adapter_sha256,'b'*64))
    Assert-Refusal { Get-PrNotifiedEvidence -ForNormalPickup } 'historical journal'
    $alternate.entries[$testPins.Rows].worker_config_sha256 = 'c'*64
    Write-Fixture $journalPath ($alternate | ConvertTo-Json -Depth 10)
    Assert-Refusal { Get-PrNotifiedEvidence -ForNormalPickup } 'appended journal'
    $testPins.Task = $pins[0].task_id
    $current.entries[0].phase = 'planned'
    Write-Fixture $journalPath ($current | ConvertTo-Json -Depth 10)
    Assert-Refusal { Get-PrNotifiedEvidence @argsForTarget } 'historical journal'
    Write-Fixture $journalPath $nowJson
    Write-Fixture "$production\submissions\$oldName" ($oldMarker+' ')
    Assert-Refusal { Get-PrNotifiedEvidence @argsForTarget } 'Historical submission inventory'
    Write-Fixture "$production\submissions\$oldName" $oldMarker
    Write-Fixture $frozen ($oldJson+' ')
    Assert-Refusal { Get-PrNotifiedEvidence @argsForTarget } 'Local evidence changed'
    Write-Fixture $frozen $oldJson
    Write-Fixture "$production\cli-duplicate.json" $cliJson
    Assert-Refusal { Get-PrNotifiedEvidence @argsForTarget } 'identity mismatch'
    foreach ($file in $cfg.client_path,"$production\worker.lock","$work\releases\0.4.15.upgrade.lock") {
        [IO.File]::Open($file,'Open','ReadWrite','None').Dispose()
    }
    'PASS reject wrong recipient, altered baseline, duplicate result, and release locks on failure'
} finally {
    $verified = (Resolve-Path -LiteralPath $fixture).Path
    if ((Split-Path -Parent $verified) -ieq $parent -and (Split-Path -Leaf $verified) -cmatch '^notice-[0-9a-f]{32}\z') {
        Remove-Item -LiteralPath $verified -Force -Recurse
    }
}
