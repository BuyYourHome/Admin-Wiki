[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectRoom,
    [Parameter(Mandatory = $true)]
    [string]$TaskId,
    [Parameter(Mandatory = $true)]
    [string]$ReadmePath,
    [Parameter(Mandatory = $true)]
    [string]$ManifestPath,
    [string]$RegistryPath,
    [string]$RoutingMapPath,
    [string]$ClientConfigPath,
    [string]$QueuePath = "\\WES-VIDEOEDITOR\BYH-PRMessaging$",
    [string]$ManageToolPath,
    [ValidateSet('PrePromotion','Final')]
    [string]$Stage = 'Final',
    [switch]$RequireCrossMachine,
    [switch]$RequireIsolatedWorkerEvidence,
    [string]$WorkerEvidencePath,
    [string]$ExpectedWorkerEvidenceHash,
    [switch]$UnattendedVerified
)

$ErrorActionPreference = "Stop"
. "$PSScriptRoot\Message-Integrity.ps1"
$prePromotion = $Stage -eq 'PrePromotion'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
if ([string]::IsNullOrWhiteSpace($RegistryPath)) {
    $RegistryPath = Join-Path $repoRoot "Agents and Automations Registry.md"
}
if ([string]::IsNullOrWhiteSpace($RoutingMapPath)) {
    $RoutingMapPath = Join-Path $repoRoot "Project Rooms\Jean Wright\working\dispatcher-routing-map.md"
}
if ([string]::IsNullOrWhiteSpace($ClientConfigPath)) {
    $ClientConfigPath = Join-Path $env:LOCALAPPDATA "BuyYourHome\PRMessaging\client.json"
}
if ([string]::IsNullOrWhiteSpace($ManageToolPath)) {
    $ManageToolPath = Join-Path $PSScriptRoot "Manage-ProjectRoomMessage.ps1"
}

$checks = @()
function Add-ReadinessCheck {
    param([string]$Name, [bool]$Passed, [string]$Detail)
    $script:checks += [pscustomobject][ordered]@{
        name = $Name
        passed = $Passed
        detail = $Detail
    }
}
function ConvertFrom-ReadinessJson([string]$Json) {
    # Preserve ISO strings and their fractional precision for the immutable hash.
    if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) {
        return ConvertFrom-Json -InputObject $Json -DateKind String
    }
    ConvertFrom-Json -InputObject $Json
}
function Test-SameUtcInstant($Actual,$Expected) {
    if ($Actual -is [datetime]) { $Actual = $Actual.ToUniversalTime().ToString('o') }
    if ($Expected -is [datetime]) { $Expected = $Expected.ToUniversalTime().ToString('o') }
    if ($Actual -isnot [string] -or $Expected -isnot [string]) { return $false }
    if($Actual -cnotmatch '(?:Z|[+]00:00)$' -or $Expected -cnotmatch '(?:Z|[+]00:00)$'){return $false}
    $actualTime=[DateTimeOffset]::MinValue
    $expectedTime=[DateTimeOffset]::MinValue
    if(![DateTimeOffset]::TryParse($Actual,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind,[ref]$actualTime) -or
        ![DateTimeOffset]::TryParse($Expected,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind,[ref]$expectedTime)){return $false}
    return ($actualTime.UtcDateTime.Ticks -eq $expectedTime.UtcDateTime.Ticks)
}

function Test-ExactActor($Actor,$Endpoint) {
    return ($Actor.project_room -is [string] -and $Actor.project_room -ceq $Endpoint.project_room -and
        $Actor.task_id -is [string] -and $Actor.task_id -ceq $Endpoint.task_id -and
        $Actor.machine -is [string] -and $Actor.machine -ceq $Endpoint.machine)
}
function Test-SingleCount($Value) {
    return (($Value -is [int] -or $Value -is [long]) -and $Value -eq 1)
}
function Test-ExplicitFalse($Value) { return ($Value -is [bool] -and !$Value) }

