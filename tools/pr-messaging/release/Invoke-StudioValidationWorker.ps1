# Dedicated WESSTUDIO worker for one reviewed remote synthetic. Never invoke
# the normal worker, recover an attempt, enroll a pin or change a schedule.
# No arguments fingerprints source only. -InspectCli also reads the signed Store file.
[CmdletBinding()]
param([switch]$Execute,[string]$ExpectedBuild,[string]$ExpectedAuthorization,[switch]$InspectCli)

function Get-StudioValidationBuild([string]$Root,$Locks) {
    # Hash normalized source for Git portability. Existing installation and
    # manifest checks independently require their exact Windows bytes.
    $files=@(
        'release\Invoke-StudioValidationWorker.ps1','release\RoomValidationWorker.ps1',
        'release\RoomReviewCopy.ps1','release\StudioValidationScope.ps1','release\RoomValidation.ps1',
        'release\RoomValidationAck.ps1','release\Preview-StudioUpgrade.ps1',
        'release\DesktopProject.ps1','release\DesktopHost.ps1','release\DesktopProxy.ps1','release\DesktopBinding.ps1',
        'release\DesktopMetadata.ps1','release\RecipientObserver.ps1',
        'release\LocalActivationHost.ps1','release\QueuedActivation.ps1','release\RoomValidationActivation.ps1',
        'low-token\Canary.Guards.ps1',
        'release\RecipientReadiness.ps1','release\DispatchReadiness.ps1',
        'release\RoomValidationCli.ps1','low-token\installer\CliReview.ps1',
        'release\Install-StudioSideBySide.ps1','release\Set-StudioDisabledTask.ps1',
        'StudioEvidence.ps1','Message-Integrity.ps1','low-token\Common.ps1','low-token\Process.ps1'
    )
    $sha=[Security.Cryptography.SHA256]::Create()
    $utf8=[Text.UTF8Encoding]::new($false,$true)
    try {
        $parts=foreach ($file in $files) {
            $path=[IO.Path]::Combine($Root,$file)
            for ($p=$path;$p;$p=[IO.Path]::GetDirectoryName($p)) {
                if ([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked validation source' }
            }
            $Locks.Handles.Add([IO.File]::Open($path,'Open','Read','Read'))
            $source=$utf8.GetString([IO.File]::ReadAllBytes($path)).Replace([Environment]::NewLine,[string][char]10)
            $file+'='+[BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($source))).Replace('-','')
        }
        [BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes(($parts -join [char]10)))).Replace('-','')
    } finally { $sha.Dispose() }
}

function Assert-StudioValidationPermit($Permit,[string]$Build,[datetime]$Now) {
    $starts=ConvertTo-PrValidationUtc $Permit.starts_utc
    $ends=ConvertTo-PrValidationUtc $Permit.expires_utc
    if (!$starts -or !$ends -or $Now.Kind -ne 'Utc' -or $Now.ToString('o') -lt $starts -or $Now.ToString('o') -ge $ends) {
        throw 'Outside the approved validation window'
    }
    # No automatic downgrade. The original permit cannot authorize a link.
    $expected=[ordered]@{
        scope='SingleUnattendedSynthetic';authorized_by='Wes';machine='WESSTUDIO';desktop_transport='ObservedDefaultSocket'
        project_id=(Get-PrStudioValidationPin).project_id
        dispatcher_task_id='01a06337-1b59-7dc2-9586-6660eb7b5da7';build=$Build
        message_id='test-wve-jean-a6df0e5ef0a74e9c91047a0271519698'
        payload_hash='bf5687f7f12ee11ca0039d446c2bd530d8092c76f81f13a47658bdea754e8870'
        manifest_sha256='E55E8CDB4C6A57FBD5A02483A1250F85974CFB10CC5443E144D1B449D23242EC'
    }
    if ($Permit.scope -ceq 'SingleSyntheticWithActivation') {
        $expected.scope='SingleSyntheticWithActivation'
        $expected.desktop_transport='LockedLocalQueue'
        $expected.message_id='test-wve-jean-0e69d17fcb2a45f18ddfe4425c6388d4'
        $expected.payload_hash='071017a339a0b2a4dbfa0bd984ec0a49490249f0c153fb31b5d6089fc5785154'
        $expected.manifest_sha256='1FC2B6FD62E89DA28C67358E7E3FEF0145A92486220B0EF20B45040C6F311D23'
        $expected.activation_task_id=(Get-PrStudioValidationPin).task_id
        $expected.activation_policy='OnceAfterAcknowledgment'
    }
    foreach ($key in $expected.Keys) {
        if (!$Permit.PSObject.Properties[$key] -or $Permit.$key -isnot [string] -or
            ![string]::Equals($Permit.$key,$expected[$key],[StringComparison]::Ordinal)) { throw "Wrong authorization field $key" }
    }
    if ($Build -cnotmatch '^[A-F0-9]{64}\z' -or $Permit -isnot [pscustomobject] -or
        $Permit.expected_version -isnot [string] -or $Permit.expected_version -cnotmatch '^[a-f0-9]{64}\z' -or
        $Permit.reference -isnot [string] -or !$Permit.reference.Trim() -or
        $Permit.approved -isnot [bool] -or !$Permit.approved -or
        $Permit.business_action_authorized -isnot [bool] -or $Permit.business_action_authorized -or
        @($Permit.PSObject.Properties).Count -ne ($expected.Count+10)) { throw 'Incomplete validation authorization' }
    Assert-PrValidationCliPin $Permit
}

