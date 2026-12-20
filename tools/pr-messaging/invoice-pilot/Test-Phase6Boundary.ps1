# Offline checks only. No queue or task scheduler connections.
$ErrorActionPreference='Stop'
function Test-ManagerGate($Action,$MessageId,$expected){
    $QueuePath='\\WES-VIDEOEDITOR\BYH-PRMessaging$'
    $Mode='Live'
    $ActorTaskId='01a09d84-a309-7591-a790-e770fcb53dee'
    $TransportOwner='low-token-officeassist'
    $Generation='0.4.0'
    $DestinationMachine='OFFICEASSIST'
    $ForceOffline=$false
    $answer='Allowed'
    try{. "$PSScriptRoot\ManagerScope.ps1"}catch{$answer=$_.Exception.Message}
    if($answer -cne $expected){throw "Unexpected gate result $Action $answer"}
}
$id='test-em-invoice-5de7a0392ad4439d8b1944d7a061c7bd'
foreach($action in 'ConditionalClaim','ReconcileAttempt'){
    Test-ManagerGate $action $id Allowed
    Test-ManagerGate $action 'prmsg-email-monitor-invoice-entry-capitalone-6426-statement-20261212-001' PilotWrite
    Test-ManagerGate $action 'unrelated' PilotWrite
}
foreach($action in 'Initialize','Send','StartAttempt','MarkAttempt','SyncSpool','Accept','Complete','Reject'){
    Test-ManagerGate $action $id PilotAction
}
Test-ManagerGate 'Get' $id Allowed
Test-ManagerGate 'Get' 'unrelated' PilotRead
Test-ManagerGate 'List' '' Allowed
. "$PSScriptRoot\Phase6.ps1"
function Get-ScheduledTask { $script:fakeTask }
$script:fakeTask=[pscustomobject]@{State='Disabled';Settings=@{Enabled=$false}}
Assert-Phase6Disabled
foreach($state in 'Ready','Running','Disabled'){
    $script:fakeTask.State=$state
    $script:fakeTask.Settings.Enabled=($state -eq 'Disabled')
    try{Assert-Phase6Disabled;throw 'Accepted active scheduler'}catch{if($_.Exception.Message -ne 'PilotSchedulerActive'){throw}}
}
Write-Output 'PASS manager scope and disabled task guard'
# Separate publication tree. Rollback means leaving the old disabled action intact.
$lab=Join-Path $PSScriptRoot ('rollback-'+[guid]::NewGuid().ToString('N')+'.tmp')
$old=Join-Path $lab '0.4.15'
New-Item -ItemType Directory -Path $old -Force | Out-Null
foreach($name in 'action.disabled','config','journal','holds','markers'){
    [IO.File]::WriteAllText((Join-Path $old $name),[guid]::NewGuid().ToString())
}
function Get-Snapshot { @(Get-ChildItem -LiteralPath $old -File|Sort-Object Name|ForEach-Object { $_.Name+(Get-FileHash $_.FullName).Hash }) -join ';' }
$baseline=Get-Snapshot
$staged=Join-Path $lab 'staging'
$target=Join-Path $lab '0.4.16-rc1'
New-Item -ItemType Directory -Path $staged | Out-Null
Copy-Item -LiteralPath "$PSScriptRoot\pilot-status.json" -Destination $staged
if((Get-Snapshot) -cne $baseline -or (Test-Path $target)){throw 'Staging changed baseline'}
[IO.Directory]::Move($staged,$target)
New-Item -ItemType Directory -Path $staged | Out-Null
try{[IO.Directory]::Move($staged,$target);throw 'Republished'}catch [IO.IOException]{}
[IO.Directory]::Move($target,(Join-Path $lab 'quarantine'))
if((Get-Snapshot) -cne $baseline -or (Test-Path $target)){throw 'Rollback mismatch'}
Write-Output 'PASS disposable side-by-side collision and rollback rehearsal'
