# One synthetic status. The separate WVE publisher owns creation.
# Verify and Preflight have no queue access. Execute never resends.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('^[a-fA-F0-9]{64}\z')][string]$ExpectedInventory,
      [ValidateSet('Verify','Preflight','Execute',IgnoreCase=$false)][string]$Operation='Verify',
      [string]$Review='C:\Users\OfficeAssistLogin\Y6-b1972500',
      [long]$StartUtcSeconds,[string]$DecisionHash,[string]$Approval)
$ErrorActionPreference='Stop'
$id='test-em-invoice-867cd6f047c34273a54e294bf9d9da38'
$reviewPin='916bd3ffbe12ae2c6c1f12610d1cc2b63aa09f6a9008e7142907c4b2d959002b'
if($PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1 -or
   $MyInvocation.InvocationName -eq '.' -or $PSScriptRoot -notmatch '^[A-Za-z]:\\' -or
   $Review -notmatch '^[A-Za-z]:\\'){throw 'Use local Windows PowerShell 5.1 -File'}
if($Operation -ceq 'Execute'){
    if($Approval -cne "Wes-approved-Phase6Z-$id" -or $DecisionHash -cnotmatch '^[0-9a-f]{64}\z' -or
        $StartUtcSeconds -le 0){throw 'Missing timed approval'}
}elseif($PSBoundParameters.ContainsKey('Approval') -or $PSBoundParameters.ContainsKey('StartUtcSeconds') -or
        $PSBoundParameters.ContainsKey('DecisionHash')){throw 'Unexpected execution parameters'}