function Connect-StudioValidationDesktop($Context,$PrivateConfig) {
    # The independently reviewed permit pins the local project and CLI.
    # Never derive these from the queue or reuse the installed four-pin map.
    Assert-StudioValidationLaunch $Context $PrivateConfig
    if ((Get-StudioValidationTime $Context.Permit) -le 225000) { throw 'InsufficientBudget' }
    $pin=Get-PrStudioValidationPin
    $held=$Context.CliFile
    if ($PrivateConfig.expected_machine -cne $pin.machine -or $PrivateConfig.destinations.Count -ne 1 -or
        !(Test-LtPinnedDestination $PrivateConfig $pin) -or $Context.TaskId -cne $pin.task_id -or
        $held -isnot [IO.FileStream] -or !$held.CanRead -or $held.Name -cne $Context.Cli.path -or
        $held.Length -ne $Context.Permit.cli_bytes) { throw 'DesktopPinMismatch' }
    $observerConfig=$PrivateConfig.PSObject.Copy()
    $observerConfig | Add-Member -NotePropertyName cli_package_full_name -NotePropertyValue $Context.Cli.cli_package -Force
    Initialize-PrHostReader
    $verified=[pscustomobject]@{
        file=$held;identity=[Byh.PrMessaging.DesktopHost017]::FileId($held.SafeFileHandle)
        path=$held.Name;sha256=$Context.Cli.cli_sha256;package=$Context.Cli.cli_package
    }
    if ($Context.Permit.scope -ceq 'SingleSyntheticWithActivation') {
        # The isolated verifier checks the held and fresh handles. Registration,
        # signed hash and permit remain bound to the caller's original evidence.
        $channel=@{target=$pin;config=$observerConfig;cli=$verified;context=$Context}
        $channel.verify_host={
            param($connection)
            Get-PrActivationHost $connection.config $connection.cli -VerifyCli {
                param($cfg,$heldProof)
                Assert-StudioValidationLaunch $connection.context $cfg
                return [object]::ReferenceEquals($heldProof.file,$connection.context.CliFile)
            }
        }
        return $channel
    }
    Connect-PrVerifiedDesktop $observerConfig $pin $verified
}

