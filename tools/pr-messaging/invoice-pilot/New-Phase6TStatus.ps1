# WVE only, never distributed to OA. Inspect is read-only. Publish requires
# separate approval for this exact synthetic ID after fresh OA readiness.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Package,
      [Parameter(Mandatory)][ValidatePattern('^[a-f0-9]{64}$')][string]$ExpectedInventory,
      [ValidateSet('Inspect','Publish',IgnoreCase=$false)][string]$Operation='Inspect',[string]$Approval)
$ErrorActionPreference='Stop'
if($env:COMPUTERNAME -cne 'WES-VIDEOEDITOR' -or $PSVersionTable.PSVersion.Major -ne 5 -or
    $MyInvocation.InvocationName -eq '.' -or $Package -notmatch '^[A-Za-z]:\\'){throw 'Use WVE Windows PowerShell 5.1 -File'}
$id='test-em-invoice-1e70318f5f2645c481c8f7688759a4b9'
if($Operation -ceq 'Publish' -and $Approval -cne "Wes-approved-Phase6T-$id"){throw 'Separate WVE approval required'}
$q='\\WES-VIDEOEDITOR\BYH-PRMessaging$'
$dir=Split-Path -Parent $PSScriptRoot
$files=@{
    'Manage-ProjectRoomMessage.ps1'='EDF8DAA4492B9F478E159EEDE5EC763D767E5424F8ABD7D35A6DBAF04BB7910A'
    'Message-Integrity.ps1'='B2CCDCF54C8DA6D8CB72035ABCB327698727F91786A18F808ED6FA79EB2D7CAB'
    'low-token\Common.ps1'='24328A6629C7F1DFF83DE5B9A494D5558C1E1DAABC7C3C798F4376FB45D28B35'
    'low-token\Manager.Extensions.ps1'='B71C8BDD266777A4CC1DB2223ACD5066E3AB187F60518A7AE804D121A9BC0820'
    'low-token\Canary.Guards.ps1'='C16337A95B6EF871DC589D3442B5E969DD25C6E40EA5A587953FFB0F53A4AEB0'
    'invoice-pilot\Publish-Phase6J.ps1'='7036734531340F6B2F04F0052F96B72EE3F5D68B4060016A8A5ABCF163B4FE60'
}
function Confirm-Inputs {
    foreach($key in $files.Keys){
        if((Get-FileHash -LiteralPath "$dir\$key").Hash -cne $files[$key]){throw "WVE drift $key"}
    }
    $index="$Package\PACKAGE.sha256"
    if((Get-FileHash -LiteralPath $index).Hash -ine $ExpectedInventory){throw 'Inventory drift'}
    $seen=@{}
    foreach($line in [IO.File]::ReadAllLines($index)){
        if($line -cnotmatch '^([0-9a-f]{64})  ([a-zA-Z0-9.-]+(?:/[a-zA-Z0-9.-]+)*)$' -or $line.Contains('..')){throw 'Invalid inventory'}
        $key=$Matches[2]
        $seen.Add($key,$Matches[1])
        if((Get-FileHash -LiteralPath "$Package\$key").Hash -ine $seen[$key]){throw "Drift $key"}
    }
    if($seen.Count -ne 44){throw 'Incomplete package'}
    foreach($key in 'Phase6T.ps1','Phase6TChecks.ps1','pilot-status.json','Invoke-Phase6T.ps1'){
        if(!$seen.ContainsKey($key)){throw "Missing $key"}
    }
}
Confirm-Inputs
& "$Package\Invoke-Phase6T.ps1" -ExpectedInventory $ExpectedInventory -Operation Verify | Out-Null
. "$Package\Phase6T.ps1"
. "$Package\Phase6TChecks.ps1"
. "$dir\low-token\Common.ps1"
$d=New-PilotDecision 0
$s=Read-LtJson "$Package\pilot-status.json"
if($d.id -cne $id -or $s.payload.pilot_id -cne $id -or $s.authorization.authorized_by -cne 'Pending' -or
    $d.payload -cne '905de7a342fd6ff2519427770491c19d7218134a0eaeba3f78f515735fe7e8c9'){throw 'Wrong draft'}
$prospective=Read-LtJson "$Package\pilot-status.json"
$prospective.authorization.authorized_by='Wes'
if((Get-LtPayloadHash $prospective) -cne $d.payload){throw 'Prospective hash drift'}
function Confirm-Central {
    Assert-PriorClosure $q
    $old="$q\records\prmsg-email-monitor-invoice-entry-capitalone-6426-statement-20261212-001.json"
    if((Get-FileHash -LiteralPath $old).Hash -cne '5E39B94DA464B87B81A2C9309415F2C5376E268DDDB25EF44D972A48E92FAE6D' -or
       (Get-LtVersion (Read-LtJson $old)) -cne $d.record){throw 'Held record drift'}
    $o=Read-LtJson "$q\.transport-owners\OFFICEASSIST.json"
    if($o.task_id -cne '01a09d84-a309-7591-a790-e770fcb53dee' -or $o.machine -cne 'OFFICEASSIST' -or
       $o.owner -cne 'low-token-officeassist' -or $o.generation -cne '0.4.0' -or $o.mode -cne 'Live' -or
       $o.sid -cne 'S-1-5-21-2400897705-814644915-876046736-1010'){throw 'Owner drift'}
}
Confirm-Central
$count=0
$destinationCount=0
foreach($file in Get-ChildItem -LiteralPath "$q\records" -File -Filter '*.json' -Force){
    $r=Read-LtJson $file.FullName
    if(!$r.message_id -or $file.BaseName -ieq $id -or $r.message_id -ieq $id -or $r.dispatch_id -ieq $id -or
       $r.payload_hash -ieq $d.payload){throw 'Record collision or unreadable identity'}
    if($r.destination.task_id -ieq $s.destination.task_id){
        $destinationCount++
        if(Test-LtDestinationOutstanding $r){throw 'Outstanding destination'}
    }
    $count++
}
if($destinationCount -lt 2){throw 'Incomplete inventory'}
Confirm-Inputs
Confirm-Central
if($Operation -ceq 'Inspect'){
    [ordered]@{status='ReadOnly';records=$count;destination_records=$destinationCount;collisions=0
        outstanding=0;id=$id;prospective_hash=$d.payload;approved=$false}|ConvertTo-Json -Compress
    return
}
if($Operation -cne 'Publish' -or $Approval -cne "Wes-approved-Phase6T-$id"){throw 'Separate WVE approval required'}
. "$PSScriptRoot\Publish-Phase6J.ps1"
$d=New-PilotDecision ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
$created=Publish-SingleStatus $prospective $d "$dir\Manage-ProjectRoomMessage.ps1" $q
Assert-QueuedStatus (Read-LtJson "$q\records\$id.json") $d
[ordered]@{id=$created.message_id;state=$created.state;start=$d.start;decision=(Get-LtVersion $d)}|ConvertTo-Json -Compress
