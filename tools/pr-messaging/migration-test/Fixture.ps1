# No queue, data or identity input. Only fresh local synthetic records.
$ErrorActionPreference='Stop'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
$manager=Join-Path $PSScriptRoot '..\Manage-ProjectRoomMessage.ps1'
. "$PSScriptRoot\..\low-token\Common.ps1"
$temp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath())
if($temp -notmatch '^[A-Za-z]:\\' -or [IO.DriveInfo]::new($temp.Substring(0,3)).DriveType -ne 'Fixed'){throw 'Local temp required'}
$dir=Join-Path $temp ('oa34-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $dir
$paths=@{QueuePath=(Join-Path $dir 'queue');SpoolPath=(Join-Path $dir 'spool')}
# Only the child process sees the fictitious machine label.
$env:COMPUTERNAME='DEV-OA34'
$null=& $manager @paths -Action Initialize
$rooms=@{}
$source=[guid]::NewGuid().ToString()
function Add-Fixture([string]$Name,[string]$Room,[string]$Final='', [int]$Closed=0,[string]$Parent='', [switch]$Offline,[string]$Suffix=''){
 if(!$rooms.ContainsKey($Room)){$rooms[$Room]=[guid]::NewGuid().ToString()}
 $actor=@{ActorProjectRoom="Demo-$Room";ActorTaskId=$rooms[$Room];MessageId="fixture-$Name"}
 $body=[ordered]@{synthetic_test=$true;business_action_authorized=$false;business_action_performed=$false;note=("O'Brien & <test> \u0027 "+[char]0x2603+' '+('abc'*180)+$Suffix)}
 $send=@{MessageId=$actor.MessageId;DispatchId="correlation-$Name";MessageType='status';ParentMessageId=$Parent
  SourceProjectRoom='Demo-source';SourceTaskId=$source;DestinationProjectRoom=$actor.ActorProjectRoom
  DestinationTaskId=$actor.ActorTaskId;DestinationMachine='DEV-OA34';ForceOffline=$Offline
  AuthorizationJson='{"authorized_by":"Fixture","instruction":"Synthetic only","business_action_authorized":false,"payment":false}'
  ReferencesJson='[{"ref":"demo-1"},{"ref":"demo-2"}]';PayloadJson=($body|ConvertTo-Json -Compress)}
 $null=& $manager @paths @send -Action Send
 if($Offline){return}
 for($i=1;$i -le $Closed;$i++){
  $null=& $manager @paths @actor -Action StartAttempt -AttemptId "demo-$Name-$i"
  $null=& $manager @paths @actor -Action MarkAttempt -AttemptId "demo-$Name-$i" -AttemptOutcome NotDelivered -Detail 'Verified synthetic pre-submit stop'
 }
 if(!$Final){return}
 $null=& $manager @paths @actor -Action StartAttempt -AttemptId "demo-$Name-last"
 if($Final -eq 'Pending'){return}
 if($Final -eq 'Ambiguous'){
  $null=& $manager @paths @actor -Action MarkAttempt -AttemptId "demo-$Name-last" -AttemptOutcome DeliveryAmbiguous
  return
 }
 $null=& $manager @paths @actor -Action Accept -Detail 'Fixture acceptance'
 if($Final -eq 'Accepted'){return}
 $null=& $manager @paths @actor -Action StartProcessing
 $null=& $manager @paths @actor -Action Update -Detail 'Fixture progress'
 if($Final -ne 'Processing'){
  $null=& $manager @paths @actor -Action $Final -Detail 'Fixture result' -ResultJson '{"synthetic":true,"business_action_performed":false}'
 }
}
Add-Fixture unknown heldA
Add-Fixture submitted heldB Pending
Add-Fixture neighborA heldA
Add-Fixture neighborB heldB
Add-Fixture multi busy Pending 2
Add-Fixture behind busy
Add-Fixture uncertain waiting Ambiguous
Add-Fixture later waiting
Add-Fixture accepted free Accepted
Add-Fixture processing free Processing
foreach($action in 'Complete','Block','NeedsWes','Reject'){Add-Fixture $action free $action}
Add-Fixture correction free -Parent 'fixture-Complete'
Add-Fixture queued free
Add-Fixture delayed free -Closed 1
Add-Fixture exhausted free -Closed 3
Add-Fixture accepted free -Offline
Add-Fixture spoolOnly other -Offline
Add-Fixture queued free -Offline -Suffix 'conflict'
$manifests=@(foreach($room in $rooms.Keys){
 [pscustomobject]@{project_room="Demo-$room";task_id=$rooms[$room];execution_machine=$env:COMPUTERNAME;accepted_message_types=@('status');dispatchable=$true;messaging_readiness=@{status='ready'}}
})
$client=@{machine=$env:COMPUTERNAME;registrations=$manifests}
$records=@(Get-ChildItem (Join-Path $paths.QueuePath records) -File|ForEach-Object {Get-Content -LiteralPath $_.FullName -Raw -Encoding UTF8|ConvertFrom-Json})
$index=Get-LtDestinationHoldIndex $records
$rows=foreach($folder in 'records','spool'){
 $root=if($folder -eq 'records'){Join-Path $paths.QueuePath records}else{$paths.SpoolPath}
 foreach($file in Get-ChildItem $root -File){
  $bytes=[IO.File]::ReadAllBytes($file.FullName)
  $r=Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8|ConvertFrom-Json
  $e=Get-PrMessageHashEvidence $r
  if(!$e.valid){throw "Integrity $($r.message_id)"}
  if($r.receipt -and !(Test-LtReceipt $r)){throw 'Receipt'}
  if($r.result -and !(Test-PrMessageTerminal $r)){throw 'Result'}
  if($r.message_id -eq 'fixture-queued' -and $r.authoritative){
    $saved=$r.authorization.payment
    $r.authorization.payment=$true
    if(Test-PrMessageHashValid $r){throw 'Changed authorization passed'}
    $r.authorization.payment=$saved
  }
  $reason=Test-LtRecord $r $client $manifests $env:COMPUTERNAME Live '' $records $null $index
  $method=@($e.PSObject.Properties|Where-Object {$_.Name -clike '*_hash' -and $_.Value -is [string] -and $_.Value -ceq $r.payload_hash})[0].Name
  if(!$method){throw 'Hash method missing'}
  [ordered]@{kind=$folder;raw=[Convert]::ToBase64String($bytes);digest=(Get-FileHash $file.FullName).Hash.ToLowerInvariant();method=$method;reason=$reason}
 }
}
[ordered]@{rows=$rows;ordered=@(Get-LtOrderedCandidates $records|ForEach-Object {$_.message_id})}|ConvertTo-Json -Depth 6 -Compress
