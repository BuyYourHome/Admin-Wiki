[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("Initialize", "Send", "Get", "List", "ReviewPickup", "AcceptPickup", "StartAttempt", "MarkAttempt", "Accept", "StartProcessing", "Update", "Complete", "Block", "NeedsWes", "Reject", "SyncSpool", "Health", "AdministrativeRetireSyntheticPair", "AdministrativeCloseSuperseded", "AdministrativeCloseExhaustedAmbiguous", "AdministrativeCancelAuthorizedStatus", "AdministrativeCancelAcknowledgedStatus", "AdministrativeQuarantineIntegrityFailure", "ReconcileProvenPreSubmissionFailure", "ConditionalClaim", "ReconcileAttempt")]
    [string]$Action,

    [string]$QueuePath = "\\WES-VIDEOEDITOR\BYH-PRMessaging$",
    [string]$SpoolPath = (Join-Path $env:LOCALAPPDATA "BuyYourHome\PRMessaging\spool"),
    [string]$MessageId,
    [string]$DispatchId,
    [ValidateSet("request", "question", "status", "decision", "result", "improvement")]
    [string]$MessageType,
    [string]$ParentMessageId,
    [string]$SourceProjectRoom,
    [string]$SourceTaskId,
    [string]$DestinationProjectRoom,
    [string]$DestinationTaskId,
    [string]$SourceMachine = $env:COMPUTERNAME,
    [string]$DestinationMachine,
    [string]$AuthorizationJson = "{}",
    [string]$ReferencesJson = "[]",
    [string]$PayloadJson = "{}",
    [string]$ResultJson = "{}",
    [string]$ActorProjectRoom,
    [string]$ActorTaskId,
    [string]$Detail,
    [string]$AttemptId,
    [string]$ExpectedRecordVersion,
    [ValidateSet("DeliveryAmbiguous", "NotDelivered", "Failed")]
    [string]$AttemptOutcome,
    [string]$State,
    [int]$MaxAttempts = 3,
    [switch]$ForceOffline,
    [string]$TransportOwner,[string]$Generation,[string]$Mode,
    [string]$ClientConfigPath,[string]$ManifestDirectory,
    [string]$ExpectedHash,[string]$ExpectedVersion,[string]$ExpectedConfigHash,
    [string]$AuthorizationReference,
    [string]$WorkerConfigPath,
    [string[]]$BlockingMessageId = @(),
    [switch]$EvidenceReviewed,
    [switch]$DocScanPickup,
    [switch]$StudioPickup,
    [string]$ExpectedStudioReview,
    [switch]$Received,
    [object[]]$PriorEffects,
    [string]$ExpectedScanReview,
    [switch]$RequireReviewedStart
)

$ErrorActionPreference = "Stop"
. "$PSScriptRoot\Message-Integrity.ps1"

function Get-UtcTimestamp { [DateTime]::UtcNow.ToString("o") }

function ConvertFrom-RequiredJson {
    param([string]$Json, [string]$Name)
    try { return $Json | ConvertFrom-Json }
    catch { throw "$Name must be valid JSON: $($_.Exception.Message)" }
}

function Assert-MessageId {
    param([string]$Id)
    if ([string]::IsNullOrWhiteSpace($Id) -or $Id -notmatch '^[A-Za-z0-9][A-Za-z0-9._-]{2,127}$') {
        throw "MessageId is required and must use only letters, numbers, dots, underscores, or hyphens."
    }
}

function Get-RecordPath {
    param([string]$Root, [string]$Id)
    Assert-MessageId -Id $Id
    Join-Path (Join-Path $Root "records") "$Id.json"
}

function Get-Sha256 {
    param([string]$Text)
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
        ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace("-", "").ToLowerInvariant()
    }
    finally { $sha.Dispose() }
}

function Get-PayloadHash {
    param($Source, $Destination, $Authorization, $References, $Payload, [string]$Type, [string]$ParentId)
    $canonical = [ordered]@{
        message_type = $Type
        parent_message_id = $ParentId
        source = $Source
        destination = $Destination
        authorization = $Authorization
        references = $References
        payload = $Payload
    } | ConvertTo-Json -Depth 30 -Compress
    Get-Sha256 -Text $canonical
}

function Read-Record {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { throw "Message record not found: $Path" }
    # Queue records are UTF-8 JSON. Windows PowerShell 5.1 otherwise treats a
    # BOM-less file as the active ANSI code page and changes immutable text.
    Get-Content -Raw -LiteralPath $Path -Encoding UTF8 | ConvertFrom-Json
}

function Write-JsonAtomic {
    param([string]$Path, $Value)
    $directory = Split-Path -Parent $Path
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
    $tempPath = Join-Path $directory ("." + [IO.Path]::GetFileName($Path) + "." + [guid]::NewGuid().ToString("N") + ".tmp")
    $Value | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $tempPath -Encoding UTF8
    Move-Item -LiteralPath $tempPath -Destination $Path -Force
}

function Invoke-WithQueueLock {
    param([scriptblock]$Operation)
    if (-not (Test-Path -LiteralPath $QueuePath)) { throw "Central PR messaging host is unavailable: $QueuePath" }
    $lockPath = Join-Path $QueuePath ".queue.lock"
    $deadline = [DateTime]::UtcNow.AddSeconds(15)
    $stream = $null
    while ($null -eq $stream -and [DateTime]::UtcNow -lt $deadline) {
        try {
            $stream = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
        }
        catch [IO.IOException] { Start-Sleep -Milliseconds 200 }
    }
    if ($null -eq $stream) { throw "Timed out waiting for the cross-machine PR messaging lock." }
    try { & $Operation }
    finally { $stream.Dispose() }
}