function Test-ReadinessLifecycle($Record,$Proof) {
    # Read the original, completed synthetic only. A claim or CLI acknowledgment is insufficient.
    if ($Record -isnot [pscustomobject] -or $Record.message_id -isnot [string] -or $Record.message_id -cne $Proof.validation_message_id -or
        $Record.authoritative -isnot [bool] -or !$Record.authoritative -or $Record.administrative_closure -or
        $Record.payload.synthetic_test -isnot [bool] -or !$Record.payload.synthetic_test -or
        !(Test-ExplicitFalse $Record.authorization.business_action_authorized) -or
        !(Test-ExplicitFalse $Record.payload.business_action_authorized) -or
        !(Test-ExplicitFalse $Record.payload.business_action_performed) -or
        !(Test-ExplicitFalse $Record.result.data.business_action_performed) -or
        ($Record.result.data.message_id -and $Record.result.data.message_id -cne $Record.message_id) -or
        ($Record.result.data.payload_hash -and $Record.result.data.payload_hash -cne $Record.payload_hash) -or
        !(Test-ExactActor $Record.destination $target) -or !(Test-ExactActor $Record.receipt $target) -or
        $Record.state -cne 'Completed' -or !(Test-PrMessageTerminal $Record) -or
        $Record.receipt.message_id -isnot [string] -or $Record.receipt.message_id -cne $Record.message_id -or
        $Record.dispatch_id -isnot [string] -or [string]::IsNullOrWhiteSpace($Record.dispatch_id) -or
        $Record.receipt.dispatch_id -isnot [string] -or $Record.receipt.dispatch_id -cne $Record.dispatch_id -or
        $Record.receipt.payload_hash -isnot [string] -or $Record.receipt.payload_hash -cne $Record.payload_hash -or
        ($Proof.validation_payload_hash -and $Proof.validation_payload_hash -cne $Record.payload_hash) -or
        ($Proof.accepted_at_utc -and !(Test-SameUtcInstant $Record.receipt.accepted_at_utc $Proof.accepted_at_utc)) -or
        !(Test-SameUtcInstant $Record.result.completed_at_utc $Proof.lifecycle_completed_at_utc)) { return $false }

    if (!(Test-SingleCount $Proof.notification_count) -or !(Test-SingleCount $Record.attempt_count) -or
        $Record.attempts -isnot [array] -or $Record.attempts.Count -ne 1 -or
        $Record.attempts[0].outcome -cne 'Delivered' -or !$Record.attempts[0].attempt_id -or
        ($Proof.validation_attempt_id -and $Proof.validation_attempt_id -cne $Record.attempts[0].attempt_id)) { return $false }
    foreach ($count in $Record.result.data.notification_count,$Record.result.data.notification_attempt_count,$Proof.attempt_count) {
        if ($null -ne $count -and !(Test-SingleCount $count)) { return $false }
    }
    $sequence = @('Created','DeliveryAttemptStarted','Accepted','ProcessingStarted','FinalResult')
    $events = @($Record.events | Where-Object { $_.event -in $sequence })
    if ($events.Count -ne $sequence.Count -or $events[1].detail -cne $Record.attempts[0].attempt_id -or
        !(Test-ExactActor $events[0].actor $Record.source) -or
        ($Proof.processing_started_at_utc -and !(Test-SameUtcInstant $events[3].at_utc $Proof.processing_started_at_utc))) { return $false }
    for ($i=0; $i -lt $sequence.Count; $i++) {
        if ($events[$i].event -cne $sequence[$i] -or
            ($i -ge 2 -and !(Test-ExactActor $events[$i].actor $target))) { return $false }
    }
    return $true
}

