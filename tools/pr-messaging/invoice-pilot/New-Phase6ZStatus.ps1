# WVE only. Inspect does not publish. Supply the OA attestation only after
# independent 6Z preflight and a fresh passive check of BOTH existing chats.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Package,
      [Parameter(Mandatory)][string]$ExpectedInventory,
      [Parameter(Mandatory)][string]$LauncherPackage,
      [Parameter(Mandatory)][string]$ExpectedLauncherInventory,
      [ValidateSet('Inspect','Publish',IgnoreCase=$false)][string]$Operation='Inspect',
      [string]$Approval,[string]$OAConfirmation)
$ErrorActionPreference='Stop'
$id='test-em-invoice-867cd6f047c34273a54e294bf9d9da38'
$payload='32cc14780a238c4ebbd2c304091e512adcadc78459382f918a8d49612874a349'
if($env:COMPUTERNAME -cne 'WES-VIDEOEDITOR' -or $PSVersionTable.PSVersion.Major -ne 5 -or
   $PSVersionTable.PSVersion.Minor -ne 1 -or $MyInvocation.InvocationName -eq '.' -or
   $Package -notmatch '^[A-Za-z]:\\' -or $LauncherPackage -notmatch '^[A-Za-z]:\\'){
    throw 'Use local WVE Windows PowerShell 5.1 -File'
}
if($Operation -ceq 'Publish'){
    if($Approval -cne "Wes-approved-Phase6Z-$id"){throw 'Separate WVE approval required'}
    if($OAConfirmation -cne "OA-verified-both-idle-$id-$ExpectedLauncherInventory"){throw 'Fresh OA verification and both idle required'}
}
if($ExpectedInventory -ine '916bd3ffbe12ae2c6c1f12610d1cc2b63aa09f6a9008e7142907c4b2d959002b' -or
   $ExpectedLauncherInventory -cne '1f78ed0bf098bc9ba08db570c15063d7e3919b5d62ccb6be1d4b85ea422e657f'){throw 'Inventory pin drift'}

