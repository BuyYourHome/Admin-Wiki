# Jean Wright and Create PR on WESSTUDIO

Use the existing [message manager](../Manage-ProjectRoomMessage.ps1) and [Workflow ID](workflow-tracking.md). Jean owns follow-up with Wes. Create PR owns room setup and the evidence for it. Each direction has one durable message and its own receipt. This procedure runs in an authorized, active owner turn. It creates no wake-up, poll, new task, business approval or schedule.

## Before deployment

WESSTUDIO reported a disabled 0.4.8 task and protected backup on December 26. Use the [disabled upgrade preview](studio-upgrade.md) to plan its replacement. Keep the two room skills and Jean's return validation separate from changing the scheduled worker.

1. Coordinate a quiet window on WESSTUDIO. Check both existing threads, direct work, synchronizations, installed skills, registration, selected worker package, pinned manager and evidence. Preserve pending records and backups. A checkout change can invalidate the installed worker's manager fingerprint. Resolve mismatches through the authorized release procedure before relying on the worker.
2. Verify the existing Jean Wright and Create PR tasks against their manifests and routing map. Follow [the readiness checks](../../../config/pr-messaging-manifests/README.md#two-stage-readiness-check) on the actual destination. Jean's new machine-specific manifest starts pending. Create PR's prior local validation does not establish an unattended return to Jean.
3. Keep live dispatch disabled for a pending destination. After the single authorized synthetic lifecycle, run `-Stage PrePromotion` while `dispatchable=false`. After a pass and approval, run `-Stage Final` on a separate candidate with `dispatchable=true`. Require remote evidence for Jean on both checks. Verify the approved bytes and final result after installation. A failed check leaves the route pending. Never use a real setup request as the validation message.
4. With this source available on WESSTUDIO, the existing Dispatcher can inspect local evidence in non-elevated Windows PowerShell 5.1 from the wiki root. Report only the following summary. Missing or conflicting evidence requires reconciliation.

```powershell
. .\tools\pr-messaging\low-token\Common.ps1
. .\tools\pr-messaging\StudioEvidence.ps1
Get-PrStudioEvidence -DispatcherReview |
    Select-Object Release,TaskEnabled,JeanWorkerPin,ManagerPinMatch,InstalledMatch,ProcedureReady,MarkerCount,JournalCount,Digest
```

This inspection does not establish remote delivery, authorize a change or prove that either room has loaded updated instructions.

## One monitored request

- Use the original queued Development & QA request (`prmsg-jean-createpr-devqa-kickoff-20261226-001`) for the first eligible pickup after rollout. Preserve its original dispatch ID, payload and workflow. Check for earlier work before acceptance. Leave the uncertain Smart House handoff and its dependencies alone.
- For future authorized setup requests, Jean checks the original instruction and central records for duplicates. Use `New-PrWorkflowReference -RootCompletionOwner Source -RequireResult` with unique message and dispatch IDs. Include the origin reference with `reference_id`, `authorizer=Wes` and a unique `value` that locates the actual instruction. Use `Send` with `-MessageType request -MaxAttempts 1`. Set authorization fields `authorized_by=Wes`, `scope=CreateProjectRoom`, `instruction`, `evidence_reference` and Boolean `business_action_authorized=false`.
- Supply `title`, `room_name`, `request`, `limits`, `return_contract`, `requested_operation=CreateProjectRoom` and `completion_mode=route-and-monitor`. Verify the saved IDs, hash and authority. Queueing alone does not indicate acceptance. No separate notification, offline spool, replay or substitute task.

## Each owner reviews its own inbox

Use the canonical paths, Windows PowerShell 5.1 and the existing authorized thread. Honor direct work, pauses and read-only limits. Review previously accepted work separately. A zero count for one review says nothing about the other.

1. Check prior work, task and package creation, previous returns, pending decisions and submission evidence. Supply `-PriorEffects` with confirmed room names, message IDs or dispatch IDs. Use `@()` only after establishing none. List unresolved items with `-BlockingMessageId`. Defer affected work, including its dependencies, and continue independent work one item at a time.
2. Run `-Action ReviewPickup -StudioPickup` with `-ActorProjectRoom` set to the actual owner, `-ActorTaskId $env:CODEX_THREAD_ID` and the reviewed inputs. For accepted or processing work add `-Received`. Read the authoritative record and any parent. Check identities, authority, limits, references and evidence before acting. Never accept an already received item again.
3. Only for a verified queued selection, use `-Action AcceptPickup -StudioPickup` with the same owner and inputs, `-EvidenceReviewed`, `-ExpectedConfigHash` from `evidence`, and these values from `next_for_review`.

| Argument | Value |
|---|---|
| `-MessageId`, `-DispatchId` | `message_id`, `dispatch_id` |
| `-ExpectedHash`, `-ExpectedVersion` | `payload_hash`, `version` |
| `-ExpectedStudioReview` | `review_token` |
| `-ExpectedRecordVersion` | `parent_version` for a return |

4. Read back the exact receipt, actor, IDs and hash. For an accepted item use `StartProcessing -RequireReviewedStart` before substantive work. For this and subsequent lifecycle actions pass the same actor, ID, hash and current `-ExpectedVersion` from `Get-LtVersion` of the fresh record. Verify each saved change. If already processing, reconcile effects before continuing. A `reconcile_only` item permits verification only. On uncertainty preserve evidence and do not retry the action.
5. Use `Set-PrWorkDeferral` for an accepted or processing item awaiting a decision or dependency. Resume only the exact open token after checking resolution evidence. No repeated setup, task creation or acceptance.

## Return to Jean

Create PR records the truthful outcome with Boolean `business_action_performed`, `summary`, `room_name`, `owner_task_id` (or `pending`), `readiness` (`pending`, `blocked` or `ready`), `package_reference`, `pilot_reference` and `remaining_gate`. Use `none` for the gate only when ready. Distinguish a completed package from an enabled destination.

After verifying the saved terminal parent, check for an existing return. If absent and authorized, import [StudioPickup.psm1](../StudioPickup.psm1) and build `$reply = New-PrStudioReturn -ParentRecord $saved`. Use the manager's `-Action Send @reply` once. Read back the return and match its workflow, distinct IDs, parent dispatch ID, hash and version. If a return already exists or its write is uncertain, reconcile it without resending.

Jean verifies the parent and return independently, accepts and processes the return once, and records `business_action_performed=false` and `verified_parent_hash` matching the original payload hash. Report the package, readiness and any outstanding decision to Wes. A verified return does not resolve a pending registration or grant authority for a different operation.
