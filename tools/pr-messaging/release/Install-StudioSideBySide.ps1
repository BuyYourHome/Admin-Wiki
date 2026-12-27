# WESSTUDIO only. Stage the reviewed release alongside 0.4.8.
# No selection, activation, recovery, skill installation, queue or CLI invocation.
[CmdletBinding()]
param([switch]$Install,[string]$ExpectedConfig)

function Get-StudioInstallPins {
    # WESSTUDIO disabled preview on December 26, 2026 at 9:57 PM Eastern.
    [pscustomobject]@{
        baseline='147809D51785CE0763BE78C819ABCFE473F99FECE50EE399870E64AE79998155'
        inventory='39642F0BA219E0732664EEF7953E6D12DEF5F022AFFB79223BF93F5C34428F92'
        local_evidence='A39039649F04D70D83B7C61086BEB3CD31BBB6E7655E6A6DDC409F9AC7B58276'
        previous_config='5B2E6442DB1D0703FD7DFDF5A16C06A2DF743E051BA6A8667C0706141E34CA9D'
        candidate_config='3005D4EC05B86ADB989A28A78582679BF43D848375C6CCDFC94DACE5ED018BA7'
        cli='354298E06C4272B6E5413BFD0554BC8F35E7862BC0DABE432909948964751BEB'
        signer='CFC583839283B8DBD375BFB19B1899EA47CB7111'
        task=[pscustomobject]@{
            xml='98A2EF3340345F3A6B37DF15AB8D36F7574D689F6010992E079AE50AD1EDADF8'
            proposed='52F4BD3DF68140CD8818952108FEAFB232B61314DD896C812EA7B42BF27DCDFD'
            descriptor='F6E2C230FB14C4A429887F272888E9619EC0BC74C3C7976D556B743672B6C776'
        }
        source=[pscustomobject]@{
            inventory='8EEFAEA53421421A6FA239C9805AE757D9D203A19523349D7BD57700C972840E'
            package='2481b2f5fe9ad5435ee972068dab7c81bcb7b4bc44c0861fa3889e312dcc2b4d'
            adapter='83B3C2452503D629D9EFB6A817AEA8C16CE64319B67B6635E4C098E3A4781DC2'
            manager='B4854739409F31A571538F29E579F0711FFDA4643D458BE4EBD9D23A2A311A3E'
            jean='1892638A599D8F20488E193653FF9138C1945693499822F22C9DE14DEB08E54B'
            create='5BA8C1E12BE9B3E31E66CF9B3646CA14CE3CC13336C5EC5D4B6DDD86CDD83D1F'
        }
    }
}

function Assert-StudioInstallReview($Review,$Pins) {
    if ($Review.scope -cne 'DisabledPreviewOnly' -or $Review.postcheck -cne 'PASS' -or
        $Review.current -cne '0.4.8' -or $Review.proposed -cne '0.4.13' -or $Review.readiness -cne 'Pending' -or
        $Review.approved -ne $false -or $Review.enabled -ne $false -or $Review.service_restored -ne $false -or
        $Review.jean_pinned -ne $false -or $Review.skills_current -ne $false -or $Review.reverse_exact -ne $true -or
        $Review.instances -ne 0 -or $Review.pins -ne 4 -or $Review.journal -ne 22 -or $Review.markers -ne 9 -or
        $Review.matching_backup_contents -ne 25 -or $Review.task_seconds -ne 390 -or $Review.worker_seconds -ne 180 -or
        $Review.adapter_seconds -ne 20 -or $Review.cli_seconds -ne 10) { throw 'Unexpected preview state' }
    foreach ($key in 'baseline','inventory','local_evidence','previous_config','candidate_config','cli','signer') {
        if ($Review.$key -cne $Pins.$key) { throw "Preview changed at $key" }
    }
    foreach ($key in 'xml','export_xml','com_xml') {
        if ($Review.task.$key -cne $Pins.task.xml) { throw "Disabled task changed at $key" }
    }
    foreach ($key in 'proposed','descriptor') {
        if ($Review.task.$key -cne $Pins.task.$key) { throw "Task changed at $key" }
    }
    foreach ($key in 'inventory','package','adapter','manager','jean','create') {
        if ($Review.source.$key -cne $Pins.source.$key) { throw "WESSTUDIO source changed at $key" }
    }
}

