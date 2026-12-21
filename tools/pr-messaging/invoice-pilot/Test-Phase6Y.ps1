# WVE only. Test the review ZIP's extracted files using local synthetic evidence.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Package,[Parameter(Mandatory)][string]$ExpectedInventory)
$ErrorActionPreference='Stop'
if($env:COMPUTERNAME -cne 'WES-VIDEOEDITOR' -or $PSVersionTable.PSVersion.Major -ne 5 -or
   $MyInvocation.InvocationName -eq '.' -or $Package -notmatch '^[A-Za-z]:\\'){throw 'WVE Windows PowerShell 5.1 only'}
$launcher="$Package\Invoke-Phase6Y.ps1"
& $launcher -ExpectedInventory $ExpectedInventory -Operation Verify
$ops=@((Get-Command $launcher).Parameters.Operation.Attributes|Where-Object {$_ -is [Management.Automation.ValidateSetAttribute]})
if($ops.Count -ne 1 -or $ops[0].IgnoreCase -or ($ops[0].ValidValues -join ',') -cne 'Verify,Preflight'){throw 'Review operation drift'}
function Assert-Refused([scriptblock]$Run,$Reason){
    try{& $Run}catch{if($_.Exception.Message -match $Reason){return};throw}
    throw "Missing refusal $Reason"
}
foreach($op in 'Execute','execute','Publish','preflight'){
    Assert-Refused {& $launcher -ExpectedInventory $ExpectedInventory -Operation $op} 'Cannot validate'
}
Assert-Refused {& $launcher -ExpectedInventory $ExpectedInventory -Operation Preflight} 'Wrong host'
Assert-Refused {& $launcher -ExpectedInventory ('0'*64)} 'Inventory drift'
'PASS verified review and rejected execution, wrong host, invalid operations and wrong digest'

. "$Package\Stage-Phase6E.ps1" Verify
. "$Package\Phase6Y.ps1"
. "$Package\Phase6YChecks.ps1"
. "$media\low-token\Common.ps1"
if(Get-Command New-PilotTree,New-PrivateState -ErrorAction SilentlyContinue){throw 'Unexpected binder'}
$decision=New-PilotDecision 0
$draft=Read-LtJson "$Package\pilot-status.json"
if($draft.authorization.authorized_by -cne 'Pending'){throw 'Expected pending review'}
if((Get-FileHash "$Package\Phase6X-Readback.ps1").Hash -cne '55FA3B832F8A14D52D9680BD7AA082C01D6F2BC0DD6C2719D2A804E800749A4E'){throw 'Readback drift'}
foreach($file in Get-ChildItem -LiteralPath $Package -File -Recurse -Filter '*.ps1'){
    $tokens=$null;$errors=$null
    [void][Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw "Invalid script $file"}
}
foreach($dir in 'media','templates'){
    $guard=if($dir -eq 'media'){'UnboundReviewMedia'}else{'UnboundPhase6Y'}
    $pin=if($dir -eq 'media'){'UNBOUND_REVIEW_ONLY'}else{'UNBOUND_PHASE6Y'}
    $rows=[IO.File]::ReadAllLines("$Package\$dir\SHA256SUMS")
    if($rows.Count -ne 17){throw 'Inventory count'}
    foreach($row in $rows){
        $hash,$name=$row -split '  ',2
        if((Get-FileHash -LiteralPath "$Package\$dir\$name").Hash -ine $hash){throw "Changed $name"}
    }
    foreach($entry in 'low-token\Invoke-LowTokenWorker.ps1','low-token\Invoke-CodexQueueAdapter.ps1',
                       'low-token\Invoke-ManagerCommand.ps1','manager-bundle\Manage-ProjectRoomMessage.ps1'){
        $ast=[Management.Automation.Language.Parser]::ParseFile("$Package\$dir\$entry",[ref]$tokens,[ref]$errors)
        if($ast.EndBlock.Statements[0].Extent.Text -cne "throw '$guard'"){throw "Guard drift $entry"}
    }
    foreach($name in 'low-token\Common.ps1','manager-bundle\low-token\Common.ps1'){
        $src=[IO.File]::ReadAllText("$Package\$dir\$name")
        if(!$src.Contains($pin) -or !$src.Contains("throw 'PilotUnbound'")){throw 'Unbound policy drift'}
        if($dir -eq 'templates' -and (!$src.Contains($decision.id) -or !$src.Contains($decision.payload))){throw 'Binding drift'}
    }
}
'PASS syntax, pending draft, both inventories, eight barriers, unbound policies and exact readback code'

