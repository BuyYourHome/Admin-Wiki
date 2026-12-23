param(
    [string]$RepositoryRoot = 'C:\Codex\Wiki Files',
    [string]$QueuePath = '\\WES-VIDEOEDITOR\BYH-PRMessaging$'
)

$ErrorActionPreference = 'Stop'
$managerPath = Join-Path $RepositoryRoot 'tools\pr-messaging\Manage-ProjectRoomMessage.ps1'
$transactionRooms = @(
    'Doc Scan',
    'Email Monitor',
    'Invoice Entry',
    'Lowes Order',
    'Marketplace',
    'Quickbooks',
    'Quickbooks Invoice'
)

function Get-SafeText {
    param([object]$Value, [int]$MaximumLength = 700)

    $text = ([string]$Value -replace '\s+', ' ').Trim()
    if ($text.Length -le $MaximumLength) { return $text }
    return $text.Substring(0, $MaximumLength - 3).TrimEnd() + '...'
}

function Get-FirstScalarProperty {
    param(
        [object]$Value,
        [string[]]$Names,
        [int]$Depth = 0
    )

    if ($null -eq $Value -or $Depth -gt 3) { return $null }
    foreach ($name in $Names) {
        $property = $Value.PSObject.Properties[$name]
        if ($property -and $null -ne $property.Value -and $property.Value -isnot [System.Collections.IEnumerable]) {
            return $property.Value
        }
        if ($property -and $property.Value -is [string]) { return $property.Value }
    }
    foreach ($property in $Value.PSObject.Properties) {
        if ($null -eq $property.Value -or $property.Value -is [string] -or $property.Value.GetType().IsPrimitive) { continue }
        $found = Get-FirstScalarProperty -Value $property.Value -Names $Names -Depth ($Depth + 1)
        if ($null -ne $found -and [string]$found) { return $found }
    }
    return $null
}

function Get-AttentionClassification {
    param([object]$Record, [string]$Detail)

    if ($Record.state -eq 'Delivery Ambiguous') { return 'automatic-recovery' }
    if ($Record.state -eq 'Needs Wes') { return 'wes-decision' }
    if ($Detail -match '(?i)access denied|unavailable|unreachable|missing|not retriev|not found|timeout|credential|connector|browser|host|attachment|pdf') {
        return 'system-blocker'
    }
    return 'workflow-blocker'
}

function Get-NextAction {
    param([object]$Record, [string]$Classification)

    switch ($Classification) {
        'automatic-recovery' {
            return 'The owning dispatcher must reconcile prior delivery evidence. Do not automatically retry an uncertain submission.'
        }
        'wes-decision' { return 'Wes must provide the decision described in this record.' }
        'system-blocker' { return 'The owning Project Room must check the dependency and reconcile any uncertain action before continuing.' }
        default { return 'The owning Project Room must resolve or clarify the documented workflow blocker.' }
    }
}

# Use one List snapshot for both views. List suppresses some directory errors,
# so check its error stream before treating an empty array as a verified zero.
try {
    if (!(Test-Path -LiteralPath (Join-Path $QueuePath 'records') -PathType Container)) { throw 'Missing records directory.' }
    $recordsJson = (& $managerPath -Action List -QueuePath $QueuePath -ErrorVariable listErrors | Out-String).Trim()
    if ($listErrors.Count -or !$recordsJson.StartsWith('[')) { throw 'Incomplete snapshot.' }
    # Windows PowerShell 5.1 emits a single array. Wrapping the pipeline in
    # @() would pass that array as one nested record.
    $records = $recordsJson | ConvertFrom-Json
} catch {
    # The HTTP handlers include the exception message in their 503 responses.
    throw 'Project Room attention records are unavailable.'
}
$deferralsLoaded = $false
try {
    Import-Module (Join-Path $RepositoryRoot 'tools\pr-messaging\ProjectRoomDeferrals.psm1') -Scope Local -Function Get-PrDeferredAttention,Test-PrClosedException -ErrorAction Stop
    $deferralsLoaded = $true
} catch { $deferralsLoaded = $false }
$items = [System.Collections.Generic.List[object]]::new()
$latestTerminalByReference = @{}

