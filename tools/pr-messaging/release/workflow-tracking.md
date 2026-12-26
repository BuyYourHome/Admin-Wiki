# Tracking one invoice across Project Rooms

Wes authorized development on December 26, 2026. The shared manager supports an optional Workflow ID. The existing WVE message records remain authoritative. Each item still gets its own receipt, result, duplicate check and approval review. This feature adds no queue, automatic wake-up, sender, schedule or replay.

## What the identifiers mean

| Identifier | Scope |
|---|---|
| `workflow_id` | One business process from the original intake through the owner's final outcome. Reuse this ID for related handoffs. |
| `message_id` and `dispatch_id` | One immutable handoff. Keep both stable when reconciling it. Choose fresh IDs for each new handoff. |
| `parent_message_id` | The immediate request or decision this handoff depends on. The link also binds the parent's dispatch ID and payload hash. |
| `task_id` | The registered room chat. Many different workflows use the same chat. |
| `transaction_id` | An existing duplicate check for the specific underlying action. Reusing it for the whole workflow can flag legitimate steps as duplicates. |

## Timecard example

Email Monitor originates the workflow and owns intake until Invoice Entry accepts the exact first message. Invoice Entry then owns completion. The next action can move between rooms and Wes without changing that owner.

| Step | Direction | Immediate parent | Action |
|---|---|---|---|
| 1 | EM to IE | None | Route the original timecard with source evidence. IE accepts and keeps the root in Processing. |
| 2 | IE to EM | 1 | Request delivery of a draft requiring Wes's decision. Use the worker's approved recipients and require a separate result. |
| 3 | EM to IE | 2 | Return the verified draft delivery evidence. IE reconciles the result and records its wait for Wes. |
| 4 | EM to IE | 2 | Route Wes's actual reply about the exact draft as a decision, with its own source evidence. IE checks the decision and its scope. |
| 5 | IE to EM | 4 | After approval, request the authorized final delivery to the recipients specified for this invoice. Require a separate result. |
| 6 | EM to IE | 5 | Return verified final delivery evidence. IE reconciles it, finishes the decision and closes the original request after all required work. |

Six messages describe one workflow. WVE stores each handoff before notification and verifies the immediate parent and root when adding a linked message. It does no invoice work. The original email, Wes's reply, and the actual sends have separate evidence. Delivery confirmation cannot grant approval. A correction or denial changes what IE may do next. It never implicitly authorizes step 5.

Multiple timecard emails can support the same worker and period. Have IE verify the common invoice and source identities first. Preserve separate source references and explicitly link any additional handoffs. Never merge records by sender, dates, subject or amount alone. Historical records stay unchanged.

## Sender integration

Use the [workflow module](../ProjectRoomWorkflow.psm1) before the sender serializes references. The following example only builds reference objects. All input records and identifiers must come from the sender's reviewed context.

```powershell
Import-Module .\tools\pr-messaging\ProjectRoomWorkflow.psm1
$first = New-PrWorkflowReference -MessageId $intakeId -DispatchId $intakeDispatch -RootCompletionOwner Destination
$intakeReferences = @($intakeEvidence) + @($first)

# Once the authoritative intake has been accepted and started
$draft = New-PrWorkflowReference -MessageId $draftId -DispatchId $draftDispatch -ParentRecord $intake -WorkflowId $first.workflow_id -RequireResult
$draftReferences = @($deliveryEvidence) + @($draft)
```

- Append the reference to the existing sender's `ReferencesJson` before immutable hashing. Use the original authorization evidence separately. Keep the [Email Monitor sender](../../../Project%20Rooms/Email%20Monitor/tools/Send-EmailMonitorProjectRoomHandoff.ps1) and the [seven delivery result fields](../../../skills/email-monitor/SKILL.md) intact.
- The helper derives the same opaque ID from the exact root message ID every time. Each subsequent message needs the expected workflow ID, the verified parent and the correct `ParentMessageId`. A response also needs its ordinary parent reference with the exact `message_id` and `payload_hash`. Preserve the delivery request ID. Keep the explicit parent hash on requests made while the parent is processing.
- A root with `-RootCompletionOwner Source -RequireResult` keeps the original room accountable through its own reconciliation of the returned result. Use `Destination` for an accepted transfer of completion responsibility. A child's sender cannot change the root's assignment.
- After the draft callback is reconciled, the destination owner can use the existing manager's `Update` on the root with `PR-WORKFLOW/1 WaitingForWes <draft-request-message-id>`. Supply the actual actor room and task, current `ExpectedHash` and exact current `ExpectedVersion` from `Get-LtVersion`. The manager checks the owner and snapshot while locked. The summary requires paired owner evidence and an earlier verified callback. A later linked decision hands review back to IE. The wait is informational. Use existing deferral controls when work must be held.
- Offline records remain pending until published. The manager rechecks the root and parent under the queue lock. A recognized invalid link stays in the spool and a partial sync reports a hashed reference. Reconcile it individually. A host or write failure still stops the operation. Never resend because a callback is missing or a submission is uncertain.

