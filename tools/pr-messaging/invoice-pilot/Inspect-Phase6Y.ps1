# WVE only. Read the queue for conflicts without a manager operation or publication.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Package,
      [Parameter(Mandatory)][ValidatePattern('^[a-f0-9]{64}$')][string]$ExpectedInventory)
$ErrorActionPreference='Stop'
if($env:COMPUTERNAME -cne 'WES-VIDEOEDITOR' -or $PSVersionTable.PSVersion.Major -ne 5 -or
   $MyInvocation.InvocationName -eq '.' -or $Package -notmatch '^[A-Za-z]:\\'){throw 'Use WVE Windows PowerShell 5.1 -File'}
$dir=Split-Path -Parent $PSScriptRoot
$pins=@{
    'Message-Integrity.ps1'='B2CCDCF54C8DA6D8CB72035ABCB327698727F91786A18F808ED6FA79EB2D7CAB'
    'low-token\Common.ps1'='24328A6629C7F1DFF83DE5B9A494D5558C1E1DAABC7C3C798F4376FB45D28B35'
    'invoice-pilot\Phase6TChecks.ps1'='15C449B40EE3E45670D83A68D0E9C67BFCDC93C72FCA0B7A0488233C8E2C19EE'
}
foreach($key in $pins.Keys){
    if((Get-FileHash -LiteralPath "$dir\$key").Hash -cne $pins[$key]){throw "WVE drift $key"}
}
if($ExpectedInventory -ine '916bd3ffbe12ae2c6c1f12610d1cc2b63aa09f6a9008e7142907c4b2d959002b' -or
   (Get-FileHash -LiteralPath "$Package\Invoke-Phase6Y.ps1").Hash -cne 'DF0A3356DBA6FA62472304E3DE35517863EF4EB899F7C13503534DE28019F9AC'){throw 'Review package drift'}
& "$Package\Invoke-Phase6Y.ps1" -ExpectedInventory $ExpectedInventory -Operation Verify | Out-Null
. "$dir\low-token\Common.ps1"
. "$PSScriptRoot\Phase6TChecks.ps1"
. "$Package\Phase6Y.ps1"
$d=New-PilotDecision 0
$id=$d.id
$draft=Read-LtJson "$Package\pilot-status.json"
$q='\\WES-VIDEOEDITOR\BYH-PRMessaging$'
function Assert-History {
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
    if([IO.Directory]::GetFileSystemEntries("$q\records","$id.json").Length){throw 'Candidate already exists'}
}
Assert-History
$count=0
$destinationCount=0
foreach($file in Get-ChildItem -LiteralPath "$q\records" -File -Filter '*.json' -Force){
    if($file.Attributes -band 1024){throw 'Linked record'}
    $r=Read-LtJson $file.FullName
    if(!$r.message_id -or $file.BaseName -ine $r.message_id -or $r.message_id -ieq $id -or $r.dispatch_id -ieq $id -or
       $r.payload_hash -ieq $d.payload -or $r.payload.pilot_id -ieq $id){throw 'Record collision or unreadable identity'}
    if($r.destination.task_id -ieq $draft.destination.task_id){
        $destinationCount++
        if(Test-LtDestinationOutstanding $r){throw 'Outstanding destination'}
    }
    $count++
}
if($destinationCount -lt 3){throw 'Incomplete inventory'}
Assert-History
[ordered]@{status='ReadOnly';records=$count;destination_records=$destinationCount;collisions=0
    outstanding=0;id=$id;approved=$false;utc=[datetime]::UtcNow.ToString('o')}|ConvertTo-Json -Compress
