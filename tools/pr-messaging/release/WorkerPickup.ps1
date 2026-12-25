# Development only. Run the same eligibility gate before Desktop observation
# and again under the manager's queue lock. The caller owns worker.lock, checks
# the installed release, reads and validates holds, and still runs Test-LtRecord.
# These helpers never open a room, take a claim or write a receipt.

function Read-PrWorkerPickupFile($State,$Path) {
    Assert-LtUnder $Path $State
    if ([IO.File]::GetAttributes($Path) -band ([IO.FileAttributes]::Directory -bor [IO.FileAttributes]::ReparsePoint)) {
        throw 'InvalidSubmissionFile'
    }
    $text = [IO.File]::ReadAllText($Path,[Text.UTF8Encoding]::new($false,$true))
    if (!$text.TrimStart().StartsWith('{')) { throw 'InvalidSubmissionFile' }
    $value = $text | ConvertFrom-Json -ErrorAction Stop
    if ($value -isnot [pscustomobject] -or $value.message_id -isnot [string] -or $value.attempt_id -isnot [string]) {
        throw 'InvalidSubmissionIdentity'
    }
    Assert-LtId $value.message_id
    Assert-LtId $value.attempt_id
    $value
}

function Read-PrWorkerPickupLast($Config) {
    $state = $Config.state_directory
    $files = [IO.Directory]::GetFileSystemEntries($state,'last-cli-result.json')
    if (!$files.Length) { return }
    if ($files.Length -ne 1) { throw 'UnknownPreviousSubmission' }
    $result = Read-PrWorkerPickupFile $state $files[0]
    Assert-LtUuid $result.thread_id
    $result
}

function Read-PrWorkerPickupMarkers($Config) {
    # A missing, inaccessible or partially read inventory is not an empty one.
    $state = $Config.state_directory
    $root = Join-Path $state 'submissions'
    Assert-LtUnder $root $state
    $paths = [IO.Directory]::GetFileSystemEntries($root)
    $results = [IO.Directory]::GetFileSystemEntries($state,'cli-*.json')
    $entries = @{}
    foreach ($path in $paths) {
        $marker = Read-PrWorkerPickupFile $state $path
        $expected = Get-LtSubmissionMarkerPath $state $marker.message_id $marker.attempt_id
        if ($path -cne $expected -or $entries.ContainsKey($marker.attempt_id) -or
            $marker.arguments -isnot [array] -or $marker.arguments.Count -lt 5 -or
            $marker.arguments[0] -cne 'queue' -or $marker.arguments[1] -cne '--thread' -or
            $marker.arguments[3] -cne '--message') { throw 'SubmissionMarkerConflict' }
        Assert-LtUuid $marker.arguments[2]
        $entries.Add($marker.attempt_id,$marker)
    }
    foreach ($path in $results) {
        $result = Read-PrWorkerPickupFile $state $path
        $marker = $entries[$result.attempt_id]
        if (!$marker -or $path -cne (Join-Path $state ('cli-'+$result.attempt_id+'.json')) -or
            $result.message_id -cne $marker.message_id -or $result.attempt_id -cne $marker.attempt_id -or
            $result.thread_id -cne $marker.arguments[2]) { throw 'SubmissionResultConflict' }
    }
    $entries.Values
}

