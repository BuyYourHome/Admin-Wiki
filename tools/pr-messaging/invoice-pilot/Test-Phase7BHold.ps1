#requires -Version 5.1
# Offline regression only. Use pinned Git blobs or matching library files in local review media.
[CmdletBinding()]
param([string]$Media)
$ErrorActionPreference='Stop'
$definitionsOnly=$MyInvocation.InvocationName -eq '.'
if ($PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1 -or
    $env:COMPUTERNAME -ine 'WES-VIDEOEDITOR' -or
    ($definitionsOnly -and $MyInvocation.ScriptName -ine (Join-Path $PSScriptRoot 'Test-Phase7BPairs.ps1'))) {
    throw 'Run in a dedicated Windows PowerShell 5.1 process on WVE.'
}

function Get-ReviewedSource([string]$Name,[string]$Sha256) {
    $revision='9a70cca0fbe46718a99b995d8f913fafafd05882'
    $git=(Get-Command git.exe -CommandType Application | Select-Object -First 1).Source
    $proc=[Diagnostics.Process]::new()
    $bytes=[IO.MemoryStream]::new()
    try {
        if ($Media -and $Name -ne 'low-token/Invoke-LowTokenWorker.ps1') {
            if ($Media -notmatch '^[A-Z]:[\\/]' -or [IO.DriveInfo]::new($Media.Substring(0,1)).DriveType -ne 'Fixed') {
                throw 'Provide an absolute local review directory'
            }
            $file=[IO.Path]::GetFullPath([IO.Path]::Combine($Media,$Name))
            for ($walk=$file; $walk; $walk=[IO.Path]::GetDirectoryName($walk)) {
                if ([IO.File]::GetAttributes($walk) -band [IO.FileAttributes]::ReparsePoint) { throw 'Media link rejected' }
            }
            $inputStream=[IO.File]::OpenRead($file)
            try { $inputStream.CopyTo($bytes) } finally { $inputStream.Dispose() }
        } else {
            $proc.StartInfo=[Diagnostics.ProcessStartInfo]::new($git,("--no-replace-objects cat-file blob "+$revision+':tools/pr-messaging/'+$Name))
            $proc.StartInfo.WorkingDirectory=$PSScriptRoot
            $proc.StartInfo.UseShellExecute=$false
            $proc.StartInfo.CreateNoWindow=$true
            $proc.StartInfo.RedirectStandardOutput=$true
            $proc.StartInfo.EnvironmentVariables['GIT_NO_LAZY_FETCH']='1'
            [void]$proc.Start()
            $proc.StandardOutput.BaseStream.CopyTo($bytes)
            $proc.WaitForExit()
            if ($proc.ExitCode -ne 0) { throw "Missing Git blob for $Name" }
        }
        $bytes.Position=0
        if ((Get-FileHash -InputStream $bytes -Algorithm SHA256).Hash -cne $Sha256) {
            throw "Fingerprint mismatch for $Name"
        }
        $text=[Text.UTF8Encoding]::new($false,$true).GetString($bytes.ToArray()).TrimStart([char]0xfeff)
        $tokens=$errors=$null
        $ast=[Management.Automation.Language.Parser]::ParseInput($text,[ref]$tokens,[ref]$errors)
        if ($errors.Count) { throw "Parse failure in $Name" }
        return $ast
    } finally { $bytes.Dispose(); $proc.Dispose() }
}