function Add-Event {
    param($Record, [string]$Event, [string]$EventDetail, [string]$ProjectRoom, [string]$TaskId)
    $events = @($Record.events)
    $events += [pscustomobject][ordered]@{
        at_utc = Get-UtcTimestamp
        event = $Event
        detail = if ([string]::IsNullOrWhiteSpace($EventDetail)) { $null } else { $EventDetail }
        actor = [pscustomobject][ordered]@{ project_room = $ProjectRoom; task_id = $TaskId; machine = $env:COMPUTERNAME }
    }
    $Record.events = $events
    $Record.updated_at_utc = Get-UtcTimestamp
}

function Assert-DestinationActor {
    param($Record)
    if (-not [string]::IsNullOrWhiteSpace($ActorProjectRoom) -and $ActorProjectRoom -ne $Record.destination.project_room) {
        throw "ActorProjectRoom does not match the destination Project Room."
    }
    if (-not [string]::IsNullOrWhiteSpace($ActorTaskId) -and $ActorTaskId -ne $Record.destination.task_id) {
        throw "ActorTaskId does not match the destination task."
    }
}

function New-MessageRecord {
    $authorization = ConvertFrom-RequiredJson -Json $AuthorizationJson -Name "AuthorizationJson"
    $references = ConvertFrom-RequiredJson -Json $ReferencesJson -Name "ReferencesJson"
    $payload = ConvertFrom-RequiredJson -Json $PayloadJson -Name "PayloadJson"
    if ($null -eq $MessageType) { throw "MessageType is required for Send." }
    foreach ($required in @($SourceProjectRoom, $SourceTaskId, $DestinationProjectRoom, $DestinationTaskId, $DestinationMachine)) {
        if ([string]::IsNullOrWhiteSpace($required)) { throw "Source and destination Project Room/task fields and DestinationMachine are required for Send." }
    }
    if ($MaxAttempts -lt 1) { throw "MaxAttempts must be at least 1." }
    $source = [pscustomobject][ordered]@{ project_room = $SourceProjectRoom; task_id = $SourceTaskId; machine = $SourceMachine }
    $destination = [pscustomobject][ordered]@{ project_room = $DestinationProjectRoom; task_id = $DestinationTaskId; machine = $DestinationMachine }
    $now = Get-UtcTimestamp
    [pscustomobject][ordered]@{
        schema_version = 1
        message_id = $MessageId
        dispatch_id = if ([string]::IsNullOrWhiteSpace($DispatchId)) { $null } else { $DispatchId }
        message_type = $MessageType
        parent_message_id = if ([string]::IsNullOrWhiteSpace($ParentMessageId)) { $null } else { $ParentMessageId }
        source = $source
        destination = $destination
        authorization = $authorization
        references = @($references)
        payload = $payload
        payload_hash = Get-PayloadHash -Source $source -Destination $destination -Authorization $authorization -References @($references) -Payload $payload -Type $MessageType -ParentId $ParentMessageId
        state = "Queued"
        authoritative = $true
        created_at_utc = $now
        updated_at_utc = $now
        max_attempts = $MaxAttempts
        attempt_count = 0
        attempts = @()
        status_updates = @()
        receipt = $null
        result = $null
        events = @([pscustomobject][ordered]@{
            at_utc = $now
            event = "Created"
            detail = "Durable message created before task notification."
            actor = $source
        })
    }
}

function Read-WorkflowAncestor([string]$Id) {
    $path = Get-RecordPath $QueuePath $Id
    if (!(Test-Path -LiteralPath $path -PathType Leaf -ErrorAction Stop)) { throw 'WorkflowAncestorMismatch' }
    Read-Record $path
}

function Test-StudioHandoff($Row) {
    if ($Row.source.project_room -notin 'Jean Wright','Create PR') { return $false }
    . "$PSScriptRoot\low-token\Common.ps1"
    Test-LtStudioHandoff $Row
}