function New-PrWorkerPickupIndex {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Records,
        $Journal, [AllowEmptyCollection()][object[]]$Holds, [AllowEmptyCollection()][object[]]$Markers,
        $LastResult, [string]$PlannedAttemptId, [string]$ConfigHash, [string[]]$Excluded = @()
    )
    $rooms = Get-PrPickupRooms
    $keys = [hashtable]::new([StringComparer]::Ordinal)
    $index = @{byId=@{}; conflicts=@{}}
    foreach ($item in $Records) {
        $id = $item.message_id
        if ($id -isnot [string] -or !$id.Trim() -or $index.byId.ContainsKey($id)) { throw 'UntrustedInventoryIdentity' }
        if ($PlannedAttemptId -and $PlannedAttemptId -iin $item.attempts.attempt_id) { throw 'ReusedWorkerAttempt' }
        $index.byId.Add($id,$item)
        # Include former tasks and completed history. Owner keys preserve exact
        # Outlook IDs and use separate keys for a callback and its parent.
        if ($item.destination.machine -ine 'OFFICEASSIST' -or $item.destination.project_room -notin $rooms.Keys) { continue }
        foreach ($key in (Get-PrPickupKeys $item)) {
            $name = $item.destination.project_room.ToLowerInvariant() + '/' + $key
            if (!$keys.ContainsKey($name)) { $keys.Add($name,$id) }
            elseif ($keys[$name] -cne $id) {
                $index.conflicts[$keys[$name]] = $true
                $index.conflicts[$id] = $true
            }
        }
    }
    # The recipient reuses the identity and duplicate index after submission.
    # Only a complete transport snapshot can ever pass the worker gate.
    if (!$PSBoundParameters.ContainsKey('Journal') -and !$PSBoundParameters.ContainsKey('Holds') -and
        !$PSBoundParameters.ContainsKey('Markers') -and !$PlannedAttemptId -and !$LastResult) { return $index }
    if ($null -eq $Holds -or $null -eq $Markers -or $Journal.entries -isnot [array] -or
        $Journal.schema_version -ne 2 -or $Journal.machine -cne 'OFFICEASSIST' -or !$Journal.sid -or
        $Journal.owner -cne 'low-token-officeassist' -or $Journal.generation -cne '0.4.0') {
        throw 'IncompleteWorkerPickupEvidence'
    }
    $index.sid = $Journal.sid
    $index.hold_digest = Get-LtSha256 (([ordered]@{schema_version=1;holds=$Holds}) | ConvertTo-Json -Depth 5 -Compress)
    $index.blocked = @{}
    $index.deferred = @{}
    $index.held = @($Holds | ForEach-Object { $_.message_id }) + @($Excluded) + @(Get-PrRetiredNoticeId) + @(Get-PrRetiredRepairId)
    if (Test-PrRetiredNotice $null $null $PlannedAttemptId) { throw 'ReservedWorkerAttempt' }
    foreach ($hold in $Holds) {
        if (!$hold.message_id -or !$hold.attempt_id -or !$hold.project_room -or !$hold.task_id) { throw 'IncompleteWorkerHold' }
        if ($hold.attempt_id -ieq $PlannedAttemptId) { throw 'ReservedWorkerAttempt' }
        $index.deferred[$hold.task_id] = 'PersistentDestinationHold'
        if ($rooms.ContainsKey($hold.project_room)) { $index.deferred[$rooms[$hold.project_room]] = 'PersistentDestinationHold' }
    }
    $entries = @{}
    foreach ($row in $Journal.entries) {
        if (!$row.message_id -or !$row.attempt_id -or !$row.destination_task_id -or $entries.ContainsKey($row.attempt_id)) {
            throw 'InvalidWorkerJournal'
        }
        $entries.Add($row.attempt_id,$row)
        $clean = $null -eq $row.submission_started_at_utc -and $null -eq $row.submission_completed_at_utc -and
            $null -eq $row.submission_evidence
        if ($PlannedAttemptId -and $row.attempt_id -ceq $PlannedAttemptId) {
            foreach ($field in 'outcome','submission_started_at_utc','submission_completed_at_utc','submission_evidence') {
                if (!$row.psobject.Properties[$field] -or $null -ne $row.$field) { throw 'InvalidCurrentPlan' }
            }
            if ($PlannedAttemptId -cnotmatch '^lt-[a-f0-9]{32}\z' -or $row.phase -cne 'planned' -or
                $ConfigHash -notmatch '^[a-f0-9]{64}\z' -or
                $row.worker_config_sha256 -ine $ConfigHash) { throw 'InvalidCurrentPlan' }
            $index.plan = $row
            continue
        }
        if ($row.phase -cne 'closed') {
            if (!$index.deferred.ContainsKey($row.destination_task_id)) { $index.deferred[$row.destination_task_id]='DestinationOutstanding' }
            $index.held += $row.message_id
        } elseif ($row.outcome -ceq 'NotClaimed' -and $clean) { continue }
        $index.blocked[$row.message_id] = $true
        if ($row.dispatch_id) { $index.blocked[$row.dispatch_id] = $true }
    }
    if ($PlannedAttemptId -and !$index.plan) { throw 'MissingCurrentPlan' }
    foreach ($marker in $Markers) {
        $row = $entries[$marker.attempt_id]
        if (!$row -or $row.message_id -cne $marker.message_id -or $row.attempt_id -cne $marker.attempt_id -or
            $marker.attempt_id -ieq $PlannedAttemptId -or $marker.arguments -isnot [array] -or
            $marker.arguments[2] -cne $row.destination_task_id) {
            throw 'ConflictingWorkerSubmission'
        }
        $index.blocked[$marker.message_id] = $true
    }
    if ($null -ne $LastResult) {
        if (!$LastResult.message_id -or !$LastResult.attempt_id -or $LastResult.attempt_id -ieq $PlannedAttemptId) {
            throw 'ConflictingPreviousResult'
        }
        $index.blocked[$LastResult.message_id] = $true
    }
    $index
}

