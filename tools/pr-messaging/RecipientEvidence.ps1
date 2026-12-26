# Recipient-only local evidence for the disabled OFFICEASSIST 0.4.16 deployment.
# Never load installed code, run the CLI, open a room or write transport state.
# Post-retirement pins supersede the historical upgrade package. The installed
# executable is irrelevant to a recipient reading its own inbox.

function Get-PrEvidenceHash([byte[]]$Bytes) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-', '') }
    finally { $sha.Dispose() }
}

function Assert-PrEvidencePath([string]$Path, [hashtable]$Checked) {
    $profileRoot = 'C:\Users\OfficeAssistLogin'
    if (!$Path.StartsWith("$profileRoot\",[StringComparison]::Ordinal) -or
        [IO.Path]::GetFullPath($Path) -cne $Path -or $Path.Substring(2).Contains(':')) { throw 'Nonlocal recipient evidence' }
    $trusted = @('S-1-5-21-2400897705-814644915-876046736-1010','S-1-5-18','S-1-5-32-544')
    $current = 'C:\'
    foreach ($part in $Path.Substring(3).Split('\')) {
        $current = [IO.Path]::Combine($current,$part)
        if ($Checked.ContainsKey($current)) { continue }
        if ([IO.File]::GetAttributes($current) -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked recipient evidence' }
        if ($current.Length -ge $profileRoot.Length) {
            $acl = Get-Acl -LiteralPath $current -ErrorAction Stop
            if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $trusted) { throw 'Unexpected local owner' }
            foreach ($rule in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
                if ($rule.AccessControlType -eq 'Allow' -and $rule.IdentityReference.Value -notin $trusted -and
                    ($rule.FileSystemRights -band 0x500d0156)) { throw 'Untrusted writable local evidence' }
            }
        }
        $Checked.Add($current,$true)
    }
}

function Read-PrEvidenceBytes([string]$Path, [hashtable]$Checked, [string]$Pin) {
    Assert-PrEvidencePath $Path $Checked
    $bytes = [IO.File]::ReadAllBytes($Path)
    if ($Pin -and (Get-PrEvidenceHash $bytes) -cne $Pin) { throw "Local evidence changed: $([IO.Path]::GetFileName($Path))" }
    return ,$bytes
}

function ConvertFrom-PrEvidenceJson([byte[]]$Bytes) {
    [Text.UTF8Encoding]::new($false,$true).GetString($Bytes).TrimStart([char]0xfeff) | ConvertFrom-Json -ErrorAction Stop
}

function Open-PrEvidenceLock([string]$Base, [hashtable]$Checked) {
    # Same order and paths as Phase7K-Transaction.ps1. Both existing writers
    # require FileShare.None. Other read-only recipients can share this view.
    $locks = [pscustomobject]@{ Upgrade=$null; Worker=$null; Client=$null }
    $locks | Add-Member ScriptMethod Dispose {
        try { if ($this.Client) { $this.Client.Dispose() } }
        finally {
            try { if ($this.Worker) { $this.Worker.Dispose() } }
            finally { if ($this.Upgrade) { $this.Upgrade.Dispose() } }
        }
    }
    try {
        $upgrade = "$Base\releases\0.4.15.upgrade.lock"
        $worker = "$Base\production\worker.lock"
        Assert-PrEvidencePath $upgrade $Checked
        Assert-PrEvidencePath $worker $Checked
        $locks.Upgrade = [IO.File]::Open($upgrade,'Open','Read','Read')
        $locks.Worker = [IO.File]::Open($worker,'Open','Read','Read')
        return $locks
    } catch { $locks.Dispose(); throw }
}

function Assert-PrEvidenceTask {
    $name = 'BYH PR Messaging Worker - OFFICEASSIST'
    $service = New-Object -ComObject Schedule.Service
    $service.Connect()
    $task = $service.GetFolder('\').GetTask($name)
    $xml = Export-ScheduledTask -TaskPath '\' -TaskName $name -ErrorAction Stop
    if ($task.Path -cne ('\'+$name) -or $task.Enabled -ne $false -or $task.GetInstances(0).Count -ne 0 -or
        (Get-PrEvidenceHash ([Text.Encoding]::UTF8.GetBytes($xml))) -cne '4F58F95AF6B3A81E6DCE5D77E985322906D88D418FB4EBA2B739C0AADC8F792F' -or
        (Get-PrEvidenceHash ([Text.Encoding]::UTF8.GetBytes($task.GetSecurityDescriptor(7)))) -cne '21FA3AD0F434B30301866403F81EDE252FC307DB560D0A2710A2C663A40D7B35') {
        throw 'Expected disabled OFFICEASSIST dispatcher 0.4.16 with no running instances'
    }
}

function Assert-PrEvidenceRelease([string]$Release, [hashtable]$Checked) {
    Assert-PrEvidencePath $Release $Checked
    $files = @{}
    # The payload digest covers files. Match the 0.4.16 inspector's directory
    # boundary separately, including empty directories.
    $folders = @('low-token','manager-bundle','manager-bundle/low-token','manager-bundle/low-token/installer',
        'manifests','manifests/39f94a58c21a8e3a852e17251e09649e2e89530d712e3c9650162efee4d4f57f')
    $metadata = @{
        'prepared.json' = 'DA612D56F2152D19F521485B92BACE9E991534AA944BDC18F2944862F00F1A98'
        'upgrade-verified.json' = '21F40066BE7AEE7472272FE6B511D1A5111A0F31C85EB0A8B5AEE9D61168E300'
        'low-token/config.json' = '14947C3D0F1B6B279C13EEAF82581D566E26024BEAB8DAD4C91A9D7EF26A336D'
        'low-token/holds.json' = 'A597491A5F871B70418B7CC04925310894D0B6587025DF3A4355E2786A5BB5E6'
    }
    $pending = [Collections.Generic.Stack[string]]::new()
    $pending.Push($Release)
    $json = @{}
    while ($pending.Count) {
        foreach ($item in Get-ChildItem -LiteralPath ($pending.Pop()) -Force -ErrorAction Stop) {
            Assert-PrEvidencePath $item.FullName $Checked
            $key = $item.FullName.Substring($Release.Length+1).Replace('\','/')
            if ($item.PSIsContainer) {
                if ($key -cnotin $folders) { throw 'Unexpected release directory' }
                $pending.Push($item.FullName)
                continue
            }
            $bytes = Read-PrEvidenceBytes $item.FullName $Checked $metadata[$key]
            if ($key -cin $metadata.Keys) { $json.Add($key,(ConvertFrom-PrEvidenceJson $bytes)) }
            else { $files.Add($key,(Get-PrEvidenceHash $bytes).ToLowerInvariant()) }
        }
    }
    [string[]]$names = @($files.Keys)
    [Array]::Sort($names,[StringComparer]::Ordinal)
    $list = foreach ($name in $names) { $files[$name]+'  '+$name+[char]10 }
    if ($json.Count -ne 4 -or $files.Count -ne 18 -or
        (Get-PrEvidenceHash ([Text.Encoding]::UTF8.GetBytes(($list -join '')))) -cne '92AD9CA16E46D42B40CE9F754DBF8E75D6FAB6CA025869873E84927DB3841AD3') {
        throw 'Incomplete or changed recipient evidence release'
    }
    return $json
}

function Get-PrOptionalEvidenceId($Entry,[string]$Name) {
    # Older marker and CLI files omit dispatch_id. StrictMode still applies.
    if ($Entry -is [Collections.IDictionary]) { $value = $Entry[$Name] }
    elseif ($null -ne $Entry -and $Entry.PSObject.Properties[$Name]) { $value = $Entry.$Name }
    else { return }
    if ($null -eq $value) { return }
    if ($value -isnot [string] -or !$value.Trim()) { throw "Invalid submission evidence $Name" }
    $value
}

function Get-PrEvidenceBlocks($Journal,$Holds,$Markers,$Last) {
    # The pinned journal includes thousands of rejected claim plans. Do not
    # treat NotClaimed alone as a submission. Any positive evidence wins.
    $blocked = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    if ($Holds -isnot [array] -or $Holds.Count -ne 0) { throw 'Unreconciled local reservations' }
    $submitted = @{}
    foreach ($entry in @($Markers) + @($Last)) {
        if ([string]::IsNullOrWhiteSpace($entry.message_id)) { throw 'Unidentified submission evidence' }
        [void]$blocked.Add($entry.message_id)
        $dispatch = Get-PrOptionalEvidenceId $entry 'dispatch_id'
        if ($dispatch) { [void]$blocked.Add($dispatch) }
        $attempt = Get-PrOptionalEvidenceId $entry 'attempt_id'
        if ($attempt) {
            if ($submitted.ContainsKey($attempt) -and $submitted[$attempt] -ine $entry.message_id) {
                throw 'Conflicting submission evidence'
            }
            $submitted[$attempt] = $entry.message_id
        }
    }
    foreach ($row in $Journal.entries) {
        if ($row.phase -cne 'closed') { throw 'Unreconciled local reservations' }
        # Recover a legacy marker's dispatch ID from its own attempt only.
        if ($row.outcome -cne 'NotClaimed' -or
            $null -ne $row.submission_started_at_utc -or $null -ne $row.submission_completed_at_utc -or
            $null -ne $row.submission_evidence -or
            ($submitted.Count -and $blocked.Contains($row.message_id) -and
             (Get-PrOptionalEvidenceId $row 'attempt_id') -and $submitted[$row.attempt_id] -ieq $row.message_id)) {
            [void]$blocked.Add($row.message_id)
            $dispatch = Get-PrOptionalEvidenceId $row 'dispatch_id'
            if ($dispatch) { [void]$blocked.Add($dispatch) }
        }
    }
    $blocked
}

function Assert-PrEvidenceClient($Config,$Client,[string]$Root) {
    if ($Config.state_directory -ine "$Root\low-token\production" -or $Config.client_path -ine "$Root\client.json" -or
        $Config.queue_path -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$' -or $Config.destinations.Count -ne 3 -or
        $Client.queue_path -isnot [string] -or $Client.queue_path -cne $Config.queue_path -or
        $Client.machine -isnot [string] -or $Client.machine -cne 'OFFICEASSIST' -or
        ($Client.schema_version -isnot [int] -and $Client.schema_version -isnot [long]) -or
        $Client.schema_version -ne 1 -or $Client.registrations -isnot [array]) {
        throw 'Unexpected recipient registration'
    }
    foreach ($registration in $Client.registrations) {
        if ($registration.project_room -isnot [string] -or $registration.task_id -isnot [string]) {
            throw 'Malformed recipient registration'
        }
    }
    foreach ($pin in $Config.destinations) {
        $matchesPin = @($Client.registrations | Where-Object {
            $_.project_room -eq $pin.project_room -or $_.task_id -eq $pin.task_id
        })
        if ($matchesPin.Count -ne 1 -or $matchesPin[0].project_room -cne $pin.project_room -or
            $matchesPin[0].task_id -cne $pin.task_id) { throw 'Missing or conflicting recipient registration' }
    }
}

function Assert-PrInstalledPickup([string]$SourceRoot,[string]$InstalledRoot,[hashtable]$Checked,[switch]$DocScanPickup) {
    # The automatic Git pull and a two-file rollout are separate events.
    # Neither a checkout alone nor a half-updated pair enables intake.
    $rooms = @('email-monitor','invoice-entry')
    if ($DocScanPickup) { $rooms += 'doc-scan' }
    $pins = foreach ($room in $rooms) {
        $file = "$room\SKILL.md"
        $source = [IO.Path]::Combine($SourceRoot,$file)
        if ([IO.File]::GetAttributes($source) -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked pickup skill' }
        $bytes = [IO.File]::ReadAllBytes($source)
        $instructions = [Text.UTF8Encoding]::new($false,$true).GetString($bytes)
        if (($room -cne 'doc-scan' -and !$instructions.Contains('release\recipient-operations.md')) -or
            ($DocScanPickup -and !$instructions.Contains('release\doc-scan-pickup.md'))) {
            throw 'Missing owner pickup instructions'
        }
        $pin = Get-PrEvidenceHash $bytes
        $null = Read-PrEvidenceBytes ([IO.Path]::Combine($InstalledRoot,$file)) $Checked $pin
        $pin
    }
    $pins -join '/'
}

function Get-PrRecipientEvidence {
    [CmdletBinding(DefaultParameterSetName='Owner')]
    param(
        [Parameter(ParameterSetName='Owner')][switch]$RetainLock,
        [Parameter(ParameterSetName='Owner')][switch]$DocScanPickup,
        [Parameter(ParameterSetName='Review',Mandatory)][switch]$DispatcherReview
    )
    $ErrorActionPreference = 'Stop'
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    if ([Environment]::MachineName -cne 'OFFICEASSIST' -or $env:COMPUTERNAME -cne 'OFFICEASSIST' -or
        $identity.User.Value -cne 'S-1-5-21-2400897705-814644915-876046736-1010' -or
        $identity.Name -ine 'OfficeAssist\OfficeAssistLogin' -or
        [Security.Principal.WindowsPrincipal]::new($identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
        [Environment]::GetFolderPath('LocalApplicationData') -ine 'C:\Users\OfficeAssistLogin\AppData\Local' -or
        [IO.DriveInfo]::new('C:\').DriveType -ne 'Fixed') { throw 'Wrong recipient evidence context' }
    if ($DispatcherReview) {
        if ($env:CODEX_THREAD_ID -cne '01a09d84-a309-7591-a790-e770fcb53dee') { throw 'Wrong dispatcher thread' }
    } elseif ($env:CODEX_THREAD_ID -cnotin '01a03956-fe55-7f62-9c0a-17c18f763320','01a03956-fa4f-77c1-9ab7-f709e5f1174e' -and
        !($DocScanPickup -and $env:CODEX_THREAD_ID -ceq '01a07d59-9052-7623-a03c-f2b80b9116e0')) {
        throw 'Wrong recipient thread'
    }

    $root = 'C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging'
    $base = "$root\low-token"
    $state = "$base\production"
    $release = "$base\releases\0.4.16"
    $checked = @{}
    $procedures = ''
    if (!$DispatcherReview) {
        if ($PSScriptRoot -ine 'C:\Codex\Wiki Files\tools\pr-messaging' -or
            $PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or ![Environment]::Is64BitProcess) {
            throw 'Use the deployed checkout and 64-bit Windows PowerShell 5.1.'
        }
        $procedures = Assert-PrInstalledPickup 'C:\Codex\Wiki Files\skills' 'C:\Users\OfficeAssistLogin\.codex\skills' $checked -DocScanPickup:$DocScanPickup
    }
    $locks = Open-PrEvidenceLock $base $checked
    try {
        Assert-PrEvidenceTask
        $media = Assert-PrEvidenceRelease $release $checked
        $config = $media['low-token/config.json']
        $holds = $media['low-token/holds.json'].holds
        # Registration has a separate writer that does not take worker.lock.
        Assert-PrEvidencePath "$root\client.json" $checked
        $locks.Client = [IO.File]::Open("$root\client.json",'Open','Read','Read')
        $clientBytes = Read-PrEvidenceBytes "$root\client.json" $checked
        $client = ConvertFrom-PrEvidenceJson $clientBytes
        Assert-PrEvidenceClient $config $client $root

        $journalPin = '031EDC7748700574752B79EE3FE72D9E4E1F54AFBD80B93D20B3011D4657B254'
        $journal = ConvertFrom-PrEvidenceJson (Read-PrEvidenceBytes "$state\journal.json" $checked $journalPin)
        $last = ConvertFrom-PrEvidenceJson (Read-PrEvidenceBytes "$state\last-cli-result.json" $checked 'A493944376205884CD3BCC7B254C123ACCF31A4896DFCCF35CEBFDCD98600D2E')
        if ($journal.entries.Count -ne 10354 -or $journal.schema_version -ne 2 -or $journal.sid -cne $identity.User.Value -or
            $journal.machine -cne 'OFFICEASSIST' -or $journal.owner -cne $config.owner -or $journal.generation -cne $config.generation -or
            [IO.Directory]::GetFileSystemEntries($state,'cli-*.json').Length) { throw 'Unexpected production journal or CLI evidence' }
        $original = Read-PrEvidenceBytes "$release.rollback\original.xml" $checked '5574F61F55B0B45B14C2A90E34D0C76951F103D1E35B4645E34414CAB4E6E157'
        Assert-PrEvidencePath "$state\submissions" $checked
        $markers = [Collections.Generic.List[object]]::new()
        $rows = foreach ($file in Get-ChildItem -LiteralPath "$state\submissions" -Force | Sort-Object Name) {
            $bytes = Read-PrEvidenceBytes $file.FullName $checked
            $markers.Add((ConvertFrom-PrEvidenceJson $bytes))
            $file.Name+':'+(Get-PrEvidenceHash $bytes)
        }
        $lf = [char]10
        $snapshot = [Text.Encoding]::UTF8.GetString($original) + $lf + ($rows -join $lf)
        $markerPin = Get-PrEvidenceHash ([Text.Encoding]::UTF8.GetBytes($snapshot))
        if ($markers.Count -ne 36 -or $markerPin -cne 'C7B8AE9DC4F809502C3FD9B6CCB2B935AEA3430E7C508706192AFAE997837BA3') {
            throw 'Changed production markers'
        }
        $blocks = @(Get-PrEvidenceBlocks $journal $holds ($markers.ToArray()) $last)
        $digest = Get-PrEvidenceHash ([Text.Encoding]::UTF8.GetBytes("0.4.16/$journalPin/$markerPin/$(Get-PrEvidenceHash $clientBytes)/$procedures"))
        $result = [pscustomobject]@{
            BlockingMessageIds=$blocks; Digest=$digest; Holds=$holds; Lock=$null
        }
        # A caller writing one acceptance must dispose this lock in finally.
        if ($RetainLock) { $result.Lock=$locks; $locks=$null }
        return $result
    } finally { if ($locks) { $locks.Dispose() } }
}
