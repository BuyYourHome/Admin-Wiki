# Review candidate only. No task registration or activation. No live grant.
[CmdletBinding()]
param([ValidateSet('Verify','Inspect','Stage','Rollback')][string]$Action='Verify')
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2

function Assert-PlainPath($Path){
    $item=Get-Item -LiteralPath $Path -Force
    if($item.FullName -notmatch '^[A-Za-z]:\\'){throw 'Local path required'}
    while($item){
        if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Linked path'}
        if($item -is [IO.DirectoryInfo]){$item=$item.Parent}else{$item=$item.Directory}
    }
}
function Read-Inventory($Root){
    Assert-PlainPath $Root
    $index=Join-Path $Root 'SHA256SUMS'
    Assert-PlainPath $index
    $pin='714050F9CDA51EF1AF837A96867701B5ADD766F83897F523788BCD96681E2DC6'
    $bytes=[IO.File]::ReadAllBytes($index)
    $sha=[Security.Cryptography.SHA256]::Create()
    try{if([BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') -cne $pin){throw 'Index drift'}}
    finally{$sha.Dispose()}
    $map=@{SHA256SUMS=$pin}
    foreach($line in [Text.Encoding]::UTF8.GetString($bytes).TrimEnd().Split([char]10)){
        if($line -cnotmatch '^([a-f0-9]{64})  ([a-zA-Z0-9./-]+)$'){throw 'Bad inventory'}
        $map.Add($Matches[2].Replace('/','\'),$Matches[1])
    }
    if($map.Count -ne 18){throw 'Incomplete media'}
    $map
}
function Assert-Tree($Root,$Map){
    Assert-PlainPath $Root
    $paths=[Collections.Generic.Stack[string]]::new()
    $paths.Push($Root)
    $count=0
    while($paths.Count){
        foreach($item in Get-ChildItem -LiteralPath ($paths.Pop()) -Force){
            if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Linked entry'}
            $key=$item.FullName.Substring($Root.Length+1)
            if($item.PSIsContainer){
                if(!($Map.Keys -clike "$key\*")){throw 'Unexpected directory'}
                $paths.Push($item.FullName)
            }else{
                if($key -cnotin $Map.Keys -or (Get-FileHash -LiteralPath $item.FullName).Hash -ine $Map[$key]){throw "File drift $key"}
                $count++
            }
        }
    }
    if($count -ne $Map.Count){throw 'Missing files'}
}
function Assert-QuietTask($Task,$Processes,$Package){
    $arguments='//B //NoLogo "'+$Package+'\Invoke-LowTokenWorkerHidden.vbs" "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" "'+$Package+'\Invoke-LowTokenWorker.ps1" "'+$Package+'\config.json" "Live"'
    if(@($Task).Count -ne 1 -or [string]$Task.State -cne 'Disabled' -or
        $Task.Settings.Enabled -isnot [bool] -or $Task.Settings.Enabled -or
        @($Task.Actions).Count -ne 1 -or $Task.Actions.Execute -ine 'C:\Windows\System32\wscript.exe' -or
        $Task.Actions.Arguments -cne $arguments -or $Task.Actions.WorkingDirectory){throw 'Task drift'}
    foreach($proc in $Processes){
        if(!$proc.CommandLine -or $proc.CommandLine -match 'Invoke-(LowTokenWorker|CodexQueueAdapter|ManagerCommand)|Manage-ProjectRoomMessage|Install-LowTokenWorker'){throw 'Worker activity or unknown process'}
    }
}
function Assert-InstalledFiles($Release,$Inventory){
    Assert-PlainPath $Inventory
    $locked=[IO.File]::Open($Inventory,'Open','Read','Read')
    try{
        if((Get-FileHash -InputStream $locked).Hash -ine '445fe9136033710cca9e2f4e6b7d6b315fdb27742b1a15ab12678c7759f61ce1'){throw 'Baseline list drift'}
        foreach($line in [IO.File]::ReadAllLines($Inventory)){
            $digest,$relative=$line -split '  ',2
            $path=Join-Path $Release $relative.Replace('/','\')
            Assert-PlainPath $path
            if((Get-FileHash -LiteralPath $path).Hash -ine $digest){throw "Installed file drift $relative"}
        }
    }finally{$locked.Dispose()}
}
function Assert-OfficeBaseline {
    $base='C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging\low-token'
    $pkg=Join-Path $base 'releases\0.4.15\low-token'
    $inspect=Join-Path $PSScriptRoot 'Inspect-Phase6.ps1'
    Assert-PlainPath $inspect
    $held=[IO.File]::Open($inspect,'Open','Read','Read')
    try{
        if((Get-FileHash -InputStream $held).Hash -cne '9958B4E65F2E29A05842D315F852BA17BDAC4DC8B35A490E873DD5A8F65AA2D0'){throw 'Inspection drift'}
        $report=& $inspect | ConvertFrom-Json
    }finally{$held.Dispose()}
    if($env:LOCALAPPDATA -ine 'C:\Users\OfficeAssistLogin\AppData\Local' -or
        $report.identity -cne '95-3C-53-C6-7D-53-C6-76-3E-5F-0A-00-00-00-06-00-00-00-00-00-00-00-00-00' -or
        $report.entry -cne '928ba347258f249723d11db300c737670430c855ce3c44645497dc6c598172a8' -or
        $report.previous -cne 'A493944376205884CD3BCC7B254C123ACCF31A4896DFCCF35CEBFDCD98600D2E'){throw 'Baseline drift'}
    Assert-InstalledFiles "$base\releases\0.4.15" "$PSScriptRoot\Baseline.sha256"
    $markers=Join-Path $base 'production\submissions'
    Assert-PlainPath $markers
    $files=@(Get-ChildItem -LiteralPath $markers -Force)
    if($files.Count -ne 36){throw 'Marker count'}
    foreach($file in $files){
        if($file.PSIsContainer -or $file.Attributes -band 1024){throw 'Marker path'}
    }
    $task=Get-ScheduledTask -TaskPath '\' -TaskName 'BYH PR Messaging Worker - OFFICEASSIST'
    $processes=@(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe' OR Name='wscript.exe' OR Name='cscript.exe'" -ErrorAction Stop)
    if($PID -notin $processes.ProcessId){throw 'Process inventory unavailable'}
    Assert-QuietTask $task $processes $pkg
    $sid=$task.Principal.UserId
    if($sid -notlike 'S-1-*'){$sid=[Security.Principal.NTAccount]::new($sid).Translate([Security.Principal.SecurityIdentifier]).Value}
    if($sid -cne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value){throw 'Task principal'}
}
function Invoke-SideBySide($Base,$Source,$Operation,[scriptblock]$Check){
    # Keep the rehearsal path isolated even if this file is dot-sourced.
    if([IO.Path]::GetFullPath($Base) -notmatch '\\tools\\pr-messaging\\invoice-pilot\\phase6e-[a-f0-9]{32}\.tmp$'){throw 'Fixture only'}
    $parent=Join-Path $Base 'releases'
    $target=Join-Path $parent '0.4.16-rc1'
    $maintenance=Join-Path $parent '0.4.15.upgrade.lock'
    $worker=Join-Path $Base 'production\worker.lock'
    Assert-PlainPath $maintenance
    Assert-PlainPath $worker
    $guard=[IO.File]::Open($maintenance,'Open','ReadWrite','None')
    try{
        $exclusive=[IO.File]::Open($worker,'Open','ReadWrite','None')
        try{
            & $Check
            $map=Read-Inventory $Source
            Assert-Tree $Source $map
            if($Operation -ceq 'Stage'){
                if([IO.Directory]::GetFileSystemEntries($parent,'0.4.16-rc1').Length){throw 'Target occupied'}
                $pending=Join-Path $parent ('pending-'+[guid]::NewGuid().ToString('N'))
                New-Item -ItemType Directory -Path $pending | Out-Null
                foreach($key in $map.Keys){
                    $to=Join-Path $pending $key
                    $dir=Split-Path -Parent $to
                    [void][IO.Directory]::CreateDirectory($dir)
                    Assert-PlainPath $dir
                    [IO.File]::Copy((Join-Path $Source $key),$to,$false)
                }
                Assert-Tree $pending $map
                & $Check
                [IO.Directory]::Move($pending,$target)
                Assert-Tree $target $map
            }elseif($Operation -ceq 'Rollback'){
                Assert-Tree $target $map
                & $Check
                $quarantine=Join-Path $parent ('quarantine-'+[guid]::NewGuid().ToString('N'))
                [IO.Directory]::Move($target,$quarantine)
                Assert-Tree $quarantine $map
            }else{throw 'Bad operation'}
            & $Check
        }finally{$exclusive.Dispose()}
    }finally{$guard.Dispose()}
}

# Installation is deliberately unreachable in the review distribution.
if($Action -cnotin 'Verify','Inspect'){throw 'Phase6EReviewOnly'}
$media=Join-Path $PSScriptRoot 'media'
Assert-Tree $media (Read-Inventory $media)
if($Action -ceq 'Inspect'){
    Assert-OfficeBaseline
    $root=Join-Path $env:LOCALAPPDATA 'BuyYourHome\PRMessaging\low-token'
    Assert-PlainPath "$root\releases\0.4.15.upgrade.lock"
    Assert-PlainPath "$root\production\worker.lock"
    if([IO.Directory]::GetFileSystemEntries("$root\releases",'0.4.16-rc1').Length){throw 'Target occupied'}
    'PASS OFFICEASSIST read-only baseline. No locks acquired.'
}
'PASS 17 guarded files plus inventory. No installation or activation.'
