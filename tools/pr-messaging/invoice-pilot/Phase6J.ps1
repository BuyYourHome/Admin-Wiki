# Shared by the offline test and one-shot launcher. The incoming record is
# created separately by WVE. This module has no Send, retry or scheduling path.
function New-PilotDecision([long]$Start){
    $name='OpenAI.Codex_26.1215.5372.0_x64__2p2nqsd0c76g0'
    [pscustomobject][ordered]@{
        id='test-em-invoice-5de7a0392ad4439d8b1944d7a061c7bd'
        payload='e45dc0cad9a0da6f81ebcc569fd7892422f26ca93f9d71003e104e85a4ef420a'
        approval='Phase6J-single-synthetic-status'
        start=$Start;end=$Start+1800
        cli='EEC68E349BE489DAE916A63C8D63DED1E5ED4467D8938672F48FD8FCD3F47E57'
        package=$name;path="C:\Program Files\WindowsApps\$name\app\resources\codex.exe"
        identity='95-3C-53-C6-7D-53-C6-76-3E-5F-0A-00-00-00-06-00-00-00-00-00-00-00-00-00'
        previous='A493944376205884CD3BCC7B254C123ACCF31A4896DFCCF35CEBFDCD98600D2E'
        entry='928ba347258f249723d11db300c737670430c855ce3c44645497dc6c598172a8'
        record='8fc3b740df1ae17102cb0535d3a1ea29cd227583339d2dd56b437bab931e53b8'
    }
}
function Assert-PilotStart($Decision,$Expected,[long]$Now){
    if($Expected -cnotmatch '^[0-9a-f]{64}$' -or (Get-LtVersion $Decision) -cne $Expected -or
       $Decision.start -gt $Now -or $Now -ge $Decision.start+300 -or $Decision.end-$Decision.start -ne 1800){
        throw 'No current pilot decision'
    }
}
function Assert-StatusIdentity($Record,$Decision){
    if($Record.message_id -cne $Decision.id -or $Record.dispatch_id -cne $Decision.id -or
       $Record.authoritative -isnot [bool] -or !$Record.authoritative -or $Record.max_attempts -ne 1 -or
       $Record.payload_hash -cne $Decision.payload -or (Get-LtPayloadHash $Record) -cne $Decision.payload -or
       !(Get-PrMessageHashEvidence $Record).valid -or $Record.attempt_count -ne @($Record.attempts).Count){
        throw 'Status identity mismatch'
    }
}
function Assert-QueuedStatus($Record,$Decision){
    Assert-StatusIdentity $Record $Decision
    if($Record.state -cne 'Queued' -or $Record.receipt -or $Record.result -or $Record.attempt_count -ne 0 -or
       @($Record.events).Count -ne 1 -or $Record.events[0].event -cne 'Created' -or
       [DateTimeOffset]::Parse($Record.created_at_utc).ToUnixTimeSeconds() -lt $Decision.start){throw 'Pilot already used or stale'}
}
function Assert-FinalStatus($Record,$Decision,$Attempt){
    Assert-StatusIdentity $Record $Decision
    $d=$Record.destination
    if($Record.state -cne 'Completed' -or $Record.attempt_count -ne 1 -or !$Attempt -or
       $Record.attempts[0].attempt_id -cne $Attempt -or $Record.attempts[0].outcome -cne 'Delivered' -or
       $Record.attempts[0].transport_owner -cne 'low-token-officeassist' -or $Record.attempts[0].transport_generation -cne '0.4.0' -or
       !(Test-LtReceipt $Record) -or $Record.receipt.message_id -cne $Decision.id -or
       $Record.receipt.dispatch_id -cne $Decision.id -or $Record.receipt.payload_hash -cne $Decision.payload -or
       $Record.result.state -cne 'Completed' -or $Record.result.machine -cne $d.machine -or
       $Record.result.data.pilot_id -cne $Decision.id -or $Record.result.data.business_action_performed -isnot [bool] -or
       $Record.result.data.business_action_performed){throw 'Unverified result'}
    if(($Record.events.event -join ',') -cne 'Created,DeliveryAttemptStarted,Accepted,ProcessingStarted,FinalResult'){throw 'Lifecycle mismatch'}
    foreach($e in $Record.events[2..4]){
        if($e.actor.task_id -cne $d.task_id -or $e.actor.machine -cne $d.machine -or
           $e.actor.project_room -cne $d.project_room){throw 'Event actor mismatch'}
    }
}
function New-PilotTree($Templates,$Target,$Prior,$Decision,$DecisionHash){
    Assert-PilotStart $Decision $DecisionHash ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
    $cfg=Read-LtJson "$Prior\config.json"
    $pkg="$Target\low-token"
    New-Item -ItemType Directory -Path $Target -ErrorAction Stop | Out-Null
    $gate="if([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() -lt $($Decision.start) -or [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() -ge $($Decision.end) -or `$env:BYH_PHASE6J -cne '$DecisionHash'){throw 'OutsidePilotWindow'}"
    $entries=0;$policies=0
    foreach($line in [IO.File]::ReadAllLines("$Templates\SHA256SUMS")){
        $hash,$key=$line -split '  ',2
        $key=$key.Replace('/','\')
        $to=Join-Path $Target $key
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $to))
        $bytes=[IO.File]::ReadAllBytes((Join-Path $Templates $key))
        $sha=[Security.Cryptography.SHA256]::Create()
        try{if([BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') -ine $hash){throw 'Template changed'}}finally{$sha.Dispose()}
        $text=[Text.Encoding]::UTF8.GetString($bytes)
        if($text.Contains("throw 'UnboundPhase6J'")){
            $text=$text.Replace("throw 'UnboundPhase6J'",$gate)
            $entries++
        }
        if($text.Contains('UNBOUND_PHASE6J')){
            $text=$text.Replace('UNBOUND_PHASE6J',$DecisionHash)
            $policies++
        }
        [IO.File]::WriteAllBytes($to,[Text.Encoding]::UTF8.GetBytes($text))
    }
    if($entries -ne 4 -or $policies -ne 2){throw 'Missing policy'}
    [IO.File]::Copy("$Prior\holds.json","$pkg\holds.json",$false)
    $cfg.release='0.4.16-rc1'
    $cfg.state_directory="$Target\state"
    $cfg.manifest_directory="$Target\manifests\$($cfg.manifest_set_sha256)"
    $cfg.manager_path="$Target\manager-bundle\Manage-ProjectRoomMessage.ps1"
    $cfg.adapter_path="$pkg\Invoke-CodexQueueAdapter.ps1"
    $cfg.cli_path=$Decision.path
    $cfg.cli_package_full_name=$Decision.package
    $cfg.cli_sha256=$Decision.cli
    $cfg.manager_bundle_sha256=Get-LtManagerBundleHash "$Target\manager-bundle"
    $cfg.manager_sha256=(Get-FileHash -LiteralPath $cfg.manager_path).Hash
    $cfg.adapter_sha256=(Get-FileHash -LiteralPath $cfg.adapter_path).Hash
    $cfg.package_sha256=Get-LtPackageHash $pkg
    $cfg|Add-Member invoice_pilot $Decision
    Write-LtJson "$pkg\config.json" $cfg
    $bound=Read-LtJson "$pkg\config.json"
    Assert-LtManagerBundle $bound $pkg
    Read-LtPinnedManifests $bound $pkg | Out-Null
    if((Get-LtVersion $bound.invoice_pilot) -cne $DecisionHash){throw 'Decision serialization'}
}
function New-PrivateState($Source,$Destination){
    New-Item -ItemType Directory -Path $Destination -ErrorAction Stop | Out-Null
    New-Item -ItemType Directory -Path "$Destination\submissions" -ErrorAction Stop | Out-Null
    $names=@('journal.json','last-cli-result.json')
    foreach($item in Get-ChildItem -LiteralPath "$Source\submissions" -Force){
        if($item.PSIsContainer -or $item.Attributes -band 1024){throw 'Unexpected marker'}
        $names+='submissions\'+$item.Name
    }
    if($names.Count -ne 38){throw 'Marker count drift'}
    foreach($name in $names){
        [IO.File]::Copy("$Source\$name","$Destination\$name",$false)
        if((Get-FileHash -LiteralPath "$Source\$name").Hash -cne (Get-FileHash -LiteralPath "$Destination\$name").Hash){throw 'Snapshot drift'}
    }
}