function Get-PrPickupConflictReason($Record,$Index) {
    $reason = Get-PrConflictReason $Record $Index
    if ($reason -cne 'Dependency' -or !$Index.hold_digest -or !$Record.parent_message_id -or
        $Record.message_type -cne 'request' -or $Record.destination.project_room -cne 'Email Monitor' -or
        $Record.source.project_room -cne 'Invoice Entry') { return $reason }
    # A delivery request needed to finish a processing invoice cannot wait for
    # invoice completion. Require the same exact reverse link as active pickup.
    $parent = $Index.byId[$Record.parent_message_id]
    if (!$parent -or $parent.state -cne 'Processing' -or !$Record.payload.delivery_request_id -or
        $Record.payload.parent_payload_hash -cne $parent.payload_hash) { return 'Dependency' }
    try {
        if (Get-PrPickupDependency $Record $Index.byId $Index.held $Index.conflicts) { return 'Dependency' }
    } catch { return 'Dependency' }
    'Eligible'
}

function Get-PrWorkerPickupReason($Record,$Index,$Config,$Client,$Manifests) {
    # Additional gate only. Never override a denial by Test-LtRecord, journal
    # recovery, permanent transport holds or the existing readiness checks.
    if (!$Index.hold_digest -or $Index.hold_digest -ine $Config.hold_register_sha256 -or
        $Config.expected_machine -cne 'OFFICEASSIST' -or $Config.expected_sid -cne $Index.sid -or
        $Config.owner -cne 'low-token-officeassist' -or $Config.generation -cne '0.4.0' -or
        $Config.dispatcher_task_id -cne '01a09d84-a309-7591-a790-e770fcb53dee' -or
        $Config.adapter_kind -cne 'CodexQueue' -or $Config.local_queue_task_id -or $Client.machine -cne 'OFFICEASSIST') {
        throw 'UnverifiedWorkerPickupBinding'
    }
    $rooms = Get-PrPickupRooms
    if ($Record.source.project_room -ceq $Record.destination.project_room) { return 'UnexpectedPickupRoute' }
    foreach ($end in $Record.source,$Record.destination) {
        $room = $end.project_room
        $task = $end.task_id
        if ($room -isnot [string] -or $room -cnotin $rooms.Keys -or $task -isnot [string] -or
            $task -cne $rooms[$room] -or $end.machine -isnot [string] -or $end.machine -cne 'OFFICEASSIST') {
            return 'UnexpectedPickupRoute'
        }
        $pin = @($Config.destinations | Where-Object { $_.project_room -ieq $room -or $_.task_id -ieq $task })
        $reg = @($Client.registrations | Where-Object { $_.project_room -ieq $room -or $_.task_id -ieq $task })
        $manifest = @($Manifests | Where-Object { $_.project_room -ieq $room -or $_.task_id -ieq $task })
        if ($pin.Count -ne 1 -or !(Test-LtPinnedDestination $Config $end) -or $reg.Count -ne 1 -or
            $reg[0].task_id -cne $task -or $reg[0].project_room -cne $room -or $manifest.Count -ne 1 -or
            !(Test-LtStageManifest $manifest[0] $reg[0] 'OFFICEASSIST') -or !$manifest[0].dispatchable) {
            return 'PickupRegistrationMismatch'
        }
    }
    $task = $Record.destination.task_id
    if ($Index.deferred.ContainsKey($task)) { return $Index.deferred[$task] }
    if ($Record.destination.project_room -ceq 'Email Monitor' -and $Record.message_type -ceq 'request' -and
        ($Record.payload.delivery_request_id -isnot [string] -or !$Record.payload.delivery_request_id.Trim())) {
        return 'DeliveryPackage'
    }
    if ($Index.blocked.ContainsKey($Record.message_id) -or $Index.blocked.ContainsKey($Record.dispatch_id)) {
        return 'PreviousSubmissionEvidence'
    }
    $reason = Get-PrPickupConflictReason $Record $Index
    if ($reason -cne 'Eligible') { return $reason }
    $snapshot = $Index.byId[$Record.message_id]
    if (![object]::ReferenceEquals($Record,$snapshot) -and (Get-LtVersion $Record) -cne (Get-LtVersion $snapshot)) {
        return 'PickupVersionConflict'
    }
    try { $reason = Get-PrPickupReason $Record $Index.byId $Index.held @() $Index.conflicts }
    catch { return 'PickupEvidence' }
    if ($reason) { return $reason }
    if ($Index.plan) {
        $row = $Index.plan
        $parent = if ($Record.parent_message_id) { Get-LtVersion $Index.byId[$Record.parent_message_id] } else { '' }
        if ($row.message_id -cne $Record.message_id -or $row.dispatch_id -cne $Record.dispatch_id -or
            $row.destination_task_id -cne $task -or $row.payload_hash -cne $Record.payload_hash -or
            $row.adapter_release -cne $Config.release -or $row.adapter_sha256 -ine $Config.adapter_sha256 -or
            [string]$row.pickup_parent_version -cne [string]$parent) { return 'PickupPlanChanged' }
    }
    'Eligible'
}
