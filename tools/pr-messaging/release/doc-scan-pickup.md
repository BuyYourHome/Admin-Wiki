# Doc Scan pickup development

Wes authorized local development on December 26, 2026. This extends the [Email Monitor and Invoice Entry rollout](production-plan.md) on the existing WVE queue. Production use requires a separate coordinated rollout. The [manager](../Manage-ProjectRoomMessage.ps1) permits one verified receipt at a time through the [owner checks](../DocScanOwner.ps1). The [planner](DocScanPickup.psm1) reads supplied records only. This change adds no dispatch, automatic wake-up or schedule.

## One request at a time

| Sender | Receiving owner | Owner responsibility |
|---|---|---|
| Email Monitor | Doc Scan | A combined legacy scan needs splitting. Retain the original SharePoint source and email reference. |
| Doc Scan | Invoice Entry | Review one structured packet and its filed document. Invoice Entry owns duplicate review, allocation, approvals and workbook validation. |
| Invoice Entry | Doc Scan | Return the verified outcome of the exact packet request when Doc Scan owns follow-up. |
| Doc Scan | Email Monitor | Return the verified scan outcome when Email Monitor owns follow-up. |

For example, Email Monitor sends a combined scan. Doc Scan accepts the request, starts processing and preserves the source, page ranges and resulting document identities. If Invoice Entry must review a packet before Doc Scan can finish, Doc Scan records the child ID, owner, expected result and next action. The parent stays in Processing. Invoice Entry can review the exact linked child. Its result lets Doc Scan reconcile that packet and finish the remaining scan work. If required, Doc Scan then returns its own result to Email Monitor. Each owner verifies its own evidence before closing its part.

No room needs to wait in a polling loop. A deferred decision on that scan protects its dependent work. Other eligible records can continue. A result conveys evidence only. Preserve the original email or scan, prior actions, responsible room, reason and exact decision for Wes in the owner's existing records. Keep sensitive details off the Dashboard.

## Sender contract

Keep the [invoice packet](../../../Project%20Rooms/Invoice%20Entry/working/invoice-packet-schema.md) and source files in SharePoint. Use the [workflow reference helper](workflow-tracking.md) to append one `pr-workflow-v1` reference before hashing. Use a fresh message ID and dispatch ID for each handoff. Keep the original IDs for reconciliation. Never repurpose `transaction_id` as a shared Workflow ID. Each authorization must identify an independent source reference and its matching sender or authorizer. Keep intake, filing, posting, payment and email authority separate.

Use the [Email Monitor sender](../../../Project%20Rooms/Email%20Monitor/tools/Send-EmailMonitorProjectRoomHandoff.ps1) with `-ValidateOnly` first for the split. Other owners use canonical `Send`. Verify the appropriate registered chat and machine, prior submissions and authority before each write. Verify the actual record after it. Pending Host, an uncertain send or a missing return never justifies another send.

| Handoff | Type and fields |
|---|---|
| Email Monitor to Doc Scan | `request` with `requested_operation=SplitCombinedScan`, original email reference and `scan_reference`. Preserve the original scan in place. |
| Doc Scan to Invoice Entry | `request` with `requested_operation=ReviewPacket`, `source_workflow=Doc Scan`, `packet_id`, numeric `packet_version=1`, positive integer `record_count`, `confidence_status=Ready` and distinct `packet_reference` and `saved_document_reference`. Review any correction, supersession or uncertain packet separately. Page gaps alone are a warning. |
| Invoice Entry to Doc Scan | `result` on the exact monitored packet. Record the actual packet outcome before sending the return. |
| Doc Scan to Email Monitor | `result` on the exact monitored split after all packet returns have been reconciled. |

- Supply a concise `summary` on each handoff. Each file pointer requires `site_url` for the tenant SharePoint site, `item_id` or `drive_relative_path` and a 64-hex SHA-256 `content_hash` of the actual retained bytes. Preserve the page ranges, original scan and resulting identities in the scan log. Never copy a packet's hash as proof of its separate filed document.
- On a root request, `completion_mode=route-and-monitor` uses `-RootCompletionOwner Source -RequireResult`. For `route-and-return` use `-RootCompletionOwner Destination` without a required return. A packet may start its own workflow. A packet under a split always requires a result, inherits the root owner and may proceed only while the original scan is in Processing.
- On each child supply `-ParentMessageId` and payload fields `parent_dispatch_id` and `parent_payload_hash` from the immediate parent. Use `New-PrWorkflowReference -ParentRecord` with the existing Workflow ID. For a return, include exactly one separate parent reference with `reference_id`, `message_id` and `payload_hash`. Match `final_state` and Boolean `business_action_performed` to that parent's verified terminal result. Set `business_action_authorized=false` on the return and never request another return from it.

## Receiving and resuming after rollout

Use the normal, non-elevated `OfficeAssist\OfficeAssistLogin` account on OFFICEASSIST in the existing owner chat, 64-bit Windows PowerShell 5.1, and the room's required execution and approval controls. Run under `C:\Codex\Wiki Files`. Keep dispatcher 0.4.16 disabled. Use authorized operational turns only. Honor pauses, direct work and read-only requests.

