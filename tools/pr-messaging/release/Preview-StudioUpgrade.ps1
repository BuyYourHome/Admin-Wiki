# Read-only WESSTUDIO upgrade preview. No installer, activation or transport path.
# Dot-sourcing defines the functions for offline tests. The entry has no overrides.
[CmdletBinding()]
param()

function Get-StudioPreviewHash([string]$Text) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text))).Replace('-','') }
    finally { $sha.Dispose() }
}

function Get-StudioPreviewSources([string]$Root) {
    # Match reviewed c9067a77 text across Git checkouts. Actual package and
    # executable bindings below always hash unmodified local bytes.
    $files = @(
        'Message-Integrity.ps1'
        'Manage-ProjectRoomMessage.ps1'
        'StudioEvidence.ps1'
        'low-token/Common.ps1'
        'low-token/Canary.Guards.ps1'
        'low-token/Process.ps1'
        'low-token/Invoke-LowTokenWorker.ps1'
        'low-token/Invoke-CodexQueueAdapter.ps1'
        'low-token/Invoke-ManagerCommand.ps1'
        'low-token/Invoke-LowTokenWorkerHidden.vbs'
        'low-token/Manager.Extensions.ps1'
        'low-token/installer/CliReview.ps1'
        'low-token/Install-LowTokenWorker.ps1'
        '../../skills/jean-wright/SKILL.md'
        '../../skills/create-pr/SKILL.md'
        '../../config/pr-messaging-manifests/jean-wright.json'
        '../../config/pr-messaging-manifests/create-pr.json'
        '../../config/pr-messaging-manifests/smart-house.json'
        '../../config/pr-messaging-manifests/codex-environment.json'
        '../../config/pr-messaging-manifests/bathroom-fixtures.json'
    )
    $utf8 = [Text.UTF8Encoding]::new($false,$true)
    $raw = [ordered]@{}
    $inventory = foreach ($file in $files) {
        $path = [IO.Path]::GetFullPath("$Root\$file")
        $walk = $path
        while ($walk) {
            if ([IO.File]::GetAttributes($walk) -band [IO.FileAttributes]::ReparsePoint) { throw "Linked source $file" }
            $walk = [IO.Path]::GetDirectoryName($walk)
        }
        $text = $utf8.GetString([IO.File]::ReadAllBytes($path))
        $raw[$file] = Get-StudioPreviewHash $text
        $file + '=' + (Get-StudioPreviewHash ($text.Replace("`r`n","`n")))
    }
    if ((Get-StudioPreviewHash ($inventory -join "`n")) -cne '0705892241B269642A81C1B831BE550EDE28742A3B40DD7910C787966B847090') {
        throw 'Reviewed WESSTUDIO source set changed'
    }
    $manager = $raw['Manage-ProjectRoomMessage.ps1']
    if ($manager -cne 'B4854739409F31A571538F29E579F0711FFDA4643D458BE4EBD9D23A2A311A3E') { throw 'Manager byte mismatch' }
    # Exactly the installer's seven files in Get-LtPackageHash order, followed by Message-Integrity.
    $parts = foreach ($name in @('Common.ps1','Process.ps1','Canary.Guards.ps1','Invoke-LowTokenWorker.ps1',
            'Invoke-CodexQueueAdapter.ps1','Invoke-ManagerCommand.ps1','Invoke-LowTokenWorkerHidden.vbs') | Sort-Object) {
        $name + ':' + $raw["low-token/$name"]
    }
    $parts += 'Message-Integrity.ps1:' + $raw['Message-Integrity.ps1']
    [pscustomobject]@{
        inventory = Get-StudioPreviewHash (($raw.GetEnumerator() | ForEach-Object { $_.Key+'='+$_.Value }) -join "`n")
        package = (Get-StudioPreviewHash ($parts -join "`n")).ToLowerInvariant()
        adapter = $raw['low-token/Invoke-CodexQueueAdapter.ps1']
        manager = $manager
        jean = $raw['../../skills/jean-wright/SKILL.md']
        create = $raw['../../skills/create-pr/SKILL.md']
    }
}

