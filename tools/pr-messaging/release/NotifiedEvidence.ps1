# Development reader only. Requires RecipientEvidence.ps1, RecipientPickup.ps1
# and low-token/Common.ps1. No installed code, CLI, queue or worker is invoked.
# Keep the disabled task and the post-retirement 0.4.16 evidence together.
function Assert-PrNotifiedJournalPrefix($Config,$Journal,$Baseline) {
    # Caller authenticates the frozen file by its post-retirement hash.
    # Save-Journal rewrites updated_at_utc and reserializes the full object.
    foreach ($copy in $Baseline,$Journal) {
        if (($copy.schema_version -isnot [int] -and $copy.schema_version -isnot [long]) -or
            $copy.schema_version -ne 2 -or $copy.entries -isnot [array] -or
            $copy.machine -isnot [string] -or $copy.machine -cne $Config.expected_machine -or
            $copy.sid -isnot [string] -or $copy.sid -cne $Config.expected_sid -or
            $copy.owner -isnot [string] -or $copy.owner -cne $Config.owner -or
            $copy.generation -isnot [string] -or $copy.generation -cne $Config.generation -or
            ($copy.created_at_utc -isnot [string] -and $copy.created_at_utc -isnot [datetime]) -or
            !$copy.created_at_utc -or $copy.created_at_utc -cne $Baseline.created_at_utc) {
            throw 'Notification journal identity changed'
        }
    }
    $count = $Baseline.entries.Count
    if (!$count -or $Journal.entries.Count -lt $count) { throw 'Truncated notification journal' }
    if (![object]::ReferenceEquals($Baseline,$Journal)) {
        $prefix = $Journal.entries[0..($count-1)]
        if ((Get-LtVersion $prefix) -cne (Get-LtVersion $Baseline.entries)) { throw 'Changed historical journal entries' }
    }
}

