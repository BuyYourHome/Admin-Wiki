# Receiving one request on OFFICEASSIST

This procedure applies only to Email Monitor and Invoice Entry after their [rollout](recipient-rollout.md) has been verified on OFFICEASSIST. Use the existing owner chat. Keep dispatcher 0.4.16 disabled. Do not run a worker, claim, open a chat, send a wake-up, start a scheduler, change a hold or replay an attempt.

## When to check

On a normal operational turn, after resolving or deferring each item, and once more before going idle, look for one independent request. Preserve Wes's direct priority, read-only limits and pauses. Finish a healthy operation or stop at a safe boundary before switching. Respect the other duties of the current turn. Never keep polling an empty queue.

Use the same PowerShell session where possible so unchanged files can be reused. Follow the owner's approved share-access rules. Verify the account and machine **in each invocation**, including individual reads and writes. Use the actual thread environment, never set it. Any uncertainty about the owner or shared evidence stops pickup. A single questionable request stays untouched while independent work continues.

During a read-only review the manager can refresh once if work arrives or changes. It reads the changed files and checks the full selection again. If history disappears or the inventory changes again, the review stops without reporting a candidate or an empty queue. Check again at the next safe opportunity. Never repeat a write on that basis.

## Review

Use 64-bit Windows PowerShell 5.1 as non-elevated `OfficeAssist\OfficeAssistLogin`. Run the following from `C:\Codex\Wiki Files`. In separate invocations repeat the identity guard and supply the exact previously reviewed values. Never substitute a new selection into an approval.

```powershell
$ErrorActionPreference = 'Stop'
$identity = whoami.exe
if ($LASTEXITCODE -ne 0 -or $identity -ine 'OfficeAssist\OfficeAssistLogin' -or
    $env:COMPUTERNAME -cne 'OFFICEASSIST') { throw 'Wrong pickup identity' }
$room = switch -CaseSensitive ($env:CODEX_THREAD_ID) {
    '01a03956-fe55-7f62-9c0a-17c18f763320' { 'Email Monitor' }
    '01a03956-fa4f-77c1-9ab7-f709e5f1174e' { 'Invoice Entry' }
    default { throw 'Unknown owner' }
}
$manager = 'C:\Codex\Wiki Files\tools\pr-messaging\Manage-ProjectRoomMessage.ps1'
$owner = @{ActorProjectRoom=$room; ActorTaskId=$env:CODEX_THREAD_ID}
$excluded = @() # Supply the exact additional IDs set aside during this turn.
$plan = & $manager -Action ReviewPickup @owner -BlockingMessageId $excluded | ConvertFrom-Json
$next = $plan.next_for_review
if ($next) { $record = & $manager -Action Get -MessageId $next.message_id | ConvertFrom-Json }
$plan
```

1. If `next_for_review` is empty, leave every protected item alone. Include pending waits and already accepted work in the owner's review. Use `Get-ProjectRoomWork.ps1 -ProjectRoom $room` for previously accepted work. Exclude known waiting IDs there. An empty pickup list does not establish an empty backlog.
2. Verify this exact route, message and dispatch IDs, immutable hash, authorization evidence, original source and current state. Review the actual email, packet or delivery request as allowed by the owner's skill. Check the same invoice, period, source, delivery ID, parent, related corrections and external effects in the existing logs. A decision requires the original authorized decision maker. Check the package's own hash separately. Stop for a business-wide hold. A transport hold never authorizes work on the held record or its dependencies.
3. For a callback, read the parent by ID, check the request hash, final disposition and delivery evidence. A verified callback may cite the original email. Set aside competing callbacks for the same parent or delivery and reconcile the evidence without repeating the send. For an outgoing email request, verify the complete saved package, attachments, sender, recipients and specific authority. An authorized intake can still require a separate business approval.
4. If this item cannot be verified, leave it unaccepted. Preserve the reason, source and next action in the owner's existing operational records. Add the ID to `$excluded` and review again with that collection. Reuse the exclusions for acceptance. Surface an existing protected reference via `Get-ProjectRoomWork.ps1 -ProjectRoom $room -Reference <ref>` and the exact manager `Get` when needed. Never edit a queued item to clear a conflict.

## Accept one reviewed item

Run this block separately **only after** the above review. Use the same owner and the saved plan. Do not loop over candidates.

```powershell
if ((whoami.exe) -ine 'OfficeAssist\OfficeAssistLogin' -or $env:COMPUTERNAME -cne 'OFFICEASSIST' -or
    $env:CODEX_THREAD_ID -cne $owner.ActorTaskId -or !$next) { throw 'Missing reviewed request or owner' }
$binding = @{
    MessageId=$next.message_id; DispatchId=$next.dispatch_id
    ExpectedHash=$next.payload_hash; ExpectedVersion=$next.version
    ExpectedConfigHash=$plan.evidence; ExpectedRecordVersion=[string]$next.parent_version
    BlockingMessageId=$excluded
}
$accepted = & $manager -Action AcceptPickup @owner @binding -EvidenceReviewed | ConvertFrom-Json
$saved = & $manager -Action Get -MessageId $next.message_id | ConvertFrom-Json
if (!$accepted.receipt -or $saved.state -cne 'Accepted' -or
    $saved.receipt.message_id -cne $next.message_id -or $saved.receipt.dispatch_id -cne $next.dispatch_id -or
    $saved.receipt.payload_hash -cne $next.payload_hash -or $saved.receipt.task_id -cne $owner.ActorTaskId -or
    $saved.receipt.machine -cne 'OFFICEASSIST' -or $saved.receipt.project_room -cne $room -or
    $saved.receipt.accepted_at_utc -ne $accepted.receipt.accepted_at_utc) { throw 'Reconcile the original receipt' }
```

If a later, independent request arrives during confirmation, finish the reviewed request first. Leave the new arrival queued for the next check. If the manager reports changed or missing history, a changed selection or a changed dependency before writing, refresh the review. Never transfer approval to a replacement item.

On a timeout, failed write, missing output or readback discrepancy, reconcile the exact original ID and prior effects before any continuation. Never repeat the write on uncertainty or fall back to ordinary `Accept`. A late notification for an accepted ID returns its existing status. Resume verified outstanding obligations without repeating work.

## Finish or set aside

Use `StartProcessing` and the existing owner's workflow. Keep a normal linked wait in `Processing`. Record the exact child ID, owner and next action via `Update` and the existing packet or log. Do not defer a healthy parent while its child still needs it. Verify the returned result before resuming.

For an actual obstacle on accepted work, use `Set-PrWorkDeferral` from `ProjectRoomDeferrals.psm1` with the exact room, message ID, expected hash and reason. Retain the resume token. Include the originating email or document, sender, date, prior verified actions and the decision needed in the owner review. Keep sensitive content out of Dashboard summaries. Resolve with `-ResolvedToken` and `-EvidenceReviewed` only after verification. Preserve verified terminal outcomes. A receipt, wait, deferral or queued email never counts as business completion.