function Get-StudioValidationTime($Permit) {
    $deadline=[datetime]::ParseExact((ConvertTo-PrValidationUtc $Permit.expires_utc),'o',
        [Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind)
    ($deadline-[datetime]::UtcNow).TotalMilliseconds
}

function Assert-StudioValidationLaunch($Context,$PrivateConfig) {
    # The original read lock stays open. Recheck registration at both boundaries.
    Assert-PrValidationCliMatch $Context.Permit $Context.Cli
    if ((Get-PrValidationCliRegistration).Path -cne $Context.Cli.path -or
        $PrivateConfig.cli_path -cne $Context.Cli.path -or
        $PrivateConfig.cli_sha256 -cne $Context.Permit.cli_sha256) { throw 'Validation CLI binding changed' }
    Assert-StudioValidationPermit $Context.Permit $Context.Build ([datetime]::UtcNow)
}

function Get-StudioRecordNames([string]$Directory) {
    $names=@{}
    foreach ($file in [IO.DirectoryInfo]::new($Directory).GetFileSystemInfos('*.json')) {
        if ($file.Attributes -band ([IO.FileAttributes]::ReparsePoint -bor [IO.FileAttributes]::Directory -bor [IO.FileAttributes]::Hidden)) {
            throw 'Unexpected central inventory entry'
        }
        $names.Add($file.Name,$true)
    }
    $names
}

function Read-StudioValidationRecords($Config,$Plan=$null) {
    $relay=Join-Path (Split-Path -Parent $Config.adapter_path) 'Invoke-ManagerCommand.ps1'
    $argsList=@('-NoProfile','-NonInteractive','-ExecutionPolicy','RemoteSigned','-File',$relay,
        '-ManagerPath',$Config.manager_path,'-ExpectedManagerHash',$Config.manager_sha256,'-QueuePath',$Config.queue_path)
    if ($null -ne $Plan) {
        # This is a live-owner conditional claim under the canonical manager's
        # lock. The private manifest is the same one used to compute the hash.
        $argsList+=@('-Action','ConditionalClaim','-Mode','Live','-TransportOwner',$Config.owner,
            '-Generation',$Config.generation,'-ActorProjectRoom','PR Messaging Dispatcher','-ActorTaskId',$Config.dispatcher_task_id,
            '-ClientConfigPath',$Config.client_path,'-ManifestDirectory',$Config.manifest_directory,
            '-MessageId',$Plan.MessageId,'-AttemptId',$Plan.AttemptId,'-ExpectedHash',$Plan.ExpectedHash,
            '-ExpectedVersion',$Plan.ExpectedVersion,'-ExpectedConfigHash',$Plan.ExpectedConfigHash)
        $response=Invoke-LtProcess $Config.powershell_path $argsList 120
        if ($response.timed_out -isnot [bool] -or $response.timed_out -or $response.exit_code -isnot [int] -or
            $response.exit_code -ne 0 -or $response.stdout -cnotmatch '^\s*\{') {
            throw 'Uncertain validation claim. Preserve guard and reconcile'
        }
        return ($response.stdout | ConvertFrom-Json -ErrorAction Stop)
    }
    # List can suppress an enumeration error. Compare both file listings and
    # every returned ID. Never restrict the snapshot to the target machine.
    $folder=Join-Path $Config.queue_path 'records'
    $before=Get-StudioRecordNames $folder
    $response=Invoke-LtProcess $Config.powershell_path ($argsList+@('-Action','List')) 60
    if ($response.timed_out -isnot [bool] -or $response.timed_out -or $response.exit_code -isnot [int] -or
        $response.exit_code -ne 0 -or $response.stdout -cnotmatch '^\s*\[') {
        throw 'Central inventory unavailable'
    }
    $after=Get-StudioRecordNames $folder
    $records=$response.stdout | ConvertFrom-Json -ErrorAction Stop
    foreach ($item in $records) {
        if ($item.message_id -isnot [string]) { throw 'Missing record identity' }
        Assert-LtId $item.message_id
        $name=$item.message_id+'.json'
        if (!$before.ContainsKey($name) -or !$after.ContainsKey($name)) { throw 'Duplicate or changed central inventory' }
        $before.Remove($name)
        $after.Remove($name)
    }
    if (!$records -or $before.Count -or $after.Count) { throw 'Incomplete central inventory' }
    foreach ($item in $records) { $item }
}

function Read-StudioValidationOwner($Config) {
    Read-LtJson (Get-LtTransportOwnerPath $Config.queue_path $Config.expected_machine)
}

function Read-StudioValidationClaim($Plan,$Config) {
    if ((Get-FileHash -LiteralPath $Config.manager_path).Hash -ine $Config.manager_sha256) { throw 'ManagerReleaseMismatch' }
    & $Config.manager_path -Action Get -MessageId $Plan.MessageId -QueuePath $Config.queue_path | ConvertFrom-Json -ErrorAction Stop
}

function Submit-StudioValidation($Context,$Plan,$Config,$Record,$Desktop,$Arguments) {
    # The installed 0.4.13 adapter cannot select the observed endpoint.
    # Keep the single-use marker and final checks inside the isolated worker.
    Assert-StudioValidationLaunch $Context $Config
    $localActivation=$Context.Permit.scope -ceq 'SingleSyntheticWithActivation'
    if ($Context.TaskId -cne $Record.destination.task_id -or !(Test-LtPinnedDestination $Config $Record.destination) -or
        $Plan.MessageId -cne $Context.Permit.message_id -or $Record.message_id -cne $Plan.MessageId -or
        $Record.dispatch_id -cne $Plan.MessageId -or $Record.state -cne 'Delivery Attempted' -or
        $Record.receipt -or $Record.result -or $Record.administrative_closure -or $Record.attempts.Count -ne 1 -or
        $Record.attempts[0].outcome -cne 'Pending' -or (Get-LtPayloadHash $Record) -cne $Context.Permit.payload_hash -or
        $Record.payload_hash -cne $Context.Permit.payload_hash -or $Plan.AttemptId -cne $Record.attempts[0].attempt_id -or
        $Plan.RecipientProof -cnotmatch '^[a-f0-9]{64}\z' -or $Config.state_directory -cne $Context.Directory -or
        (Get-LtVersion $Arguments) -cne (Get-LtVersion @(Get-PrValidationArguments $Record -LocalActivation:$localActivation))) {
        throw 'Unverified validation submission'
    }
    if ($localActivation) {
        if (![object]::ReferenceEquals($Desktop.context,$Context) -or
            (Get-PrValidationLocalProof $Context.Permit $Desktop $Config $Record $Plan) -cne $Plan.RecipientProof) {
            throw 'Unverified local validation submission'
        }
        # Verification can take seconds. A receipt or a change of ownership
        # during that interval invalidates the planned queue command.
        if ((Get-StudioValidationTime $Context.Permit) -le 35000) { throw 'InsufficientBudget' }
        $owner=Read-StudioValidationOwner $Context.Config
        if ((Get-LtVersion $owner) -cne $Plan.OwnerVersion) { throw 'SubmissionOwnerChanged' }
        $current=Read-StudioValidationClaim $Plan $Config
        if ((Get-LtVersion $current) -cne (Get-LtVersion $Record)) { throw 'SubmissionClaimChanged' }
        Assert-PrActivationSession
    } else {
        $binding=$Desktop.binding
        if (!$binding -or $binding.allow_open -isnot [bool] -or $binding.allow_open -or $binding.closed -or $binding.opened -or
            $binding.endpoint.session_id -cne $Desktop.session_id -or $binding.target.task_id -cne $Context.TaskId -or
            $binding.target.project_id -cne $Context.Permit.project_id -or $binding.target.workspace -cne 'C:\Codex\Wiki Files' -or
            $binding.target.machine -cne 'WESSTUDIO' -or $binding.target.project_room -cne 'Jean Wright') {
            throw 'Unverified validation submission'
        }
        Assert-PrDesktopConnection $binding
    }
    Assert-StudioValidationPermit $Context.Permit $Context.Build ([datetime]::UtcNow)
    if ((Get-StudioValidationTime $Context.Permit) -le 10000) { throw 'InsufficientBudget' }
    New-PrValidationMarker $Plan $Config $Record $Arguments
    $started=[DateTime]::UtcNow.ToString('o')
    $response=Invoke-LtProcess $Config.cli_path $Arguments 10
    $response | Add-Member -NotePropertyName started_at_utc -NotePropertyValue $started
    $response
}

function Read-StudioValidationInventory($Context) {
    $cfg=$Context.Config
    $base=Split-Path -Parent $cfg.client_path
    $client=Read-LtJson $cfg.client_path
    $spool=Join-Path $base 'spool'
    if ($client.spool_path -ine $spool) { throw 'Wrong local spool binding' }
    # Enumerate the locked profile's parent even when the spool has not
    # been created. An inaccessible parent or a malformed child is fatal.
    $items=@([IO.DirectoryInfo]::new($base).GetFileSystemInfos() | Where-Object Name -EQ 'spool')
    $pending=@(if ($items.Count) {
        if ($items.Count -ne 1 -or $items[0] -isnot [IO.DirectoryInfo] -or
            $items[0].Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unknown spool location' }
        foreach ($file in $items[0].GetFileSystemInfos()) {
            if ($file -isnot [IO.FileInfo] -or $file.Extension -ine '.json') { throw 'Unrecognized spool item' }
            Open-PrStudioFile $file.FullName $Context.Locks
            $row=Read-LtJson $file.FullName
            if ($file.Name -cne ($row.message_id+'.json') -or !$row.payload_hash) { throw 'Incomplete spool identity' }
            $row
        }
    })
    $state=$cfg.state_directory
    $journal=Read-LtJson "$state\journal.json"
    $markers=@(foreach ($file in Get-ChildItem -LiteralPath "$state\submissions" -Force -ErrorAction Stop) {
        Open-PrStudioFile $file.FullName $Context.Locks
        $marker=Read-LtJson $file.FullName
        if ($marker.arguments -isnot [array] -or $marker.arguments.Count -lt 5 -or
            $marker.arguments[2] -eq $Context.TaskId -or $marker.arguments[4] -match [regex]::Escape($Context.PayloadHash)) {
            throw 'Incomplete or conflicting notification history'
        }
        $marker
    })
    $last=Read-LtJson "$state\last-cli-result.json"
    if ($last.thread_id -eq $Context.TaskId) { throw 'Prior recipient CLI result' }
    $set=Get-PrValidationManifestSet $cfg.manifest_directory 'jean-wright.json' $Context.CandidatePath -PendingHash 'E38C5891B743FF8BECC8CD2383EF3FDE6A1C8B139932D6982BA7CD0DDC19A605' -CandidateHash $Context.Permit.manifest_sha256
    $records=@(Read-StudioValidationRecords $cfg)
    $owner=Read-StudioValidationOwner $cfg
    [pscustomobject]@{
        Client=$client;Set=$set;Owner=$owner
        Evidence=[pscustomobject]@{
            used=$false;records=$records;journal=$journal.entries;holds=$Context.Review.Holds
            markers=$markers;results=@($last);spool=$pending
        }
    }
}

function Assert-StudioValidationBinding($Context) {
    $cfg=$Context.Config
    $pins=$Context.Pins
    Assert-StudioValidationPermit $Context.Permit $Context.Build ([datetime]::UtcNow)
    $null=Read-StudioDisabledXml $Context.Folder $cfg.expected_sid $pins '0.4.13'
    $report=Get-PrStudioEvidence -DispatcherReview
    if ($report.Digest -cne '7975F9306F799AE2B3D90186639F2294AFD3D81FB489B92ECF8F80D1134A66C5' -or
        $report.TaskEnabled -ne $false -or $report.Release -cne '0.4.13' -or $report.JeanWorkerPin -ne $false -or
        !$report.InstalledMatch -or !$report.ProcedureReady -or !$report.ManagerPinMatch -or $report.MarkerCount -ne 9 -or
        $report.JournalCount -ne 22 -or $report.Holds -isnot [array] -or $report.Holds.Count) { throw 'WESSTUDIO baseline drift' }
    $Context.Review=$report
}

function Invoke-StudioValidationWorker([string]$Build,[string]$AuthorizationHash) {
    $ErrorActionPreference='Stop'
    $root='C:\Codex\Wiki Files\tools\pr-messaging'
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $sid=$identity.User.Value
    $local='C:\Users\wesbr\AppData\Local'
    if ($Build -cnotmatch '^[A-F0-9]{64}\z' -or $AuthorizationHash -cnotmatch '^[A-F0-9]{64}\z' -or
        [Environment]::MachineName -cne 'WESSTUDIO' -or $env:COMPUTERNAME -cne 'WESSTUDIO' -or
        $identity.Name -ine 'WESSTUDIO\wesbr' -or $env:CODEX_THREAD_ID -cne '01a06337-1b59-7dc2-9586-6660eb7b5da7' -or
        [Environment]::GetFolderPath('LocalApplicationData') -ine $local -or
        [Security.Principal.WindowsPrincipal]::new($identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
        $PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or ![Environment]::Is64BitProcess -or
        (Get-Location).Path -ine 'C:\Codex\Wiki Files' -or $PSScriptRoot -ine "$root\release") {
        throw 'Expected separately authorized WESSTUDIO Dispatcher in Windows PowerShell 5.1'
    }
    $locks=[pscustomobject]@{Handles=[Collections.Generic.List[IO.FileStream]]::new();Checked=@{};Sid=$sid}
    try {
        if ((Get-StudioValidationBuild $root $locks) -cne $Build) { throw 'Worker source mismatch' }
        . "$root\low-token\Common.ps1"
        . "$root\low-token\Canary.Guards.ps1"
        . "$root\low-token\Process.ps1"
        . "$root\StudioEvidence.ps1"
        . "$root\release\RoomReviewCopy.ps1"
        . "$root\release\StudioValidationScope.ps1"
        . "$root\release\RoomValidationAck.ps1"
        foreach ($part in 'DesktopProject','DesktopHost','DesktopProxy','DesktopBinding','DesktopMetadata','RecipientObserver','RecipientReadiness','DispatchReadiness','LocalActivationHost','QueuedActivation','RoomValidationActivation') {
            . "$root\release\$part.ps1"
        }
        . "$root\release\RoomValidationCli.ps1"
        . "$root\release\RoomValidationWorker.ps1"
        . "$root\release\Preview-StudioUpgrade.ps1"
        . "$root\release\Install-StudioSideBySide.ps1"
        . "$root\release\Set-StudioDisabledTask.ps1"
        $auth="$local\BYH-JeanValidation-$AuthorizationHash.json"
        Open-PrStudioFile $auth $locks
        if ((Get-FileHash -LiteralPath $auth).Hash -cne $AuthorizationHash) { throw 'Wrong authorization digest' }
        $permit=Read-LtJson $auth
        Assert-StudioValidationPermit $permit $Build ([datetime]::UtcNow)
        $pins=Get-StudioInstallPins
        $base="$local\BuyYourHome\PRMessaging"
        $state="$base\low-token\production"
        $release="$base\low-token\releases\0.4.13"
        $candidate="$local\BYH-JeanReview-a6df0e5ef0a74e9c91047a0271519698\jean-wright.json"
        if ($permit.scope -ceq 'SingleSyntheticWithActivation') {
            $candidate="$local\BYH-RoomReview-$($permit.manifest_sha256.ToLowerInvariant())\manifest.json"
            Assert-PrReviewAccess ([IO.Path]::GetDirectoryName($candidate)) $sid $true
            Assert-PrReviewAccess $candidate $sid $false
        } else {
            throw 'Historical Jean validation spent. Preserve the original submission.'
        }
        $dir="$local\BYH-RoomValidation-$(Get-LtSha256 $permit.message_id)"
        if (Test-Path -LiteralPath $dir) { throw 'Prior validation state. Reconcile before any further action' }
        foreach ($item in Get-ChildItem -LiteralPath "$base\low-token\releases" -Filter '*.upgrade.lock' -Force) {
            Open-PrStudioFile $item.FullName $locks
        }
        foreach ($path in "$state\worker.lock","$state\journal.json","$state\last-cli-result.json",
                "$base\client.json","$release\low-token\config.json",$candidate,
                "$release\Message-Integrity.ps1","C:\Users\wesbr\.codex\skills\jean-wright\SKILL.md",
                "C:\Users\wesbr\.codex\skills\create-pr\SKILL.md") {
            Open-PrStudioFile $path $locks
        }
        foreach ($name in Get-StudioInstallFiles) { Open-PrStudioFile "$release\$name" $locks }
        if ((Get-StudioInstallSource $root $locks) -cne $pins.source.inventory -or
            (Get-FileHash -LiteralPath "$release\low-token\config.json").Hash -cne $pins.candidate_config -or
            (Get-FileHash -LiteralPath $candidate).Hash -cne $permit.manifest_sha256 -or
            [IO.FileInfo]::new($candidate).Length -ne 1621) { throw 'Release or candidate mismatch' }
        $cfg=Read-LtJson "$release\low-token\config.json"
        Open-PrStudioFile $cfg.manager_path $locks
        # Verify the immutable installed baseline separately from the private adapter.
        if ($cfg.cli_sha256 -cne $pins.cli -or
            $cfg.cli_path -cne 'C:\Program Files\WindowsApps\OpenAI.Codex_26.1218.6710.0_x64__2p2nqsd0c76g0\app\resources\codex.exe') {
            throw 'Installed CLI configuration changed'
        }
        $registered=Get-PrValidationCliRegistration
        if ($registered.App.PackageFullName -cne $permit.cli_package) { throw 'Validation Store package drift' }
        Open-PrStudioFile $registered.Path $locks
        $cliFile=$locks.Handles[$locks.Handles.Count-1]
        $cli=Get-PrValidationCliEvidence
        Assert-PrValidationCliMatch $permit $cli
        if ($registered.Path -cne $cli.path) { throw 'Validation CLI changed before lock' }
        $scheduler=New-Object -ComObject Schedule.Service
        $scheduler.Connect()
        $context=[pscustomobject]@{
            Config=$cfg;Pins=$pins;Permit=$permit;Build=$Build;Folder=$scheduler.GetFolder('\');Review=$null;Locks=$locks
            TaskId='019e8e54-f8c3-7233-88dd-e1dffd79c9a6';CandidatePath=$candidate;Directory=$dir
            MessageId=$permit.message_id;PayloadHash=$permit.payload_hash;ExpectedVersion=$permit.expected_version
            Client=$null;ManifestCount=0;Cli=$cli;CliFile=$cliFile
        }
        $operations=@{
            RemainingMilliseconds={ Get-StudioValidationTime $context.Permit }
            ConnectDesktop={ param($privateConfig) Connect-StudioValidationDesktop $context $privateConfig }
            SelectScope={
                param($snapshot)
                $privateInput=Copy-PrValidationCliConfig $context.Config $context.Permit $context.Cli
                Get-StudioValidationScope $privateInput $snapshot.Client $snapshot.Set.Manifests $snapshot.Evidence.records $snapshot.Evidence.journal $context.MessageId $context.PayloadHash
            }
            ReadInventory={ Read-StudioValidationInventory $context }
            VerifyBinding={ Assert-StudioValidationBinding $context }
            Claim={
                param($plan,$privateConfig)
                Assert-StudioValidationLaunch $context $privateConfig
                Read-StudioValidationRecords $privateConfig $plan
            }
            ReadClaim={ param($plan,$privateConfig) Read-StudioValidationClaim $plan $privateConfig }
            ReadOwner={ Read-StudioValidationOwner $context.Config }
            Submit={
                param($plan,$privateConfig,$row,$link,$arguments)
                Submit-StudioValidation $context $plan $privateConfig $row $link $arguments
            }
        }
        Invoke-PrIsolatedValidation -Run $context @operations
    } finally { foreach ($handle in $locks.Handles) { $handle.Dispose() } }
}

if ($MyInvocation.InvocationName -ne '.') {
    $ErrorActionPreference='Stop'
    if ($InspectCli -and ($Execute -or $PSBoundParameters.ContainsKey('ExpectedAuthorization'))) {
        throw 'Static inspection cannot be combined with execution or authorization'
    }
    if ($Execute) {
        Invoke-StudioValidationWorker $ExpectedBuild $ExpectedAuthorization | ConvertTo-Json -Compress
    } else {
        $locks=[pscustomobject]@{Handles=[Collections.Generic.List[IO.FileStream]]::new()}
        try {
            $build=Get-StudioValidationBuild (Split-Path -Parent $PSScriptRoot) $locks
            if ($InspectCli) {
                if ($ExpectedBuild -cne $build -or $PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or ![Environment]::Is64BitProcess) {
                    throw 'Static inspection requires the reviewed build and 64-bit Windows PowerShell 5.1'
                }
                . "$PSScriptRoot\RoomValidationCli.ps1"
                [pscustomobject]@{
                    scope='StaticCliOnly';machine=[Environment]::MachineName;build=$build;cli=Get-PrValidationCliEvidence
                    approved=$false;queue_access=$false;cli_executed=$false
                } | ConvertTo-Json -Compress
            } else {
                [pscustomobject]@{scope='SourceOnly';build=$build;approved=$false;queue_access=$false} | ConvertTo-Json -Compress
            }
        } finally { foreach ($handle in $locks.Handles) { $handle.Dispose() } }
    }
}