function Get-PrNotifiedContext {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    if ([Environment]::MachineName -cne 'OFFICEASSIST' -or
        $identity.User.Value -cne 'S-1-5-21-2400897705-814644915-876046736-1010' -or
        $identity.Name -ine 'OfficeAssist\OfficeAssistLogin' -or
        [Security.Principal.WindowsPrincipal]::new($identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
        [Environment]::GetFolderPath('LocalApplicationData') -ine 'C:\Users\OfficeAssistLogin\AppData\Local' -or
        [IO.DriveInfo]::new('C:\').DriveType -ne 'Fixed' -or ![Environment]::Is64BitProcess -or
        $PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or
        $PSScriptRoot -ine 'C:\Codex\Wiki Files\tools\pr-messaging\release') { throw 'Wrong notification evidence context' }
    $rooms = Get-PrPickupRooms
    $task = $env:CODEX_THREAD_ID
    $names = @($rooms.Keys | Where-Object { $rooms[$_] -ceq $task })
    if ($names.Count -ne 1) { throw 'Wrong notification recipient' }
    Assert-PrPickupOwner $names[0] $task 'OFFICEASSIST'
    [pscustomobject]@{
        Root='C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging'
        Task=$task
        Config='14947C3D0F1B6B279C13EEAF82581D566E26024BEAB8DAD4C91A9D7EF26A336D'
        Journal='031EDC7748700574752B79EE3FE72D9E4E1F54AFBD80B93D20B3011D4657B254'
        Rows=10354
        Last='A493944376205884CD3BCC7B254C123ACCF31A4896DFCCF35CEBFDCD98600D2E'
        Original='5574F61F55B0B45B14C2A90E34D0C76951F103D1E35B4645E34414CAB4E6E157'
        Markers='C7B8AE9DC4F809502C3FD9B6CCB2B935AEA3430E7C508706192AFAE997837BA3'
    }
}

function Read-PrNotifiedFiles($Context,$Lock) {
    $root = $Context.Root
    $base = "$root\low-token"
    $state = "$base\production"
    $release = "$base\releases\0.4.16"
    $checked = @{}
    foreach ($handle in $Lock.Upgrade,$Lock.Worker,$Lock.Client) {
        if ($handle -isnot [IO.FileStream] -or !$handle.CanRead) { throw 'Notification read lock lost' }
        Assert-PrEvidencePath $handle.Name $checked
    }
    if ($Lock.Upgrade.Name -ine "$base\releases\0.4.15.upgrade.lock" -or
        $Lock.Worker.Name -ine "$state\worker.lock" -or $Lock.Client.Name -ine "$root\client.json") {
        throw 'Wrong notification lock'
    }
    Assert-PrEvidenceTask
    $procedures = Assert-PrInstalledPickup 'C:\Codex\Wiki Files\skills' 'C:\Users\OfficeAssistLogin\.codex\skills' $checked
    $media = Assert-PrEvidenceRelease $release $checked
    $config = $media['low-token/config.json']
    $configBytes = Read-PrEvidenceBytes "$release\low-token\config.json" $checked $Context.Config
    $holds = $media['low-token/holds.json'].holds
    if ($holds -isnot [array] -or $holds.Count -ne 0) {
        throw 'Unexpected permanent hold register'
    }
    $client = Read-PrEvidenceBytes "$root\client.json" $checked
    Assert-PrEvidenceClient $config (ConvertFrom-PrEvidenceJson $client) $root
    $journal = Read-PrEvidenceBytes "$state\journal.json" $checked
    $journalHash = Get-PrEvidenceHash $journal
    $frozen = $null
    if ($journalHash -cne $Context.Journal) {
        # Requires a separately provisioned, protected original BEFORE enabling
        # a successor. There is no backup journal in the 0.4.16 rollback set.
        $frozen = Read-PrEvidenceBytes "$base\notification-baseline\journal.json" $checked $Context.Journal
    }
    $last = Read-PrEvidenceBytes "$state\last-cli-result.json" $checked $Context.Last
    $original = Read-PrEvidenceBytes "$release.rollback\original.xml" $checked $Context.Original
    Assert-PrEvidencePath "$state\submissions" $checked
    $files = [ordered]@{}
    $pins = [ordered]@{
        owner=$Context.Task; procedures=$procedures; client=(Get-PrEvidenceHash $client)
        configuration=(Get-PrEvidenceHash $configBytes); journal=$journalHash; baseline=$Context.Journal
        marker_baseline=$Context.Markers; previous=$Context.Last; xml=$Context.Original
    }
    foreach ($folder in "$state\submissions",$state) {
        foreach ($item in Get-ChildItem -LiteralPath $folder -Force -ErrorAction Stop | Sort-Object Name) {
            if ($folder -ceq $state -and $item.Name -notlike 'cli-*.json') { continue }
            if ($item.PSIsContainer) { throw 'Unexpected notification evidence directory' }
            $key = $item.FullName.Substring($state.Length+1)
            $bytes = Read-PrEvidenceBytes $item.FullName $checked
            $files.Add($key,$bytes)
            $pins.Add($key,(Get-PrEvidenceHash $bytes))
        }
    }
    [pscustomobject]@{
        Config=$config; Holds=$holds; Journal=$journal; Baseline=$frozen; Last=$last
        Original=$original; Files=$files; Pins=$pins; Digest=(Get-LtVersion $pins)
    }
}

function Open-PrNotificationReadLock($Base,[int]$BudgetMs) {
    # A signal can reach the owner while the worker is still persisting its
    # evidence. Wait only for a file sharing conflict, never for a failed write.
    $watch = [Diagnostics.Stopwatch]::StartNew()
    do {
        try { return Open-PrEvidenceLock $Base @{} }
        catch {
            $cause = $_.Exception.GetBaseException()
            if ($cause -isnot [IO.IOException] -or ($cause.HResult -band 65535) -notin 32,33) { throw }
            $left = $BudgetMs - $watch.ElapsedMilliseconds
            if ($left -le 0) { throw 'Worker evidence busy. Leave the original notification pending.' }
            Start-Sleep -Milliseconds ([Math]::Min([long]250,$left))
        }
    } while ($watch.ElapsedMilliseconds -lt $BudgetMs)
    throw 'Worker evidence busy. Leave the original notification pending.'
}

function Get-PrNotifiedEvidence {
    [CmdletBinding(DefaultParameterSetName='Notification')]
    param(
        [Parameter(Mandatory,ParameterSetName='Notification')][string]$MessageId,
        [Parameter(Mandatory,ParameterSetName='Notification')][string]$AttemptId,
        [Parameter(Mandatory,ParameterSetName='Normal')][switch]$ForNormalPickup,
        [switch]$RetainLock
    )
    $ErrorActionPreference = 'Stop'
    if (!$ForNormalPickup -and ($MessageId -cnotmatch '^[a-zA-Z0-9][a-zA-Z0-9._-]{2,127}\z' -or
        $AttemptId -cnotmatch '^lt-[a-f0-9]{32}\z')) { throw 'Invalid notification identifiers' }
    $context = Get-PrNotifiedContext
    $checked = @{}
    $budget = if ($ForNormalPickup) { 0 } else { 10000 }
    $lock = Open-PrNotificationReadLock "$($context.Root)\low-token" $budget
    try {
        $client = "$($context.Root)\client.json"
        Assert-PrEvidencePath $client $checked
        $lock.Client = [IO.File]::Open($client,'Open','Read','Read')
        $view = Read-PrNotifiedFiles $context $lock
        if (![Text.Encoding]::UTF8.GetString($view.Journal).TrimStart().StartsWith('{')) {
            throw 'Invalid journal document'
        }
        $journal = ConvertFrom-PrEvidenceJson $view.Journal
        $baseline = $journal
        if ($null -ne $view.Baseline) { $baseline = ConvertFrom-PrEvidenceJson $view.Baseline }
        if ($baseline.entries.Count -ne $context.Rows) { throw 'Unexpected historical entry count' }
        Assert-PrNotifiedJournalPrefix $view.Config $journal $baseline
        $blocks = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $unresolved = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $last = ConvertFrom-PrEvidenceJson $view.Last
        # The historical prefix has no open holds after both retirements. Additional
        # attempts may be open, so index them separately from the fixed prefix.
        foreach ($id in Get-PrEvidenceBlocks $baseline $view.Holds @() $last) { [void]$blocks.Add($id) }
        $byAttempt = @{}
        $suffix = @{}
        for ($i=0; $i -lt $journal.entries.Count; $i++) {
            $row = $journal.entries[$i]
            if ($row.attempt_id -isnot [string] -or !$row.attempt_id -or $byAttempt.ContainsKey($row.attempt_id)) {
                throw 'Duplicate or invalid journal attempt'
            }
            $byAttempt.Add($row.attempt_id,$row)
            if ($i -lt $context.Rows) { continue }
            if ($row.message_id -isnot [string] -or $row.message_id -cnotmatch '^[a-zA-Z0-9][a-zA-Z0-9._-]{2,127}\z' -or
                $row.dispatch_id -isnot [string] -or $row.dispatch_id -cnotmatch '^[a-zA-Z0-9][a-zA-Z0-9._-]{2,127}\z' -or
                $row.attempt_id -cnotmatch '^lt-[a-f0-9]{32}\z' -or $row.payload_hash -isnot [string] -or
                $row.payload_hash -cnotmatch '^[a-f0-9]{64}\z' -or $row.destination_task_id -isnot [string] -or
                $row.destination_task_id -cnotin $view.Config.destinations.task_id -or $row.phase -isnot [string] -or
                $row.adapter_release -isnot [string] -or $row.adapter_release -cne $view.Config.release -or
                $row.adapter_sha256 -isnot [string] -or $row.adapter_sha256 -ine $view.Config.adapter_sha256 -or
                $row.worker_config_sha256 -isnot [string] -or $row.worker_config_sha256 -ine $view.Pins.configuration -or
                $row.phase -cnotin 'planned','claimed','submission_started','submitted','awaiting_completion','unresolved','closed') {
                throw 'Invalid appended journal entry'
            }
            foreach ($field in 'outcome','submission_started_at_utc','submission_completed_at_utc','submission_evidence') {
                if (!$row.PSObject.Properties[$field]) { throw 'Incomplete journal evidence' }
            }
            $suffix.Add($row.attempt_id,$row)
            if ($row.phase -cne 'closed' -or $row.outcome -isnot [string] -or $row.outcome -cne 'NotClaimed' -or
                $null -ne $row.submission_started_at_utc -or $null -ne $row.submission_completed_at_utc -or
                $null -ne $row.submission_evidence) {
                [void]$blocks.Add($row.message_id)
                [void]$blocks.Add($row.dispatch_id)
                if ($row.phase -cne 'closed' -or $row.outcome -isnot [string] -or $row.outcome -cne 'Delivered') {
                    [void]$unresolved.Add($row.message_id)
                    # The owner must be able to review its own confirmed
                    # notification even when message and dispatch IDs differ.
                    if ($ForNormalPickup -or $row.attempt_id -cne $AttemptId) {
                        [void]$unresolved.Add($row.dispatch_id)
                    }
                }
            }
        }
        $markers = [Collections.Generic.List[object]]::new()
        $historic = [Collections.Generic.List[string]]::new()
        $notices = @{}
        $results = @{}
        foreach ($key in $view.Files.Keys) {
            $bytes = $view.Files[$key]
            if (![Text.Encoding]::UTF8.GetString($bytes).TrimStart().StartsWith('{')) { throw 'Invalid notification evidence file' }
            $file = ConvertFrom-PrEvidenceJson $bytes
            $attempt = $file.attempt_id
            if ($attempt -isnot [string] -or !$attempt -or $file.message_id -isnot [string] -or !$file.message_id) {
                throw 'Invalid notification evidence identity'
            }
            $row = $byAttempt[$attempt]
            if (!$row -or $row.message_id -cne $file.message_id -or $row.attempt_id -cne $attempt) {
                throw 'Unjournaled notification evidence'
            }
            [void]$blocks.Add($file.message_id)
            $dispatch = Get-PrOptionalEvidenceId $row 'dispatch_id'
            $declared = Get-PrOptionalEvidenceId $file 'dispatch_id'
            if ($dispatch) { [void]$blocks.Add($dispatch) }
            if ($declared) { [void]$blocks.Add($declared) }
            if ($suffix.ContainsKey($attempt) -and $row.outcome -cne 'Delivered') {
                [void]$unresolved.Add($file.message_id)
                if ($ForNormalPickup -or $attempt -cne $AttemptId) {
                    [void]$unresolved.Add($dispatch)
                    if ($declared) { [void]$unresolved.Add($declared) }
                } elseif ($declared -and $declared -cne $dispatch) {
                    throw 'Notification dispatch mismatch'
                }
            }
            if ($key.StartsWith('submissions\',[StringComparison]::Ordinal)) {
                $name = [IO.Path]::GetFileName($key)
                if ($name -cne ($file.message_id+'--'+$attempt+'.json')) { throw 'Submission marker name mismatch' }
                $markers.Add($file)
                $notices.Add($attempt,$file)
                if (!$suffix.ContainsKey($attempt)) { $historic.Add($name+':'+$view.Pins[$key]) }
            } else {
                if (!$suffix.ContainsKey($attempt) -or $key -cne ('cli-'+$attempt+'.json') -or
                    $file.thread_id -isnot [string] -or $file.thread_id -cne $row.destination_task_id) {
                    throw 'CLI result identity mismatch'
                }
                $results.Add($attempt,[Text.UTF8Encoding]::new($false,$true).GetString($bytes))
            }
        }
        $lf = [char]10
        $snapshot = [Text.Encoding]::UTF8.GetString($view.Original) + $lf + ($historic -join $lf)
        if ((Get-PrEvidenceHash ([Text.Encoding]::UTF8.GetBytes($snapshot))) -cne $context.Markers) {
            throw 'Historical submission inventory changed'
        }
        $inputs = $null
        if (!$ForNormalPickup) {
            $target = $suffix[$AttemptId]
            $raw = $results[$AttemptId]
            if (!$target -or $target.message_id -cne $MessageId -or $target.destination_task_id -cne $context.Task -or
                $last.attempt_id -ieq $AttemptId -or $last.message_id -ieq $MessageId -or
                !$notices.ContainsKey($AttemptId) -or !$raw -or
                $target.submission_evidence.stderr_sha256 -isnot [string] -or
                $target.submission_evidence.stdout_sha256 -isnot [string] -or
                $target.submission_evidence.stderr_sha256 -cne (Get-LtSha256 '') -or
                $target.submission_evidence.stdout_sha256 -cne (Get-LtSha256 ($raw+[Environment]::NewLine))) {
                throw 'Unconfirmed local notification'
            }
            $inputs = @{
                Config=$view.Config; ConfigHash=$view.Pins.configuration; Journal=$journal; Holds=$view.Holds
                Markers=$markers.ToArray(); MessageId=$MessageId; AttemptId=$AttemptId; ResultJson=$raw
            }
        }
        $result = [pscustomobject]@{
            Inputs=$inputs; Digest=$view.Digest; Holds=$view.Holds; BlockingMessageIds=@($blocks)
            UnresolvedMessageIds=@($unresolved); Lock=$null; approved=$false
        }
        if ($RetainLock) { $result.Lock=$lock; $lock=$null }
        return $result
    } finally { if ($lock) { $lock.Dispose() } }
}

function Assert-PrNotifiedEvidenceCurrent($Local) {
    # Caller owns the retained read locks and the canonical queue lock. Recheck
    # identity, task, ACLs, file inventory and hashes without reparsing the journal.
    $ErrorActionPreference = 'Stop'
    if (!$Local.Lock -or !$Local.Digest) { throw 'Missing notification evidence lock' }
    $context = Get-PrNotifiedContext
    $view = Read-PrNotifiedFiles $context $Local.Lock
    if ($view.Digest -cne $Local.Digest) { throw 'Notification evidence changed before acceptance' }
}
