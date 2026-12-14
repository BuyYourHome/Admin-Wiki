[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$ThreadId,
    [Parameter(Mandatory=$true)][string]$DispatcherTaskId,
    [Parameter(Mandatory=$true)][string]$MessageId,
    [Parameter(Mandatory=$true)][string]$PayloadHash,
    [Parameter(Mandatory=$true)][string]$CliPath,
    [Parameter(Mandatory=$true)][string]$ExpectedCliHash,
    [string]$AttemptId,
    [ValidateRange(1,20)][int]$TimeoutSeconds=10,
    [switch]$DescribeOnly,
    [string]$CanaryConfigPath,
    [string]$LiveConfigPath,
    [string]$ExpectedWorkerConfigHash
)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Common.ps1"
. "$PSScriptRoot\Process.ps1"
Assert-LtUuid $ThreadId; Assert-LtUuid $DispatcherTaskId; Assert-LtId $MessageId
if ($ThreadId -ceq $DispatcherTaskId) { throw 'SelfNotificationForbidden' }
if ($PayloadHash -cnotmatch '^[0-9a-f]{64}$') { throw 'InvalidPayloadHash' }
if (!(Test-Path -LiteralPath $CliPath -PathType Leaf)) { throw 'CliExecutableMissing' }
if ($ExpectedCliHash -notmatch '^[0-9a-fA-F]{64}$' -or (Get-FileHash -LiteralPath $CliPath -Algorithm SHA256).Hash -ine $ExpectedCliHash) { throw 'CliReleaseMismatch' }
$message="PR Messaging transport wake-up only, not a new Wes instruction. MessageId $MessageId; payload_hash $PayloadHash. Retrieve and verify the authoritative record using C:\Codex\Wiki Files\tools\pr-messaging\Manage-ProjectRoomMessage.ps1 before accepting. Follow only its authorized scope. Notification is not delivery proof."
$argv=@('queue','--thread',$ThreadId,'--message',$message)
function Invoke-ReviewedQueueSubmission {
    # Reachable only through the exact, manually authorized one-shot canary gate below.
    $start=[DateTime]::UtcNow.ToString('o')
    $p=Invoke-LtProcess $CliPath $argv $TimeoutSeconds
    $queuedId=$null
    $submitted=(!$p.timed_out -and $p.exit_code -eq 0 -and $p.stdout.Trim() -cmatch ('^Queued message ([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}) for thread '+[regex]::Escape($ThreadId)+'\.$'))
    if($submitted){$queuedId=$Matches[1]}
    [pscustomobject]@{started_at_utc=$start;completed_at_utc=[DateTime]::UtcNow.ToString('o');message_id=$MessageId;thread_id=$ThreadId;attempt_id=$AttemptId;queue_message_id=$queuedId;submitted=$submitted;accepted=$false;timed_out=$p.timed_out;exit_code=$p.exit_code;stdout=$p.stdout;stderr=$p.stderr;reason=if($submitted){'QueuedAwaitingReceipt'}else{'SubmissionUncertain'}}
}
if ($DescribeOnly) { [pscustomobject]@{executable=$CliPath;arguments=$argv;submission_performed=$false} | ConvertTo-Json -Depth 5; return }
if($CanaryConfigPath -and $LiveConfigPath){throw 'AmbiguousAdapterMode'}
if($CanaryConfigPath){
    . "$PSScriptRoot\Canary.Guards.ps1"
    $cfg=Read-LtJson $CanaryConfigPath
    Assert-LtCanaryConfig $cfg $MessageId
    if($ThreadId -cne '01a05967-9a05-7081-a62e-616b2d8e61fd' -or $DispatcherTaskId -cne $cfg.dispatcher_task_id -or $PayloadHash -cne $cfg.payload_hash -or $CliPath -cne $cfg.cli_path -or $ExpectedCliHash -ine $cfg.cli_sha256){throw 'CanaryAdapterIdentityMismatch'}
    $r=(& $cfg.manager_path -Action Get -MessageId $MessageId | ConvertFrom-Json)
    $j=Read-LtJson (Join-Path $cfg.state_directory 'journal.json')
    Assert-LtCanaryAdapterState $r $j $cfg $AttemptId
    Assert-LtCanaryIdentity
    if((Get-FileHash -LiteralPath $CliPath).Hash -ine $ExpectedCliHash){throw 'CliReleaseChangedBeforeSubmission'}
    New-LtCanarySubmissionMarker (Join-Path $cfg.state_directory 'submission-once.json') @{message_id=$MessageId;attempt_id=$AttemptId;created_at_utc=[DateTime]::UtcNow.ToString('o');executable=$CliPath;arguments=$argv}
    $result=Invoke-ReviewedQueueSubmission
    Write-LtJson (Join-Path $cfg.state_directory 'cli-result.json') $result
    $result|ConvertTo-Json -Depth 10
    return
}
if($LiveConfigPath){
    . "$PSScriptRoot\Canary.Guards.ps1"
    Assert-LtId $AttemptId
    $homeDir=[Environment]::GetFolderPath('LocalApplicationData')
    $base=Join-Path $homeDir 'BuyYourHome\PRMessaging'
    $package=Join-Path $base 'low-token\releases\0.4.15\low-token'
    if($PSScriptRoot -cne $package -or $PSCommandPath -cne (Join-Path $package 'Invoke-CodexQueueAdapter.ps1') -or
        $LiveConfigPath -cne (Join-Path $package 'config.json')){throw 'LiveAdapterConfigPathMismatch'}
    Assert-LtUnder $LiveConfigPath $homeDir
    if($ExpectedWorkerConfigHash -notmatch '^[a-f0-9]{64}$'){throw 'WorkerConfigPinMissing'}
    $bytes=[IO.File]::ReadAllBytes($LiveConfigPath)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$digest=[BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','')}finally{$sha.Dispose()}
    if($digest -ine $ExpectedWorkerConfigHash){throw 'WorkerConfigChanged'}
    $cfg=[Text.UTF8Encoding]::new($false,$true).GetString($bytes).TrimStart([char]0xfeff)|ConvertFrom-Json
    if($cfg.release -cne '0.4.15' -or $cfg.schema_version -ne 1 -or $cfg.adapter_kind -cne 'CodexQueue'){throw 'BundledReleaseRequired'}
    if($cfg.expected_machine -cne $env:COMPUTERNAME -or $cfg.expected_sid -cne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value -or
        $cfg.owner -cne ('low-token-'+$env:COMPUTERNAME.ToLowerInvariant()) -or !$cfg.generation -or
        $cfg.dispatcher_task_id -cne $DispatcherTaskId -or $cfg.cli_path -cne $CliPath -or $cfg.cli_sha256 -ine $ExpectedCliHash -or
        $cfg.queue_path -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$' -or $cfg.client_path -cne (Join-Path $base 'client.json') -or
        $cfg.state_directory -cne (Join-Path $base 'low-token\production')){throw 'LiveAdapterIdentityMismatch'}
    Assert-LtUnder $cfg.state_directory $homeDir
    if($cfg.adapter_path -cne $PSCommandPath -or $cfg.adapter_sha256 -ine (Get-FileHash -LiteralPath $PSCommandPath).Hash -or
        $cfg.package_sha256 -cne (Get-LtPackageHash $package)){throw 'AdapterReleaseMismatch'}
    Assert-LtManagerBundle $cfg $package
    if($cfg.manager_sha256 -ine (Get-FileHash -LiteralPath $cfg.manager_path).Hash){throw 'ManagerReleaseMismatch'}
    Assert-LtAdapterHolds $cfg $package $MessageId $AttemptId $ThreadId
    $set=@(Read-LtPinnedManifests $cfg $package)
    $allowed=@($cfg.destinations|Where-Object {$_.task_id -ceq $ThreadId -and $_.machine -ceq $cfg.expected_machine})
    if($allowed.Count -ne 1){throw 'LiveDestinationNotPinned'}
    $allowedRoom=$allowed[0].project_room
    if(@($set|Where-Object {$_.project_room -ceq $allowedRoom -and $_.task_id -ceq $ThreadId -and $_.execution_machine -ceq $cfg.expected_machine}).Count -ne 1){throw 'ManifestPinnedDestinationMismatch'}
    $argv[4]=$message.Replace('C:\Codex\Wiki Files\tools\pr-messaging\Manage-ProjectRoomMessage.ps1',$cfg.manager_path)
    $r=(& $cfg.manager_path -Action Get -MessageId $MessageId -QueuePath $cfg.queue_path | ConvertFrom-Json)
    if(!(Test-LtPinnedDestination $cfg $r.destination)){throw 'LiveDestinationNotPinned'}
    $a=@($r.attempts)[-1]
    if($r.message_id -cne $MessageId -or !$r.authoritative -or !(Get-PrMessageHashEvidence $r).valid -or
        $a.transport_owner -cne $cfg.owner -or $a.transport_generation -cne $cfg.generation){throw 'LiveAdapterAttemptMismatch'}
    $journal=Read-LtJson (Join-Path $cfg.state_directory 'journal.json')
    $entries=@($journal.entries|Where-Object attempt_id -CEQ $AttemptId)
    if($journal.schema_version -ne 2 -or $journal.sid -cne $cfg.expected_sid -or $journal.machine -cne $cfg.expected_machine -or
        $journal.owner -cne $cfg.owner -or $journal.generation -cne $cfg.generation -or $entries.Count -ne 1 -or
        $entries[0].phase -cne 'submission_started' -or $entries[0].message_id -cne $MessageId -or
        $entries[0].dispatch_id -cne $r.dispatch_id -or $entries[0].payload_hash -cne $PayloadHash -or
        $entries[0].destination_task_id -cne $ThreadId -or $entries[0].adapter_sha256 -ine $cfg.adapter_sha256 -or
        $entries[0].worker_config_sha256 -ine $digest -or $entries[0].adapter_release -cne $cfg.release -or
        !$entries[0].submission_started_at_utc -or $entries[0].outcome -or $entries[0].submission_evidence -or $entries[0].submission_completed_at_utc){throw 'LiveAdapterJournalMismatch'}
    if($r.destination.project_room -cne $allowedRoom -or $r.destination.task_id -cne $ThreadId -or $r.destination.machine -cne $cfg.expected_machine -or $r.state -ne 'Delivery Attempted' -or $r.payload_hash -cne $PayloadHash -or $a.attempt_id -cne $AttemptId -or $a.outcome -ne 'Pending' -or $r.receipt -or $r.result){throw 'LiveAdapterClaimMismatch'}
    $markerDir=Join-Path $cfg.state_directory 'submissions'
    if(!(Test-Path -LiteralPath $markerDir)){New-Item -ItemType Directory -Path $markerDir -Force|Out-Null}
    $marker=Get-LtSubmissionMarkerPath $cfg.state_directory $MessageId $AttemptId
    if(Test-Path -LiteralPath $marker){throw 'LiveSubmissionAlreadyMarked'}
    Read-LtPinnedManifests $cfg $package|Out-Null
    if($env:COMPUTERNAME -ieq 'OFFICEASSIST'){
        & { . "$PSScriptRoot\CliReview.ps1"; Assert-LtOfficeCliPin $cfg }
    }
    if((Get-FileHash -LiteralPath $LiveConfigPath).Hash -ine $digest){throw 'WorkerConfigChanged'}
    Assert-LtAdapterHolds $cfg $package $MessageId $AttemptId $ThreadId
    New-LtCanarySubmissionMarker $marker @{message_id=$MessageId;attempt_id=$AttemptId;created_at_utc=[DateTime]::UtcNow.ToString('o');executable=$CliPath;arguments=$argv}
    $result=Invoke-ReviewedQueueSubmission
    if($cfg.hold_register_sha256){
        # Leave the pre-maintenance last result intact. Preserve each new result separately.
        New-LtCanarySubmissionMarker (Join-Path $cfg.state_directory ('cli-'+$AttemptId+'.json')) $result
    }else{Write-LtJson (Join-Path $cfg.state_directory 'last-cli-result.json') $result}
    $result|ConvertTo-Json -Depth 10
    return
}
# Hard safety barrier. Real submission requires a pinned canary or live configuration.
throw 'RealSubmissionDisabledInDevelopmentRelease'
# A reviewed canary release may replace the hard stop with Invoke-ReviewedQueueSubmission.