function Get-StudioPreviewArguments([string]$Release) {
    $dir = "C:\Users\wesbr\AppData\Local\BuyYourHome\PRMessaging\low-token\releases\$Release\low-token"
    '//B //NoLogo "{0}\Invoke-LowTokenWorkerHidden.vbs" "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" "{0}\Invoke-LowTokenWorker.ps1" "{0}\config.json" "Live"' -f $dir
}

function Assert-StudioPreviewTask([string]$Text,[string]$Release,[string]$Limit,[string]$Sid) {
    $settings = [Xml.XmlReaderSettings]::new()
    $settings.XmlResolver = $null
    $settings.DtdProcessing = [Xml.DtdProcessing]::Prohibit
    $settings.MaxCharactersInDocument = 65536
    $reader = [Xml.XmlReader]::Create([IO.StringReader]::new($Text),$settings)
    $doc = [Xml.XmlDocument]::new()
    $doc.XmlResolver = $null
    try { $doc.Load($reader) } finally { $reader.Dispose() }
    $task = $doc.DocumentElement
    $ns = 'http://schemas.microsoft.com/windows/2004/02/mit/task'
    if ($task.LocalName -cne 'Task' -or $task.NamespaceURI -cne $ns -or
        $doc.SelectNodes("//*[namespace-uri()!='$ns']").Count) { throw 'Unexpected task schema' }
    foreach ($name in 'Actions','Exec','Arguments','Command','Triggers','TimeTrigger','Repetition','Interval',
            'Settings','MultipleInstancesPolicy','ExecutionTimeLimit','Principals','Principal','UserId','LogonType') {
        if ($doc.GetElementsByTagName($name,$ns).Count -ne 1) { throw "Expected one task $name" }
    }
    $p = $task.Principals.Principal
    $a = $task.Actions.Exec
    $t = $task.Triggers.TimeTrigger
    if ($task.Actions.SelectNodes('*').Count -ne 1 -or $task.Triggers.SelectNodes('*').Count -ne 1 -or
        $task.Settings.SelectNodes("*[local-name()='Enabled']").Count -ne 1 -or $task.Settings.Enabled -cne 'false' -or
        $task.Settings.MultipleInstancesPolicy -cne 'IgnoreNew' -or $task.Settings.ExecutionTimeLimit -cne $Limit -or
        $t.Repetition.Interval -cne 'PT1M' -or ($t.Enabled -and $t.Enabled -cne 'true') -or
        $p.UserId -inotin @($Sid,'WESSTUDIO\wesbr') -or $p.LogonType -cne 'InteractiveToken' -or
        ($p.RunLevel -and $p.RunLevel -cne 'LeastPrivilege') -or ($task.Actions.Context -and $task.Actions.Context -cne $p.id) -or
        $a.Command -ine 'C:\Windows\System32\wscript.exe' -or $a.Arguments -ine (Get-StudioPreviewArguments $Release)) {
        throw 'Unexpected disabled WESSTUDIO task, principal, trigger, clock or action'
    }
    [string]$a.Arguments
}

