# Install only the inert, independently reviewed payload. No worker or task switch.
[CmdletBinding()]
param(
    [ValidateSet('Preflight','Install','Quarantine')][string]$Operation='Preflight',
    [string]$Decision,
    [string]$ExpectedInstallerHash,
    [string]$ExpectedSnapshot
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
function Assert-ProfileTrust($Path){
    $user=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $trusted=@($user,'S-1-5-18','S-1-5-32-544')
    $homePath='C:\Users\OfficeAssistLogin'
    $p=[IO.Path]::GetFullPath($Path)
    if(!$p.StartsWith($homePath+'\',[StringComparison]::OrdinalIgnoreCase) -or $p.Substring(2).Contains(':')){throw 'Outside protected profile'}
    Assert-PlainPath $p
    while($p.Length -ge $homePath.Length){
        $acl=Get-Acl -LiteralPath $p
        if($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $trusted){throw "Owner mismatch $p"}
        foreach($ace in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])){
            if($ace.AccessControlType -eq 'Allow' -and $ace.IdentityReference.Value -notin $trusted -and
               ($ace.FileSystemRights -band 0x500d0156)){throw "Writable by another principal $p"}
        }
        $p=Split-Path -Parent $p
    }
}
function Get-OfficeSnapshot {
    Assert-OfficeBaseline
    $root='C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging\low-token'
    foreach($p in 'releases\0.4.15.upgrade.lock','production\worker.lock','releases\0.4.15\low-token\config.json',
        'releases\0.4.15\low-token\holds.json','production\journal.json','production\last-cli-result.json','production\submissions'){
        Assert-ProfileTrust (Join-Path $root $p)
    }
    foreach($line in [IO.File]::ReadAllLines("$PSScriptRoot\Baseline.sha256")){
        Assert-ProfileTrust (Join-Path "$root\releases\0.4.15" ($line -split '  ',2)[1])
    }
    $taskXml=Export-ScheduledTask -TaskPath '\' -TaskName 'BYH PR Messaging Worker - OFFICEASSIST'
    if(!$taskXml){throw 'Missing task XML'}
    $rows=@(Get-ChildItem -LiteralPath "$root\production\submissions" -Force | Sort-Object Name | ForEach-Object {
        Assert-ProfileTrust $_.FullName
        $_.Name+':'+(Get-FileHash -LiteralPath $_.FullName).Hash
    })
    if($rows.Count -ne 36){throw 'Marker drift'}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($taskXml+"`n"+($rows -join "`n")))).Replace('-','')}
    finally{$sha.Dispose()}
}
function Invoke-ReleaseChange($Root,$Payload,$Mode,$Snapshot){
    if($Mode -cnotin 'Install','Quarantine'){throw 'Unknown operation'}
    $parent=Join-Path $Root 'releases'
    $target=Join-Path $parent '0.4.16-rc1'
    $maintenance=[IO.File]::Open("$parent\0.4.15.upgrade.lock",'Open','ReadWrite','None')
    try{
        $worker=[IO.File]::Open("$Root\production\worker.lock",'Open','ReadWrite','None')
        try{
            if((Get-OfficeSnapshot) -cne $Snapshot){throw 'Baseline changed under lock'}
            $files=Read-Inventory $Payload
            Assert-Tree $Payload $files
            if($Mode -ceq 'Install'){
                if([IO.Directory]::GetFileSystemEntries($parent,'0.4.16-rc1').Length){throw 'Target occupied'}
                $from=Join-Path $parent ('pending-rc1-'+[guid]::NewGuid().ToString('N'))
                New-Item -ItemType Directory -Path $from | Out-Null
                Assert-ProfileTrust $from
                foreach($key in $files.Keys){
                    $dest=Join-Path $from $key
                    $folder=Split-Path -Parent $dest
                    [void][IO.Directory]::CreateDirectory($folder)
                    Assert-ProfileTrust $folder
                    [IO.File]::Copy((Join-Path $Payload $key),$dest,$false)
                }
                $to=$target
            }else{
                $from=$target
                $to=Join-Path $parent ('quarantine-rc1-'+[guid]::NewGuid().ToString('N'))
            }
            Assert-Tree $from $files
            foreach($key in $files.Keys){Assert-ProfileTrust (Join-Path $from $key)}
            if((Get-OfficeSnapshot) -cne $Snapshot){throw 'Baseline changed before publication'}
            [IO.Directory]::Move($from,$to)
            Assert-Tree $to $files
            foreach($key in $files.Keys){Assert-ProfileTrust (Join-Path $to $key)}
            if((Get-OfficeSnapshot) -cne $Snapshot){throw "Postcheck failed. Preserve $to"}
            "PASS $Mode $to"
        }finally{$worker.Dispose()}
    }finally{$maintenance.Dispose()}
}

if($Operation -cne 'Preflight' -and ($Decision -cne "Wes-approved-$Operation-0.4.16-rc1-OFFICEASSIST" -or
    $ExpectedInstallerHash -notmatch '^[a-f0-9]{64}$' -or (Get-FileHash -LiteralPath $PSCommandPath).Hash -ine $ExpectedInstallerHash)){
    throw 'Separate decision and verified installer digest required'
}
if($env:COMPUTERNAME -cne 'OFFICEASSIST' -or $PSVersionTable.PSVersion.Major -ne 5 -or
   [Security.Principal.WindowsIdentity]::GetCurrent().User.Value -cne 'S-1-5-21-2400897705-814644915-876046736-1010'){throw 'Wrong host or identity'}
$wrapper=Join-Path $PSScriptRoot 'Stage-Phase6E.ps1'
$handle=[IO.File]::Open($wrapper,'Open','Read','Read')
try{
    if((Get-FileHash -InputStream $handle).Hash -cne '34A22D59C82317BC46E919EFA48ADD2A75F2F08FEDC85117CC675B3F37F144B5'){throw 'Wrapper drift'}
    . $wrapper Verify
    foreach($file in @($PSCommandPath,$wrapper,"$PSScriptRoot\Inspect-Phase6.ps1","$PSScriptRoot\Baseline.sha256")){Assert-ProfileTrust $file}
    foreach($key in (Read-Inventory $media).Keys){Assert-ProfileTrust (Join-Path $media $key)}
    $baseline=Get-OfficeSnapshot
    $base='C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging\low-token'
    if($Operation -ceq 'Preflight'){
        if([IO.Directory]::GetFileSystemEntries("$base\releases",'0.4.16-rc1').Length){throw 'Target occupied'}
        "PASS read-only preflight snapshot=$baseline"
        return
    }
    if($ExpectedSnapshot -cne $baseline){throw 'Preflight snapshot required'}
    Invoke-ReleaseChange $base $media $Operation $baseline
}finally{$handle.Dispose()}
