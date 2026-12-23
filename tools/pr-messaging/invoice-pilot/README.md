# Email Monitor to Invoice Entry pilot · 0.4.16-rc1

**Review only.** This scoped candidate uses the existing shared record transport.
It does not migrate to SQLite or enable the scheduler. No installer, live decision,
configuration, journal, invoice data, CLI binary or credentials ship with it.
The worker, manager, relay and adapter stop at entry. No production run is authorized.

## Sources and limits

- The protected dispatcher review tree at 9a70cca0fbe46718a99b995d8f913fafafd05882
  supplies the manager, integrity code, worker, CLI checks and three manifests.
  The main branch has different manager and integrity code. Compare those changes
  before approving any installed package. The historical source is not proof of
  installed identity. Building requires that Git object on WVE.
- The OFFICEASSIST Phase 1 and 2 reports identify a disabled task, missing
  production CLI, an unresolved planned claim and a separate submitted hold.
  The uncertain outcome remains unknown. The candidate does not close or replay
  either request or change the hold register.
- [[Project Room Messaging Rule]] governs acceptance. The only proposed exception
  covers one separately reviewed synthetic status with one attempt, no business
  action, an exact source and destination, and a maximum 30-minute window.
  Unrelated journal entries stay outside pilot recovery. A hold still prevents
  general dispatch. No automatic room activation or return notification is included.

## Build and test

From the repository root, run `node tools/pr-messaging/invoice-pilot/build.cjs`.
Each build writes a new ignored directory. Check the 17 file hashes in SHA256SUMS.
Package its contents outside the repository. ZIP metadata may differ between builds.

Run Test-Candidate.ps1 in a separate Windows PowerShell 5.1 process. It now builds
the Phase 6 review variant. It creates
fresh media and tests an isolated copy using the original fixture manager,
fake adapter and simulated CLI check. It substitutes fixture identity, mode and
pins only in scratch copies. It checks unbound refusal, manifest integrity,
wrong source, wrong target, invalid decision, expiration, normal acceptance,
processing, completion, interrupted submission, late acceptance, restart,
no duplicate submission, unchanged held evidence and late marker rejection.
The simulated recipient uses manager actions. No Desktop turn is exercised.

The independent reviewer should inspect Verify-Review.ps1 and verify its digest
before using it with -Zip (absolute path) and -ExpectedZipSha256 (supplied
separately). It reads the archive in memory without extracting or invoking it.
Expected inventory SHA-256 is
`47cdb854704e9e10783184791e76c4f9fb6a94a85c4250e4bb3d8b82284c2973`.

## Before a separately approved pilot

Reinspect the current signed CLI and file identity, disabled task, release,
canonical owner, manifests, held record and journal versions, retained prior CLI
result, marker inventory and both rooms. Reconcile pending notifications before
activation. Review the exact synthetic payload, unique dispatch ID and authorization.
A future bound build must independently pin those observations and its authorization,
test the protected manager and actual adapter boundary, verify rollback and receive
separate approval. Recheck the full package after any change. If the window expires
or a claim is uncertain, stop and reconcile without replay. Never edit the review
archive in place or install it as a replacement for 0.4.15.

## Phase 6 preparation

The default build reproduces Phase 5B. Use `node build.cjs --phase6` from
this directory for a separate guarded rehearsal tree. Its 17-file inventory
digest is `714050f9cda51ef1af837a96867701b5add766f83897f523788bcd96681e2dc6`.
The original review verifier intentionally rejects this different revision.
Neither build has permission to run against production.

`pilot-status.json` is a proposed immutable payload for review. The authorization
field models a future decision. No authority has been issued and no message
has been queued. Use the pilot_id as both message and dispatch ID. Its payload
digest is `e45dc0cad9a0da6f81ebcc569fd7892422f26ca93f9d71003e104e85a4ef420a`.
Keep the verified historical manager for the locked claim proof and reserved
transport checks absent from main. Exclude general administrative actions,
including main's newer synthetic retirement action, from this private manager.
Recipient operations continue through the canonical manager.

On OA, inspect the complete Inspect-Phase6.ps1 first. Use a normal Windows
PowerShell 5.1 process. The script checks the disabled task and local metadata,
including file identity through the Windows file information API. Return the
compact result only. It never probes CLI behavior. There is no approval implied
by a matching signature. Separately verify exact CLI version output before any
installation decision. Compare the OA evidence with the WVE 5.1 record digest,
the protected source package and current registry before binding.