function Assert-StudioInstallPath([string]$Path,[string]$Sid) {
    $profile = 'C:\Users\wesbr'
    $full = [IO.Path]::GetFullPath($Path)
    if (!$full.StartsWith("$profile\",[StringComparison]::OrdinalIgnoreCase)) { throw 'Outside WESSTUDIO profile' }
    $trusted = @($Sid,'S-1-5-18','S-1-5-32-544')
    for ($p=$full; $p; $p=[IO.Path]::GetDirectoryName($p)) {
        if ([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked install path' }
        if ($p.Length -lt $profile.Length) { continue }
        $acl = Get-Acl -LiteralPath $p -ErrorAction Stop
        if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $trusted) { throw 'Unexpected owner' }
        foreach ($ace in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
            if ($ace.AccessControlType -eq 'Allow' -and $ace.IdentityReference.Value -notin $trusted -and
                ($ace.FileSystemRights -band 0x500d0156)) { throw 'Untrusted writable release path' }
        }
    }
}

function Get-StudioInstallFiles {
    'Message-Integrity.ps1','low-token\Common.ps1','low-token\Process.ps1','low-token\Canary.Guards.ps1',
    'low-token\Invoke-LowTokenWorker.ps1','low-token\Invoke-CodexQueueAdapter.ps1',
    'low-token\Invoke-ManagerCommand.ps1','low-token\Invoke-LowTokenWorkerHidden.vbs'
}

function Get-StudioInstallSource([string]$Root,$Locks) {
    # Check every reviewed input independently. Preserve raw bytes for deployment.
    $expected = [ordered]@{
        'Message-Integrity.ps1'='B5CD5664550C1330A4E057C2483E2705038A73F9EF6E0FF11CA47106BC77EC05'
        'Manage-ProjectRoomMessage.ps1'='CBE097DE2146CAE2DD33F930A4183943C4513BC4B674E63A9309D9A738891737'
        'StudioEvidence.ps1'='F94397EC553467BE23EB3A905B4D43F916DA4A49814222CBBFF6DA1119C3A1BF'
        'low-token/Common.ps1'='4D10DF771736A78A7506343065DE78AFB2166F6FE0A697F149D6E8191403E53A'
        'low-token/Canary.Guards.ps1'='C16337A95B6EF871DC589D3442B5E969DD25C6E40EA5A587953FFB0F53A4AEB0'
        'low-token/Process.ps1'='237BCAF22624693AC49B800B035726842F3569D35E81E93DDE8B421396F41AB1'
        'low-token/Invoke-LowTokenWorker.ps1'='179F42B1EBDDF34C1FB63EF1A21630DDEB29AAE337D934A394C7ABA9484A805A'
        'low-token/Invoke-CodexQueueAdapter.ps1'='E8915584436531EE3AB5E8E93C9042862F13409F05F96021D1470457CF4F9D85'
        'low-token/Invoke-ManagerCommand.ps1'='00212C9E021B5A600606CB14E042CBD37126D8D90FD356E0956E79E39D4F27B2'
        'low-token/Invoke-LowTokenWorkerHidden.vbs'='F14C76D755E0763709B81EC88F107D7719862F9413801F6FF00EA01FED92B986'
        'low-token/Manager.Extensions.ps1'='73701E427914971FEE34FD26C7F686A0BE67CDC6CA6506A6CCE232B7CBB73B8C'
        'low-token/installer/CliReview.ps1'='81C84B6A8C82D6F38606BF351448FBC9ABD19CC90232DFA63FDEDB0A0B7DD4FF'
        'low-token/Install-LowTokenWorker.ps1'='BC95D73E2004ED4A08C3DD240A761E0E8733F2D021AFC8E9E22D048D50BD73BD'
        '../../skills/jean-wright/SKILL.md'='91A06868E1DB683F5515C1B9EDBCC0D23E85DFF262F9A6033D7DB417527AD0CB'
        '../../skills/create-pr/SKILL.md'='E8841035B57C63BE2D078B956AFBB428FE7AC39637F34DA09EF8B1EDF289732C'
        '../../config/pr-messaging-manifests/jean-wright.json'='49F938ECE08904307D9D08E2C3751A0A0B2E254E614B476FD28BB6D3A4D0D19A'
        '../../config/pr-messaging-manifests/create-pr.json'='98C291264BC8974215A61A956D318A2CE5427CDD68E3201586B25301361F5CB1'
        '../../config/pr-messaging-manifests/smart-house.json'='BEA255B8B7464A16EF65A5DF40269C346481EC50FCF0F8D2B6D8B9331FDE6593'
        '../../config/pr-messaging-manifests/codex-environment.json'='BA55F8EBC9EA919A54EDA3F07D0C17C45D6469F3B173F76E70D5FA753D5D10B2'
        '../../config/pr-messaging-manifests/bathroom-fixtures.json'='A189F10AC1A10327435DE2FC2D77360F3B79C0012E8FFF42D4A1ABF37CAD7CB0'
    }
    $parts = foreach ($file in $expected.Keys) {
        $path = [IO.Path]::GetFullPath("$Root\$file")
        Open-PrStudioFile $path $Locks
        $text = [Text.UTF8Encoding]::new($false,$true).GetString([IO.File]::ReadAllBytes($path))
        if ((Get-StudioPreviewHash ($text.Replace("`r`n","`n"))) -cne $expected[$file]) { throw "Source drift at $file" }
        $file + '=' + (Get-FileHash -LiteralPath $path).Hash
    }
    Get-StudioPreviewHash ($parts -join "`n")
}

function Get-StudioInstallPayload([string]$Root,$Candidate,$Pins) {
    # Reproduce Write-LtJson exactly and check the actual worker hash recipe.
    $text = $Candidate | ConvertTo-Json -Depth 30
    if ((Get-StudioPreviewHash $text) -cne $Pins.candidate_config) { throw 'Candidate byte mismatch' }
    $map = [ordered]@{}
    foreach ($name in Get-StudioInstallFiles) {
        $map[$name] = (Get-FileHash -LiteralPath "$Root\$name").Hash
    }
    $parts = @(foreach ($key in $map.Keys | Where-Object { $_.StartsWith('low-token\') } | Sort-Object) {
        [IO.Path]::GetFileName($key) + ':' + $map[$key]
    })
    $parts += 'Message-Integrity.ps1:'+$map['Message-Integrity.ps1']
    if ((Get-LtSha256 ($parts -join "`n")) -cne $Pins.source.package -or
        $map['low-token\Invoke-CodexQueueAdapter.ps1'] -cne $Pins.source.adapter -or
        $Candidate.package_sha256 -cne $Pins.source.package -or $Candidate.adapter_sha256 -cne $Pins.source.adapter) {
        throw 'Package byte mismatch'
    }
    $map['low-token\config.json'] = $Pins.candidate_config
    [pscustomobject]@{ Config=$text; Files=$map; Digest=(Get-LtVersion $map) }
}

function Assert-StudioInstallTree([string]$Root,$Payload) {
    $seen = @{}
    foreach ($dir in $Root,"$Root\low-token") {
        if ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked release directory' }
        foreach ($item in Get-ChildItem -LiteralPath $dir -Force -ErrorAction Stop) {
            $name = $item.FullName.Substring($Root.Length+1)
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked release item' }
            if ($item.PSIsContainer -and $name -ceq 'low-token') { continue }
            if ($item.PSIsContainer -or $name -cnotin $Payload.Files.Keys -or
                (Get-FileHash -LiteralPath $item.FullName).Hash -cne $Payload.Files[$name]) { throw "Unexpected release item $name" }
            $seen.Add($name,$true)
        }
    }
    if ($seen.Count -ne 9 -or $Payload.Files.Count -ne 9) { throw 'Incomplete release' }
    $cfg = Read-LtJson "$Root\low-token\config.json"
    if ($cfg.release -cne '0.4.13' -or $cfg.package_sha256 -cne (Get-LtPackageHash "$Root\low-token")) {
        throw 'Installed worker package mismatch'
    }
}

function Assert-StudioInstallState($Folder,$Sid,$Pins,$Preview) {
    $task = Get-StudioPreviewTaskState $Folder @() $Sid
    if ((Get-LtVersion $task) -cne (Get-LtVersion $Preview.task)) { throw 'Task changed during maintenance' }
    $now = Get-PrStudioEvidence -DispatcherReview
    Assert-StudioPreviewEvidence $now
    if ($now.Digest -cne $Pins.baseline) { throw 'Dispatcher evidence changed' }
}

function Invoke-StudioSideBySide([string]$ExpectedHash) {
    $ErrorActionPreference = 'Stop'
    $pins = Get-StudioInstallPins
    if ($ExpectedHash -cne $pins.candidate_config) { throw 'Exact previewed config required' }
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
    $pending = "$releases\0.4.13.pending"
    $target = "$releases\0.4.13"
    $state = "$base\low-token\production"
    $locks = [pscustomobject]@{ Handles=[Collections.Generic.List[IO.FileStream]]::new(); Checked=@{}; Sid=$sid }
    try {
        # Authenticate the scripts we load before sourcing them. Hold each until exit.
        $libraries = @{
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
        $inventory = Get-StudioInstallSource $root $locks
        if ($inventory -cne $pins.source.inventory) {
            $observed = Get-StudioPreviewSources $root
            throw "Source hash expected $($pins.source.inventory), observed $inventory. Package expected $($pins.source.package), observed $($observed.package)"
        }
        Assert-StudioInstallPath $releases $sid
        foreach ($item in Get-ChildItem -LiteralPath $releases -Filter '*.upgrade.lock' -Force | Sort-Object Name) {
            Open-PrStudioFile $item.FullName $locks
        }
        Open-PrStudioFile "$state\worker.lock" $locks
        foreach ($path in "$base\client.json","$state\journal.json","$state\last-cli-result.json",
                "$prior\low-token\config.json","$prior\Message-Integrity.ps1") {
            Open-PrStudioFile $path $locks
        }
        foreach ($dir in "$prior\low-token","$state\submissions") {
            foreach ($file in Get-ChildItem -LiteralPath $dir -File -Force) { Open-PrStudioFile $file.FullName $locks }
        }
        foreach ($room in 'create-pr','jean-wright') {
            Open-PrStudioFile "C:\Users\wesbr\.codex\skills\$room\SKILL.md" $locks
            Open-PrStudioFile "C:\Users\wesbr\.codex\skills\$room\agents\openai.yaml" $locks
        }

        # Run the published preview before creating any 0.4.13 path.
        $review = Get-StudioUpgradePreview
        Assert-StudioInstallReview $review $pins
        $cli = Get-StudioPreviewCli $root
        if ($cli.Hash -cne $pins.cli -or $cli.Signer -cne $pins.signer) { throw 'Replacement CLI drift' }
        $candidate = New-StudioPreviewConfig (Read-LtJson "$prior\low-token\config.json") (Read-LtJson "$base\client.json") `
            (Read-LtJson "$state\journal.json") $sid $review.source $cli.Path $cli.Hash
        $payload = Get-StudioInstallPayload $root $candidate $pins
        $service = New-Object -ComObject Schedule.Service
        $service.Connect()
        $folder = $service.GetFolder('\')
        Assert-StudioInstallState $folder $sid $pins $review
        if ([IO.Directory]::GetFileSystemEntries($releases,'0.4.13*').Length) { throw 'Existing release or preparation evidence' }

        # Each creation is exclusive. Preserve any partial tree for inspection.
        $null = New-Item -Path $pending -ItemType Directory -ErrorAction Stop
        Assert-StudioInstallPath $pending $sid
        $null = New-Item -Path "$pending\low-token" -ItemType Directory -ErrorAction Stop
        Assert-StudioInstallPath "$pending\low-token" $sid
        foreach ($rel in Get-StudioInstallFiles) {
            [IO.File]::Copy("$root\$rel","$pending\$rel",$false)
            Assert-StudioInstallPath "$pending\$rel" $sid
        }
        $bytes = $utf8.GetBytes($payload.Config)
        $handle = [IO.File]::Open("$pending\low-token\config.json",'CreateNew','Write','None')
        try { $handle.Write($bytes,0,$bytes.Length); $handle.Flush($true) } finally { $handle.Dispose() }
        Assert-StudioInstallPath "$pending\low-token\config.json" $sid
        Assert-StudioInstallTree $pending $payload
        Assert-StudioInstallState $folder $sid $pins $review
        # Same parent and volume, no overwrite, no update of the selected task.
        [IO.Directory]::Move($pending,$target)
        foreach ($rel in $payload.Files.Keys) { Open-PrStudioFile "$target\$rel" $locks }
        Assert-StudioInstallTree $target $payload
        if ([IO.Directory]::GetFileSystemEntries($releases,'0.4.13*').Length -ne 1 -or
            (Get-StudioPreviewSources $root).inventory -cne $pins.source.inventory -or
            (Get-LtVersion (Get-StudioPreviewCli $root)) -cne (Get-LtVersion $cli)) { throw 'Release post-check mismatch' }
        Assert-StudioInstallState $folder $sid $pins $review
        [pscustomobject][ordered]@{
            scope='SideBySideOnly'; installed='0.4.13'; files=$payload.Files.Count; inventory=$payload.Digest
            config=$pins.candidate_config; package=$pins.source.package; source=$pins.source.inventory
            selected='0.4.8'; enabled=$false; instances=0; task_seconds=55; xml=$pins.task.xml; descriptor=$pins.task.descriptor
            journal=$review.journal; markers=$review.markers; pins=$review.pins; local_evidence=$review.local_evidence
            jean_pinned=$false; skills_current=$false; service_restored=$false; postcheck='PASS'
            eastern=[TimeZoneInfo]::ConvertTime([DateTimeOffset]::UtcNow,[TimeZoneInfo]::FindSystemTimeZoneById('Eastern Standard Time')).ToString('o')
        }
    } finally { foreach ($handle in $locks.Handles) { $handle.Dispose() } }
}

if ($MyInvocation.InvocationName -ne '.') {
    $ErrorActionPreference = 'Stop'
    if (!$Install) { throw 'Requires separate side-by-side installation authorization and -Install' }
    Invoke-StudioSideBySide $ExpectedConfig | ConvertTo-Json -Depth 5 -Compress
}
