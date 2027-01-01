# Explicit isolated route only. Absence of Desktop observation never selects it.
# The host digest identifies the running app. It says nothing about idle state.
function Get-PrValidationLocalProof($Permit,$Channel,$Config,$Record,$Plan) {
    $pin=$Channel.target
    if ($Permit.scope -cne 'SingleSyntheticWithActivation' -or $Permit.desktop_transport -cne 'LockedLocalQueue' -or
        $Permit.activation_policy -cne 'OnceAfterAcknowledgment' -or $Permit.approved -isnot [bool] -or !$Permit.approved -or
        $Permit.business_action_authorized -isnot [bool] -or $Permit.business_action_authorized -or
        $Permit.message_id -cne $Record.message_id -or $Record.dispatch_id -cne $Record.message_id -or
        $Permit.payload_hash -cne $Record.payload_hash -or $Plan.ExpectedHash -cne $Record.payload_hash -or
        $Plan.MessageId -cne $Record.message_id -or $Config.dispatcher_task_id -cne $Permit.dispatcher_task_id -or
        $Plan.DispatcherTaskId -cne $Permit.dispatcher_task_id -or
        $Channel -isnot [hashtable] -or $Channel.ContainsKey('binding') -or $Channel.verify_host -isnot [scriptblock] -or
        !(Test-PrDesktopProjectPin $pin) -or $pin.machine -cne $Config.expected_machine -or
        $pin.machine -cne [Environment]::MachineName -or $pin.machine -cne $Permit.machine -or
        $pin.task_id -cne $Permit.activation_task_id -or $pin.task_id -ceq $Config.dispatcher_task_id -or
        $pin.project_id -cne $Permit.project_id -or $Config.destinations.Count -ne 1 -or
        !(Test-LtPinnedDestination $Config $pin) -or !(Test-LtPinnedDestination $Config $Record.destination)) {
        throw 'ActivationBindingMismatch'
    }
    $hostDigest=& $Channel.verify_host $Channel
    if ($hostDigest -isnot [string] -or $hostDigest -cnotmatch '^[0-9a-f]{64}\z') { throw 'ActivationHostUnverified' }
    $proof=Get-LtSha256 (@('IsolatedActivation/v1',$hostDigest,$pin.machine,$pin.project_room,$pin.task_id,
        $pin.workspace,$pin.project_id,$Plan.OwnerVersion,$Permit.build,$Permit.manifest_sha256) -join '/')
    Get-PrAttemptReadinessProof $proof $Record $Plan.AttemptId $Plan.ExpectedConfigHash
}

function Get-PrValidationReceiptStatus($Claim,$Current) {
    if ($Current -isnot [pscustomobject] -or $Current.authoritative -isnot [bool] -or !$Current.authoritative -or
        $Current.message_id -cne $Claim.message_id -or $Current.dispatch_id -cne $Claim.dispatch_id -or
        $Current.payload_hash -cne $Claim.payload_hash -or (Get-LtPayloadHash $Current) -cne $Claim.payload_hash -or
        $Current.schema_version -ne 1 -or $Current.max_attempts -ne $Claim.max_attempts -or
        $null -ne $Current.administrative_closure -or $Current.attempts -isnot [array] -or
        ($Current.attempt_count -isnot [int] -and $Current.attempt_count -isnot [long]) -or
        $Current.attempt_count -ne 1 -or $Current.attempts.Count -ne 1) { return 'Unverified' }
    $attempt=$Current.attempts[0]
    foreach ($field in 'attempt_id','transport_owner','transport_generation') {
        if ($attempt.$field -isnot [string] -or $attempt.$field -cne $Claim.attempts[0].$field) { return 'Unverified' }
    }
    if ((Get-LtVersion $Current) -ceq (Get-LtVersion $Claim) -and $Current.state -ceq 'Delivery Attempted' -and
        !$Current.receipt -and !$Current.result -and $attempt.outcome -ceq 'Pending') { return 'Pending' }
    $receipt=$Current.receipt
    if ($attempt.outcome -cne 'Delivered' -or $receipt -isnot [pscustomobject] -or $receipt.message_id -cne $Claim.message_id -or
        $receipt.dispatch_id -cne $Claim.dispatch_id -or $receipt.payload_hash -cne $Claim.payload_hash -or
        !(Test-LtReceipt $Current)) { return 'Unverified' }
    $start=ConvertTo-PrValidationUtc $attempt.started_at_utc
    $finish=ConvertTo-PrValidationUtc $attempt.completed_at_utc
    $accepted=ConvertTo-PrValidationUtc $receipt.accepted_at_utc
    if (!$start -or !$finish -or !$accepted -or $start -cne (ConvertTo-PrValidationUtc $Claim.attempts[0].started_at_utc) -or
        $finish -lt $start -or $accepted -lt $finish -or $Current.events -isnot [array] -or
        $Current.events.Count -lt 3 -or (Get-LtVersion @($Current.events[0],$Current.events[1])) -cne (Get-LtVersion $Claim.events)) {
        return 'Unverified'
    }
    # This permit only admits the synthetic status lifecycle. Its final
    # result must explicitly confirm that no business action took place.
    $expected=@('Accepted')
    if ($Current.state -cin 'Processing','Completed') { $expected+='ProcessingStarted' }
    if ($Current.state -ceq 'Completed') {
        $result=$Current.result
        $completed=ConvertTo-PrValidationUtc $result.completed_at_utc
        if (!$completed -or $result.state -cne 'Completed' -or $result.machine -cne $receipt.machine -or
            $result.data.message_id -cne $Claim.message_id -or $result.data.payload_hash -cne $Claim.payload_hash -or
            $result.data.business_action_performed -isnot [bool] -or $result.data.business_action_performed) { return 'Unverified' }
        $expected+='FinalResult'
    } elseif ($Current.state -cnotin 'Accepted','Processing' -or $null -ne $Current.result) { return 'Unverified' }
    if ($Current.events.Count -ne ($expected.Count+2)) { return 'Unverified' }
    $prior=$accepted
    for ($i=0;$i -lt $expected.Count;$i++) {
        $event=$Current.events[$i+2]
        $time=ConvertTo-PrValidationUtc $event.at_utc
        if (!$time -or $time -lt $prior -or $event.event -cne $expected[$i] -or
            $event.actor.task_id -cne $receipt.task_id -or $event.actor.machine -cne $receipt.machine -or
            $event.actor.project_room -cne $receipt.project_room -or
            ($expected[$i] -ceq 'FinalResult' -and ($completed -lt $prior -or $completed -gt $time))) { return 'Unverified' }
        $prior=$time
    }
    return 'Accepted'
}

