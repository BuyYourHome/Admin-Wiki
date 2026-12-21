# Pure review functions. No installed paths are opened, and this file has no
# operation that writes, calls the CLI, changes a task or releases a hold.
function Get-TransitionDigest([string]$Text) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try{[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text))).Replace('-','')}
    finally{$sha.Dispose()}
}

function Assert-TransitionInactive($Task,$Processes,[int]$InspectorPid) {
    if($Task.enabled -isnot [bool] -or $Task.enabled -or $Task.state -cne 'Disabled' -or
       $Task.instances -isnot [int] -or $Task.instances -ne 0){throw 'RequireDisabledTask'}
    if($InspectorPid -le 0 -or @($Processes|Where-Object ProcessId -EQ $InspectorPid).Count -ne 1){
        throw 'ProcessInventoryUnavailable'
    }
    # The inspector uses a separate -File invocation. Never exempt its PID
    # or parent. A command containing worker source is itself inconclusive.
    $pattern='Invoke-(?:LowTokenWorker|CodexQueueAdapter|ManagerCommand|Phase6[JTYZ]|AssistedWorker|OneShotCanary)|Manage-ProjectRoomMessage|Install-(?:LowTokenWorker|Phase6G)|Claim-ProjectRoomDispatch'
    foreach($p in $Processes) {
        if([string]::IsNullOrWhiteSpace($p.CommandLine)){throw 'UnreadableCommandLine'}
        if($p.CommandLine -match $pattern){throw 'PossibleDispatcherActivity'}
    }
}

function Test-TransitionClock($Task,[int]$Tick) {
    # Missing scheduling evidence cannot be treated as an unlimited runtime.
    # Zero denotes a verified unlimited limit in this normalized input.
    if($Task.overlap -cne 'IgnoreNew' -or $Tick -le 0){return $false}
    foreach($key in 'task_seconds','trigger_seconds'){
        $limit=$Task.$key
        if($limit -isnot [int] -or $limit -lt 0 -or ($limit -ne 0 -and $limit -lt $Tick+30)){return $false}
    }
    return $true
}

function Assert-TransitionCli($Review,$Observed,$ExpectedIdentity) {
    $pin=$Review.cli
    if($pin.package -cnotmatch '^OpenAI\.Codex_[0-9]+(\.[0-9]+){3}_x64__2p2nqsd0c76g0$' -or
       $pin.sha256 -cnotmatch '^[0-9A-F]{64}$' -or $pin.signer -cnotmatch '^[0-9A-F]{40}$' -or
       $ExpectedIdentity -cnotmatch '^[A-F0-9]{2}(-[A-F0-9]{2}){23}$' -or
       $ExpectedIdentity -cmatch '(-00){16}$'){throw 'MissingReviewBinding'}
    $path='C:\Program Files\WindowsApps\'+$pin.package+'\app\resources\codex.exe'
    if($Observed.old_state -cne 'MissingDirectory' -or $Observed.registrations -ne 1 -or
       $Observed.kind -cne 'Store' -or $Observed.status -cne 'Ok' -or $Observed.development -isnot [bool] -or
       $Observed.development -or $Observed.arch -cne 'X64' -or $Observed.signature -cne 'Valid' -or
       $Observed.path -cne $path -or $Observed.publisher -cne 'CN=50BDFD77-8903-4850-9FFE-6E8522F64D5B' -or
       $Observed.identity -cne $ExpectedIdentity -or $Observed.fresh_identity -cne $ExpectedIdentity -or
       $Observed.reparse -isnot [bool] -or $Observed.reparse){throw 'RegistrationDrift'}
    foreach($key in 'package','sha256','signer','bytes','version'){
        if([string]$Observed.$key -cne [string]$pin.$key){throw "CliDrift-$key"}
    }
}

