# Dispatcher release source

Use this directory for the reproducible dispatcher baseline and its guarded successor. Earlier `invoice-pilot` scripts preserve the investigation and historical machine-specific approvals. Never rerun them to rebuild or enable a current release.

## Verified boundary on December 22, 2026

| System | Evidence | Limit |
|---|---|---|
| GitHub and OFFICEASSIST checkout | GitHub main was `e717e8a4` when consolidation began. The last reported OA checkout was at that same commit. | The OA working copy needs a fresh local check. A pull changes source, not installed software. |
| OFFICEASSIST | Phase 7M selected 0.4.16 disabled, 390 seconds, one-minute repetition, IgnoreNew. Its 18-file inventory matches this baseline. | Retain both the Invoice Entry and Doc Scan holds. The two open rows in 7N correspond to those holds. The historical Email Monitor difference is closed locally by exclusion and complete centrally. Its precise local outcome label remains unknown. Never replay it. Keep the three private pilots separate. |
| WES-VIDEOEDITOR | The scheduled 0.4.7 task is enabled with 55 seconds. At 5:46 AM EST its preflight reported `ManagerReleaseMismatch`. Its original CLI is missing. | It pins the working-tree manager from `2d3e1279`. The pre-consolidation file matched `92fdb6e5` and already differed. Preserve the pin and obtain maintenance authorization before disabling the task. |
| WESSTUDIO | No current independent machine evidence in this release. | Keep its registration and owner separate. |

### One build, separate machine approvals

Run `node tools/pr-messaging/release/build.cjs OFFICEASSIST` or `node tools/pr-messaging/release/build.cjs WES-VIDEOEDITOR` from the reviewed Git checkout. Both print digests without making network requests, writing files or starting a worker. The frozen inputs reproduce the deployed 0.4.16 payload including the isolated manager and manifests. The loader verifies each input after normalizing Git checkout line endings. Each profile packages only its own destination manifests. The inventory is sorted by relative path, with one lowercase SHA-256, two spaces, path and LF per file.

| Inventory | SHA-256 |
|---|---|
| Selected 0.4.16 payload | `94cbf5d1aabf53b22989873326937d2646c4ff7713d087534c650a910b00a082` |
| OFFICEASSIST 0.4.17-review | `03a8f3bd49a6fed7350603c4ef9f4fb40b00abb8d8ce721d66af70e6a3cddf08` |
| WES-VIDEOEDITOR 0.4.17-review | `feb792a26fdfbc72091712dfaed40ddaf03e804980e7949d56696006417857bc` |
| Shared isolated manager bundle | `51badb3985ab9932ecc98806a2c2f09d2b6b2e88fc39203daa6df431341c2a3a` |
| Owner review and measurement tools | `8dec7c9ff82d147bcf2d3f6b059c832dc0a8d10fcc9be005797d308b560688e0` |

The candidate exists in memory for source review. Four PowerShell entry points stop before doing work. The VBScript wrapper exits immediately. No runnable installer, owner credential or operational permission is included. Keep those guards intact. A bound build needs a new fingerprint and separate authorization.

## Delivery behavior under review

- One existing snapshot supplies the work list. Keep newest-first notification order, existing readiness policy, immutable bindings, task holds, marker checks and one successful claim per tick. Private or unexplained attempts never become synthetic production journal writes. Protect the affected task pending owner reconciliation.
- Check explicit source, dispatch, payload and invoice identities before activation. Repeat the conflict check using fresh records under the existing claim lock. Protect both sides of a collision, unknown dependencies and uncertain attempts. An unrelated message may proceed. Do not infer uniqueness from a subject or a missing reference.
- Only an already eligible, unheld task can be opened. Require fresh evidence for the exact machine, room, project, workspace, task, full history and pending notifications. Busy or unknown rooms wait. Use one deep link per unloaded task per pass and recheck for unchanged idle history. Reserve 225 seconds for planning and submission. The adapter rechecks without opening a room. Loss of readiness after a claim requires reconciliation.
- `Get-PrBoundDesktop` deliberately returns no session. A production binding requires an authenticated, initialized connection to the correct Desktop instance. Use `New-PrDesktopContext` with independent local pins and a bounded exchange callback. Verify the room and turn history over the same session before and after checking pending notifications. Repeat the identity check before submission. On December 22 the WVE daemon query returned Windows error 10050 and the default control socket was absent. Keep the room waiting when the observer is unavailable. Neither a deep link nor a CLI exit code proves readiness.
- A linked reply needs an authoritative, completed parent from the same snapshot, including when the parent belongs to the other machine. Defer missing dependencies. Match private pilot history by exact identity before excluding it from production checks.
- After acceptance, the owner uses the original receipt and `Get-ProjectRoomWork.ps1` to review one item. Defer an individual business problem in status history. Keep matching work protected. Follow [[Project Room Messaging Rule#Defer Individual Exceptions Across All Project Rooms]]. Dashboard copies a review request. Only the owning room can verify the actual instruction. A review note never resumes or dismisses work.

## Upgrade and recovery

1. Use the same Git revision on each host. From its owning Dispatcher chat, run the following read-only comparison in the normal local account with Node available. The script reads the local task and installation twice, compares evidence with the machine profile and computes disabled upgrade and rollback definitions in memory. It does not access the queue or change the task.

   ```powershell
   powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\tools\pr-messaging\release\Inspect-Dispatcher.ps1
   ```

2. Check `source_enabled` separately from `enabled`, which applies to the proposal. Both the proposal and rollback must be disabled. The WVE 0.4.7 comparison identifies the enabled predecessor for maintenance. A separate disabled-state check will be required after an authorized pause. The OFFICEASSIST comparison requires its disabled 0.4.16 predecessor. The saved XML comparison alone cannot replace current host evidence. A match grants no authority. Other computers need their own profiles.
3. Before a future authorized switch, reconcile mismatches by exact attempt and verify the local Desktop binding. Retain the owner, one nonoverlapping task, disabled predecessor evidence, both holds and all journals. Install side by side while disabled. Compare registered task XML, descriptor, limit, action, package, pins and evidence after selection. An uncertain write requires readback before another action. Scheduling and business processing need separate clearance.
4. Measure one supplied snapshot with `Measure-ProjectRoomProgress.ps1 -Records $records`. Report verified Completed messages separately from explicit business actions, pending work, deferred items, terminal exceptions and unknown evidence. Keep the cohort and cutoff constant for comparisons. An incomplete view cannot establish that the queue is clear.

## Focused offline checks

Under `tools/pr-messaging/tests`, run `test-release.cjs`, `test-upgrade.cjs`, `test-wve-upgrade.cjs` and `test-machine-guards.cjs` with Node. On Windows the first parses the assembled payload in both Windows PowerShell and PowerShell 7. Run `Test-DesktopMetadata.ps1`, `Test-DispatchSelection.ps1`, `Test-RecipientReadiness.ps1`, `Test-RecipientObserver.ps1`, `Test-ProjectRoomDeferrals.ps1` and `Test-ProjectRoomProgress.ps1` using the same two runtimes. The deferral test uses a disposable local fixture. Dashboard checks are in `Project Rooms/Dashboard/tools/tests/test-needs-wes.cjs`. No test requires a live pilot.
