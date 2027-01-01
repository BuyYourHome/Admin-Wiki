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

**Completed December 27, 2026, at 4:01 p.m. Eastern.** WESSTUDIO reported both installed hashes below. Jean's file now has the four approved inherited grants. The repair preserved its owner, group, file identity, bytes and parent permissions. The original pre-swap descriptor was unavailable. Create PR's replacement preserved its owner, group, access descriptor and agent metadata. Keep the recovery evidence in `C:\Users\wesbr\AppData\Local\BuyYourHome-WESSTUDIO-room-skill-baseline-20261227-152422-8447` and the sealed baseline.

The final review confirmed `InstalledMatch=true`, `ProcedureReady=true` and `ManagerPinMatch=true`. Release 0.4.13 stayed disabled with zero instances, four pins excluding Jean, 22 journal entries and nine markers. Review digest `7975F9306F799AE2B3D90186639F2294AFD3D81FB489B92ECF8F80D1134A66C5`. This digest cannot establish installed file permissions or remote delivery.

The installation and mixed-state review below are historical. Do not repeat them. Continue with [Jean's return route](#jeans-return-route).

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

## Jean's return route

Both [owner pickup checks](../StudioPickup.psm1) require ready manifests in both directions. Jean has a local registration but her manifest is pending. A worker pin alone cannot unlock pickup. The [worker](../low-token/Common.ps1) deliberately leaves the monitored setup request and linked result for their respective owners.

1. Confirm the exact Jean task in the README, registry, routing map, manifest and local registration. Verify normal WESSTUDIO account access to the shared host. Keep the selected task disabled.
2. Create PR owns staging the [validation exception](../../../config/pr-messaging-manifests/README.md#validation-ready-exception) after approval. Reserve one remote synthetic status from WES-VIDEOEDITOR with matching message and dispatch IDs, a single attempt and no business authority. Record the existing WESSTUDIO dispatcher ID and deterministic worker name. Keep `dispatchable=false` and manual intervention unknown until corroborated.
3. Do not enable the general Live schedule to satisfy the enrollment command. That command requires an enabled worker. The installed worker reconciles open journal rows and unjournaled attempts before it applies a message filter. Any authorized validation must isolate recovery as well as submission, retain the complete destination hold check and stop on uncertainty. Preserve the four production pins and all prior evidence.
4. Require one unattended notification and the exact recipient's durable acceptance, processing and completion with no business action. Require `-RequireCrossMachine` at both readiness stages. Only after separate promotion and verified installation may the active owners review the original request and return.

The [WESSTUDIO scope check](StudioValidationScope.ps1) uses the [shared room validation checks](RoomValidation.ps1) with the complete inventory, journal, manifests, client, configuration and separately verified message ID and payload hash. It retains the local enrollment allowlist, checks the four existing pins and requires the verified absence of Jean journal history on this machine. The [offline cases](../tests/Test-StudioValidationScope.ps1) exercise the reviewed draft alongside an unrelated ambiguity, a queued setup request and an unjournaled attempt. Only the proposed validation is selected. Both recovery lists are empty. The installed worker does not consume this proposal.

### WESSTUDIO access verified

WESSTUDIO reported one exact Jean registration at `2026-12-28T02:05:31.6318629Z` and verified the current transport owner, `low-token-wesstudio` generation `0.4.0` in Live mode. The earlier Health return was inconclusive. The corrected 64-bit Windows PowerShell 5.1 run verified availability, the canonical host and share, a positive record count and the UTC timestamp at `2026-12-28T02:17:34.2513056Z` (December 27, 9:17:34 p.m. EST). Exit 0 and the post-check confirmed the local review digest and saved policies were unchanged. The authorization for that read is consumed. No further Health call is needed for staging.

This establishes read access. Writes and unattended delivery remain unverified. The scheduled task was disabled with zero instances. The four pins still exclude Jean. The [pending manifest](../../../config/pr-messaging-manifests/jean-wright.json) remains non-dispatchable.

### Create PR handoff for staging only

**Completed December 27, 2026 at 9:54:50 p.m. EST.** Create PR on WESSTUDIO verified the 1,621-byte CRLF review copy at `%LOCALAPPDATA%\BYH-JeanReview-a6df0e5ef0a74e9c91047a0271519698\jean-wright.json`. Access was limited to the normal account and SYSTEM. The original 1,273-byte pending file remained unchanged. Both hashes matched the CRLF rows below. Only the protected copy says `validation_ready`. It remains non-dispatchable with zero notifications and no completed lifecycle. The selected task was disabled with zero instances. Preserve the copy. Do not repeat the staging instructions below.

The [offline preview](Preview-StudioValidation.ps1) reproduces the exact proposal in WVE's checkout. It reads the pending manifest, does not reserve an ID and cannot dispatch. The [offline cases](../tests/Test-StudioValidationScope.ps1) exercise the manager's record constructor without invoking its entry point. Create PR can reproduce the candidate from the table below without a pull.

Jean may continue working during this isolated review copy. Leave her chat alone. If the earlier quiet-window check stopped the copy before any write, resume under the same approval after rechecking the source and destination. Keep the quiet-window requirement for deployment and changes to installed files.

> **For the existing Create PR chat on WESSTUDIO only, after Wes approves staging.** Verify thread `019fdc5e-a1da-7e10-b388-a3be3830ac89`, the normal account, clean checkout and disabled dispatcher with zero instances. Preserve the Computers commit and all recovery evidence. Verify Jean's task `019e8e54-f8c3-7233-88dd-e1dffd79c9a6` against the README, registry, routing map and registration, and the worker identity against the selected 0.4.13 task. Stop on any discrepancy. Use the verified access evidence above.
>
> Make a new review copy of `config\pr-messaging-manifests\jean-wright.json` in a protected local folder outside the checkout, installed package, backups and sync roots. Require the pending file's SHA-256 below. Preserve the existing line endings, final newline, indentation and UTF-8 without BOM. In `messaging_readiness` replace the four lines starting with `status` and ending with `validation_message_id` with these seven lines. Separately set `cross_machine_source` to `"WES-VIDEOEDITOR"`. Preserve every other byte.

```json
    "status": "validation_ready",
    "machine_registration_verified_at_utc": "2026-12-28T02:05:31.6318629Z",
    "host_access_verified_at_utc": "2026-12-28T02:17:34.2513056Z",
    "validation_message_id": "test-wve-jean-a6df0e5ef0a74e9c91047a0271519698",
    "validation_payload_hash": "bf5687f7f12ee11ca0039d446c2bd530d8092c76f81f13a47658bdea754e8870",
    "transport_kind": "deterministic_windows_worker",
    "dispatcher_worker_task_name": "BYH PR Messaging Worker - WESSTUDIO",
```

| UTF-8 file | SHA-256 |
| --- | --- |
| Pending, CRLF | `E38C5891B743FF8BECC8CD2383EF3FDE6A1C8B139932D6982BA7CD0DDC19A605` |
| Candidate, CRLF | `E55E8CDB4C6A57FBD5A02483A1250F85974CFB10CC5443E144D1B449D23242EC` |
| Pending, LF | `49F938ECE08904307D9D08E2C3751A0A0B2E254E614B476FD28BB6D3A4D0D19A` |
| Candidate, LF | `56F9B8FFF09B57BB84C2F1C0B364521AC0CFCCB43A3F82EAC31FF89A306A1F81` |

> Before writing, verify the candidate bytes in memory against the matching hash (1,621 bytes CRLF or 1,590 bytes LF). Recheck the source hash and protected destination. Exclude links and reparse points. Use `FileMode.CreateNew` for one file only. If a copy already exists or a previous write is uncertain, preserve it and report its state without creating another.
>
> Close the file, independently read it back and verify its length, hash and JSON. Require `dispatchable=false`, dispatcher `01a06337-1b59-7dc2-9586-6660eb7b5da7`, notification count zero and null automation ID, manual intervention and lifecycle completion. Verify unchanged original, clean checkout and disabled task with zero instances. Report the copy path, both hashes and checks to Wes. No installation, publication, enrollment, pin change, manager or CLI call, task change, notification or work on Development & QA or Smart House.

### December 30, 2026 validation

Jean's initiating `userMessage` matched the original synthetic notification. Jean accepted it at 9:59:58 PM EST after a delay. The match identifies the message that began the turn. What loaded the thread and whether anyone intervened remain unknown. The evidence cannot certify unattended pickup.

**The single attempt is spent.** Preserve the original guard, marker, result, proof, review copy and central record. Reconcile only that attempt. Never resubmit it, open the thread for it or reuse its permit.

### Desktop observation on December 31, 2026

At 5:01:57 PM EST, WESSTUDIO reported one Desktop server candidate with no explicit listener, no matching listener and no default control socket. The CLI matched package `26.1218.14179.0`. No proxy opened. The inspector made zero pending reads, so the pending count remains unknown. The Windows task was disabled with zero instances and the legacy heartbeat was paused.

Desktop independently showed Jean as `notLoaded` in the unarchived Wiki Files project. The [shared project check](DesktopProject.ps1) accepts `local-179b46f1e14235c8cabe83ed20bc4ece` only for Jean Wright's WESSTUDIO thread `019e8e54-f8c3-7233-88dd-e1dffd79c9a6` in `C:\Codex\Wiki Files`. Keep the prefix intact. Thread IDs still require UUIDs. For an existing trusted schema export, use `node tools/pr-messaging/release/inspect-desktop-schema.cjs --contract --studio <export-directory>` offline.

Project identity alone cannot establish a connection to the running Desktop session. Revisit the endpoint check only when the connection evidence changes. Leave automatic activation off and preserve the December 30 attempt for separate reconciliation.

### Before any live validation

**Offline development only.** No new record, review copy, permit, submission, activation or operational change is authorized. Jean remains pending and non-dispatchable. The [preview](Preview-StudioValidation.ps1) defaults to the spent December 30 draft. The worker rejects that historical route. Use `-ActivationDraft` for the separate, unreserved proposal and add `-IncludeDraft` to inspect the proposed content offline.

| Proposed WESSTUDIO validation | Exact value |
| --- | --- |
| Message and dispatch ID | `test-wve-jean-0e69d17fcb2a45f18ddfe4425c6388d4` |
| Payload SHA-256 | `071017a339a0b2a4dbfa0bd984ec0a49490249f0c153fb31b5d6089fc5785154` |
| Candidate SHA-256, 1,621 bytes with CRLF | `1FC2B6FD62E89DA28C67358E7E3FEF0145A92486220B0EF20B45040C6F311D23` |

After separate approval, Create PR would use the [protected copy procedure](RoomReviewCopy.ps1) at `%LOCALAPPDATA%\BYH-RoomReview-<lowercase candidate SHA-256>\manifest.json`. Keep the original review folder intact.

The [installer](Install-StudioSideBySide.ps1) pins the pending manifest. The [worker](../low-token/Invoke-LowTokenWorker.ps1) processes both open journal entries and unjournaled attempts before filtering candidates. A private journal by itself still allows the second loop to act on unrelated attempts. Keep the candidate separate. Do not change the transport owner or run a filtered tick to work around this.

The [separate validation worker](Invoke-StudioValidationWorker.ps1) uses [shared validation](messaging-roadmap.md#shared-room-validation) and never enters either recovery loop. The default operation only fingerprints source files. The [offline checks](../tests/Test-StudioValidationWorker.ps1) compare the draft, manifest inventory, authorization boundaries and process arguments. They grant no authority to create a message, claim or submit. Keep the installed task disabled, the checkout manifest pending and the four production pins unchanged.

For a future validation, first obtain approval of a fresh ID, payload, protected manifest and matching build. Check for prior IDs, dispatch aliases, payload matches, attempts, spool and submission evidence before creation. Require an exact new authoritative queued record from WVE with the approved ID as both IDs, the preview hash, one allowed attempt, no parent or references and no business authority. A spool entry, an existing record or an uncertain outcome requires reconciliation without replay. Only the unattended WESSTUDIO Dispatcher may start the one attempt. Jean must verify that attempt, then accept, start processing and complete under her exact identity. Verify `business_action_performed=false`, message ID and hash in the result. Keep all other messages untouched. No owner pickup or manually pasted lifecycle substitutes for this check.

### Store CLI review for the isolated return

Leave the selected, disabled worker and its original configuration intact. A Store update invalidates a permit for the previous executable. Do not rerun the installer, change a production pin or use an automatically selected replacement for this check.

From the reviewed checkout, compare the build on WVE and WESSTUDIO. Run the following in 64-bit Windows PowerShell 5.1 with the independently supplied build digest in `$ExpectedBuild`. The first command fingerprints source only. The second checks the single registered x64 package, manifest, signature and executable under a read lock. It requires the matching build before loading the [CLI reviewer](RoomValidationCli.ps1). Neither command starts Codex or reads the queue.

```powershell
$entry = '.\tools\pr-messaging\release\Invoke-StudioValidationWorker.ps1'
& $entry
& $entry -InspectCli -ExpectedBuild $ExpectedBuild
```

Require matching full package names, executable sizes, SHA-256 values and signer thumbprints. Preserve both reports. After independent approval, include those four values as `cli_package`, `cli_bytes` (positive integer), `cli_sha256` (uppercase) and `cli_signer` (uppercase) in the new permit. Never supply an executable path. The validation worker checks the installed configuration against the original release and rechecks registration and the permit window before claim and submission.

If the central read is denied, report the denial and leave the record alone. Static verification cannot establish queue access or a fresh version. Confirm the existing ID, payload, version, queued state and zero attempts through authorized access before issuing the permit. Do not recreate the record or extend an old permit. Retain the independently verified build and permit digests with the proof.

### Single unattended return check

Only a new, explicit `SingleSyntheticWithActivation` permit could authorize the [isolated locked-session procedure](messaging-roadmap.md#isolated-activation-on-wesstudio). Require `desktop_transport=LockedLocalQueue`, `activation_policy=OnceAfterAcknowledgment`, Jean's `activation_task_id=019e8e54-f8c3-7233-88dd-e1dffd79c9a6` and the independently verified Wiki Files `project_id` above. Authorization must cover one local queue submission and at most one request to open that exact thread. Missing socket evidence never selects this route. Allow more than 300 seconds remaining at both the initial and pre-claim checks and more than 105 seconds at the submission check.

1. Establish how the existing WESSTUDIO Dispatcher chat will run unattended and how that origin will be independently confirmed. The worker checks the real thread, profile and 64-bit Windows PowerShell 5.1 context. A thread ID alone cannot establish unattended execution. A standalone Windows task lacks the required chat context. Do not manufacture that context or use a manual launch to certify readiness.
2. Only after separate authorization and the message checks above, bind the reviewed source digest and the fresh record version to a protected local permit. Use exactly the fields in `Assert-StudioValidationPermit`. Include the scope and pins above, Wes's approval reference, machine, dispatcher task, build, expected record version, UTC start and exclusive expiry. Require Boolean `approved=true` and `business_action_authorized=false`. Preserve the original approval outside the permit. A permit cannot authorize itself.
3. Independently verify the permit's raw SHA-256 and store the file at `%LOCALAPPDATA%\BYH-JeanValidation-<uppercase SHA-256>.json`. The separately approved worker entry takes `-Execute`, `-ExpectedBuild` and `-ExpectedAuthorization`. The last two values must come from the independent review. The entry checks the disabled task, local evidence and full inventory, uses Jean's reviewed copy only in a private manifest set, and restricts observation and submission to her exact task. It creates the private guard before the manager's single conditional claim. Preserve the directory even on failure. Never retry a consumed attempt.
4. Treat `QueuedAwaitingReceipt` as submission evidence only. Preserve the reported digest of `proof.json` independently, along with any activation reservation and `activation-result.json`. Confirm unattended origin and pickup, the matching central receipt, processing event and completed result. Create PR must check both readiness stages with `-RequireCrossMachine -RequireIsolatedWorkerEvidence`, `-WorkerEvidencePath` pointing to the absolute local proof file, and `-ExpectedWorkerEvidenceHash` from that independent record. Supply `-UnattendedVerified` only after corroboration. Both stages verify the same claim, guard, marker, CLI result and journal. Keep the original review copy unchanged. Use separate candidates for the evidence and final approval.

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
