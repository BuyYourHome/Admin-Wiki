[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$ManagerPath,
    [Parameter(Mandatory=$true)][string]$ExpectedManagerHash,
    [string]$ExpectedManagerBundleHash,
    [ValidateSet('List','ConditionalClaim','ReconcileAttempt')][string]$Action,
    [Parameter(Mandatory=$true)][string]$QueuePath,
    [string]$FixtureRoot,[string]$TransportOwner,[string]$Generation,
    [string]$Mode,[string]$ClientConfigPath,[string]$ManifestDirectory,
    [string]$ActorTaskId,[string]$ActorProjectRoom,[string]$MessageId,
    [string]$ExpectedHash,[string]$ExpectedVersion,[string]$ExpectedConfigHash,
    [string]$AttemptId,[string]$AttemptOutcome,[string]$Detail,
    [string]$ExpectedWorkerConfigHash,
    [string]$WorkerConfigPath,
    [string]$DestinationMachine
)
$ErrorActionPreference='Stop'
# Windows PowerShell's default console encoding can best-fit Unicode quotes into
# bare ASCII quotes, destroying otherwise valid JSON. Preserve UTF-8 end to end.
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
$bundled=![string]::IsNullOrWhiteSpace($ExpectedManagerBundleHash)
if($bundled){
    . "$PSScriptRoot\Common.ps1"
    Assert-LtManagerBundle ([pscustomobject]@{manager_path=$ManagerPath;manager_bundle_sha256=$ExpectedManagerBundleHash}) $PSScriptRoot
}
if((Get-FileHash -LiteralPath $ManagerPath).Hash -ine $ExpectedManagerHash){throw 'ManagerReleaseMismatch'}
if($Action -ne 'List'){
    . "$PSScriptRoot\Common.ps1"
    if($Mode -ceq 'Canary'){
        . "$PSScriptRoot\Canary.Guards.ps1"
        Assert-LtCanaryIdentity
        if($ManagerPath -cne 'C:\Codex\Wiki Files\tools\pr-messaging\Manage-ProjectRoomMessage.ps1' -or $QueuePath -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$' -or $MessageId -cne (Get-LtCanaryId)){throw 'CanaryRelayScopeMismatch'}
    }elseif($Mode -in @('Validation','Live') -and $bundled){
        if($QueuePath -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$'){throw 'LiveRelayScopeMismatch'}
        if(-not [string]::IsNullOrWhiteSpace($FixtureRoot)){throw 'LiveFixtureRootForbidden'}
    }else{
        if($ManagerPath -cne (Join-Path $PSScriptRoot 'Manage-ProjectRoomMessage.Development.ps1')){throw 'MutationRequiresStagedFixtureManager'}
        Assert-LtFixture $FixtureRoot @($QueuePath,$ClientConfigPath,$ManifestDirectory)
    }
}
$forward=@{}
foreach($key in $PSBoundParameters.Keys){if($key -notin @('ManagerPath','ExpectedManagerHash','ExpectedManagerBundleHash')){$forward[$key]=$PSBoundParameters[$key]}}
try{ & $ManagerPath @forward }
catch{
    # Send only the record name across the process boundary, without host wrapping.
    if($_.Exception.Message.StartsWith('EmptyQueueRecord:')){
        [Console]::Error.WriteLine($_.Exception.Message)
        exit 1
    }
    throw
}