Test-Phase6Boundary.ps1 exercises the manager allowlist, simulated task states
and a disposable side-by-side rollback. The proposed installation stages a
separate fresh directory with no task action switch. Require disabled state,
no worker or adapter activity, exclusive maintenance and worker locks, trusted
paths and verified source and candidate inventories. Refuse existing targets.
Stop disabled on any discrepancy. On rollback retain the failed candidate and
quarantine it only after confirming no running instances. Keep the old action
disabled. Never restore stale journal, marker or queue bytes over newer evidence.
Reconcile any attempted submission before a further decision. The missing old
CLI means rollback restores a disabled baseline only. No live rollback, task
registration, protected installer or real CLI submission was tested.

## Phase 6E installation rehearsal

From this directory run `node build-phase6e.cjs <fresh-absolute-directory>`
outside Git. The builder reads the protected revision and checks the Phase 6
inventory. Use Windows PowerShell 5.1 to run
`.\Test-Phase6E.ps1 -Candidate <directory>` on WVE. It uses temporary locks,
simulated scheduler and process observations, a reconstructed 0.4.15 tree and
the complete guarded candidate. Retain interrupted staging for inspection.
Rollback moves the exact candidate to a fresh quarantine sibling. A changed
tree or active worker must stop rollback. Preserve new journal evidence.

`Stage-Phase6E.ps1 -Action Verify` checks the media. `-Action Inspect` also
reads OFFICEASSIST's current evidence, registered CLI, disabled task, running
processes, lock paths and expected 18 installed files including three manifests.
The baseline compares raw Git bytes and Phase 6 manifest bytes. Investigate
any mismatch before proceeding. Inspection neither acquires production locks
nor proves effective permissions, complete marker contents or pending chat
state. Stage and Rollback refuse outside the test harness. No production
configuration, deployment grant or live entry point is included.

## Phase 6G disabled installation

Build on WVE with PowerShell 7 using `Build-Phase6G.ps1 -OutputDirectory`
and a fresh absolute path outside Git. Run `Test-Phase6G.ps1 -OutputDirectory`
against that output in Windows PowerShell 5.1. The tests exercise the packaged
file transaction on disposable directories with simulated host evidence and
permissions. They do not establish that OA has the required access.

Keep the standalone verifier outside the ZIP. Compare its hash with the
independently supplied value before use. Run `Verify-Phase6G.ps1` with
`-Zip`, `-ExpectedZipHash` and `-ExpectedInstallerHash`. Verify again after
extraction into a fresh local profile folder. Inspect the scripts before use.
Run only `Install-Phase6G.ps1 -Operation Preflight` for read-only review on
OFFICEASSIST. Preserve its task XML and marker snapshot digest. Inspect any
discrepancy without weakening the checks or changing permissions.

Installation requires separate explicit approval in the owning workflow for
the exact package, operation and preflight digest. The decision parameter is
an operator acknowledgment, not independent proof of authorization. Check the
installer digest externally. Keep the source and both locks in place.
The installer publishes the 17 guarded files and their inventory beside
0.4.15. It cannot grant a live pilot, change the registered action or enable
scheduling. A future live build needs separate review and authorization.

If interrupted, preserve the source, pending and published directories.
Inspect the actual state before any further action. After publication a
failed check leaves the new tree in place for review. Separately approved
quarantine requires an exact intact tree, the original snapshot and quiet
disabled state. It moves only the new directory to a unique sibling. Never
restore older journal, marker or queue data. If evidence differs, stop for
reconciliation. The original disabled worker still has a missing CLI pin.

## Phase 6J single synthetic status

The Phase 6I report establishes a guarded side-by-side installation. Leave
both installed trees, production state, holds and the disabled task intact.
Build with `node build-phase6j.cjs <fresh-local-output-directory>` on WVE.
Keep the package and scratch evidence outside tracked files. Compare the
inventory digest over a separate channel. Run Test-Phase6J.ps1 with Package
and ExpectedInventory in a fresh Windows PowerShell 5.1 process on WVE.
It exercises local fixture records and a simulated CLI. It cannot verify
the OA host, live network share, Desktop activation or recipient behavior.

On OFFICEASSIST review all files before using Invoke-Phase6J.ps1. Verify
checks package integrity. Preflight additionally checks the installed
baseline, protected paths, snapshot and absence of the one-use target.
Check both Desktop identities and idle states separately before any send.
Neither check grants permission to execute. Keep the recipient unloaded
if found unloaded and report that condition for a separate decision.