# The grace period and confirmation wait are bounded. No new scheduler,
# submission, receipt write or retry. Production checks receipts on later ticks.
function Wait-PrActivationGrace($Entry,[scriptblock]$Remaining) {
    $done=Get-PrActivationTime $Entry.submission_completed_at_utc
    $pause=[math]::Ceiling(($done.AddSeconds(30)-[datetime]::UtcNow).TotalMilliseconds)
    if ($pause -gt 30000 -or (& $Remaining) -lt (45000+[Math]::Max(0.0,$pause))) { throw 'InsufficientBudget' }
    if ($pause -gt 0) { Start-Sleep -Milliseconds ([int]$pause) }
}

function Wait-PrValidationReceipt($Claim,$Config,$Plan,[scriptblock]$ReadClaim,[scriptblock]$Remaining) {
    # Only the exact submitted record. A failed read ends observation and
    # cannot trigger another launch. Leave time for the manager lock timeout.
    $status='Pending'
    $timer=[Diagnostics.Stopwatch]::StartNew()
    foreach ($delay in 5,5,10,15,20,20,20,20) {
        if ((& $Remaining) -lt (20000+1000*$delay) -or ($timer.Elapsed.TotalSeconds+$delay) -ge 120) { break }
        Start-Sleep -Seconds $delay
        if ((& $Remaining) -lt 20000 -or $timer.Elapsed.TotalSeconds -ge 120) { break }
        $status=Get-PrValidationReceiptStatus $Claim (& $ReadClaim $Plan $Config)
        if ($status -cne 'Pending') { break }
    }
    $status
}

function Invoke-PrValidationActivation {
    param($Run,$Channel,$Config,$Claim,$Plan,$Entry,$Proof,
        [scriptblock]$VerifyBinding,[scriptblock]$ReadOwner,[scriptblock]$ReadClaim,[scriptblock]$Remaining)
    $ErrorActionPreference='Stop'
    $state=[ordered]@{activation='Deferred';receipt='Unverified';delivery_verified=$false}
    try {
        if ($Proof.queue_message_id -cne $Entry.submission_evidence.queue_message_id -or
            $Proof.attempt_id -cne $Entry.attempt_id -or $Proof.message_id -cne $Entry.message_id -or
            $Proof.destination_task_id -cne $Entry.destination_task_id -or $Proof.notification_count -ne 1 -or
            $Proof.status -cne 'QueuedAwaitingReceipt') { throw 'WrongActivationProof' }
        Wait-PrActivationGrace $Entry $Remaining
        $null=& $VerifyBinding
        $checkHost={
            if ((Get-LtVersion (& $ReadOwner)) -cne $Plan.OwnerVersion) { throw 'ActivationOwnerChanged' }
            Get-PrValidationLocalProof $Run.Permit $Channel $Config $Claim $Plan
        }
        $current=& $ReadClaim $Plan $Config
        $state.receipt=Get-PrValidationReceiptStatus $Claim $current
        if ($state.receipt -ceq 'Pending') {
            if ((& $checkHost) -cne $Plan.RecipientProof -or (& $Remaining) -lt 35000) { throw 'ActivationHostChanged' }
            # Recheck after reserving too. If Jean accepts during verification,
            # the reservation remains spent and Windows receives no request.
            $recheck={
                $digest=& $checkHost
                $state.receipt='Unverified'
                $final=& $ReadClaim $Plan $Config
                $state.receipt=Get-PrValidationReceiptStatus $Claim $final
                if ($state.receipt -cne 'Pending') { throw 'ClaimChanged' }
                $digest
            }
            $state.activation=Invoke-PrAcknowledgedActivation $Config $Entry $Claim $current $Plan.RecipientProof $Remaining $recheck
            if ($state.activation -cin 'ActivationRequested','ActivationUnconfirmed' -and (& $Remaining) -ge 25000) {
                $state.receipt='Unverified'
                $state.receipt=Wait-PrValidationReceipt $Claim $Config $Plan $ReadClaim $Remaining
            }
        } elseif ($state.receipt -ceq 'Accepted') { $state.activation='AlreadyAccepted' }
        $state.delivery_verified=($state.receipt -ceq 'Accepted')
    } catch {
        if ($state.activation -ceq 'Deferred' -and $_.Exception.Message -cin 'InsufficientBudget','ActivationOwnerChanged',
            'ActivationHostChanged','ActivationSessionNotLocked','ActivationHostUnverified','LocalProfileUnverified') {
            $state.activation=$_.Exception.Message
        }
    }
    [pscustomobject]$state
}