if($Operation -cne 'Verify'){
    if($env:COMPUTERNAME -cne 'OFFICEASSIST' -or $env:BYH_PHASE6J -or $env:BYH_PHASE6T -or
       $env:BYH_PHASE6Y -or $env:BYH_PHASE6N_FIXTURE){throw 'Wrong host or nested invocation'}
    $who=[Security.Principal.WindowsIdentity]::GetCurrent()
    if($who.User.Value -cne 'S-1-5-21-2400897705-814644915-876046736-1010' -or
       ([Security.Principal.WindowsPrincipal]::new($who)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
       $env:LOCALAPPDATA -ine 'C:\Users\OfficeAssistLogin\AppData\Local' -or
       $Review -cne 'C:\Users\OfficeAssistLogin\Y6-b1972500'){throw 'Wrong identity or review location'}
}

# Keep each input open read-only from hashing through use. The two inventories
# live in separate directories. The original preflight remains unmodified.
$inputs=[Collections.Generic.List[IO.FileStream]]::new()
function Open-ZInput($Path,$Hash){
    $item=Get-Item -LiteralPath $Path -Force
    while($item){
        if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Linked input'}
        if($item.PSIsContainer){$item=$item.Parent}else{$item=$item.Directory}
    }
    $stream=[IO.File]::Open($Path,'Open','Read','Read')
    $inputs.Add($stream)
    if((Get-FileHash -InputStream $stream -Algorithm SHA256).Hash -ine $Hash){throw "Input drift $Path"}
}
function Assert-ZEvidence($Evidence){
    $pins=@{
        journal='0A61EE9CD9FEB1BD4B4FD74BFDD740F42ED5099AF92FCBA37A2E6534711ABB64'
        marker='72697C941F8414294F794B60B92C64FB93DDD514984FE821BD00C020657FAF62'
        cli='FB9C9D213452E412350E410E11499F430F558E798469D6779095AF16F1EE02AF'
        health='24DE9561C7F697171D5AB3EBB57BD7CC5DCB13C71F93911AF2CFDFD71EC6851B'
    }
    foreach($key in $pins.Keys){
        if($Evidence.$key -cne $pins[$key]){throw "Phase 6V pin drift $key"}
    }
}
function Assert-ZReady {
    Assert-Tree $installed (Read-Inventory $media)
    if((Get-OfficeSnapshot) -cne $snapshot){throw 'Phase 6H snapshot drift'}
    Assert-PriorPilotFiles $base
    $evidence=Assert-CompletedPilotFiles $base
    Assert-ZEvidence $evidence
    $task=Get-ScheduledTask -TaskPath '\' -TaskName 'BYH PR Messaging Worker - OFFICEASSIST'
    if([string]$task.State -cne 'Disabled' -or $task.Settings.Enabled -ne $false){throw 'Task drift'}
}
function Assert-ZUnused {
    if([IO.Directory]::GetFileSystemEntries($base,'pilot-867cd6f0').Length){throw 'Already started. Reconcile only.'}
}
function Get-ZConfirmation($Config,$Health,$Decision,$RecordPath){
    if(@($Health).Count -ne 1 -or $Health.status -cne 'TickComplete' -or $Health.claim_attempts -ne 1 -or
       $Health.claims -ne 1 -or $Health.adapter_attempts -ne 1 -or $Health.health_write_error -or
       $Health.submissions -ne 1 -or $Health.error -or $Health.failure_phase -or $Health.model_requests -ne 0){
        throw 'Stop and reconcile. Do not retry.'
    }
    $state=$Config.state_directory
    $id=$Decision.id
    $entry=@(foreach($e in (Read-LtJson "$state\journal.json").entries){
        if($e.message_id -ieq $id -or $e.dispatch_id -ieq $id){$e}
    })
    if($entry.Count -ne 1 -or $entry[0].message_id -cne $id -or $entry[0].dispatch_id -cne $id -or
       $entry[0].attempt_id -cnotmatch '^lt-[0-9a-f]{32}\z'){throw 'Missing or conflicting journal entry. No retry.'}
    $attempt=$entry[0].attempt_id
    $ev=$entry[0].submission_evidence
    if($ev.queue_acknowledged -isnot [bool] -or !$ev.queue_acknowledged -or
       $ev.submission_marker_present -isnot [bool] -or !$ev.submission_marker_present -or
       $ev.timed_out -isnot [bool] -or $ev.timed_out -or $ev.exit_code -ne 0 -or
       [IO.Directory]::GetFileSystemEntries("$state\submissions").Length -ne 37 -or
       [IO.Directory]::GetFileSystemEntries($state,'cli-*.json').Length -ne 1){throw 'Uncertain submission. No retry.'}
    Assert-SubmissionFiles $Config $entry[0] $Decision
    $confirmation=Wait-PilotConfirmation $RecordPath $Decision $attempt
    $r=$confirmation.record
    [ordered]@{id=$id;attempt=$attempt;reference=$ev.queue_message_id
        reads=$confirmation.reads;read_errors=$confirmation.read_errors
        state=$r.state;receipt=(Get-LtVersion $r.receipt);result=(Get-LtVersion $r.result)
        private_journal='Submitted, awaiting WVE reconciliation'}
}
function Assert-ZHistory($q,$d){
    Assert-PriorClosure $q
    $old="$q\records\prmsg-email-monitor-invoice-entry-capitalone-6426-statement-20261212-001.json"
    if((Get-FileHash -LiteralPath $old).Hash -cne '5E39B94DA464B87B81A2C9309415F2C5376E268DDDB25EF44D972A48E92FAE6D' -or
       (Get-LtVersion (Read-LtJson $old)) -cne $d.record){throw 'Held record drift'}
    $prior="$q\records\test-em-invoice-1e70318f5f2645c481c8f7688759a4b9.json"
    $v=Read-LtJson $prior
    if((Get-FileHash -LiteralPath $prior).Hash -cne 'D84A3CF9B74F146A6B8EDF87A6FF57F624FAB5D272AFC301C3212F59D8821E62' -or
       (Get-LtVersion $v) -cne 'db65be5c492c56bf8f15aa891f561971404885ef9103021f93da884ee2d77e56' -or
       (Get-LtVersion $v.receipt) -cne '174e5acd4bbdbab076306edd64d9d58a0d2f5033efff8f0df9657c3ca692f136' -or
       (Get-LtVersion $v.result) -cne '3f515705d5b5b2be456da48221cf5839b1e0aef7490dd4400e6751e6eb5b55af' -or
       !(Test-LtCompleted $v) -or (Test-LtDestinationOutstanding $v)){throw 'Phase 6W evidence drift'}
    $o=Read-LtJson "$q\.transport-owners\OFFICEASSIST.json"
    if($o.task_id -cne '01a09d84-a309-7591-a790-e770fcb53dee' -or $o.machine -cne 'OFFICEASSIST' -or
       $o.owner -cne 'low-token-officeassist' -or $o.generation -cne '0.4.0' -or $o.mode -cne 'Live' -or
       $o.sid -cne 'S-1-5-21-2400897705-814644915-876046736-1010'){throw 'Owner drift'}
}
function New-PilotTree($Templates,$Target,$Prior,$Decision,$DecisionHash){
    Assert-PilotStart $Decision $DecisionHash ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
    if((Get-FileHash -LiteralPath "$Templates\SHA256SUMS").Hash -cne 'C1FD3E7D8C640273809DCCA68C4159D2ABB18F0DC1D6C8E264BB5D78D4643D0E'){throw 'Template inventory drift'}
    $cfg=Read-LtJson "$Prior\config.json"
    $pkg="$Target\low-token"
    New-Item -ItemType Directory -Path $Target -ErrorAction Stop | Out-Null
    $gate="if([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() -lt $($Decision.start) -or [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() -ge $($Decision.end) -or `$env:BYH_PHASE6Y -cne '$DecisionHash'){throw 'OutsidePilotWindow'}"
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
        if($text.Contains("throw 'UnboundPhase6Y'")){
            $text=$text.Replace("throw 'UnboundPhase6Y'",$gate)
            $entries++
        }
        if($text.Contains('UNBOUND_PHASE6Y')){
            $text=$text.Replace('UNBOUND_PHASE6Y',$DecisionHash)
            $policies++
        }
        $boundBytes=[Text.Encoding]::UTF8.GetBytes($text)
        $stream=[IO.File]::Open($to,'CreateNew','Write','None')
        try{$stream.Write($boundBytes,0,$boundBytes.Length)}finally{$stream.Dispose()}
    }
    if($entries -ne 4 -or $policies -ne 2){throw 'Missing policy'}
    [IO.File]::Copy("$Prior\holds.json","$pkg\holds.json",$false)
    $cfg.release='0.4.16-rc1'
    $cfg.max_tick_seconds=300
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
    if($bound.max_tick_seconds -ne 300){throw 'Private tick budget drift'}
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

function Assert-PriorClosure($Queue){
    $id='test-em-invoice-5de7a0392ad4439d8b1944d7a061c7bd'
    $path="$Queue\records\$id.json"
    $pin='05A5865FA826FCDEF7F250815C00156A56317D94912979C89444A8B0943CA27F'
    if((Get-FileHash -LiteralPath $path).Hash -cne $pin){throw 'Prior closure drift'}
    $r=Read-LtJson $path
    if($r.message_id -cne $id -or $r.attempt_count -ne 1 -or $r.receipt -or $r.result -or
        $r.attempts[0].attempt_id -cne 'lt-aecb31636abb42288bb1a38d3861b5e1' -or
        !(Test-PrAdministrativeClosure $r) -or (Test-LtDestinationOutstanding $r) -or
        (Get-FileHash -LiteralPath $path).Hash -cne $pin){throw 'Prior synthetic remains outstanding or changed'}
}

try{
    $index="$PSScriptRoot\PACKAGE.sha256"
    Open-ZInput $index $ExpectedInventory
    $rows=[IO.File]::ReadAllLines($index)
    if([IO.Directory]::GetFileSystemEntries($PSScriptRoot).Length -ne 2 -or $rows.Length -ne 1 -or
       $rows[0] -cnotmatch '^([a-f0-9]{64})  Invoke-Phase6Z\.ps1$' -or
       $PSCommandPath -cne "$PSScriptRoot\Invoke-Phase6Z.ps1"){throw 'Unexpected launcher inventory'}
    Open-ZInput $PSCommandPath $Matches[1]
    Open-ZInput "$Review\PACKAGE.sha256" $reviewPin
    foreach($row in [IO.File]::ReadAllLines("$Review\PACKAGE.sha256")){
        if($row -cnotmatch '^([0-9a-f]{64})  ([a-zA-Z0-9_./-]+)$' -or $row.Contains('..')){throw 'Invalid review inventory'}
        Open-ZInput (Join-Path $Review $Matches[2]) $Matches[1]
    }
    if($inputs.Count -ne 48 -or (Get-FileHash -LiteralPath "$Review\Invoke-Phase6Y.ps1").Hash -cne
       'DF0A3356DBA6FA62472304E3DE35517863EF4EB899F7C13503534DE28019F9AC'){throw 'Phase 6Y input drift'}
    & "$Review\Invoke-Phase6Y.ps1" -Operation Verify -ExpectedInventory $reviewPin | Out-Null
    if($Operation -ceq 'Verify'){'PASS launcher and 46 guarded Phase 6Y files. No queue access.';return}

    . "$Review\Stage-Phase6E.ps1" Verify
    . "$Review\BaselineChecks.ps1"
    . "$Review\Phase6Y.ps1"
    . "$Review\Phase6YChecks.ps1"
    . "$Review\Phase6X-Readback.ps1"
    . "$media\low-token\Common.ps1"
    Set-StrictMode -Off
    $base='C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging\low-token'
    $target="$base\pilot-867cd6f0"
    $prior="$base\releases\0.4.15\low-token"
    $installed="$base\releases\0.4.16-rc1"
    $snapshot='C7B8AE9DC4F809502C3FD9B6CCB2B935AEA3430E7C508706192AFAE997837BA3'
    foreach($inputFile in $inputs){Assert-ProfileTrust $inputFile.Name}
    Assert-ProfileTrust $base
    Assert-ZUnused
    if($Operation -ceq 'Preflight'){
        Assert-ZReady
        Assert-ZUnused
        [ordered]@{status='LocalPreflightOnly';id=$id;launcher_inventory=$ExpectedInventory;prior_pins=4}|ConvertTo-Json -Compress
        'PASS Phase 6Z preflight. No queue access, activation or delivery.'
        return
    }
    if($Operation -cne 'Execute'){throw 'Execution not authorized'}
    $decision=New-PilotDecision $StartUtcSeconds
    Assert-PilotStart $decision $DecisionHash ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
    if($decision.id -cne $id){throw 'Wrong candidate'}
    $queue='\\WES-VIDEOEDITOR\BYH-PRMessaging$'
    $recordPath="$queue\records\$id.json"
    Assert-ZReady
    $guard=[IO.File]::Open("$base\releases\0.4.15.upgrade.lock",'Open','ReadWrite','None')
    try{
        $lock=[IO.File]::Open("$base\production\worker.lock",'Open','ReadWrite','None')
        try{
            Assert-ZUnused
            Assert-ZReady
            Assert-ZHistory $queue $decision
            Assert-QueuedStatus (Read-LtJson $recordPath) $decision
            New-PilotTree "$Review\templates" $target $prior $decision $DecisionHash
            Assert-ProfileTrust $target
            New-PrivateState "$base\production" "$target\state"
            $pkg="$target\low-token"
            $config="$pkg\config.json"
            $cfg=Read-LtJson $config
            if($cfg.queue_path -cne $queue -or $cfg.powershell_path -ine "$PSHOME\powershell.exe" -or
               $cfg.client_path -ine "$env:LOCALAPPDATA\BuyYourHome\PRMessaging\client.json"){throw 'Routing drift'}
            $journal="$target\state\journal.json"
            if((Get-FileHash -LiteralPath $journal).Hash -cne '3DC529495B27595C8328BA3011A465504F90F079E77E083464EC8EA6C7F69B5A'){throw 'Journal drift'}
            $before=Read-LtJson $journal
            if(@($before.entries|Where-Object message_id -IEQ $id).Count){throw 'Prior entry'}
            $heldHash=Get-LtVersion @($before.entries|Where-Object phase -ne 'closed')
            Assert-ZReady
            Assert-QueuedStatus (Read-LtJson $recordPath) $decision
            Assert-PilotStart $decision $DecisionHash ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
            $env:BYH_PHASE6Y=$DecisionHash
            try{
                $health=& "$pkg\Invoke-LowTokenWorker.ps1" -ConfigPath $config -Mode Live -MessageId $id | ConvertFrom-Json
                $health|Select-Object status,claim_attempts,claims,adapter_attempts,submissions,elapsed_ms,error,failure_phase|ConvertTo-Json -Compress
                $confirmed=Get-ZConfirmation $cfg $health $decision $recordPath
            }finally{$env:BYH_PHASE6Y=$null}
            $after=Read-LtJson $journal
            if($after.entries.Count -ne ($before.entries.Count+1) -or
               (Get-LtVersion @($after.entries|Where-Object {$_.message_id -cne $id -and $_.phase -ne 'closed'})) -cne $heldHash){throw 'Held evidence drift'}
            Assert-ZHistory $queue $decision
            Assert-ZReady
            $confirmed|ConvertTo-Json -Compress
        }finally{$lock.Dispose()}
    }finally{$guard.Dispose()}
}finally{
    foreach($inputFile in $inputs){$inputFile.Dispose()}
}