function New-StudioPreviewTask([string]$Original,[string]$Sid) {
    $old = Assert-StudioPreviewTask $Original '0.4.8' 'PT55S' $Sid
    $from = '<Arguments>' + $old + '</Arguments>'
    $to = $from.Replace('\0.4.8\','\0.4.13\')
    $short = '<ExecutionTimeLimit>PT55S</ExecutionTimeLimit>'
    $long = '<ExecutionTimeLimit>PT6M30S</ExecutionTimeLimit>'
    foreach ($token in $from,$short) {
        if ($Original.IndexOf($token,[StringComparison]::Ordinal) -lt 0 -or
            $Original.IndexOf($token,[StringComparison]::Ordinal) -ne $Original.LastIndexOf($token,[StringComparison]::Ordinal)) {
            throw 'Ambiguous task rewrite'
        }
    }
    $next = $Original.Replace($from,$to).Replace($short,$long)
    $null = Assert-StudioPreviewTask $next '0.4.13' 'PT6M30S' $Sid
    if (!$Original.Equals($next.Replace($to,$from).Replace($long,$short),[StringComparison]::Ordinal)) { throw 'Task rollback differs' }
    $next
}

function New-StudioPreviewConfig($Original,$Client,$Journal,[string]$Sid,$Source,[string]$CliPath,[string]$CliHash) {
    $root = 'C:\Users\wesbr\AppData\Local\BuyYourHome\PRMessaging'
    if (Assert-PrStudioBindings $Original $Client $Journal $root $Sid '0.4.8') { throw 'Jean pin already present' }
    if ($Original.manager_sha256 -ine 'EB131C0E98AC6D169F9A5A38E4F55D4EA4CD4DE41519CEC625D7721083BEB4D1' -or
        $Original.cli_sha256 -ine 'E98C516F1C8935789AABE9122EE7E05EC4C3EFD1BA6ACF179242E031C495B99E' -or
        $Original.cli_path -inotmatch '^C:\\Users\\wesbr\\AppData\\Local\\OpenAI\\Codex\\bin\\[a-f0-9]{8,64}\\codex\.exe$' -or
        $Original.powershell_path -ine 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -or
        $Original.queued_receipt_warning_seconds -lt 1 -or $Original.queued_receipt_warning_seconds -gt 86400) {
        throw 'Prior executable pins or timing drift'
    }
    if ($CliPath -cne 'C:\Program Files\WindowsApps\OpenAI.Codex_26.1218.6710.0_x64__2p2nqsd0c76g0\app\resources\codex.exe' -or
        $CliHash -cne '354298E06C4272B6E5413BFD0554BC8F35E7862BC0DABE432909948964751BEB' -or
        $Source.manager -cne 'B4854739409F31A571538F29E579F0711FFDA4643D458BE4EBD9D23A2A311A3E' -or
        $Source.adapter -cnotmatch '^[A-F0-9]{64}$' -or $Source.package -cnotmatch '^[a-f0-9]{64}$') {
        throw 'Candidate executable pins drift'
    }
    $pins = @{
        'Bathroom Fixtures'='01a0432b-d780-7b01-aed3-e0af40daa663'
        'Codex Environment'='019f84d0-78d4-7013-8c07-42c01f961be1'
        'Create PR'='019fdc5e-a1da-7e10-b388-a3be3830ac89'
        'Smart House'='01a14585-ffe6-7850-8db1-efcdd58e7071'
    }
    if ($Original.destinations.Count -ne $pins.Count) { throw 'Wrong destination count' }
    foreach ($room in $pins.Keys) {
        foreach ($list in $Original.destinations,$Client.registrations) {
            $found = @($list | Where-Object { $_.project_room -eq $room -or $_.task_id -eq $pins[$room] })
            if ($found.Count -ne 1 -or $found[0].project_room -cne $room -or $found[0].task_id -cne $pins[$room]) {
                throw "Wrong WESSTUDIO binding for $room"
            }
        }
    }
    if (@($Original.destinations | Where-Object machine -CNE 'WESSTUDIO').Count -or
        @($Journal.entries | Where-Object destination_task_id -EQ '019e8e54-f8c3-7233-88dd-e1dffd79c9a6').Count) {
        throw 'Machine or Jean history changed'
    }
    # Shallow copy is intentional. Only replace scalar properties. No nested object is edited.
    $config = $Original.PSObject.Copy()
    $config.release = '0.4.13'
    $config.max_tick_seconds = 180
    $config.manager_sha256 = $Source.manager
    $config.adapter_path = "$root\low-token\releases\0.4.13\low-token\Invoke-CodexQueueAdapter.ps1"
    $config.adapter_sha256 = $Source.adapter
    $config.cli_path = $CliPath
    $config.cli_sha256 = $CliHash
    $config.package_sha256 = $Source.package
    if (Assert-PrStudioBindings $config $Client $Journal $root $Sid '0.4.13') { throw 'Unexpected candidate pin' }
    $config
}

function Get-StudioPreviewCli([string]$Root) {
    . "$Root\low-token\installer\CliReview.ps1"
    $apps = @(Get-AppxPackage -Name OpenAI.Codex -ErrorAction Stop)
    $path = Get-LtRegisteredPackagedCliPath $apps
    if ($apps.Count -ne 1 -or [string]$apps[0].Status -cne 'Ok' -or
        $apps[0].PackageFullName -cne 'OpenAI.Codex_26.1218.6710.0_x64__2p2nqsd0c76g0') { throw 'Store package drift' }
    $app = $apps[0]
    $manifest = (Get-AppxPackageManifest -Package $app.PackageFullName -ErrorAction Stop).Package.Identity
    $file = Get-Item -LiteralPath $path -Force -ErrorAction Stop
    $sig = Get-AuthenticodeSignature -LiteralPath $path -ErrorAction Stop
    if (!$sig.SignerCertificate) { throw 'Unsigned CLI' }
    $hash = (Get-FileHash -LiteralPath $path).Hash
    Assert-LtPackagedCliStaticEvidence ([pscustomobject]@{
        exists=$file.Exists; file_name=$file.Name; path=$path
        is_reparse=[bool]($file.Attributes -band [IO.FileAttributes]::ReparsePoint)
        package_name=[string]$app.Name; package_publisher=[string]$app.Publisher
        package_family_name=[string]$app.PackageFamilyName; package_architecture=[string]$app.Architecture
        package_version=[string]$app.Version; package_full_name=[string]$app.PackageFullName
        install_location=[string]$app.InstallLocation; manifest_name=[string]$manifest.Name
        manifest_publisher=[string]$manifest.Publisher; manifest_architecture=[string]$manifest.ProcessorArchitecture
        manifest_version=[string]$manifest.Version; signature_status=[string]$sig.Status
        signer_subject=[string]$sig.SignerCertificate.Subject; sha256_before=$hash
    })
    [pscustomobject]@{ Path=$path; Hash=$hash; Signer=$sig.SignerCertificate.Thumbprint }
}

function Assert-StudioPreviewEvidence($Evidence) {
    if ($Evidence.Release -cne '0.4.8' -or $Evidence.TaskEnabled -ne $false -or $Evidence.JeanWorkerPin -ne $false -or
        $Evidence.ManagerPinMatch -ne $false -or $Evidence.InstalledMatch -ne $false -or $Evidence.ProcedureReady -ne $false -or
        $Evidence.MarkerCount -ne 9 -or $Evidence.JournalCount -ne 22 -or
        $Evidence.Digest -cne '147809D51785CE0763BE78C819ABCFE473F99FECE50EE399870E64AE79998155') {
        throw 'WESSTUDIO maintenance baseline changed'
    }
}

function Get-StudioPreviewBackup([string]$Folder,$Locks) {
    $folders = [Collections.Generic.Stack[string]]::new()
    $folders.Push($Folder)
    while ($folders.Count) {
        $dir = $folders.Pop()
        if ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked backup directory' }
        foreach ($file in Get-ChildItem -LiteralPath $dir -Force -ErrorAction Stop) {
            if ($file.PSIsContainer) { $folders.Push($file.FullName); continue }
            Open-PrStudioFile $file.FullName $Locks
            [pscustomobject]@{ Path=$file.FullName; Hash=(Get-FileHash -LiteralPath $file.FullName).Hash }
        }
    }
}

function Resolve-StudioPreviewText([string]$Label,[string[]]$Current,[string]$Pin,$Backup) {
    foreach ($text in $Current) {
        if (!$text) { throw "Missing $Label" }
        if ((Get-StudioPreviewHash $text) -ceq $Pin) { return $text }
    }
    # Compare a BOM-aware saved export against both Windows representations.
    # Allow one trailing newline from a file writer. Never rewrite the input XML.
    $copies = @($Backup | Where-Object Hash -CEQ $Pin)
    if (!$copies.Count) { throw "Unverified $Label fingerprint" }
    $saved = [IO.File]::ReadAllText($copies[0].Path)
    foreach ($suffix in '',"`r`n","`n") {
        foreach ($text in $Current) {
            if ($saved.Equals($text+$suffix,[StringComparison]::Ordinal)) { return $text }
        }
    }
    throw "Backup differs from $Label"
}

function Get-StudioPreviewTaskState($Folder,$Backup,[string]$Sid) {
    $name = 'BYH PR Messaging Worker - WESSTUDIO'
    $task = $Folder.GetTask($name)
    if ($task.Enabled -ne $false -or [int]$task.State -ne 1 -or $task.GetInstances(0).Count -ne 0) {
        throw 'Dispatcher must remain disabled with no instances'
    }
    $sddl = $task.GetSecurityDescriptor(7)
    $null = Resolve-StudioPreviewText 'task security descriptor' $sddl 'F6E2C230FB14C4A429887F272888E9619EC0BC74C3C7976D556B743672B6C776' $Backup
    $pin = '98A2EF3340345F3A6B37DF15AB8D36F7574D689F6010992E079AE50AD1EDADF8'
    $export = Export-ScheduledTask -TaskName $name -TaskPath '\' -ErrorAction Stop
    $original = Resolve-StudioPreviewText 'disabled task XML' @($export,$task.Xml) $pin $Backup
    $next = New-StudioPreviewTask $original $Sid
    [pscustomobject]@{
        xml = Get-StudioPreviewHash $original
        proposed = Get-StudioPreviewHash $next
        export_xml = Get-StudioPreviewHash $export
        com_xml = Get-StudioPreviewHash $task.Xml
        descriptor = Get-StudioPreviewHash $sddl
    }
}

function Get-StudioUpgradePreview {
    $ErrorActionPreference = 'Stop'
    $root = 'C:\Codex\Wiki Files\tools\pr-messaging'
    if ([Environment]::MachineName -cne 'WESSTUDIO' -or $env:CODEX_THREAD_ID -cne '01a06337-1b59-7dc2-9586-6660eb7b5da7' -or
        (Get-Location).Path -ine 'C:\Codex\Wiki Files' -or $PSVersionTable.PSVersion.ToString(2) -cne '5.1') {
        throw 'Run only from the existing WESSTUDIO Dispatcher in Windows PowerShell 5.1'
    }
    $source = Get-StudioPreviewSources $root
    . "$root\low-token\Common.ps1"
    . "$root\StudioEvidence.ps1"
    $before = Get-PrStudioEvidence -DispatcherReview
    Assert-StudioPreviewEvidence $before
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $local = 'C:\Users\wesbr\AppData\Local'
    $base = "$local\BuyYourHome\PRMessaging"
    $prior = "$base\low-token\releases\0.4.8"
    $state = "$base\low-token\production"
    $backupRoot = "$local\BuyYourHome-PRMessaging-WESSTUDIO-baseline-20261226-213514-1789"
    $inventory = '39642F0BA219E0732664EEF7953E6D12DEF5F022AFFB79223BF93F5C34428F92'
    $locks = [pscustomobject]@{ Handles=[Collections.Generic.List[IO.FileStream]]::new(); Checked=@{}; Sid=$sid }
    try {
        Open-PrStudioFile "$state\worker.lock" $locks
        $backup = @(Get-StudioPreviewBackup $backupRoot $locks)
        if ($inventory -cnotin $backup.Hash) { throw 'Protected baseline inventory mismatch' }
        $scheduler = New-Object -ComObject Schedule.Service
        $scheduler.Connect()
        $folder = $scheduler.GetFolder('\')
        $task = Get-StudioPreviewTaskState $folder $backup $sid
        $paths = @("$prior\low-token\config.json","$prior\Message-Integrity.ps1","$base\client.json",
            "$state\journal.json","$state\last-cli-result.json")
        $paths += @(Get-ChildItem -LiteralPath "$prior\low-token" -File -Force |
            Where-Object Extension -In '.ps1','.vbs' | ForEach-Object FullName)
        $paths += @(Get-ChildItem -LiteralPath "$state\submissions" -File -Force | ForEach-Object FullName)
        foreach ($room in 'create-pr','jean-wright') {
            $paths += "C:\Users\wesbr\.codex\skills\$room\SKILL.md"
            $paths += "C:\Users\wesbr\.codex\skills\$room\agents\openai.yaml"
        }
        $available = [Collections.Generic.List[string]]::new()
        foreach ($item in $backup) { $available.Add($item.Hash) }
        $copies = foreach ($path in $paths) {
            Open-PrStudioFile $path $locks
            $hash = (Get-FileHash -LiteralPath $path).Hash
            if (!$available.Remove($hash)) { throw "Protected copy missing or changed for $(Split-Path -Leaf $path)" }
            $path + '=' + $hash
        }
        $original = Read-LtJson "$prior\low-token\config.json"
        $client = Read-LtJson "$base\client.json"
        $journal = Read-LtJson "$state\journal.json"
        $cli = Get-StudioPreviewCli $root
        $candidate = New-StudioPreviewConfig $original $client $journal $sid $source $cli.Path $cli.Hash
        if (Test-Path -LiteralPath $original.cli_path) { throw 'Old CLI unexpectedly present' }
        if ($original.PSObject.Properties['hold_register_sha256'] -or $before.Holds.Count) {
            throw 'External hold register requires separate review'
        }
        # The live writer serializes in Windows PowerShell 5.1 as UTF-8 without BOM or a final newline.
        $configHash = Get-StudioPreviewHash ($candidate | ConvertTo-Json -Depth 30)
        $after = Get-PrStudioEvidence -DispatcherReview
        Assert-StudioPreviewEvidence $after
        $cliAfter = Get-StudioPreviewCli $root
        $taskAfter = Get-StudioPreviewTaskState $folder $backup $sid
        if ((Get-LtVersion $task) -cne (Get-LtVersion $taskAfter) -or
            (Get-LtVersion $cli) -cne (Get-LtVersion $cliAfter) -or
            (Get-StudioPreviewSources $root).inventory -cne $source.inventory -or
            @(Get-ChildItem -LiteralPath "$base\low-token\releases" -Force -Filter '0.4.13*').Count) {
            throw 'Task, CLI or source changed, or a target already exists'
        }
        [pscustomobject][ordered]@{
            scope='DisabledPreviewOnly'; approved=$false; enabled=$false; instances=0
            current='0.4.8'; proposed='0.4.13'; task_seconds=390; worker_seconds=180; adapter_seconds=20; cli_seconds=10
            pins=4; jean_pinned=$false; skills_current=$false; readiness='Pending'
            journal=$after.JournalCount; markers=$after.MarkerCount; baseline=$after.Digest
            inventory=$inventory; matching_backup_contents=$paths.Count; local_evidence=Get-StudioPreviewHash (($copies | Sort-Object) -join "`n")
            task=$task; reverse_exact=$true; previous_config=(Get-FileHash -LiteralPath "$prior\low-token\config.json").Hash
            candidate_config=$configHash; source=$source; cli=$cli.Hash; signer=$cli.Signer
            postcheck='PASS'; service_restored=$false
            eastern=[TimeZoneInfo]::ConvertTime([DateTimeOffset]::UtcNow,[TimeZoneInfo]::FindSystemTimeZoneById('Eastern Standard Time')).ToString('o')
        }
    } finally {
        foreach ($handle in $locks.Handles) { $handle.Dispose() }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $ErrorActionPreference = 'Stop'
    Get-StudioUpgradePreview | ConvertTo-Json -Depth 6 -Compress
}