function Test-StudioProductionPath {
    if ($QueuePath -ceq '\\WES-VIDEOEDITOR\BYH-PRMessaging$') { return $true }
    # A lab queue must be an isolated, marked directory directly in local TEMP.
    $tmp=[IO.Path]::GetTempPath().TrimEnd('\')
    if ($tmp.StartsWith('\\') -or [IO.Path]::GetDirectoryName($QueuePath) -ine $tmp -or
        [IO.Path]::GetFileName($QueuePath) -cnotmatch '^ws-[0-9a-f]{10}\z' -or
        !(Test-Path -LiteralPath "$QueuePath\.studio-fixture" -PathType Leaf)) { throw 'Noncanonical studio path' }
    foreach ($path in $QueuePath,"$QueuePath\records","$QueuePath\.studio-fixture") {
        if ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked studio path' }
    }
    return $false
}

function Assert-StudioSender($Row) {
    Import-Module "$PSScriptRoot\StudioPickup.psm1" -Scope Local -ErrorAction Stop
    . "$PSScriptRoot\low-token\Common.ps1"
    . "$PSScriptRoot\StudioOwner.ps1"
    . "$PSScriptRoot\StudioEvidence.ps1"
    $ActorProjectRoom=$Row.source.project_room
    $ActorTaskId=$Row.source.task_id
    $null=Read-PrStudioOwner
    $local=Get-PrStudioEvidence
    if ($Row.message_id -in $local.BlockingMessageIds -or $Row.dispatch_id -in $local.BlockingMessageIds -or
        ($Row.parent_message_id -and $Row.parent_message_id -in $local.UnresolvedMessageIds)) { throw 'Reconcile setup submission first' }
}

function Write-CentralMessage {
    param($Record)
    if (Test-PrRetiredNotice $Record.message_id $Record.dispatch_id $null) { throw 'RetiredNoticeNoReplay' }
    $studio=Test-StudioHandoff $Record
    if ($studio -and (Test-StudioProductionPath)) { Assert-StudioSender $Record }
    Invoke-WithQueueLock {
        $path = Get-RecordPath -Root $QueuePath -Id $Record.message_id
        $tracked = 'pr-workflow-v1' -in $Record.references.reference_id
        if ($tracked) { Import-Module "$PSScriptRoot\ProjectRoomWorkflow.psm1" -Scope Local }
        if (Test-Path -LiteralPath $path) {
            $existing = Read-Record -Path $path
            if ($existing.payload_hash -ne $Record.payload_hash) { throw "MessageId already exists with different immutable content: $($Record.message_id)" }
            if ($tracked) {
                Assert-PrWorkflowMessage -Record $Record -LocalOnly
                Assert-PrWorkflowMessage -Record $existing -LocalOnly
            }
            $existing
            return
        }
        # Check only the named records while locked. No inventory scan or second store.
        if ($tracked) { Assert-PrWorkflowMessage -Record $Record -LocalOnly }
        if ($tracked -and $Record.parent_message_id) {
            $link = $Record.references | Where-Object { $_.reference_id -ceq 'pr-workflow-v1' }
            $parent = Read-WorkflowAncestor $Record.parent_message_id
            $root = if ($link.root_message_id -ceq $Record.parent_message_id) { $parent }
                    else { Read-WorkflowAncestor $link.root_message_id }
            Assert-PrWorkflowMessage -Record $Record -ParentRecord $parent -RootRecord $root
        }
        if ($studio) {
            Import-Module "$PSScriptRoot\StudioPickup.psm1" -Scope Local -ErrorAction Stop
            Assert-PrStudioMessage -Record $Record -Parent $parent
        }
        $Record.state = "Queued"
        $Record.authoritative = $true
        Write-JsonAtomic -Path $path -Value $Record
        $Record
    }
}

function Write-Acceptance($Record) {
    $Record.state = "Accepted"
    $Record.receipt = [pscustomobject][ordered]@{
        message_id = $Record.message_id; dispatch_id = $Record.dispatch_id; payload_hash = $Record.payload_hash
        accepted_at_utc = Get-UtcTimestamp; project_room = $Record.destination.project_room
        task_id = $Record.destination.task_id; machine = $env:COMPUTERNAME; detail = $Detail
    }
    Add-Event -Record $Record -Event "Accepted" -EventDetail $Detail -ProjectRoom $Record.destination.project_room -TaskId $Record.destination.task_id
}

if ($StudioPickup -or $PSBoundParameters.ContainsKey('ExpectedStudioReview')) {
    if (!$StudioPickup -or $DocScanPickup -or $PSBoundParameters.ContainsKey('ExpectedScanReview') -or
        $Action -cnotin 'ReviewPickup','AcceptPickup' -or !$PSBoundParameters.ContainsKey('PriorEffects') -or
        $null -eq $PriorEffects -or ($Action -ceq 'ReviewPickup' -and $ExpectedStudioReview) -or
        ($Action -ceq 'AcceptPickup' -and ($Received -or !$EvidenceReviewed -or $ExpectedStudioReview -cnotmatch '^[a-f0-9]{64}\z'))) {
        throw 'Invalid studio owner review arguments'
    }
} elseif ($DocScanPickup -or $Received -or $PSBoundParameters.ContainsKey('PriorEffects') -or $PSBoundParameters.ContainsKey('ExpectedScanReview')) {
    if (!$DocScanPickup -or $Action -cnotin 'ReviewPickup','AcceptPickup' -or
        !$PSBoundParameters.ContainsKey('PriorEffects') -or $null -eq $PriorEffects -or
        ($Action -ceq 'AcceptPickup' -and ($Received -or !$EvidenceReviewed -or $ExpectedScanReview -cnotmatch '^[a-f0-9]{64}\z')) -or
        ($Action -ceq 'ReviewPickup' -and $ExpectedScanReview)) { throw 'Invalid Doc Scan owner review arguments' }
}
if ($Action -in 'ReviewPickup','AcceptPickup') {
    # Receiver intake only. Keep legacy notification handling separate.
    . "$PSScriptRoot\low-token\Common.ps1"
    . "$PSScriptRoot\RecipientEvidence.ps1"
    . "$PSScriptRoot\RecipientPickup.ps1"
    Import-Module "$PSScriptRoot\ProjectRoomDeferrals.psm1" -Scope Local -ErrorAction Stop
    if ($StudioPickup) {
        . "$PSScriptRoot\StudioEvidence.ps1"
        . "$PSScriptRoot\StudioOwner.ps1"
        Import-Module "$PSScriptRoot\StudioPickup.psm1" -Scope Local -ErrorAction Stop
        Invoke-PrStudioPickup | ConvertTo-Json -Depth 8 -Compress
        return
    }
    if ($DocScanPickup) {
        . "$PSScriptRoot\DocScanOwner.ps1"
        Import-Module "$PSScriptRoot\release\DocScanPickup.psm1" -Scope Local -ErrorAction Stop
        Invoke-PrScanPickup | ConvertTo-Json -Depth 8 -Compress
        return
    }
    Invoke-PrPickup | ConvertTo-Json -Depth 8 -Compress
    return
}

if ($Action -eq "Initialize") {
    New-Item -ItemType Directory -Path (Join-Path $QueuePath "records") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $QueuePath "health") -Force | Out-Null
    [pscustomobject]@{ result = "Initialized"; queue_path = $QueuePath; machine = $env:COMPUTERNAME } | ConvertTo-Json
    return
}

