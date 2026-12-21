#requires -Version 5.1
[CmdletBinding()]
param([string]$ModulePath)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
if(!$ModulePath){$ModulePath=Join-Path $PSScriptRoot 'Phase7D-Recovery.ps1'}
if($env:COMPUTERNAME -cne 'WES-VIDEOEDITOR' -or $MyInvocation.InvocationName -eq '.' -or
   $ModulePath -notmatch '^[A-Z]:[\\/]' -or [IO.DriveInfo]::new($ModulePath.Substring(0,1)).DriveType -ne 'Fixed'){
    throw 'Offline WVE tests only'
}
for($p=[IO.Path]::GetFullPath($ModulePath);$p;$p=[IO.Path]::GetDirectoryName($p)){
    if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){throw 'Linked module'}
}
$utf8=[Text.UTF8Encoding]::new($false,$true)
$expected=$utf8.GetString([IO.File]::ReadAllBytes("$PSScriptRoot\Phase7D-Recovery.ps1")).Replace("`r`n","`n")
$source=$utf8.GetString([IO.File]::ReadAllBytes($ModulePath)).Replace("`r`n","`n")
if(!$source.Equals($expected)){throw 'Recovery module drift'}
. $ModulePath
$sample=New-Phase7DRecoveryFixture
$before=$sample|ConvertTo-Json -Depth 12 -Compress
$answer=Get-Phase7DRecoveryPlan -Snapshot $sample
if(($sample|ConvertTo-Json -Depth 12 -Compress) -cne $before){throw 'Input was modified'}
$counts=@{
    current=234;queued=45;held_queued=45;untried=33;prior_not_delivered=3;exhausted=9
    accepted=27;processing=26;no_resend=53;old_queued=4;holds=2;blocked=8;needs_wes=48
    completed=78;quarantined=1;private_pilots=3;private_completed=2;private_retired=1;missing_private_baselines=1
    missing_source_keys=44;queued_results=1
}
foreach($key in $counts.Keys){
    if($answer.$key -ne $counts[$key]){throw "Unexpected $key count"}
}
foreach($flag in 'ClaimOutcomeUnknown','SubmittedNotAccepted','MissingHistoricalPilotHash','LegacyDestination',
        'AttemptsExhausted','IntegrityQuarantined','ReceiptAlreadyRecorded'){
    if($answer.attention -cnotcontains $flag){throw "Missing $flag"}
}
if($answer.status -cne 'OfflineReviewOnly' -or !$answer.private_recovery_blocked -or $answer.approved -or
   $answer.release_allowed -or $answer.replay_allowed -or $answer.dispatch_allowed){throw 'Unsafe recovery decision'}
# Resolving a historical evidence gap by itself must never release either hold.
$sample.pilots[2].historical_sha256=$sample.pilots[2].current_sha256
[Array]::Reverse($sample.records)
[Array]::Reverse($sample.holds)
[Array]::Reverse($sample.pilots)
$reversed=Get-Phase7DRecoveryPlan $sample
if($reversed.missing_private_baselines -ne 0 -or $reversed.held_queued -ne 45 -or
   $reversed.holds -ne 2 -or $reversed.release_allowed -or $reversed.replay_allowed -or
   $reversed.dispatch_allowed -or $reversed.no_resend -ne 53){throw 'Order or history changed authority'}
