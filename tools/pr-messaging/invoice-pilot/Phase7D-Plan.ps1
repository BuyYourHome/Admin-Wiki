# Pure functions for disabled, offline review. Inputs are simulated data.
# Load the pinned 7B transition functions and the task and recovery models first.
function Get-Phase7DClock([string]$Xml) {
    # Caller first validates an exact generated fixture. Keep an independent
    # check of both time limits, overlap protection and the disabled state.
    $doc=[Xml.XmlDocument]::new()
    $doc.XmlResolver=$null
    $doc.LoadXml($Xml)
    $settings=$doc.DocumentElement.Settings
    $trigger=$doc.DocumentElement.Triggers.TimeTrigger
    if($settings.Enabled -cne 'false' -or $settings.MultipleInstancesPolicy -cne 'IgnoreNew' -or
       $trigger.Repetition.Interval -cne 'PT1M' -or $doc.GetElementsByTagName('ExecutionTimeLimit').Count -ne 2){
        throw 'TaskSettingsDrift'
    }
    $taskSeconds=[Xml.XmlConvert]::ToTimeSpan($settings.ExecutionTimeLimit).TotalSeconds
    $triggerSeconds=[Xml.XmlConvert]::ToTimeSpan($trigger.ExecutionTimeLimit).TotalSeconds
    if($taskSeconds -ne 390 -or $triggerSeconds -ne 390){throw 'Require390Seconds'}
    $clock=@{overlap=[string]$settings.MultipleInstancesPolicy;task_seconds=[int]$taskSeconds;trigger_seconds=[int]$triggerSeconds}
    if(!(Test-TransitionClock $clock 360)){throw 'InsufficientTaskBudget'}
    $clock
}

function Get-Phase7DRecoveryDigest($Snapshot) {
    $report=Get-Phase7DRecoveryPlan -Snapshot $Snapshot
    if($report.status -cne 'OfflineReviewOnly' -or $report.approved -or $report.dispatch_allowed -or
       $report.replay_allowed -or $report.release_allowed -or $report.holds -ne 2 -or
       $report.held_queued -ne $report.queued -or !$report.private_recovery_blocked){
        throw 'RecoveryScopeChanged'
    }
    # Bind all normalized metadata, including individual attempts. Equal
    # counts or identical warning lists alone cannot validate a reread.
    Get-TransitionDigest ($Snapshot|ConvertTo-Json -Depth 15 -Compress)
}

function New-Phase7DPlan {
    [CmdletBinding()]
    param([hashtable]$Inputs,[string]$Xml,$Recovery,[string]$Preserved,[string]$CandidateTree)
    $ref=$Inputs.Expected
    if($Inputs.Task.release -cne '0.4.15' -or $Inputs.Task.overlap -cne 'IgnoreNew' -or
       $Inputs.Task.task_seconds -ne 55 -or $null -ne $Inputs.Task.trigger_seconds -or
       (Get-TransitionDigest $Xml) -cne $ref.original_xml){throw 'PredecessorTaskDrift'}
    $old="$($ref.root)\releases\0.4.15\low-token"
    $new="$($ref.root)\releases\0.4.16\low-token"
    $target=New-Phase7DTask -Xml $Xml -OldPackage $old -NewPackage $new -Principal $ref.sid
    $clock=Get-Phase7DClock $target
    $config=New-TransitionProposal @Inputs
    if($config.scheduler_budget_fits -or $config.approved -or $config.enable_allowed){throw 'InvalidPredecessor'}
    $gate=Get-Phase7DRecoveryDigest $Recovery
    if($Preserved -cnotmatch '^[0-9A-F]{64}$' -or $CandidateTree -cnotmatch '^[0-9A-F]{64}$' -or
       $gate -cne $ref.recovery -or $Preserved -cne $ref.preserved -or $CandidateTree -cne $ref.candidate_tree){
        throw 'UnreviewedEvidence'
    }
    $config|Add-Member preserved $Preserved
    $config|Add-Member candidate_tree $CandidateTree
    $cli=$Inputs.Review.cli
    $binding=[ordered]@{
        package=$cli.package;sha256=$cli.sha256;signer=$cli.signer;bytes=$cli.bytes;version=$cli.version
        holds=$ref.holds;journal=$ref.journal;last_cli=$ref.last_cli;task_markers=$ref.task_markers
        inventory=$ref.inventory;manifest_set=$Inputs.Review.manifest_set
    }
    [pscustomobject][ordered]@{
        binding=(Get-TransitionDigest ($binding|ConvertTo-Json -Compress))
        scope='OfflineReviewOnly';approved=$false;enabled=$false;release_allowed=$false;dispatch_allowed=$false
        old_xml=$Xml;new_xml=$target;before=$ref.original_xml;after=(Get-TransitionDigest $target)
        task_seconds=$clock.task_seconds;trigger_seconds=$clock.trigger_seconds
        proof=$config;recovery=$gate;identity=$ref.identity;principal=$ref.sid
    }
}

