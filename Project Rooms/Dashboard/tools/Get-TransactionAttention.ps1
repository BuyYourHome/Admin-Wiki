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

# Project only reviewed room labels, counts and the private owner lookup code.
# The workflow digest, task IDs, payload and email evidence must stay local.
function Get-WorkflowAttention {
    param([AllowEmptyCollection()][object[]]$Snapshot)
    Import-Module (Join-Path $RepositoryRoot 'tools\pr-messaging\ProjectRoomWorkflow.psm1') -Scope Local -Function Get-PrWorkflowStatus -ErrorAction Stop
    $view = Get-PrWorkflowStatus -Records $Snapshot
    $allowedRooms = @('Email Monitor','Invoice Entry','Doc Scan')
    $states = @('Queued','Delivery Attempted','Accepted','Processing','InProgress','WaitingForWes','AwaitingResult','Exception','Completed')
    $byRef = @{}
    $partial = $view.status -cne 'available'
    foreach ($row in $view.workflows) {
        if (!$row.root_ref) { continue }
        $byRef[$row.root_ref] = 1 + [int]$byRef[$row.root_ref]
    }
    $safe = @(foreach ($row in $view.workflows) {
        $verified = $row.status -cin $states -and $row.root_ref -cmatch '^[0-9a-f]{16}\z' -and
            $workflowTargets[$row.root_ref] -ceq $row.root_room -and !$staleRoutes.ContainsKey($row.workflow_id) -and
            $byRef[$row.root_ref] -eq 1 -and $row.root_machine -ceq 'OFFICEASSIST' -and
            $row.root_room -cin $allowedRooms -and $row.origin_room -cin $allowedRooms -and
            $row.completion_owner -cin $allowedRooms -and $row.responsible_rooms -is [array] -and
            !@($row.responsible_rooms | Where-Object { $_ -cnotin ($allowedRooms + 'Wes') }).Count
        if (!$verified) {
            $partial = $true
            [ordered]@{ref=$null; rootRoom=$null; machine=$null; origin=$null; owner=$null
                next=@(); status='Unverified'; messages=[int]$row.message_count; attention=$true}
            continue
        }
        $verifiedWorkflows[$row.workflow_id] = $true
        [ordered]@{ref=$row.root_ref; rootRoom=$row.root_room; machine=$row.root_machine
            createdAt=$workflowDates[$row.root_ref]
            origin=$row.origin_room; owner=$row.completion_owner; next=@($row.responsible_rooms)
            status=$row.status; messages=[int]$row.message_count; attention=[bool]$row.attention}
    })
    [ordered]@{
        status=if ($partial) { 'partial' } else { 'available' }
        total=$safe.Count; completed=@($safe | Where-Object { $_.status -ceq 'Completed' }).Count
        untracked=$view.untracked_rows; items=$safe
    }
}

