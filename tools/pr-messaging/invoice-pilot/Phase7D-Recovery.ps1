# Offline only. Inputs are normalized synthetic metadata. Verification flags
# represent upstream evidence checks. Nothing here can dispatch, retry, close
# an attempt, import a pilot into production or remove a hold.
function New-Phase7DRecoveryFixture {
    function New-FixtureAttempt7D($Number,$Index,$Outcome) {
        [pscustomobject]@{id="attempt-$Number-$Index";outcome=$Outcome}
    }
    function New-FixtureBinding7D($Row,[string]$Attempt) {
        [pscustomobject]@{id=$Row.id;dispatch=$Row.dispatch;hash=$Row.hash;task=$Row.task;attempt=$Attempt}
    }
    # 234 current IE records, four old IE queue entries and one held Doc Scan.
    # Sequence numbers identify simulated rows and never name real invoices.
    $records=@(foreach($i in 1..239){
        $task='ie-current';$attempts=@();$limit=3
        $state=switch($i){
            {$_ -le 45}  {'Queued';break}
            {$_ -le 72}  {'Accepted';break}
            {$_ -le 98}  {'Processing';break}
            {$_ -le 146} {'Needs Wes';break}
            {$_ -le 154} {'Blocked';break}
            {$_ -le 233} {'Completed';break}
            234          {'Delivery Ambiguous';break}
            239          {$task='scan';'Delivery Attempted';break}
            default      {$task='ie-old';'Queued'}
        }
        if($i -eq 33){$limit=1}
        $origin=if($i -ge 27 -and $i -le 31){'scan'}elseif($i -eq 32){'jean'}elseif($i -le 45){'em'}else{'other'}
        $kind=if($i -eq 33){'result'}else{'request'}
        if($i -ge 34 -and $i -le 45){
            $count=if($i -lt 36){1}elseif($i -eq 36){2}else{3}
            $attempts=@(foreach($j in 1..$count){New-FixtureAttempt7D $i $j 'NotDelivered'})
        }
        if($i -in 232,233,234,239){
            $outcome=if($i -eq 239){'Pending'}elseif($i -eq 234){'DeliveryAmbiguous'}else{'Delivered'}
            $attempts=@(New-FixtureAttempt7D $i 1 $outcome)
            $limit=1
        }
        $r=[pscustomobject]@{
            id="fixture-$i";dispatch="d-$i";hash=('{0:x64}' -f $i);task=$task;state=$state
            origin=$origin;kind=$kind;source_keys=@()
            attempts=$attempts;count=$attempts.Count;limit=$limit;receipt=$null;result=$null
            integrity=($i -ne 231);closure='';closure_verified=$false;synthetic=($i -in 232,233,234)
        }
        if($i -ge 46 -and $i -le 233){$r.receipt=New-FixtureBinding7D $r ''}
        if($i -ge 99 -and $i -le 233){$r.result=$state}
        if($i -eq 231){$r.closure='IntegrityFailureQuarantined';$r.closure_verified=$true}
        if($i -eq 234){$r.closure='ExhaustedAmbiguousUndelivered';$r.closure_verified=$true}
        $r
    })
    $holds=@(foreach($i in 1,239){
        $r=$records[$i-1]
        $a=if($i -eq 1){'planned-only'}else{$r.attempts[0].id}
        [pscustomobject]@{
            pin=New-FixtureBinding7D $r $a
            journal=New-FixtureBinding7D $r $a
            phase=$(if($i -eq 1){'planned'}else{'submitted'})
            marker=$(if($i -eq 239){New-FixtureBinding7D $r $a})
        }
    })
    $pilots=@(foreach($i in 234,232,233){
        $r=$records[$i-1];$a=$r.attempts[0].id
        $sha='{0:x64}' -f (1000+$i)
        [pscustomobject]@{
            pin=New-FixtureBinding7D $r $a
            journal=New-FixtureBinding7D $r $a
            marker=$(if($i -ne 234){New-FixtureBinding7D $r $a})
            current_sha256=$sha
            historical_sha256=$(if($i -ne 233){$sha})
            phase='submitted';private_only=$true
        }
    })
    [pscustomobject]@{scope='SyntheticOnly';records=$records;holds=$holds;pilots=$pilots}
}

