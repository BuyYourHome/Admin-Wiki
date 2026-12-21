# Verification only. No queue access, credentials, locks, installation or message operations.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('^[a-fA-F0-9]{64}$')][string]$ExpectedInventory,
      [ValidateSet('Verify','Preflight',IgnoreCase=$false)][string]$Operation='Verify')
$ErrorActionPreference='Stop'
if($PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1 -or
   $MyInvocation.InvocationName -eq '.' -or $PSScriptRoot -notmatch '^[A-Za-z]:\\'){throw 'Use local Windows PowerShell 5.1 -File'}
function Assert-LocalReviewPath($Path){
    $item=Get-Item -LiteralPath $Path -Force
    while($item){
        if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Linked review path'}
        if($item.PSIsContainer){$item=$item.Parent}else{$item=$item.Directory}
    }
}
$index="$PSScriptRoot\PACKAGE.sha256"
Assert-LocalReviewPath $index
if((Get-FileHash -LiteralPath $index).Hash -ine $ExpectedInventory){throw 'Inventory drift'}
$map=@{'PACKAGE.sha256'=$ExpectedInventory}
foreach($line in [IO.File]::ReadAllLines($index)){
    if($line.Contains('..') -or $line -match '\.(?:/|$)' -or
       $line -cnotmatch '^([0-9a-f]{64})  ([a-zA-Z0-9_.-]+(?:/[a-zA-Z0-9_.-]+)*)$'){throw 'Invalid inventory'}
    $key=$Matches[2].Replace('/','\')
    $map.Add($key,$Matches[1])
    Assert-LocalReviewPath "$PSScriptRoot\$key"
    if((Get-FileHash -LiteralPath "$PSScriptRoot\$key").Hash -ine $map[$key]){throw "Drift $key"}
}
if($map.Count -ne 46){throw 'Incomplete package'}
foreach($name in 'Stage-Phase6E.ps1','BaselineChecks.ps1','Phase6Y.ps1','Phase6YChecks.ps1',
                 'Invoke-Phase6Y.ps1','Phase6X-Readback.ps1','pilot-status.json','media\low-token\Common.ps1'){
    if(!$map.ContainsKey($name)){throw "Missing $name"}
}
. "$PSScriptRoot\Stage-Phase6E.ps1" Verify
Assert-Tree $PSScriptRoot $map
. "$PSScriptRoot\BaselineChecks.ps1"
. "$PSScriptRoot\Phase6Y.ps1"
. "$PSScriptRoot\Phase6YChecks.ps1"
. "$media\low-token\Common.ps1"
$id='test-em-invoice-867cd6f047c34273a54e294bf9d9da38'
$draft=Read-LtJson "$PSScriptRoot\pilot-status.json"
$decision=New-PilotDecision 0
if((Get-LtPayloadHash $draft) -cne '1f807877e16e4b059c909290016658de14c2f61210894b093152c974b788f136' -or
   $draft.authorization.authorized_by -cne 'Pending' -or $draft.payload.pilot_id -cne $id -or
   $decision.id -cne $id -or $decision.payload -cne '32cc14780a238c4ebbd2c304091e512adcadc78459382f918a8d49612874a349' -or
   $draft.authorization.business_action_authorized -ne $false -or $draft.payload.synthetic_test -ne $true -or
   $draft.payload.business_action_performed -ne $false -or $draft.payload.business_action_authorized -ne $false){
    throw 'Wrong candidate'
}
if($Operation -ceq 'Verify'){'PASS guarded Phase 6Y review package. Authorization pending.';return}
if($Operation -cne 'Preflight' -or $env:COMPUTERNAME -cne 'OFFICEASSIST' -or
   $env:BYH_PHASE6J -or $env:BYH_PHASE6T -or $env:BYH_PHASE6Y -or $env:BYH_PHASE6N_FIXTURE){throw 'Wrong host or nested invocation'}
$who=[Security.Principal.WindowsIdentity]::GetCurrent()
if($who.User.Value -cne 'S-1-5-21-2400897705-814644915-876046736-1010' -or
   ([Security.Principal.WindowsPrincipal]::new($who)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
    throw 'Wrong identity'
}
$base='C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging\low-token'
if($env:LOCALAPPDATA -ine 'C:\Users\OfficeAssistLogin\AppData\Local'){throw 'Wrong profile'}
foreach($name in $map.Keys){Assert-ProfileTrust "$PSScriptRoot\$name"}
Assert-ProfileTrust $base
if([IO.Directory]::GetFileSystemEntries($base,'pilot-867cd6f0').Length){throw 'Candidate directory occupied'}
Assert-Tree "$base\releases\0.4.16-rc1" (Read-Inventory $media)
if((Get-OfficeSnapshot) -cne 'C7B8AE9DC4F809502C3FD9B6CCB2B935AEA3430E7C508706192AFAE997837BA3'){throw 'Phase 6H snapshot drift'}
Assert-PriorPilotFiles $base
$evidence=Assert-CompletedPilotFiles $base
Assert-Tree $PSScriptRoot $map
$task=Get-ScheduledTask -TaskPath '\' -TaskName 'BYH PR Messaging Worker - OFFICEASSIST'
if([string]$task.State -cne 'Disabled' -or $task.Settings.Enabled -ne $false -or
   [IO.Directory]::GetFileSystemEntries($base,'pilot-867cd6f0').Length){throw 'Final baseline drift'}
[ordered]@{status='LocalPreflightOnly';id=$id;approved=$false;phase6v=$evidence}|ConvertTo-Json -Depth 4 -Compress
'PASS prior pilots and disabled task. No queue access or delivery.'
