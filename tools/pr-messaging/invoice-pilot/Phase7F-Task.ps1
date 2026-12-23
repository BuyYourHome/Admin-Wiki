# Pure, offline task-export model. No scheduler, executable or filesystem access.
# Load the pinned Phase 7B transition functions before using this file.
function Read-Phase7FTask([string]$Text,[ValidateSet('0.4.15','0.4.16')][string]$Release) {
    $new=($Release -ceq '0.4.16')
    $hash=if($new){'4F58F95AF6B3A81E6DCE5D77E985322906D88D418FB4EBA2B739C0AADC8F792F'}
          else{'5574F61F55B0B45B14C2A90E34D0C76951F103D1E35B4645E34414CAB4E6E157'}
    if($Text.Length -gt 16384 -or (Get-TransitionDigest $Text) -cne $hash){throw 'UnrecognizedTaskBytes'}
    # The retained bytes encode the export STRING as UTF-8. Feed characters
    # to the XML reader so the original UTF-16 declaration remains unchanged.
    $settings=[Xml.XmlReaderSettings]::new()
    $settings.XmlResolver=$null
    $settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit
    $settings.MaxCharactersInDocument=16384
    $reader=[Xml.XmlReader]::Create([IO.StringReader]::new($Text),$settings)
    $doc=[Xml.XmlDocument]::new()
    $doc.XmlResolver=$null
    try{$doc.Load($reader)}finally{$reader.Dispose()}
    $task=$doc.DocumentElement
    $s=$task.Settings
    $tr=$task.Triggers.TimeTrigger
    $principal=$task.Principals.Principal
    $exec=$task.Actions.Exec
    if($task.version -cne '1.3' -or $s.Enabled -cne 'false' -or $s.UseUnifiedSchedulingEngine -cne 'true' -or
       $s.MultipleInstancesPolicy -cne 'IgnoreNew' -or $s.StartWhenAvailable -cne 'true' -or
       $tr.Repetition.Interval -cne 'PT1M' -or $tr.Repetition.Duration -cne 'P3650D' -or
       $tr.Repetition.StopAtDurationEnd -cne 'true' -or $principal.LogonType -cne 'InteractiveToken' -or
       $task.Actions.Context -cne $principal.id -or $exec.Command -ine 'C:\Windows\System32\wscript.exe'){
        throw 'TaskStructureMismatch'
    }
    # MS-TSCH SchRpcRegisterTask. Omission is distinct from
    # unlimited. Unified scheduling does not support a trigger-specific limit.
    if($doc.GetElementsByTagName('ExecutionTimeLimit').Count -ne 1 -or
       $tr.SelectSingleNode("*[local-name()='ExecutionTimeLimit']")){throw 'TriggerOverrideForbidden'}
    $seconds=[Xml.XmlConvert]::ToTimeSpan($s.ExecutionTimeLimit).TotalSeconds
    $clock=@{task_seconds=[int]$seconds;trigger_seconds=72*3600;overlap=[string]$s.MultipleInstancesPolicy}
    if($new){
        if($seconds -ne 390 -or !(Test-TransitionClock $clock 360)){throw 'InsufficientBudget'}
    }elseif($seconds -ne 55 -or (Test-TransitionClock $clock 360)){throw 'UnexpectedPredecessorBudget'}
    $pattern='^//B //NoLogo "([A-Za-z]:\\[^"]+\\releases\\'+[regex]::Escape($Release)+'\\low-token)\\Invoke-LowTokenWorkerHidden\.vbs" '
    if($exec.Arguments -cnotmatch $pattern){throw 'UnexpectedAction'}
    $pkg=$Matches[1]
    $expected='//B //NoLogo "{0}\Invoke-LowTokenWorkerHidden.vbs" "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" "{0}\Invoke-LowTokenWorker.ps1" "{0}\config.json" "Live"' -f $pkg
    if(!$expected.Equals($exec.Arguments,[StringComparison]::Ordinal)){throw 'ActionMismatch'}
    [pscustomobject]@{
        digest=$hash;release=$Release;principal=$principal.UserId;package=$pkg;arguments=$expected
        task_seconds=[int]$seconds;trigger_override=$null;enabled=$false;overlap=$clock.overlap
    }
}

