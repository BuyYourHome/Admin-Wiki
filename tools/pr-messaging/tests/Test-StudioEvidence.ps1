# Offline. No scheduled task, real account, registration, manager or network use.
$ErrorActionPreference='Stop'
Set-StrictMode -Version Latest
. "$PSScriptRoot\..\low-token\Common.ps1"
. "$PSScriptRoot\..\StudioEvidence.ps1"
function Assert-StudioCase($Value,[string]$Label) {
    if (!$Value) { throw "Failed $Label" }
    "PASS $Label"
}
function Assert-StudioRefusal([scriptblock]$Call,[string]$Expected) {
    try { $null = & $Call } catch {
        if ($_.Exception.Message -match $Expected) { return "PASS refused $Expected" }
        throw
    }
    throw "Expected refusal $Expected"
}
$root = 'C:\Fixture\PRMessaging'
$base = "$root\low-token"
$release = '0.4.11'
$pkg = "$base\releases\$release\low-token"
$sid = 'S-1-5-21-111-222-333-444'
$task = [pscustomobject]@{
    TaskName='BYH PR Messaging Worker - WESSTUDIO'; TaskPath='\'
    Actions=@([pscustomobject]@{
        Execute='C:\Windows\System32\wscript.exe'
        Arguments='//B //NoLogo "{0}\Invoke-LowTokenWorkerHidden.vbs" "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" "{0}\Invoke-LowTokenWorker.ps1" "{0}\config.json" "Live"' -f $pkg
    })
    Principal=[pscustomobject]@{RunLevel='Limited';LogonType='Interactive';UserId=$sid}
}
Assert-StudioCase ((Resolve-PrStudioRelease $task $base $sid) -ceq $release) 'task-selected release'
$task.Actions[0].Arguments+=' "extra"'
Assert-StudioRefusal { Resolve-PrStudioRelease $task $base $sid } 'worker action'
$task.Actions[0].Arguments=$task.Actions[0].Arguments.Replace($release,'0.4.99')
Assert-StudioRefusal { Resolve-PrStudioRelease $task $base $sid } 'principal or release'
$task.Principal.RunLevel='Highest'
Assert-StudioRefusal { Resolve-PrStudioRelease $task $base $sid } 'worker task'

$jean = [pscustomobject]@{project_room='Jean Wright';task_id='019e8e54-f8c3-7233-88dd-e1dffd79c9a6';machine='WESSTUDIO'}
$create = [pscustomobject]@{project_room='Create PR';task_id='019fdc5e-a1da-7e10-b388-a3be3830ac89';machine='WESSTUDIO'}
$config = [pscustomobject]@{
    schema_version=1; release=$release; expected_machine='WESSTUDIO'; expected_sid=$sid
    owner='low-token-wesstudio'; generation='0.4.0'; dispatcher_task_id='01a06337-1b59-7dc2-9586-6660eb7b5da7'
    client_path="$root\client.json"; queue_path='\\WES-VIDEOEDITOR\BYH-PRMessaging$'
    state_directory="$base\production"; adapter_kind='CodexQueue'; adapter_path="$pkg\Invoke-CodexQueueAdapter.ps1"
    manager_path='C:\Codex\Wiki Files\tools\pr-messaging\Manage-ProjectRoomMessage.ps1'
    manifest_directory='C:\Codex\Wiki Files\config\pr-messaging-manifests'; destinations=@($create)
}
$client = [pscustomobject]@{schema_version=1;machine='WESSTUDIO';queue_path=$config.queue_path;registrations=@($jean,$create)}
$journal = [pscustomobject]@{schema_version=2;machine='WESSTUDIO';sid=$sid;owner=$config.owner;generation=$config.generation;entries=@()}
function Read-StudioFixtureBindings { Assert-PrStudioBindings $config $client $journal $root $sid $release }
Assert-StudioCase ($false -eq (Read-StudioFixtureBindings)) 'Jean registration for pickup without worker enrollment'
$config.destinations=@($create,$jean)
Assert-StudioCase ($true -eq (Read-StudioFixtureBindings)) 'exact pins for both when enrolled'
$config.destinations=@($jean)
Assert-StudioRefusal { Read-StudioFixtureBindings } 'binding for Create PR'
$config.destinations=@($create)
$client.registrations+=@([pscustomobject]@{project_room='Other';task_id=$jean.task_id})
Assert-StudioRefusal { Read-StudioFixtureBindings } 'binding for Jean Wright'
$client.registrations=@($create)
Assert-StudioRefusal { Read-StudioFixtureBindings } 'binding for Jean Wright'
$client.registrations=@($create,$jean,[pscustomobject]@{project_room='Jean Wright ';task_id='other'})
Assert-StudioRefusal { Read-StudioFixtureBindings } 'Malformed WESSTUDIO registration'
$client.registrations=@($jean,$create)
$journal.generation='wrong'
Assert-StudioRefusal { Read-StudioFixtureBindings } 'worker or journal'

