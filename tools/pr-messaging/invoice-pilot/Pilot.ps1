# Appended to both copies of Common.ps1. No grant in review media.
function Assert-PilotConfig($Config,$Id){
    $p=$Config.invoice_pilot
    $pin='UNBOUND_REVIEW_ONLY'
    if($pin -cnotmatch '^[a-f0-9]{64}$' -or (Get-LtVersion $p) -cne $pin){throw 'PilotUnbound'}
    if($Config.release -cne '0.4.16-rc1' -or $Config.expected_machine -cne 'OFFICEASSIST' -or
       $Config.dispatcher_task_id -cne '01a09d84-a309-7591-a790-e770fcb53dee' -or
       $Config.expected_sid -cne 'S-1-5-21-2400897705-814644915-876046736-1010' -or
       $Config.owner -cne 'low-token-officeassist' -or $Config.generation -cne '0.4.0' -or
       $Config.hold_register_sha256 -cne '62d75169b867bfd6d5c61b9e8f209fde972d7b5a6c47ea692f75d2e9cbaf3fea' -or
       $Config.cli_sha256 -ine $p.cli -or $p.cli -notmatch '^[a-f0-9]{64}$' -or
       $Config.cli_package_full_name -cne $p.package -or $Config.cli_path -cne $p.path -or
       $p.id -cnotmatch '^test-em-invoice-[0-9a-f]{32}$' -or $Id -cne $p.id -or
       $p.payload -cnotmatch '^[0-9a-f]{64}$' -or !$p.approval){throw 'PilotScope'}
    $now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    if($p.start -isnot [long] -and $p.start -isnot [int]){throw 'PilotWindow'}
    if($p.end -isnot [long] -and $p.end -isnot [int]){throw 'PilotWindow'}
    if($now -lt $p.start -or $now -ge $p.end -or $p.end-$p.start -gt 1800){throw 'PilotWindow'}
}
function Assert-PilotPeer($Config,$Record){
    Assert-PilotConfig $Config $Record.message_id
    $p=$Config.invoice_pilot
    if($Record.dispatch_id -cne $p.id -or $Record.parent_message_id -or
       $Record.source.project_room -cne 'Email Monitor' -or
       $Record.source.task_id -cne '01a03956-fe55-7f62-9c0a-17c18f763320' -or
       $Record.source.machine -cne 'OFFICEASSIST' -or
       $Record.destination.project_room -cne 'Invoice Entry' -or
       $Record.destination.task_id -cne '01a03956-fa4f-77c1-9ab7-f709e5f1174e' -or
       $Record.destination.machine -cne 'OFFICEASSIST' -or
       $Record.authoritative -isnot [bool] -or !$Record.authoritative -or
       $Record.message_type -cne 'status' -or $Record.max_attempts -ne 1 -or
       $Record.attempt_count -ne @($Record.attempts).Count -or $Record.attempt_count -gt 1 -or
       $Record.payload_hash -cne $p.payload -or !(Get-PrMessageHashEvidence $Record).valid -or
       $Record.authorization.authorized_by -cne 'Wes' -or
       $Record.payload.synthetic_test -isnot [bool] -or !$Record.payload.synthetic_test){throw 'PilotRecord'}
    foreach($v in @($Record.authorization.business_action_authorized,$Record.payload.business_action_authorized,$Record.payload.business_action_performed)){
        if($v -isnot [bool] -or $v){throw 'PilotBusinessAction'}
    }
}
function Get-PilotExclusion($Config,$Holds,$Journal,$Records,$Peer,$Attempt){
    Assert-PilotPeer $Config $Peer
    if($Holds.Count -ne 2){throw 'PilotHolds'}
    Assert-LtHoldEvidence $Config $Holds $Journal $Records
    $h=$Holds[0]
    $p=$Config.invoice_pilot
    if($h.disposition -cne 'claim outcome unknown' -or $h.task_id -cne $Peer.destination.task_id -or
       $h.payload_hash -ceq $p.payload -or $Attempt -iin $Holds.attempt_id -or
       $p.id -iin $Holds.message_id){throw 'PilotCollision'}
    $old=@($Records|Where-Object message_id -CEQ $h.message_id)[0]
    $entry=@($Journal.entries|Where-Object attempt_id -CEQ $h.attempt_id)[0]
    if($old.attempt_count -ne 0 -or $old.state -cne 'Queued' -or
       (Get-LtVersion $old) -cne $p.record -or (Get-LtVersion $entry) -cne $p.entry){throw 'PilotEvidence'}
    foreach($field in 'submission_started_at_utc','submission_completed_at_utc','submission_evidence','outcome'){
        $prop=$entry.PSObject.Properties[$field]
        if(!$prop -or $prop.Name -cne $field -or $null -ne $prop.Value){throw 'PilotJournal'}
    }
    $last=Join-Path $Config.state_directory 'last-cli-result.json'
    $conflict=Get-LtSubmissionConflict $Config.state_directory $entry
    if($conflict -eq 'SubmissionResultInconclusive'){
        $info=Read-LtJson $last
        if(!$p.previous -or (Get-FileHash -LiteralPath $last).Hash -ine $p.previous -or
           $info.message_id -ieq $h.message_id -or $info.attempt_id -ieq $h.attempt_id){throw 'PilotPreviousResult'}
    }elseif($conflict -or $p.previous){throw 'PilotSubmissionConflict'}
    foreach($je in $Journal.entries){
        if($je.phase -ceq 'closed' -or $je.attempt_id -ceq $h.attempt_id){continue}
        if($je.destination_task_id -ieq $h.task_id -and ($je.message_id -cne $p.id -or
           $je.dispatch_id -cne $p.id -or $je.payload_hash -cne $p.payload)){throw 'PilotOutstanding'}
    }
    return $h.attempt_id
}
