# Called only after the existing local harness has produced one simulated
# submission, a real fixture receipt, and a no-action completion.
[CmdletBinding()]
param([string]$Path,$Decision,[string]$Attempt,[string]$StatePath,[string]$Scratch,
      [string]$Pending,[string]$Accepted,[string]$Processing)
$ErrorActionPreference='Stop'
$pilot=switch -CaseSensitive ($Decision.id){
    'test-em-invoice-1e70318f5f2645c481c8f7688759a4b9' {'pilot-1e70318f'}
    'test-em-invoice-867cd6f047c34273a54e294bf9d9da38' {'pilot-867cd6f0'}
    default {throw 'Unknown readback fixture'}
}
if($Scratch -notmatch '^[A-Za-z]:\\.+\\phase6j-[a-f0-9]{32}\.tmp$' -or
   $Scratch -cne $env:TEMP -or $env:LOCALAPPDATA -cne $Scratch -or $env:BYH_PHASE6N_FIXTURE -cne 'local-only' -or
   $Path -cne "$Scratch\queue\records\$($Decision.id).json" -or
   $StatePath -cne "$Scratch\BuyYourHome\PRMessaging\low-token\$pilot\state"){throw 'Local fixture only'}
$finalJson=[IO.File]::ReadAllText($Path)
function Get-EvidenceSnapshot {
    $snapshot=@(foreach($file in Get-ChildItem -LiteralPath $Scratch -Recurse -File -Force | Sort-Object FullName){
        $file.FullName+':'+(Get-FileHash -LiteralPath $file.FullName).Hash
    })
    Get-LtVersion $snapshot
}
$baseline=Get-EvidenceSnapshot
$record=Read-LtJson $Path
$submitted=@((Read-LtJson "$StatePath\journal.json").entries|Where-Object message_id -CEQ $Decision.id)
if($submitted.Count -ne 1 -or $submitted[0].phase -cne 'submitted' -or $submitted[0].attempt_id -cne $Attempt -or
   $record.attempt_count -ne 1 -or @(Get-ChildItem "$StatePath\submissions").Count -ne 37 -or
   @(Get-ChildItem "$StatePath\cli-*.json").Count -ne 1){throw 'Fixture submission count'}
$normal=Wait-PilotConfirmation $Path $Decision $Attempt
if($normal.reads -ne 1 -or $normal.read_errors -or (Get-LtVersion $normal.record) -cne (Get-LtVersion $record)){throw 'Normal read'}
'PASS single completed read'

# Obtain a real Windows PowerShell Get-Content sharing violation. Keep the
# production delay and reader. Release the lock after the first warning.
$stream=[IO.File]::Open($Path,'Open','Read','None')
try{
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $recovered=Wait-PilotConfirmation $Path $Decision $Attempt 3>&1 | ForEach-Object {
        if($_ -is [Management.Automation.WarningRecord]){$stream.Dispose()}else{$_}
    }
    if($recovered.reads -ne 2 -or $recovered.read_errors -ne 1 -or $timer.ElapsedMilliseconds -lt 1000 -or
       (Get-LtVersion $recovered.record) -cne (Get-LtVersion $record)){throw 'Sharing violation recovery'}
}finally{$stream.Dispose()}
'PASS real sharing violation and recovery'

