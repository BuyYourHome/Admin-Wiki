# Read-only legacy hash compatibility and transport-final verification.
# Preserve JSON token order/numeric spelling; translate ONLY five HTML escapes
# inside string tokens. Escaped backslashes are consumed as units, so literal
# text such as \\u0027 is never interpreted as an apostrophe.
function Convert-PrMessageJsonEscaping([string]$Json,[bool]$Html) {
    [regex]::Replace($Json, '"(?:\\.|[^"\\])*"', [Text.RegularExpressions.MatchEvaluator]{
        param($token)
        $inner=$token.Value.Substring(1,$token.Value.Length-2)
        # Ordinary text is unchanged; consume it as a run instead of invoking
        # PowerShell once per character. Escapes and HTML characters stay atomic.
        $converted=[regex]::Replace($inner, '\\(?:u[0-9a-fA-F]{4}|.)|[''&<>"]|[^\\''&<>"]+', [Text.RegularExpressions.MatchEvaluator]{
            param($part)
            $v=$part.Value
            $character=switch -CaseSensitive ($v) {
                '\u0027' { "'" } '\u0026' { '&' } '\u003c' { '<' } '\u003C' { '<' }
                '\u003e' { '>' } '\u003E' { '>' } '\u0022' { '"' } '\"' { '"' }
                default { $v }
            }
            if($Html){ switch -CaseSensitive ($character){
                "'" { '\u0027' } '&' { '\u0026' } '<' { '\u003c' } '>' { '\u003e' } '"' { '\u0022' }
                default { $character }
            }} else { if($character -ceq '"'){'\"'}else{$character} }
        })
        '"'+$converted+'"'
    })
}
function Get-PrMessageDigest([string]$Text) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try{([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text)))).Replace('-','').ToLowerInvariant()}finally{$sha.Dispose()}
}
function Convert-PrMessageLegacyDateValues($Value) {
    if($null -eq $Value){return $null}
    if($Value -is [DateTime]){return $Value.ToUniversalTime().ToString('o')}
    if($Value -is [DateTimeOffset]){return $Value.ToUniversalTime().ToString('o')}
    if($Value -is [string] -and $Value -cmatch '^(?<prefix>\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.)(?<fraction>\d{1,6})Z$'){
        return $Matches.prefix+$Matches.fraction.PadRight(7,'0')+'Z'
    }
    if($Value -is [Collections.IDictionary]){
        $copy=[ordered]@{}
        foreach($key in $Value.Keys){$copy[$key]=Convert-PrMessageLegacyDateValues $Value[$key]}
        return $copy
    }
    if($Value -is [Collections.IEnumerable] -and $Value -isnot [string]){
        return @($Value|ForEach-Object {Convert-PrMessageLegacyDateValues $_})
    }
    if($Value.GetType().FullName -ceq 'System.Management.Automation.PSCustomObject'){
        $copy=[ordered]@{}
        foreach($property in $Value.PSObject.Properties){$copy[$property.Name]=Convert-PrMessageLegacyDateValues $property.Value}
        return [pscustomobject]$copy
    }
    return $Value
}
function Get-PrMessageHashEvidence($Record) {
    if(!$script:PrHashMetrics -and $null -eq $script:PrIntegritySnapshot){return Get-PrMessageHashEvidenceCore $Record}
    $timer=[Diagnostics.Stopwatch]::StartNew()
    try {
        $key=$null
        if($null -ne $script:PrIntegritySnapshot){
            # Full record content, not message id or stored immutable hash. A
            # changed payload, state, receipt, or attempt can never hit this key.
            $key=Get-PrMessageDigest ($Record|ConvertTo-Json -Depth 30 -Compress)
            if($script:PrIntegritySnapshot.ContainsKey($key)){
                if($script:PrHashMetrics){$script:PrHashMetrics.cache_hits++}
                return $script:PrIntegritySnapshot[$key]
            }
        }
        if($script:PrHashMetrics){$script:PrHashMetrics.calculations++}
        $evidence=Get-PrMessageHashEvidenceCore $Record
        if($key){$script:PrIntegritySnapshot[$key]=$evidence}
        return $evidence
    }
    finally {if($script:PrHashMetrics){$script:PrHashMetrics.calls++;$script:PrHashMetrics.elapsed_ms+=$timer.Elapsed.TotalMilliseconds}}
}
function Start-PrIntegritySnapshot { $script:PrIntegritySnapshot=@{} }
function Stop-PrIntegritySnapshot { $script:PrIntegritySnapshot=$null }
function Test-PrMessageHashValid($Record) {
    $timer=[Diagnostics.Stopwatch]::StartNew()
    try {
        if($script:PrHashMetrics){$script:PrHashMetrics.calculations++}
        if([string]$Record.payload_hash -cnotmatch '^[0-9a-f]{64}$'){return $false}
        $immutable=[ordered]@{message_type=[string]$Record.message_type;parent_message_id=[string]$Record.parent_message_id;source=$Record.source;destination=$Record.destination;authorization=$Record.authorization;references=$Record.references;payload=$Record.payload}
        $canonical=$immutable|ConvertTo-Json -Depth 30 -Compress
        $plain=Get-PrMessageDigest (Convert-PrMessageJsonEscaping $canonical $false)
        if($Record.payload_hash -ceq $plain){return $true}
        $html=Get-PrMessageDigest (Convert-PrMessageJsonEscaping $canonical $true)
        if($Record.payload_hash -ceq $html){return $true}
        $legacyCanonical=(Convert-PrMessageLegacyDateValues $immutable)|ConvertTo-Json -Depth 30 -Compress
        if($legacyCanonical -ceq $canonical){return $false}
        $legacyPlain=Get-PrMessageDigest (Convert-PrMessageJsonEscaping $legacyCanonical $false)
        if($Record.payload_hash -ceq $legacyPlain){return $true}
        $legacyHtml=Get-PrMessageDigest (Convert-PrMessageJsonEscaping $legacyCanonical $true)
        return ($Record.payload_hash -ceq $legacyHtml)
    }
    finally {if($script:PrHashMetrics){$script:PrHashMetrics.calls++;$script:PrHashMetrics.elapsed_ms+=$timer.Elapsed.TotalMilliseconds}}
}
function Get-PrMessageHashEvidenceCore($Record) {
    $immutable=[ordered]@{message_type=[string]$Record.message_type;parent_message_id=[string]$Record.parent_message_id;source=$Record.source;destination=$Record.destination;authorization=$Record.authorization;references=$Record.references;payload=$Record.payload}
    $canonical=$immutable|ConvertTo-Json -Depth 30 -Compress
    $plain=Get-PrMessageDigest (Convert-PrMessageJsonEscaping $canonical $false)
    $html=Get-PrMessageDigest (Convert-PrMessageJsonEscaping $canonical $true)
    $legacyCanonical=(Convert-PrMessageLegacyDateValues $immutable)|ConvertTo-Json -Depth 30 -Compress
    if($legacyCanonical -ceq $canonical){
        # Identical bytes need no second escaping pass or digest calculation.
        $legacyPlain=$plain;$legacyHtml=$html
    }else{
        $legacyPlain=Get-PrMessageDigest (Convert-PrMessageJsonEscaping $legacyCanonical $false)
        $legacyHtml=Get-PrMessageDigest (Convert-PrMessageJsonEscaping $legacyCanonical $true)
    }
    [pscustomobject]@{
        valid=($Record.payload_hash -cmatch '^[0-9a-f]{64}$' -and
            $Record.payload_hash -cin @($plain,$html,$legacyPlain,$legacyHtml))
        default_hash=$plain;html_hash=$html
        legacy_datetime_default_hash=$legacyPlain;legacy_datetime_html_hash=$legacyHtml
    }
}
function Test-PrMessageTerminal($Record,[switch]$IntegrityAlreadyValid) {
    if(!$IntegrityAlreadyValid -and !(Test-PrMessageHashValid $Record)){return $false}
    if($Record.state -cnotin @('Completed','Blocked','Needs Wes','Rejected as Wrong Room') -or $Record.result.state -cne $Record.state){return $false}
    $r=$Record.receipt
    if(!$r -or $r.project_room -cne $Record.destination.project_room -or $r.task_id -cne $Record.destination.task_id -or $r.machine -cne $Record.destination.machine -or $Record.result.machine -cne $Record.destination.machine){return $false}
    try{return ([DateTimeOffset]::Parse($Record.result.completed_at_utc) -ge [DateTimeOffset]::Parse($r.accepted_at_utc))}catch{return $false}
}
function Test-PrSupersededRecord($Record) {
    return ($Record.message_id -ceq 'prmsg-invoice-entry-poyner-spruill-qb-existence-audit-20260831-001' -and
        $Record.payload_hash -ceq 'c796ce3a15c09244bc8de8af3ea7c893928862e462bb13cc8421012b7c79f91c' -and
        (Get-PrMessageHashEvidence $Record).valid -and $Record.destination.task_id -ceq '01a05967-9a05-7081-a62e-616b2d8e61fd' -and
        $Record.destination.machine -ceq 'WES-VIDEOEDITOR' -and $Record.state -ceq 'Blocked' -and !$Record.receipt -and !$Record.result -and
        $Record.attempt_count -eq 1 -and @($Record.attempts).Count -eq 1 -and
        $Record.attempts[0].attempt_id -ceq 'invalid-control-total-20260831-001' -and $Record.attempts[0].outcome -ceq 'Failed')
}
function Test-PrMessageStructurallyTerminal($Record) {
    if($Record.authoritative -ne $true -or
        $Record.state -cnotin @('Completed','Blocked','Needs Wes','Rejected as Wrong Room') -or
        !$Record.result -or $Record.result.state -cne $Record.state){return $false}
    $r=$Record.receipt
    if(!$r -or $r.project_room -cne $Record.destination.project_room -or
        $r.task_id -cne $Record.destination.task_id -or $r.machine -cne $Record.destination.machine -or
        $Record.result.machine -cne $Record.destination.machine){return $false}
    try{return ([DateTimeOffset]::Parse($Record.result.completed_at_utc) -ge [DateTimeOffset]::Parse($r.accepted_at_utc))}catch{return $false}
}
function Test-PrObsoleteRollbackRecord($Record) {
    if($Record.message_id -cne 'prmsg-doc-scan-rollback-review-20260824-001' -or
        $Record.payload_hash -cne 'dc03b0ab70b657a77dcd0df7327c5e5cca5bbef6529232c5b186fd2ec48289b9' -or
        !(Get-PrMessageHashEvidence $Record).valid -or $Record.authoritative -ne $true -or
        $Record.destination.project_room -cne 'Doc Scan' -or
        $Record.destination.task_id -cne '01a029bf-8534-7b73-a330-55015eb2a722' -or
        $Record.destination.machine -cne 'OFFICEASSIST' -or $Record.state -cne 'Queued' -or
        $Record.receipt -or $Record.result -or $Record.attempt_count -ne 3 -or $Record.max_attempts -ne 3){return $false}
    $a=@($Record.attempts)
    $ids=@('49e711c01d79407f9c4f1e7409f42d71','dispatcher-officeassist-prmsg-doc-scan-rollback-review-20260824-001-2','dispatcher-officeassist-prmsg-doc-scan-rollback-review-20260824-001-3')
    if($a.Count -ne 3){return $false}
    for($i=0;$i -lt 3;$i++){
        $outcome=if($i -eq 0){'DeliveryAmbiguous'}else{'NotDelivered'}
        if($a[$i].attempt_id -cne $ids[$i] -or $a[$i].outcome -cne $outcome){return $false}
        try{
            $start=[DateTimeOffset]::Parse([string]$a[$i].started_at_utc)
            $end=[DateTimeOffset]::Parse([string]$a[$i].completed_at_utc)
            if($end -lt $start -or $end -gt [DateTimeOffset]::UtcNow.AddMinutes(-30)){return $false}
        }catch{return $false}
    }
    if(@($Record.events|Where-Object event -notin @('Created','DeliveryAttemptStarted','DeliveryAttemptCompleted','AdministrativelyRetired')).Count){return $false}
    return $true
}
function Test-PrExhaustedAmbiguousRecord($Record,[int]$MinimumAgeMinutes=30) {
    if($MinimumAgeMinutes -lt 1 -or !(Get-PrMessageHashEvidence $Record).valid -or
        $Record.authoritative -ne $true -or $Record.state -cne 'Delivery Ambiguous' -or
        $Record.receipt -or $Record.result -or [int]$Record.max_attempts -lt 1 -or
        [int]$Record.attempt_count -ne [int]$Record.max_attempts){return $false}
    $attempts=@($Record.attempts)
    if($attempts.Count -ne [int]$Record.attempt_count -or
        @($attempts|Where-Object {$_.outcome -eq 'Pending' -or [string]::IsNullOrWhiteSpace([string]$_.completed_at_utc)}).Count -or
        !@($attempts|Where-Object outcome -eq 'DeliveryAmbiguous').Count){return $false}
    try{
        $latest=@($attempts|ForEach-Object{[DateTimeOffset]::Parse($_.completed_at_utc)}|Sort-Object -Descending|Select-Object -First 1)[0]
        return (([DateTimeOffset]::UtcNow-$latest).TotalMinutes -ge $MinimumAgeMinutes)
    }catch{return $false}
}
function Test-PrAuthorizedStatusCancellationRecord($Record,[int]$MinimumAgeMinutes=30) {
    if($MinimumAgeMinutes -lt 1 -or !(Get-PrMessageHashEvidence $Record).valid -or
        $Record.authoritative -ne $true -or $Record.message_type -cne 'status' -or
        $Record.state -cne 'Delivery Ambiguous' -or $Record.receipt -or $Record.result -or
        $Record.administrative_closure -or [int]$Record.max_attempts -lt 1 -or
        [int]$Record.attempt_count -lt 1 -or [int]$Record.attempt_count -ge [int]$Record.max_attempts -or
        $Record.authorization.business_action_authorized -ne $false -or
        $Record.authorization.production_claims_authorized -ne $false -or
        $Record.payload.status -cne 'Blocked' -or $Record.payload.business_action_performed -ne $false -or
        [int]$Record.payload.production_claims -ne 0 -or [int]$Record.payload.forced_runs -ne 0 -or
        [int]$Record.payload.live_automation_calls -ne 0){return $false}
    $attempts=@($Record.attempts)
    if($attempts.Count -ne [int]$Record.attempt_count -or
        @($attempts|Where-Object {$_.outcome -eq 'Pending' -or [string]::IsNullOrWhiteSpace([string]$_.completed_at_utc)}).Count -or
        !@($attempts|Where-Object outcome -eq 'DeliveryAmbiguous').Count){return $false}
    try{
        $latest=@($attempts|ForEach-Object{[DateTimeOffset]::Parse($_.completed_at_utc)}|Sort-Object -Descending|Select-Object -First 1)[0]
        return (([DateTimeOffset]::UtcNow-$latest).TotalMinutes -ge $MinimumAgeMinutes)
    }catch{return $false}
}
function Test-PrAcknowledgedStatusCancellationRecord($Record,[string]$AttemptId,[int]$MinimumAgeMinutes=30) {
    if($MinimumAgeMinutes -lt 1 -or [string]::IsNullOrWhiteSpace($AttemptId) -or
        !(Get-PrMessageHashEvidence $Record).valid -or $Record.authoritative -ne $true -or
        $Record.message_type -cne 'status' -or $Record.state -cne 'Delivery Attempted' -or
        $Record.receipt -or $Record.result -or $Record.administrative_closure -or
        [int]$Record.max_attempts -lt 1 -or [int]$Record.attempt_count -lt 1 -or
        [int]$Record.attempt_count -ge [int]$Record.max_attempts -or
        $Record.authorization.business_action_authorized -ne $false -or
        $Record.authorization.production_claims_authorized -ne $false -or
        $Record.payload.business_action_performed -ne $false -or
        [int]$Record.payload.production_claims -ne 0 -or [int]$Record.payload.forced_runs -ne 0){return $false}
    $attempts=@($Record.attempts)
    $matching=@($attempts|Where-Object attempt_id -CEQ $AttemptId)
    if($attempts.Count -ne [int]$Record.attempt_count -or $matching.Count -ne 1 -or
        $matching[0].outcome -cne 'Pending' -or $null -ne $matching[0].completed_at_utc -or
        [string]::IsNullOrWhiteSpace([string]$matching[0].started_at_utc)){return $false}
    try{
        $startedValue=$matching[0].started_at_utc
        $started=if($startedValue -is [DateTimeOffset]){$startedValue}elseif($startedValue -is [DateTime]){[DateTimeOffset]$startedValue}else{[DateTimeOffset]::Parse([string]$startedValue)}
        return (([DateTimeOffset]::UtcNow-$started).TotalMinutes -ge $MinimumAgeMinutes)
    }catch{return $false}
}
# Wes approved only these two synthetic requests on 2026-12-16. The byte
# digests pin the entire reviewed histories, including both replacements.
function Get-PrRetirementPair([string]$Id) {
    switch -CaseSensitive ($Id) {
        'prmsg-email-monitor-officeassist-validation-20260904-001' {
            [pscustomobject]@{
                hash='3284a6510ae6fb814f2327c099a97d895bd617b34ec0e22a5023e2d389f2f550'
                before='B1E398CC033EEA85D7ABC5CF4674B876D92DD6320E42A6FD1FDC058ACBFF334F'
                successor='prmsg-email-monitor-officeassist-validation-20260905-002'
                successor_hash='ea9b581bf4c3eded66164c08aa964d04082a60fcecafac7f38f0d3818e9be171'
                successor_file='7694919DBB20903922AF204B2D3DBD410C07748B7C7EB0EA4A0A24DFEB8DF06B'
                attempts=1
            }
        }
        'prmsg-jean-email-monitor-create-wesstudio-worker-validation-20260914-001' {
            [pscustomobject]@{
                hash='65af9c441b89970993ced17b4892e389e70c9d70b3bf7d9e3b6a5a9e281564d3'
                before='ADFAF17B1F4D18593C6FADBD821D5CE0105467ACFCC08EBD0961B629B220598F'
                successor='prmsg-jean-email-monitor-create-wesstudio-worker-validation-20260914-002'
                successor_hash='e142ca0be76a4e49ab4569d5ebd5dedbace1bbd8b09c31b02f9b8400d3332b19'
                successor_file='280198AE29AB880936AFBB48A4E1C9E71D839B3F6346D0CECC5B2259E95DEE46'
                attempts=0
            }
        }
    }
}
function Test-PrRetirementOriginal($Record,$Pair) {
    if(!$Pair -or $Record.payload_hash -cne $Pair.hash -or $Record.dispatch_id -cne $Record.message_id -or
        $Record.state -cne 'Queued' -or $Record.message_type -cne 'request' -or !$Record.authoritative -or
        $Record.destination.task_id -cne '01a03956-fe55-7f62-9c0a-17c18f763320' -or
        $Record.destination.machine -cne 'OFFICEASSIST' -or $Record.destination.project_room -cne 'Email Monitor' -or
        $Record.payload.synthetic_test -isnot [bool] -or !$Record.payload.synthetic_test -or
        $null -ne $Record.receipt -or $null -ne $Record.result -or $Record.max_attempts -ne 1 -or
        $Record.attempt_count -ne $Pair.attempts -or @($Record.attempts).Count -ne $Pair.attempts){return $false}
    if($Pair.attempts -and ($Record.attempts[0].attempt_id -cne 'wesstudio-email-monitor-officeassist-validation-20260904-001-attempt-001' -or
        $Record.attempts[0].outcome -cne 'NotDelivered')){return $false}
    return (Test-PrMessageHashValid $Record)
}
# Retired transport identities remain reserved even if an old queued copy
# resurfaces. This is distinct from a hold on a whole destination.
function Get-PrRetiredNoticeId {
    'prmsg-email-monitor-invoice-entry-capitalone-6426-statement-20261212-001'
}
function Get-PrRetiredRepairId {
    'prmsg-codex-environment-handoff-repair-20261008-doc-scan-001'
}
function Test-PrRetiredNotice($Id,$Dispatch,$Attempt) {
    $notice = Get-PrRetiredNoticeId
    $repair = Get-PrRetiredRepairId
    return ($Id -ieq $notice -or $Dispatch -ieq $notice -or $Attempt -ieq 'lt-785d0632b11d428481c2ba172bf04e4c' -or
        $Id -ieq $repair -or $Dispatch -ieq $repair -or $Attempt -ieq 'lt-c6c8cb86d9e64488a05fbb9504ffa46a')
}
function Test-PrAdministrativeClosure($Record) {
    $c=$Record.administrative_closure
    if(!$c -or $c.schema_version -ne 1 -or
        $c.message_id -cne $Record.message_id -or $c.payload_hash -cne $Record.payload_hash -or
        $c.authorized_by -cne 'Wes' -or [string]::IsNullOrWhiteSpace([string]$c.actor_task_id) -or
        $c.delivery_claimed -isnot [bool] -or $c.delivery_claimed -ne $false -or
        $c.business_completion_claimed -isnot [bool] -or $c.business_completion_claimed -ne $false){return $false}
    try{[void][DateTimeOffset]::Parse($c.closed_at_utc)}catch{return $false}
    if($c.disposition -ceq 'DocScanWakeRetired'){
        $originalAttempt=$Record.attempts[0]
        return ($Record.message_id -ceq 'prmsg-codex-environment-handoff-repair-20261008-doc-scan-001' -and $Record.dispatch_id -ceq $Record.message_id -and
            $Record.payload_hash -ceq 'f7717d084932ae1b28fc8801ed7522874f975589a101980bfa5295714e014bd9' -and $Record.state -ceq 'Administratively Retired' -and
            $Record.message_type -ceq 'improvement' -and $Record.destination.task_id -ceq '01a07d59-9052-7623-a03c-f2b80b9116e0' -and
            $Record.attempt_count -eq 1 -and $Record.max_attempts -eq 1 -and @($Record.attempts).Count -eq 1 -and !$Record.receipt -and !$Record.result -and
            $originalAttempt.attempt_id -ceq 'lt-c6c8cb86d9e64488a05fbb9504ffa46a' -and $originalAttempt.outcome -ceq 'Pending' -and !$originalAttempt.completed_at_utc -and
            $originalAttempt.transport_generation -ceq '0.4.0' -and $originalAttempt.transport_owner -ceq 'low-token-officeassist' -and
            $c.before_sha256 -ceq '8EF66B1558BF955F02772221E4B342383E3E41A9F3A9512157DDEF9D9308697B' -and $c.attempt_id -ceq 'lt-c6c8cb86d9e64488a05fbb9504ffa46a' -and $c.queue_message_id -ceq '01a1ea06-ed7a-79e1-8b1d-24be7b1e97d5' -and $c.observed_turn -ceq '01a1ea07-1253-7d90-b635-fb6f60c0ce7f' -and
            $c.actor_task_id -ceq '01a09d84-a309-7591-a790-e770fcb53dee' -and $c.actor_machine -ceq 'OFFICEASSIST' -and
            $c.original_state -ceq 'Delivery Attempted' -and $Record.events.Count -eq 3 -and $Record.events[2].event -ceq 'AdministrativeRetirement')
    }
    if($c.disposition -ceq 'CapitalOneNoticeRetired'){
        return ($Record.message_id -ceq (Get-PrRetiredNoticeId) -and $Record.dispatch_id -ceq $Record.message_id -and
            $Record.payload_hash -ceq 'f50f5cf464ba3f9c0929d66018c4b9f00a264e424c85c9b2e48665ffc2f674f6' -and $Record.state -ceq 'Administratively Retired' -and
            $Record.authoritative -is [bool] -and $Record.authoritative -and
            $Record.destination.machine -ceq 'OFFICEASSIST' -and $Record.destination.project_room -ceq 'Invoice Entry' -and
            $Record.destination.task_id -ceq '01a03956-fa4f-77c1-9ab7-f709e5f1174e' -and
            ($Record.attempt_count -is [int] -or $Record.attempt_count -is [long]) -and $Record.attempt_count -eq 0 -and
            $Record.attempts -is [array] -and $Record.attempts.Count -eq 0 -and
            $Record.PSObject.Properties['receipt'] -and $null -eq $Record.receipt -and
            $Record.PSObject.Properties['result'] -and $null -eq $Record.result -and
            $c.before_sha256 -ceq '5E39B94DA464B87B81A2C9309415F2C5376E268DDDB25EF44D972A48E92FAE6D' -and $c.local_attempt_id -ceq 'lt-785d0632b11d428481c2ba172bf04e4c' -and $c.claim_outcome -ceq 'unknown' -and
            $c.actor_task_id -ceq '01a09d84-a309-7591-a790-e770fcb53dee' -and $c.actor_machine -ceq 'OFFICEASSIST' -and
            $c.original_state -ceq 'Queued' -and $Record.events -is [array] -and $Record.events.Count -eq 2 -and
            $Record.events[0].event -ceq 'Created' -and $Record.events[1].event -ceq 'AdministrativeRetirement' -and
            (Test-PrMessageHashValid $Record))
    }
    if($c.disposition -ceq 'SupersededSyntheticRetired'){
        $pair=Get-PrRetirementPair $Record.message_id
        return ((Test-PrRetirementOriginal $Record $pair) -and
            $c.actor_task_id -ceq '01a05d0c-8031-7d92-9474-ab2330008ddb' -and $c.actor_machine -ceq 'WES-VIDEOEDITOR' -and
            $c.actor_project_room -ceq 'PR Messaging Dispatcher' -and $c.original_state -ceq 'Queued' -and
            $c.authorization_reference -ceq 'Wes 2026-12-16 A1 and A2 only' -and
            $c.before_sha256 -ceq $pair.before -and $c.superseded_by -ceq $pair.successor -and
            $c.successor_payload_hash -ceq $pair.successor_hash -and $c.successor_sha256 -ceq $pair.successor_file)
    }
    if($c.disposition -ceq 'ObsoleteRollbackRetired'){
        return ((Test-PrObsoleteRollbackRecord $Record) -and
            $c.actor_project_room -ceq 'PR Messaging Dispatcher' -and
            $c.actor_task_id -ceq '01a09d84-a309-7591-a790-e770fcb53dee' -and
            $c.transport_owner_task_id -ceq $c.actor_task_id -and $c.actor_machine -ceq 'OFFICEASSIST' -and
            $c.transport_owner -ceq 'low-token-officeassist' -and $c.transport_generation -ceq '0.4.0' -and
            $c.original_state -ceq 'Queued' -and $c.delivery_status -ceq 'Unresolved' -and
            $c.authorization_reference -ceq 'Wes explicitly cancelled and authorized administrative retirement in Jean Wright on September 25, 2026.' -and
            $c.record_version_before -cmatch '^[0-9a-f]{64}$')
    }
    if($c.disposition -ceq 'SupersededUndelivered'){
        return ((Test-PrSupersededRecord $Record) -and
            $c.superseded_by -ceq 'prmsg-invoice-entry-poyner-spruill-qb-existence-audit-20260831-002' -and
            $c.actor_task_id -ceq '01a05d0c-8031-7d92-9474-ab2330008ddb')
    }
    if($c.disposition -ceq 'ExhaustedAmbiguousUndelivered'){
        return ((Test-PrExhaustedAmbiguousRecord $Record 1) -and
            ![string]::IsNullOrWhiteSpace([string]$c.authorization_reference) -and
            $c.actor_project_room -ceq 'PR Messaging Dispatcher' -and
            $c.actor_task_id -ceq $c.transport_owner_task_id -and
            $c.actor_machine -ceq $Record.destination.machine -and
            $c.transport_owner -cmatch '^low-token-[a-z0-9-]+$' -and
            ![string]::IsNullOrWhiteSpace([string]$c.transport_generation))
    }
    if($c.disposition -ceq 'IntegrityFailureQuarantined'){
        $hashes=Get-PrMessageHashEvidence $Record
        return (!$hashes.valid -and (Test-PrMessageStructurallyTerminal $Record) -and
            $c.observed_default_hash -ceq $hashes.default_hash -and
            $c.observed_html_hash -ceq $hashes.html_hash -and
            ![string]::IsNullOrWhiteSpace([string]$c.authorization_reference) -and
            $c.actor_project_room -ceq 'PR Messaging Dispatcher' -and
            $c.actor_task_id -ceq $c.transport_owner_task_id -and
            $c.actor_machine -ceq $Record.destination.machine -and
            $c.transport_owner -cmatch '^low-token-[a-z0-9-]+$' -and
            ![string]::IsNullOrWhiteSpace([string]$c.transport_generation))
    }
    if($c.disposition -ceq 'AuthorizedStatusCancelled'){
        $withoutClosure=$Record|ConvertTo-Json -Depth 30|ConvertFrom-Json
        $withoutClosure.PSObject.Properties.Remove('administrative_closure')
        return ((Test-PrAuthorizedStatusCancellationRecord $withoutClosure 1) -and
            ![string]::IsNullOrWhiteSpace([string]$c.authorization_reference) -and
            $c.actor_project_room -ceq 'PR Messaging Dispatcher' -and
            $c.actor_task_id -ceq $c.transport_owner_task_id -and
            $c.actor_machine -ceq $Record.destination.machine -and
            $c.transport_owner -cmatch '^low-token-[a-z0-9-]+$' -and
            ![string]::IsNullOrWhiteSpace([string]$c.transport_generation) -and
            $c.delivery_status -ceq 'Unresolved')
    }
    if($c.disposition -ceq 'AcknowledgedStatusCancelled'){
        $withoutClosure=$Record|ConvertTo-Json -Depth 30|ConvertFrom-Json
        $withoutClosure.PSObject.Properties.Remove('administrative_closure')
        return ((Test-PrAcknowledgedStatusCancellationRecord $withoutClosure ([string]$c.attempt_id) 1) -and
            ![string]::IsNullOrWhiteSpace([string]$c.authorization_reference) -and
            $c.actor_project_room -ceq 'PR Messaging Dispatcher' -and
            $c.actor_task_id -ceq $c.transport_owner_task_id -and
            $c.actor_machine -ceq $Record.destination.machine -and
            $c.transport_owner -cmatch '^low-token-[a-z0-9-]+$' -and
            ![string]::IsNullOrWhiteSpace([string]$c.transport_generation) -and
            $c.submission_status -ceq 'QueueAcknowledgedAwaitingReceipt' -and
            $c.queue_message_id -cmatch '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' -and
            $c.evidence_sha256 -cmatch '^[0-9a-f]{64}$' -and
            $c.delivery_status -ceq 'Unresolved')
    }
    return $false
}
