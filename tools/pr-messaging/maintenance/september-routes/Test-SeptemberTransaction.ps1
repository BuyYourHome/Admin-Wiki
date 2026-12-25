#requires -Version 7.5
# No input paths or live data. Only synthetic images in a new private temp tree.
$ErrorActionPreference='Stop'
$root=& "$PSScriptRoot/New-SeptemberReview.ps1"
. "$root/low-token/Common.ps1"
. "$root/RecipientPickup.ps1"
. "$root/RecipientEvidence.ps1"
. "$root/SeptemberTransaction.ps1"
. "$root/SeptemberManager.ps1"
$manager="$root/Manage-ProjectRoomMessage.ps1"
# Load only the canonical lock function from the pinned manager, not its entry point.
$parseErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($manager,[ref]$null,[ref]$parseErrors)
$lockFunction=@($ast.FindAll({param($node)
    $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -ceq 'Invoke-WithQueueLock'
},$true))
if ($parseErrors -or $lockFunction.Count -ne 1) { throw 'Queue lock definition mismatch' }
. ([scriptblock]::Create($lockFunction[0].Extent.Text))
$decision=Get-PrMessageDigest 'synthetic only'
$checks=0
function Confirm-Case($Condition,$Label) {
    if (!$Condition) { throw "Failed: $Label" }
    $script:checks++
}
function New-TestImage($Value) {
    return ,([Text.Encoding]::UTF8.GetBytes(($Value | ConvertTo-Json -Depth 30 -Compress)))
}
function Invoke-TestCase($Key,$Fault) {
    $id="prmsg-email-monitor-route-vendor-invoice-20260909-$Key-001"
    $spec=Get-PrSeptemberPair $id
    $caseRoot=[IO.Directory]::CreateDirectory((Join-Path $root ([guid]::NewGuid().ToString('N')))).FullName
    $records=[IO.Directory]::CreateDirectory("$caseRoot\records").FullName
    $backups=[IO.Directory]::CreateDirectory("$caseRoot\backup").FullName
    $originalPath="$records\$id.json"
    $childPath="$records\$($spec.Child).json"
    $guard="$backups\$id.before"
    # Prove that the assembled manager refuses even a syntactically plausible
    # decision before touching any queue. No production paths supplied.
    $errorText=''
    try { & $manager -Action AdministrativeRetireSeptemberRoute -MessageId $id -QueuePath $caseRoot -AuthorizationReference $decision }
    catch { $errorText=$_.Exception.Message }
    Confirm-Case ($errorText -ceq 'SeptemberDeploymentUnapproved' -and !(Test-Path "$caseRoot\.queue.lock")) 'unbound manager'
    $r=[ordered]@{
        message_id=$id;dispatch_id=$spec.Dispatch;message_type='request';parent_message_id=$null
        source=@{task_id='01a03956-fe55-7f62-9c0a-17c18f763320'}
        destination=@{task_id='019fbf4f-c629-7dd1-a3f6-0de33de0ed8f';machine='OFFICEASSIST';project_room='Invoice Entry'}
        authorization=@{};references=@();payload=@{outlook_message_id='fixture';note='synthetic'}
        authoritative=$true;state='Queued';attempt_count=0;attempts=@();receipt=$null;result=$null
        events=@(@{event='Created'});updated_at_utc='2026-09-09T10:00:00Z'
    }
    $r.payload_hash=Get-LtPayloadHash $r
    $before=New-TestImage $r
    $r.parent_message_id=$id
    $r.message_id=$r.dispatch_id=$spec.Child
    $r.destination.task_id='01a03956-fa4f-77c1-9ab7-f709e5f1174e'
    $r.state='Completed'
    $r.attempt_count=1
    $r.attempts=@(@{outcome='Delivered'})
    $r.receipt=@{machine='OFFICEASSIST';task_id=$r.destination.task_id;project_room='Invoice Entry';accepted_at_utc='2026-09-10T10:00:00Z'}
    $r.result=@{machine='OFFICEASSIST';state='Completed';completed_at_utc='2026-09-10T11:00:00Z'}
    $r.payload_hash=Get-LtPayloadHash $r
    $successor=New-TestImage $r
    $spec.Before=Get-PrEvidenceHash $before
    $spec.ChildFile=Get-PrEvidenceHash $successor
    $spec.Payload=(Read-PrSeptemberImage $before $spec.Before).payload_hash
    $spec.ChildPayload=$r.payload_hash
    Write-PrSeptemberNew $originalPath $before
    Write-PrSeptemberNew $childPath $successor
    if ($Fault -eq 'duplicate') {
        Write-PrSeptemberNew "$records\other.json" (New-TestImage @{message_id='other';parent_message_id=$id})
    }
    if ($Fault -eq 'alias') {
        Write-PrSeptemberNew "$records\other.json" (New-TestImage @{message_id='other';dispatch_id=$spec.Dispatch})
    }
    if ($Fault -eq 'drift') { [IO.File]::AppendAllText($childPath,' ') }
    if ($Fault -eq 'prior') { Write-PrSeptemberNew $guard $before }
    $script:observations=0
    # Scoped test doubles. No fixture switch, path or synthetic pin is emitted
    # by the candidate manager. The writer, checks, ACLs and readback are real.
    function Get-PrSeptemberPair($Id) { if ($Id -ceq $spec.Id) { return $spec } }
    function Assert-PrSeptemberAuthority($Pair,$Decision,$Directory,$BackupDirectory) {
        if ($Directory -cne $records -or $BackupDirectory -cne $backups -or
            !$records.StartsWith($root+'\',[StringComparison]::Ordinal) -or $Pair.Id -cne $spec.Id) { throw 'FixtureEscape' }
    }
    function Get-PrSeptemberLocalProof($Pair) {
        $script:observations++
        if ($Fault -eq 'post' -and $script:observations -eq 3) { throw 'InjectedPostFailure' }
        if ($Fault -eq 'race' -and $script:observations -eq 2) { [IO.File]::AppendAllText($childPath,' ') }
        @{OriginalId=$Pair.Id;Digest='test';TaskDisabled=$true;RunningInstances=0;JournalMatches=0
            MarkerMatches=[int]($Fault -eq 'late' -and $script:observations -eq 2)}
    }
    $errorText=''
    $QueuePath=$caseRoot
    try {
        $out=Invoke-WithQueueLock {
            $exclusive=$false
            try { [IO.File]::Open("$caseRoot\.queue.lock",'Open','ReadWrite','None').Dispose() }
            catch [IO.IOException] { $exclusive=$true }
            Confirm-Case $exclusive 'queue lock contention'
            Publish-PrSeptemberPair $records $backups $spec $decision
        }
    }
    catch { $errorText=$_.Exception.Message }
    [IO.File]::Open("$caseRoot\.queue.lock",'Open','ReadWrite','None').Dispose()
    $expected=@{none='';prior='SeptemberPriorStart';duplicate='SeptemberEvidenceConflict';drift='SeptemberImageDrift'
        late='SeptemberEvidenceConflict';race='SeptemberPublicationConflict';alias='SeptemberDuplicateDispatch'
        post='SeptemberPublicationUncertain: InjectedPostFailure. Preserve evidence. No retry.'}
    if ($errorText -cne $expected[$Fault]) { throw "Unexpected $Fault outcome: $errorText" }
    $current=(Get-FileHash -LiteralPath $originalPath).Hash
    if ($Fault -in 'none','post') {
        Confirm-Case ($current -cne $spec.Before) 'publication'
        if ($Fault -eq 'none') { Confirm-Case ($out.postcheck -ceq 'PASS' -and $out.after -ceq $current) 'postcheck' }
        $closed=Read-PrSeptemberImage ([IO.File]::ReadAllBytes($originalPath)) $current
        Confirm-Case ((Test-PrAdministrativeClosure $closed) -and !$closed.attempt_count -and !$closed.receipt -and !$closed.result) 'safe closure'
    } else { Confirm-Case ($current -ceq $spec.Before) 'unchanged original' }
    if ($Fault -notin 'race','drift') { Confirm-Case ((Get-FileHash -LiteralPath $childPath).Hash -ceq $spec.ChildFile) 'unchanged successor' }
    if ($Fault -in 'duplicate','drift','alias') { Confirm-Case (!(Test-Path $guard)) 'no start' }
    else { Confirm-Case ((Get-FileHash -LiteralPath $guard).Hash -ceq $spec.Before) 'preserved backup' }
}
foreach ($key in 'josh-time-card-sep4','josh-time-card-sep8','wes-tim-approval') {
    foreach ($scenario in 'none','prior','duplicate','drift','late','race','post','alias') { Invoke-TestCase $key $scenario }
}
[ordered]@{synthetic_cases=24;checks=$checks;result='PASS';production_writes=0}|ConvertTo-Json -Compress