Only after explicit live approval may WVE use New-Phase6JStatus.ps1 once.
It creates a synthetic record attributed to Email Monitor, independent of
the heartbeat. Never use an invoice or a backlog record as the test.
The returned start and decision digest bind the OA execution. Start within
five minutes. Bound entry points expire after thirty minutes. These checks
are operational controls, not signatures or proof of human authorization.
The one-use worker takes both locks and uses private copies of journal,
markers and previous CLI output. Its central record and notification are
real. Require one matching accepted receipt and a completed synthetic
result with no business action. Preserve the private submitted entry for
WVE reconciliation even on success. On drift, timeout or interruption
inspect central and local evidence before further decisions. Never rerun,
clear a hold, switch the task or drain the queue as part of this pilot.

## Phase 6N timeout investigation

Phase 6M reports a timeout of the outer adapter process with a pending
central attempt, no acknowledgment and no retained marker. The previous
worker counted a submission before starting the adapter. Preserve that
uncertainty. Do not replay the attempt or rebind the expired package.

Measure-Phase6N.ps1 is the only file for transfer. Review and verify it
separately. Run once from a separate local directory under the normal
OFFICEASSIST account using Windows PowerShell 5.1. Keep K6-d639f51a and
the private pilot evidence intact. It loads three pinned review libraries,
uses static CLI inspection, and reads the two held records and the synthetic
record directly. It checks the disabled task and late evidence at both ends.
Return timing JSON only. A changed baseline requires reconciliation.

The measured interval approximates verification costs. It excludes process
startup, manager invocation overhead, live claim checks, marker creation
and submission. Two extra reads of the synthetic record for drift detection
are outside the interval. Compare with the 20-second outer limit allowing
for the full 10-second CLI wait and remaining tick budget. Do not set a
production timeout from a single sample or from WVE fixture timings.

For development, use build-phase6j.cjs with a fresh external output path
and --phase6n-fixture. Run Test-Phase6J.ps1 separately with that Package,
ExpectedInventory and each Scenario (Profile and Timeout). The latter
injects a wrapper timeout and exercises Test-Phase6N.ps1 against disposable
records with mocked host checks. The experimental worker counts adapter
attempts separately from validated queue acknowledgments. Neither proves
delivery. Its faster journal scans preserve duplicate detection, and each
fresh hold snapshot still passes validation. The installed worker and
default Phase 6J build remain unchanged.

## Phase 6O isolated worker

Use `node build-phase6j.cjs <fresh-external-directory> --phase6o-fixture`
for local tests only. Use the resulting directory and printed manifest
as Package and ExpectedInventory for Test-Phase6J.ps1 in separate Windows
PowerShell 5.1 processes. Do not distribute this fixture as an upgrade.
It inherits synthetic identifiers from 6J in an isolated local queue.
The real 6L attempt remains uncertain and must never be replayed.

Phase 6M measured 67.668 seconds before the claim and 58.372 seconds
inside it. Phase 6N measured about 26 seconds for a partial verification
path on OA. These are individual observations. The experimental worker
allows 300 seconds per tick and uses the shorter of the remaining tick
and authorization window. Reserve 225 seconds before planning and 215
immediately before the manager claim (120 claim, 25 intervening checks,
60 adapter including the 10-second CLI limit, 10 finalization). A late
deferral closes only an unsubmitted local plan before any manager claim.
After a successful claim, fewer than 70 seconds remaining requires
reconciliation without adapter launch. These are admission thresholds,
not guarantees for disk, process termination or network latency.

Each adapter hold pass checks scope on entry and queries the disabled
task during peer verification. A third task check immediately precedes
marker creation. Keep the initial executable hash and locked Store,
signature and identity checks through submission. The unlocked duplicate
Store check is omitted. Count attempts separately from acknowledged
submissions. A missing or malformed acknowledgment requires reconciliation.

Run Deferred, LateClaim, OuterTimeout, Malformed, TaskDrift, Slow and
Backlog scenarios. Slow inserts a 26-second wait in the child process.
OuterTimeout injects the wrapper response. Backlog uses 306 central
fixtures and 10,352 closed entries, selecting a single synthetic record.
It tests isolation and duplicate prevention, not production throughput.
Host, CLI, scheduler and shared storage behavior still require separate
validation before deployment.

## Phase 6P read-only comparison

Run `node build-phase6p.cjs <phase-6o-fixture-directory> <fresh-output-directory>`
on WVE. The builder checks the Phase 6N source and Phase 6O Common
fingerprints and emits only Measure-Phase6P.ps1. Package that single file.
Exercise the extracted copy using the Phase 6O OuterTimeout scenario with
`-Diagnostic` set to its absolute path. Local tests use fake host checks,
a local queue and a synthetic journal. Never transfer the test worker.

