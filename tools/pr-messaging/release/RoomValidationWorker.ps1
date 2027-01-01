# Single-record worker. This library has no scheduler, retry, recovery or normal
# tick entry point. The machine binding owns all locks and the Desktop channel.
# Load the review, validation and shared Desktop readiness libraries first.

function Write-PrValidationFile([string]$Path,[byte[]]$Bytes) {
    $stream=[IO.File]::Open($Path,'CreateNew','Write','None')
    try { $stream.Write($Bytes,0,$Bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
    $sha=[Security.Cryptography.SHA256]::Create()
    try { $expected=[BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','') }
    finally { $sha.Dispose() }
    if ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -cne $expected) { throw 'Private file verification failed' }
}

function Save-PrValidationArtifact([string]$Path,$Value) {
    $text=ConvertTo-Json -InputObject $Value -Depth 32 -Compress
    Write-PrValidationFile $Path ([Text.Encoding]::UTF8.GetBytes($text))
}

function Get-PrValidationManifestSet([string]$Directory,[string]$Name,[string]$Candidate,[string]$PendingHash,[string]$CandidateHash) {
    $items=[ordered]@{}
    $parsed=@(foreach ($file in Get-ChildItem -LiteralPath $Directory -Filter '*.json' -Force -ErrorAction Stop | Sort-Object Name) {
        if ($file.PSIsContainer -or $file.Attributes -band ([IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::ReparsePoint)) {
            throw 'Invalid manifest inventory'
        }
        $path=$file.FullName
        if ($file.Name -ceq $Name) {
            if ((Get-FileHash -LiteralPath $path).Hash -cne $PendingHash) { throw 'Pending manifest changed' }
            $path=$Candidate
        }
        $bytes=[IO.File]::ReadAllBytes($path)
        $text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes)
        if ($file.Name -ceq $Name -and (Get-LtSha256 $text) -ine $CandidateHash) { throw 'Review copy changed' }
        $items.Add($file.Name,$bytes)
        $text.TrimStart([char]0xfeff) | ConvertFrom-Json -ErrorAction Stop
    })
    if ($Name -cnotin $items.Keys -or $parsed.Count -ne $items.Count) { throw 'Incomplete validation manifest inventory' }
    [pscustomobject]@{Files=$items;Manifests=$parsed}
}

function Assert-PrValidationPrivateState($Run,$Plan,$Config) {
    $dir=$Run.Directory
    $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    Assert-PrReviewAccess $dir $sid $true
    foreach ($child in 'manifests','submissions') {
        Assert-LtUnder "$dir\$child" $dir
    }
    $actual=@(Get-ChildItem -LiteralPath "$dir\manifests" -Force -ErrorAction Stop | ForEach-Object {
        if ($_.PSIsContainer -or $_.Extension -ine '.json' -or $_.Attributes -band [IO.FileAttributes]::Hidden) {
            throw 'Unexpected private manifest'
        }
        Assert-PrReviewAccess $_.FullName $sid $false
        Read-LtJson $_.FullName
    })
    if ($actual.Count -ne $Run.ManifestCount -or (Get-LtConfigHash $Run.Client $actual) -cne $Plan.ExpectedConfigHash -or
        (Get-LtVersion (Read-LtJson "$dir\config.json")) -cne (Get-LtVersion $Config) -or
        (Get-LtVersion (Read-LtJson "$dir\guard.json")) -cne (Get-LtVersion $Plan) -or
        [IO.Directory]::GetFileSystemEntries("$dir\submissions").Length -or
        (Test-Path -LiteralPath "$dir\last-cli-result.json")) { throw 'Private validation state changed' }
}

function New-PrValidationDeferral([string]$Reason) {
    [pscustomobject]@{status='Deferred';reason=$Reason;claimed=$false;submitted=$false;delivery_verified=$false;service_restored=$false}
}

function New-PrValidationMarker($Plan,$Config,$Record,$Arguments) {
    if ($Plan.MessageId -cne $Record.message_id -or $Plan.ExpectedHash -cne $Record.payload_hash -or
        $Plan.AttemptId -cne $Record.attempts[0].attempt_id -or $Plan.RecipientProof -cnotmatch '^[a-f0-9]{64}\z') {
        throw 'Marker does not match the observed attempt'
    }
    $marker=Get-LtSubmissionMarkerPath $Config.state_directory $Plan.MessageId $Plan.AttemptId
    # CreateNew is the final duplicate barrier. A lost result never removes it.
    Save-PrValidationArtifact $marker ([ordered]@{
        message_id=$Plan.MessageId;attempt_id=$Plan.AttemptId;created_at_utc=[DateTime]::UtcNow.ToString('o')
        executable=$Config.cli_path;arguments=$Arguments;recipient_proof=$Plan.RecipientProof
    })
}

function Get-PrValidationReadiness($Record,$Plan,$Desktop,[scriptblock]$RemainingMilliseconds,[string]$Stage,$ActivationPermit,$PrivateConfig) {
    # A local permit verifies a locked host, without claiming the room is idle.
    # An opening is possible only later, once the submission proof is sealed.
    if ($ActivationPermit) {
        try {
            $proof=Get-PrValidationLocalProof $ActivationPermit $Desktop $PrivateConfig $Record $Plan
            $reserve=if ($Stage -ceq 'submission') { 105000 } else { 300000 }
            if ((& $RemainingMilliseconds) -le $reserve) { throw 'InsufficientBudget' }
            if ($Stage -cne 'initial' -and $proof -cne $Plan.RecipientProof) { throw 'ActivationHostChanged' }
            return [pscustomobject]@{status='Ready';proof=$proof}
        } catch {
            if ($Stage -cne 'initial') { throw }
            $reason=$_.Exception.Message
            if ($reason -cnotin 'ActivationSessionNotLocked','ActivationHostUnverified','LocalProfileUnverified',
                'ActivationBindingMismatch','InsufficientBudget') { $reason='ActivationEvidenceUnverified' }
            return New-PrValidationDeferral $reason
        }
    }
    # No saved status, heartbeat, thread ID or CLI acknowledgment proves idle.
    $reason='ObserverUnavailable'
    if ($Desktop -is [hashtable] -and $Desktop.metadata_contract -is [string] -and $Desktop.metadata_contract -ceq 'PrDesktop/v1' -and
        $Desktop.session_id -is [string] -and $Desktop.session_id -cmatch '^[a-f0-9]{64}\z' -and $RemainingMilliseconds) {
        $reserve=if ($Stage -ceq 'submission') { 20000 } else { 225000 }
        $gateArgs=@{Record=$Record;Desktop=$Desktop;RemainingMilliseconds=$RemainingMilliseconds
            Opened=@{};NoActivation=$true;ReserveMilliseconds=$reserve}
        $check=Get-PrDesktopReadiness @gateArgs
        $reason=$check.reason
        if ($check.status -ceq 'Ready' -and $reason -ceq 'VerifiedIdle' -and $check.opened -is [bool] -and !$check.opened) {
            if ($Desktop.ContainsKey('binding')) {
                try { Assert-PrDesktopConnection $Desktop.binding }
                catch {
                    if ($Stage -ceq 'initial') { return New-PrValidationDeferral 'DesktopHostChanged' }
                    throw "Validation readiness before $($Stage): DesktopHostChanged"
                }
            }
            $proof=Get-PrAttemptReadinessProof $check.proof $Record $Plan.AttemptId $Plan.ExpectedConfigHash
            if ($Stage -ceq 'initial' -or $proof -ceq $Plan.RecipientProof) {
                return [pscustomobject]@{status='Ready';proof=$proof}
            }
            $reason='ReadinessProofChanged'
        }
    }
    if ($Stage -ne 'initial') { throw "Validation readiness before $($Stage): $reason" }
    New-PrValidationDeferral $reason
}

function Invoke-PrIsolatedValidation {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Run,
        [Parameter(Mandatory)][scriptblock]$SelectScope,
        [Parameter(Mandatory)][scriptblock]$ReadInventory,
        [Parameter(Mandatory)][scriptblock]$Claim,
        [Parameter(Mandatory)][scriptblock]$ReadClaim,
        [Parameter(Mandatory)][scriptblock]$Submit,
        [Parameter(Mandatory)][scriptblock]$VerifyBinding,
        [scriptblock]$ReadOwner,
        [scriptblock]$ConnectDesktop,
        [scriptblock]$RemainingMilliseconds
    )
    $ErrorActionPreference='Stop'
    $dir=$Run.Directory
    $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $handles=[Collections.Generic.List[IO.FileStream]]::new()
    $desktop=$null
    $id=$Run.MessageId
    $activationPermit=$null
    $localActivation=($Run.Permit.scope -ceq 'SingleSyntheticWithActivation')
    if ($localActivation) {
        if (!$ReadOwner -or !$RemainingMilliseconds -or $Run.Permit.desktop_transport -cne 'LockedLocalQueue') {
            return New-PrValidationDeferral 'ActivationBindingMismatch'
        }
        $activationPermit=$Run.Permit
    }
    Assert-LtId $id
    $digest=Get-LtSha256 $id
    $liveDir=[IO.Path]::Combine([Environment]::GetFolderPath('LocalApplicationData'),"BYH-RoomValidation-$digest")
    # Long sandbox TEMP paths otherwise exceed the Windows 5.1 marker limit.
    # The real entry point accepts no caller-supplied paths or fixture IDs.
    $isFixture=$id -cmatch '^test-[a-f0-9]{16}\z' -and $dir -ceq [IO.Path]::Combine([IO.Path]::GetTempPath(),'test-'+$digest.Substring(0,16))
    if ($Run.PayloadHash -cnotmatch '^[a-f0-9]{64}\z' -or $Run.ExpectedVersion -cnotmatch '^[a-f0-9]{64}\z' -or
        (!$isFixture -and $dir -cne $liveDir) -or
        (Test-Path -LiteralPath $dir)) { throw 'Invalid or previously used validation directory or pins' }
    try {
        $null=& $VerifyBinding
        $before=& $ReadInventory
        $scope=& $SelectScope $before
        $record=$scope.Candidate
        if ($scope.RecordVersion -cne $Run.ExpectedVersion -or $record.message_id -cne $id -or
            $record.payload_hash -cne $Run.PayloadHash -or $scope.Enrollment.already_enrolled -ne $false -or
            !(Test-LtPinnedDestination $scope.Enrollment.config $record.destination)) { throw 'Unexpected enrollment or record version' }
        $attempt='lt-'+[guid]::NewGuid().ToString('N')
        $plan=New-PrValidationClaimPlan $scope $before.Owner $attempt $before.Evidence $Run.Config
        # Never leave a reusable Live worker configuration behind. The adapter
        # needs only the proposed recipient. Neither production nor the
        # five-pin enrollment proposal is modified.
        $config=$scope.Enrollment.config.PSObject.Copy()
        $config.PSObject.Properties.Remove('schema_version')
        $config.PSObject.Properties.Remove('package_sha256')
        $config.destinations=@($config.destinations | Where-Object task_id -CEQ $record.destination.task_id)
        if ($config.destinations.Count -ne 1) { throw 'Conflicting adapter pins' }
        if (!$ConnectDesktop -or !$RemainingMilliseconds) { return New-PrValidationDeferral 'ObserverUnavailable' }
        try { $desktop=& $ConnectDesktop $config }
        catch {
            # Never expose endpoint paths, tool output or room data.
            $reason=$_.Exception.Message
            if ($reason -cnotin 'DesktopPinMismatch','DesktopControlUnavailable','DesktopHostUnverified',
                'DesktopProxyUnavailable','DesktopHandshakeFailed','DesktopServerMismatch','DesktopHostChanged','InsufficientBudget') {
                $reason='ObserverUnavailable'
            }
            return New-PrValidationDeferral $reason
        }
        $initial=Get-PrValidationReadiness $record $plan $desktop $RemainingMilliseconds 'initial' $activationPermit $config
        if ($initial.status -cne 'Ready') { return $initial }
        # Store only the attempt-bound digest. The locked guard is itself
        # fingerprinted in proof.json and cannot authorize a subsequent run.
        $plan | Add-Member -NotePropertyName RecipientProof -NotePropertyValue $initial.proof
        $config.state_directory=$dir
        $config.manifest_directory="$dir\manifests"
        $run.Client=$before.Client
        $run.ManifestCount=$before.Set.Files.Count
        New-PrReviewDirectory ([IO.DirectoryInfo]::new($dir)) -Validation
        # No operation below may be resumed from a partial directory.
        Save-PrValidationArtifact "$dir\guard.json" $plan
        foreach ($name in 'manifests','submissions') {
            $child=[IO.Directory]::CreateDirectory("$dir\$name")
            if ($child.Attributes -band [IO.FileAttributes]::ReparsePoint -or $child.GetFileSystemInfos().Length) { throw 'Unexpected private directory' }
        }
        foreach ($name in $before.Set.Files.Keys) {
            if ($name -cnotmatch '^[a-z0-9][a-z0-9-]*\.json\z') { throw 'Unsafe manifest filename' }
            Write-PrValidationFile "$dir\manifests\$name" $before.Set.Files[$name]
        }
        Save-PrValidationArtifact "$dir\config.json" $config
        foreach ($file in @("$dir\guard.json","$dir\config.json")+[IO.Directory]::GetFiles("$dir\manifests")) {
            $handles.Add([IO.File]::Open($file,'Open','Read','Read'))
        }
        $entry=[pscustomobject][ordered]@{
            message_id=$id;dispatch_id=$id;destination_task_id=$record.destination.task_id
            payload_hash=$plan.ExpectedHash;attempt_id=$attempt;phase='planned';outcome=$null
            created_at_utc=[DateTime]::UtcNow.ToString('o');submission_started_at_utc=$null
            submission_completed_at_utc=$null;submission_evidence=$null
        }
        $journal=[ordered]@{schema_version=2;owner=$config.owner;generation=$config.generation
            machine=$config.expected_machine;sid=$config.expected_sid;entries=@($entry)}
        Write-LtJson "$dir\journal.json" $journal
        $null=& $VerifyBinding
        Assert-PrValidationPrivateState $Run $plan $config
        $null=Get-PrValidationReadiness $record $plan $Desktop $RemainingMilliseconds 'claim' $activationPermit $config
        # A denial, a timeout and a lost reply all consume the same guard.
        $answer=& $Claim $plan $config
        if ($answer.claimed -isnot [bool] -or !$answer.claimed) { throw 'Fresh validation claim not confirmed' }
        Save-PrValidationArtifact "$dir\claim.json" $answer
        $after=& $ReadInventory
        Assert-PrValidationClaim $plan $after.Owner $answer $after.Evidence.records $after.Client $after.Set.Manifests
        # Check production evidence again without treating our own new attempt
        # as a competing row. Central evidence was independently checked above.
        $local=$after.Evidence.PSObject.Copy()
        $local.records=$before.Evidence.records
        if ((Get-LtVersion $local.journal) -cne $scope.JournalVersion) { throw 'Production journal changed during claim' }
        Assert-PrValidationEvidence $record $attempt $local
        $entry.phase='claimed'
        Write-LtJson "$dir\journal.json" $journal
        $null=& $VerifyBinding
        Assert-PrValidationPrivateState $Run $plan $config
        $latest=& $ReadClaim $plan $config
        if ($latest -isnot [pscustomobject] -or (Get-LtVersion $latest) -cne (Get-LtVersion $answer.record)) {
            throw 'Validation claim changed before submission'
        }
        $null=Get-PrValidationReadiness $answer.record $plan $Desktop $RemainingMilliseconds 'submission' $activationPermit $config
        $marker=Get-LtSubmissionMarkerPath $dir $id $attempt
        $result="$dir\last-cli-result.json"
        $argv=@(Get-PrValidationArguments $answer.record -LocalActivation:$localActivation)
        $entry.phase='submission_started'
        $entry.submission_started_at_utc=[DateTime]::UtcNow.ToString('o')
        Write-LtJson "$dir\journal.json" $journal
        $response=& $Submit $plan $config $answer.record $desktop $argv
        $entry.submission_completed_at_utc=[DateTime]::UtcNow.ToString('o')
        $entry.phase='submitted'
        $entry.outcome='SubmissionUncertain'
        $entry.submission_evidence=[ordered]@{timed_out=$response.timed_out;exit_code=$response.exit_code
            queue_acknowledged=$false;queue_message_id=$null;accepted=$false
            stdout_sha256=Get-LtSha256 $response.stdout;stderr_sha256=Get-LtSha256 $response.stderr}
        Write-LtJson "$dir\journal.json" $journal
        $queued=$null
        if ($response.timed_out -is [bool] -and !$response.timed_out -and $response.exit_code -is [int] -and
            $response.exit_code -eq 0 -and $response.stdout -is [string] -and
            $response.stdout.Trim() -cmatch ('^Queued message ([a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}) for thread '+[regex]::Escape($entry.destination_task_id)+'\.\z')) {
            $queued=$Matches[1]
        }
        Save-PrValidationArtifact $result ([ordered]@{
            started_at_utc=$response.started_at_utc;completed_at_utc=$entry.submission_completed_at_utc
            message_id=$id;thread_id=$entry.destination_task_id;attempt_id=$attempt;queue_message_id=$queued
            submitted=($null -ne $queued);accepted=$false;timed_out=$response.timed_out;exit_code=$response.exit_code
            stdout=$response.stdout;stderr=$response.stderr
            reason=if ($queued) { 'QueuedAwaitingReceipt' } else { 'SubmissionUncertain' }
        })
        if ([IO.Directory]::GetFileSystemEntries("$dir\submissions").Length -ne 1) { throw 'Expected one submission marker' }
        foreach ($path in $marker,$result,"$dir\claim.json") {
            Assert-PrReviewAccess $path $sid $false
            $handles.Add([IO.File]::Open($path,'Open','Read','Read'))
        }
        if ((Get-FileHash -LiteralPath "$dir\claim.json").Hash -ine (Get-LtSha256 (ConvertTo-Json -InputObject $answer -Depth 32 -Compress))) {
            throw 'Saved claim mismatch'
        }
        $queue=Assert-PrValidationAck $response $answer.record $attempt (Read-LtJson $marker) (Read-LtJson $result) $config -RecipientProof $plan.RecipientProof -LocalActivation:$localActivation
        $entry.outcome='QueuedAwaitingReceipt'
        $entry.submission_evidence.queue_acknowledged=$true
        $entry.submission_evidence.queue_message_id=$queue
        Write-LtJson "$dir\journal.json" $journal
        $handles.Add([IO.File]::Open("$dir\journal.json",'Open','Read','Read'))
        # Compare the writer's exact bytes. A second JSON parse can change
        # timestamp precision in a different PowerShell host.
        if ((Get-FileHash -LiteralPath "$dir\journal.json").Hash -ine (Get-LtSha256 ($journal | ConvertTo-Json -Depth 30))) {
            throw 'Saved journal mismatch'
        }
        $null=& $VerifyBinding
        $proof=[ordered]@{
            schema_version=1;status=$entry.outcome;message_id=$id;dispatch_id=$id;payload_hash=$record.payload_hash
            attempt_id=$attempt;queue_message_id=$queue;destination_task_id=$entry.destination_task_id
            machine=$config.expected_machine;dispatcher_task_id=$config.dispatcher_task_id
            transport_owner=$config.owner;transport_generation=$config.generation
            notification_count=1;accepted=$false;delivery_verified=$false
            claim_sha256=(Get-FileHash -LiteralPath "$dir\claim.json").Hash
            guard_sha256=(Get-FileHash -LiteralPath "$dir\guard.json").Hash
            marker_sha256=(Get-FileHash -LiteralPath $marker).Hash
            result_sha256=(Get-FileHash -LiteralPath $result).Hash
            journal_sha256=(Get-FileHash -LiteralPath "$dir\journal.json").Hash
        }
        Save-PrValidationArtifact "$dir\proof.json" $proof
        $report=[pscustomobject]@{status=$entry.outcome;message_id=$id;attempt_id=$attempt;queue_message_id=$queue
            worker_evidence="$dir\proof.json";proof_sha256=(Get-FileHash -LiteralPath "$dir\proof.json").Hash
            delivery_verified=$false;service_restored=$false}
        if ($localActivation) {
            # The caller retains every lock. Never resume this branch by
            # replaying the invocation or interpreting an old proof file.
            $activation=Invoke-PrValidationActivation $Run $desktop $config $answer.record $plan $entry $proof $VerifyBinding $ReadOwner $ReadClaim $RemainingMilliseconds
            $report | Add-Member activation $activation.activation
            $report | Add-Member receipt $activation.receipt
            $report.delivery_verified=$activation.delivery_verified
            if ($report.delivery_verified) { $report.status='Delivered' }
            Save-PrValidationArtifact "$dir\activation-result.json" $report
        }
        $report
    } finally {
        try { if ($desktop -is [hashtable]) { Close-PrBoundDesktop $desktop } }
        finally { foreach ($handle in $handles) { $handle.Dispose() } }
    }
}
