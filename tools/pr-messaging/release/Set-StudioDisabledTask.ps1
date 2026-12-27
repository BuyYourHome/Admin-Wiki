# WESSTUDIO only. Each direction needs its own approval. Never enable or run a task.
[CmdletBinding()]
param([ValidateSet('Select','Rollback')][string]$Operation,[string]$ExpectedInventory,[string]$ExpectedXml)

function Read-StudioDisabledXml($Folder,[string]$Sid,$Pins,[string]$Release) {
    $name = 'BYH PR Messaging Worker - WESSTUDIO'
    $export = Export-ScheduledTask -TaskName $name -TaskPath '\' -ErrorAction Stop
    $task = $Folder.GetTask($name)
    if ($task.Path -cne "\$name" -or $task.Enabled -ne $false -or
        [int]$task.State -ne 1 -or $task.GetInstances(0).Count -ne 0) {
        throw 'Expected the disabled WESSTUDIO task with zero instances'
    }
    if ((Get-StudioPreviewHash ($task.GetSecurityDescriptor(7))) -cne $Pins.task.descriptor) {
        throw 'Task security descriptor changed'
    }
    if ($Release -ceq '0.4.8') { $expected = $Pins.task.xml; $limit = 'PT55S' }
    elseif ($Release -ceq '0.4.13') { $expected = $Pins.task.proposed; $limit = 'PT6M30S' }
    else { throw 'Unexpected release' }
    if ($export -isnot [string] -or !$export.Equals($task.Xml,[StringComparison]::Ordinal) -or
        (Get-StudioPreviewHash $export) -cne $expected) { throw "Expected exact disabled $Release XML in both views" }
    $null = Assert-StudioPreviewTask $export $Release $limit $Sid
    $export
}