function Reject-Fixture7D([string]$ExpectedError,[scriptblock]$Mutate) {
    $s=New-Phase7DRecoveryFixture
    & $Mutate $s
    try{Get-Phase7DRecoveryPlan $s|Out-Null}
    catch{if($_.Exception.Message -ceq $ExpectedError){return};throw}
    throw "Failed to reject $ExpectedError"
}
Reject-Fixture7D OfflineFixtureRequired {param($s) $s.scope='Live'}
Reject-Fixture7D DuplicateIdentity {param($s) $s.records[45].dispatch=$s.records[0].dispatch}
Reject-Fixture7D DuplicateIdentity {param($s) $s.records[236].hash=$s.records[1].hash}
Reject-Fixture7D DuplicateIdentity {param($s) $s.records[10].id=$s.records[11].id}
Reject-Fixture7D AttemptConflict {param($s) $s.records[34].attempts[0].id=$s.records[33].attempts[0].id}
Reject-Fixture7D AttemptCountConflict {param($s) $s.records[33].count=0}
Reject-Fixture7D QueueEvidenceConflict {param($s) $s.records[33].attempts[0].outcome='Pending'}
Reject-Fixture7D QueueEvidenceConflict {param($s) $s.records[33].attempts[0].outcome='DeliveryAmbiguous'}
Reject-Fixture7D QueueEvidenceConflict {param($s) $s.records[1].receipt=$s.records[45].receipt}
Reject-Fixture7D EvidenceBindingConflict {param($s) $s.records[45].receipt.task='ie-old'}
Reject-Fixture7D EvidenceBindingConflict {param($s) $s.records[72].receipt.dispatch='changed'}
Reject-Fixture7D EarlyResult {param($s) $s.records[72].result='Completed'}
Reject-Fixture7D MissingHold {param($s) $s.holds=@($s.holds[1])}
Reject-Fixture7D PlannedHoldConflict {param($s) $s.holds[0].marker=$s.holds[1].marker}
Reject-Fixture7D PlannedHoldConflict {param($s) $s.records[35].attempts[0].id=$s.holds[0].pin.attempt}
Reject-Fixture7D EvidenceBindingConflict {param($s) $s.holds[0].journal.attempt='other'}
Reject-Fixture7D EvidenceBindingConflict {param($s) $s.holds[1].marker.hash='bad'}
Reject-Fixture7D EvidenceBindingConflict {param($s) $s.holds[1].marker=$null}
Reject-Fixture7D SubmittedHoldConflict {param($s) $s.records[238].attempts[0].outcome='Delivered'}
Reject-Fixture7D PilotEvidenceConflict {param($s) $s.pilots[2].current_sha256=$null}
Reject-Fixture7D PilotEvidenceConflict {param($s) $s.pilots[1].private_only=$false}
Reject-Fixture7D PilotJournalDrift {param($s) $s.pilots[1].historical_sha256='1'*64}
Reject-Fixture7D PilotStateConflict {param($s) $s.records[233].closure_verified=$false}
Reject-Fixture7D PilotStateConflict {param($s) $s.pilots[0].marker=$s.pilots[1].marker}
Reject-Fixture7D EvidenceBindingConflict {param($s) $s.pilots[2].marker=$s.pilots[1].marker}
Reject-Fixture7D IncompletePilotSet {param($s) $s.pilots=@($s.pilots[0],$s.pilots[1])}
Reject-Fixture7D IntegrityConflict {param($s) $s.records[230].closure_verified=$false}
Reject-Fixture7D InvalidSourceKey {param($s) $s.records[2].source_keys=@('partial')}
Reject-Fixture7D MissingSourceClassification {param($s) $s.records[2].kind='unknown'}
# Different payload and dispatch IDs can still refer to the same source.
$s=New-Phase7DRecoveryFixture
$doc='document:'+('f'*64)
$attachment='attachment:'+('b'*64)
if($s.records[0].origin -cne 'em' -or $s.records[26].origin -cne 'scan'){throw 'Wrong origin pair'}
$s.records[0].source_keys=@($doc,$attachment)
$s.records[26].source_keys=@($doc)
$s.records[45].source_keys=@($attachment)
$s.records[234].source_keys=@($doc)
$s.records[32].source_keys=@($doc) # A result must never be mistaken for a new request.
$same='source:'+('7'*64)
$s.records[2].source_keys=@($same,$same)
$check=Get-Phase7DRecoveryPlan $s
if(($check.overlap_review -join ',') -cne 'fixture-1,fixture-235,fixture-27,fixture-46' -or
   $check.missing_source_keys -ne 41 -or $check.attention -cnotcontains 'PossibleBusinessOverlap' -or
   $check.held_queued -ne 45 -or $check.replay_allowed -or $check.dispatch_allowed){throw 'Source review failed'}
'PASS Cross-source and historical overlap flagged. Duplicate keys on one request and result messages excluded.'
$answer|ConvertTo-Json -Depth 4 -Compress
