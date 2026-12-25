# Development library. No entry point, scheduler, manager, queue or external actions.
# The caller supplies a dedicated local directory and independently verified work keys.
# A short file lock serializes transitions. The durable owner survives shell exits.

function Get-IeUtcNow { [DateTimeOffset]::UtcNow }

function Get-IeDigest([string]$Value) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Value))).Replace('-','') }
    finally { $sha.Dispose() }
}

function Get-IeGuardKeys([string[]]$WorkKeys) {
    if (!$WorkKeys.Count) { throw 'Missing owner work keys' }
    $keys = foreach ($key in $WorkKeys) {
        if (!$key -or $key.Trim() -notmatch '^[a-z][a-z0-9_-]*/\S' -or $key -match '[\r\n]' -or
            $key.Trim() -match '^[^/]+/(unknown|unavailable|n/a|none)$') {
            throw 'Invalid owner work key'
        }
        Get-IeDigest $key.Trim().ToLowerInvariant()
    }
    $keys | Sort-Object -Unique
}

function Assert-IeDirectory([string]$Directory) {
    if ($Directory -notmatch '^[a-z]:\\' -or [IO.Path]::GetFullPath($Directory) -cne $Directory -or
        $Directory.Substring(3).Contains(':') -or [IO.DriveInfo]::new($Directory.Substring(0,3)).DriveType -ne 'Fixed') {
        throw 'Expected a fixed local guard directory'
    }
    for ($p = [IO.DirectoryInfo]::new($Directory); $p; $p = $p.Parent) {
        if (!$p.Exists -or ($p.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Missing or linked guard directory' }
    }
}

function Assert-IeFile($Path) {
    if ([IO.File]::GetAttributes($Path) -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory)) {
        throw 'Unexpected guard path'
    }
}

function Write-IeState($Directory,$State,[switch]$First) {
    $payload = ConvertTo-Json -InputObject $State -Depth 8 -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes((Get-IeDigest $payload) + ':' + $payload)
    $path = "$Directory\owner.state"
    $stage = "$Directory\$([guid]::NewGuid().ToString('N')).tmp"
    $handle = [IO.File]::Open($stage,'CreateNew','Write','None')
    try { $handle.Write($bytes,0,$bytes.Length); $handle.Flush($true) }
    finally { $handle.Dispose() }
    if ($First) { [IO.File]::Move($stage,$path) }
    else {
        $backup = "$Directory\owner.previous"
        if ([IO.File]::Exists($backup)) { Assert-IeFile $backup }
        [IO.File]::Replace($stage,$path,$backup)
    }
    if ([IO.File]::ReadAllText($path) -cne [Text.Encoding]::UTF8.GetString($bytes)) { throw 'Guard readback failed' }
}

function Read-IeState($Directory) {
    Assert-IeFile "$Directory\owner.state"
    $data = [IO.File]::ReadAllText("$Directory\owner.state",[Text.UTF8Encoding]::new($false,$true))
    if ($data.Length -lt 67 -or $data[64] -ne ':' -or (Get-IeDigest $data.Substring(65)) -cne $data.Substring(0,64)) {
        throw 'Damaged guard state'
    }
    $state = $data.Substring(65) | ConvertFrom-Json -ErrorAction Stop
    if ($state.schema -cne 'OA/Invoice Entry/2' -or $state.protected -isnot [array] -or
        $state.through -isnot [long] -or $state.through -lt 0 -or
        $state.PSObject.Properties.Name -cnotcontains 'last_scheduled_turn' -or
        ($null -ne $state.last_scheduled_turn -and $state.last_scheduled_turn -cnotmatch '^[A-F0-9]{64}\z') -or
        $state.PSObject.Properties.Name -cnotcontains 'owner') { throw 'Unexpected guard state' }
    $owner = $state.owner
    if ($null -ne $owner -and ($owner -isnot [pscustomobject] -or $owner.mode -cnotin 'Direct','Scheduled' -or
        $owner.phase -cnotin 'Scanning','Review','InFlight' -or $owner.token_hash -cnotmatch '^[0-9A-F]{64}\z' -or
        $owner.yield_requested -isnot [bool] -or $owner.slot_ticks -notmatch '^\d+\z' -or
        ($owner.mode -ceq 'Scheduled' -and [long]$owner.slot_ticks -le 0))) { throw 'Invalid active owner' }
    if ($owner -and $owner.PSObject.Properties.Name -contains 'previous_keys' -and
        ($owner.previous_keys -isnot [array] -or !$owner.previous_keys.Count -or
         @($owner.previous_keys -cnotmatch '^[0-9A-F]{64}\z').Count)) { throw 'Invalid previous owner keys' }
    if ($owner -and ($owner.PSObject.Properties.Name -contains 'receipt_history' -or
        $owner.PSObject.Properties.Name -contains 'receipt_command' -or
        $owner.PSObject.Properties.Name -contains 'receipt_item') -and
        ($owner.receipt_history -isnot [string] -or $owner.receipt_history -cnotmatch '^[0-9A-F]{64}\z' -or
         $owner.receipt_command -isnot [string] -or $owner.receipt_command -cnotmatch '^[0-9A-F]{64}\z' -or
         $owner.receipt_item -isnot [string] -or $owner.receipt_item -cnotmatch '^[0-9A-F]{64}\z')) { throw 'Invalid receipt binding' }
    foreach ($item in (@($state.protected) + @($owner))) {
        if ($null -eq $item) { continue }
        if ($item.reference -cnotmatch '^[a-f0-9]{32}\z' -or $item.keys -isnot [array] -or !$item.keys.Count -or
            @($item.keys -cnotmatch '^[0-9A-F]{64}\z').Count) { throw 'Invalid guard binding' }
    }
    foreach ($item in $state.protected) {
        if (!$item -or $item.evidence -notmatch '^[a-f0-9]{64}\z') { throw 'Invalid isolated work' }
    }
    $state
}

function Initialize-IeGuard {
    param([Parameter(Mandatory)][string]$Directory)
    $ErrorActionPreference = 'Stop'
    Assert-IeDirectory $Directory
    if ([IO.Directory]::GetFileSystemEntries($Directory).Length) { throw 'Guard directory must be empty' }
    $gate = [IO.File]::Open("$Directory\owner.lock",'CreateNew','ReadWrite','None')
    try {
        Write-IeState $Directory ([ordered]@{
            schema='OA/Invoice Entry/2'; through=(Get-IeUtcNow).UtcTicks
            owner=$null; protected=@(); last_checkpoint=$null; last_scheduled_turn=$null
        }) -First
    } finally { $gate.Dispose() }
}

function Test-IeCurrentSlot([string]$SlotUtc,[DateTimeOffset]$Now) {
    # Validate the supplied window, never select a window from this process's clock.
    if ($SlotUtc -cnotmatch '^\d{4}-\d\d-\d\dT\d\d:\d\d:00Z\z') { return $false }
    try { $slot = [DateTimeOffset]::ParseExact($SlotUtc,'yyyy-MM-ddTHH:mm:ssK',[cultureinfo]::InvariantCulture) }
    catch { return $false }
    $local = [TimeZoneInfo]::ConvertTimeBySystemTimeZoneId($slot,'Eastern Standard Time')
    $minute = $local.Hour * 60 + $local.Minute
    $minute -ge 465 -and $minute -le 1380 -and $minute % 15 -eq 0 -and
        $Now -ge $slot -and $Now -lt $slot.AddMinutes(15) -and
        ($minute -ne 1380 -or $Now -lt $slot.AddMinutes(1))
}

function Test-IeReviewCurrent($Owner,$Now) {
    if ($Owner.mode -eq 'Direct') { return $true }
    $slot = [DateTimeOffset]::new([long]$Owner.slot_ticks,[TimeSpan]::Zero)
    !$Owner.yield_requested -and (Test-IeCurrentSlot $slot.ToString('yyyy-MM-ddTHH:mm:ssZ',[cultureinfo]::InvariantCulture) $Now)
}

function New-IeReservation($State,$Mode,$SlotTicks,$PreviousKeys) {
    $token = [guid]::NewGuid().ToString('N')
    $State.owner = [pscustomobject]@{
        reference=[guid]::NewGuid().ToString('N'); token_hash=(Get-IeDigest $token)
        mode=$Mode; phase='Scanning'; slot_ticks=$SlotTicks; yield_requested=$false
        keys=@(Get-IeDigest "scan/$token")
    }
    if ($PreviousKeys.Count) { Add-Member -InputObject $State.owner -NotePropertyName previous_keys -NotePropertyValue $PreviousKeys }
    [pscustomobject]@{status='Reserved';token=$token;reference=$State.owner.reference}
}

function Enter-IeItem($State,$Mode,$SlotTicks,$Keys,$PreviousKeys) {
    foreach ($item in $State.protected) {
        foreach ($key in $Keys) {
            if ($key -cin $item.keys) { return [pscustomobject]@{status='Protected';reference=$item.reference} }
        }
    }
    $newToken = [guid]::NewGuid().ToString('N')
    $State.owner = [pscustomobject]@{
        reference=[guid]::NewGuid().ToString('N'); token_hash=(Get-IeDigest $newToken)
        mode=$Mode; keys=$Keys; phase='Review'; slot_ticks=$SlotTicks; yield_requested=$false
    }
    if ($PreviousKeys.Count) { Add-Member -InputObject $State.owner -NotePropertyName previous_keys -NotePropertyValue $PreviousKeys }
    [pscustomobject]@{status='Acquired';token=$newToken;reference=$State.owner.reference}
}

# Use the same verified record for exclusion, entry and the pre-effect check.
# Keep the original message, parent link and business aliases even on a result.
function Get-IeRecordKeys($Record) {
    if (!$Record.message_id -or !$Record.dispatch_id -or $Record.destination.machine -cne 'OFFICEASSIST' -or
        $Record.destination.project_room -cne 'Invoice Entry' -or
        $Record.destination.task_id -cne (Get-PrPickupRooms)['Invoice Entry']) { throw 'Unexpected Invoice Entry record' }
    "message/$($Record.message_id)"
    if ($Record.parent_message_id) { "message/$($Record.parent_message_id)" }
    Get-PrPickupKeys $Record
    if ($Record.message_type -ceq 'result') { Get-PrOwnerWorkKeys $Record }
    foreach ($part in @($Record.payload) + @($Record.references)) {
        if ($part.packet_id) { "packet/$($part.packet_id)" }
        if ($part.delivery_request_id) { "delivery/$($part.delivery_request_id)" }
        if ($part.parent_message_id) { "message/$($part.parent_message_id)" }
        # Pickup distinguishes a return from a new request. An uncertain effect
        # must still block either route for its original invoice or source.
        if ($Record.message_type -ceq 'result') {
            foreach ($id in $part.source_message_ids) { if ($id) { "mail/$id" } }
            $vendor = ([string]$part.vendor).Trim()
            if ($part.invoice_no) { "invoice/$vendor/$($part.invoice_no)" }
            if ($part.invoice_id) { "invoice-id/$($part.invoice_id)" }
            if ($vendor -and $part.invoice_period) { "period/$vendor/$($part.invoice_period)" }
        }
    }
}

# Pass the returned IDs as additional BlockingMessageId values to both review
# and acceptance. This is a snapshot only. Enter checks the live state again.
function Get-IeGuardExclusions {
    param([Parameter(Mandatory)][string]$Directory, [Parameter(Mandatory)][AllowEmptyCollection()][array]$Records)
    $ErrorActionPreference = 'Stop'
    $snapshot = Invoke-IeGuard -Directory $Directory -Action Snapshot
    if ($snapshot.status -cne 'Snapshot') { throw 'Owner state unavailable' }
    if (!$snapshot.keys.Count) { return }
    $held = @{}
    foreach ($key in $snapshot.keys) { $held[$key]=$true }
    foreach ($record in $Records) {
        if ($record.destination.machine -cne 'OFFICEASSIST' -or $record.destination.project_room -cne 'Invoice Entry' -or
            $record.destination.task_id -cne (Get-PrPickupRooms)['Invoice Entry'] -or
            $record.state -cnotin 'Queued','Accepted','Processing') { continue }
        try { $recordKeys = @(Get-IeGuardKeys @(Get-IeRecordKeys $record)) }
        catch {
            if ($_.Exception.Message -cne 'Invalid owner work key' -or !$record.message_id) { throw }
            $record.message_id
            continue
        }
        foreach ($key in $recordKeys) {
            if ($held.ContainsKey($key)) { $record.message_id; break }
        }
    }
}

function Invoke-IeGuard {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Directory,
        [Parameter(Mandatory)][ValidateSet('Reserve','Bind','Check','Enter','Begin','Receipt','Boundary','ReleaseReview','Checkpoint','Next','Continue','Isolate','Resolve','Inspect','Snapshot')][string]$Action,
        [ValidateSet('Direct','Scheduled')][string]$Mode,
        [string]$SlotUtc,
        [Nullable[DateTimeOffset]]$Invoked,
        [string[]]$WorkKeys,
        [string]$Token,
        [string]$Evidence,
        [string]$TurnId,
        [string]$AcceptedMessageId,
        [string]$PreviousSuccess,
        [string]$CommandHistory,
        [string]$EventBinding,
        [ValidateSet('Scanning','Review','InFlight')][string]$ExpectedPhase,
        [string]$Reference,
        [switch]$StoppedVerified
    )
    $ErrorActionPreference = 'Stop'
    Assert-IeDirectory $Directory
    Assert-IeFile "$Directory\owner.lock"
    # Briefly wait for the file handle only, never repeat a state change.
    # A new scheduled opportunity never waits behind another owner.
    $wait = [Diagnostics.Stopwatch]::StartNew()
    $allowWait = $Token -or $Action -eq 'ReleaseReview' -or
        ($Mode -eq 'Direct' -and $Action -eq 'Reserve')
    while ($true) {
        try {
            $gate = [IO.File]::Open("$Directory\owner.lock",'Open','ReadWrite','None')
            break
        } catch {
            $cause = $_.Exception.GetBaseException()
            if ($cause -isnot [IO.IOException] -or ($cause.HResult -band 65535) -notin 32,33) { throw }
            if (!$allowWait -or $wait.ElapsedMilliseconds -ge 500) {
                return [pscustomobject]@{status='Busy';reason='LocalLock';yield_recorded=$false}
            }
            Start-Sleep -Milliseconds 20
        }
    }
    try {
        if ($TurnId) { Assert-IeOwnerFiles $Directory }
        $state = Read-IeState $Directory
        $active = $state.owner
        $now = Get-IeUtcNow
        if ($Action -eq 'Snapshot') {
            # Filter earlier items before ranking candidates, including during
            # Begin's fresh read. The current review must remain selectable.
            $held = @($state.protected | ForEach-Object { $_.keys })
            if ($active.previous_keys) { $held += $active.previous_keys }
            return [pscustomobject]@{status='Snapshot';keys=$held}
        }
        if ($Action -eq 'Inspect') {
            return [pscustomobject]@{
                status=if ($active) { 'Busy' } else { 'Idle' }
                reference=$active.reference; phase=$active.phase; yield_requested=$active.yield_requested
                protected=@($state.protected | ForEach-Object { $_.reference })
            }
        }
        if ($Action -in 'Enter','Reserve') {
            if ($Mode -cnotin 'Direct','Scheduled' -or ($Mode -eq 'Direct' -and ($SlotUtc -or $null -ne $Invoked))) { throw 'Expected direct or scheduled entry' }
            $ticks = 0
            if ($Mode -eq 'Scheduled') {
                if (!(Test-IeCurrentSlot $SlotUtc $now)) { return [pscustomobject]@{status='SkipSlot'} }
                $ticks = [DateTimeOffset]::Parse($SlotUtc,[cultureinfo]::InvariantCulture).UtcTicks
                if ($ticks -le $state.through -or ($TurnId -and $state.last_scheduled_turn -ceq (Get-IeDigest $TurnId))) {
                    return [pscustomobject]@{status='SkipSlot'}
                }
                # Check admission under the lock. Later checkpoints must still work.
                if ($null -eq $Invoked -or $Invoked -gt $now -or $Invoked.UtcTicks -lt $ticks -or
                    $now.UtcTicks -ge ($ticks + [TimeSpan]::FromMinutes(5).Ticks)) {
                    return [pscustomobject]@{status='SkipSlot'}
                }
            }
            if ($Action -eq 'Enter') { $keys = @(Get-IeGuardKeys $WorkKeys) }
            if ($active) {
                if ($Mode -eq 'Direct' -and $active.mode -eq 'Scheduled' -and !$active.yield_requested) {
                    $active.yield_requested=$true
                    Write-IeState $Directory $state
                }
                return [pscustomobject]@{status='Busy';reason='ActiveOwner';yield_recorded=$active.yield_requested}
            }
            if ($Mode -ceq 'Scheduled' -and $TurnId) {
                if ($EventBinding -cnotmatch '^[A-F0-9]{64}\z') { throw 'Missing heartbeat identity' }
                $state.last_scheduled_turn = Get-IeDigest $TurnId
            }
            if ($Action -eq 'Reserve') {
                # No queue read until this turn owns a slot. A reservation can
                # never begin an effect, even with its own token.
                $reply = New-IeReservation $state $Mode $ticks
            } else { $reply = Enter-IeItem $state $Mode $ticks $keys }
        } elseif ($Action -eq 'ReleaseReview') {
            # A lost read-only token cannot start work after the state is
            # cleared. Never interpret expiry alone as evidence of a stop.
            if (!$StoppedVerified -or !$active -or $Reference -cne $active.reference -or
                $ExpectedPhase -cnotin 'Scanning','Review' -or $active.phase -cne $ExpectedPhase -or
                $Evidence -cnotmatch '^[a-fA-F0-9]{64}\z') { throw 'Expected an exact stopped read-only review' }
            $state.last_checkpoint=@{reference=$Reference;action='ReleaseReview';phase=$ExpectedPhase;evidence=$Evidence}
            $state.owner=$null
            $reply=[pscustomobject]@{status='Released';reference=$Reference}
        } elseif ($Action -eq 'Resolve') {
            if ($active) { return [pscustomobject]@{status='Busy'} }
            $match = @($state.protected | Where-Object { $_.reference -ceq $Reference })
            if ($match.Count -ne 1 -or $Evidence -cnotmatch '^[a-fA-F0-9]{64}\z' -or
                $Evidence -ieq $match[0].evidence) { throw 'Expected an exact exception and new reconciliation evidence' }
            $state.protected = @($state.protected | Where-Object { $_.reference -cne $Reference })
            $state.last_checkpoint = @{reference=$Reference; action='Resolve'; evidence=$Evidence}
            $reply = [pscustomobject]@{status='Resolved'}
        } else {
            if (!$active) { throw 'No active owner' }
            if ($Action -eq 'Isolate' -and $StoppedVerified) {
                # Recovery requires separate evidence that the old actor can no longer act.
                if ($active.reference -cne $Reference) { throw 'Wrong interrupted owner' }
            } elseif (!$Token -or (Get-IeDigest $Token) -cne $active.token_hash) { throw 'Wrong owner token' }
            if (($active.turn_hash -or $TurnId) -and !($Action -eq 'Isolate' -and $StoppedVerified)) {
                if (!$TurnId -or $active.turn_hash -cne (Get-IeDigest $TurnId)) { throw 'Wrong owner turn' }
                if ($active.mode -ceq 'Scheduled' -and (!$EventBinding -or $active.event_binding -cne $EventBinding)) {
                    throw 'Wrong heartbeat event'
                }
            }
            if ($ExpectedPhase -and $ExpectedPhase -cne $active.phase) { throw 'Unexpected owner phase' }
            if ($Action -in 'Check','Begin' -and ($active.receipt_item -or $AcceptedMessageId)) {
                if (!$AcceptedMessageId -or (Get-IeDigest $AcceptedMessageId) -cne $active.receipt_item -or
                    $PreviousSuccess -cne $active.receipt_command -or
                    $CommandHistory -cne $active.receipt_history -or
                    !$env:CODEX_TOOL_CALL_ID -or (Get-IeDigest $env:CODEX_TOOL_CALL_ID) -ceq $active.receipt_command) {
                    throw 'Expected the same receipt in a fresh command'
                }
            }
            if ($Mode -and $Mode -cne $active.mode) { throw 'Wrong turn type' }
            if ($Mode -ceq 'Scheduled' -and (!$SlotUtc -or
                $SlotUtc -cne [DateTimeOffset]::new([long]$active.slot_ticks,[TimeSpan]::Zero).ToString('yyyy-MM-ddTHH:mm:ssZ',[cultureinfo]::InvariantCulture))) {
                throw 'Wrong scheduled opportunity'
            }
            if ($Action -eq 'Receipt') {
                # A verified receipt ends this command's authority. Keep the
                # same owner and opportunity, rotate the decision and token.
                $keys = @(Get-IeGuardKeys $WorkKeys)
                if ($active.phase -cne 'InFlight' -or $active.receipt_command -or !$TurnId -or
                    $CommandHistory -cnotmatch '^[A-F0-9]{64}\z' -or
                    !$env:CODEX_TOOL_CALL_ID -or !$AcceptedMessageId -or
                    (Get-IeDigest "message/$($AcceptedMessageId.ToLowerInvariant())") -cnotin $active.keys -or
                    $Evidence -cnotmatch '^[a-f0-9]{64}\z') { throw 'Missing verified receipt binding' }
                $state.last_checkpoint=@{reference=$active.reference;action='Receipt';evidence=$Evidence}
                $state.owner=$null
                if (Test-IeReviewCurrent $active $now) {
                    $reply=Enter-IeItem $state $active.mode $active.slot_ticks $keys $active.previous_keys
                    if ($reply.status -cne 'Acquired') { throw 'Receipt review protected' }
                    Add-Member -InputObject $state.owner -NotePropertyName receipt_command -NotePropertyValue (Get-IeDigest $env:CODEX_TOOL_CALL_ID)
                    # Expect exactly this command appended to the original ordered history.
                    Add-Member -InputObject $state.owner -NotePropertyName receipt_history -NotePropertyValue (Get-IeDigest ($CommandHistory + $state.owner.receipt_command))
                    Add-Member -InputObject $state.owner -NotePropertyName receipt_item -NotePropertyValue (Get-IeDigest $AcceptedMessageId)
                } else { $reply=[pscustomobject]@{status='Yielded'} }
            } elseif ($Action -eq 'Boundary') {
                # The caller must already have verified the exact record at a
                # known safe stopping point. This cannot resolve a lost reply.
                if ($active.phase -cne 'InFlight' -or $Evidence -cnotmatch '^[a-fA-F0-9]{64}\z') {
                    throw 'Expected a verified in-flight checkpoint'
                }
                if (Test-IeReviewCurrent $active $now) { return [pscustomobject]@{status='Current'} }
                $state.last_checkpoint=@{reference=$active.reference;action='Yield';evidence=$Evidence}
                $state.owner=$null
                $reply=[pscustomobject]@{status='Yielded';reference=$active.reference}
            } elseif ($Action -in 'Bind','Check') {
                $phase = if ($Action -eq 'Bind') { 'Scanning' } else { 'Review' }
                if ($active.phase -cne $phase) { throw 'Unexpected review phase' }
                if (!(Test-IeReviewCurrent $active $now)) {
                    $state.owner=$null
                    $reply = [pscustomobject]@{status='Yielded'}
                } elseif ($Action -eq 'Check') {
                    return [pscustomobject]@{status='Current'}
                } else {
                    $state.owner=$null
                    $keys = @(Get-IeGuardKeys $WorkKeys)
                    if (@($keys | Where-Object { $_ -cin $active.previous_keys }).Count) {
                        $reply = [pscustomobject]@{status='RelatedWork'}
                    } else {
                        $reply = Enter-IeItem $state $active.mode $active.slot_ticks $keys $active.previous_keys
                    }
                }
            } elseif ($Action -eq 'Begin') {
                $keys = @(Get-IeGuardKeys $WorkKeys)
                if (($keys -join ',') -cne ($active.keys -join ',') -or $active.phase -cne 'Review') {
                    throw 'Different work or action already started'
                }
                if (Test-IeReviewCurrent $active $now) {
                    $active.phase='InFlight'
                    $reply = [pscustomobject]@{status='Started'}
                } else {
                    # Nothing started. A stale or preempted review may release safely.
                    $state.owner=$null
                    $reply = [pscustomobject]@{status='Yielded'}
                }
            } else {
                if ($Evidence -cnotmatch '^[a-fA-F0-9]{64}\z') { throw 'Missing verified checkpoint evidence' }
                $state.last_checkpoint = @{reference=$active.reference; action=$Action; evidence=$Evidence}
                $state.owner=$null
                if ($Action -eq 'Isolate') {
                    $state.protected += [pscustomobject]@{
                        reference=$active.reference; keys=$active.keys; evidence=$Evidence
                    }
                    $reply = [pscustomobject]@{status='Isolated';reference=$active.reference}
                } elseif ($Action -eq 'Continue' -and (Test-IeReviewCurrent $active $now)) {
                    if ($active.phase -ceq 'Scanning') { throw 'Already scanning' }
                    $previous = @(($active.keys + $active.previous_keys) | Where-Object { $_ } | Sort-Object -Unique)
                    $reply = New-IeReservation $state $active.mode $active.slot_ticks $previous
                } elseif ($Action -eq 'Next' -and (Test-IeReviewCurrent $active $now)) {
                    # Same opportunity, new item and new token. Never transfer an old decision.
                    $keys = @(Get-IeGuardKeys $WorkKeys)
                    $previous = @(($active.keys + $active.previous_keys) | Where-Object { $_ } | Sort-Object -Unique)
                    if (@($keys | Where-Object { $_ -cin $previous }).Count) { throw 'Next item must be independent' }
                    $reply = Enter-IeItem $state $active.mode $active.slot_ticks $keys $previous
                } else {
                    $reply = [pscustomobject]@{status='Released'}
                }
            }
        }
        if ($TurnId -and $state.owner -and $reply.status -cin 'Reserved','Acquired') {
            Add-Member -InputObject $state.owner -NotePropertyName turn_hash -NotePropertyValue (Get-IeDigest $TurnId)
            if ($Mode -ceq 'Scheduled') {
                Add-Member -InputObject $state.owner -NotePropertyName event_binding -NotePropertyValue $EventBinding
            }
        }
        # Closing an owner also consumes every slot it occupied, including skipped starts.
        $state.through = [Math]::Max($state.through,$now.UtcTicks)
        Write-IeState $Directory $state
        $reply
    } finally { $gate.Dispose() }
}