$dir=Split-Path -Parent $PSScriptRoot
$pins=@{
    'Manage-ProjectRoomMessage.ps1'='EDF8DAA4492B9F478E159EEDE5EC763D767E5424F8ABD7D35A6DBAF04BB7910A'
    'Message-Integrity.ps1'='B2CCDCF54C8DA6D8CB72035ABCB327698727F91786A18F808ED6FA79EB2D7CAB'
    'low-token\Common.ps1'='24328A6629C7F1DFF83DE5B9A494D5558C1E1DAABC7C3C798F4376FB45D28B35'
    'low-token\Manager.Extensions.ps1'='B71C8BDD266777A4CC1DB2223ACD5066E3AB187F60518A7AE804D121A9BC0820'
    'low-token\Canary.Guards.ps1'='C16337A95B6EF871DC589D3442B5E969DD25C6E40EA5A587953FFB0F53A4AEB0'
    'invoice-pilot\Publish-Phase6J.ps1'='7036734531340F6B2F04F0052F96B72EE3F5D68B4060016A8A5ABCF163B4FE60'
    'invoice-pilot\Phase6TChecks.ps1'='15C449B40EE3E45670D83A68D0E9C67BFCDC93C72FCA0B7A0488233C8E2C19EE'
    'invoice-pilot\Inspect-Phase6Y.ps1'='F6A07A970570B9516990BCDF24FA44E56D366401E12FEF14FD4127A90CA7505E'
}
# Hold the reviewed local files through the final duplicate check and any
# authorized publication. No operational lock is acquired by Inspect.
$heldFiles=[Collections.Generic.List[IO.FileStream]]::new()
function Open-PinnedInput($Path,$Digest){
    $item=Get-Item -LiteralPath $Path -Force
    while($item){
        if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Linked publisher input'}
        if($item.PSIsContainer){$item=$item.Parent}else{$item=$item.Directory}
    }
    $handle=[IO.File]::Open($Path,'Open','Read','Read')
    $heldFiles.Add($handle)
    if((Get-FileHash -InputStream $handle -Algorithm SHA256).Hash -ine $Digest){throw "Drift $Path"}
}
try{
    foreach($key in $pins.Keys){Open-PinnedInput "$dir\$key" $pins[$key]}
    Open-PinnedInput "$Package\PACKAGE.sha256" $ExpectedInventory
    Open-PinnedInput "$Package\Invoke-Phase6Y.ps1" 'DF0A3356DBA6FA62472304E3DE35517863EF4EB899F7C13503534DE28019F9AC'
    Open-PinnedInput "$Package\Phase6Y.ps1" '7B2D7A2CDE0A2939148DDBAB9E0E3E5B7077D06706E9C75623D292DB94C91166'
    $index="$LauncherPackage\PACKAGE.sha256"
    Open-PinnedInput $index $ExpectedLauncherInventory
    $rows=[IO.File]::ReadAllLines($index)
    if($rows.Length -ne 1 -or $rows[0] -cnotmatch '^([a-f0-9]{64})  Invoke-Phase6Z\.ps1$'){throw 'Launcher inventory drift'}
    Open-PinnedInput "$LauncherPackage\Invoke-Phase6Z.ps1" $Matches[1]
    & "$Package\Invoke-Phase6Y.ps1" -Operation Verify -ExpectedInventory $ExpectedInventory | Out-Null
    & "$LauncherPackage\Invoke-Phase6Z.ps1" -Operation Verify -ExpectedInventory $ExpectedLauncherInventory -Review $Package | Out-Null

    . "$dir\low-token\Common.ps1"
    . "$Package\Phase6Y.ps1"
    $draft=Read-LtJson "$Package\pilot-status.json"
    $d=New-PilotDecision 0
    if($d.id -cne $id -or $d.payload -cne $payload -or $draft.payload.pilot_id -cne $id -or
       $draft.authorization.authorized_by -cne 'Pending' -or
       (Get-LtPayloadHash $draft) -cne '1f807877e16e4b059c909290016658de14c2f61210894b093152c974b788f136'){
        throw 'Wrong Phase 6Y draft'
    }
    # The pinned inspector verifies the OFFICEASSIST dispatcher owner, prior
    # closure, completed pilot, Capital One record, duplicate IDs and holds.
    $view=& "$PSScriptRoot\Inspect-Phase6Y.ps1" -Package $Package -ExpectedInventory $ExpectedInventory | ConvertFrom-Json
    if($view.status -cne 'ReadOnly' -or $view.id -cne $id -or $view.approved -ne $false -or
       $view.collisions -ne 0 -or $view.outstanding -ne 0){throw 'Central inspection mismatch'}
    if($Operation -ceq 'Inspect'){
        $view | ConvertTo-Json -Compress
        return
    }
    if($Operation -cne 'Publish'){throw 'Publication not authorized'}
    . "$PSScriptRoot\Publish-Phase6J.ps1"
    $draft.authorization.authorized_by='Wes'
    if((Get-LtPayloadHash $draft) -cne $payload){throw 'Approved payload drift'}
    $queue='\\WES-VIDEOEDITOR\BYH-PRMessaging$'
    $d=New-PilotDecision ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
    $decision=Get-LtVersion $d
    # One canonical Send. Any failure after this point requires read-only
    # reconciliation of this ID, never another publication attempt.
    try{
        $created=Publish-SingleStatus $draft $d "$dir\Manage-ProjectRoomMessage.ps1" $queue
        $observed=Read-LtJson "$queue\records\$id.json"
        Assert-QueuedStatus $observed $d
        if((Get-LtVersion $created) -cne (Get-LtVersion $observed)){throw 'Publication readback drift'}
        Assert-PilotStart $d $decision ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
    }catch{
        throw "Stop. Reconcile $id read-only. Do not republish. $($_.Exception.Message)"
    }
    [ordered]@{id=$id;state=$observed.state;start=$d.start;decision=$decision}|ConvertTo-Json -Compress
}finally{
    foreach($file in $heldFiles){$file.Dispose()}
}