On OFFICEASSIST verify the ZIP and script fingerprints, inspect the source
and run the diagnostic once under the same account and PowerShell 5.1
conditions as Phase 6N. It reads the preserved K6 libraries and private
state, both held records and the pending synthetic record. It checks for
drift before, between and after samples. Stop on drift without replay.

The original sequence runs first, then the revised sequence. Compare
verification durations separately from the larger timeout. Each margin
subtracts the full 10-second CLI allowance and measured duration from its
outer limit. Process startup, manager overhead, publication and live
submission remain unmeasured. Warm caches can favor the second sample.
The five baseline task checks differ from the partial Phase 6N profile.
Do not infer production readiness or resolve the uncertain attempt from
these timings.

## Phase 6T single-message candidate

Phase 6S retired the prior ambiguous synthetic attempt without a receipt or
business result. Preserve the prior pilot and both business holds. This
candidate uses the separate, previously unqueued Phase 6Q draft. The ZIP
contains a pending proposal. It cannot publish a central request.

Build on WVE with `node build-phase6j.cjs <fresh-external-directory> --phase6t`.
The 17 installed review files stay unchanged. Only the private copy uses
the 300-second tick, 60-second adapter and 10-second CLI budgets. The
adapter checks for at least 15 seconds remaining before marking a submission.
The private manager allows inventory, scoped reads and the exact conditional
claim. It cannot reconcile an uncertain submission. Preserve all evidence
on error. Never repeat a launch, even if the submission count is zero.

In separate Windows PowerShell 5.1 processes run Test-Phase6J.ps1 with
`-Phase6T -Package <directory> -ExpectedInventory <manifest digest>` and
each Scenario of Slow, Backlog, Deadline, Deferred, LateClaim, OuterTimeout,
Malformed and TaskDrift. These are disposable local simulations. Backlog
includes an administratively retired record and sends only the new fixture.
Use the actual generated private budget in the tests. Verify both template
and media guards, the archived hashes and syntax after extraction.

On WVE, New-Phase6TStatus.ps1 defaults to Inspect. Supply Package and
ExpectedInventory. It checks the retired record, Capital One evidence,
live owner, destination conflicts and duplicate IDs without writing the
queue. Use Windows PowerShell 5.1 for the established record serialization.
The inventory describes only central records. It cannot clear a local hold
or establish the absence of pending Desktop notifications.

On OFFICEASSIST verify the ZIP, all 45 files and script sources independently.
Use Invoke-Phase6T.ps1 with Operation Preflight and the verified inventory.
It checks the local baseline, prior private evidence, marker copies and
absence of the new pilot directory. Observe both chats passively. Leave
an unloaded recipient untouched and report its state for review.

Publication and execution require separate explicit live authorization,
fresh OA evidence and both chats idle. After approval only, use the exact
Publish operation on WVE and bind one Execute operation on OFFICEASSIST
to the returned start and decision digest. The existing five-minute start
and thirty-minute expiration limits apply. Require a matching marker, CLI
result, durable receipt, processing event and completed no-action result.
Keep the scheduled task disabled. No batch, invoice or backlog work is
authorized by preparation.

## Phase 6X offline confirmation tests

Phase 6W verified delivery and completion of the one Phase 6V test even
though its launcher could not read the central record immediately after
submission. The reason for the access denial remains unknown. Preserve the
private journal and never republish or replay that test.

The offline launcher checks the queue acknowledgment, marker and CLI result
before entering the confirmation loop. Only the read of that message's
central JSON file can retry. Access denied, sharing violation and lock
violation share three retries across the entire check, after 1, 2 and 4
seconds. A valid intermediate record keeps the normal two-second poll
interval. The original 120-second window covers both kinds of wait. A
synchronous Windows read can finish late. The loop rejects late results
and starts no more reads after the deadline.

Each valid snapshot must match the same message, payload, destination,
attempt and lifecycle. Preserve observed receipt and event history across
polls. Compare timestamp precision by UTC instant without changing the
record used for receipt or result fingerprints. A missing record, invalid
JSON, conflicting evidence or other read error stops the check immediately.
If confirmation fails, reconcile the original attempt read-only. Never
repeat a claim, launch or submission to obtain a receipt.

