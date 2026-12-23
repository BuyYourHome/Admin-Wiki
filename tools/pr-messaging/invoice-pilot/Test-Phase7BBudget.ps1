#requires -Version 5.1
# WVE only. Exercise the candidate's decision logic in memory, without loading an entry point.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Media)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
if ($PSVersionTable.PSVersion.Major -ne 5 -or $env:COMPUTERNAME -ine 'WES-VIDEOEDITOR' -or
    $MyInvocation.InvocationName -eq '.' -or $Media -notmatch '^[a-z]:[\\/]' -or
    [IO.DriveInfo]::new($Media.Substring(0,1)).DriveType -ne 'Fixed') {
    throw 'Use a dedicated Windows PowerShell 5.1 process and an absolute local WVE media directory'
}
function Read-FixtureAst($Name,$Digest) {
    $file=[IO.Path]::GetFullPath([IO.Path]::Combine($Media,'low-token',$Name))
    for ($p=$file; $p; $p=[IO.Path]::GetDirectoryName($p)) {
        if ([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint) { throw 'Media link rejected' }
    }
    $bytes=[IO.File]::ReadAllBytes($file)
    $sha=[Security.Cryptography.SHA256]::Create()
    try {
        if ([BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') -cne $Digest) { throw "Review drift in $Name" }
    } finally { $sha.Dispose() }
    $text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes).TrimStart([char]0xfeff)
    $tokens=$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseInput($text,[ref]$tokens,[ref]$errors)
    if ($errors.Count) { throw "Parse failure in $Name" }
    $ast
}
$worker=Read-FixtureAst 'Invoke-LowTokenWorker.ps1' '522CA4566659B9C17D116CF8CBF5C66AE6A69763F365206CD9B5CCAFCFDF9F70'
$common=Read-FixtureAst 'Common.ps1' 'FE433AB4289A45ACB02845D2E142F2CB8AF0718A343BAD3A6487DBD0F358D7AF'
if ($worker.EndBlock.Statements[0].Extent.Text -cne "throw 'UnboundPhase7B'") { throw 'Missing worker guard' }
$statements=$worker.EndBlock.Statements+$common.EndBlock.Statements
foreach ($name in 'Test-LtTickBudget','Invoke-Manager','New-JournalEntry','Get-LtSha256','Get-LtVersion',
                  'Test-LtHeld','Get-LtOrderedCandidates','Assert-LtUuid','Test-LtQueueAcknowledgment') {
    $fn=@($statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name })
    if ($fn.Count -ne 1) { throw "Missing or duplicate function $name" }
    . ([scriptblock]::Create($fn[0].Extent.Text))
}
# Only the candidate loop and its final status expression, never startup, recovery or persistence.
$body=$worker.EndBlock.Statements[-1].Body.Statements
if (!$body[-2].Extent.Text.StartsWith('foreach($r in @(Get-LtOrderedCandidates') -or
    !$body[-1].Extent.Text.StartsWith('$health.status=if(')) { throw 'Unexpected worker structure' }
$decision=[scriptblock]::Create($body[-2].Extent.Text+[Environment]::NewLine+$body[-1].Extent.Text)

function Test-FixtureTick($Scenario,$Expected,$Counts,$Outcome=$null) {
    $cfg=@{release='0.4.16';max_tick_seconds=360;adapter_path='fixture';adapter_sha256='fixture';package_sha256='fixture'
        powershell_path='mock';manager_path='mock';manager_sha256='mock';manager_bundle_sha256='mock';queue_path='mock'
        client_path='mock';manifest_directory='mock';owner='mock';generation='mock';dispatcher_task_id='dispatcher'
        fixture_root='mock';cli_path='mock';cli_sha256='mock';state_directory='mock'}
    $health=@{status='Running';claims=0;claim_attempts=0;adapter_attempts=0;submissions=0;attention=@();candidates=@()
        config_sha256='mock';diagnostics=@{manager_calls=@();before_conditional_claim=@()}}
    $watch=@{Elapsed=@{TotalSeconds=135.0};ElapsedMilliseconds=135000}
    $script:PrHashMetrics=@{calls=0}
    $journal=@{entries=@()}
    $Mode='Validation';$FailurePoint='None';$nextCheckpoint=0
    $ConfigPath='fixture\config.json';$configurationHash='mock'
    $MessageId='fixture-01';$target=@{task_id='fixture-id';project_room='fixture-room'}
    $scoped=@(@{message_id=$MessageId;dispatch_id=$MessageId;destination=$target;payload_hash='fixture';state='Queued';created_at_utc='fixture'})
    $holds=@(@{message_id='other';attempt_id='other';task_id='other';project_room='other'})
    $outstandingTasks=@();$client=$manifests=$records=$integrityValidity=$destinationHoldIndex=$null
    $calls=@{claims=0;adapters=0}
    function Test-LtRecord { 'Eligible' }
    function Test-LtPinnedDestination { $true }
    function Save-LtCheckpoint {}
    function Save-Journal {
        if($Scenario -ceq 'SlowWrite' -and $entry.phase -ceq 'submission_started'){$watch.Elapsed.TotalSeconds+=0.001}
    }
    function Set-LtPhase {}
    function Invoke-CrashTestPause {}
    function Stop-PrIntegritySnapshot {}
    function Join-Path($Root,$Leaf) { "fixture\$Leaf" }
    function Get-FileHash { @{Hash='fixture'} }
    function Get-LtPackageHash { 'fixture' }
    function Get-LtSubmissionMarkerPath { 'mock-marker' }
    function Test-Path { $Scenario -cne 'NoMarker' }
    function Read-LtHolds { if ($Scenario -ceq 'LateHold') { $target } else { $holds } }
    function Assert-LtManagerBundle {
        $watch.Elapsed.TotalSeconds=145.0
        if ($Scenario -ceq 'DeferClaim') { $watch.Elapsed.TotalSeconds+=0.001 }
    }
    function Invoke-LtProcess($Executable,$Arguments,$Limit,$ClaimNonce) {
        if ($Executable -cne 'mock') { throw 'Unexpected process' }
        if ($Arguments -ccontains 'ConditionalClaim') {
            $calls.claims++
            if ($Limit -ne 120 -or !$ClaimNonce -or $Arguments -cnotcontains '-ExpectedManagerBundleHash') { throw 'Claim contract' }
            if ($Scenario -ceq 'StalledClaim') { return @{timed_out=$true} }
            $watch.Elapsed.TotalSeconds=290.0
            if ($Scenario -ceq 'DeferAdapter') { $watch.Elapsed.TotalSeconds+=0.001 }
            return @{timed_out=$false;exit_code=0;stdout='{"claimed":true,"may_submit":true,"cli_check_ms":1}'}
        }
        $calls.adapters++
        if ($Limit -ne 60 -or $Arguments[-2] -cne '-TimeoutSeconds' -or $Arguments[-1] -cne '10') { throw 'Adapter contract' }
        $reply=@{submitted=$true;accepted=$false;message_id=$MessageId;thread_id=$target.task_id
            attempt_id=$entry.attempt_id;queue_message_id=[guid]::NewGuid().ToString()}
        if ($Scenario -ceq 'WrongAttempt') { $reply.attempt_id='wrong' }
        @{timed_out=($Scenario -ceq 'StalledAdapter');exit_code=0;stdout=($reply|ConvertTo-Json -Compress);stderr=''}
    }
    if ($Scenario -ceq 'DeferPlan') { $watch.Elapsed.TotalSeconds+=0.001 }
    try { & $decision; $actual=$health.status }
    catch { if ($_.Exception.Message -cne $Expected) { throw }; $actual=$_.Exception.Message }
    $countText="$($health.claim_attempts)/$($health.claims)/$($health.adapter_attempts)/$($health.submissions)"
    if ($actual -cne $Expected -or $countText -cne $Counts -or $calls.claims -ne $health.claim_attempts -or
        $calls.adapters -ne $health.adapter_attempts) { throw "$Scenario returned $actual $countText" }
    if ($journal.entries.Count -ne [int]($Scenario -cne 'DeferPlan')) { throw "Unexpected plans for $Scenario" }
    if ($journal.entries.Count -and $journal.entries[0].outcome -cne $Outcome) { throw "Unexpected outcome for $Scenario" }
    if ($Scenario -ceq 'DeferClaim' -and $journal.entries[0].phase -cne 'closed') { throw 'Unclaimed plan left open' }
    if ($Scenario -ceq 'StalledClaim' -and $journal.entries[0].phase -cne 'planned') { throw 'Lost uncertain claim' }
    if ($Scenario -ceq 'DeferAdapter' -and $journal.entries[0].phase -cne 'claimed') { throw 'False submission start' }
    if ($Scenario -ceq 'SlowWrite' -and $journal.entries[0].phase -cne 'submission_started') { throw 'Lost written intent' }
    if ($calls.adapters -and $journal.entries[0].submission_evidence.queue_acknowledged -ne ($Scenario -ceq 'Success')) {
        throw "Incorrect acknowledgment for $Scenario"
    }
}
# Counters are claim attempts, confirmed claims, adapter attempts, confirmed submissions.
Test-FixtureTick DeferPlan DeferredBeforePlan '0/0/0/0'
Test-FixtureTick DeferClaim DeferredBeforeClaim '0/0/0/0' NotClaimed
Test-FixtureTick StalledClaim ManagerTimeoutUncertain '1/0/0/0'
Test-FixtureTick LateHold PersistentDestinationHold '1/1/0/0'
Test-FixtureTick DeferAdapter ReconciliationRequired '1/1/0/0'
Test-FixtureTick SlowWrite ReconciliationRequired '1/1/0/0'
foreach ($case in 'StalledAdapter','NoMarker','WrongAttempt') {
    Test-FixtureTick $case ReconciliationRequired '1/1/1/0' SubmissionUncertain
}
Test-FixtureTick Success TickComplete '1/1/1/1' QueuedAwaitingReceipt
'PASS 10 offline worker scenarios. Budget boundaries, deferred work, late hold, timeouts and matching acknowledgment plus marker verified.'