# Compare exact opaque references supplied by a simulated Invoice Entry review.
# An overlap calls for inspection. Absence of a match never clears a message.
function Get-Phase7DOverlap($Rows) {
    $index=@{}
    $missing=0
    $results=0
    foreach($r in $Rows){
        if($r.task -ceq 'scan' -or $r.synthetic){continue}
        if($r.kind -ceq 'result'){
            if($r.state -ceq 'Queued' -and $r.task -ceq 'ie-current'){$results++}
            continue
        }
        if($r.kind -cne 'request' -or $r.source_keys -isnot [array]){throw 'MissingSourceClassification'}
        if(!$r.source_keys.Count -and $r.state -ceq 'Queued' -and $r.task -ceq 'ie-current'){$missing++}
        foreach($key in $r.source_keys){
            if($key -isnot [string] -or $key -cnotmatch '\A(?:attachment|source|document):[a-f0-9]{64}\z'){
                throw 'InvalidSourceKey'
            }
            if(!$index.ContainsKey($key)){$index[$key]=@{}}
            $index[$key][$r.id]=$true
        }
    }
    $ids=@{}
    foreach($members in $index.Values){
        if($members.Count -gt 1){foreach($id in $members.Keys){$ids[$id]=$true}}
    }
    [pscustomobject]@{missing=$missing;results=$results;review_ids=@($ids.Keys|Sort-Object)}
}