Build a disposable tree on WVE from this directory with
`node build-phase6j.cjs <fresh-external-directory> --phase6x-fixture`.
Use the reported manifest SHA-256 for `ExpectedInventory`. In a fresh
Windows PowerShell 5.1 process per scenario, run
`./Test-Phase6J.ps1 -Phase6X -Scenario Backlog -Package <directory> -ExpectedInventory <digest>`.
Repeat for Slow, Deadline, Deferred, LateClaim, OuterTimeout, Malformed
and TaskDrift. Backlog and Slow exercise the confirmation function against
local manager records, a real Windows file lock and simulated failures.
They compare all local fixture file hashes before and after readback.
The other scenarios check that earlier failures still stop the worker.

The fixture launcher permits only Verify. Preflight and Execute are
blocked. The harness uses local scratch paths and a simulated CLI. The
original Phase 6T build remains unchanged. No live pilot, installation,
schedule change or release of a business hold is authorized here.

## Phase 6Y independent local preflight

The new proposal is `test-em-invoice-867cd6f047c34273a54e294bf9d9da38`.
The Phase 6T and 6V identifiers refer to the same completed test. Leave
its private journal submitted and preserve the earlier retired attempt.
Use the two builds below in separate fresh directories outside the wiki.

* Build the local simulation with `node build-phase6j.cjs <fixture> --phase6y-fixture`.
  Run the eight Phase 6X scenarios with `-Phase6Y`, the fixture directory
  and its own manifest digest. Never send the simulation tree to OA.
* Build the OA review tree with `node build-phase6j.cjs <review> --phase6y`.
  Only this tree belongs in the ZIP. It contains the reviewed Phase 6X
  reader, a pending status draft, guarded templates and a launcher with
  only Verify and Preflight. It omits the binding functions and live path.
  Archive the 46 files at the root with their relative paths intact.

Use Windows PowerShell 5.1 on WVE. Test the extracted review tree with
`Test-Phase6Y.ps1 -Package <extracted> -ExpectedInventory <review digest>`.
The evidence tests use simulated local files. Run `Inspect-Phase6Y.ps1`
with those same arguments for a separate read-only check of the WVE
owner, prior retirement, prior completion, held record, candidate identity
and central destination conflicts. This check has no publish operation.

On OA independently verify the ZIP and every extracted file. Inspect
the scripts before running `Invoke-Phase6Y.ps1 -Operation Preflight` once
with the expected review inventory. Check the unchanged installed
baseline, disabled task, original 36 markers, both prior private pilots
and absence of `pilot-867cd6f0`. Return the four private Phase 6V file
digests for future comparison. They are distinct from the four central
Phase 6W digests. Report both chats' states passively. Stop for review
without activation, submission, a new pilot directory or changes to holds.

## Phase 6Z one-use status check

Use the verified Phase 6Y review directory unchanged. Package
`Invoke-Phase6Z.ps1` separately using UTF-8 without a BOM, LF endings and
the source's final newline. The only other ZIP entry is `PACKAGE.sha256`,
one line with the lowercase SHA-256 of the script, two spaces, its filename
and LF. The WVE publisher pins both inventories. Keep packages outside Git.

On WVE run the eight Phase 6X scenarios with Windows PowerShell 5.1 and
`Test-Phase6J.ps1 -Phase6Y -Package <verified Y> -ExpectedInventory <Y digest> -Phase6Z <verified Z> -ExpectedLauncherInventory <Z digest> -Scenario <case>`.
The tests use local copies, a local queue and a simulated CLI. For the
read-only central check use `New-Phase6ZStatus.ps1 -Operation Inspect`
with the same packages and digests, using `-LauncherPackage` for Z.

Before publication, OFFICEASSIST must independently verify the new ZIP,
review the launcher, run its local `Preflight` once and passively confirm
that the original Email Monitor and Invoice Entry chats are idle. Preserve
the disabled task, both holds, the prior retirement, completed pilot and
all local evidence. Stop on drift. Never activate a chat under this grant.

Only the separately authorized single synthetic status is eligible.
The WVE operator attests to the fresh OA report before publication.
The WVE start and decision hash bind one OA launch to that queued record.
Recheck both chats immediately before launch. The five-minute start limit
also applies immediately before worker entry. The private binding expires
after 30 minutes. Preserve the private directory even on failure.

After one confirmed submission the reader polls for up to 120 seconds,
allowing at most three transient read recoveries within that window.
Verify the exact delivered attempt and completed synthetic result, then
compare the receipt and result fingerprints with WVE. On uncertainty,
reconcile the same ID read-only. Never republish, resubmit or process
business work as part of this test.
