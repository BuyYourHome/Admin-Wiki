# Dispatcher release source

Use this directory for the reproducible dispatcher baseline and its guarded successor. Earlier `invoice-pilot` scripts preserve the investigation and historical machine-specific approvals. Never rerun them to rebuild or enable a current release.

## Verified boundary on December 22, 2026

| System | Evidence | Limit |
|---|---|---|
| GitHub and OFFICEASSIST checkout | GitHub main was `e717e8a4` when consolidation began. The last reported OA checkout was at that same commit. | The OA working copy needs a fresh local check. A pull changes source, not installed software. |
| OFFICEASSIST | Phase 7M selected 0.4.16 disabled, 390 seconds, one-minute repetition, IgnoreNew. Its 18-file inventory matches this baseline. | No authority to run. Retain Invoice Entry and Doc Scan holds. Phase 7N still needs a read of the local Email Monitor phase and outcome for `State/EM/d16d1949ce1c5cf3`. Keep three private pilots separate. |
| WES-VIDEOEDITOR | The scheduled 0.4.7 task is enabled with 55 seconds. At 5:46 AM EST its preflight reported `ManagerReleaseMismatch`. | It pins the working-tree manager from `2d3e1279`. The pre-consolidation file matched `92fdb6e5` and already differed. An enabled task does not demonstrate healthy dispatch. Do not restore an old checkout or loosen this pin. |
| WESSTUDIO | No current independent machine evidence in this release. | Keep its registration and owner separate. |

### One build, separate machine approvals

Run `node tools/pr-messaging/release/build.cjs` from a clean checkout. It prints digests only. It makes no network requests, writes no files and starts no worker. `baseline.cjs` reads nine frozen text inputs and five shared inputs. The former 7K builder required a historical object outside main. The frozen bytes reproduce the deployed 0.4.16 payload including the isolated manager and manifests. The loader verifies each input after normalizing Git checkout line endings. The inventory is sorted by relative path, with one lowercase SHA-256, two spaces, path and LF per file.

| Inventory | SHA-256 |
|---|---|
| Selected 0.4.16 payload | `94cbf5d1aabf53b22989873326937d2646c4ff7713d087534c650a910b00a082` |
| 0.4.17-review guarded candidate | `065e5dc9be56d107a32265c570a3774eb70a60cd1d02b6a542cd281aad9bbae6` |
| Owner review and measurement tools | `8dec7c9ff82d147bcf2d3f6b059c832dc0a8d10fcc9be005797d308b560688e0` |

The candidate exists in memory for source review. Four PowerShell entry points stop before doing work. The VBScript wrapper exits immediately. No runnable installer, owner credential or operational permission is included. Keep those guards intact. A bound build needs a new fingerprint and separate authorization.

## Delivery behavior under review

- One existing snapshot supplies the work list. Keep newest-first notification order, existing readiness policy, immutable bindings, task holds, marker checks and one successful claim per tick. Private or unexplained attempts never become synthetic production journal writes. Protect the affected task pending owner reconciliation.
- Check explicit source, dispatch, payload and invoice identities before activation. Repeat the conflict check using fresh records under the existing claim lock. Protect both sides of a collision, unknown dependencies and uncertain attempts. An unrelated message may proceed. Do not infer uniqueness from a subject or a missing reference.
- Only an already eligible, unheld task can be opened. Require fresh evidence for the exact machine, room, project, workspace, task, full history and pending notifications. Busy or unknown rooms wait. Use one deep link per unloaded task per pass and recheck for unchanged idle history. Reserve 225 seconds for planning and submission. The adapter rechecks without opening a room. Loss of readiness after a claim requires reconciliation.
- `Get-PrBoundDesktop` deliberately returns no session. A production binding requires an authenticated, already initialized connection to the correct Desktop instance. Supply bounded, correlated `exchange` and `verify_room` callbacks and independent room pins. See `RecipientObserver.ps1`. Neither a successful deep link nor a missing control socket proves an empty queue. No server or alternate channel is started.
- After acceptance, the owner uses the original receipt and `Get-ProjectRoomWork.ps1` to review one item. Defer an individual business problem in status history. Keep matching work protected. Follow [[Project Room Messaging Rule#Defer Individual Exceptions Across All Project Rooms]]. Dashboard copies a review request. Only the owning room can verify the actual instruction. A review note never resumes or dismisses work.

## Upgrade and recovery

1. On each machine, compare independently observed evidence with the reviewed predecessor. `upgrade.cjs` exports `compareUpgrade(review, observed)` for the disabled OA 0.4.16 predecessor only. The review supplies machine, release, candidate and candidate_sha256. Obtain every observed field independently, including release proof, CLI, destination holds, local journal, marker snapshot, disabled candidate and exact disabled rollback. Never substitute constants for live evidence.
2. Missing information, a different host or predecessor, and any drift require local review. A comparison grants no authority even on a match. WVE needs a separately prepared disabled transition to an isolated manager bundle. Its 55-second task cannot run this worker safely. Other machines need their own predecessor and exact rollback evidence.
3. Before a future authorized switch, reconcile mismatches by exact attempt and verify the local Desktop binding. Retain the owner, one nonoverlapping task, disabled predecessor evidence, both holds and all journals. Install side by side while disabled. Compare registered task XML, descriptor, limit, action, package, pins and evidence after selection. An uncertain write requires readback before another action. Scheduling and business processing need separate clearance.
4. Measure one supplied snapshot with `Measure-ProjectRoomProgress.ps1 -Records $records`. Report verified Completed messages separately from explicit business actions, pending work, deferred items, terminal exceptions and unknown evidence. Keep the cohort and cutoff constant for comparisons. An incomplete view cannot establish that the queue is clear.

## Focused offline checks

Run `node tools/pr-messaging/tests/test-release.cjs` and `node tools/pr-messaging/tests/test-upgrade.cjs`. On Windows the first parses the assembled payload in both Windows PowerShell and PowerShell 7. Run `Test-DispatchSelection.ps1`, `Test-RecipientReadiness.ps1`, `Test-RecipientObserver.ps1`, `Test-ProjectRoomDeferrals.ps1` and `Test-ProjectRoomProgress.ps1` under `tools/pr-messaging/tests` using the same two runtimes. The deferral test uses a disposable local fixture. Dashboard checks are in `Project Rooms/Dashboard/tools/tests/test-needs-wes.cjs`. No test requires a live pilot.