function Test-ReadinessOrigin($Record,$Proof) {
    $source = $Record.source
    if ($source.machine -isnot [string] -or $source.machine -cnotmatch '^[A-Za-z0-9-]+\z' -or
        !$source.project_room -or $source.task_id -isnot [string] -or $source.task_id -cnotmatch $uuidPattern -or
        ($Proof.source_machine -and $Proof.source_machine -cne $source.machine) -or
        ($Proof.source_task_id -and $Proof.source_task_id -cne $source.task_id) -or
        ($Proof.destination_machine -and $Proof.destination_machine -cne $target.machine) -or
        ($Proof.destination_task_id -and $Proof.destination_task_id -cne $target.task_id)) { return $false }

    # A remote origin always requires corroborating dispatcher evidence. A caller
    # can also demand it for a new cross-machine enrollment even if the local
    # lifecycle is otherwise valid. This does not inspect a running scheduler.
    if ($source.machine -ieq $target.machine) {
        return (!$RequireCrossMachine -and !$Proof.cross_machine_source -and $source.machine -ceq $target.machine)
    }
    $attempt = @($Record.events | Where-Object event -CEQ 'DeliveryAttemptStarted')
    $dispatcher = $attempt[0].actor
    $worker = ($Proof.transport_kind -ceq 'deterministic_windows_worker' -and
        $Proof.dispatcher_worker_task_name -ceq "BYH PR Messaging Worker - $($target.machine)" -and !$Proof.dispatcher_automation_id)
    $heartbeat = (!$Proof.transport_kind -and !$Proof.dispatcher_worker_task_name -and
        $Proof.dispatcher_automation_id -is [string] -and ![string]::IsNullOrWhiteSpace($Proof.dispatcher_automation_id))
    return ($Proof.cross_machine_source -is [string] -and $Proof.cross_machine_source -ceq $source.machine -and
        $Proof.dispatcher_task_id -is [string] -and $Proof.dispatcher_task_id -cmatch $uuidPattern -and
        $Proof.dispatcher_task_id -cne $target.task_id -and $dispatcher.task_id -ceq $Proof.dispatcher_task_id -and
        $dispatcher.project_room -ceq 'PR Messaging Dispatcher' -and $dispatcher.machine -ceq $target.machine -and
        ($worker -or $heartbeat) -and
        (Test-ExplicitFalse $Proof.manual_intervention) -and
        ($null -eq $Record.result.data.manual_intervention -or (Test-ExplicitFalse $Record.result.data.manual_intervention)))
}

function Write-ReadinessReport {
    $declared = $manifest.dispatchable -is [bool] -and $manifest.dispatchable
    $prerequisites = @($checks | Where-Object { !$_.passed }).Count -eq 0
    $flagMatches = $manifest.dispatchable -is [bool] -and ($declared -ne $prePromotion)
    Add-ReadinessCheck 'dispatchable_declared' $flagMatches "Expected dispatchable=$(!$prePromotion) for $Stage."
    $passed = $prerequisites -and $flagMatches
    [pscustomobject][ordered]@{
        project_room = $ProjectRoom
        task_id = $TaskId
        machine = $env:COMPUTERNAME
        stage = $Stage
        cross_machine_evidence = $passed -and $record.source.machine -cne $target.machine
        readiness_prerequisites_passed = $prerequisites
        dispatchable_declared = $declared
        promotion_eligible = $prePromotion -and $passed
        ready = !$prePromotion -and $passed
        checks = $checks
        checked_at_utc = [DateTime]::UtcNow.ToString('o')
    } | ConvertTo-Json -Depth 20
    if (!$passed) { exit 1 }
    exit 0
}

