[CmdletBinding()]param([string]$Approval)
$ErrorActionPreference='Stop'
if($Approval -cne 'Wes-approved-Phase6J-single-status' -or $env:COMPUTERNAME -ine 'WES-VIDEOEDITOR' -or
   $PSVersionTable.PSVersion.Major -ne 5){throw 'Separate WVE approval required'}
$q='\\WES-VIDEOEDITOR\BYH-PRMessaging$'
$manager="$PSScriptRoot\..\Manage-ProjectRoomMessage.ps1"
if((Get-FileHash -LiteralPath $manager).Hash -cne 'EDF8DAA4492B9F478E159EEDE5EC763D767E5424F8ABD7D35A6DBAF04BB7910A'){throw 'Manager drift'}
. "$PSScriptRoot\Phase6J.ps1"
. "$PSScriptRoot\Publish-Phase6J.ps1"
. "$PSScriptRoot\..\low-token\Common.ps1"
$s=Read-LtJson "$PSScriptRoot\pilot-status.json"
$d=New-PilotDecision 0
$old="$q\records\prmsg-email-monitor-invoice-entry-capitalone-6426-statement-20261212-001.json"
if((Get-FileHash -LiteralPath $old).Hash -cne '5E39B94DA464B87B81A2C9309415F2C5376E268DDDB25EF44D972A48E92FAE6D' -or
   (Get-LtVersion (Read-LtJson $old)) -cne $d.record){throw 'Held record drift'}
$o=Read-LtJson "$q\.transport-owners\OFFICEASSIST.json"
if($o.task_id -cne '01a09d84-a309-7591-a790-e770fcb53dee' -or $o.machine -cne 'OFFICEASSIST' -or
   $o.owner -cne 'low-token-officeassist' -or $o.generation -cne '0.4.0' -or $o.mode -cne 'Live' -or
   $o.sid -cne 'S-1-5-21-2400897705-814644915-876046736-1010'){throw 'Owner drift'}
foreach($file in Get-ChildItem -LiteralPath "$q\records" -File -Filter '*.json' -Force){
    $r=Read-LtJson $file.FullName
    if(!$r.message_id -or $r.message_id -eq $d.id -or $r.dispatch_id -eq $d.id -or
       $r.payload_hash -eq $d.payload){throw 'Record collision or unreadable identity'}
    if($r.destination.task_id -eq $s.destination.task_id -and (Test-LtDestinationOutstanding $r)){throw 'Outstanding destination'}
}
$d=New-PilotDecision ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
$created=Publish-SingleStatus $s $d $manager $q
[ordered]@{id=$created.message_id;state=$created.state;start=$d.start;decision=(Get-LtVersion $d)}|ConvertTo-Json -Compress