if ($Action -eq "Send") {
    Assert-MessageId -Id $MessageId
    if (Test-PrRetiredNotice $MessageId $DispatchId $null) { throw 'RetiredNoticeNoReplay' }
    $record = New-MessageRecord
    if (-not $ForceOffline -and (Test-Path -LiteralPath $QueuePath)) {
        Write-CentralMessage -Record $record | ConvertTo-Json -Depth 30
        return
    }
    if (Test-StudioHandoff $record) { throw 'Studio setup requires online reconciliation. No spool or replay.' }
    if ('pr-workflow-v1' -in $record.references.reference_id) {
        Import-Module "$PSScriptRoot\ProjectRoomWorkflow.psm1" -Scope Local
        Assert-PrWorkflowMessage -Record $record -LocalOnly
    }
    New-Item -ItemType Directory -Path $SpoolPath -Force | Out-Null
    $record.state = "Pending Host"
    $record.authoritative = $false
    Add-Event -Record $record -Event "Spooled" -EventDetail "Central host unavailable; message is not delivered." -ProjectRoom $SourceProjectRoom -TaskId $SourceTaskId
    $spoolRecordPath = Join-Path $SpoolPath "$MessageId.json"
    if (Test-Path -LiteralPath $spoolRecordPath) {
        $existing = Read-Record -Path $spoolRecordPath
        if ($existing.payload_hash -ne $record.payload_hash) { throw "Spool already contains MessageId with different content: $MessageId" }
        if ('pr-workflow-v1' -in $record.references.reference_id) { Assert-PrWorkflowMessage -Record $existing -LocalOnly }
        $existing | ConvertTo-Json -Depth 30
        return
    }
    Write-JsonAtomic -Path $spoolRecordPath -Value $record
    $record | ConvertTo-Json -Depth 30
    return
}

if ($Action -eq "SyncSpool") {
    if (-not (Test-Path -LiteralPath $QueuePath)) { throw "Central PR messaging host is unavailable: $QueuePath" }
    New-Item -ItemType Directory -Path $SpoolPath -Force | Out-Null
    $synced = @()
    $heldLinks = @()
    Get-ChildItem -LiteralPath $SpoolPath -Filter "*.json" -File -ErrorAction SilentlyContinue | ForEach-Object {
        $spooled = Read-Record -Path $_.FullName
        if (Test-PrRetiredNotice $spooled.message_id $spooled.dispatch_id $null) {
            Write-Warning 'Retired notice preserved in spool. No replay.'
            return
        }
        # Isolate only known reference failures before publication. An unknown
        # write outcome, I/O error or unavailable host must still stop the sync.
        try {
            $central = Write-CentralMessage -Record $spooled
        } catch {
            if ('pr-workflow-v1' -notin $spooled.references.reference_id -or
                $_.Exception.Message -cnotmatch '^(InvalidWorkflow[A-Za-z]+|Workflow[A-Za-z]+Mismatch|UnexpectedWorkflowFields|WorkflowReferenceMissingOrRepeated)$') {
                throw
            }
            $heldLinks += (Get-PrMessageDigest $spooled.message_id).Substring(0,16)
            return
        }
        if ($central.payload_hash -ne $spooled.payload_hash) { throw "Central hash mismatch for $($spooled.message_id)." }
        Remove-Item -LiteralPath $_.FullName -Force
        $synced += $spooled.message_id
    }
    $summary = [ordered]@{ result = "Synced"; count = $synced.Count; message_ids = $synced }
    if ($heldLinks.Count) { $summary.result = 'Partial'; $summary.deferred_workflow_refs = $heldLinks }
    [pscustomobject]$summary | ConvertTo-Json -Depth 10
    return
}

if ($Action -eq "Health") {
    $available = Test-Path -LiteralPath $QueuePath
    $records = @()
    if ($available) {
        $records = @(Get-ChildItem -LiteralPath (Join-Path $QueuePath "records") -Filter "*.json" -File -ErrorAction SilentlyContinue | ForEach-Object { Read-Record -Path $_.FullName })
    }
    $spooledCount = @(Get-ChildItem -LiteralPath $SpoolPath -Filter "*.json" -File -ErrorAction SilentlyContinue).Count
    [pscustomobject]@{
        host = "WES-VIDEOEDITOR"
        queue_path = $QueuePath
        available = $available
        total_messages = $records.Count
        attention_messages = @($records | Where-Object { $_.state -in @("Delivery Ambiguous", "Blocked", "Needs Wes", "Rejected as Wrong Room") }).Count
        pending_local_spool = $spooledCount
        checked_at_utc = Get-UtcTimestamp
    } | ConvertTo-Json
    return
}

if (-not (Test-Path -LiteralPath $QueuePath)) { throw "Central PR messaging host is unavailable: $QueuePath" }

if ($Action -eq "List") {
    $items = @(Get-ChildItem -LiteralPath (Join-Path $QueuePath "records") -Filter "*.json" -File -ErrorAction SilentlyContinue | ForEach-Object { Read-Record -Path $_.FullName })
    if (-not [string]::IsNullOrWhiteSpace($DestinationMachine)) { $items = @($items | Where-Object { $_.destination.machine -eq $DestinationMachine }) }
    if (-not [string]::IsNullOrWhiteSpace($DestinationProjectRoom)) { $items = @($items | Where-Object { $_.destination.project_room -eq $DestinationProjectRoom }) }
    if (-not [string]::IsNullOrWhiteSpace($DestinationTaskId)) { $items = @($items | Where-Object { $_.destination.task_id -eq $DestinationTaskId }) }
    if (-not [string]::IsNullOrWhiteSpace($State)) { $items = @($items | Where-Object { $_.state -eq $State }) }
    ConvertTo-Json -InputObject @($items | Sort-Object created_at_utc) -Depth 30
    return
}