1. Verify the owner against the three manifests. Bind `ActorTaskId` to the actual `$env:CODEX_THREAD_ID` and `ActorProjectRoom` to its exact name. Require the matching installed copies of all three skills. Check the owner logs, legacy work, actual source, file bytes and prior effects. Keep any additional exclusions in `-BlockingMessageId`, including doubtful business actions.
2. Supply `-PriorEffects` explicitly as a fresh array of objects with `room` and the known `packet_id` or file pointers named above. For example, `@([pscustomobject]@{room='Invoice Entry'; packet_id=$verifiedPacketId})` identifies an already recorded packet. Use `@()` only after verifying there are no matching actions. If evidence is unavailable, exclude the affected item. The manager can compare the supplied evidence but cannot establish that a SharePoint or workbook review took place.
3. Use `ReviewPickup -DocScanPickup` to select the oldest eligible queue item and `ReviewPickup -DocScanPickup -Received` separately for accepted or processing work. Use the same actor, effects and exclusions. The ordinary two-room review stays separate. Neither count proves the backlog is finished. The offline preview without `-OwnerReview` cannot authorize a receipt.
4. Read the exact `next_for_review` record with manager `Get` and verify its source, endpoints, dispatch ID, immutable hash, authorization and all dependencies. Recheck the external evidence. If it changed, review again before writing. Never substitute a replacement candidate. For a verified queued item only, supply the following bindings to the manager once from the same owner context. Here `$owner` contains the two actor fields, `$plan` is the saved queued review and `$effects` and `$blocked` are the independently verified inputs.

```powershell
$next = $plan.next_for_review
if (!$next -or $next.state -cne 'Queued' -or !$next.review_token -or
    $env:CODEX_THREAD_ID -cne $owner.ActorTaskId) { throw 'Missing queued review or owner' }
$binding = @{
    MessageId=$next.message_id; DispatchId=$next.dispatch_id
    ExpectedHash=$next.payload_hash; ExpectedVersion=$next.version
    ExpectedConfigHash=$plan.evidence; ExpectedRecordVersion=[string]$next.parent_version
    ExpectedScanReview=$next.review_token; PriorEffects=$effects; BlockingMessageId=$blocked
}
$manager = '.\tools\pr-messaging\Manage-ProjectRoomMessage.ps1'
$receipt = & $manager -Action AcceptPickup -DocScanPickup @owner @binding -EvidenceReviewed | ConvertFrom-Json
```

The manager compares the reviewed record, local installation, exclusions, effects and dependency versions. It rebuilds the selection before taking the central write lock, reopens the ancestors and checks the inventory inside the lock. Read back the matching saved receipt before proceeding. After a timeout or uncertain write, reconcile the original ID and evidence. No fallback to ordinary `Accept` or retry.

For an existing receipt, never accept again. For `Accepted` use `StartProcessing -RequireReviewedStart` with the actor, message ID, expected hash and exact accepted version. For `Processing` verify the latest progress before resuming. A `reconcile_only` item allows only checking or recording existing outcomes. Never repeat a filing, post or send. Preserve normal child waits as `Processing`. Use the [existing deferral and resolution procedure](recipient-operations.md#finish-or-set-aside) for a genuine obstacle. Preserve context for Wes and continue other independent work. Record the true Boolean `business_action_performed` in the terminal `ResultJson`. A result handler itself performs no business action. Verify all required returns before closing a workflow.

## Release evidence and remaining steps

The offline [route checks](../tests/Test-DocScanPickup.ps1), [owner lifecycle](../tests/Test-DocScanOwner.ps1) and [Dashboard reader test](../../../Project%20Rooms/Dashboard/tools/tests/Test-DocScanAttention.ps1) use fixtures. They cover receipt review, an active split with a linked packet, both returns, conflicts, changed evidence and a private Dashboard lookup. They cannot establish production access, unattended activation or actual business completion.

Before a live rollout, verify an actual current Email Monitor and Invoice Entry outcome and check the local Doc Scan heartbeat target and next authorized owner opportunity. Use a separately approved quiet window for publication and installation. Verify the reviewed revision with `Inspect-RecipientPickup.ps1 -ExpectedCommit <full SHA> -IncludeDocScan`, adding `-SourceOnly` for WVE source review or `-RequireInstalled` for the final OFFICEASSIST comparison. Preserve backups and direct work. Confirm one normal handoff and its required returns after deployment. Keep retired notices, the separate Dispatcher lookup, Jean routing and Doc Search out of this procedure.

## Sources and differences

The [Doc Scan modes](../../../Project%20Rooms/Doc%20Scan/working/doc-scan-modes.md), [legacy source recovery rule](../../../skills/email-monitor/SKILL.md#legacy-teams-source-recovery-rule), [Doc Scan handoff rules](../../../skills/doc-scan/SKILL.md) and [delegation contract](../../../Project%20Room%20Delegation%20Contract.md) govern the work. The [registry](../../../Agents%20and%20Automations%20Registry.md) lists a weekday Doc Scan heartbeat. That listing does not confirm the local schedule. Older references to an Invoice Entry backup heartbeat do not establish unattended pickup.