$manifest = $record = $null
$target = @{project_room=$ProjectRoom; task_id=$TaskId; machine=$env:COMPUTERNAME}
$uuidPattern = '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z'
foreach ($path in $ReadmePath,$ManifestPath,$RegistryPath,$RoutingMapPath,$ClientConfigPath,$ManageToolPath) {
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) {
        Add-ReadinessCheck "required_file:$path" $false 'Required readiness source is missing.'
    }
}
if ($checks.Count) { Write-ReadinessReport }
try {
    $manifest = ConvertFrom-ReadinessJson (Get-Content -Raw -Encoding UTF8 -LiteralPath $ManifestPath)
    $readmeText = Get-Content -Raw -Encoding UTF8 -LiteralPath $ReadmePath
    $registryText = Get-Content -Raw -Encoding UTF8 -LiteralPath $RegistryPath
    $routingText = Get-Content -Raw -Encoding UTF8 -LiteralPath $RoutingMapPath
    $client = ConvertFrom-ReadinessJson (Get-Content -Raw -Encoding UTF8 -LiteralPath $ClientConfigPath)
    if ($manifest -isnot [pscustomobject] -or $manifest.messaging_readiness -isnot [pscustomobject] -or
        $client -isnot [pscustomobject] -or $client.registrations -isnot [array] -or
        !$readmeText -or !$registryText -or !$routingText) { throw 'Invalid readiness data' }
} catch {
    Add-ReadinessCheck 'read_sources' $false 'Could not read readiness sources.'
    Write-ReadinessReport
}

Add-ReadinessCheck 'manifest_project_room' ($manifest.project_room -is [string] -and $manifest.project_room -ceq $ProjectRoom -and
    $manifest.schema_version -eq 2 -and $manifest.skill -is [string] -and
    $manifest.skill -cmatch '^[a-z0-9]+(-[a-z0-9]+)*\z') 'Expected a schema 2 manifest for this room and its skill.'
Add-ReadinessCheck 'manifest_task_id' ($TaskId -cmatch $uuidPattern -and $manifest.task_id -is [string] -and $manifest.task_id -ceq $TaskId) 'Manifest task id must match exactly.'
Add-ReadinessCheck 'execution_machine' ($manifest.execution_machine -is [string] -and $manifest.execution_machine -ceq $env:COMPUTERNAME) 'Validation must run on the exact execution machine.'
$exactId = '(?<![a-zA-Z0-9-])' + [regex]::Escape($TaskId) + '(?![a-zA-Z0-9-])'
Add-ReadinessCheck 'readme_task_id' ($readmeText -cmatch $exactId) 'Project Room README must contain the exact task id.'

$heading = [regex]::Escape($ProjectRoom)
if ($ProjectRoom -ceq 'Jean Wright') { $heading += '(?: / Office Assistant)?' }
$sections = [regex]::Matches($registryText, '(?ms)^##[ \t]+' + $heading + '[ \t]*\r?\n(?<body>.*?)(?=^##[ \t]+|\z)')
Add-ReadinessCheck 'registry_task_id' ($sections.Count -eq 1 -and $sections[0].Groups['body'].Value -cmatch $exactId) 'Expected one matching registry section with the task id.'

# A reference to Jean in the notes of a different routing row is not a binding.
$routes = @(foreach ($row in $routingText -split '\r?\n') {
    if ($row -match '^\|([^|]+)\|([^|]+)\|([^|]+)\|') {
        $name = $Matches[1].Trim()
        $skill = $Matches[2].Trim().Trim([char]96)
        $thread = $Matches[3].Trim().Trim([char]96)
        if ($name -ieq $ProjectRoom -or $thread -ieq $TaskId -or $skill -ieq $manifest.skill) {
            [pscustomobject]@{name=$name;skill=$skill;thread=$thread}
        }
    }
})
Add-ReadinessCheck 'routing_task_id' ($routes.Count -eq 1 -and $routes[0].name -ceq $ProjectRoom -and
    $routes[0].skill -ceq $manifest.skill -and $routes[0].thread -ceq $TaskId) 'Expected one unambiguous Jean routing row for this room, skill and task.'
$related = @($client.registrations | Where-Object { $_.project_room -ieq $ProjectRoom -or $_.task_id -ieq $TaskId })
Add-ReadinessCheck 'client_machine' ($client.machine -is [string] -and $client.machine -ceq $manifest.execution_machine -and
    $client.queue_path -is [string] -and $client.queue_path -ieq $QueuePath) 'Client must match the execution machine and queue.'
