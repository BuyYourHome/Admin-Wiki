# Dispatcher release source

Use this directory for the reproducible dispatcher baseline and its guarded successor. Earlier `invoice-pilot` scripts preserve the investigation and historical machine-specific approvals. Never rerun them to rebuild or enable a current release.

## Verified boundary on December 22, 2026

| System | Evidence | Limit |
|---|---|---|
| GitHub and OFFICEASSIST checkout | GitHub main was `e717e8a4` when consolidation began. The last reported OA checkout was at that same commit. | The OA working copy needs a fresh local check. A pull changes source, not installed software. |
| OFFICEASSIST | Phase 7M selected 0.4.16 disabled, 390 seconds, one-minute repetition, IgnoreNew. Its 18-file inventory matches this baseline. | Retain both the Invoice Entry and Doc Scan holds. The two open rows in 7N correspond to those holds. The historical Email Monitor difference is closed locally by exclusion and complete centrally. Its precise local outcome label remains unknown. Never replay it. Keep the three private pilots separate. |
| WES-VIDEOEDITOR | The 0.4.7 task was disabled for maintenance at 8:38:27 AM EST. Its 55-second limit and access descriptor are unchanged. Readback confirmed zero instances and the exact disabled XML pinned in `wve-upgrade.cjs`. | The original CLI is missing. The task reported `ManagerReleaseMismatch` at 5:46 AM EST. Keep it disabled. Restoring this definition alone cannot restore service. |
| WESSTUDIO | No current independent machine evidence in this release. | Keep its registration and owner separate. |

### One build, separate machine approvals

Run `node tools/pr-messaging/release/build.cjs OFFICEASSIST` or `node tools/pr-messaging/release/build.cjs WES-VIDEOEDITOR` from the reviewed Git checkout. Both print digests without making network requests, writing files or starting a worker. The frozen inputs reproduce the deployed 0.4.16 payload including the isolated manager and manifests. The loader verifies each input after normalizing Git checkout line endings. Each profile packages only its own destination manifests. The inventory is sorted by relative path, with one lowercase SHA-256, two spaces, path and LF per file.

| Inventory | SHA-256 |
|---|---|
| Selected 0.4.16 payload | `94cbf5d1aabf53b22989873326937d2646c4ff7713d087534c650a910b00a082` |
| OFFICEASSIST 0.4.17-review | `04abfb43fdaa9f289a0d510ae38abfcff25f23ba55b7695e982ac0ebed070181` |
| WES-VIDEOEDITOR 0.4.17-review | `aaa21ce92f68160fa56fe9fd0d1b9609295a541dd8f2918dccf600abb823d9f5` |
| Shared isolated manager bundle | `51badb3985ab9932ecc98806a2c2f09d2b6b2e88fc39203daa6df431341c2a3a` |
| Owner review and measurement tools | `8dec7c9ff82d147bcf2d3f6b059c832dc0a8d10fcc9be005797d308b560688e0` |

The candidate exists in memory for source review. Four PowerShell entry points stop before doing work. The VBScript wrapper exits immediately. No runnable installer, owner credential or operational permission is included. Keep those guards intact. A bound build needs a new fingerprint and separate authorization.

## Delivery behavior under review