function Get-Phase7DAction {
    [CmdletBinding()]
    param([Parameter(Mandatory)][ValidateSet('Select','Rollback')][string]$Operation,
          [Parameter(Mandatory)][string]$PlanJson,[Parameter(Mandatory)][string]$ExpectedPlanHash,
          [Parameter(Mandatory)][string]$CurrentXml,[hashtable]$Inputs,$Evidence,$Recovery)
    if((Get-TransitionDigest $PlanJson) -cne $ExpectedPlanHash){throw 'PlanDrift'}
    $plan=$PlanJson|ConvertFrom-Json -ErrorAction Stop
    if($plan.scope -cne 'OfflineReviewOnly' -or $plan.enabled -or $plan.approved -or
       $plan.release_allowed -or $plan.dispatch_allowed){throw 'ScopeChanged'}
    $useNew=($Operation -ceq 'Select')
    if(!$useNew -and $Operation -cne 'Rollback'){throw 'AmbiguousOperation'}
    $expectedXml=if($useNew){$plan.before}else{$plan.after}
    if((Get-TransitionDigest $CurrentXml) -cne $expectedXml){throw 'TaskChanged'}
    $task=$Inputs.Task
    Assert-TransitionInactive $task $Inputs.Processes $Inputs.InspectorPid
    if($plan.principal -cne $Inputs.Expected.sid -or $plan.before -cne $Inputs.Expected.original_xml -or
       $plan.before -cne (Get-TransitionDigest $plan.old_xml) -or $plan.after -cne (Get-TransitionDigest $plan.new_xml)){
        throw 'TaskIdentityMismatch'
    }
    if($useNew){
        if($Evidence.candidate_tree -isnot [string] -or $Evidence.preserved -isnot [string] -or
           $Evidence.candidate_tree -cnotmatch '^[0-9A-F]{64}$' -or $Evidence.preserved -cnotmatch '^[0-9A-F]{64}$'){
            throw 'MissingEvidence'
        }
        # Derive the target again from fresh evidence. Refuse a swap after
        # drift in the CLI, candidate files, original installation, or backlog.
        $fresh=New-Phase7DPlan -Inputs $Inputs -Xml $CurrentXml -Recovery $Recovery -Preserved $Evidence.preserved -CandidateTree $Evidence.candidate_tree
        if((Get-TransitionDigest ($fresh|ConvertTo-Json -Compress -Depth 15)) -cne $ExpectedPlanHash){
            throw 'RevalidationFailed'
        }
        $xml=$plan.new_xml
    }else{
        # The independently sealed predecessor remains restorable even when
        # the new CLI, review archive, or staged candidate is no longer usable.
        $xml=$plan.old_xml
    }
    $change=Get-DisabledTransition $Operation $task $Inputs.Processes $Inputs.InspectorPid $plan.proof $Evidence
    if($change.enabled -or $change.resume_authorized){throw 'ActivationForbidden'}
    [pscustomobject]@{release=$change.release;xml=$xml;enabled=$false;resume_authorized=$false}
}
