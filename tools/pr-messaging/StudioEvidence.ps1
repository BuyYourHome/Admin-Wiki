# WESSTUDIO only. Load after low-token\Common.ps1. Inspect data, never invoke a
# worker, its installed scripts, the CLI, or a task. No fixture paths at entry.
function Resolve-PrStudioRelease($Task,[string]$Base,[string]$Sid) {
    if ($Task.TaskPath -cne '\' -or $Task.TaskName -cne 'BYH PR Messaging Worker - WESSTUDIO' -or
        @($Task.Actions).Count -ne 1 -or $Task.Actions[0].Execute -ine 'C:\Windows\System32\wscript.exe' -or
        $Task.Principal.RunLevel -ne 'Limited' -or $Task.Principal.LogonType -ne 'Interactive') {
        throw 'Unexpected WESSTUDIO worker task'
    }
    $principal = [string]$Task.Principal.UserId
    if ($principal -ine $Sid) {
        $principal = ([Security.Principal.NTAccount]$principal).Translate([Security.Principal.SecurityIdentifier]).Value
    }
    # Read the selected package from the actual launcher, never the newest folder.
    $pattern = '^//B //NoLogo "' + [regex]::Escape("$Base\releases\") +
        '(0\.4\.(?:[7-9]|1[0-3]))\\low-token\\Invoke-LowTokenWorkerHidden\.vbs" '
    if ($principal -cne $Sid -or $Task.Actions[0].Arguments -inotmatch $pattern) {
        throw 'Wrong WESSTUDIO task principal or release'
    }
    $release = $Matches[1]
    $pkg = "$Base\releases\$release\low-token"
    $expected = '//B //NoLogo "{0}\Invoke-LowTokenWorkerHidden.vbs" "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" "{0}\Invoke-LowTokenWorker.ps1" "{0}\config.json" "Live"' -f $pkg
    if ($Task.Actions[0].Arguments -ine $expected) { throw 'Unexpected WESSTUDIO worker action' }
    $release
}

function Assert-PrStudioBindings($Config,$Client,$Journal,[string]$Root,[string]$Sid,[string]$Release) {
    $queue = '\\WES-VIDEOEDITOR\BYH-PRMessaging$'
    $pkg = "$Root\low-token\releases\$Release\low-token"
    if ($Config.schema_version -ne 1 -or $Config.release -cne $Release -or
        $Config.expected_machine -cne 'WESSTUDIO' -or $Config.expected_sid -cne $Sid -or
        $Config.owner -cne 'low-token-wesstudio' -or $Config.generation -cne '0.4.0' -or
        $Config.dispatcher_task_id -cne '01a06337-1b59-7dc2-9586-6660eb7b5da7' -or
        $Config.client_path -ine "$Root\client.json" -or $Config.queue_path -cne $queue -or
        $Config.state_directory -ine "$Root\low-token\production" -or
        $Config.adapter_kind -cne 'CodexQueue' -or $Config.adapter_path -ine "$pkg\Invoke-CodexQueueAdapter.ps1" -or
        $Config.manager_path -ine 'C:\Codex\Wiki Files\tools\pr-messaging\Manage-ProjectRoomMessage.ps1' -or
        $Config.manifest_directory -ine 'C:\Codex\Wiki Files\config\pr-messaging-manifests' -or
        $Config.destinations -isnot [array] -or $Client.schema_version -ne 1 -or
        $Client.machine -cne 'WESSTUDIO' -or $Client.queue_path -cne $queue -or
        $Client.registrations -isnot [array] -or $Journal.schema_version -ne 2 -or
        $Journal.machine -cne 'WESSTUDIO' -or $Journal.sid -cne $Sid -or
        $Journal.owner -cne $Config.owner -or $Journal.generation -cne $Config.generation -or
        $Journal.entries -isnot [array]) { throw 'Wrong WESSTUDIO registration, worker or journal' }

    $rooms = @{
        'Jean Wright'='019e8e54-f8c3-7233-88dd-e1dffd79c9a6'
        'Create PR'='019fdc5e-a1da-7e10-b388-a3be3830ac89'
    }
    foreach ($item in @($Client.registrations) + @($Config.destinations)) {
        if ($item.project_room -isnot [string] -or $item.task_id -isnot [string] -or
            !$item.project_room.Trim() -or $item.project_room -cne $item.project_room.Trim() -or
            !$item.task_id.Trim() -or $item.task_id -cne $item.task_id.Trim()) {
            throw 'Malformed WESSTUDIO registration'
        }
    }
    foreach ($room in $rooms.Keys) {
        $id = $rooms[$room]
        $registered = @($Client.registrations | Where-Object { $_.project_room -eq $room -or $_.task_id -eq $id })
        $pins = @($Config.destinations | Where-Object { $_.project_room -eq $room -or $_.task_id -eq $id })
        if ($registered.Count -ne 1 -or $registered[0].project_room -cne $room -or $registered[0].task_id -cne $id -or
            $pins.Count -gt 1 -or ($room -ceq 'Create PR' -and !$pins.Count) -or
            ($pins.Count -and ($pins[0].machine -cne 'WESSTUDIO' -or
             $pins[0].project_room -cne $room -or $pins[0].task_id -cne $id))) {
            throw "Missing or conflicting WESSTUDIO binding for $room"
        }
        # Owner pickup on an existing turn is independent of a wake-up pin.
        if ($room -ceq 'Jean Wright') { $jeanPinned = $pins.Count -eq 1 }
    }
    $jeanPinned
}

function Get-PrStudioExclusions($Entries,$Holds,$Markers,$Last) {
    if ($Entries -isnot [array] -or $Holds -isnot [array] -or $Markers -isnot [array]) {
        throw 'Missing WESSTUDIO transport inventory'
    }
    $blocked = @{}
    $unresolved = @{}
    $proof = @{}
    $seen = @{}
    $source = @($Holds) + @($Markers)
    if ($null -ne $Last) { $source += $Last }
    foreach ($row in $source) {
        if ($row.message_id -isnot [string] -or $row.attempt_id -isnot [string]) { throw 'Missing WESSTUDIO evidence identity' }
        Assert-LtId $row.message_id
        Assert-LtId $row.attempt_id
        if ($proof.ContainsKey($row.attempt_id) -and $proof[$row.attempt_id] -cne $row.message_id) {
            throw 'Conflicting WESSTUDIO evidence'
        }
        $proof[$row.attempt_id] = $row.message_id
        $blocked[$row.message_id] = $true
        if ($row.PSObject.Properties['dispatch_id'] -and $null -ne $row.dispatch_id) {
            if ($row.dispatch_id -isnot [string]) { throw 'Invalid WESSTUDIO evidence alias' }
            Assert-LtId $row.dispatch_id
            $blocked[$row.dispatch_id] = $true
        }
    }
    foreach ($row in $Holds) { $unresolved[$row.message_id] = $true }
    foreach ($row in $Entries) {
        if ($row.message_id -isnot [string] -or $row.attempt_id -isnot [string] -or
            $row.destination_task_id -isnot [string] -or $row.payload_hash -isnot [string] -or
            $row.payload_hash -cnotmatch '^[a-f0-9]{64}\z' -or $row.phase -isnot [string] -or
            $row.phase -cnotin 'planned','claimed','submission_started','submitted','awaiting_completion','unresolved','closed') {
            throw 'Malformed WESSTUDIO journal'
        }
        Assert-LtId $row.message_id
        Assert-LtId $row.attempt_id
        Assert-LtUuid $row.destination_task_id
        $seen.Add($row.attempt_id,$true)
        $submitted = $proof.ContainsKey($row.attempt_id)
        if ($submitted -and $proof[$row.attempt_id] -cne $row.message_id) { throw 'Conflicting WESSTUDIO journal identity' }
        if ($row.phase -ceq 'closed' -and $row.outcome -is [string] -and $row.outcome -ceq 'NotClaimed' -and !$submitted -and
            $null -eq $row.submission_started_at_utc -and $null -eq $row.submission_completed_at_utc -and
            $null -eq $row.submission_evidence) { continue }
        $blocked[$row.message_id] = $true
        $pending = $row.phase -cne 'closed' -or $row.outcome -isnot [string] -or $row.outcome -cne 'Delivered' -or $unresolved.ContainsKey($row.message_id)
        if ($pending) { $unresolved[$row.message_id] = $true }
        if ($null -ne $row.dispatch_id) {
            if ($row.dispatch_id -isnot [string]) { throw 'Invalid WESSTUDIO journal alias' }
            Assert-LtId $row.dispatch_id
            $blocked[$row.dispatch_id] = $true
            if ($pending) { $unresolved[$row.dispatch_id] = $true }
        }
    }
    foreach ($key in $proof.Keys) {
        if (!$seen.ContainsKey($key)) { $unresolved[$proof[$key]] = $true }
    }
    [pscustomobject]@{
        BlockingMessageIds=@($blocked.Keys | Sort-Object)
        UnresolvedMessageIds=@($unresolved.Keys | Sort-Object)
    }
}

function Open-PrStudioFile([string]$Path,$Locks) {
    # Deny delete/write through the acceptance window. Read existing files only.
    $current = $Path
    while ($current -and !$Locks.Checked.ContainsKey($current)) {
        if ([IO.File]::GetAttributes($current) -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked WESSTUDIO evidence' }
        if ($current -ieq 'C:\Users\wesbr' -or $current.StartsWith('C:\Users\wesbr\',[StringComparison]::OrdinalIgnoreCase)) {
            $acl = Get-Acl -LiteralPath $current -ErrorAction Stop
            $trusted = @($Locks.Sid,'S-1-5-18','S-1-5-32-544')
            if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $trusted) { throw 'Unexpected WESSTUDIO file owner' }
            foreach ($rule in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
                if ($rule.AccessControlType -eq 'Allow' -and $rule.IdentityReference.Value -notin $trusted -and
                    ($rule.FileSystemRights -band 0x500d0156)) { throw 'Untrusted writable WESSTUDIO evidence' }
            }
        }
        $Locks.Checked[$current] = $true
        $current = [IO.Path]::GetDirectoryName($current)
    }
    $Locks.Handles.Add([IO.File]::Open($Path,'Open','Read','Read'))
}

function Get-PrStudioEvidence {
    [CmdletBinding(DefaultParameterSetName='Owner')]
    param(
        [Parameter(ParameterSetName='Owner')][switch]$RetainLock,
        [Parameter(ParameterSetName='Review',Mandatory)][switch]$DispatcherReview
    )
    $ErrorActionPreference = 'Stop'
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $sid = $identity.User.Value
    $homePath = 'C:\Users\wesbr'
    $wiki = 'C:\Codex\Wiki Files'
    if ([Environment]::MachineName -cne 'WESSTUDIO' -or $env:COMPUTERNAME -cne 'WESSTUDIO' -or
        $identity.Name -ine 'WESSTUDIO\wesbr' -or
        [Security.Principal.WindowsPrincipal]::new($identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
        [Environment]::GetFolderPath('LocalApplicationData') -ine "$homePath\AppData\Local" -or
        [Environment]::GetFolderPath('UserProfile') -ine $homePath -or ($env:CODEX_HOME -and $env:CODEX_HOME -ine "$homePath\.codex") -or
        $PSScriptRoot -ine "$wiki\tools\pr-messaging" -or
        $PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or ![Environment]::Is64BitProcess) {
        throw 'Expected normal WESSTUDIO owner and deployed Windows PowerShell 5.1 checkout'
    }
    if ($DispatcherReview) {
        if ($env:CODEX_THREAD_ID -cne '01a06337-1b59-7dc2-9586-6660eb7b5da7') { throw 'Wrong WESSTUDIO dispatcher' }
    } elseif ($env:CODEX_THREAD_ID -cnotin '019e8e54-f8c3-7233-88dd-e1dffd79c9a6','019fdc5e-a1da-7e10-b388-a3be3830ac89') {
        throw 'Wrong WESSTUDIO owner thread'
    }

    $root = "$homePath\AppData\Local\BuyYourHome\PRMessaging"
    $base = "$root\low-token"
    $state = "$base\production"
    $locks = [pscustomobject]@{ Handles=[Collections.Generic.List[IO.FileStream]]::new(); Checked=@{}; Sid=$sid }
    $locks | Add-Member ScriptMethod Dispose {
        for ($i=$this.Handles.Count-1; $i -ge 0; $i--) { $this.Handles[$i].Dispose() }
    }
    try {
        # 0.4.7-13 use worker.lock for ticks and enrollment. Respect any
        # existing maintenance locks before taking the shared worker guard.
        foreach ($item in Get-ChildItem -LiteralPath "$base\releases" -Filter '*.upgrade.lock' -Force | Sort-Object Name) {
            Open-PrStudioFile $item.FullName $locks
        }
        Open-PrStudioFile "$state\worker.lock" $locks
        $taskName = 'BYH PR Messaging Worker - WESSTUDIO'
        $task = Get-ScheduledTask -TaskName $taskName -TaskPath '\'
        $release = Resolve-PrStudioRelease $task $base $sid
        $pkg = "$base\releases\$release\low-token"
        $configPath = "$pkg\config.json"
        $clientPath = "$root\client.json"
        $journalPath = "$state\journal.json"
        foreach ($file in $configPath,$clientPath,$journalPath) { Open-PrStudioFile $file $locks }
        $config = Read-LtJson $configPath
        $client = Read-LtJson $clientPath
        $journal = Read-LtJson $journalPath
        $jeanPinned = Assert-PrStudioBindings $config $client $journal $root $sid $release
        foreach ($file in 'Common.ps1','Process.ps1','Canary.Guards.ps1','Invoke-LowTokenWorker.ps1',
                'Invoke-CodexQueueAdapter.ps1','Invoke-ManagerCommand.ps1','Invoke-LowTokenWorkerHidden.vbs') {
            Open-PrStudioFile "$pkg\$file" $locks
        }
        Open-PrStudioFile "$base\releases\$release\Message-Integrity.ps1" $locks
        if ((Get-LtPackageHash $pkg) -ine $config.package_sha256 -or
            (Get-FileHash -LiteralPath "$pkg\Invoke-CodexQueueAdapter.ps1").Hash -ine $config.adapter_sha256) {
            throw 'Changed WESSTUDIO worker package'
        }

        $match = $true
        $procedure = $true
        $skills = foreach ($slug in 'jean-wright','create-pr') {
            $source = "$wiki\skills\$slug\SKILL.md"
            $installed = "$homePath\.codex\skills\$slug\SKILL.md"
            Open-PrStudioFile $source $locks
            if (!(Test-Path -LiteralPath $installed -PathType Leaf)) { $match = $false; continue }
            Open-PrStudioFile $installed $locks
            $hash = (Get-FileHash -LiteralPath $source).Hash
            if ((Get-FileHash -LiteralPath $installed).Hash -cne $hash) { $match = $false }
            if (![IO.File]::ReadAllText($source).Contains('-StudioPickup')) { $procedure = $false }
            $hash
        }
        if (!$DispatcherReview -and (!$match -or !$procedure)) { throw 'Both WESSTUDIO pickup skills must be installed and current' }

        $holds = @()
        $holdPath = "$pkg\holds.json"
        # No external hold register in the original WESSTUDIO release. A
        # newly configured register must never silently become an empty set.
        if ($config.PSObject.Properties['hold_register_sha256'] -or (Test-Path -LiteralPath $holdPath)) {
            Open-PrStudioFile $holdPath $locks
            if ((Get-FileHash -LiteralPath $holdPath).Hash -ine $config.hold_register_sha256) { throw 'Unverified WESSTUDIO holds' }
            $holds = (Read-LtJson $holdPath).holds
        }
        if ((Test-Path -LiteralPath "$state\holds.json") -or [IO.Directory]::GetFiles($state,'cli-*.json').Length) {
            throw 'Unrecognized WESSTUDIO hold or CLI evidence'
        }
        $lastPath = "$state\last-cli-result.json"
        Open-PrStudioFile $lastPath $locks
        $last = Read-LtJson $lastPath
        if (!$last) { throw 'Missing WESSTUDIO CLI evidence' }
        $markers = @(foreach ($file in Get-ChildItem -LiteralPath "$state\submissions" -Force) {
            Open-PrStudioFile $file.FullName $locks
            $marker = Read-LtJson $file.FullName
            if ($file.Name -cne "$($marker.message_id)--$($marker.attempt_id).json") { throw 'WESSTUDIO marker mismatch' }
            $marker
        })
        if (!$markers.Count) { throw 'Missing WESSTUDIO submission history' }
        $e = Get-PrStudioExclusions $journal.entries $holds $markers $last
        $after = Get-ScheduledTask -TaskName $taskName -TaskPath '\'
        if ((Resolve-PrStudioRelease $after $base $sid) -cne $release -or $after.Settings.Enabled -ne $task.Settings.Enabled) {
            throw 'WESSTUDIO task changed'
        }
        # Hash the actual eligibility inputs. Closed NotClaimed-only plans and
        # tick health updates cannot invalidate a review of an independent item.
        $managerHash = (Get-FileHash -LiteralPath "$PSScriptRoot\Manage-ProjectRoomMessage.ps1").Hash
        $digest = Get-LtVersion ([ordered]@{
            config=(Get-FileHash -LiteralPath $configPath).Hash
            client=(Get-FileHash -LiteralPath $clientPath).Hash
            manager=$managerHash; skills=$skills; holds=$holds; exclusions=$e
        })
        $result = [pscustomobject]@{
            Digest=$digest.ToUpperInvariant(); BlockingMessageIds=$e.BlockingMessageIds
            UnresolvedMessageIds=$e.UnresolvedMessageIds; Holds=$holds; Lock=$null
            Release=$release; TaskEnabled=[bool]$task.Settings.Enabled; JeanWorkerPin=$jeanPinned
            ManagerPinMatch=($managerHash -ieq $config.manager_sha256)
            InstalledMatch=$match; ProcedureReady=($match -and $procedure)
            MarkerCount=$markers.Count; JournalCount=$journal.entries.Count
        }
        if ($RetainLock) { $result.Lock=$locks; $locks=$null }
        return $result
    } finally { if ($locks) { $locks.Dispose() } }
}