$libraries=@(
    Get-ReviewedSource 'Message-Integrity.ps1' '87ABED83E97F7A601FD9B83EFA33663BA7F37DD5F7331FAFFAE86380DEE21FF9'
    Get-ReviewedSource 'low-token/Common.ps1' 'FE433AB4289A45ACB02845D2E142F2CB8AF0718A343BAD3A6487DBD0F358D7AF'
)
# Import only these definitions. No top-level script, transport, owner or reservation lookup.
$functions=@(
    'Get-LtSha256','Get-LtPayloadHash','Assert-LtId','Assert-LtUuid','Assert-LtUnder','Read-LtJson',
    'Get-LtSubmissionMarkerPath','Test-LtRecord','Test-LtRecordIntegrity','Test-LtDestinationOutstanding',
    'Assert-LtHoldEvidence','Test-LtHeld','Assert-LtJournalDestination','Test-LtReceipt','Test-LtAcceptedNotification',
    'Test-LtPinnedDestination','Test-LtQueueAcknowledgment','Test-LtCompleted','Get-LtSubmissionConflict',
    'Convert-PrMessageJsonEscaping','Get-PrMessageDigest','Convert-PrMessageLegacyDateValues',
    'Get-PrMessageHashEvidence','Get-PrMessageHashEvidenceCore','Test-PrMessageHashValid',
    'Test-PrAdministrativeClosure','Test-PrMessageTerminal'
)
foreach ($name in $functions) {
    $definition=@(foreach ($lib in $libraries) {
        $lib.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $name }
    })
    if ($definition.Count -ne 1) { throw "Missing or duplicate function $name" }
    . ([scriptblock]::Create($definition[0].Extent.Text))
}
function Assert-Blocked([string]$Expected,[scriptblock]$Check) {
    try { & $Check }
    catch { if ($_.Exception.Message -ceq $Expected) { return }; throw }
    throw "Expected rejection $Expected"
}
function New-FixtureRoute([string]$Room) {
    [pscustomobject][ordered]@{project_room=$Room;task_id=[guid]::NewGuid().ToString();machine='FIXTURE-OA'}
}
function New-FixtureRecord([string]$Id,$Target,$Sender=$source) {
    $record=[pscustomobject]@{
        message_type='status';message_id=$Id;dispatch_id=$Id;source=$Sender;destination=$Target
        payload=[ordered]@{synthetic_test=$true;business_action_authorized=$false;business_action_performed=$false;tag=$Id}
        authorization=[ordered]@{authorized_by='Fixture';instruction='Offline test only';business_action_authorized=$false}
        references=@();authoritative=$true;payload_hash='';state='Queued';attempt_count=0;attempts=@();max_attempts=1
        receipt=$null;result=$null
    }
    $record.payload_hash=Get-LtPayloadHash $record
    return $record
}
function New-FixtureHold($Record,[string]$Disposition) {
    [pscustomobject]@{
        message_id=$Record.message_id;task_id=$Record.destination.task_id;project_room=$Record.destination.project_room
        machine=$Record.destination.machine;attempt_id=('lt-'+[guid]::NewGuid().ToString('N'));payload_hash=$Record.payload_hash
        owner=$cfg.owner;generation=$cfg.generation;disposition=$Disposition
    }
}
function New-FixtureEntry($Hold,[string]$Phase,$Outcome) {
    [pscustomobject]@{
        message_id=$Hold.message_id;dispatch_id=$Hold.message_id;attempt_id=$Hold.attempt_id;payload_hash=$Hold.payload_hash
        destination_task_id=$Hold.task_id;phase=$Phase;outcome=$Outcome;submission_evidence=$null
        submission_started_at_utc=$null;submission_completed_at_utc=$null
    }
}
function Write-FixtureMarker($Hold,$Digest) {
    $file=Get-LtSubmissionMarkerPath $root $Hold.message_id $Hold.attempt_id
    Assert-LtUnder $file $root
    $proof=@{message_id=$Hold.message_id;attempt_id=$Hold.attempt_id;arguments=@('queue','--thread',$Hold.task_id,'--message',$Digest)}
    $stream=[IO.File]::Open($file,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try {
        $created.Add($file)
        $data=[Text.UTF8Encoding]::new($false).GetBytes(($proof | ConvertTo-Json -Compress))
        $stream.Write($data,0,$data.Length)
    } finally { $stream.Dispose() }
}

if ($definitionsOnly) { return }
# Verify the original worker's veto from Git without invoking any operational script.
$worker=Get-ReviewedSource 'low-token/Invoke-LowTokenWorker.ps1' '5C0CC7932DA0770C1487E88138122DE77BE83A6DB4C1E3232DFCB3B640ADA1B0'
$veto=@($worker.FindAll({param($n)
    $n -is [Management.Automation.Language.IfStatementAst] -and
    $n.Extent.Text -ceq 'if(Test-LtHeld $holds $r.message_id $null $r.destination.task_id $r.destination.project_room){$reason=''PersistentDestinationHold''}'
},$true))
if ($veto.Count -ne 1) { throw 'Expected worker hold check missing or duplicated' }

$source=New-FixtureRoute 'Email Monitor'
$invoice=New-FixtureRoute 'Invoice Entry'
$scan=New-FixtureRoute 'Doc Scan'
$control=New-FixtureRoute 'Independent fixture'
$root=Join-Path $PSScriptRoot ('phase7b-'+[guid]::NewGuid().ToString('N')+'.tmp')
$cfg=[pscustomobject]@{
    expected_machine=$source.machine;expected_sid='S-1-5-21-111-222-333-1001'
    owner='low-token-fixture';generation='0.4.0';state_directory=$root
}
$old=New-FixtureRecord 'test-fixture-invoice-001' $invoice
$sent=New-FixtureRecord 'test-fixture-scan-001' $scan
$next=New-FixtureRecord 'test-fixture-invoice-002' $invoice
$peer=New-FixtureRecord 'test-fixture-independent-001' $control
$records=@($old,$sent,$next,$peer)
$planned=New-FixtureHold $old 'claim outcome unknown'
$submitted=New-FixtureHold $sent 'submitted, not accepted'
$holds=@($planned,$submitted)
$sent.state='Delivery Attempted'
$sent.attempt_count=1
$sent.attempts=@([pscustomobject]@{
    attempt_id=$submitted.attempt_id;outcome='Pending';transport_owner=$cfg.owner;transport_generation=$cfg.generation
})
$entry=New-FixtureEntry $planned 'planned' $null
$queued=New-FixtureEntry $submitted 'submitted' 'QueuedAwaitingReceipt'
$queued.submission_evidence=@{queue_acknowledged=$true;accepted=$false;submission_marker_present=$true}
$history=@(foreach ($i in 1..838) {
    $row=New-FixtureEntry $planned 'closed' 'NotClaimed'
    $row.attempt_id='lt-{0:x32}' -f $i
    $row
})
$journal=[pscustomobject]@{
    schema_version=2;machine=$cfg.expected_machine;sid=$cfg.expected_sid;owner=$cfg.owner
    generation=$cfg.generation;entries=($history+@($entry,$queued))
}
if (@($journal.entries | Where-Object message_id -CEQ $old.message_id).Count -ne 839 -or
    @($journal.entries | Where-Object attempt_id -CEQ $planned.attempt_id).Count -ne 1) { throw 'Fixture cardinality' }

$manifests=@(foreach ($route in $invoice,$scan,$control) {
    [pscustomobject]@{
        project_room=$route.project_room;task_id=$route.task_id;execution_machine=$route.machine
        accepted_message_types=@('status');dispatchable=$true;messaging_readiness=@{status='ready'}
    }
})
$client=@{machine=$cfg.expected_machine;registrations=$manifests}
foreach ($r in $next,$peer) {
    $reason=Test-LtRecord $r $client $manifests $cfg.expected_machine 'Live' $r.message_id $records
    if ($reason -cne 'Eligible') { throw "Unexpected central disposition $reason" }
    if (Test-LtHeld $holds $r.message_id $null $r.destination.task_id $r.destination.project_room) {
        $reason='PersistentDestinationHold'
    }
    $expected=if ($r.message_id -ceq $next.message_id) { 'PersistentDestinationHold' } else { 'Eligible' }
    if ($reason -cne $expected) { throw "Unexpected local disposition $reason for $($r.message_id)" }
}
foreach ($h in $holds) {
    if (!(Test-LtHeld $holds $h.message_id $null $null $null) -or !(Test-LtHeld $holds $null $h.attempt_id $null $null) -or
        !(Test-LtHeld $holds $null $null $h.task_id $null) -or !(Test-LtHeld $holds $null $null $null $h.project_room)) {
        throw 'Missing protected destination or identity'
    }
    Assert-Blocked 'DestinationOutstanding' { Assert-LtJournalDestination $journal 'lt-fixture-new' $h.task_id }
}
Assert-LtJournalDestination $journal 'lt-fixture-new' $control.task_id

# Only the generated markers need disk. Never remove an unrelated file or recurse into a directory.
$created=[Collections.Generic.List[string]]::new()
$markerDir=Join-Path $root 'submissions'
Assert-LtUnder $root ([IO.Path]::GetPathRoot($root))
$null=New-Item -Path $root -ItemType Directory
try {
    $null=New-Item -Path $markerDir -ItemType Directory
    $check={ Assert-LtHoldEvidence $cfg $holds $journal $records }
    Assert-Blocked 'HoldSubmissionConflict' $check
    Write-FixtureMarker $submitted $submitted.payload_hash
    & $check
    $duplicate=$journal.PSObject.Copy()
    $duplicate.entries=$journal.entries+@($entry)
    Assert-Blocked 'HoldJournalMismatch' { Assert-LtHoldEvidence $cfg $holds $duplicate $records }
    Assert-Blocked 'HoldRecordMissingOrDuplicate' { Assert-LtHoldEvidence $cfg $holds $journal ($records+@($old)) }
    $entry.outcome='NotClaimed'
    Assert-Blocked 'HoldJournalMismatch' $check
    $entry.outcome=$null
    $sent.attempts[0].outcome='Delivered'
    Assert-Blocked 'HoldCentralConflict' $check
    $sent.attempts[0].outcome='Pending'
    $old.payload.tag='drift'
    Assert-Blocked 'HoldRecordMismatch' $check
    $old.payload.tag=$old.message_id
    & $check
    $marker=$created[0]
    Assert-LtUnder $marker $root
    [IO.File]::Delete($marker)
    $created.Clear()
    Write-FixtureMarker $submitted $planned.payload_hash
    Assert-Blocked 'HoldMarkerMismatch' $check
    Write-FixtureMarker $planned $planned.payload_hash
    Assert-Blocked 'HoldPlanningConflict' $check
} finally {
    foreach ($file in $created) { Assert-LtUnder $file $root; [IO.File]::Delete($file) }
    Assert-LtUnder $markerDir $root
    if ([IO.Directory]::Exists($markerDir)) { [IO.Directory]::Delete($markerDir) }
    [IO.Directory]::Delete($root)
}
'PASS 0.4.15 offline. One planned attempt in 839 same-message rows, both holds enforced, unrelated route eligible.'
'PASS Missing, duplicate, outcome, payload and marker conflicts rejected. No queue, worker or CLI execution.'