# The feed carries status only. Never send its stored package bindings to the browser.
$emailSnapshots = @()
$emailApprovalFeed = 'unavailable'
try {
    Import-Module (Join-Path $PSScriptRoot 'EmailApprovalAttention.psm1') -Scope Local
    if (!(Test-Path -LiteralPath (Join-Path $QueuePath 'health') -PathType Container -ErrorAction Stop)) { throw 'Missing shared health directory.' }
    if (Test-Path -LiteralPath (Get-EmailApprovalDirectory $QueuePath) -PathType Container -ErrorAction Stop) {
        $emailSnapshots = @(Get-EmailApprovalSnapshot $QueuePath)
        $emailApprovalFeed = 'available'
    } else {
        $emailApprovalFeed = 'not-initialized'
    }
} catch {
    $emailSnapshots = @()
}

$emailPresentation = @{
    awaiting_approval = @('wes-decision', 'Approval needed', 'Approve or decline the prepared email in the owning chat or required approval dialog.')
    approved_awaiting_send = @('approved-awaiting-send', 'Approved, awaiting send', 'Email Monitor owns send verification. No further approval is requested.')
    technical_blocker = @('system-blocker', 'Email send blocked', 'Email Monitor must resolve the technical or platform blocker. This is not a new approval request.')
    submission_uncertain = @('automatic-recovery', 'Email submission uncertain', 'Email Monitor must reconcile Sent Items before any retry. No approval is requested.')
}
$trackedEmailRecords = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach ($snapshot in $emailSnapshots) {
    if ($snapshot.central_message_id) {
        $null = $trackedEmailRecords.Add("$($snapshot.central_message_id):$($snapshot.central_payload_hash)")
    }
    $display = $emailPresentation[$snapshot.state]
    if (!$display) { continue }
    $items.Add([ordered]@{
        messageId = [string]$snapshot.approval_id
        emailApprovalId = [string]$snapshot.approval_id
        state = $display[1]; classification = $display[0]; destinationRoom = 'Email Monitor'; destinationMachine = 'OFFICEASSIST'
        updatedAt = ([DateTimeOffset]$snapshot.updated_at_utc).UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ')
        reference = "Email send $($snapshot.approval_id.Substring(0, 8))"
        nextAction = $display[2]
    })
}

foreach ($record in $records) {
    if ($record.state -notin @('Completed', 'Rejected as Wrong Room')) { continue }
    $reference = Get-FirstScalarProperty -Value $record.result.data -Names @('invoice', 'invoice_number', 'bill_number', 'transaction_id')
    $referenceText = Get-SafeText -Value $reference -MaximumLength 120
    $referenceKey = if ($referenceText) { $referenceText.ToLowerInvariant() } else { '' }
    if (-not $referenceKey) { continue }
    $current = $latestTerminalByReference[$referenceKey]
    if (-not $current -or [string]$record.updated_at_utc -gt [string]$current.updated_at_utc) {
        $latestTerminalByReference[$referenceKey] = $record
    }
}

