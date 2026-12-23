#requires -Version 5.1
# WVE offline only. Run directly with the two inputs. The Phase 7D lab
# dot-sources these same test routines while its synthetic locks are held.
[CmdletBinding()]
param([string]$ReviewZip,[string]$TaskExport)

function Read-Phase7FText([string]$Path){
    # ReadAllText can auto-detect a BOM. Check the actual byte sequence instead.
    if($Path -notmatch '^[a-z]:\\' -or $Path.Substring(2).Contains(':') -or
       [IO.DriveInfo]::new($Path.Substring(0,1)).DriveType -ne 'Fixed'){throw 'Local export required'}
    $full=[IO.Path]::GetFullPath($Path)
    if($full.StartsWith($repo+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Keep captured data outside Git'}
    for($p=$full;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){throw 'Linked export'}
    }
    if([IO.FileInfo]::new($full).Length -gt 16384){throw 'Oversize export'}
    $enc.GetString([IO.File]::ReadAllBytes($full))
}

function Get-ExportDecision([string]$Operation){
    $rollback=$Operation -ceq 'Rollback'
    $original=Read-Phase7FText "$lab\original.utf8.txt"
    $candidate=if(!$rollback){Read-Phase7FText "$lab\candidate.utf8.txt"}
    $params=@{
        Operation=$Operation;Current=(Read-Phase7FText "$lab\current.utf8.txt")
        Original=$original;Candidate=$candidate;ObservedPrincipal=$observedSID
        SealedPlan=[IO.File]::ReadAllText("$lab\plan.json");PlanPin=$planPin
        Inputs=$inputs;Recovery=$fixture;Evidence=(Read-FixtureEvidence -Rollback:$rollback)
        LabXml=(Read-Phase7FText $xmlPath)
    }
    Get-Phase7FChange @params
}

function Save-ExportDecision($Decision){
    if($Decision.scope -cne 'OfflineReviewOnly' -or $Decision.enabled -or $Decision.resume_authorized){
        throw 'Refused enabled task'
    }
    $stage="$lab\export-$([guid]::NewGuid().ToString('N')).tmp"
    TextFile $stage $Decision.xml
    [IO.File]::Replace($stage,"$lab\current.utf8.txt","$stage.backup")
    $readback=Read-Phase7FText "$lab\current.utf8.txt"
    if(!$readback.Equals($Decision.xml,[StringComparison]::Ordinal)){throw 'Unexpected task readback'}
    $null=Read-Phase7FTask $readback $Decision.release
}

function Start-Phase7FRehearsal([string]$Export){
    $raw=Read-Phase7FText $Export
    $before=Read-Phase7FTask $raw '0.4.15'
    $observedSID=$before.principal
    $target=New-Phase7FTask $raw
    $after=Read-Phase7FTask $target '0.4.16'
    if($after.task_seconds -ne ($nextCfg.max_tick_seconds+30) -or $null -ne $after.trigger_override){
        throw 'Unexpected target budget'
    }
    TextFile "$lab\original.utf8.txt" $raw
    TextFile "$lab\current.utf8.txt" $raw
    TextFile "$lab\candidate.utf8.txt" $target
    # Verify the actual release files underlying all three rewritten paths.
    foreach($file in 'Invoke-LowTokenWorkerHidden.vbs','Invoke-LowTokenWorker.ps1','config.json'){
        foreach($item in $before,$after){
            $path="$lab\releases\$($item.release)\low-token\$file"
            if(!$item.arguments.Contains('"'+$item.package+'\'+$file+'"') -or ![IO.File]::Exists($path)){
                throw 'Unbound release path'
            }
        }
    }
    $bad=@(
        $target.Replace('PT6M30S','PT6M29S')
        $target.Replace('PT6M30S','PT0S')
        $target.Replace('</Repetition>','</Repetition><ExecutionTimeLimit>PT6M30S</ExecutionTimeLimit>')
        $target.Replace('<Enabled>false','<Enabled>true')
        $target.Replace('IgnoreNew','Parallel')
        $target.Replace('PT1M','PT2M')
        $target.Replace('StopAtDurationEnd>true','StopAtDurationEnd>false')
        $target.Replace('UseUnifiedSchedulingEngine>true','UseUnifiedSchedulingEngine>false')
        $target.Replace('DisallowStartIfOnBatteries>true','DisallowStartIfOnBatteries>false')
        $target.Replace('StopIfGoingOnBatteries>true','StopIfGoingOnBatteries>false')
        $target.Replace('StopOnIdleEnd>true','StopOnIdleEnd>false')
        $target.Replace('InteractiveToken','Password')
        $target.Replace('Invoke-LowTokenWorkerHidden.vbs','other.vbs')
        $target.Replace('0.4.16\low-token\config.json','0.4.15\low-token\config.json')
        $target.Replace('UTF-16','UTF-8')
        $target.Replace([string][char]13,'')
        $target.Replace('version="1.3"','version="1.4"')
        ([string][char]0xFEFF+$target)
        ($target+[char]10)
    )
    foreach($invalid in $bad){
        if($invalid.Equals($target)){throw 'Inactive negative case'}
        Reject UnrecognizedTaskBytes {Read-Phase7FTask $invalid '0.4.16'}
        # Also exercise the independent change detector without the target pin.
        TextFile "$lab\altered.utf8.txt" $invalid
        $rejected=$false
        try{
            & "$PSScriptRoot\Test-Phase7FDelta.ps1" -OriginalPath $Export -CandidatePath "$lab\altered.utf8.txt" -RestoredPath "$lab\current.utf8.txt" | Out-Null
        }catch{$rejected=$true}
        if(!$rejected){throw 'Independent comparison accepted a changed candidate'}
    }
    "PASS Both validators rejected $($bad.Count) altered exports including an explicit trigger override."
    $observedSID='different'
    Reject PrincipalMismatch {Get-ExportDecision Select}
    $observedSID=$before.principal
    $task.enabled=$true;Reject RequireDisabledTask {Get-ExportDecision Select};$task.enabled=$false
    $task.instances=1;Reject RequireDisabledTask {Get-ExportDecision Select};$task.instances=0
    TextFile "$lab\candidate.utf8.txt" $bad[2]
    Reject CandidateDrift {Get-ExportDecision Select}
    TextFile "$lab\candidate.utf8.txt" $target
    $cliState=$store.status
    $store.status='Missing';Reject RegistrationDrift {Get-ExportDecision Select};$store.status=$cliState
    TextFile "$lab\current.utf8.txt" ($raw+[char]10)
    Reject UnrecognizedTaskBytes {Get-ExportDecision Select}
    TextFile "$lab\current.utf8.txt" $raw
    Save-ExportDecision (Get-ExportDecision Select)
    Reject UnrecognizedTaskBytes {Get-ExportDecision Select}
    if((Digest "$lab\current.utf8.txt") -cne $after.digest){throw 'Unexpected selection'}
    "PASS Disabled 0.4.16 with task-wide 390 seconds and no trigger override. SHA256 $($after.digest)"
}

function Complete-Phase7FRehearsal([string]$Export){
    # Re-open the pinned files after the simulated interruption. Verify damage
    # was injected in the lab, then restore from the actual saved original.
    if($store.status -cne 'Missing' -or ![IO.File]::Exists("$next\low-token\fixture-damage.txt")){
        throw 'Interrupted recovery precondition'
    }
    $raw=Read-Phase7FText $Export
    $before=Read-Phase7FTask $raw '0.4.15'
    $observedSID=$before.principal
    TextFile "$lab\original.utf8.txt" ($raw+[char]10)
    Reject UnrecognizedTaskBytes {Get-ExportDecision Rollback}
    TextFile "$lab\original.utf8.txt" $raw
    $task.instances=1;Reject RequireDisabledTask {Get-ExportDecision Rollback};$task.instances=0
    $saved=[IO.File]::ReadAllText("$prior\prepared.json")
    TextFile "$prior\prepared.json" 'damaged'
    Reject TransitionDrift-predecessor_ticket {Get-ExportDecision Rollback}
    TextFile "$prior\prepared.json" $saved
    Save-ExportDecision (Get-ExportDecision Rollback)
    Reject UnrecognizedTaskBytes {Get-ExportDecision Rollback}
    $restored="$lab\restored.utf8.txt"
    [IO.File]::Copy("$lab\current.utf8.txt",$restored)
    & "$PSScriptRoot\Test-Phase7FDelta.ps1" -OriginalPath $Export -CandidatePath "$lab\candidate.utf8.txt" -RestoredPath $restored
    if((Digest $restored) -cne $before.digest -or (Digest $Export) -cne $before.digest){throw 'Rollback mismatch'}
    "PASS Disabled 0.4.15 exact rollback after simulated candidate and CLI failure. SHA256 $($before.digest)"
}

if($MyInvocation.InvocationName -ne '.'){
    $ErrorActionPreference='Stop'
    if(!$ReviewZip -or !$TaskExport){throw 'Specify -ReviewZip and -TaskExport'}
    & "$PSScriptRoot\Test-Phase7D.ps1" -ZipPath $ReviewZip -ExactExportPath $TaskExport -ExpectedSha256 'B120EA0CA108FC214D98D1FA2893024EA8C45FEC9D0DF34F5A671E474C15E3BB'
}