# Use one List snapshot for all views. List suppresses some directory errors,
# so check its error stream before treating an empty array as a verified zero.
try {
    if (!(Test-Path -LiteralPath (Join-Path $QueuePath 'records') -PathType Container)) { throw 'Missing records directory.' }
    $recordsJson = (& $managerPath -Action List -QueuePath $QueuePath -ErrorVariable listErrors | Out-String).Trim()
    if ($listErrors.Count -or !$recordsJson.StartsWith('[')) { throw 'Incomplete snapshot.' }
    # Windows PowerShell 5.1 emits a single array. Wrapping the pipeline in
    # @() would pass that array as one nested record.
    $records = $recordsJson | ConvertFrom-Json
    if ($recordsJson -match '^\[\s*\]$') { $records = @() }
    elseif ($null -eq $records) { throw 'Incomplete snapshot.' }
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

# Owner lookups work only in a registered task. Keep old task IDs and raw
# message IDs off the page, including in the per-message exception list.
$workflowTargets = @{}
$workflowRefs = @{}
$workflowDates = @{}
$staleRoutes = @{}
try {
    . (Join-Path $RepositoryRoot 'tools\pr-messaging\Message-Integrity.ps1')
    . (Join-Path $RepositoryRoot 'tools\pr-messaging\RecipientPickup.ps1')
    $pins = Get-PrPickupRooms
    $scanPins = $null
    foreach ($record in $records) {
        if ('pr-workflow-v1' -notin $record.references.reference_id) { continue }
        $key = (Get-PrMessageDigest $record.message_id).Substring(0,16)
        $workflowRefs[$record.message_id] = $key
        $workflowDates[$key] = [string]$record.created_at_utc
        $valid = !$workflowTargets.ContainsKey($key) -and $record.authoritative -is [bool] -and $record.authoritative
        if ('Doc Scan' -cin $record.source.project_room,$record.destination.project_room) {
            # Only the four supported scan routes qualify. Failure to resolve the
            # optional scan manifest must leave the original two rooms visible.
            if ($null -eq $scanPins) {
                try {
                    Import-Module (Join-Path $RepositoryRoot 'tools\pr-messaging\release\DocScanPickup.psm1') -Scope Local -Function Get-PrDocScanRooms,Test-PrDocScanRoute -ErrorAction Stop
                    $scanPins = Get-PrDocScanRooms
                } catch { $scanPins = $false }
            }
            try {
                $valid = $valid -and $scanPins -and (Test-PrDocScanRoute -Record $record -Pins $scanPins)
            } catch { $valid = $false }
        } else {
            foreach ($endpoint in $record.source,$record.destination) {
                if ($endpoint.project_room -isnot [string] -or $endpoint.project_room -cnotin $pins.Keys -or
                    $endpoint.machine -isnot [string] -or $endpoint.machine -cne 'OFFICEASSIST' -or
                    $endpoint.task_id -isnot [string] -or $endpoint.task_id -cne $pins[$endpoint.project_room]) { $valid = $false }
            }
        }
        $workflowTargets[$key] = if ($valid) { $record.destination.project_room } else { $null }
        if (!$valid) {
            foreach ($link in $record.references) {
                if ($link.reference_id -ieq 'pr-workflow-v1' -and $link.workflow_id) { $staleRoutes[$link.workflow_id] = $true }
            }
        }
    }
} catch { $workflowTargets = @{}; $workflowRefs = @{} }

# A valid local destination is insufficient when an ancestor or a return fails
# verification. Expose owner lookups only for the verified groups in this snapshot.
$verifiedWorkflows = @{}
try {
    $workflows = Get-WorkflowAttention -Snapshot $records
} catch {
    $verifiedWorkflows = @{}
    $workflows = [ordered]@{status='unavailable'; total=$null; completed=$null; untracked=$null; items=@()}
}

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
    if ('pr-workflow-v1' -in $record.references.reference_id) { continue }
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
    if ('pr-workflow-v1' -in $record.references.reference_id) {
        $lookup = $workflowRefs[[string]$record.message_id]
        $links = @($record.references | Where-Object { $_.reference_id -ieq 'pr-workflow-v1' })
        $target = $null
        if ($lookup -and $links.Count -eq 1 -and $links[0].workflow_id -is [string] -and
            $verifiedWorkflows.ContainsKey($links[0].workflow_id)) { $target = $workflowTargets[$lookup] }
        $updated = $null
        if ($record.updated_at_utc) {
            try { $updated = ([DateTimeOffset]$record.updated_at_utc).UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ') }
            catch { $updated = $null }
        }
        $classification = Get-AttentionClassification -Record $record -Detail ([string]$record.result.detail)
        $items.Add([ordered]@{
            messageId = if ($target) { $lookup } else { 'Unverified' }
            workflowRef = if ($target) { $lookup } else { $null }
            state = [string]$record.state
            classification = $classification
            destinationRoom = $target
            destinationMachine = if ($target) { 'OFFICEASSIST' } else { $null }
            updatedAt = $updated
            createdAt = [string]$record.created_at_utc
            reference = if ($target) { "Workflow message $lookup" } else { 'Unverified workflow message' }
            blocker = 'Review the original evidence in the registered room.'
            nextAction = Get-NextAction -Record $record -Classification $classification
        })
        continue
    }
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
        createdAt = [string]$record.created_at_utc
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
# Both hosts invoke this script in the request scope. Fail closed for CLI,
# remote clients and unrecognized hosts, even if the browser claims to be local.
$http = Get-Variable -Name context -Scope 1 -ValueOnly -ErrorAction SilentlyContinue
$localView = $http -is [System.Net.HttpListenerContext] -and $http.Request.IsLocal -and
    $http.Request.Url.Host -in '127.0.0.1','localhost','10.0.0.105'
try {
    . (Join-Path $PSScriptRoot 'DecisionContext.ps1')
    Add-DecisionContext -Records $records -Items $items -Deferred $deferrals.items -LocalView $localView
} catch {
    # Context is optional. Keep the original status and counts available.
}
$payload = [ordered]@{
    ok = $true
    generatedAtUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
    emailApprovalFeed = $emailApprovalFeed
    deferrals = $deferrals
    workflows = $workflows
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