foreach ($record in $records) {
    if ($record.state -notin @('Delivery Ambiguous', 'Blocked', 'Needs Wes')) { continue }
    if ($deferralsLoaded -and $record.administrative_closure -and (Test-PrClosedException $record)) { continue }
    if ($record.state -ne 'Delivery Ambiguous' -and $record.destination.project_room -eq 'Email Monitor' -and $record.destination.machine -eq 'OFFICEASSIST' -and
        $trackedEmailRecords.Contains("$($record.message_id):$($record.payload_hash)")) { continue }
    if ($record.payload.synthetic_test -eq $true -or $record.result.data.synthetic_test -eq $true) { continue }
    if ($record.source.project_room -notin $transactionRooms -and $record.destination.project_room -notin $transactionRooms) { continue }
    if ($record.message_id -match '(?i)readiness|profile-migration|docscan-remediation|rollback-review|connector-readiness|browser-readiness|machine-readiness|dispatcher-validation') { continue }

    $detail = Get-SafeText -Value $record.result.detail
    if (-not $detail) {
        $lastEvent = @($record.events | Where-Object { $_.event -eq 'FinalResult' } | Select-Object -Last 1)
        $detail = Get-SafeText -Value $lastEvent.detail
    }
    if (-not $detail) { $detail = 'No safe blocker detail was recorded.' }
    if ($detail -match '(?i)\bsuperseded\b') { continue }

    $classification = Get-AttentionClassification -Record $record -Detail $detail
    $data = $record.result.data
    $amount = Get-FirstScalarProperty -Value $data -Names @('amount', 'total', 'balance_due', 'balance')
    $company = Get-FirstScalarProperty -Value $data -Names @('company', 'company_name', 'entity')
    $project = Get-FirstScalarProperty -Value $data -Names @('project', 'property', 'project_name', 'property_address')
    $reference = Get-FirstScalarProperty -Value $data -Names @('invoice', 'invoice_number', 'bill_number', 'transaction_id')
    $referenceText = Get-SafeText -Value $reference -MaximumLength 120
    $referenceKey = if ($referenceText) { $referenceText.ToLowerInvariant() } else { '' }
    $laterTerminal = if ($referenceKey) { $latestTerminalByReference[$referenceKey] } else { $null }
    if ($laterTerminal -and [string]$laterTerminal.updated_at_utc -gt [string]$record.updated_at_utc) { continue }

    $items.Add([ordered]@{
        messageId = [string]$record.message_id
        state = [string]$record.state
        classification = $classification
        sourceRoom = [string]$record.source.project_room
        destinationRoom = [string]$record.destination.project_room
        destinationMachine = [string]$record.destination.machine
        updatedAt = [string]$record.updated_at_utc
        attemptCount = [int]$record.attempt_count
        maxAttempts = [int]$record.max_attempts
        reference = Get-SafeText -Value $reference -MaximumLength 120
        amount = if ($null -ne $amount -and [string]$amount) { [string]$amount } else { '' }
        company = Get-SafeText -Value $company -MaximumLength 120
        project = Get-SafeText -Value $project -MaximumLength 160
        blocker = $detail
        exactDecision = if ($classification -eq 'wes-decision') { $detail } else { '' }
        nextAction = Get-NextAction -Record $record -Classification $classification
    })
}

$classificationRank = @{ 'wes-decision' = 0; 'approved-awaiting-send' = 1; 'automatic-recovery' = 2; 'system-blocker' = 3; 'workflow-blocker' = 4 }
$sorted = @($items | Sort-Object @{ Expression = { $classificationRank[$_.classification] } }, @{ Expression = { $_.updatedAt }; Descending = $true })
# Project all rooms independently of the legacy transaction-room filter.
# A projection failure must leave the approval and blocker views available.
try {
    if (!$deferralsLoaded) { throw 'Deferred status unavailable.' }
    $deferrals = Get-PrDeferredAttention -Records $records -TrackedEmailRecords $trackedEmailRecords
} catch {
    $deferrals = [ordered]@{ status = 'unavailable'; total = $null; items = @() }
}
$payload = [ordered]@{
    ok = $true
    generatedAtUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
    emailApprovalFeed = $emailApprovalFeed
    deferrals = $deferrals
    counts = [ordered]@{
        total = $sorted.Count
        wesDecision = @($sorted | Where-Object { $_.classification -eq 'wes-decision' }).Count
        approvedAwaitingSend = @($sorted | Where-Object { $_.classification -eq 'approved-awaiting-send' }).Count
        automaticRecovery = @($sorted | Where-Object { $_.classification -eq 'automatic-recovery' }).Count
        systemBlocker = @($sorted | Where-Object { $_.classification -eq 'system-blocker' }).Count
        workflowBlocker = @($sorted | Where-Object { $_.classification -eq 'workflow-blocker' }).Count
    }
    items = $sorted
}

$payload | ConvertTo-Json -Depth 7 -Compress