# Virtual time and scheduled reads are scoped to this test script.
function Get-PilotElapsedMs($Clock){$script:ms}
function Start-Sleep([int]$Milliseconds){
    if($Milliseconds -le 0 -or ($script:ms+$Milliseconds) -gt 120000){throw 'Invalid wait'}
    $script:waits+=$Milliseconds
    $script:ms+=$Milliseconds
}
function Get-Content {
    [CmdletBinding()]param([string]$LiteralPath,[switch]$Raw,[string]$Encoding)
    if($LiteralPath -cne $Path -or !$Raw -or $Encoding -cne 'UTF8' -or $ErrorActionPreference -ne 'Stop'){
        throw 'Wrong read'
    }
    $step=$script:sequence[$script:reads]
    $script:reads++
    switch -CaseSensitive ($step){
        'denied' {throw [UnauthorizedAccessException]::new('Access denied')}
        'io' {throw [IO.IOException]::new('Other I/O error')}
        'lock' {throw [IO.IOException]::new('Lock violation',-2147024863)}
        'missing' {throw [IO.FileNotFoundException]::new('Missing record')}
        'last' {$script:ms=119900;throw [UnauthorizedAccessException]::new('Near deadline')}
        'late' {$script:ms=120001;return $finalJson}
        'done' {return $finalJson}
        'pending' {return $Pending}
        'accepted' {return $Accepted}
        'processing' {return $Processing}
        default {if($null -eq $step){throw 'Unexpected read'};return $step}
    }
}
function Test-Poll($Name,[object[]]$Steps,[string]$Expected,[int]$ReadCount,[int]$Failures=0,$ExpectedRecord=$record){
    $script:sequence=$Steps
    $script:reads=0
    $script:ms=0
    $script:waits=@()
    $errorText=''
    $answer=$null
    try{$answer=Wait-PilotConfirmation $Path $Decision $Attempt 3>$null}catch{$errorText=$_.Exception.Message}
    if($script:reads -ne $ReadCount){throw "$Name read count $script:reads. $errorText"}
    if($Expected){
        if(!$errorText -or $errorText -notmatch $Expected -or $answer){throw "$Name expected $Expected. Got $errorText"}
    }elseif($errorText -or $answer.reads -ne $ReadCount -or $answer.read_errors -ne $Failures -or
        (Get-LtVersion $answer.record) -cne (Get-LtVersion $ExpectedRecord)){throw "$Name incorrect recovery. $errorText"}
    "PASS $Name"
}
Test-Poll 'access denial before acceptance' @('denied','pending','accepted','processing','done') '' 5 1
Test-Poll 'repeated state after a read error' @('accepted','lock','accepted','done') '' 4 1
Test-Poll 'missing intermediate observations' @('pending','lock','done') '' 3 1
Test-Poll 'last permitted recovery' @('denied','denied','denied','done') '' 4 3
if(($script:waits -join ',') -cne '1000,2000,4000'){throw 'Backoff drift'}
Test-Poll 'persistent denial' @('denied','denied','denied','denied','done') 'Confirmation unavailable.*read_errors=4' 4
Test-Poll 'intermittent failures share one budget' @('denied','pending','denied','accepted','lock','processing','denied','done') 'Confirmation unavailable.*last_state=Processing' 7
Test-Poll 'no polling past original deadline' (@('pending')*60+@('done')) 'Confirmation timeout' 60
Test-Poll 'clip final wait' @('last','done') 'Confirmation timeout' 1
if($script:ms -ne 120000 -or $script:waits[0] -ne 100){throw 'Deadline clipping'}
Test-Poll 'completion returned after deadline' @('late') 'Confirmation timeout' 1
Test-Poll 'unrecognized I/O' @('io','done') 'Other I/O error' 1
Test-Poll 'missing file' @('missing','done') 'Missing record' 1
Test-Poll 'bad JSON' @('{"broken":','done') 'JSON|Invalid|Unrecognized' 1
Test-Poll 'empty content' @('','done') 'Invalid confirmation JSON' 1
Test-Poll 'state regression' @('processing','denied','accepted','done') 'history changed' 3
function Change-Json($Json,[scriptblock]$Edit){
    $copy=ConvertFrom-Json -InputObject $Json
    & $Edit $copy
    ConvertTo-Json -InputObject $copy -Depth 30 -Compress
}
$padded=Change-Json $Pending {
    $args[0].events[0].at_utc='2026-12-21T02:31:27.0402600Z'
    $args[0].attempts[0].started_at_utc='2026-12-21T02:32:00.0000000Z'
}
$short=Change-Json $Accepted {
    $args[0].events[0].at_utc='2026-12-21T02:31:27.04026Z'
    $args[0].attempts[0].started_at_utc='2026-12-21T02:32:00Z'
    $args[0].attempts[0].completed_at_utc='2026-12-21T02:33:00Z'
    $args[0].receipt.accepted_at_utc='2026-12-21T02:33:00.1Z'
}
$paddedFinal=Change-Json $finalJson {
    $args[0].events[0].at_utc='2026-12-21T02:31:27.0402600Z'
    $args[0].attempts[0].started_at_utc='2026-12-21T02:32:00.0000000Z'
    $args[0].attempts[0].completed_at_utc='2026-12-21T02:33:00.0000000Z'
    $args[0].receipt.accepted_at_utc='2026-12-21T02:33:00.1000000Z'
    $args[0].result.completed_at_utc='2026-12-21T02:34:00.0000000Z'
}
Test-Poll 'timestamp precision across hosts' @($padded,$short,$paddedFinal) '' 3 0 (ConvertFrom-Json $paddedFinal)
Test-Poll 'changed instant' @($padded,$short.Replace('.04026Z','.0402601Z'),'done') 'history changed' 2
Test-Poll 'wrong message' @((Change-Json $Pending {$args[0].message_id='wrong'}),'done') 'identity mismatch' 1
Test-Poll 'changed payload' @((Change-Json $Pending {$args[0].payload.synthetic_test=$false}),'done') 'identity mismatch' 1
Test-Poll 'different attempt' @('denied',(Change-Json $Pending {$args[0].attempts[0].attempt_id='wrong'}),'done') 'attempt conflict' 2
Test-Poll 'wrong generation' @((Change-Json $Processing {$args[0].attempts[0].transport_generation='other'}),'done') 'attempt conflict' 1
Test-Poll 'additional attempt' @((Change-Json $Pending {$args[0].attempts+=$args[0].attempts[0];$args[0].attempt_count=2}),'done') 'attempt conflict' 1
Test-Poll 'ambiguous outcome' @((Change-Json $Pending {$args[0].state='Delivery Ambiguous'}),'done') 'attempt conflict' 1
Test-Poll 'unexpected receipt' @((Change-Json $Pending {$args[0].receipt=$record.receipt}),'done') 'Pending evidence conflict' 1
Test-Poll 'premature result' @((Change-Json $Accepted {$args[0].result=$record.result}),'done') 'Premature result' 1
Test-Poll 'incorrect recipient' @((Change-Json $Accepted {$args[0].receipt.task_id='wrong'}),'done') 'receipt conflict' 1
Test-Poll 'unbound receipt' @((Change-Json $Accepted {$r=$args[0].receipt;$r.payload_hash=$r.message_id=$r.dispatch_id=$null}),'done') 'receipt conflict' 1
Test-Poll 'wrong event actor' @((Change-Json $Accepted {$args[0].events[2].actor.task_id='wrong'}),'done') 'event conflict' 1
Test-Poll 'changed receipt' @('accepted',(Change-Json $Processing {$args[0].receipt.detail='changed'}),'done') 'history changed' 2
Test-Poll 'changed history' @('pending',(Change-Json $Accepted {$args[0].events[0].detail='changed'}),'done') 'history changed' 2
Test-Poll 'wrong final pilot' @((Change-Json $finalJson {$args[0].result.data.pilot_id='wrong'}),'done') 'Unverified result' 1
Test-Poll 'business action' @((Change-Json $finalJson {$args[0].result.data.business_action_performed=$true}),'done') 'Unverified result' 1
if((Get-EvidenceSnapshot) -cne $baseline){throw 'Fixture files changed during readback tests'}
'PASS no changes to queue, journal, markers, CLI results or other fixture files'