function Invoke-StudioTaskChange($Folder,[string]$Sid,$Pins,[string]$Operation,[scriptblock]$Verify,[scriptblock]$Reserve) {
    $ErrorActionPreference = 'Stop'
    if (!$Verify -or !$Reserve) { throw 'Verification and reservation required' }
    if ($Operation -ceq 'Select') {
        $from = '0.4.8'; $to = '0.4.13'; $seconds = 390
        $sourceXml = Read-StudioDisabledXml $Folder $Sid $Pins $from
        $newXml = New-StudioPreviewTask $sourceXml $Sid
        $targetHash = $Pins.task.proposed
    } elseif ($Operation -ceq 'Rollback') {
        $from = '0.4.13'; $to = '0.4.8'; $seconds = 55
        $sourceXml = Read-StudioDisabledXml $Folder $Sid $Pins $from
        $action = '<Arguments>' + (Assert-StudioPreviewTask $sourceXml $from 'PT6M30S' $Sid) + '</Arguments>'
        $newXml = $sourceXml.Replace($action,$action.Replace('\0.4.13\','\0.4.8\')).Replace(
            '<ExecutionTimeLimit>PT6M30S</ExecutionTimeLimit>','<ExecutionTimeLimit>PT55S</ExecutionTimeLimit>')
        if (!$sourceXml.Equals((New-StudioPreviewTask $newXml $Sid),[StringComparison]::Ordinal)) {
            throw 'The inverse XML change failed verification'
        }
        $targetHash = $Pins.task.xml
    } else { throw 'Explicit Select or Rollback required' }
    if ((Get-StudioPreviewHash $newXml) -cne $targetHash) { throw 'Target task fingerprint mismatch' }

    $name = 'BYH PR Messaging Worker - WESSTUDIO'
    $null = & $Verify $from
    # TASK_VALIDATE_ONLY must stand alone. Keep the original interactive principal.
    $null = $Folder.RegisterTask($name,$newXml,1,$null,$null,3,$null)
    $null = Read-StudioDisabledXml $Folder $Sid $Pins $from
    $null = & $Reserve $Operation
    $null = Read-StudioDisabledXml $Folder $Sid $Pins $from
    # UPDATE | DISABLE | DONT_ADD_PRINCIPAL_ACE | IGNORE_REGISTRATION_TRIGGERS
    $flags = 4 -bor 8 -bor 16 -bor 32
    $null = $Folder.RegisterTask($name,$newXml,$flags,$null,$null,3,$null)
    $null = Read-StudioDisabledXml $Folder $Sid $Pins $to
    $null = & $Verify $to
    $finalXml = Read-StudioDisabledXml $Folder $Sid $Pins $to
    [pscustomobject]@{
        operation=$Operation; selected=$to; task_seconds=$seconds; enabled=$false; instances=0
        xml=Get-StudioPreviewHash $finalXml; descriptor=$Pins.task.descriptor
        validation_calls=1; update_calls=1; service_restored=$false; postcheck='PASS'
    }
}

function New-StudioSwitchGuard([string]$Directory,[string]$Mode,$Pins,[string]$Inventory,$Locks) {
    $select = "$Directory\studio-0413-select.started.json"
    $rollback = "$Directory\studio-0413-rollback.started.json"
    $data = [ordered]@{
        operation='Select'; inventory=$Inventory; original=$Pins.task.xml
        proposed=$Pins.task.proposed; descriptor=$Pins.task.descriptor; baseline=$Pins.baseline
    }
    $path = $select
    if ($Mode -ceq 'Rollback') {
        Open-PrStudioFile $select $Locks
        if ((Get-FileHash -LiteralPath $select).Hash -cne (Get-StudioPreviewHash ($data | ConvertTo-Json -Compress))) {
            throw 'Missing or changed selection evidence'
        }
        $path = $rollback
        $data.operation = 'Rollback'
    } elseif ($Mode -cne 'Select' -or (Test-Path -LiteralPath $rollback)) { throw 'Selection unavailable' }

    # Reserve before the update. Even a lost scheduler reply consumes this operation.
    $body = $data | ConvertTo-Json -Compress
    $bytes = [Text.Encoding]::UTF8.GetBytes($body)
    $file = [IO.File]::Open($path,'CreateNew','Write','None')
    try { $file.Write($bytes,0,$bytes.Length); $file.Flush($true) } finally { $file.Dispose() }
    Open-PrStudioFile $path $Locks
    if ((Get-FileHash -LiteralPath $path).Hash -cne (Get-StudioPreviewHash $body)) { throw 'Reservation verification failed' }
}

function Assert-StudioSwitchEvidence($Evidence,[string]$Release,$Pins,[string]$ClientHash) {
    if ($Release -ceq '0.4.8') {
        Assert-StudioPreviewEvidence $Evidence
        return
    }
    if ($Release -cne '0.4.13' -or $Evidence.Release -cne $Release -or $Evidence.TaskEnabled -ne $false -or
        $Evidence.JeanWorkerPin -ne $false -or $Evidence.ManagerPinMatch -ne $true -or
        $Evidence.InstalledMatch -ne $false -or $Evidence.ProcedureReady -ne $false -or
        $Evidence.MarkerCount -ne 9 -or $Evidence.JournalCount -ne 22 -or $Evidence.Holds.Count) {
        throw 'Unexpected 0.4.13 evidence'
    }
    # Rebuild the review digest in both directions. Only the configuration may differ.
    $inputs = [ordered]@{
        config=$Pins.previous_config; client=$ClientHash; manager=$Pins.source.manager
        skills=@($Pins.source.jean,$Pins.source.create); holds=@()
        exclusions=[pscustomobject]@{
            BlockingMessageIds=$Evidence.BlockingMessageIds
            UnresolvedMessageIds=$Evidence.UnresolvedMessageIds
        }
    }
    if ((Get-LtVersion $inputs) -ine $Pins.baseline) { throw 'Exclusions or evidence changed' }
    $inputs.config = $Pins.candidate_config
    if ((Get-LtVersion $inputs) -ine $Evidence.Digest) { throw 'Selected dispatcher evidence differs' }
}

function Invoke-StudioDisabledSwitch([string]$Mode,[string]$InventoryPin,[string]$XmlPin) {
    $ErrorActionPreference = 'Stop'
    if ($Mode -cnotin 'Select','Rollback' -or
        $InventoryPin -cne '23a7b505b9533810bc5835759031afc666ae163ce914ce8c57f98b2ef939f27c') {
        throw 'Explicit operation and exact WESSTUDIO installation inventory required'
    }
    $root = 'C:\Codex\Wiki Files\tools\pr-messaging'
    $user = [Security.Principal.WindowsIdentity]::GetCurrent()
    $sid = $user.User.Value
    if ([Environment]::MachineName -cne 'WESSTUDIO' -or $env:COMPUTERNAME -cne 'WESSTUDIO' -or
        $env:CODEX_THREAD_ID -cne '01a06337-1b59-7dc2-9586-6660eb7b5da7' -or $user.Name -ine 'WESSTUDIO\wesbr' -or
        [Security.Principal.WindowsPrincipal]::new($user).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
        $PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or ![Environment]::Is64BitProcess -or
        (Get-Location).Path -ine 'C:\Codex\Wiki Files' -or $PSScriptRoot -ine "$root\release") {
        throw 'Expected normal WESSTUDIO Dispatcher in Windows PowerShell 5.1'
    }
    $base = 'C:\Users\wesbr\AppData\Local\BuyYourHome\PRMessaging'
    $releases = "$base\low-token\releases"
    $prior = "$releases\0.4.8"
    $target = "$releases\0.4.13"
    $state = "$base\low-token\production"
    $locks = [pscustomobject]@{ Handles=[Collections.Generic.List[IO.FileStream]]::new(); Checked=@{}; Sid=$sid }
    try {
        # Authenticate the scripts we load before sourcing them. Hold each until exit.
        $libraries = @{
            'release\Install-StudioSideBySide.ps1'='A1669296039F20DD71F88B6B7362C22A5F02BA59B52D26E44A70CD178FC7983C'
            'release\Preview-StudioUpgrade.ps1'='110F480C5268F0FB56949BEFBDC835A4284978A30F224DAC3AA48E2ABBAA9E43'
            'StudioEvidence.ps1'='F94397EC553467BE23EB3A905B4D43F916DA4A49814222CBBFF6DA1119C3A1BF'
            'low-token\Common.ps1'='4D10DF771736A78A7506343065DE78AFB2166F6FE0A697F149D6E8191403E53A'
            'Message-Integrity.ps1'='B5CD5664550C1330A4E057C2483E2705038A73F9EF6E0FF11CA47106BC77EC05'
        }
        $utf8 = [Text.UTF8Encoding]::new($false,$true)
        $sha = [Security.Cryptography.SHA256]::Create()
        try {
            foreach ($rel in $libraries.Keys) {
                $path = "$root\$rel"
                for ($p=$path; $p; $p=[IO.Path]::GetDirectoryName($p)) {
                    if ([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked library' }
                }
                $locks.Handles.Add([IO.File]::Open($path,'Open','Read','Read'))
                $text = $utf8.GetString([IO.File]::ReadAllBytes($path)).Replace("`r`n","`n")
                $digest = [BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($text))).Replace('-','')
                if ($digest -cne $libraries[$rel]) { throw "Changed library $rel" }
            }
        } finally { $sha.Dispose() }
        . "$root\release\Preview-StudioUpgrade.ps1"
        . "$root\StudioEvidence.ps1"
        . "$root\low-token\Common.ps1"
        . "$root\release\Install-StudioSideBySide.ps1"
        $pins = Get-StudioInstallPins
        $expected = if ($Mode -ceq 'Select') { $pins.task.proposed } else { $pins.task.xml }
        if ($XmlPin -cne $expected) { throw 'Exact destination XML pin required' }
        if ((Get-StudioInstallSource $root $locks) -cne $pins.source.inventory) { throw 'Reviewed source drift' }
        Assert-StudioInstallPath $releases $sid
        foreach ($item in Get-ChildItem -LiteralPath $releases -Filter '*.upgrade.lock' -Force | Sort-Object Name) {
            Open-PrStudioFile $item.FullName $locks
        }
        Open-PrStudioFile "$state\worker.lock" $locks
        $backupRoot = 'C:\Users\wesbr\AppData\Local\BuyYourHome-PRMessaging-WESSTUDIO-baseline-20261226-213514-1789'
        $backup = @(Get-StudioPreviewBackup $backupRoot $locks)
        if ($pins.inventory -cnotin $backup.Hash) { throw 'Protected baseline inventory mismatch' }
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
        if ($paths.Count -ne 25 -or (Get-StudioPreviewHash (($copies | Sort-Object) -join "`n")) -cne $pins.local_evidence -or
            (Get-FileHash -LiteralPath "$prior\low-token\config.json").Hash -cne $pins.previous_config) {
            throw 'Prior package, local state or original skills changed'
        }
        $clientHash = (Get-FileHash -LiteralPath "$base\client.json").Hash
        if ($Mode -ceq 'Select') {
            $source = Get-StudioPreviewSources $root
            $cli = Get-StudioPreviewCli $root
            if ($cli.Hash -cne $pins.cli -or $cli.Signer -cne $pins.signer) { throw 'Replacement CLI drift' }
            $candidate = New-StudioPreviewConfig (Read-LtJson "$prior\low-token\config.json") (Read-LtJson "$base\client.json") `
                (Read-LtJson "$state\journal.json") $sid $source $cli.Path $cli.Hash
            $payload = Get-StudioInstallPayload $root $candidate $pins
            if ($payload.Digest -cne $InventoryPin) { throw 'Nine-file inventory mismatch' }
            foreach ($rel in $payload.Files.Keys) { Open-PrStudioFile "$target\$rel" $locks }
        }
        $service = New-Object -ComObject Schedule.Service
        $service.Connect()
        $scheduler = $service.GetFolder('\')
        $verifyState = {
            param($release)
            if ($Mode -ceq 'Select') {
                if ([IO.Directory]::GetFileSystemEntries($releases,'0.4.13*').Length -ne 1) {
                    throw 'Unexpected release or pending evidence'
                }
                Assert-StudioInstallTree $target $payload
                if ((Get-LtVersion (Get-StudioPreviewCli $root)) -cne (Get-LtVersion $cli)) {
                    throw 'Registered CLI changed'
                }
            }
            $now = Get-PrStudioEvidence -DispatcherReview
            Assert-StudioSwitchEvidence $now $release $pins $clientHash
        }
        $reserveOnce = {
            param($direction)
            New-StudioSwitchGuard $releases $direction $pins $InventoryPin $locks
        }
        $result = Invoke-StudioTaskChange $scheduler $sid $pins $Mode $verifyState $reserveOnce
        $result | Add-Member -NotePropertyMembers ([ordered]@{
            scope='DisabledTaskOnly'; installation_pin=$InventoryPin; local_evidence=$pins.local_evidence
            journal=22; markers=9; pins=4; jean_pinned=$false; skills_current=$false
            eastern=[TimeZoneInfo]::ConvertTime([DateTimeOffset]::UtcNow,[TimeZoneInfo]::FindSystemTimeZoneById('Eastern Standard Time')).ToString('o')
        }) -PassThru
    } finally { foreach ($handle in $locks.Handles) { $handle.Dispose() } }
}

if ($MyInvocation.InvocationName -ne '.') {
    $ErrorActionPreference = 'Stop'
    Invoke-StudioDisabledSwitch $Operation $ExpectedInventory $ExpectedXml | ConvertTo-Json -Depth 5 -Compress
}