- One existing snapshot supplies the work list. Keep newest-first notification order, existing readiness policy, immutable bindings, task holds, marker checks and one successful claim per tick. Private or unexplained attempts never become synthetic production journal writes. Protect the affected task pending owner reconciliation.
- Check explicit source, dispatch, payload and invoice identities before activation. Repeat the conflict check using fresh records under the existing claim lock. Protect both sides of a collision, unknown dependencies and uncertain attempts. An unrelated message may proceed. Do not infer uniqueness from a subject or a missing reference.
- Only an already eligible, unheld task can be opened. Require fresh evidence for the exact machine, room, project, workspace, task, full history and pending notifications. Busy or unknown rooms wait. Use one deep link per unloaded task per pass and recheck for unchanged idle history. Reserve 225 seconds for planning and submission. The adapter rechecks without opening a room. Loss of readiness after a claim requires reconciliation.
- A missing or invalid dispatch ID defers that record before any room is opened. The candidate supports the pinned live destinations only. A synthetic validation that lacks its own readiness binding stops before making a claim.
- A linked reply needs an authoritative, completed parent from the same snapshot, including when the parent belongs to the other machine. Defer missing dependencies. Match private pilot history by exact identity before excluding it from production checks.
- After acceptance, the owner uses the original receipt and `Get-ProjectRoomWork.ps1` to review one item. Defer an individual business problem in status history. Keep matching work protected. Follow [[Project Room Messaging Rule#Defer Individual Exceptions Across All Project Rooms]]. Dashboard copies a review request. Only the owning room can verify the actual instruction. A review note never resumes or dismisses work.

### Automatic recipient activation

The worker and queue adapter each use a separate read-only proxy to the same local Codex Desktop server. This review targets Store package `26.1215.8310.0` on an interactive Windows session. It requires an existing Desktop-owned app server with an explicit default [control socket listener](https://learn.chatgpt.com/docs/app-server). The worker verifies the signed CLI, Windows account, app package, parent and server lifetimes, socket ownership and identity. It matches the server's reported process ID before requesting room metadata. It never starts a server or selects a different instance.

1. Check the local pins, unarchived room, history, runtime and pending notifications. If eligible and unloaded, request the [existing thread](https://learn.chatgpt.com/docs/app/commands) once through the pinned Store family. Opening can mark a chat read or change the visible window. The adapter cannot open a room.
2. Require two idle observations with unchanged history and no pending notifications. A failed or uncertain opening consumes this room's one opportunity for the pass. Defer it and continue evaluating other eligible rooms. There is no extra message queue.
3. Bind the observation to the server, room, message, dispatch ID, payload, configuration and new attempt. The adapter checks the journal, fresh central claim and room again before publishing the submission marker. A change blocks submission. The adapter targets the same default endpoint with `--remote unix://`. This is a separate CLI connection, so observation and submission are not atomic. Reconcile uncertainty through the original attempt and require a durable receipt. [Queue exit status](https://learn.chatgpt.com/docs/cli/reference#codex-queue) cannot confirm a wake-up.

On December 22, WVE had no usable Desktop control socket. The guarded build has passed offline checks only. Live connection, room activation, latency for long histories and submission through that same endpoint remain unverified. Do not substitute a separate daemon, direct database reads or an unobserved deep link.

## Upgrade and recovery

1. Use the same Git revision on each host. From its owning Dispatcher chat, run the following read-only comparison in the normal local account with Node available. The script reads the local task and installation twice, compares evidence with the machine profile and computes disabled upgrade and rollback definitions in memory. It does not access the queue or change the task.

   ```powershell
   powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\tools\pr-messaging\release\Inspect-Dispatcher.ps1
   ```

2. Check `source_enabled` separately from `enabled`, which applies to the proposal. Both the proposal and rollback must be disabled. The WVE post-pause comparison passed with `source_enabled=false`. The OFFICEASSIST comparison requires its disabled 0.4.16 predecessor. Recheck current host evidence before any transition. A match grants no authority. Other computers need their own profiles.

   Read `desktop_control` separately. `DesktopControlUnavailable` or `DesktopHostUnverified` blocks activation. Even `HostMatchedConnectionUntested` only confirms local prerequisites. Inspection always reports `activation_verified=false` and does not start a proxy or contact a room.
3. Before a future authorized switch, reconcile mismatches by exact attempt and verify the local Desktop binding. Retain the owner, one nonoverlapping task, disabled predecessor evidence, both holds and all journals. Install side by side while disabled. Compare registered task XML, descriptor, limit, action, package, pins and evidence after selection. An uncertain write requires readback before another action. Scheduling and business processing need separate clearance.
4. Measure one supplied snapshot with `Measure-ProjectRoomProgress.ps1 -Records $records`. Report verified Completed messages separately from explicit business actions, pending work, deferred items, terminal exceptions and unknown evidence. Keep the cohort and cutoff constant for comparisons. An incomplete view cannot establish that the queue is clear.

## Focused offline checks

Under `tools/pr-messaging/tests`, run `test-release.cjs`, `test-upgrade.cjs`, `test-wve-upgrade.cjs` and `test-machine-guards.cjs` with Node. On Windows the first parses the assembled payload in both Windows PowerShell and PowerShell 7. Run `Test-DesktopHost.ps1`, `Test-DesktopProxy.ps1`, `Test-DesktopBinding.ps1`, `Test-DesktopMetadata.ps1`, `Test-DispatchSelection.ps1`, `Test-RecipientReadiness.ps1`, `Test-RecipientObserver.ps1`, `Test-ProjectRoomDeferrals.ps1` and `Test-ProjectRoomProgress.ps1` using the same two runtimes. The deferral test uses a disposable local fixture. Dashboard checks are in `Project Rooms/Dashboard/tools/tests/test-needs-wes.cjs`. No test requires a live pilot.