function Get-Phase7DRecoveryPlan {
    [CmdletBinding()]
    param([Parameter(Mandatory)]$Snapshot)
    Set-StrictMode -Version 2
    if($Snapshot.scope -cne 'SyntheticOnly'){throw 'OfflineFixtureRequired'}
    function Assert-FixtureBinding7D($Record,$Evidence,[string]$Attempt) {
        if(!$Record -or !$Evidence -or $Record.id -cne $Evidence.id -or
           $Record.dispatch -cne $Evidence.dispatch -or $Record.hash -cne $Evidence.hash -or
           $Record.task -cne $Evidence.task -or $Attempt -cne $Evidence.attempt){throw 'EvidenceBindingConflict'}
    }
    $byId=@{};$dispatch=@{};$payload=@{};$attempts=@{};$byTask=@{};$private=@{}
    $stats=[ordered]@{
        status='OfflineReviewOnly';approved=$false;release_allowed=$false;replay_allowed=$false
        dispatch_allowed=$false;current=0;queued=0;held_queued=0;untried=0;prior_not_delivered=0
        exhausted=0;accepted=0;processing=0;no_resend=0;old_queued=0;holds=0;private_pilots=0
        private_completed=0;private_retired=0;missing_private_baselines=0;private_recovery_blocked=$true
        needs_wes=0;blocked=0;completed=0;quarantined=0;attention=@()
    }
    foreach($r in $Snapshot.records){
        if($r.id -cnotmatch '^fixture-[0-9]+$' -or $r.dispatch -cnotmatch '^d-[0-9]+$' -or
           $r.hash -cnotmatch '^[a-f0-9]{64}$' -or $r.task -cnotin 'ie-current','ie-old','scan' -or
           $r.synthetic -isnot [bool] -or $r.integrity -isnot [bool] -or $r.closure_verified -isnot [bool]){
            throw 'MalformedRecord'
        }
        if($byId.ContainsKey($r.id) -or $dispatch.ContainsKey($r.dispatch) -or $payload.ContainsKey($r.hash)){
            throw 'DuplicateIdentity'
        }
        $byId[$r.id]=$r;$dispatch[$r.dispatch]=$true;$payload[$r.hash]=$true
        if($r.count -isnot [int] -or $r.limit -isnot [int] -or $r.count -ne $r.attempts.Count -or
           $r.limit -lt 1 -or $r.count -gt $r.limit){throw 'AttemptCountConflict'}
        foreach($a in $r.attempts){
            if(!$a.id -or $attempts.ContainsKey($a.id)){throw 'AttemptConflict'}
            $attempts[$a.id]=$true
        }
    }
    foreach($h in $Snapshot.holds){
        $p=$h.pin;$r=$byId[$p.id]
        Assert-FixtureBinding7D $r $p $p.attempt
        Assert-FixtureBinding7D $r $h.journal $p.attempt
        if(!$p.attempt -or $byTask.ContainsKey($r.task) -or $r.synthetic -or $r.receipt -or $r.result -or
           $r.closure -or $r.closure_verified -or !$r.integrity){throw 'HoldConflict'}
        if($r.task -ceq 'ie-current'){
            # Zero central attempts cannot resolve the interrupted local claim.
            if($r.state -cne 'Queued' -or $r.count -or $h.phase -cne 'planned' -or $h.marker -or
               $attempts.ContainsKey($p.attempt)){throw 'PlannedHoldConflict'}
            $stats.attention+='ClaimOutcomeUnknown'
        }elseif($r.task -ceq 'scan'){
            if($r.state -cne 'Delivery Attempted' -or $r.count -ne 1 -or $r.attempts[0].id -cne $p.attempt -or
               $r.attempts[0].outcome -cne 'Pending' -or $h.phase -cne 'submitted'){throw 'SubmittedHoldConflict'}
            Assert-FixtureBinding7D $r $h.marker $p.attempt
            $stats.attention+='SubmittedNotAccepted'
        }else{throw 'UnexpectedHold'}
        $byTask[$r.task]=$r.id;$stats.holds++
    }
    if($stats.holds -ne 2){throw 'MissingHold'}
    foreach($pilot in $Snapshot.pilots){
        $p=$pilot.pin;$r=$byId[$p.id]
        Assert-FixtureBinding7D $r $p $p.attempt
        Assert-FixtureBinding7D $r $pilot.journal $p.attempt
        if($private.ContainsKey($r.id) -or !$r.synthetic -or $r.task -cne 'ie-current' -or !$r.integrity -or
           $pilot.private_only -isnot [bool] -or !$pilot.private_only -or $pilot.phase -cne 'submitted' -or
           $r.count -ne 1 -or $r.attempts[0].id -cne $p.attempt -or $pilot.current_sha256 -cnotmatch '^[a-f0-9]{64}$'){
            throw 'PilotEvidenceConflict'
        }
        if(!$pilot.historical_sha256){
            $stats.missing_private_baselines++
            $stats.attention+='MissingHistoricalPilotHash'
        }elseif($pilot.historical_sha256 -cne $pilot.current_sha256){throw 'PilotJournalDrift'}
        $private[$r.id]=$true;$stats.private_pilots++
        if($r.state -ceq 'Completed' -and $r.attempts[0].outcome -ceq 'Delivered'){
            Assert-FixtureBinding7D $r $pilot.marker $p.attempt
            $stats.private_completed++
        }elseif($r.state -ceq 'Delivery Ambiguous' -and $r.attempts[0].outcome -ceq 'DeliveryAmbiguous' -and
                $r.closure -ceq 'ExhaustedAmbiguousUndelivered' -and $r.closure_verified -and
                $r.limit -eq $r.count -and !$pilot.marker -and !$r.receipt -and !$r.result){
            $stats.private_retired++
        }else{throw 'PilotStateConflict'}
    }
    if($stats.private_completed -ne 2 -or $stats.private_retired -ne 1){throw 'IncompletePilotSet'}
    foreach($r in $Snapshot.records){
        if($r.task -ceq 'scan'){
            if($byTask.scan -cne $r.id){throw 'UnexpectedScanRow'}
            continue
        }
        if($r.synthetic -ne $private.ContainsKey($r.id)){throw 'UnboundPilot'}
        if($r.synthetic -and $r.state -ceq 'Delivery Ambiguous'){$stats.current++;continue}
        if(!$r.integrity){
            if($r.task -cne 'ie-current' -or $r.state -cne 'Completed' -or $r.result -cne 'Completed' -or
               $r.closure -cne 'IntegrityFailureQuarantined' -or !$r.closure_verified){throw 'IntegrityConflict'}
            Assert-FixtureBinding7D $r $r.receipt ''
            $stats.current++;$stats.quarantined++;continue
        }
        if($r.closure -or $r.closure_verified){throw 'UnexpectedClosure'}
        if($r.state -ceq 'Queued'){
            if($r.receipt -or $r.result -or @($r.attempts|Where-Object outcome -CNE 'NotDelivered').Count){
                throw 'QueueEvidenceConflict'
            }
            if($r.task -ceq 'ie-old'){$stats.old_queued++;continue}
            $stats.current++;$stats.queued++
            if($byTask.ContainsKey($r.task)){$stats.held_queued++}
            if(!$r.count){$stats.untried++}
            elseif($r.count -eq $r.limit){$stats.exhausted++}
            else{$stats.prior_not_delivered++}
            continue
        }
        if($r.task -cne 'ie-current'){throw 'UnexpectedDestination'}
        $stats.current++
        Assert-FixtureBinding7D $r $r.receipt ''
        if($r.state -cin 'Accepted','Processing'){
            if($r.result){throw 'EarlyResult'}
            $stats.no_resend++
            if($r.state -ceq 'Accepted'){$stats.accepted++}else{$stats.processing++}
        }elseif($r.result -cne $r.state){throw 'ResultMismatch'}
        elseif($r.state -ceq 'Completed'){$stats.completed++}
        elseif($r.state -ceq 'Blocked'){$stats.blocked++}
        elseif($r.state -ceq 'Needs Wes'){$stats.needs_wes++}
        else{throw 'UnknownState'}
    }
    if($stats.old_queued){$stats.attention+='LegacyDestination'}
    if($stats.exhausted){$stats.attention+='AttemptsExhausted'}
    if($stats.quarantined){$stats.attention+='IntegrityQuarantined'}
    if($stats.no_resend){$stats.attention+='ReceiptAlreadyRecorded'}
    $overlap=Get-Phase7DOverlap $Snapshot.records
    $stats.missing_source_keys=$overlap.missing
    $stats.queued_results=$overlap.results
    $stats.overlap_review=$overlap.review_ids
    if($stats.missing_source_keys){$stats.attention+='SourceReviewIncomplete'}
    if($stats.overlap_review.Count){$stats.attention+='PossibleBusinessOverlap'}
    [pscustomobject]$stats
}
