# Post-submission only. Caller already verified the CLI reply and marker.
# No worker, queue mutation, journal writes or calls to an external process.
function Get-PilotUtcTicks($Value){
    if($Value -isnot [string] -or $Value -cnotmatch '(Z|\+00:00)$'){throw 'Invalid confirmation timestamp'}
    [DateTimeOffset]::ParseExact($Value,"yyyy-MM-dd'T'HH:mm:ss.FFFFFFFK",
        [cultureinfo]::InvariantCulture,[Globalization.DateTimeStyles]::None).UtcTicks
}
function Get-PilotHistoryVersion($Items,[string[]]$Fields){
    # PowerShell can remove fractional trailing zeros during serialization.
    # Compare only the named timestamps as instants. Keep original evidence intact.
    $normalized=foreach($item in $Items){
        $copy=$item.PSObject.Copy()
        foreach($field in $Fields){$copy.$field=Get-PilotUtcTicks $item.$field}
        $copy
    }
    Get-LtVersion $normalized
}
function Assert-PilotProgress($Record,$Decision,$Attempt,$Previous){
    Assert-StatusIdentity $Record $Decision
    $stages=@('Delivery Attempted','Accepted','Processing','Completed')
    $index=[array]::IndexOf($stages,$Record.state)
    if($index -lt 0 -or $Record.attempt_count -ne 1 -or $Record.attempts -isnot [array] -or
       $null -ne $Record.administrative_closure){throw 'Confirmation attempt conflict'}
    $a=$Record.attempts[0]
    if(!$Attempt -or $a.attempt_id -cne $Attempt -or $a.transport_owner -cne 'low-token-officeassist' -or
       $a.transport_generation -cne '0.4.0'){throw 'Confirmation attempt conflict'}
    $started=Get-PilotUtcTicks $a.started_at_utc

    $events=@('Created','DeliveryAttemptStarted','Accepted','ProcessingStarted','FinalResult')
    $dispatcher=@{project_room='PR Messaging Dispatcher';task_id='01a09d84-a309-7591-a790-e770fcb53dee';machine='OFFICEASSIST'}
    $actors=@($Record.source,$dispatcher,$Record.destination,$Record.destination,$Record.destination)
    if($Record.events -isnot [array] -or $Record.events.Count -ne ($index+2) -or
       $Record.events[1].detail -cne $Attempt){throw 'Confirmation history conflict'}
    for($i=0;$i -lt $Record.events.Count;$i++){
        $event=$Record.events[$i]
        [void](Get-PilotUtcTicks $event.at_utc)
        if($event.event -cne $events[$i] -or $event.actor.task_id -cne $actors[$i].task_id -or
           $event.actor.machine -cne $actors[$i].machine -or $event.actor.project_room -cne $actors[$i].project_room){
            throw 'Confirmation event conflict'
        }
    }
    if($Previous){
        # A poll can skip states, but observed evidence cannot be withdrawn or rewritten.
        $n=$Previous.events.Count
        $dates=@('started_at_utc','completed_at_utc')
        if($Record.events.Count -lt $n -or $started -ne (Get-PilotUtcTicks $Previous.attempts[0].started_at_utc) -or
           (Get-PilotHistoryVersion $Previous.events at_utc) -cne (Get-PilotHistoryVersion $Record.events[0..($n-1)] at_utc) -or
           ($Previous.receipt -and (
            (Get-PilotHistoryVersion $Previous.receipt accepted_at_utc) -cne (Get-PilotHistoryVersion $Record.receipt accepted_at_utc) -or
            (Get-PilotHistoryVersion $Previous.attempts $dates) -cne (Get-PilotHistoryVersion $Record.attempts $dates)))){
            throw 'Confirmation history changed'
        }
    }
    if($index -lt 3 -and $null -ne $Record.result){throw 'Premature result'}
    if($index -eq 0){
        if($a.outcome -cne 'Pending' -or $null -ne $a.completed_at_utc -or $null -ne $Record.receipt){
            throw 'Pending evidence conflict'
        }
        return
    }
    $receipt=$Record.receipt
    if($receipt -is [array] -or $a.outcome -cne 'Delivered' -or !$a.completed_at_utc -or !(Test-LtReceipt $Record) -or
       $receipt.message_id -cne $Decision.id -or $receipt.dispatch_id -cne $Decision.id -or
       $receipt.payload_hash -cne $Decision.payload){throw 'Confirmation receipt conflict'}
    if((Get-PilotUtcTicks $a.completed_at_utc) -lt $started -or
       (Get-PilotUtcTicks $receipt.accepted_at_utc) -lt (Get-PilotUtcTicks $a.completed_at_utc)){
        throw 'Confirmation timestamp conflict'
    }
    if($index -eq 3){
        Assert-FinalStatus $Record $Decision $Attempt
        if($Record.result -is [array] -or !(Test-LtCompleted $Record)){throw 'Confirmation completion conflict'}
    }
}

function Get-PilotElapsedMs($Clock){$Clock.ElapsedMilliseconds}

function Wait-PilotConfirmation([string]$RecordPath,$Decision,[string]$Attempt){
    $ErrorActionPreference='Stop'
    if(!$Attempt -or !$Decision.id -or [IO.Path]::GetFileName($RecordPath) -cne ($Decision.id+'.json')){throw 'Wrong confirmation path or attempt'}
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $limitMs=120000
    $backoff=@(1000,2000,4000)
    $reads=0
    $failures=0
    $previous=$null
    $lastState='unobserved'
    while((Get-PilotElapsedMs $clock) -lt $limitMs){
        $reads++
        $pause=2000
        $readFailed=$false
        try{
            $raw=Get-Content -LiteralPath $RecordPath -Raw -Encoding UTF8 -ErrorAction Stop
        }catch{
            $problem=$_.Exception
            # Permit only access denied, sharing violation and lock violation.
            if($problem -isnot [UnauthorizedAccessException] -and
               !($problem -is [IO.IOException] -and $problem.HResult -in -2147024864,-2147024863)){throw}
            $failures++
            $detail="attempt=$Attempt read=$reads read_errors=$failures last_state=$lastState hresult=$($problem.HResult)"
            if($failures -gt $backoff.Count){throw "Confirmation unavailable. $detail. Reconcile read-only. Do not resend."}
            Write-Warning "Confirmation read failed. $detail"
            $pause=$backoff[$failures-1]
            $readFailed=$true
        }
        if(!$readFailed){
            # Never classify parse, validation or conflicting evidence errors as transient.
            if([string]::IsNullOrWhiteSpace($raw) -or !$raw.TrimStart().StartsWith('{')){throw 'Invalid confirmation JSON'}
            $current=ConvertFrom-Json -InputObject $raw -ErrorAction Stop
            Assert-PilotProgress $current $Decision $Attempt $previous
            if((Get-PilotElapsedMs $clock) -ge $limitMs){break}
            if($current.state -ceq 'Completed'){
                return [pscustomobject]@{record=$current;reads=$reads;read_errors=$failures}
            }
            $previous=$current
            $lastState=$current.state
        }
        $remaining=$limitMs-(Get-PilotElapsedMs $clock)
        if($remaining -le 0){break}
        Start-Sleep -Milliseconds ([math]::Min([long]$pause,[long]$remaining))
    }
    throw "Confirmation timeout. attempt=$Attempt reads=$reads read_errors=$failures last_state=$lastState. Reconcile read-only. Do not resend."
}
