# Development release 0.2.0. No production activation in this package.
. "$PSScriptRoot\..\Message-Integrity.ps1"
function Get-LtSha256([string]$Text) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)))).Replace('-', '').ToLowerInvariant() }
    finally { $sha.Dispose() }
}
function Get-LtPayloadHash($Record) {
    $c = [ordered]@{message_type=[string]$Record.message_type;parent_message_id=[string]$Record.parent_message_id;source=$Record.source;destination=$Record.destination;authorization=$Record.authorization;references=$Record.references;payload=$Record.payload}
    Get-LtSha256 ($c | ConvertTo-Json -Depth 30 -Compress)
}
function Get-LtVersion($Record) { Get-LtSha256 ($Record | ConvertTo-Json -Depth 30 -Compress) }
function Read-LtJson([string]$Path) { Get-Content -LiteralPath $Path -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop }
function Write-LtJson([string]$Path, $Value) {
    $dir = Split-Path -Parent $Path
    if (!(Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $tmp = Join-Path $dir ('.' + [guid]::NewGuid().ToString('N') + '.tmp')
    $bytes = [Text.UTF8Encoding]::new($false).GetBytes(($Value | ConvertTo-Json -Depth 30))
    $stream = [IO.File]::Open($tmp, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try { $stream.Write($bytes,0,$bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
    # File.Replace requests SMB rights that are not available to the restricted
    # transport accounts. A same-directory forced move preserves the atomic
    # publication pattern used by the canonical queue manager.
    Move-Item -LiteralPath $tmp -Destination $Path -Force
}
function Assert-LtId([string]$Id) {
    if ([string]::IsNullOrWhiteSpace($Id) -or $Id -cnotmatch '^[A-Za-z0-9][A-Za-z0-9._-]{2,127}$') { throw 'InvalidOrBlankMessageId' }
}
function Assert-LtUuid([string]$Id) {
    if ($Id -cnotmatch '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') { throw 'InvalidTaskUuid' }
}
function Get-LtTransportOwnerPath([string]$QueuePath,[string]$Machine=$env:COMPUTERNAME) {
    if ([string]::IsNullOrWhiteSpace($Machine) -or $Machine -cnotmatch '^[A-Za-z0-9-]{1,63}$') { throw 'InvalidOwnerMachine' }
    Join-Path (Join-Path $QueuePath '.transport-owners') ($Machine.ToUpperInvariant()+'.json')
}
function Get-LtSubmissionMarkerPath([string]$StateDirectory,[string]$MessageId,[string]$AttemptId) {
    Assert-LtId $MessageId
    Assert-LtId $AttemptId
    Join-Path (Join-Path $StateDirectory 'submissions') ($MessageId+'--'+$AttemptId+'.json')
}
function Test-LtPinnedDestination($Config,$Destination) {
    @($Config.destinations|Where-Object {$_.project_room -ceq $Destination.project_room -and $_.task_id -ceq $Destination.task_id -and $_.machine -ceq $Destination.machine}).Count -eq 1
}
function Test-LtActiveEmbeddedFallbackException([string]$Machine,[string]$AutomationId,[bool]$ExplicitlyAllowed) {
    $ExplicitlyAllowed -and $Machine -ceq 'OFFICEASSIST' -and $AutomationId -ceq 'officeassist-morning-email-summary-and-instruction-monitor'
}
function Assert-LtUnder([string]$Path,[string]$Root) {
    $p = [IO.Path]::GetFullPath($Path); $r = [IO.Path]::GetFullPath($Root).TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
    if (!$p.StartsWith($r,[StringComparison]::OrdinalIgnoreCase)) { throw 'PathOutsideFixture' }
    $walk=$p
    while($walk -and $walk.Length -ge $r.TrimEnd('\','/').Length){
        if(Test-Path -LiteralPath $walk){if((Get-Item -LiteralPath $walk -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'ReparsePointForbidden'}}
        $walk=Split-Path -Parent $walk
    }
}

# Trust the protected config's independent digest. Hash and parse the same
# bytes, including when the manager repeats this read under the queue lock.
function Assert-LtManifestSchema($Manifest) {
    $v=$Manifest.schema_version
    if(($v -isnot [int] -and $v -isnot [long]) -or $v -ne 2){throw 'UnsupportedManifestSchema'}
}
function Get-LtManifestSnapshot([string]$Directory,[string]$Expected,[string]$CopyTo) {
    if($Expected -cnotmatch '^[a-f0-9]{64}$'){throw 'ManifestPinRequired'}
    $names=[string[]]@(Get-ChildItem -LiteralPath $Directory -Force -ErrorAction Stop | ForEach-Object {
        if($_.PSIsContainer -or $_.Attributes -band 1024 -or $_.Name -cnotmatch '^[a-z0-9][a-z0-9-]*\.json$'){
            throw 'UnexpectedManifestEntry'
        }
        $_.Name
    })
    if(!$names.Count){throw 'EmptyManifestSet'}
    [Array]::Sort($names,[StringComparer]::Ordinal)
    $parts=@()
    $raw=[ordered]@{}
    foreach($name in $names){
        $bytes=[IO.File]::ReadAllBytes((Join-Path $Directory $name))
        $hash=[Security.Cryptography.SHA256]::Create()
        try{$parts+=($name+':'+[BitConverter]::ToString($hash.ComputeHash($bytes)).Replace('-',''))}
        finally{$hash.Dispose()}
        $raw[$name]=$bytes
    }
    if((Get-LtSha256 ($parts -join [char]10)) -cne $Expected){throw 'ManifestSetMismatch'}
    $rooms=@{}
    $records=foreach($name in $names){
        $json=[Text.UTF8Encoding]::new($false,$true).GetString($raw[$name]).TrimStart([char]0xfeff)
        if(!$json.TrimStart().StartsWith('{')){throw 'InvalidManifestObject'}
        $item=$json|ConvertFrom-Json -ErrorAction Stop
        Assert-LtManifestSchema $item
        if([string]::IsNullOrWhiteSpace($item.project_room) -or $rooms.ContainsKey($item.project_room)){throw 'ManifestRoomConflict'}
        $rooms[$item.project_room]=$true
        $item
    }
    if($CopyTo){
        New-Item -ItemType Directory -Path $CopyTo -ErrorAction Stop|Out-Null
        foreach($name in $names){[IO.File]::WriteAllBytes((Join-Path $CopyTo $name),$raw[$name])}
    }
    $records
}

function Read-LtPinnedManifests($Config,[string]$Package) {
    $id=[string]$Config.manifest_set_sha256
    if($id -cnotmatch '^[a-f0-9]{64}$'){throw 'ManifestPinRequired'}
    $root=Split-Path -Parent ([IO.Path]::GetFullPath($Package))
    $directory=Join-Path $root ('manifests\'+$id)
    if($Config.manifest_directory -cne $directory){throw 'ManifestDirectoryMismatch'}
    Assert-LtUnder $directory $root
    Get-LtManifestSnapshot $directory $id
}

function Install-LtManifestSnapshot($Config,[string]$Package,[string]$Source,[string]$Expected) {
    if($Expected -cnotmatch '^[a-f0-9]{64}$'){throw 'ManifestPinRequired'}
    $root=Split-Path -Parent ([IO.Path]::GetFullPath($Package))
    $parent=Join-Path $root 'manifests'
    $directory=Join-Path $parent $Expected
    Assert-LtUnder $directory $root
    if(!(Test-Path -LiteralPath $parent)){New-Item -ItemType Directory -Path $parent|Out-Null}
    if(!(Test-Path -LiteralPath $directory)){
        Get-LtManifestSnapshot $Source $Expected $directory|Out-Null
    }
    $Config.manifest_directory=$directory
    if($Config -is [Collections.IDictionary]){$Config['manifest_set_sha256']=$Expected}
    else{$Config|Add-Member manifest_set_sha256 $Expected -Force}
    $set=@(Read-LtPinnedManifests $Config $Package)
    foreach($dest in $Config.destinations){
        if(@($set|Where-Object {$_.project_room -ceq $dest.project_room -and $_.task_id -ceq $dest.task_id -and $_.execution_machine -ceq $dest.machine}).Count -ne 1){
            throw 'ManifestPinnedDestinationMismatch'
        }
    }
}


function Assert-LtInstalledMedia([string]$Root,$Files){
    if($Files.Count -ne 15){throw 'IncompleteReleaseMap'}
    foreach($path in $Files.Keys){
        $copy=Join-Path $Root $path
        Assert-LtUnder $copy $Root
        Assert-TrustedPath $copy
        if((Get-FileHash -LiteralPath $copy).Hash -cne $Files[$path]){throw "InstalledReleaseMismatch $path"}
    }
    foreach($dir in 'low-token','manager-bundle'){
        foreach($file in Get-ChildItem -LiteralPath (Join-Path $Root $dir) -Recurse -Force -File){
            if($file.Extension -in @('.ps1','.vbs') -and !$Files.ContainsKey($file.FullName.Substring($Root.Length+1))){
                throw 'UnexpectedReleaseCode'
            }
        }
    }
}

function Update-LtManifestSnapshot($Path,$ConfigHash,$Source,$Expected){
    if((Get-FileHash -LiteralPath $Path).Hash -ine $ConfigHash){throw 'RefreshConfigChanged'}
    $config=Read-LtJson $Path
    $package=Split-Path -Parent $Path
    Read-LtPinnedManifests $config $package|Out-Null
    Install-LtManifestSnapshot $config $package $Source $Expected
    $temp=Join-Path $package ([guid]::NewGuid().ToString('N')+'.tmp')
    Write-LtJson $temp $config
    $next=(Get-FileHash -LiteralPath $temp).Hash
    if((Get-FileHash -LiteralPath $Path).Hash -ine $ConfigHash){throw 'RefreshConfigChanged'}
    [IO.File]::Replace($temp,$Path,($temp+'.previous'))
    if((Get-FileHash -LiteralPath $Path).Hash -ine $next){throw 'RefreshPostWriteMismatch'}
    Read-LtPinnedManifests (Read-LtJson $Path) $package|Out-Null
    [pscustomobject]@{status='ManifestSetUpdated';manifest_set_sha256=$Expected;config_sha256=$next}
}

function Get-LtPackageHash([string]$Directory) {
    $parts=@(Get-ChildItem -LiteralPath $Directory -File|Where-Object {$_.Extension -in @('.ps1','.vbs')}|Sort-Object Name|ForEach-Object{$_.Name+':'+(Get-FileHash -LiteralPath $_.FullName).Hash})
    $parts+=@('Message-Integrity.ps1:'+(Get-FileHash -LiteralPath (Join-Path $Directory '..\Message-Integrity.ps1')).Hash)
    $bundle=Join-Path $Directory '..\manager-bundle'
    if(Test-Path -LiteralPath $bundle){$parts+=@('manager-bundle:'+(Get-LtManagerBundleHash $bundle))}
    Get-LtSha256 ($parts -join "`n")
}
function Get-LtManagerBundleHash([string]$Directory) {
    $root=[IO.Path]::GetFullPath($Directory)
    $parts=@()
    foreach($relative in @('Manage-ProjectRoomMessage.ps1','Message-Integrity.ps1','low-token\Common.ps1','low-token\Canary.Guards.ps1','low-token\Manager.Extensions.ps1','low-token\installer\CliReview.ps1')){
        $path=Join-Path $root $relative
        if(!(Test-Path -LiteralPath $path -PathType Leaf)){throw 'ManagerDependencyMissing'}
        $walk=$path
        while($walk.Length -ge $root.Length){
            if((Get-Item -LiteralPath $walk -Force).Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'ManagerDependencyReparsePoint'}
            $walk=Split-Path -Parent $walk
        }
        $parts+=@($relative+':'+(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash)
    }
    Get-LtSha256 ($parts -join "`n")
}
function Assert-LtManagerBundle($Config,[string]$Package) {
    $bundle=[IO.Path]::GetFullPath((Join-Path $Package '..\manager-bundle'))
    $expected=Join-Path $bundle 'Manage-ProjectRoomMessage.ps1'
    if([string]$Config.manager_path -cne $expected -or [string]$Config.manager_bundle_sha256 -cnotmatch '^[0-9a-f]{64}$'){throw 'ManagerBundleIdentityMismatch'}
    if((Get-LtManagerBundleHash $bundle) -cne $Config.manager_bundle_sha256){throw 'ManagerDependencyMismatch'}
}
function Install-LtManagerBundle([string]$Source,[string]$ReleaseRoot) {
    $bundle=Join-Path $ReleaseRoot 'manager-bundle'
    New-Item -ItemType Directory -Path (Join-Path $bundle 'low-token\installer') -Force|Out-Null
    foreach($relative in @('Manage-ProjectRoomMessage.ps1','Message-Integrity.ps1','low-token\Common.ps1','low-token\Canary.Guards.ps1','low-token\Manager.Extensions.ps1','low-token\installer\CliReview.ps1')){
        Copy-Item -LiteralPath (Join-Path $Source $relative) -Destination (Join-Path $bundle $relative) -Force
    }
    [pscustomobject]@{path=[IO.Path]::GetFullPath((Join-Path $bundle 'Manage-ProjectRoomMessage.ps1'));sha256=Get-LtManagerBundleHash $bundle}
}
function Test-LtActionMatch($Actual,$Expected) {
    if(@($Actual).Count -ne 1 -or @($Expected).Count -ne 1){return $false}
    $a=@($Actual)[0];$b=@($Expected)[0]
    return (![string]::IsNullOrWhiteSpace($b.Execute) -and ![string]::IsNullOrWhiteSpace($b.Arguments) -and
        $a.Execute -ieq $b.Execute -and $a.Arguments -ceq $b.Arguments -and
        [string]$a.WorkingDirectory -ceq [string]$b.WorkingDirectory)
}
function Assert-LtDisabledAction($Name,$Expected) {
    $actual=Get-ScheduledTask -TaskName $Name -ErrorAction Stop
    if(@($actual).Count -ne 1 -or $actual.Settings.Enabled -isnot [bool] -or $actual.Settings.Enabled -or
        [string]$actual.State -cne 'Disabled'){throw 'LiveTaskNotDisabled'}
    if(!(Test-LtActionMatch $actual.Actions $Expected)){throw 'LiveTaskActionMismatch'}
}
function Restore-LtDisabledAction($Name,$Expected,$Cause) {
    try{
        Disable-ScheduledTask -TaskName $Name -ErrorAction Stop|Out-Null
        Set-ScheduledTask -TaskName $Name -Action $Expected -ErrorAction Stop|Out-Null
        Disable-ScheduledTask -TaskName $Name -ErrorAction Stop|Out-Null
        Assert-LtDisabledAction $Name $Expected
    }catch{throw ("TaskRestorationFailed: "+$_.Exception.Message+"; original failure: "+$Cause)}
}
function Get-LtVerifiedPreviousPackage([string]$ConfigPath,$Current) {
    $previous=Read-LtJson $ConfigPath
    $package=Split-Path -Parent ([IO.Path]::GetFullPath($ConfigPath))
    if(!$previous.manager_bundle_sha256){throw 'PreviousPackageNotBundled'}
    foreach($field in @('owner','generation','expected_machine','expected_sid','dispatcher_task_id','state_directory','queue_path','client_path','manifest_set_sha256')){
        if([string]$previous.$field -cne [string]$Current.$field){throw 'PreviousPackageIdentityMismatch'}
    }
    if(($previous.destinations|ConvertTo-Json -Depth 12 -Compress) -cne ($Current.destinations|ConvertTo-Json -Depth 12 -Compress)){throw 'PreviousPackagePinsMismatch'}
    Assert-LtManagerBundle $previous $package
    Read-LtPinnedManifests $previous $package|Out-Null
    if((Get-LtPackageHash $package) -cne $previous.package_sha256 -or (Get-FileHash -LiteralPath $previous.manager_path).Hash -ine $previous.manager_sha256 -or
        $previous.adapter_path -cne (Join-Path $package 'Invoke-CodexQueueAdapter.ps1') -or (Get-FileHash -LiteralPath $previous.adapter_path).Hash -ine $previous.adapter_sha256){throw 'PreviousPackageHashMismatch'}
    if(!(Test-Path -LiteralPath $previous.cli_path -PathType Leaf)){throw 'CliExecutableMissing'}
    if((Get-FileHash -LiteralPath $previous.cli_path).Hash -ine $previous.cli_sha256){throw 'CliReleaseMismatch'}
    $previous
}
function Assert-LtFixture([string]$Root,[string[]]$Paths) {
    if ([string]::IsNullOrWhiteSpace($Root) -or $Root.StartsWith('\\')) { throw 'FixtureRootRequired' }
    $rootFull = [IO.Path]::GetFullPath($Root)
    Assert-LtUnder $rootFull ([IO.Path]::GetTempPath())
    if (!(Test-Path -LiteralPath (Join-Path $rootFull '.lowtoken-fixture'))) { throw 'FixtureMarkerMissing' }
    foreach ($p in $Paths) { if (![string]::IsNullOrWhiteSpace($p)) { Assert-LtUnder $p $rootFull } }
}
function Get-LtConfigHash($Client,$Manifests) {
    Get-LtSha256 (([ordered]@{client=$Client;manifests=@($Manifests | Sort-Object project_room)} | ConvertTo-Json -Depth 30 -Compress))
}
function Test-LtStageManifest($Manifest,$Registration,[string]$Machine) {
    if(!$Manifest -or !$Registration -or $Manifest.project_room -cne $Registration.project_room -or
        $Manifest.task_id -cne $Registration.task_id -or $Manifest.execution_machine -cne $Machine){return $false}
    $ready=($Manifest.dispatchable -is [bool] -and $Manifest.dispatchable -eq $true -and
        $Manifest.messaging_readiness.status -ceq 'ready')
    $validationReady=($Manifest.dispatchable -is [bool] -and $Manifest.dispatchable -eq $false -and
        $Manifest.messaging_readiness.status -ceq 'validation_ready' -and
        ![string]::IsNullOrWhiteSpace([string]$Manifest.messaging_readiness.validation_message_id))
    return ($ready -or $validationReady)
}
function New-LtValidationEnrollmentConfig($Config,$Client,$Manifests,$Record,[string]$ExpectedMachine,[string]$DispatcherTaskId,[string]$DestinationProjectRoom,[string]$DestinationTaskId,[string]$ValidationMessageId,[string]$ExpectedPayloadHash) {
    Assert-LtUuid $DispatcherTaskId
    Assert-LtUuid $DestinationTaskId
    Assert-LtId $ValidationMessageId
    if([string]::IsNullOrWhiteSpace($DestinationProjectRoom) -or $DestinationTaskId -ceq $DispatcherTaskId){throw 'EnrollmentIdentityInvalid'}
    if($ExpectedPayloadHash -cnotmatch '^[0-9a-f]{64}$'){throw 'EnrollmentPayloadHashInvalid'}
    if(!$Config -or $Config.expected_machine -cne $ExpectedMachine -or $Config.dispatcher_task_id -cne $DispatcherTaskId){throw 'EnrollmentConfigIdentityMismatch'}
    if($Client.machine -cne $ExpectedMachine){throw 'EnrollmentClientMachineMismatch'}

    $registrations=@($Client.registrations|Where-Object {$_.project_room -ceq $DestinationProjectRoom -and $_.task_id -ceq $DestinationTaskId})
    $registrationConflicts=@($Client.registrations|Where-Object {
        ($_.project_room -ceq $DestinationProjectRoom -or $_.task_id -ceq $DestinationTaskId) -and
        !($_.project_room -ceq $DestinationProjectRoom -and $_.task_id -ceq $DestinationTaskId)
    })
    if($registrations.Count -ne 1 -or $registrationConflicts.Count){throw 'EnrollmentRegistrationMismatch'}

    $manifestMatches=@($Manifests|Where-Object {$_.project_room -ceq $DestinationProjectRoom})
    if($manifestMatches.Count -ne 1){throw 'EnrollmentManifestMissingOrDuplicate'}
    $manifest=$manifestMatches[0]
    $manualProperty=$manifest.messaging_readiness.PSObject.Properties['manual_intervention']
    $expectedSkill=if($DestinationProjectRoom -ceq 'Codex Environment'){'codex-environment'}elseif($DestinationProjectRoom -ceq 'Smart House'){'smart-house'}elseif($DestinationProjectRoom -ceq 'House Render'){'house-render'}elseif($DestinationProjectRoom -ceq 'Medicare'){'medicare'}else{throw 'EnrollmentEndpointNotAuthorized'}
    if($manifest.schema_version -ne 2 -or $manifest.skill -cne $expectedSkill -or
        $manifest.task_id -cne $DestinationTaskId -or $manifest.execution_machine -cne $ExpectedMachine -or
        $manifest.dispatchable -isnot [bool] -or $manifest.dispatchable -ne $false -or
        $manifest.messaging_readiness.status -cne 'validation_ready' -or
        $manifest.messaging_readiness.validation_message_id -cne $ValidationMessageId -or
        $manifest.messaging_readiness.dispatcher_task_id -cne $DispatcherTaskId -or
        $manifest.messaging_readiness.dispatcher_automation_id -cne 'pr-messaging-dispatcher' -or
        [string]::IsNullOrWhiteSpace([string]$manifest.messaging_readiness.cross_machine_source) -or
        $manifest.messaging_readiness.cross_machine_source -ceq $ExpectedMachine -or
        !$manualProperty -or $null -ne $manifest.messaging_readiness.manual_intervention){throw 'EnrollmentManifestNotValidationReady'}

    if(!$Record -or $Record.message_id -cne $ValidationMessageId -or $Record.dispatch_id -cne $ValidationMessageId -or
        $Record.payload_hash -cne $ExpectedPayloadHash -or !(Get-PrMessageHashEvidence $Record).valid -or
        $Record.destination.project_room -cne $DestinationProjectRoom -or $Record.destination.task_id -cne $DestinationTaskId -or
        $Record.destination.machine -cne $ExpectedMachine -or $Record.source.machine -cne $manifest.messaging_readiness.cross_machine_source -or
        $Record.authoritative -ne $true -or $Record.state -cne 'Queued' -or [int]$Record.attempt_count -ne 0 -or
        @($Record.attempts).Count -ne 0 -or [int]$Record.max_attempts -ne 1 -or $Record.receipt -or $Record.result){throw 'EnrollmentValidationRecordMismatch'}
    $synthetic=($Record.payload.synthetic_test -is [bool] -and $Record.payload.synthetic_test -eq $true -and
        $Record.authorization.authorized_by -ceq 'Wes' -and
        $Record.authorization.business_action_authorized -is [bool] -and $Record.authorization.business_action_authorized -eq $false -and
        $Record.payload.business_action_authorized -is [bool] -and $Record.payload.business_action_authorized -eq $false -and
        $Record.payload.business_action_performed -is [bool] -and $Record.payload.business_action_performed -eq $false)
    if(!$synthetic -or (Test-LtRecord $Record $Client $Manifests $ExpectedMachine 'Live' '' @($Record)) -cne 'Eligible'){throw 'EnrollmentValidationRecordNotSafe'}

    $destinations=@($Config.destinations)
    $keys=@{}
    foreach($destination in $destinations){
        $key=([string]$destination.project_room)+'|'+([string]$destination.task_id)+'|'+([string]$destination.machine)
        if([string]::IsNullOrWhiteSpace([string]$destination.project_room) -or [string]::IsNullOrWhiteSpace([string]$destination.machine)){throw 'EnrollmentExistingDestinationInvalid'}
        Assert-LtUuid ([string]$destination.task_id)
        if($keys.ContainsKey($key)){throw 'EnrollmentExistingDestinationDuplicate'}
        $keys[$key]=$true
    }
    $exact=@($destinations|Where-Object {$_.project_room -ceq $DestinationProjectRoom -and $_.task_id -ceq $DestinationTaskId -and $_.machine -ceq $ExpectedMachine})
    $conflicts=@($destinations|Where-Object {
        ($_.project_room -ceq $DestinationProjectRoom -or $_.task_id -ceq $DestinationTaskId) -and
        !($_.project_room -ceq $DestinationProjectRoom -and $_.task_id -ceq $DestinationTaskId -and $_.machine -ceq $ExpectedMachine)
    })
    if($exact.Count -gt 1 -or $conflicts.Count){throw 'EnrollmentDestinationConflict'}

    $updated=$Config|ConvertTo-Json -Depth 30|ConvertFrom-Json
    if($exact.Count -eq 0){
        $updated.destinations=@($updated.destinations)+@([pscustomobject]@{project_room=$DestinationProjectRoom;task_id=$DestinationTaskId;machine=$ExpectedMachine})
        $updated.destinations=@($updated.destinations|Sort-Object project_room,task_id,machine)
    }
    return [pscustomobject]@{config=$updated;already_enrolled=($exact.Count -eq 1);manifest=$manifest}
}
function Get-LtIntegrityFingerprint($Record) {
    @(
        [string]$Record.message_id,[string]$Record.updated_at_utc,[string]$Record.payload_hash,[string]$Record.state,
        [string]$Record.attempt_count,[string]$Record.receipt.accepted_at_utc,[string]$Record.receipt.payload_hash,
        [string]$Record.result.completed_at_utc,[string]$Record.result.state,[string]$Record.administrative_closure.closed_at_utc
    ) -join "`n"
}
function Get-LtIntegrityValidityIndex($Records,[string]$CachePath,[string]$Machine,[string]$Sid) {
    $prior=@{}
    if(Test-Path -LiteralPath $CachePath){
        try{
            $saved=Read-LtJson $CachePath
            if($saved.schema_version -eq 1 -and $saved.machine -ceq $Machine -and $saved.sid -ceq $Sid){
                foreach($entry in @($saved.entries)){
                    if(![string]::IsNullOrWhiteSpace([string]$entry.message_id) -and $entry.valid -is [bool]){$prior[[string]$entry.message_id]=$entry}
                }
            }
        }catch{$prior=@{}}
    }
    $validity=@{};$entries=[System.Collections.Generic.List[object]]::new();$hits=0;$calculations=0
    foreach($record in @($Records)){
        $attempts=@($record.attempts)
        $complex=($attempts.Count -gt 0 -or $record.receipt -or $record.result -or $record.state -cne 'Queued' -or $record.administrative_closure)
        if(!$complex){continue}
        $fingerprint=Get-LtIntegrityFingerprint $record
        $cached=$prior[[string]$record.message_id]
        if($cached -and $cached.fingerprint -ceq $fingerprint){$valid=[bool]$cached.valid;$hits++}
        else{$valid=Test-PrMessageHashValid $record;$calculations++}
        $validity[[string]$record.message_id]=$valid
        $entries.Add([pscustomobject]@{message_id=[string]$record.message_id;fingerprint=$fingerprint;valid=$valid})
    }
    Write-LtJson $CachePath ([pscustomobject][ordered]@{schema_version=1;machine=$Machine;sid=$Sid;updated_at_utc=[DateTime]::UtcNow.ToString('o');authoritative=$false;entries=@($entries)})
    [pscustomobject]@{validity=$validity;cache_hits=$hits;calculations=$calculations;entries=$entries.Count}
}
function Test-LtRecordIntegrity($Record,$IntegrityValidity=$null) {
    $id=[string]$Record.message_id
    if($null -ne $IntegrityValidity -and $IntegrityValidity.ContainsKey($id)){return [bool]$IntegrityValidity[$id]}
    $valid=Test-PrMessageHashValid $Record
    if($null -ne $IntegrityValidity){$IntegrityValidity[$id]=$valid}
    return $valid
}
function Get-LtDestinationHoldIndex($Records,$IntegrityValidity=$null) {
    $holds=@{}
    foreach($record in @($Records)){
        $key=[string]$record.destination.task_id
        if([string]::IsNullOrWhiteSpace($key)){continue}
        if(Test-LtDestinationOutstanding $record $IntegrityValidity){
            if(!$holds.ContainsKey($key)){$holds[$key]=[System.Collections.Generic.List[string]]::new()}
            $holds[$key].Add([string]$record.message_id)
        }
    }
    return $holds
}
function Get-LtOrderedCandidates($Records) {
    @($Records|Sort-Object @{Expression='created_at_utc';Descending=$true},@{Expression='message_id';Descending=$true})
}
function Test-LtRecord($Record,$Client,$Manifests,[string]$Machine,[string]$Mode,[string]$MessageId,$AllRecords=@(),$IntegrityValidity=$null,$DestinationHoldIndex=$null) {
    if (!$Record) { return 'MissingTarget' }
    if ($MessageId -and $Record.message_id -cne $MessageId) { return 'WrongTarget' }
    if (!(Test-LtRecordIntegrity $Record $IntegrityValidity)) { return 'HashMismatch' }
    if($Record.administrative_closure.disposition -ceq 'SupersededSyntheticRetired'){
        if(Test-PrAdministrativeClosure $Record){return 'AdministrativelyRetired'}
        return 'InvalidAdministrativeClosure'
    }
    if($Record.administrative_closure.disposition -ceq 'ObsoleteRollbackRetired' -and (Test-PrAdministrativeClosure $Record)){return 'AdministrativelyRetired'}
    try { Assert-LtId $Record.message_id; Assert-LtUuid $Record.destination.task_id; Assert-LtUuid $Record.source.task_id } catch { return 'InvalidIdentity' }
    if ($Record.authoritative -ne $true) { return 'NotAuthoritative' }
    if ($Record.destination.machine -cne $Machine -or $Client.machine -cne $Machine) { return 'MachineMismatch' }
    if ($Record.receipt -or $Record.result) { return 'ReceiptOrResult' }
    if ($Record.state -notin @('Queued','Delivery Ambiguous')) { return 'StateNotEligible' }
    if (@($Record.attempts).Count -ne [int]$Record.attempt_count) { return 'AttemptCountMismatch' }
    if (@($Record.attempts | Where-Object outcome -eq 'Pending').Count) { return 'PendingAttempt' }
    if ([int]$Record.attempt_count -ge [int]$Record.max_attempts -or [int]$Record.max_attempts -lt 1) { return 'AttemptsExhausted' }
    if (@($Record.attempts | Where-Object outcome -ne 'NotDelivered').Count) { return 'SubmissionUnresolved' }
    if ([string]::IsNullOrWhiteSpace($Record.authorization.authorized_by) -or [string]::IsNullOrWhiteSpace($Record.authorization.instruction) -or [string]::IsNullOrWhiteSpace($Record.source.project_room) -or [string]::IsNullOrWhiteSpace($Record.source.machine)) { return 'AuthorizationMissing' }
    $m = @($Manifests | Where-Object project_room -CEQ $Record.destination.project_room)
    if ($m.Count -ne 1) { return 'ManifestMissingOrDuplicate' }
    $m = $m[0]
    if ($m.task_id -cne $Record.destination.task_id) { return 'TaskMismatch' }
    if ($m.execution_machine -cne $Machine) { return 'ManifestMachineMismatch' }
    if ($Record.message_type -cnotin @($m.accepted_message_types)) { return 'MessageTypeNotAccepted' }
    $regs = @($Client.registrations | Where-Object { $_.project_room -ceq $Record.destination.project_room -and $_.task_id -ceq $Record.destination.task_id })
    if ($regs.Count -ne 1) { return 'RegistrationMismatch' }
    $synthetic = ($Record.payload.synthetic_test -is [bool] -and $Record.payload.synthetic_test -eq $true -and $Record.authorization.business_action_authorized -is [bool] -and $Record.authorization.business_action_authorized -eq $false -and $Record.payload.business_action_authorized -is [bool] -and $Record.payload.business_action_authorized -eq $false -and $Record.payload.business_action_performed -is [bool] -and $Record.payload.business_action_performed -eq $false)
    if ($Mode -eq 'Validation') {
        if ([string]::IsNullOrWhiteSpace($MessageId)) { return 'ValidationFilterRequired' }
        if (!$synthetic) { return 'NotExplicitSynthetic' }
        if ($Record.authorization.authorized_by -cne 'Wes') { return 'ValidationAuthorizationMissing' }
        $alreadyReady = ($m.dispatchable -eq $true -and $m.messaging_readiness.status -ceq 'ready')
        if (!$alreadyReady -and $m.messaging_readiness.validation_message_id -cne $MessageId) { return 'ValidationManifestMismatch' }
        if ([int]$Record.max_attempts -ne 1) { return 'ValidationBudgetMustBeOne' }
    }
    $exception = $synthetic -and $m.messaging_readiness.status -ceq 'validation_ready' -and $m.messaging_readiness.validation_message_id -ceq $Record.message_id
    if ($m.dispatchable -ne $true -and !$exception) { return 'NotDispatchable' }
    if($null -ne $DestinationHoldIndex){
        $held=if($DestinationHoldIndex.ContainsKey([string]$Record.destination.task_id)){@($DestinationHoldIndex[[string]$Record.destination.task_id]|Where-Object {$_ -cne $Record.message_id})}else{@()}
        if($held.Count){return 'DestinationOutstanding'}
    }else{
        foreach ($other in @($AllRecords)) {
            if ($other.message_id -cne $Record.message_id -and $other.destination.task_id -ceq $Record.destination.task_id -and (Test-LtDestinationOutstanding $other $IntegrityValidity)) { return 'DestinationOutstanding' }
        }
    }
    if ($Record.attempt_count -gt 0) {
        $last = @($Record.attempts)[-1]
        if (!$last.completed_at_utc) { return 'AttemptMissingCompletion' }
        $delay = if ($Record.attempt_count -eq 1) { 300 } else { 900 }
        if (([DateTime]::UtcNow - [DateTime]::Parse($last.completed_at_utc).ToUniversalTime()).TotalSeconds -lt $delay) { return 'RetryDelay' }
    }
    return 'Eligible'
}
function Test-LtReceipt($Record,[switch]$IntegrityAlreadyValid) {
    $r=$Record.receipt
    if($null -eq $r -or $r.project_room -cne $Record.destination.project_room -or
        $r.task_id -cne $Record.destination.task_id -or $r.machine -cne $Record.destination.machine){return $false}
    try{
        Assert-LtId ([string]$Record.message_id)
        Assert-LtId ([string]$Record.dispatch_id)
        if([string]$Record.payload_hash -cnotmatch '^[0-9a-f]{64}$' -or (!$IntegrityAlreadyValid -and !(Test-PrMessageHashValid $Record))){return $false}
        [void][DateTimeOffset]::Parse([string]$r.accepted_at_utc)
    }catch{return $false}
    $bindingFields=@('message_id','dispatch_id','payload_hash')
    $hasBinding=@($bindingFields|Where-Object {$null -ne $r.PSObject.Properties[$_] -and ![string]::IsNullOrWhiteSpace([string]$r.$_)}).Count -gt 0
    if($hasBinding){
        return ($r.message_id -ceq $Record.message_id -and $r.dispatch_id -ceq $Record.dispatch_id -and $r.payload_hash -ceq $Record.payload_hash)
    }
    # Receipts written before 0.4.7 are bound by their containing canonical
    # record plus the exact destination-authored Accepted event.
    return @($Record.events|Where-Object {
        $_.event -ceq 'Accepted' -and $_.actor.project_room -ceq $Record.destination.project_room -and
        $_.actor.task_id -ceq $Record.destination.task_id -and $_.actor.machine -ceq $Record.destination.machine
    }).Count -eq 1
}
function Test-LtAcceptedNotification($Record,[switch]$IntegrityAlreadyValid) {
    if(!(Test-LtReceipt $Record -IntegrityAlreadyValid:$IntegrityAlreadyValid) -or $Record.result){return $false}
    return $Record.state -in @('Accepted','Processing')
}
function Test-LtCompleted($Record) {
    # Acceptance proves delivery, not completion. Only verified completion releases a slot.
    if (!(Test-LtReceipt $Record) -or $Record.state -cne 'Completed' -or $Record.result.state -cne 'Completed' -or $Record.result.machine -cne $Record.destination.machine) { return $false }
    try {
        $accepted=[DateTimeOffset]::Parse($Record.receipt.accepted_at_utc)
        $completed=[DateTimeOffset]::Parse($Record.result.completed_at_utc)
        return ($completed -ge $accepted)
    } catch { return $false }
}
function Test-LtDestinationOutstanding($Record,$IntegrityValidity=$null) {
    $attempts=@($Record.attempts)
    if (!$attempts.Count -and !$Record.receipt -and !$Record.result -and $Record.state -eq 'Queued') { return $false }
    if (Test-PrAdministrativeClosure $Record) { return $false }
    if (!(Test-LtRecordIntegrity $Record $IntegrityValidity)) { return $true }
    if (Test-PrMessageTerminal $Record -IntegrityAlreadyValid) { return $false }
    if (Test-LtAcceptedNotification $Record -IntegrityAlreadyValid) { return $false }
    if (!$Record.receipt -and !$Record.result -and $Record.state -eq 'Queued' -and $attempts.Count -gt 0 -and !@($attempts | Where-Object outcome -ne 'NotDelivered').Count) { return $false }
    return $true
}
function Test-LtQueueAcknowledgment($Response,[string]$MessageId,[string]$ThreadId,[string]$AttemptId) {
    if ($Response.timed_out -or $Response.exit_code -ne 0) { return $false }
    try {
        $a=$Response.stdout | ConvertFrom-Json -ErrorAction Stop
        Assert-LtUuid $a.queue_message_id
        return ($a.submitted -is [bool] -and $a.submitted -eq $true -and $a.accepted -is [bool] -and $a.accepted -eq $false -and $a.message_id -ceq $MessageId -and $a.thread_id -ceq $ThreadId -and $a.attempt_id -ceq $AttemptId)
    } catch { return $false }
}

# These reservations survive absent central attempts, receipt changes and
# elapsed retry delays. No runtime operation creates or releases a hold.
function Get-LtReservations {
    [pscustomobject]@{message_id='prmsg-email-monitor-invoice-entry-capitalone-6426-statement-20261212-001';attempt_id='lt-785d0632b11d428481c2ba172bf04e4c';task_id='01a03956-fa4f-77c1-9ab7-f709e5f1174e';project_room='Invoice Entry';disposition='claim outcome unknown'}
    [pscustomobject]@{message_id='prmsg-codex-environment-handoff-repair-20261008-doc-scan-001';attempt_id='lt-c6c8cb86d9e64488a05fbb9504ffa46a';task_id='01a07d59-9052-7623-a03c-f2b80b9116e0';project_room='Doc Scan';disposition='submitted, not accepted'}
}
function Test-LtHeld($Holds,$Id,$Attempt,$Task,$Room){
    foreach($h in $Holds){
        if($h.task_id -ieq $Task -or $h.project_room -ieq $Room -or $h.message_id -ieq $Id -or $h.attempt_id -ieq $Attempt){return $true}
    }
    return $false
}
function Assert-LtReservedTransport($Target,$Attempt){
    # Legacy transport operations cannot present the protected OA package.
    # Veto the fixed reservations even from another machine.
    if(Test-LtHeld @(Get-LtReservations) $Target.message_id $Attempt $Target.destination.task_id $Target.destination.project_room){
        throw 'PersistentDestinationHold'
    }
}
function Read-LtHolds($Config,[string]$Directory){
    if($env:COMPUTERNAME -ine 'OFFICEASSIST' -and $Config.expected_machine -ine 'OFFICEASSIST' -and !$Config.hold_register_sha256){return}
    if($Config.expected_machine -cne 'OFFICEASSIST' -or $Config.expected_machine -cne $env:COMPUTERNAME -or
        $Config.expected_sid -cne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value -or
        $Config.owner -cne 'low-token-officeassist' -or $Config.generation -cne '0.4.0'){throw 'HoldOwnerMismatch'}
    $pin=$Config.hold_register_sha256
    if($pin -isnot [string] -or $pin -cnotmatch '^[a-f0-9]{64}$'){throw 'HoldPinRequired'}
    $path=Join-Path $Directory 'holds.json'
    Assert-LtUnder $path $Directory
    if(!(Test-Path -LiteralPath $path -PathType Leaf)){throw 'HoldRegisterMissing'}
    $raw=[IO.File]::ReadAllBytes($path)
    $hash=[Security.Cryptography.SHA256]::Create()
    try{$actual=[BitConverter]::ToString($hash.ComputeHash($raw)).Replace('-','')}finally{$hash.Dispose()}
    if($actual -ine $pin){throw 'HoldDigestMismatch'}
    # Canonical encoding also rejects duplicate keys, extra fields, arrays,
    # type coercions and any proposed release time or waiver.
    $json=[Text.UTF8Encoding]::new($false,$true).GetString($raw)
    $data=$json|ConvertFrom-Json -ErrorAction Stop
    $rows=@()
    foreach($required in Get-LtReservations){
        $digest=$data.holds[$rows.Count].payload_hash
        if($digest -isnot [string] -or $digest -cnotmatch '^[a-f0-9]{64}$'){throw 'HoldHashInvalid'}
        $row=[pscustomobject][ordered]@{message_id=$required.message_id;attempt_id=$required.attempt_id;payload_hash=$digest
            task_id=$required.task_id;project_room=$required.project_room;machine=$Config.expected_machine
            owner=$Config.owner;generation=$Config.generation;disposition=$required.disposition}
        if(!(Test-LtPinnedDestination $Config $row)){throw 'HoldDestinationMismatch'}
        $rows+=$row
    }
    $canonical=[ordered]@{schema_version=1;holds=$rows}|ConvertTo-Json -Depth 5 -Compress
    if(![string]::Equals($json,$canonical,[StringComparison]::Ordinal)){throw 'HoldRegisterMismatch'}
    $rows
}
function Assert-LtHoldEvidence($Config,$Holds,$Journal,$Records){
    if(!$Holds){return}
    if($Journal.schema_version -ne 2 -or $Journal.machine -cne $Config.expected_machine -or $Journal.sid -cne $Config.expected_sid -or
        $Journal.owner -cne $Config.owner -or $Journal.generation -cne $Config.generation){throw 'HoldJournalIdentityMismatch'}
    foreach($h in $Holds){
        $j=@($Journal.entries|Where-Object attempt_id -IEQ $h.attempt_id)
        if($j.Count -ne 1 -or $j[0].attempt_id -cne $h.attempt_id -or $j[0].message_id -cne $h.message_id -or
            $j[0].dispatch_id -cne $h.message_id -or $j[0].payload_hash -cne $h.payload_hash -or
            $j[0].destination_task_id -cne $h.task_id -or $j[0].phase -eq 'closed' -or
            $j[0].outcome -in @('NotClaimed','NotDelivered','Delivered')){throw 'HoldJournalMismatch'}
        $items=@($Records|Where-Object message_id -IEQ $h.message_id)
        if($items.Count -ne 1){throw 'HoldRecordMissingOrDuplicate'}
        $item=$items[0]
        if($item.authoritative -ne $true -or $item.message_id -cne $h.message_id -or $item.dispatch_id -cne $h.message_id -or
            $item.destination.task_id -cne $h.task_id -or $item.destination.machine -cne $h.machine -or
            $item.destination.project_room -cne $h.project_room -or $item.payload_hash -cne $h.payload_hash -or
            !(Get-PrMessageHashEvidence $item).valid){throw 'HoldRecordMismatch'}
        $attempts=@($item.attempts|Where-Object attempt_id -IEQ $h.attempt_id)
        if($item.attempt_count -ne @($item.attempts).Count -or $attempts.Count -gt 1 -or
            (!$attempts.Count -and ($h.disposition -cne 'claim outcome unknown' -or $item.attempt_count -ne 0)) -or
            ($attempts.Count -and ($attempts[0].attempt_id -cne $h.attempt_id -or $attempts[0].transport_owner -cne $h.owner -or
             $attempts[0].transport_generation -cne $h.generation))){throw 'HoldAttemptMismatch'}
        if($item.receipt -or $item.result -or $item.attempt_count -ne $attempts.Count -or
            ($attempts.Count -and ($attempts[0].outcome -cne 'Pending' -or $attempts[0].completed_at_utc -or $item.state -cne 'Delivery Attempted')) -or
            (!$attempts.Count -and $item.state -cne 'Queued')){throw 'HoldCentralConflict'}
        $marker=Get-LtSubmissionMarkerPath $Config.state_directory $h.message_id $h.attempt_id
        Assert-LtUnder $marker $Config.state_directory
        if($h.disposition -ceq 'submitted, not accepted'){
            $evidence=$j[0].submission_evidence
            if($j[0].phase -cne 'submitted' -or $j[0].outcome -cne 'QueuedAwaitingReceipt' -or
                $evidence.queue_acknowledged -isnot [bool] -or !$evidence.queue_acknowledged -or
                $evidence.accepted -isnot [bool] -or $evidence.accepted -or !$evidence.submission_marker_present -or
                !(Test-Path -LiteralPath $marker -PathType Leaf)){throw 'HoldSubmissionConflict'}
            $proof=Read-LtJson $marker
            if($proof.message_id -cne $h.message_id -or $proof.attempt_id -cne $h.attempt_id -or
                $proof.arguments[2] -cne $h.task_id -or !$proof.arguments[4].Contains($h.payload_hash)){throw 'HoldMarkerMismatch'}
        }else{
            if($j[0].phase -cne 'planned' -or $j[0].outcome -or $j[0].submission_started_at_utc -or
                $j[0].submission_completed_at_utc -or $j[0].submission_evidence -or
                (Test-Path -LiteralPath $marker)){throw 'HoldPlanningConflict'}
        }
    }
}
function Assert-LtJournalDestination($Journal,$Attempt,$Task){
    foreach($other in $Journal.entries){
        if($other.destination_task_id -ieq $Task -and $other.attempt_id -cne $Attempt -and $other.phase -cne 'closed'){
            throw 'DestinationOutstanding'
        }
    }
}
function Assert-LtAdapterHolds($Config,$Directory,$Id,$Attempt,$Task){
    $rows=@(Read-LtHolds $Config $Directory)
    if(Test-LtHeld $rows $Id $Attempt $Task $null){throw 'PersistentDestinationHold'}
    if($rows.Count){
        $records=foreach($row in $rows){& $Config.manager_path -Action Get -MessageId $row.message_id -QueuePath $Config.queue_path|ConvertFrom-Json}
        $journal=Read-LtJson (Join-Path $Config.state_directory 'journal.json')
        Assert-LtHoldEvidence $Config $rows $journal $records
        Assert-LtJournalDestination $journal $Attempt $Task
    }
}

function Get-LtSubmissionConflict($State,$Entry) {
    if([IO.Directory]::GetFileSystemEntries($State,('cli-'+$Entry.attempt_id+'.json')).Length){return 'SubmissionResultConflict'}
    # Never infer absence from a failed stat or an unreadable directory.
    $marker=Get-LtSubmissionMarkerPath $State $Entry.message_id $Entry.attempt_id
    $dir=Split-Path -Parent $marker
    if([IO.Directory]::GetFileSystemEntries($State,'submissions').Length){
        if([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint){throw 'SubmissionDirectoryUntrusted'}
        if([IO.Directory]::GetFileSystemEntries($dir,[IO.Path]::GetFileName($marker)).Length){return 'SubmissionMarkerConflict'}
    }
    if([IO.Directory]::GetFileSystemEntries($State,'last-cli-result.json').Length){
        $path=Join-Path $State 'last-cli-result.json'
        if([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint){throw 'SubmissionResultUntrusted'}
        $last=Read-LtJson $path
        if(!$last -or !$last.message_id -or !$last.attempt_id -or !$last.thread_id){throw 'SubmissionResultUnreadable'}
        if($last.message_id -cne $Entry.message_id -or $last.attempt_id -cne $Entry.attempt_id -or
            $last.thread_id -cne $Entry.destination_task_id){return 'SubmissionResultInconclusive'}
        # The adapter writes this file only after invoking the CLI. Even a
        # negative or timed-out result does not prove the request was not sent.
        return 'SubmissionResultConflict'
    }
    if($Entry.phase -notin @('planned','claimed')){return 'JournalSubmissionEvidenceConflict'}
    # Missing JSON properties also read as $null in PowerShell. Never infer
    # a pre-submission state from an incomplete journal or a false-like value.
    foreach($name in @('outcome','submission_started_at_utc','submission_completed_at_utc','submission_evidence')){
        $property=$Entry.PSObject.Properties[$name]
        if($null -eq $property -or $property.Name -cne $name){return 'JournalSubmissionEvidenceMissing'}
        if($null -ne $property.Value){return 'JournalSubmissionEvidenceConflict'}
    }
    return $null
}