function New-StudioEntry($Id,$Phase='closed',$Outcome='NotClaimed') {
    [pscustomobject]@{
        message_id=$Id; dispatch_id="dispatch-$Id"; attempt_id="attempt-$Id"; phase=$Phase; outcome=$Outcome
        destination_task_id=$create.task_id;payload_hash='f'*64
        submission_started_at_utc=$null;submission_completed_at_utc=$null;submission_evidence=$null
    }
}
function New-StudioMarker($Id) { [pscustomobject]@{message_id=$Id;attempt_id="attempt-$Id"} }
$entries = @(
    (New-StudioEntry 'clean')
    (New-StudioEntry 'old' 'unresolved' 'DeliveryAmbiguous')
    (New-StudioEntry 'planned' 'planned' $null)
    (New-StudioEntry 'submitted' 'submitted' 'QueuedAwaitingReceipt')
    (New-StudioEntry 'verified' 'closed' 'Delivered')
    (New-StudioEntry 'marker')
    (New-StudioEntry 'cli')
    (New-StudioEntry 'held')
    (New-StudioEntry 'uncertain')
)
$entries[-1].submission_evidence = @{timed_out=$true}
$proof = Get-PrStudioExclusions $entries @((New-StudioMarker 'held')) @((New-StudioMarker 'marker'),(New-StudioMarker 'verified')) (New-StudioMarker 'cli')
Assert-StudioCase ($proof.BlockingMessageIds.Count -eq 16 -and 'clean' -notin $proof.BlockingMessageIds) 'only unclaimed plans are clear'
foreach ($item in $entries[1..8]) {
    Assert-StudioCase ($item.message_id -cin $proof.BlockingMessageIds -and $item.dispatch_id -cin $proof.BlockingMessageIds) "protect $($item.message_id) and alias"
}
Assert-StudioCase ('verified' -notin $proof.UnresolvedMessageIds -and $proof.UnresolvedMessageIds.Count -eq 14) 'delivered evidence distinct from unresolved'
Assert-StudioCase ('unrelated' -notin $proof.BlockingMessageIds) 'no blanket exclusion for unrelated same-owner work'
$conflict=New-StudioMarker 'old'
$conflict.message_id='wrong'
Assert-StudioRefusal { Get-PrStudioExclusions $entries @() @($conflict) $null } 'Conflicting WESSTUDIO journal identity'
Assert-StudioRefusal { Get-PrStudioExclusions $entries $null @() $null } 'Missing WESSTUDIO transport inventory'
Assert-StudioRefusal { Get-PrStudioExclusions @() @() @((New-StudioMarker 'old')) $conflict } 'Conflicting WESSTUDIO evidence'
Assert-StudioRefusal { Get-PrStudioExclusions @($entries[1],$entries[1]) @() @() $null } 'key'
Assert-StudioRefusal { Get-PrStudioExclusions @() @() @() @{} } 'identity|message_id'
$orphan=Get-PrStudioExclusions @() @() @((New-StudioMarker 'unmatched')) $null
Assert-StudioCase ('unmatched' -cin $orphan.UnresolvedMessageIds) 'unmatched marker remains protected'

# A shared evidence reader must deny the worker's exclusive open until disposed.
$path = [IO.Path]::GetTempFileName()
$guards = [pscustomobject]@{ Handles=[Collections.Generic.List[IO.FileStream]]::new(); Checked=@{}; Sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value }
try {
    Open-PrStudioFile $path $guards
    $exclusive=$null
    try { $exclusive=[IO.File]::Open($path,'Open','ReadWrite','None') } catch [IO.IOException] {}
    if ($exclusive) { $exclusive.Dispose(); throw 'Exclusive worker lock was not excluded' }
    $guards.Handles[0].Dispose()
    $exclusive=[IO.File]::Open($path,'Open','ReadWrite','None')
    $exclusive.Dispose()
    'PASS worker mutual exclusion and release'
} finally {
    foreach ($stream in $guards.Handles) { $stream.Dispose() }
    [IO.File]::Delete($path)
}