### Link a reply to a draft

Use this path only for a draft that explicitly requests Wes's decision. A routine accuracy check or an update with no reply required follows the worker's existing rules. Email Monitor must verify the actual sender and the reply chain, resolve the original sent copy, and check its exact attachment against the current IE packet. An email conversation ID alone is insufficient. A mail header's Internet Message-ID and a connector's Sent Items ID may differ. Use the same identifier as the verified callback after resolving the original.

```powershell
# Use one fresh authoritative snapshot including the root, both directions
# and all related decisions and returns. This function makes no queue calls.
$reply = @{
    Records = $snapshot
    WorkflowId = $workflowId
    DeliveryMessageId = $draftDelivery.message_id
    VerifiedSentMessageId = $matchedSentItemId
    ReplySender = $verifiedSenderAddress
    SentDraftHash = $sentAttachmentSha256
    CurrentDraftHash = $currentPacketDraftSha256
    MessageId = $newDecisionId
    DispatchId = $newDecisionDispatch
}
$decisionLink = New-PrTimecardDecisionReference @reply
$decisionReferences = @($actualReplyEvidence) + @($decisionLink)
```

The helper compares supplied evidence, the latest recorded wait, registered rooms and verified return. It cannot inspect Outlook or the Teams packet. It returns a reference only. Keep the exact reply and its scope as separate evidence. Use `ParentMessageId` of the draft delivery request, validate the actual handoff with Email Monitor's sender and read back the saved record. IE independently reviews approval, correction or denial against the current packet before acting. If a reply arrives before IE records the wait, preserve it for reconciliation with that exact draft. Do not lose it, assume assent or issue another draft. Continue unrelated work.

## Read-only Dashboard input

Use one complete, authorized snapshot including both directions, original and completed records. A filtered pickup list cannot prove workflow completion.

```powershell
$report = & .\tools\pr-messaging\Measure-ProjectRoomProgress.ps1 -Records $snapshot -IncludeWorkflows
$report.workflow_summary.workflows | Where-Object { $_.attention }
```

The original counts still measure messages. The optional summary returns one row per recognized workflow, its origin, completion owner, current responsibility, status, counts and a private lookup reference. Use `Find-PrWorkReference` in the owning room to resolve `root_ref`, then retrieve the authorized source context for Wes. Dashboard receives no payload, email content, addresses or raw message IDs.

| Status | Meaning |
|---|---|
| Queued, Delivery Attempted, Accepted, Processing, InProgress | The current steps or branches still need work. No pickup or retry is authorized by this view. |
| AwaitingResult | A completed step still needs its explicit return. Reconcile the original evidence. |
| WaitingForWes | The owner recorded a pending decision for the delivered draft. |
| Exception | A deferral, uncertain delivery, blocker, unsuccessful email result or decision needs review. |
| Unverified | Evidence is incomplete, contradictory or out of order. Keep independent workflows visible. |
| Completed | The owner's final result closes the recorded sequence after its dependencies. This statement covers recorded message outcomes only. Verify filing, posting, payment and any other business effects independently. |

Check `status`, `unverified` and `untracked_rows` before interpreting counts. A partial snapshot cannot establish an empty backlog. Future steps that have never been recorded cannot be inferred.

In Dashboard, open **Workflows** under **Needs Wes** or **Transaction Attention**. The same snapshot supplies separate workflow and message counts. A single issue can appear in both views. Never add the totals together. The workflow list groups verified records by who acts next and separates items needing review from finished work. Copy the review request into the registered room shown for the original intake to retrieve context. The button only copies text. The original receiving room may differ from the room that acts next. Missing evidence or a former chat disables that lookup. Older untracked messages remain outside the workflow totals.

## Verification and rollout boundary

The [timecard test](../tests/Test-WorkflowTimecard.ps1) uses a disposable local manager, the actual sender's validation-only path, pickup checks and Dashboard's reader. It checks a six-message invoice, mismatched replies, owner lookup, privacy and a former task. The [binding test](../tests/Test-WorkflowBinding.ps1) covers repeats, offline publication, retained ownership and rejected links. Both avoid the live queue, email and business actions.

Follow the [production plan](production-plan.md) for any later publication and coordinated owner rollout. Preserve prior workflows, both retired notices, disabled dispatch and existing approval gates. For reversal, stop adding new links and keep the reader available for already tracked records. Never edit immutable references or recreate messages to remove a link.