function New-TransitionProposal($Review,$Expected,$Snapshot,$Observed,$Task,$Processes,[int]$InspectorPid,
    [string]$OriginalJson,$Candidate,$Manifests) {
    Assert-TransitionInactive $Task $Processes $InspectorPid
    if($Review.status -cne 'ReviewOnly' -or $Review.approved -isnot [bool] -or $Review.approved -or
       $Review.source -cne '0.4.15' -or $Review.target -cne '0.4.16' -or
       $Review.tick_seconds -ne 360 -or $Review.claim_seconds -ne 120 -or
       $Review.adapter_seconds -ne 60 -or $Review.cli_seconds -ne 10){throw 'InvalidReviewScope'}
    Assert-TransitionCli $Review $Observed $Expected.identity
    foreach($key in 'config','holds','journal','last_cli','task_markers','intent','prepared','verified','inventory','review'){
        if($Expected.$key -cnotmatch '^[A-F0-9]{64}$' -or $Snapshot.$key -cne $Expected.$key){
            throw "SnapshotDrift-$key"
        }
    }
    if((Get-TransitionDigest $OriginalJson) -cne $Expected.config -or
       $Snapshot.inventory -ine $Review.baseline -or
       $Snapshot.prepared_config -cne $Expected.config -or $Snapshot.verified_config -cne $Expected.config -or
       $Snapshot.prepared_intent -cne $Expected.intent -or $Snapshot.verified_intent -cne $Expected.intent){
        throw 'BrokenPredecessorChain'
    }
    $old=$OriginalJson|ConvertFrom-Json -ErrorAction Stop
    $pkg='OpenAI.Codex_26.1212.2500.0_x64__2p2nqsd0c76g0'
    $base=$Expected.root
    $source="$base\releases\$($Review.source)"
    $target="$base\releases\$($Review.target)"
    if($old.release -cne $Review.source -or $old.schema_version -ne 1 -or $old.adapter_kind -cne 'CodexQueue' -or
       $old.expected_machine -cne 'OFFICEASSIST' -or $old.expected_sid -cne $Expected.sid -or
       $old.owner -cne 'low-token-officeassist' -or $old.generation -cne '0.4.0' -or
       $old.dispatcher_task_id -cne $Expected.dispatcher -or $old.max_tick_seconds -ne 180 -or
       $old.state_directory -cne "$base\production" -or $old.hold_register_sha256 -ine $Expected.holds -or
       $old.adapter_path -cne "$source\low-token\Invoke-CodexQueueAdapter.ps1" -or
       $old.manager_path -cne "$source\manager-bundle\Manage-ProjectRoomMessage.ps1" -or
       $old.manifest_set_sha256 -cne $Review.manifest_set -or
       $old.manifest_directory -cne "$source\manifests\$($Review.manifest_set)" -or
       $old.cli_package_full_name -cne $pkg -or $old.cli_trust_model -cne 'RegisteredSignedOpenAICodexPackage' -or
       $old.cli_path -cne "C:\Program Files\WindowsApps\$pkg\app\resources\codex.exe" -or
       $old.cli_sha256 -ine '936F05BAE8F0EC31AA43CA681B6FA026EE1A5ED89FEFF92B106A7B91A1650DEE'){
        throw 'SourceBindingMismatch'
    }
    if($old.destinations.Count -ne 3 -or $Manifests.Count -ne 3 -or
       @($Manifests.task_id|Sort-Object -Unique).Count -ne 3 -or
       @($Manifests.project_room|Sort-Object -Unique).Count -ne 3){throw 'RoomCount'}
    foreach($m in $Manifests){
        $pins=@($old.destinations|Where-Object {
            $_.machine -ceq $m.execution_machine -and $_.task_id -ceq $m.task_id -and $_.project_room -ceq $m.project_room
        })
        if($pins.Count -ne 1 -or $m.schema_version -ne 2 -or $m.execution_machine -cne 'OFFICEASSIST' -or
           $m.dispatchable -isnot [bool] -or !$m.dispatchable){throw 'RoomBindingMismatch'}
    }
    foreach($key in 'package_sha256','adapter_sha256','manager_sha256','manager_bundle_sha256'){
        if($Candidate.$key -notmatch '^[a-f0-9]{64}$' -or $Candidate.$key -ine $Expected.candidate.$key){
            throw 'CandidateDigestMismatch'
        }
    }
    # A distinct proposed release. No updates to the historical proofs.
    $next=$old.PSObject.Copy()
    $next.release=$Review.target
    $next.cli_path=$Observed.path
    $next.cli_package_full_name=$Review.cli.package
    $next.cli_sha256=$Review.cli.sha256
    $next.max_tick_seconds=$Review.tick_seconds
    $next.adapter_path="$target\low-token\Invoke-CodexQueueAdapter.ps1"
    $next.manager_path="$target\manager-bundle\Manage-ProjectRoomMessage.ps1"
    $next.manifest_directory="$target\manifests\$($Review.manifest_set)"
    $next.package_sha256=$Candidate.package_sha256.ToLowerInvariant()
    $next.manager_bundle_sha256=$Candidate.manager_bundle_sha256.ToLowerInvariant()
    $next.adapter_sha256=$Candidate.adapter_sha256
    $next.manager_sha256=$Candidate.manager_sha256
    $json=$next|ConvertTo-Json -Depth 30
    [pscustomobject][ordered]@{
        status='ReviewOnly';approved=$false;enable_allowed=$false;config=$json
        source_sha256=$Expected.config;candidate_sha256=(Get-TransitionDigest $json)
        predecessor_intent=$Snapshot.intent;predecessor_ticket=$Snapshot.prepared;predecessor_proof=$Snapshot.verified
        review_inventory=$Expected.review;observed_identity=$Observed.identity
        scheduler_budget_fits=(Test-TransitionClock $Task $Review.tick_seconds)
    }
}

# Decide a disabled task's next reference only. The caller's simulated task
# and evidence store are external. There is no scheduler API in this package.
function Get-DisabledTransition([ValidateSet('Select','Rollback')]$Operation,
    $Task,$Processes,[int]$InspectorPid,$Proof,$Observed) {
    Assert-TransitionInactive $Task $Processes $InspectorPid
    if($Proof.status -cne 'ReviewOnly' -or $Proof.approved -isnot [bool] -or $Proof.approved -or
       $Proof.enable_allowed -isnot [bool] -or $Proof.enable_allowed){throw 'ScopeChanged'}
    $before='0.4.15'
    $after='0.4.16'
    if($Operation -ceq 'Rollback'){$before='0.4.16';$after='0.4.15'}
    elseif($Operation -cne 'Select'){throw 'UnknownTransition'}
    if($Task.release -cne $before){throw 'StaleTaskAction'}
    # Rollback restores the disabled predecessor even if the candidate broke.
    $fields=@('source_sha256','predecessor_intent','predecessor_ticket','predecessor_proof','preserved')
    if($Operation -ceq 'Select'){$fields+=@('candidate_sha256','review_inventory','candidate_tree')}
    foreach($field in $fields){
        if($Proof.$field -cnotmatch '^[A-F0-9]{64}$' -or $Observed.$field -cne $Proof.$field){
            throw "TransitionDrift-$field"
        }
    }
    [pscustomobject]@{release=$after;enabled=$false;resume_authorized=$false}
}
