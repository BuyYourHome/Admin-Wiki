[CmdletBinding()]
param([Parameter(Mandatory)][string]$ExpectedInventory,
      [ValidateSet('Verify','Preflight','Execute')][string]$Operation='Verify',
      [long]$StartUtcSeconds,[string]$DecisionHash,[string]$Approval)
$ErrorActionPreference='Stop'
if($PSVersionTable.PSVersion.Major -ne 5 -or $MyInvocation.InvocationName -eq '.'){throw 'Use Windows PowerShell 5.1 -File'}
$index="$PSScriptRoot\PACKAGE.sha256"
if((Get-FileHash -LiteralPath $index).Hash -ine $ExpectedInventory){throw 'Inventory drift'}
$map=@{'PACKAGE.sha256'=$ExpectedInventory}
foreach($line in [IO.File]::ReadAllLines($index)){
    if($line -cnotmatch '^([0-9a-f]{64})  ([a-zA-Z0-9./-]+)$' -or $line.Contains('..')){throw 'Invalid inventory'}
    $key=$Matches[2].Replace('/','\')
    $map.Add($key,$Matches[1])
    if((Get-FileHash -LiteralPath "$PSScriptRoot\$key").Hash -ine $map[$key]){throw "Drift $key"}
}
. "$PSScriptRoot\Stage-Phase6E.ps1" Verify
Assert-Tree $PSScriptRoot $map
. "$PSScriptRoot\BaselineChecks.ps1"
. "$PSScriptRoot\Phase6J.ps1"
if($Operation -ceq 'Verify'){'PASS unbound package only';return}
if($env:COMPUTERNAME -cne 'OFFICEASSIST' -or $env:BYH_PHASE6J){throw 'Wrong host or nested invocation'}
$base='C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging\low-token'
$target="$base\pilot-5de7a039"
$prior="$base\releases\0.4.15\low-token"
$installed="$base\releases\0.4.16-rc1"
$snapshot='C7B8AE9DC4F809502C3FD9B6CCB2B935AEA3430E7C508706192AFAE997837BA3'
foreach($name in $map.Keys){Assert-ProfileTrust "$PSScriptRoot\$name"}
function Assert-Ready {
    Assert-Tree $installed (Read-Inventory $media)
    if((Get-OfficeSnapshot) -cne $snapshot){throw 'Phase 6H snapshot drift'}
}
Assert-Ready
if([IO.Directory]::GetFileSystemEntries($base,'pilot-5de7a039').Length){throw 'Already started. Reconcile only.'}
if($Operation -ceq 'Preflight'){'PASS read-only OA checks. No queue access.';return}
if($Approval -cne 'Wes-approved-Phase6J-single-status'){throw 'Missing separate pilot approval'}
Set-StrictMode -Off
. "$media\low-token\Common.ps1"
$decision=New-PilotDecision $StartUtcSeconds
Assert-PilotStart $decision $DecisionHash ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
$id=$decision.id
$queue='\\WES-VIDEOEDITOR\BYH-PRMessaging$'
$recordPath="$queue\records\$id.json"
$guard=[IO.File]::Open("$base\releases\0.4.15.upgrade.lock",'Open','ReadWrite','None')
try{
    $lock=[IO.File]::Open("$base\production\worker.lock",'Open','ReadWrite','None')
    try{
        Assert-Ready
        Assert-QueuedStatus (Read-LtJson $recordPath) $decision
        Assert-Tree $PSScriptRoot $map
        New-PilotTree "$PSScriptRoot\templates" $target $prior $decision $DecisionHash
        Assert-ProfileTrust $target
        New-PrivateState "$base\production" "$target\state"
        $pkg="$target\low-token"
        $config="$pkg\config.json"
        $cfg=Read-LtJson $config
        if($cfg.queue_path -cne $queue -or $cfg.powershell_path -ine "$PSHOME\powershell.exe" -or
           $cfg.client_path -ine "$env:LOCALAPPDATA\BuyYourHome\PRMessaging\client.json"){throw 'Routing drift'}
        $journal="$target\state\journal.json"
        if((Get-FileHash $journal).Hash -cne '3DC529495B27595C8328BA3011A465504F90F079E77E083464EC8EA6C7F69B5A'){throw 'Journal drift'}
        $before=Read-LtJson $journal
        if(@($before.entries|Where-Object message_id -IEQ $id).Count){throw 'Prior entry'}
        $heldHash=Get-LtVersion @($before.entries|Where-Object phase -ne 'closed')
        Assert-Ready
        Assert-PilotStart $decision $DecisionHash ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
        $env:BYH_PHASE6J=$DecisionHash
        $health=& "$pkg\Invoke-LowTokenWorker.ps1" -ConfigPath $config -Mode Live -MessageId $id | ConvertFrom-Json
        $health|Select-Object status,claims,submissions,error,failure_phase|ConvertTo-Json -Compress
        if($health.status -cne 'TickComplete' -or $health.claims -ne 1 -or $health.submissions -ne 1){throw 'Stop and reconcile. Do not retry.'}
        $entry=@((Read-LtJson $journal).entries|Where-Object message_id -CEQ $id)
        if($entry.Count -ne 1 -or !$entry[0].submission_evidence.queue_acknowledged -or
            !$entry[0].submission_evidence.submission_marker_present){throw 'Uncertain submission. No retry.'}
        $attempt=$entry[0].attempt_id
        $deadline=[DateTimeOffset]::UtcNow.AddSeconds(120)
        do{
            $r=Read-LtJson $recordPath
            Assert-StatusIdentity $r $decision
            if($r.state -ceq 'Completed'){break}
            if($r.state -cnotin 'Delivery Attempted','Accepted','Processing'){throw 'Unexpected state'}
            Start-Sleep -Seconds 2
        }while([DateTimeOffset]::UtcNow -lt $deadline)
        Assert-FinalStatus $r $decision $attempt
        $after=Read-LtJson $journal
        if((Get-LtVersion @($after.entries|Where-Object {$_.message_id -cne $id -and $_.phase -ne 'closed'})) -cne $heldHash){throw 'Held evidence drift'}
        Assert-Ready
        [ordered]@{id=$id;attempt=$attempt;reference=$entry[0].submission_evidence.queue_message_id
            state=$r.state;receipt=(Get-LtVersion $r.receipt);result=(Get-LtVersion $r.result)
            private_journal='Submitted, awaiting WVE reconciliation'}|ConvertTo-Json -Compress
    }finally{$env:BYH_PHASE6J=$null;$lock.Dispose()}
}finally{$guard.Dispose()}
