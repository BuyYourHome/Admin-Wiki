# Offline only. Exercise the real manager against a new local temporary folder.
param([switch]$MeasureLargeBacklog)
$ErrorActionPreference = 'Stop'
$tools = Split-Path -Parent $PSScriptRoot
$manager = Join-Path $tools 'Manage-ProjectRoomMessage.ps1'
$selector = Join-Path $tools 'Get-ProjectRoomWork.ps1'
Import-Module (Join-Path $tools 'ProjectRoomDeferrals.psm1') -Force
$tempRoot = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
$fixture = Join-Path $tempRoot "byh-defer-test-$([guid]::NewGuid().ToString('N'))"
$originalThread = $env:CODEX_THREAD_ID
$room = 'Fixture Work'
$thread = [guid]::NewGuid().ToString()
function Assert-Case($Pass, $Label) {
    if (!$Pass) { throw "Failed $Label" }
    Write-Output "PASS $Label"
}
function Assert-Refused([scriptblock]$Operation, $Pattern) {
    try { & $Operation | Out-Null } catch {
        if ($_.Exception.Message -match $Pattern) { return }
        throw
    }
    throw "Expected refusal $Pattern"
}
function New-Fixture($Id, $Source, $Target = $thread) {
    $params = @{
        QueuePath=$fixture; SpoolPath=(Join-Path $fixture 'spool'); MessageId=$Id; DispatchId="dispatch-$Id"
        MessageType='request'; SourceProjectRoom='Synthetic Origin'; SourceTaskId='source-fixture'
        DestinationProjectRoom=$room; DestinationTaskId=$Target; DestinationMachine=$env:COMPUTERNAME
        AuthorizationJson='{"authorized_by":"fixture","instruction":"offline only"}'
        ReferencesJson=('[{"outlook_message_id":"' + $Source + '"}]')
        PayloadJson=('{ "invoice_number":"' + $Id + '","memo":"do-not-display@example.invalid"}')
    }
    & $manager @params -Action Send | Out-Null
    & $manager -QueuePath $fixture -MessageId $Id -Action StartAttempt -AttemptId "try-$Id" | Out-Null
    & $manager -QueuePath $fixture -MessageId $Id -ActorProjectRoom $room -ActorTaskId $Target -Action Accept | ConvertFrom-Json
}
function Read-Plan {
    & $selector -QueuePath $fixture -ProjectRoom $room | ConvertFrom-Json
}
try {
    $env:CODEX_THREAD_ID = $thread
    & $manager -Action Initialize -QueuePath $fixture | Out-Null
    Assert-Case ((Read-Plan).independent_candidates -eq 0) 'empty snapshot'
    $a = New-Fixture 'fixture-a' 'private-source-alpha'
    $owner = @{QueuePath=$fixture; MessageId=$a.message_id; ActorProjectRoom=$room; ActorTaskId=$thread}
    & $manager @owner -Action StartProcessing | Out-Null
    $binding = @{QueuePath=$fixture; MessageId=$a.message_id; ProjectRoom=$room; ExpectedHash=$a.payload_hash}
    $b = New-Fixture 'fixture-b' 'private-source-bravo'
    $foreign = New-Fixture 'fixture-foreign' 'private-source-foreign' ([guid]::NewGuid().ToString())
    Assert-Case ((Read-Plan).next_for_review.message_id -eq $a.message_id) 'preserve active healthy work'
    Assert-Refused { Set-PrWorkDeferral -QueuePath $fixture -MessageId $foreign.message_id -ProjectRoom $room -ExpectedHash $foreign.payload_hash -Reason Dependency } 'owning room'
    Assert-Refused { Set-PrWorkDeferral -QueuePath $fixture -MessageId $a.message_id -ProjectRoom $room -ExpectedHash ('0'*64) -Reason Technical } 'owning room'
    $mark = Set-PrWorkDeferral @binding -Reason MissingSource -DueUtc '2026-12-25T17:00:00Z'
    Assert-Refused { Set-PrWorkDeferral @binding -Reason Dependency } 'Already deferred'
    & $manager @owner -Action Update -Detail 'ordinary progress note' | Out-Null
    $c = New-Fixture 'fixture-c' 'private-source-alpha'
    $plan = Read-Plan
    Assert-Case ($mark.deferred -and $plan.next_for_review.message_id -ceq $b.message_id -and
        $plan.independent_candidates -eq 1 -and $plan.deferred_or_protected.Count -eq 2 -and
        'DuplicateRisk' -in $plan.deferred_or_protected.reason) 'unrelated accepted item proceeds. Related source held. Foreign task excluded'
    $restricted = & $selector -QueuePath $fixture -ProjectRoom $room -BlockingMessageId $b.message_id | ConvertFrom-Json
    Assert-Case (!$restricted.next_for_review) 'no fallback to deferred work when nothing is eligible'
    $stored = & $manager @owner -Action Get | ConvertFrom-Json
    Assert-Case ($stored.state -ceq 'Processing' -and $stored.references[0].outlook_message_id -ceq 'private-source-alpha' -and
        $stored.receipt.payload_hash -ceq $a.payload_hash -and $stored.attempt_count -eq 1 -and !$stored.result) 'preserve receipt, source and attempts'
    $view = Get-PrDeferredAttention -Records @($stored,$b,$foreign)
    Assert-Case ($view.status -eq 'available' -and $view.total -eq 1 -and $view.items[0].priority -eq 'time-sensitive' -and
        $view.items[0].ref -in $plan.deferred_or_protected.ref -and $view.items[0].dueAt -ceq '2026-12-25T17:00:00Z' -and
        ($view | ConvertTo-Json -Depth 8) -notmatch 'private-source|example.invalid|fixture-a|[a-f0-9]{32}') 'redacted item, same reference and deadline'
    $lookup = & $selector -QueuePath $fixture -ProjectRoom $room -Reference $view.items[0].ref | ConvertFrom-Json
    Assert-Case ($lookup.review_only -and $lookup.message_id -ceq $a.message_id) 'owner can locate original message by Dashboard reference'
    $wrong = $stored | ConvertTo-Json -Depth 30 | ConvertFrom-Json
    $wrong.events[-2].actor.task_id = 'foreign'
    $bad = Get-PrDeferredAttention -Records @($wrong)
    Assert-Case ($bad.status -eq 'partial' -and $bad.items[0].reason -eq 'Evidence needs review') 'bad control identity fails closed'
    $wrong = $b | ConvertTo-Json -Depth 30 | ConvertFrom-Json
    $wrong.receipt.payload_hash = '0'*64
    $badPlan = Get-PrWorkPlan -Records @($wrong) -ProjectRoom $room -TaskId $thread -Machine $env:COMPUTERNAME
    Assert-Case (!$badPlan.next_for_review -and $badPlan.deferred_or_protected[0].reason -eq 'Evidence') 'invalid receipt excluded'
    $turn = [guid]::NewGuid()
    $request = @{OwnerTurn=$turn; ReviewToken=$mark.resume_token; EvidenceReviewed=$true}
    Assert-Refused { Set-PrWorkDeferral @binding @request -ReviewAction 'Dismiss' } 'Verify the owner'
    $note = Set-PrWorkDeferral @binding @request -ReviewAction ReviewResume
    $same = Set-PrWorkDeferral @binding @request -ReviewAction ReviewResume
    Assert-Case ($note.changed -and !$same.changed -and $note.deferred -and $same.deferred -and
        $note.state -ceq 'Processing' -and (Read-Plan).next_for_review.message_id -ceq $b.message_id) 'review is idempotent and cannot resume work'
    Assert-Refused { Set-PrWorkDeferral @binding @request -ReviewAction ReviewDismissal } 'already recorded'
    Assert-Refused { & $manager @owner -Action Update -Detail "PR-RESUME/1 $($mark.resume_token)" -ExpectedHash $a.payload_hash -ExpectedVersion ('0'*64) } 'snapshot or owner changed'
    $proof = & $manager @owner -Action Get | ConvertFrom-Json
    Assert-Case ($proof.events[-1].detail -ceq "PR-REVIEW/1 $($mark.resume_token) ReviewResume $turn" -and
        $proof.status_updates[-1].detail -ceq $proof.events[-1].detail -and
        ($proof.status_updates.Count -eq 3) -and ($proof.attempt_count -eq 1) -and
        ((Get-PrDeferredAttention @($proof)) | ConvertTo-Json -Depth 8) -notmatch $turn.ToString()) 'one paired owner audit event with no private reference on Dashboard'
    $resolved = Set-PrWorkDeferral @binding -ResolvedToken $mark.resume_token -EvidenceReviewed
    Assert-Case (!$resolved.deferred -and $resolved.state -eq 'Processing') 'reviewed resolution preserves the original lifecycle'
    $second = Set-PrWorkDeferral @binding -Reason UncertainAction
    Assert-Refused { Set-PrWorkDeferral @binding @request -ReviewAction ReviewResume } 'current deferral'
    Assert-Refused { Set-PrWorkDeferral @binding -ResolvedToken $mark.resume_token -EvidenceReviewed } 'current deferral'
    $latest = & $manager @owner -Action Get | ConvertFrom-Json
    Assert-Case ($latest.status_updates.Count -eq 5 -and $latest.attempt_count -eq 1 -and
        $latest.status_updates[-1].detail.EndsWith($second.resume_token)) 'stale decision cannot release new deferral'
    & $manager @owner -Action Block -Detail 'final fixture' | Out-Null
    Assert-Refused { Set-PrWorkDeferral @binding -ResolvedToken $second.resume_token -EvidenceReviewed } 'owning room'
    Assert-Case ((Read-Plan).independent_candidates -eq 1) 'terminal record never reopened'
    $uncertain = $b | ConvertTo-Json -Depth 30 | ConvertFrom-Json
    $uncertain.state = 'Queued'
    $uncertain.receipt = $null
    $uncertain.attempts[0].outcome = 'Pending'
    $feed = Get-PrDeferredAttention -Records @($uncertain)
    Assert-Case ($feed.total -eq 1 -and $feed.items[0].scope -eq 'destination') 'queued history with pending outcome stays visible'
    $uncertain.state = 'Delivery Attempted'
    Assert-Case ((Get-PrDeferredAttention -Records @($uncertain)).items[0].reason -eq 'Awaiting a verified receipt') 'submission alone never implies delivery'
    $history = @(1..5000 | ForEach-Object { [pscustomobject]@{message_id="completed-$_";state='Completed'} })
    $snapshot = $history + @($latest,$b)
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $feed = Get-PrDeferredAttention -Records $snapshot
    $timer.Stop()
    Assert-Case ($feed.total -eq 1 -and $feed.items[0].reason -eq 'Action unconfirmed') 'dashboard projection of 5,002 in-memory records'
    "Projection ms=$($timer.ElapsedMilliseconds) (5,000 completed, one deferred, one accepted. Excludes I/O and JSON parsing.)"
    if ($MeasureLargeBacklog) {
        $serialized = $latest | ConvertTo-Json -Depth 30 -Compress
        $snapshot = @(1..5000 | ForEach-Object {
            $clone = $serialized | ConvertFrom-Json
            $clone.message_id = $clone.receipt.message_id = "review-$_"
            $clone.dispatch_id = $clone.receipt.dispatch_id = "dispatch-$_"
            $clone
        })
        $timer.Restart()
        $feed = Get-PrDeferredAttention -Records $snapshot
        $timer.Stop()
        Assert-Case ($feed.status -ceq 'available' -and $feed.total -eq 5000) 'heavy backlog, all deferrals visible'
        "Projection ms=$($timer.ElapsedMilliseconds) (5,000 deferred. Excludes I/O and JSON parsing.)"
    }
} finally {
    $env:CODEX_THREAD_ID = $originalThread
    if (Test-Path -LiteralPath $fixture) {
        $resolvedPath = (Resolve-Path -LiteralPath $fixture).Path
        if ((Split-Path -Parent $resolvedPath) -eq $tempRoot -and (Split-Path -Leaf $resolvedPath) -match '^byh-defer-test-[0-9a-f]{32}$') {
            Remove-Item -LiteralPath $resolvedPath -Recurse -Force
        }
    }
}