function New-Phase7FTask([string]$Original) {
    $old=Read-Phase7FTask $Original '0.4.15'
    $newArgs=$old.arguments.Replace('\releases\0.4.15\','\releases\0.4.16\')
    # Never serialize the DOM. Preserve the declaration, line endings, original
    # boundary, battery/idle behavior, trigger, principal and every implicit field.
    $result=$Original.Replace('<Arguments>'+$old.arguments+'</Arguments>','<Arguments>'+$newArgs+'</Arguments>')
    $result=$result.Replace('<ExecutionTimeLimit>PT55S</ExecutionTimeLimit>','<ExecutionTimeLimit>PT6M30S</ExecutionTimeLimit>')
    $new=Read-Phase7FTask $result '0.4.16'
    if($old.principal -cne $new.principal -or $old.package.Replace('\0.4.15\','\0.4.16\') -cne $new.package){
        throw 'IdentityMismatch'
    }
    $result
}

# Bind the reviewed task pair to the same sealed, synthetic release rehearsal.
# The predecessor can be recovered when the candidate files become unreadable.
function Get-Phase7FChange {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Select','Rollback')][string]$Operation,
          [string]$Current,[string]$Original,[string]$Candidate,[string]$SealedPlan,
          [string]$PlanPin,[hashtable]$Inputs,$Evidence,$Recovery,[string]$ObservedPrincipal,
          [Parameter(Mandatory)][string]$LabXml)
    if($Operation -cnotin 'Select','Rollback'){throw 'UnknownOperation'}
    $select=($Operation -ceq 'Select')
    $source=if($select){'0.4.15'}else{'0.4.16'}
    $target=if($select){'0.4.16'}else{'0.4.15'}
    $now=Read-Phase7FTask $Current $source
    $prior=Read-Phase7FTask $Original '0.4.15'
    if($prior.principal -cne $ObservedPrincipal -or $now.principal -cne $ObservedPrincipal){throw 'PrincipalMismatch'}
    if((Get-TransitionDigest $SealedPlan) -cne $PlanPin){throw 'PlanDrift'}
    $plan=$SealedPlan|ConvertFrom-Json -ErrorAction Stop
    $task=$Inputs.Task
    # Physical paths and task ID in the synthetic release lab are independent
    # of the captured host. Require the same logical relative file bindings.
    if($select){
        if(!(New-Phase7FTask $Original).Equals($Candidate,[StringComparison]::Ordinal)){throw 'CandidateDrift'}
        $cfg=$plan.proof.config|ConvertFrom-Json -ErrorAction Stop
        $folder="$($Inputs.Expected.root)\releases\0.4.16"
        if($cfg.release -cne $target -or $cfg.adapter_path -cne "$folder\low-token\Invoke-CodexQueueAdapter.ps1" -or
           $cfg.max_tick_seconds -ne 360 -or $cfg.cli_package_full_name -cne $Inputs.Review.cli.package -or
           $cfg.cli_sha256 -cne $Inputs.Review.cli.sha256){throw 'CandidateBindingMismatch'}
    }
    # The 7D library operates on its own synthetic task. Its simulated two-limit
    # XML is never a source for the actual export and never leaves the fixture.
    $guard=Get-Phase7DAction -Operation $Operation -PlanJson $SealedPlan -ExpectedPlanHash $PlanPin -CurrentXml $LabXml -Inputs $Inputs -Evidence $Evidence -Recovery $Recovery
    if($guard.enabled -or $guard.resume_authorized -or $guard.release -cne $target -or $task.release -cne $source){
        throw 'ReleaseDecisionMismatch'
    }
    $xml=if($select){$Candidate}else{$Original}
    [pscustomobject]@{scope='OfflineReviewOnly';release=$target;xml=$xml;enabled=$false;resume_authorized=$false}
}