# Never use a real profile or a network location. Substitute the three
# synthetic file digests in the test reader without editing packaged source.
$root=Join-Path (Get-Item "$PSScriptRoot\..\..\..").FullName ('phase6y-'+[guid]::NewGuid().ToString('N')+'.tmp')
if($root -notmatch '^[A-Za-z]:\\.+\\phase6y-[a-f0-9]{32}\.tmp$'){throw 'Local scratch only'}
New-Item -ItemType Directory -Path $root | Out-Null
function Assert-ProfileTrust($Path){
    if($Path -cne $root -and !$Path.StartsWith("$root\",[StringComparison]::Ordinal)){throw 'Outside local fixture'}
    Assert-PlainPath $Path
}
$prod="$root\production"
$state="$root\pilot-1e70318f\state"
$id='test-em-invoice-1e70318f5f2645c481c8f7688759a4b9'
$attempt='lt-cdab66b6081b4884a3d69a3598b00b6d'
$queueRef='01a29674-7d01-7b30-b051-38b93d908701'
$payload='905de7a342fd6ff2519427770491c19d7218134a0eaeba3f78f515735fe7e8c9'
$thread=$draft.destination.task_id
$entry=@{message_id=$id;dispatch_id=$id;attempt_id=$attempt;payload_hash=$payload;destination_task_id=$thread
    phase='submitted';outcome='QueuedAwaitingReceipt';submission_evidence=@{
        queue_message_id=$queueRef;queue_acknowledged=$true;submission_marker_present=$true;timed_out=$false;exit_code=0}}
$held=@(@{phase='planned';attempt_id='first';message_id='one'},@{phase='submitted';attempt_id='second';message_id='two'})
Write-LtJson "$prod\journal.json" @{entries=$held}
Write-LtJson "$state\journal.json" @{entries=($held+@($entry))}
Write-LtJson "$state\health.json" @{status='TickComplete';claims=1;claim_attempts=1;adapter_attempts=1;submissions=1;model_requests=0}
Write-LtJson "$state\last-cli-result.json" @{fixture='previous'}
Write-LtJson "$root\pilot-1e70318f\low-token\holds.json" @{fixture='held'}
1..36|ForEach-Object {
    Write-LtJson "$prod\submissions\$_.json" @{number=$_}
    Write-LtJson "$state\submissions\$_.json" @{number=$_}
}
$marker=Get-LtSubmissionMarkerPath $state $id $attempt
Write-LtJson $marker @{message_id=$id;attempt_id=$attempt;executable=$decision.path;arguments=@('queue','--thread',$thread,'--message',"$id $payload")}
Write-LtJson "$state\cli-$attempt.json" @{message_id=$id;attempt_id=$attempt;thread_id=$thread;queue_message_id=$queueRef;exit_code=0;submitted=$true;timed_out=$false}
function Get-FileHash([string]$LiteralPath){
    Assert-ProfileTrust $LiteralPath
    switch($LiteralPath){
        "$prod\journal.json" {@{Hash='3DC529495B27595C8328BA3011A465504F90F079E77E083464EC8EA6C7F69B5A'}}
        "$state\last-cli-result.json" {@{Hash='A493944376205884CD3BCC7B254C123ACCF31A4896DFCCF35CEBFDCD98600D2E'}}
        "$root\pilot-1e70318f\low-token\holds.json" {@{Hash='62D75169B867BFD6D5C61B9E8F209FDE972D7B5A6C47EA692F75D2E9CBAF3FEA'}}
        default {Microsoft.PowerShell.Utility\Get-FileHash -LiteralPath $LiteralPath}
    }
}
$observed=Assert-CompletedPilotFiles $root
foreach($key in 'journal','marker','cli','health'){
    if($observed.$key -cnotmatch '^[A-F0-9]{64}$'){throw 'Missing evidence digest'}
}
$entry.submission_evidence.queue_message_id='wrong'
Write-LtJson "$state\journal.json" @{entries=($held+@($entry))}
Assert-Refused {Assert-CompletedPilotFiles $root} 'submission drift'
$entry.submission_evidence.queue_message_id=$queueRef
Write-LtJson "$state\journal.json" @{entries=($held+@($entry,$entry))}
Assert-Refused {Assert-CompletedPilotFiles $root} 'journal drift|duplicate'
$held[1].phase='planned'
Write-LtJson "$state\journal.json" @{entries=($held+@($entry))}
Assert-Refused {Assert-CompletedPilotFiles $root} 'held journal drift'
Write-LtJson "$state\submissions\5.json" @{number=55}
Assert-Refused {Assert-CompletedPilotFiles $root} 'copied marker drift'
Write-LtJson "$state\cli-other.json" @{unexpected=$true}
Assert-Refused {Assert-CompletedPilotFiles $root} 'inventory drift'
'PASS local evidence fixture, mismatched reference, duplicate, changed hold, changed marker and extra CLI file'
