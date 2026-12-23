param([Parameter(Mandatory)][string]$OutputDirectory)
$ErrorActionPreference='Stop'
if($env:COMPUTERNAME -ieq 'OFFICEASSIST'){throw 'Use a development machine'}
$out=(Get-Item -LiteralPath $OutputDirectory).FullName
$zip="$out\OA-Phase6G.zip"
$verify="$out\Verify-Phase6G.ps1"
function Assert-Stop([scriptblock]$Run,$Pattern){
    try{& $Run}catch{if($_.Exception.Message -notmatch $Pattern){throw};return}
    throw "Expected refusal $Pattern"
}
foreach($name in 'Verify-Phase6G.ps1','Install-Phase6G.ps1'){
    $source=[IO.File]::ReadAllText("$PSScriptRoot\$name").Replace("`r`n","`n")
    $path=if($name -eq 'Verify-Phase6G.ps1'){$verify}else{"$out\package\$name"}
    if([IO.File]::ReadAllText($path) -cne $source){throw 'Source mismatch'}
}
$pin=(Get-FileHash "$out\package\Install-Phase6G.ps1").Hash
$zipHash=(Get-FileHash $zip).Hash
& $verify $zip $zipHash $pin
Assert-Stop {& $verify $zip ('0'*64) $pin} 'ZIP drift'
Assert-Stop {& $verify $zip $zipHash ('0'*64)} 'File drift'
$lab=Join-Path $PSScriptRoot ('phase6g-'+[guid]::NewGuid().ToString('N')+'.tmp')
New-Item -ItemType Directory -Path $lab | Out-Null
Add-Type -AssemblyName System.IO.Compression.FileSystem
foreach($bad in 'duplicate','traversal','content'){
    $copy="$lab\$bad.zip"
    [IO.File]::Copy($zip,$copy)
    $a=[IO.Compression.ZipFile]::Open($copy,'Update')
    try{
        $a.GetEntry('Install-Phase6G.ps1').Delete()
        $replacement=@{duplicate='Stage-Phase6E.ps1';traversal='../outside';content='Install-Phase6G.ps1'}
        [void]$a.CreateEntry($replacement[$bad])
    }finally{$a.Dispose()}
    Assert-Stop {& $verify $copy (Get-FileHash $copy).Hash $pin} 'Unsafe entry|File drift'
}
$sourceDir="$lab\source"
[IO.Compression.ZipFile]::ExtractToDirectory($zip,$sourceDir)
$install="$sourceDir\Install-Phase6G.ps1"
Assert-Stop {& $install} 'Wrong host'
foreach($mode in 'Install','Quarantine'){
    Assert-Stop {& $install -Operation $mode} 'Separate decision'
}
Write-Output 'PASS tamper, duplicate, traversal, host and decision checks'
. "$sourceDir\Stage-Phase6E.ps1" Verify
# Exercise the exact packaged transaction with isolated local substitutes for OS checks.
$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($install,[ref]$null,[ref]$errors)
if($errors){throw 'Invalid installer syntax'}
$transaction=$ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -ceq 'Invoke-ReleaseChange'},$false)
if($transaction.Count -ne 1){throw 'Transaction missing'}
. ([scriptblock]::Create($transaction[0].Extent.Text))
function Assert-ProfileTrust($Path){
    if(![IO.Path]::GetFullPath($Path).StartsWith($lab+'\') -or $script:badTrust){throw 'Untrusted'}
    Assert-PlainPath $Path
}
$script:badTrust=$false
$script:failAt=0
function Get-OfficeSnapshot {
    $script:probe++
    if($script:probe -eq $script:failAt){return 'changed'}
    return 'stable'
}
$state="$lab\production"
$parent="$lab\releases"
$target="$parent\0.4.16-rc1"
$old="$parent\0.4.15"
New-Item -ItemType Directory -Path $state,$old -Force | Out-Null
$locks=@("$parent\0.4.15.upgrade.lock","$state\worker.lock")
$history=@("$state\journal.json","$state\marker","$old\holds.json","$old\config.json","$old\action.disabled")
foreach($path in ($history+$locks)){[IO.File]::WriteAllText($path,[guid]::NewGuid().ToString())}
$original=(Get-FileHash $history).Hash -join ','
function Run-Transaction($Mode){
    $script:probe=0
    Invoke-ReleaseChange $lab $media $Mode 'stable'
}
foreach($lock in $locks){
    $handle=[IO.File]::Open($lock,'Open','ReadWrite','None')
    try{Assert-Stop {Run-Transaction Install} 'Open'}finally{$handle.Dispose()}
}
$script:badTrust=$true
Assert-Stop {Run-Transaction Install} 'Untrusted'
$script:badTrust=$false
foreach($point in 1,2){
    $script:failAt=$point
    Assert-Stop {Run-Transaction Install} 'Baseline changed'
    if(Test-Path -LiteralPath $target){throw 'Early publication'}
}
$script:failAt=3
Assert-Stop {Run-Transaction Install} 'Postcheck failed'
Assert-Tree $target (Read-Inventory $media)
$script:failAt=0
Assert-Stop {Run-Transaction Install} 'Target occupied'
Run-Transaction Quarantine
Run-Transaction Install
$extra="$target\unexpected"
[IO.File]::WriteAllText($extra,'retain')
Assert-Stop {Run-Transaction Quarantine} 'File drift'
[IO.File]::Move($extra,"$lab\retained")
Run-Transaction Quarantine
if((Test-Path -LiteralPath $target) -or @(Get-ChildItem -LiteralPath $parent -Filter 'quarantine-rc1-*').Count -ne 2 -or
   ((Get-FileHash $history).Hash -join ',') -cne $original){throw 'Rollback failure'}
'PASS locks, trust refusal, snapshot changes, publication, containment, quarantine and old state'
