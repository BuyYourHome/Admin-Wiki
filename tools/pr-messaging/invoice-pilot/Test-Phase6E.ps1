# Rehearse on the actual guarded payload with disposable state and simulated task data.
param([Parameter(Mandatory)][string]$Candidate)
$ErrorActionPreference='Stop'
$Candidate=(Get-Item -LiteralPath $Candidate).FullName
$scriptPath=Join-Path $Candidate 'Stage-Phase6E.ps1'
foreach($name in 'Stage-Phase6E.ps1','Inspect-Phase6.ps1'){
    if((Get-FileHash -LiteralPath (Join-Path $Candidate $name)).Hash -cne
       (Get-FileHash -LiteralPath (Join-Path $PSScriptRoot $name)).Hash){throw 'Wrapper drift'}
}
function Assert-Refused([scriptblock]$Test,$Expected){
    try{& $Test}catch{if($_.Exception.Message -notmatch $Expected){throw};return}
    throw "Missing refusal $Expected"
}
Assert-Refused {& $scriptPath Stage} 'Phase6EReviewOnly'
Assert-Refused {& $scriptPath Rollback} 'Phase6EReviewOnly'
. $scriptPath Verify
Assert-Refused {Invoke-SideBySide $Candidate $media Stage {}} 'Fixture only'
$lab=Join-Path $PSScriptRoot ('phase6e-'+[guid]::NewGuid().ToString('N')+'.tmp')
$old="$lab\releases\0.4.15\low-token"
$dest="$lab\releases\0.4.16-rc1"
$locks=@("$lab\releases\0.4.15.upgrade.lock","$lab\production\worker.lock")
$evidence=@("$old\config.json","$old\holds.json","$lab\production\journal.json","$lab\production\marker","$lab\production\last-cli-result.json")
New-Item -ItemType Directory -Path $lab | Out-Null
New-Item -ItemType Directory -Path $old,"$lab\production" -Force | Out-Null
$baselineFile=Join-Path $Candidate 'Baseline.sha256'
Assert-Refused {Assert-InstalledFiles $lab $baselineFile} '.'
$release="$lab\releases\0.4.15"
$revision='9a70cca0fbe46718a99b995d8f913fafafd05882'
foreach($line in [IO.File]::ReadAllLines($baselineFile)){
    $digest,$relative=$line -split '  ',2
    $to=Join-Path $release $relative
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $to))
    if($relative.StartsWith('manifests/')){
        [IO.File]::Copy((Join-Path $media $relative),$to)
    }else{
        $source=$relative.Replace('manager-bundle/','').Replace('low-token/CliReview.ps1','low-token/installer/CliReview.ps1')
        $p=[Diagnostics.ProcessStartInfo]::new('git',("show {0}:tools/pr-messaging/{1}" -f $revision,$source))
        $p.WorkingDirectory=$PSScriptRoot
        $p.UseShellExecute=$false
        $p.RedirectStandardOutput=$true
        $p.CreateNoWindow=$true
        $git=[Diagnostics.Process]::Start($p)
        $output=[IO.File]::Open($to,'CreateNew','Write','None')
        try{$git.StandardOutput.BaseStream.CopyTo($output)}finally{$output.Dispose()}
        $git.WaitForExit()
        if($git.ExitCode){throw 'Source fixture failed'}
        $git.Dispose()
    }
}
Assert-InstalledFiles $release $baselineFile
Write-Output 'PASS installed baseline fixture'
foreach($file in ($locks+$evidence)){[IO.File]::WriteAllText($file,[guid]::NewGuid().ToString())}
function Snapshot { (Get-FileHash -LiteralPath $evidence).Hash -join ',' }
$before=Snapshot
$fake=@{State='Disabled';Settings=@{Enabled=$false};Actions=@{
    Execute='C:\Windows\System32\wscript.exe';WorkingDirectory=''
    Arguments=('//B //NoLogo "{0}\Invoke-LowTokenWorkerHidden.vbs" "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" "{0}\Invoke-LowTokenWorker.ps1" "{0}\config.json" "Live"' -f $old)
}}
$probe={Assert-QuietTask $fake @() $old}
function Publish-Test {Invoke-SideBySide $lab $media Stage $probe}
function Undo-Test {Invoke-SideBySide $lab $media Rollback $probe}
foreach($path in $locks){
    $busy=[IO.File]::Open($path,'Open','ReadWrite','None')
    try{Assert-Refused {Publish-Test} 'Open'}finally{$busy.Dispose()}
}
$fake.State='Running'
Assert-Refused {Publish-Test} 'Task drift'
$fake.State='Disabled'
$fake.Settings.Enabled=$true
Assert-Refused {Publish-Test} 'Task drift'
$fake.Settings.Enabled=$false
Assert-Refused {Assert-QuietTask $fake @(@{CommandLine='Invoke-CodexQueueAdapter.ps1'}) $old} 'Worker activity'
$script:calls=0
Assert-Refused {Invoke-SideBySide $lab $media Stage {$script:calls++;if($script:calls -eq 2){throw 'Simulated interruption'}}} 'Simulated interruption'
if((Test-Path -LiteralPath $dest) -or (Snapshot) -cne $before){throw 'Prepublication change'}
Write-Output 'PASS disabled action, activity, both locks, interrupted staging'
Publish-Test
Assert-Refused {Publish-Test} 'Target occupied'
$extra="$dest\extra"
[IO.File]::WriteAllText($extra,'unknown')
Assert-Refused {Undo-Test} 'File drift'
[IO.File]::Move($extra,"$lab\retained-extra")
$bad="$dest\low-token\Common.ps1"
[IO.File]::Move($bad,"$lab\original")
[IO.File]::WriteAllText($bad,'bad')
Assert-Refused {Undo-Test} 'File drift'
[IO.File]::Move($bad,"$lab\bad")
[IO.File]::Move("$lab\original",$bad)
$fake.State='Running'
Assert-Refused {Undo-Test} 'Task drift'
$fake.State='Disabled'
if((Snapshot) -cne $before){throw 'Baseline mutation'}
[IO.File]::AppendAllText($evidence[2],'new evidence')
$latest=Snapshot
Undo-Test
$retained=@(Get-ChildItem -LiteralPath "$lab\releases" -Directory -Filter 'quarantine-*')
if($retained.Count -ne 1 -or (Test-Path -LiteralPath $dest) -or (Snapshot) -cne $latest){throw 'Rollback failure'}
Assert-Tree $retained[0].FullName (Read-Inventory $media)
Write-Output 'PASS publication, duplicate refusal, tamper refusal and quarantine with newer journal retained'
