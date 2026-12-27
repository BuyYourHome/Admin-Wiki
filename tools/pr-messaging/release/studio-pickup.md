# Jean Wright and Create PR on WESSTUDIO

Use the existing [message manager](../Manage-ProjectRoomMessage.ps1) and [Workflow ID](workflow-tracking.md). Jean owns follow-up with Wes. Create PR owns room setup and the evidence for it. Each direction has one durable message and its own receipt. This procedure runs in an authorized, active owner turn. It creates no wake-up, poll, new task, business approval or schedule.

## Before deployment

WESSTUDIO confirmed [disabled 0.4.13 selection](studio-upgrade.md) on December 27. Keep the two room skills and Jean's return validation separate from changing the scheduled worker.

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

## Update only the two installed instructions

**Paused on December 27, 2026.** WESSTUDIO reported the approved Jean Wright bytes with a permissions mismatch. Create PR retained its original bytes. The dispatcher remained disabled and the two skills did not pass the installed check. Follow the [mixed installation review](#mixed-installation-review) before considering further changes. Do not rerun the original two-file procedure.

After Wes approves this exact change, use the existing WESSTUDIO Dispatcher in a quiet window. Confirm the normal account, no active owner work, worker or synchronization, and clean `main` at `67c37860c1c8031a7b21527d40e7cded5c3f4ea6`. Verify its only parent is `d7e3b1be8ad95044b6ac4d538329b61f021bf251` and its only changes are the three reported Computers documents. No Git update or full skill sync is needed.

| File under the checkout's `skills` directory | WESSTUDIO SHA-256 |
| --- | --- |
| `jean-wright\SKILL.md` | `1892638A599D8F20488E193653FF9138C1945693499822F22C9DE14DEB08E54B` |
| `create-pr\SKILL.md` | `5BA8C1E12BE9B3E31E66CF9B3646CA14CE3CC13336C5EC5D4B6DDD86CDD83D1F` |

1. Verify both sources and the two unchanged `agents\openai.yaml` files against the parent. Check the existing protected backup, original file permissions, trusted paths and absence of links. Confirm each installed instruction matches its protected original or the exact target. Stop on an unknown or mixed state. If both are current, verify and report without rewriting.
2. Run the local review above before and after under the [documented policy safeguards](studio-upgrade.md#one-read-only-comparison-on-wesstudio). Require disabled 0.4.13, zero instances, 390 seconds, matching task XML and permissions, a matching manager pin, four unchanged pins, no Jean worker pin, 22 journal entries and nine markers.
3. Before any authorized swap, save the original content hash, owner and group SIDs, access descriptor including inheritance flags, and ordered access entries at the installed path. Keep that evidence and the source copies in protected storage outside the sealed backup. Create a separate, uniquely named working file beside the destination. Verify its content against the source and its owner, group and access descriptor against the original. Stop on any mismatch. Never use the protected staging copy as the working file.
4. Recheck the quiet window and destination immediately before each change. Use a unique, nonempty, previously absent backup path on the same volume. Verify the saved original, installed bytes, owner, group and access descriptor after each individual replacement. Stop on any discrepancy. Preserve both versions. Never retry a partial installation automatically.
5. Verify unchanged metadata, backup, checkout and local evidence. Require `InstalledMatch=true` and `ProcedureReady=true` after both updates. Leave schedules, pins, manifests, messages and room activity unchanged. An installation pass establishes local file readiness only.

### Mixed installation review

Use the existing WESSTUDIO Dispatcher for a read-only comparison. Keep Jean's verified content in place and leave Create PR untouched. The [review digest](../StudioEvidence.ps1) includes checkout skill hashes. It cannot verify installed permissions.

1. Locate the original permission capture from Jean's installed path immediately before the swap. Record the source of that capture. A content match alone cannot establish a backup's original permissions.
2. Compare the installed file, the original saved by the swap, the preserved original, the staged copy and both parent directories. Use the same Windows account and API for each. Compare owner and group separately from the access-only descriptor. Check inheritance protection and ordered entries, including principal SID, allow or deny, rights and inheritance flags. Identify changes in access separately from differences in formatting.
3. Report missing evidence explicitly. Do not infer the original permissions from a parent, a sibling, a different machine or a relocated copy. Preserve the evidence and obtain a scoped decision before changing permissions. Do not reset inheritance, repeat selection, roll back the dispatcher or run the second replacement during review.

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