Assert-MessageId -Id $MessageId
Invoke-WithQueueLock {
    $recordPath = Get-RecordPath -Root $QueuePath -Id $MessageId
    $record = Read-Record -Path $recordPath
    if ($Action -eq "Get") { $record | ConvertTo-Json -Depth 30; return }
    $studio=Test-StudioHandoff $record
    if ($studio -and $Action -in 'Accept','StartAttempt') {
        throw 'Monitored setup requires reviewed studio owner pickup'
    }
    if ($studio -and $Action -in 'StartProcessing','Update','Complete','Block','NeedsWes','Reject') {
        . "$PSScriptRoot\low-token\Common.ps1"
        Import-Module "$PSScriptRoot\StudioPickup.psm1" -Scope Local -ErrorAction Stop
        Import-Module "$PSScriptRoot\ProjectRoomDeferrals.psm1" -Scope Local -ErrorAction Stop
        if ($ActorTaskId -cne $env:CODEX_THREAD_ID -or $ActorTaskId -cne $record.destination.task_id -or
            $ActorProjectRoom -cne $record.destination.project_room -or $env:COMPUTERNAME -cne 'WESSTUDIO' -or
            $record.message_id -cne $MessageId -or $ExpectedHash -cne $record.payload_hash -or
            $ExpectedVersion -cne (Get-LtVersion $record) -or !(Test-PrOwnedWork $record) -or
            ($Action -eq 'StartProcessing' -and !$RequireReviewedStart)) { throw 'Reviewed studio owner required' }
        if (Test-StudioProductionPath) {
            . "$PSScriptRoot\StudioOwner.ps1"
            $null=Read-PrStudioOwner
        }
        if ((Get-PrControl $record) -and !($Action -eq 'Update' -and $Detail -cmatch '^PR-(REVIEW|RESUME)/')) {
            throw 'Setup deferred. Verify the original decision before continuing.'
        }
        $parent=if ($record.parent_message_id) { Read-WorkflowAncestor $record.parent_message_id }
        Assert-PrStudioMessage -Record $record -Parent $parent
    }
    $trackedScan = $record.destination.machine -ceq 'OFFICEASSIST' -and 'pr-workflow-v1' -in $record.references.reference_id -and
        (($record.destination.project_room -ceq 'Doc Scan' -and $record.source.project_room -cin 'Email Monitor','Invoice Entry') -or
         ($record.source.project_room -ceq 'Doc Scan' -and $record.destination.project_room -cin 'Email Monitor','Invoice Entry'))
    if ($trackedScan -and $Action -in 'StartProcessing','Update','Complete','Block','NeedsWes','Reject') {
        if ($ActorTaskId -cne $env:CODEX_THREAD_ID -or $ActorTaskId -cne $record.destination.task_id -or
            $ActorProjectRoom -cne $record.destination.project_room -or $env:COMPUTERNAME -cne $record.destination.machine -or
            ($Action -eq 'StartProcessing' -and !$RequireReviewedStart)) { throw 'Reviewed scan owner required' }
    }
    if ($record.message_id -ieq (Get-PrRetiredRepairId)) { throw 'RetiredRepairNoReplay' }
    if (Test-PrRetiredNotice $record.message_id $record.dispatch_id $AttemptId) { throw 'RetiredNoticeNoReplay' }

    if($record.administrative_closure.disposition -ceq 'SupersededSyntheticRetired' -and $Action -ne 'AdministrativeRetireSyntheticPair'){
        throw 'MessageAdministrativelyRetired'
    }
    if($record.administrative_closure.disposition -ceq 'ObsoleteRollbackRetired'){
        throw 'MessageAdministrativelyRetired'
    }
    if($Action -in @('ConditionalClaim','ReconcileAttempt')){
        # Atomic worker claim/reconciliation. Canary remains exact-ID; Live requires
        # a machine-scoped exclusive ownership record on the canonical queue.
        . "$PSScriptRoot\low-token\Common.ps1"
        . "$PSScriptRoot\low-token\Canary.Guards.ps1"
        . "$PSScriptRoot\low-token\Manager.Extensions.ps1"
        if($Mode -ceq 'Canary' -and $QueuePath -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$'){throw 'CanonicalMutationRequiresExactCanary'}
        if($Mode -notin @('Canary','Validation','Live') -or $QueuePath -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$'){throw 'CanonicalMutationRequiresAuthorizedWorker'}
        Invoke-LtManagerOperation | ConvertTo-Json -Depth 30
        return
    }

    if($Action -in @('AdministrativeRetireObsoleteRollback','AdministrativeCloseExhaustedAmbiguous','AdministrativeCancelAuthorizedStatus','AdministrativeCancelAcknowledgedStatus','AdministrativeQuarantineIntegrityFailure','ReconcileProvenPreSubmissionFailure')){
        . "$PSScriptRoot\low-token\Common.ps1"
        . "$PSScriptRoot\low-token\Manager.Extensions.ps1"
        if($QueuePath -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$'){
            $full=[IO.Path]::GetFullPath($QueuePath);$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
            if(!$full.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -or !(Test-Path -LiteralPath (Join-Path $full '.administrative-closure-fixture'))){throw 'AdministrativeClosureQueueNotAuthorized'}
            $walk=$full;while($walk.Length -ge $temp.TrimEnd('\').Length){if((Get-Item -LiteralPath $walk -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'AdministrativeClosureReparsePointForbidden'};$walk=Split-Path -Parent $walk}
        }
        if($Action -eq 'AdministrativeRetireObsoleteRollback'){
            Invoke-LtAdministrativeRetireObsoleteRollback $record $recordPath | ConvertTo-Json -Depth 30
        } elseif($Action -eq 'AdministrativeCloseExhaustedAmbiguous'){
            Invoke-LtAdministrativeCloseExhaustedAmbiguous $record $recordPath | ConvertTo-Json -Depth 30
        } elseif($Action -eq 'AdministrativeCancelAuthorizedStatus') {
            Invoke-LtAdministrativeCancelAuthorizedStatus $record $recordPath | ConvertTo-Json -Depth 30
        } elseif($Action -eq 'AdministrativeCancelAcknowledgedStatus') {
            Invoke-LtAdministrativeCancelAcknowledgedStatus $record $recordPath | ConvertTo-Json -Depth 30
        } elseif($Action -eq 'AdministrativeQuarantineIntegrityFailure') {
            Invoke-LtAdministrativeQuarantineIntegrityFailure $record $recordPath | ConvertTo-Json -Depth 30
        } else {
            Invoke-LtReconcileProvenPreSubmissionFailure $record $recordPath | ConvertTo-Json -Depth 30
        }
        return
    }

    if ($Action -in 'AdministrativeCloseSuperseded','AdministrativeRetireSyntheticPair') {
        . "$PSScriptRoot\Message-Integrity.ps1"
        if($QueuePath -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$'){
            $full=[IO.Path]::GetFullPath($QueuePath);$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')+'\'
            if(!$full.StartsWith($temp,[StringComparison]::OrdinalIgnoreCase) -or !(Test-Path -LiteralPath (Join-Path $full '.administrative-closure-fixture'))){throw 'AdministrativeClosureQueueNotAuthorized'}
            $walk=$full;while($walk.Length -ge $temp.TrimEnd('\').Length){if((Get-Item -LiteralPath $walk -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'AdministrativeClosureReparsePointForbidden'};$walk=Split-Path -Parent $walk}
        }
        if($ActorProjectRoom -cne 'PR Messaging Dispatcher' -or $ActorTaskId -cne '01a05d0c-8031-7d92-9474-ab2330008ddb' -or $env:COMPUTERNAME -cne 'WES-VIDEOEDITOR' -or [Security.Principal.WindowsIdentity]::GetCurrent().Name -ine 'WES-VIDEOEDITOR\IRAMa'){throw 'AdministrativeClosureActorMismatch'}
        if($Action -eq 'AdministrativeRetireSyntheticPair'){
            # One exact pair per invocation, inside the existing exclusive lock.
            # Preserve timestamp strings and reject a serialization change before publication.
            if($PSVersionTable.PSVersion -lt [version]'7.5'){throw 'RetirementRequiresDateKindString'}
            $pair=Get-PrRetirementPair $MessageId
            if(!$pair -or $ExpectedHash -cne $pair.hash -or $ExpectedRecordVersion -cne $pair.before -or
                $AuthorizationReference -cne 'Wes 2026-12-16 A1 and A2 only'){throw 'SyntheticRetirementNotAuthorized'}
            $nextPath=Get-RecordPath $QueuePath $pair.successor
            foreach($file in @((Split-Path $recordPath -Parent),$recordPath,$nextPath)){
                if([IO.File]::GetAttributes($file) -band [IO.FileAttributes]::ReparsePoint){throw 'AdministrativeClosureReparsePointForbidden'}
            }
            $record=Get-Content -LiteralPath $recordPath -Raw -Encoding utf8 | ConvertFrom-Json -DateKind String
            if($record.message_id -cne $MessageId -or !(Test-PrRetirementOriginal $record $pair)){throw 'SyntheticOriginalMismatch'}
            if($record.administrative_closure){
                if($record.administrative_closure.disposition -cne 'SupersededSyntheticRetired' -or !(Test-PrAdministrativeClosure $record)){throw 'AdministrativeClosureConflict'}
                $record|ConvertTo-Json -Depth 30
                return
            }
            if((Get-FileHash -LiteralPath $recordPath).Hash -cne $pair.before){throw 'AdministrativeClosureVersionConflict'}
            $next=Get-Content -LiteralPath $nextPath -Raw -Encoding utf8 | ConvertFrom-Json -DateKind String
            if((Get-FileHash -LiteralPath $nextPath).Hash -cne $pair.successor_file -or
                $next.message_id -cne $pair.successor -or $next.dispatch_id -cne $pair.successor -or
                $next.payload_hash -cne $pair.successor_hash -or !$next.authoritative -or !$next.payload.synthetic_test -or
                $next.destination.task_id -cne $record.destination.task_id -or $next.destination.machine -cne $record.destination.machine -or
                $next.source.task_id -cne $record.source.task_id -or $next.state -cne 'Completed' -or
                $next.administrative_closure -or !(Test-PrMessageTerminal $next)){throw 'AdministrativeClosureSuccessorNotVerified'}
            $closure=[pscustomobject][ordered]@{
                schema_version=1;disposition='SupersededSyntheticRetired';message_id=$MessageId;payload_hash=$pair.hash
                original_state=$record.state;before_sha256=$pair.before;superseded_by=$pair.successor
                successor_payload_hash=$pair.successor_hash;successor_sha256=$pair.successor_file
                authorized_by='Wes';authorization_reference=$AuthorizationReference;actor_project_room=$ActorProjectRoom
                actor_task_id=$ActorTaskId;actor_machine=$env:COMPUTERNAME;closed_at_utc=Get-UtcTimestamp
                delivery_claimed=$false;business_completion_claimed=$false
                detail='Superseded synthetic request retired by Wes. No delivery or business completion claimed.'
            }
            $record|Add-Member administrative_closure $closure
            Add-Event $record 'AdministrativelyRetired' $closure.detail $ActorProjectRoom $ActorTaskId
            $json=$record|ConvertTo-Json -Depth 30
            if(!(Test-PrAdministrativeClosure ($json|ConvertFrom-Json -DateKind String))){throw 'SyntheticClosureInvalid'}
            $tmp=$recordPath+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
            [IO.File]::WriteAllText($tmp,$json,[Text.UTF8Encoding]::new($false))
            $section=[Security.AccessControl.AccessControlSections]::Access
            if((Get-Acl -LiteralPath $tmp).GetSecurityDescriptorSddlForm($section) -cne
               (Get-Acl -LiteralPath $recordPath).GetSecurityDescriptorSddlForm($section)){throw 'RetirementAccessRulesMismatch'}
            if((Get-FileHash -LiteralPath $recordPath).Hash -cne $pair.before -or
                (Get-FileHash -LiteralPath $nextPath).Hash -cne $pair.successor_file -or
                [IO.File]::ReadAllText($tmp) -cne $json){throw 'RetirementPublicationConflict'}
            # Same-directory overwrite rename. ReplaceFile requires extra ACL
            # access on SMB. Never delete the original or fall back to a copy.
            [IO.File]::Move($tmp,$recordPath,$true)
            if([IO.File]::ReadAllText($recordPath) -cne $json){throw 'RetirementReadbackMismatch'}
            $json
            return
        }
        if(!(Test-PrSupersededRecord $record)){throw 'AdministrativeClosureExactRecordRequired'}
        if(Test-PrAdministrativeClosure $record){$record|ConvertTo-Json -Depth 30;return}
        if($record.administrative_closure){throw 'AdministrativeClosureConflict'}
        if($ExpectedRecordVersion -cnotmatch '^[0-9a-f]{64}$' -or (Get-PrMessageDigest ($record|ConvertTo-Json -Depth 30 -Compress)) -cne $ExpectedRecordVersion){throw 'AdministrativeClosureVersionConflict'}
        $successor=Read-Record (Get-RecordPath -Root $QueuePath -Id 'prmsg-invoice-entry-poyner-spruill-qb-existence-audit-20260831-002')
        if($successor.payload_hash -cne '7b40a78b7e551453e98310a56287550848a3cd3c31ca0767be6acb9e8a56fb57' -or $successor.destination.task_id -cne $record.destination.task_id -or $successor.state -cne 'Completed' -or !(Test-PrMessageTerminal $successor)){throw 'AdministrativeClosureSuccessorNotVerified'}
        $closure=[pscustomobject][ordered]@{schema_version=1;message_id=$record.message_id;payload_hash=$record.payload_hash;disposition='SupersededUndelivered';superseded_by=$successor.message_id;authorized_by='Wes';actor_task_id=$ActorTaskId;closed_at_utc=Get-UtcTimestamp;delivery_claimed=$false;business_completion_claimed=$false;detail='Wes explicitly authorized administrative closure in the owning dispatcher task on 2026-09-07. Invalid superseded record retired; original Blocked state, Failed attempt and absent recipient receipt/result preserved. No delivery or business completion claimed.'}
        $record|Add-Member administrative_closure $closure
        Add-Event -Record $record -Event 'AdministrativelyClosed' -EventDetail $closure.detail -ProjectRoom $ActorProjectRoom -TaskId $ActorTaskId
        Write-JsonAtomic -Path $recordPath -Value $record
        $record|ConvertTo-Json -Depth 30
        return
    }

    switch ($Action) {
        "StartAttempt" {
            $machineOwnerPath=Join-Path (Join-Path $QueuePath '.transport-owners') (([string]$record.destination.machine).ToUpperInvariant()+'.json')
            if(Test-Path -LiteralPath $machineOwnerPath){throw 'LegacyTransportNotOwner'}
            if($MessageId -ceq 'prmsg-wve-serialized-worker-canary-20260907-001'){throw 'ExactCanaryReservedForAtomicWorkerClaim'}
            if ($record.state -notin @("Queued", "Delivery Ambiguous")) { throw "Cannot start delivery while state is '$($record.state)'." }
            if ([int]$record.attempt_count -ge [int]$record.max_attempts) { throw "Message reached its maximum delivery attempts." }
            if ([string]::IsNullOrWhiteSpace($AttemptId)) { $AttemptId = [guid]::NewGuid().ToString("N") }
            $attempts = @($record.attempts)
            $attempts += [pscustomobject][ordered]@{ attempt_id = $AttemptId; started_at_utc = Get-UtcTimestamp; completed_at_utc = $null; outcome = "Pending"; detail = $null }
            $record.attempts = $attempts
            $record.attempt_count = [int]$record.attempt_count + 1
            $record.state = "Delivery Attempted"
            Add-Event -Record $record -Event "DeliveryAttemptStarted" -EventDetail $AttemptId -ProjectRoom $ActorProjectRoom -TaskId $ActorTaskId
        }
        "MarkAttempt" {
            if ($record.state -ne "Delivery Attempted") { throw "No active delivery attempt exists." }
            if ([string]::IsNullOrWhiteSpace($AttemptOutcome)) { throw "AttemptOutcome is required." }
            $attempts = @($record.attempts)
            $index = $attempts.Count - 1
            if (-not [string]::IsNullOrWhiteSpace($AttemptId)) {
                $matches = @(0..($attempts.Count - 1) | Where-Object { $attempts[$_].attempt_id -eq $AttemptId })
                if ($matches.Count -ne 1) { throw "AttemptId was not found or was not unique." }
                $index = $matches[0]
            }
            $attempts[$index].completed_at_utc = Get-UtcTimestamp
            $attempts[$index].outcome = $AttemptOutcome
            $attempts[$index].detail = $Detail
            $record.attempts = $attempts
            if ($AttemptOutcome -eq "DeliveryAmbiguous") { $record.state = "Delivery Ambiguous" }
            elseif ($AttemptOutcome -eq "NotDelivered") { $record.state = "Queued" }
            else { $record.state = "Blocked" }
            Add-Event -Record $record -Event "DeliveryAttemptCompleted" -EventDetail "$AttemptOutcome`: $Detail" -ProjectRoom $ActorProjectRoom -TaskId $ActorTaskId
        }
        "Accept" {
            Assert-DestinationActor -Record $record
            if ($trackedScan) { throw 'Doc Scan owner review required' }
            . "$PSScriptRoot\Message-Integrity.ps1"
            if(Test-PrAdministrativeClosure $record){throw "Message is administratively closed."}
            if ($record.state -in @("Accepted", "Processing", "Completed", "Blocked", "Needs Wes")) { $record | ConvertTo-Json -Depth 30; return }
            $attempts = @($record.attempts)
            if ($attempts.Count -gt 0) {
                $index = $attempts.Count - 1
                if ($attempts[$index].outcome -eq "Pending") {
                    $attempts[$index].completed_at_utc = Get-UtcTimestamp
                    $attempts[$index].outcome = "Delivered"
                    $attempts[$index].detail = "Destination wrote the authoritative acceptance receipt."
                    $record.attempts = $attempts
                }
            }
            Write-Acceptance $record
        }
        "StartProcessing" {
            Assert-DestinationActor -Record $record
            # Opt-in owner transition. Compare the reviewed Accepted record
            # here, under the same lock as the write, including any deferral.
            if ($RequireReviewedStart) {
                if (!$ActorTaskId -or !$ActorProjectRoom -or !$env:COMPUTERNAME -or
                    $ActorTaskId -cne $env:CODEX_THREAD_ID -or $ActorTaskId -cne $record.destination.task_id -or
                    $ActorProjectRoom -cne $record.destination.project_room -or $env:COMPUTERNAME -cne $record.destination.machine -or
                    $record.state -cne 'Accepted' -or $record.message_id -cne $MessageId -or
                    $ExpectedHash -cnotmatch '^[0-9a-f]{64}\z' -or $record.payload_hash -cne $ExpectedHash -or
                    $ExpectedVersion -cnotmatch '^[0-9a-f]{64}\z' -or
                    $ExpectedVersion -cne (Get-Sha256 ($record | ConvertTo-Json -Depth 30 -Compress))) {
                    throw 'Processing snapshot or owner changed. Reconcile the original receipt.'
                }
            }
            if ($record.state -eq "Processing") { $record | ConvertTo-Json -Depth 30; return }
            if ($record.state -ne "Accepted") { throw "Message must be Accepted before Processing." }
            $record.state = "Processing"
            Add-Event -Record $record -Event "ProcessingStarted" -EventDetail $Detail -ProjectRoom $record.destination.project_room -TaskId $record.destination.task_id
        }
        "Update" {
            Assert-DestinationActor -Record $record
            if ($record.state -notin @("Accepted", "Processing")) { throw "Status updates require Accepted or Processing state." }
            if ($Detail -imatch '^\s*PR-WORKFLOW/') {
                if ($record.parent_message_id -or $Detail -cnotmatch '^PR-WORKFLOW/1 WaitingForWes [A-Za-z0-9][A-Za-z0-9._-]{2,127}\z' -or
                    $ActorProjectRoom -cne $record.destination.project_room -or $ActorTaskId -cne $record.destination.task_id -or
                    $ActorTaskId -cne $env:CODEX_THREAD_ID -or $record.destination.machine -cne $env:COMPUTERNAME -or
                    $ExpectedHash -cne $record.payload_hash -or
                    $ExpectedVersion -cne (Get-Sha256 ($record | ConvertTo-Json -Depth 30 -Compress))) {
                    throw 'Workflow wait requires the current owner and exact reviewed root.'
                }
                Import-Module "$PSScriptRoot\ProjectRoomWorkflow.psm1" -Scope Local
                Assert-PrWorkflowMessage -Record $record -LocalOnly
            }
            # Structured controls must still describe the same receipt, attempt,
            # open token and event history while the canonical lock is held.
            if ($Detail -match '^\s*PR-(DEFER|RESUME|REVIEW)') {
                if (!$env:CODEX_THREAD_ID -or !$env:COMPUTERNAME -or !$ActorProjectRoom -or
                    $ActorTaskId -cne $env:CODEX_THREAD_ID -or $ActorTaskId -cne $record.destination.task_id -or
                    $ActorProjectRoom -cne $record.destination.project_room -or $env:COMPUTERNAME -cne $record.destination.machine -or
                    $MessageId -cne $record.message_id -or $ExpectedHash -cne $record.payload_hash -or
                    $ExpectedVersion -cne (Get-Sha256 ($record | ConvertTo-Json -Depth 30 -Compress))) {
                    throw 'Deferral snapshot or owner changed. Reconcile before any new decision.'
                }
            }
            $updates = @($record.status_updates)
            $updates += [pscustomobject][ordered]@{ at_utc = Get-UtcTimestamp; detail = $Detail; machine = $env:COMPUTERNAME }
            $record.status_updates = $updates
            Add-Event -Record $record -Event "StatusUpdated" -EventDetail $Detail -ProjectRoom $record.destination.project_room -TaskId $record.destination.task_id
        }
        default {
            Assert-DestinationActor -Record $record
            if ($record.state -notin @("Accepted", "Processing")) { throw "Final result requires Accepted or Processing state." }
            $resultObject = ConvertFrom-RequiredJson -Json $ResultJson -Name "ResultJson"
            if ($trackedScan -and ($record.state -cne 'Processing' -or
                $resultObject.business_action_performed -isnot [bool] -or
                ($record.message_type -ceq 'result' -and $resultObject.business_action_performed))) {
                throw 'Scan outcome requires Processing and an explicit business action flag. Results cannot perform business work.'
            }
            $finalState = switch ($Action) { "Complete" { "Completed" } "Block" { "Blocked" } "NeedsWes" { "Needs Wes" } "Reject" { "Rejected as Wrong Room" } }
            if ($studio) {
                if ($record.state -cne 'Processing') { throw 'Setup requires Processing before a final state' }
                Assert-PrStudioOutcome $record $resultObject $finalState
            }
            $record.state = $finalState
            $record.result = [pscustomobject][ordered]@{ state = $finalState; completed_at_utc = Get-UtcTimestamp; detail = $Detail; data = $resultObject; machine = $env:COMPUTERNAME }
            Add-Event -Record $record -Event "FinalResult" -EventDetail "$finalState`: $Detail" -ProjectRoom $record.destination.project_room -TaskId $record.destination.task_id
        }
    }
    Write-JsonAtomic -Path $recordPath -Value $record
    $record | ConvertTo-Json -Depth 30
}
