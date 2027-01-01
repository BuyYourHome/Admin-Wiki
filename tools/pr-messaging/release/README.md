# Dispatcher release source

Current priority is the [Email Monitor and Invoice Entry production plan](production-plan.md). The deployed owner procedure remains independent of the [automatic pickup development build](notified-pickup.md). That build uses only the observed Desktop route and keeps production disabled.

Use this directory for the reproducible dispatcher baseline and its guarded successor. Earlier `invoice-pilot` scripts preserve the investigation and historical machine-specific approvals. Never rerun them to rebuild or enable a current release.

**December 25 update.** The two-hold configuration below is historical. The [pickup review](notified-pickup.md) incorporates both OFFICEASSIST retirements and verifies an empty hold register. Do not reinstall the historical package to restore service.

## Verified boundary on December 22, 2026

| System | Evidence | Limit |
|---|---|---|
| GitHub and OFFICEASSIST checkout | GitHub main was `e717e8a4` when consolidation began. The last reported OA checkout was at that same commit. | The OA working copy needs a fresh local check. A pull changes source, not installed software. |
| OFFICEASSIST | Phase 7M selected 0.4.16 disabled, 390 seconds, one-minute repetition, IgnoreNew. Its 18-file inventory matches this baseline. | The two open rows in 7N corresponded to the former Invoice Entry and Doc Scan holds. Preserve that historical evidence. The historical Email Monitor difference is closed locally by exclusion and complete centrally. Its precise local outcome label remains unknown. Never replay it. Keep the three private pilots separate. |
| WES-VIDEOEDITOR | The 0.4.7 task was disabled for maintenance at 8:38:27 AM EST. Its 55-second limit and access descriptor are unchanged. Readback confirmed zero instances and the exact disabled XML pinned in `wve-upgrade.cjs`. | The original CLI is missing. The task reported `ManagerReleaseMismatch` at 5:46 AM EST. Keep it disabled. Restoring this definition alone cannot restore service. |
| WESSTUDIO | No independent machine evidence was available on December 22. See the [December 31 observation](studio-pickup.md#desktop-observation-on-december-31-2026). | Keep its registration and owner separate. |

### One build, separate machine approvals

Run `node tools/pr-messaging/release/build.cjs OFFICEASSIST` or `node tools/pr-messaging/release/build.cjs WES-VIDEOEDITOR` from the reviewed Git checkout. Both print digests without making network requests, writing files or starting a worker. The frozen inputs reproduce the deployed 0.4.16 payload including the isolated manager and manifests. The loader verifies each input after normalizing Git checkout line endings. Each profile packages only its own destination manifests. The inventory is sorted by relative path, with one lowercase SHA-256, two spaces, path and LF per file.

| Inventory | SHA-256 |
|---|---|
| Selected 0.4.16 payload | `94cbf5d1aabf53b22989873326937d2646c4ff7713d087534c650a910b00a082` |
| OFFICEASSIST 0.4.17-review (January 1 offline rebuild) | `c89cd3eb6344c6fa26ffb865879a235c7a9ec74ea6f80cf57e90c5fd6e5fa0c5` |
| WES-VIDEOEDITOR 0.4.17-review (January 1 offline rebuild) | `91f966e95cbb997a84012885c06c9cc118c9551d0bad0d30c50dff133ba6e076` |
| Shared isolated manager bundle | `51badb3985ab9932ecc98806a2c2f09d2b6b2e88fc39203daa6df431341c2a3a` |
| Owner review and measurement tools | `0d6e5bc779a4d954a15d6849606d3f2d577677b0b401766daecb9bcd2db566ef` |

The candidate exists in memory for source review. Four PowerShell entry points stop before doing work. The VBScript wrapper exits immediately. No runnable installer, owner credential or operational permission is included. Keep those guards intact. A bound build needs a new fingerprint and separate authorization.

## Delivery behavior under review

- One existing snapshot supplies the work list. Keep newest-first notification order, existing readiness policy, immutable bindings, task holds, marker checks and one successful claim per tick. Private or unexplained attempts never become synthetic production journal writes. Protect the affected task pending owner reconciliation.
- Check explicit source, dispatch, payload and invoice identities before activation. Repeat the conflict check using fresh records under the existing claim lock. Protect both sides of a collision, unknown dependencies and uncertain attempts. An unrelated message may proceed. Do not infer uniqueness from a subject or a missing reference.
- The default route checks Desktop before claiming a record. Only an eligible, unheld task can be opened. Require fresh evidence for the exact machine, room, project, workspace, task, full history and pending notifications. Busy or unknown rooms wait. Use one deep link per unloaded task per pass and recheck for unchanged idle history. Reserve 225 seconds for planning and submission. The adapter rechecks without opening a room. Loss of readiness after a claim requires reconciliation.
- A missing or invalid dispatch ID defers that record before any room is opened. The candidate supports the pinned live destinations only. A synthetic validation that lacks its own readiness binding stops before making a claim.
- A linked reply needs an authoritative, completed parent from the same snapshot, including when the parent belongs to the other machine. Defer missing dependencies. Match private pilot history by exact identity before excluding it from production checks.
- After acceptance, the owner uses the original receipt and `Get-ProjectRoomWork.ps1` to review one item. Defer an individual business problem in status history. Keep matching work protected. Follow [[Project Room Messaging Rule#Defer Individual Exceptions Across All Project Rooms]]. Dashboard copies a review request. Only the owning room can verify the actual instruction. A review note never resumes or dismisses work.

### Automatic recipient activation

See [When a Project Room needs a wake-up](recipient-pickup.md) for the distinction between saving a request, picking it up inside a running room, and starting a new turn. The proposed changes to recipient checks are for review only.

The default route uses separate read-only proxies in the worker and queue adapter to reach the same local Codex Desktop server. This review targets Store package `26.1215.8310.0` on an interactive Windows session. It requires an existing Desktop-owned app server with an explicit default [control socket listener](https://learn.chatgpt.com/docs/app-server). The worker verifies the signed CLI, Windows account, app package, parent and server lifetimes, socket ownership and identity. It matches the server's reported process ID before requesting room metadata. It never starts a server or selects a different instance.

1. Check the local pins, unarchived room, history, runtime and pending notifications. An active room is busy even if its counts are unavailable. Defer it before reading more history. If eligible and unloaded, request the [existing thread](https://learn.chatgpt.com/docs/app/commands) once through the pinned Store family. Both activation paths require a positive Windows session lock check immediately before launch. Opening can mark a chat read or change the visible window. The adapter cannot open a room.
2. Require two idle observations with unchanged history and no pending notifications. A failed or uncertain opening consumes this room's one opportunity for the pass. Defer it and continue evaluating other eligible rooms. There is no extra message queue.
3. Bind the observation to the server, room, message, dispatch ID, payload, configuration and new attempt. The adapter checks the journal, fresh central claim and room again before publishing the submission marker. A change blocks submission. The adapter targets the same default endpoint with `--remote unix://`. This is a separate CLI connection, so observation and submission are not atomic. Reconcile uncertainty through the original attempt and require a durable receipt. [Queue exit status](https://learn.chatgpt.com/docs/cli/reference#codex-queue) cannot confirm a wake-up.

If the local control path is unavailable, remember the failure for the rest of the pass. Continue evaluating independent work, including any separately selected local route. Look again on the next pass. Never reuse a positive readiness observation or change routes because a check failed.

On December 23, 2026 WVE reported Store build `26.1218.5643.0` and OFFICEASSIST reported `26.1215.9514.0`. Both differ from the reviewed pin. Neither host showed an explicit control listener. At 10:19 AM EST the OFFICEASSIST interactive client reported Invoice Entry active. That observation cannot tell the worker how many notifications are pending or authorize a later submission. No new pin or service change is approved. The guarded successor has passed offline checks only.

### Optional local queue and one-time activation

The review report includes a separate, unselected `local_queue_preview` configuration digest. The additional `local_queue_task_id` field must be part of a separately reviewed machine configuration. Only Quickbooks on WES-VIDEOEDITOR or inbound Email Monitor on OFFICEASSIST can be selected. A missing listener or a failed probe never selects this route automatically.

1. Limit this option to an independent first notification that may wait behind other work. Exclude messages from Email Monitor, Invoice Entry as recipient, Doc Scan, linked replies, synthetic records, retries, conflicts and held work. Email Monitor outgoing handoffs still require verified idle under [[Project Rooms/Email Monitor/working/dispatch-queue-spec]]. See [[Project Room Messaging Rule]] for acceptance and exception handling.
2. Verify the normal local Codex profile, absence of a control socket, signed executable, unique Desktop host, Windows identity and locked active session. The local queue path cannot observe the chat's runtime, archive flag, current project or pending contents. Only the pinned route and the running host are verified. Reject missing evidence and any host change. Use the existing atomic claim and one local CLI submission. Preserve the adapter's host and attempt proof in its original submission marker.
3. Give new work at other destinations priority. On a later unscoped live pass without a claim attempt or another opening, use the existing snapshot. Require an exact pending first attempt, complete CLI acknowledgment, unchanged journal, matching output digests, active registration, original session, and a fresh manager read under the same transport owner. Wait at least 30 seconds after submission and stop at the earlier of the receipt warning or ten minutes from claim. Keep permanent holds intact.
4. Persist one exclusive `activation-<attempt>.json` reservation outside the submission markers before asking Windows to open the existing thread. Recheck the locked session and host immediately before the call. A crash or uncertain launch consumes the reservation. Never resend. An opening may mark a chat read or run pending work. Neither the lock sample nor the final read is atomic with launch. Only the recipient's durable receipt proves delivery.

This path adds no polling schedule or second message queue. A session that stays unlocked or changes can leave a confirmed submission awaiting review. Real unattended activation, routing to the intended runtime and foreground behavior remain unverified.

The [WESSTUDIO validation proposal](studio-pickup.md) shares the same final acknowledgment, one-use reservation and locked-session opening checks. The isolated worker requires its own permit for a new synthetic status message. Its receipt checks read just that record. The two review packages retain their existing destination restrictions and independent scheduling rules.

## Upgrade and recovery

1. Use the same Git revision on each host. From its owning Dispatcher chat, run the following read-only comparison in the normal local account with Node available. The script reads the local task and installation twice, compares evidence with the machine profile and computes disabled upgrade and rollback definitions in memory. It does not access the queue or change the task.

   ```powershell
   powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\tools\pr-messaging\release\Inspect-Dispatcher.ps1
   ```

2. Check `source_enabled` separately from `enabled`, which applies to the proposal. Both the proposal and rollback must be disabled. The WVE post-pause comparison passed with `source_enabled=false`. The OFFICEASSIST comparison requires its disabled 0.4.16 predecessor. Recheck current host evidence before any transition. A match grants no authority. Other computers need their own profiles.

   Read `desktop_control` separately. `DesktopControlUnavailable` or `DesktopHostUnverified` blocks the default route. Even `HostMatchedConnectionUntested` only confirms local prerequisites. The local queue preview is a configuration comparison only. Inspection always reports `activation_verified=false` and does not start a proxy or contact a room.
3. Before a future authorized switch, reconcile mismatches by exact attempt and verify the local Desktop binding. Retain the owner, one nonoverlapping task, disabled predecessor evidence, current hold and retirement records, and all journals. Install side by side while disabled. Compare registered task XML, descriptor, limit, action, package, pins and evidence after selection. An uncertain write requires readback before another action. Scheduling and business processing need separate clearance.
4. Measure one supplied snapshot with `Measure-ProjectRoomProgress.ps1 -Records $records`. Report verified Completed messages separately from explicit business actions, pending work, deferred items, terminal exceptions and unknown evidence. Keep the cohort and cutoff constant for comparisons. An incomplete view cannot establish that the queue is clear.

The report's `intake` section splits pending work into messages awaiting a receipt and messages already accepted or processing. Deferred items remain separate. The zero-attempt counts overlap the other totals. A verified receipt can exist without a recorded attempt, including after recipient startup review. It prevents a new notification for that record. A zero-attempt queued record can still have an unresolved local journal entry. Check holds and local evidence before any claim. Neither count establishes Desktop readiness.

### Compare the original backlog

Use two already authorized, complete snapshots with the same room, route and filters. Include terminal records in both. Keep the original snapshot unchanged and supply the observed time of the later snapshot with its time zone. The [report](../Measure-ProjectRoomProgress.ps1) reads only the supplied arrays.

```powershell
$report = & '.\tools\pr-messaging\Measure-ProjectRoomProgress.ps1' -BaselineRecords $start -Records $current -AsOfUtc $observedAt
$report.comparison | ConvertTo-Json -Depth 4
```

Compare `original_backlog` with `newly_completed`, `administratively_closed`, the `remaining` counts and any missing, conflicting or invalid records. Keep `new_arrivals` separate. These are messages first visible in the later snapshot. A closure never counts as completion. An explicit business action in the result still needs the owner's supporting evidence.

`newly_received` counts first receipts from the starting backlog and can overlap completions. `longest_time_to_receipt_seconds` measures the longest creation-to-receipt interval among them. `oldest_wait_seconds` measures the oldest original queued or in-flight message still awaiting a receipt. Either duration is null when there are no matching observations. Neither establishes eligibility.

Check both `status` and `comparison.status`. A partial comparison leaves progress uncertain for the affected entries. Never count missing evidence as completed work or start a retry from this report.

## Focused offline checks

Run `Test-LocalActivationHost.ps1` and `Test-QueuedActivation.ps1` under Windows PowerShell 5.1 and PowerShell 7. The latter writes only disposable evidence in a temporary directory and uses simulated manager reads and launches.

Under `tools/pr-messaging/tests`, run `test-release.cjs`, `test-upgrade.cjs`, `test-wve-upgrade.cjs` and `test-machine-guards.cjs` with Node. On Windows the first parses the assembled payload in both Windows PowerShell and PowerShell 7. Run `Test-DesktopHost.ps1`, `Test-DesktopProxy.ps1`, `Test-DesktopBinding.ps1`, `Test-DesktopMetadata.ps1`, `Test-DispatchSelection.ps1`, `Test-RecipientReadiness.ps1`, `Test-RecipientObserver.ps1`, `Test-ProjectRoomDeferrals.ps1` and `Test-ProjectRoomProgress.ps1` using the same two runtimes. The deferral test uses a disposable local fixture. Dashboard checks are in `Project Rooms/Dashboard/tools/tests/test-needs-wes.cjs`. No test requires a live pilot.