Add-ReadinessCheck 'machine_registration' ($related.Count -eq 1 -and $related[0].project_room -is [string] -and
    $related[0].project_room -ceq $ProjectRoom -and $related[0].task_id -is [string] -and $related[0].task_id -ceq $TaskId) 'Expected one exact local registration without conflicting room or task assignments.'

$readiness = $manifest.messaging_readiness
$status = if ($prePromotion) { 'validation_ready' } else { 'ready' }
Add-ReadinessCheck 'readiness_status' ($readiness.status -is [string] -and $readiness.status -ceq $status) "Expected messaging_readiness.status=$status."
foreach ($entry in @('registration_evidence','machine_registration_verified_at_utc'),
                   @('host_access_evidence','host_access_verified_at_utc'),@('lifecycle_evidence','lifecycle_completed_at_utc')) {
    $stamp = $readiness.($entry[1])
    Add-ReadinessCheck $entry[0] (Test-SameUtcInstant $stamp $stamp) "Expected a valid UTC timestamp for $($entry[1])."
}
Add-ReadinessCheck 'notification_evidence' (Test-SingleCount $readiness.notification_count) 'Expected one recorded synthetic notification.'
$id = $readiness.validation_message_id
$idValid = $id -is [string] -and $id -cmatch '^[A-Za-z0-9][A-Za-z0-9._-]{2,127}\z'
Add-ReadinessCheck 'validation_message_id' $idValid 'Expected a single safe validation message id.'

try {
    $health = ConvertFrom-ReadinessJson (& $ManageToolPath -Action Health -QueuePath $QueuePath | Out-String)
    $available = $health.available -is [bool] -and $health.available
} catch { $available = $false }
Add-ReadinessCheck 'host_access' $available 'Canonical manager must reach the central host.'
if ($available -and $idValid) {
    $lifecycle = $origin = $false
    try {
        $record = ConvertFrom-ReadinessJson (& $ManageToolPath -Action Get -QueuePath $QueuePath -MessageId $id | Out-String)
        $lifecycle = Test-ReadinessLifecycle $record $readiness
        $origin = Test-ReadinessOrigin $record $readiness
    } catch {
        Add-ReadinessCheck 'validation_record' $false 'Could not read or verify the exact validation record.'
    }
    Add-ReadinessCheck 'synthetic_lifecycle' $lifecycle 'Expected one delivered synthetic with matching integrity, receipt, ordered owner events and completed result with no business action.'
    Add-ReadinessCheck 'origin_evidence' $origin 'Required remote validation must match the source, separate dispatcher and recorded unattended evidence.'

    # The new worker binds the validation ID inside the immutable payload.
    # Retain the original checks for older routes without that binding.
    $jean = $TaskId -ieq '019e8e54-f8c3-7233-88dd-e1dffd79c9a6'
    $remoteValidation = $null -ne $record -and $null -ne $record.payload -and
        $record.source.machine -ine $target.machine -and $record.payload.PSObject.Properties['validation_message_id']
    if ($jean -or $remoteValidation -or $RequireIsolatedWorkerEvidence -or $UnattendedVerified -or
        $PSBoundParameters.ContainsKey('WorkerEvidencePath') -or $PSBoundParameters.ContainsKey('ExpectedWorkerEvidenceHash')) {
        Add-ReadinessCheck 'unattended_verified' ($RequireCrossMachine -and $UnattendedVerified) 'Require separate verification of unattended cross-machine delivery at both stages.'
        $verified = $false
        if ($lifecycle -and $origin -and $RequireCrossMachine -and $UnattendedVerified) {
            try {
                . "$PSScriptRoot\release\RoomValidationProof.ps1"
                $verified = Test-PrWorkerProof $WorkerEvidencePath $ExpectedWorkerEvidenceHash $record $readiness
            } catch { $verified = $false }
        }
        Add-ReadinessCheck 'isolated_worker_evidence' ($verified -is [bool] -and $verified) 'Require the independently pinned worker report, five matching artifacts and the same completed validation attempt.'
    }
}
Write-ReadinessReport
