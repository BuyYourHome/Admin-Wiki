[CmdletBinding()]
param([string]$BaselineDirectory)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Test-LowTokenWorker.ps1" -LibraryOnly
function Clone($v){$v|ConvertTo-Json -Depth 30|ConvertFrom-Json}
$baseline=if($BaselineDirectory){Join-Path $BaselineDirectory 'low-token\Manage-ProjectRoomMessage.Development.ps1'}else{$null}
$optimized=$manager
$f=Fixture
$target=Record $f
$target.destination.task_id='abcdefab-abcd-4abc-8abc-abcdefabcdef'
$target.payload_hash=Get-LtPayloadHash $target
SaveRecord $f $target
$client=Read-LtJson $f.client;$client.registrations[0].task_id=$target.destination.task_id;Write-LtJson $f.client $client
$manifest=Read-LtJson (Join-Path $f.manifests 'test.json');$manifest.task_id=$target.destination.task_id;Write-LtJson (Join-Path $f.manifests 'test.json') $manifest
$f.task=$target.destination.task_id
$destinations=@($target.destination.task_id)+@(1..19|ForEach-Object{[guid]::NewGuid().ToString()})
for($i=1;$i -lt 1000;$i++){
    $r=Clone $target;$r.message_id=('historical-{0:D5}' -f $i);$r.dispatch_id=$r.message_id
    $r.created_at_utc='2026-11-01T00:00:00.0000000Z';$r.updated_at_utc=$r.created_at_utc
    $r.destination.task_id=$destinations[$i%20]
    $r.payload_hash=Get-LtPayloadHash $r
    if($i -le 371){
        $r.state='Accepted'
        $r.receipt=[pscustomobject]@{project_room=$r.destination.project_room;task_id=$r.destination.task_id;machine=$r.destination.machine;accepted_at_utc='2026-11-02T00:00:00Z';message_id=$r.message_id;dispatch_id=$r.dispatch_id;payload_hash=$r.payload_hash}
    }
    Write-LtJson (Join-Path $f.queue ('records\'+$r.message_id+'.json')) $r
}
$holdPath=Join-Path $f.queue 'records\historical-00020.json'
$originalHold=Read-LtJson $holdPath
$rows=@()
foreach($case in @('eligible','pending','ambiguous','unrelated','corrupt','case-variant','duplicate')){
    $decisions=@()
    foreach($version in $(if($baseline){@('before','after')}else{@('after')})){
        SaveRecord $f (Clone $target)
        Write-LtJson $holdPath (Clone $originalHold)
        if($case -notin @('eligible','duplicate')){
            $hold=Clone $originalHold
            if($case -eq 'corrupt'){$hold.payload.synthetic_test=$false}
            else{
                $hold.receipt=$null;$hold.state='Delivery Attempted';$hold.attempt_count=1
                $hold.attempts=@([pscustomobject]@{attempt_id='synthetic-hold';outcome='Pending';started_at_utc='2026-11-01T00:00:00Z';completed_at_utc=$null})
                if($case -eq 'ambiguous'){$hold.state='Delivery Ambiguous';$hold.attempts[0].outcome='DeliveryAmbiguous'}
                if($case -eq 'unrelated'){$hold.destination.task_id=$destinations[1]}
                if($case -eq 'case-variant'){$hold.destination.task_id=$hold.destination.task_id.ToUpperInvariant()}
                $hold.payload_hash=Get-LtPayloadHash $hold
            }
            Write-LtJson $holdPath $hold
        }
        $manager=if($version -eq 'before'){$baseline}else{$optimized}
        $claimArgs=ClaimArgs $f ('scoped-'+$case)
        if($case -eq 'duplicate'){ $first=(& $manager @claimArgs)|ConvertFrom-Json;Assert $first.may_submit }
        $timer=[Diagnostics.Stopwatch]::StartNew();$answer=(& $manager @claimArgs)|ConvertFrom-Json;$timer.Stop()
        $decision=if($answer.claimed){if($answer.may_submit){'Claimed'}else{'IdempotentNoSubmit'}}else{[string]$answer.reason}
        $expected=switch($case){eligible{'Claimed'}unrelated{'Claimed'}duplicate{'IdempotentNoSubmit'}default{'DestinationOutstanding'}}
        Assert ($decision -ceq $expected) ($case+' '+$version+': '+$decision)
        $claimMetrics=$global:CCMetrics
        $saved=Record $f
        Assert ($saved.attempt_count -eq $(if($expected -in @('Claimed','IdempotentNoSubmit')){1}else{0}))
        $rows+= [pscustomobject]@{case=$case;version=$version;decision=$decision;total_ms=[Math]::Round($timer.Elapsed.TotalMilliseconds,2);lock_wait_ms=[Math]::Round($claimMetrics.lock_wait_ms,2);lock_hold_ms=[Math]::Round($claimMetrics.lock_hold_ms,2);hash_calls=$claimMetrics.hash_calls;hash_calculations=$claimMetrics.hash_calculations;attempt_count=$saved.attempt_count}
        $decisions+= $decision
    }
    if($baseline){Assert ($decisions[0] -ceq $decisions[1])}
    Write-Host ('PASS '+$case)
}
$rows|ConvertTo-Json -Depth 5
