# Release 0.4.14 — pinned manager bundle

Local review revision of published candidate 9b050fac. Rollout remains paused. Retains destination-scoped ConditionalClaim with case-insensitive task-ID matching, full fresh in-lock queue read, target hash validation, atomic attempts, destination holds, ambiguous-submission protections, candidate order and existing time limits.

## Runtime package

The installer creates a new version directory rather than updating 0.4.13 in place. Existing 0.4.14 config makes UpgradeLive fail ReleaseAlreadyInstalled, avoiding overwrite of the active package. The installed worker config points to `releases\0.4.14\manager-bundle\Manage-ProjectRoomMessage.ps1`.

The complete executable dependency set for that manager is included with the same relative layout: Message-Integrity.ps1, low-token/Common.ps1, low-token/Canary.Guards.ps1, low-token/Manager.Extensions.ps1 and low-token/installer/CliReview.ps1. None of these loads code from the checkout. The bundle digest is SHA-256 over the ordered filenames and each file's SHA-256. Missing files and reparse points are rejected. Config pins manager_bundle_sha256 and the top-level manager SHA-256; the installed worker's package hash also includes the bundle digest.

The worker validates the bundle during preflight, before queue List or claim, and again before each manager call. Invoke-ManagerCommand validates the expected local bundle path and digest before executing it. The production adapter validates it before its final manager read. A missing/changed dependency fails closed. Installed config and package pins remain protected local runtime state; ordinary ticks never regenerate them.

On OFFICEASSIST, installation and restoration ignore PATH and require the exact normal-user registered Store package. The versioned worker includes CliReview.ps1 under its package hash. Immediately before a Live claim and again in the adapter before the permanent marker, it checks registration, Store origin, manifest, signature, exact package name, location and SHA-256 against the installed pin. Runtime checks do not execute codex --version. A blocked CLI check can leave a local planned journal entry without a central attempt.

OFFICEASSIST ConditionalClaim verifies the pinned config, registered Store package, manifest, signer and SHA-256 before waiting for the queue lock. It hashes the open executable with write and delete sharing denied and retains that handle through atomic publication. Under the lock, after fresh inventory and eligibility, the manager rechecks the config hash, owner, generation, queue, registration and exact approved path. The currently resolved file and retained handle must both match the original volume serial and 128-bit file ID. Missing proof, unsupported file identity, or a mismatch stops publication. locked_cli_check_ms measures only the final check. Test-LockedClaim exercises five real local Store checks and simulated changes on isolated queues.

The handle can delay servicing. Store registration and the queue write are separate operations. A Store change after the final lookup remains possible. The adapter independently verifies the CLI before submission. Confirm normal-user file identity API access and effective protection of the package directory, installer and bootstrap before rollout.

A nonzero adapter exit never proves non-submission. The worker preserves the failure evidence and holds the attempt as uncertain. Before NotDelivered the manager checks the exact pending record version, journal identity and pre-submission phase, marker inventory and last-cli-result.json under lock. A result showing submission, a negative result after invocation, unrelated or overwritten evidence, malformed data or unreadable files cannot authorize retry. An existing unrelated result can therefore require manual reconciliation. Only a consistent pre-submission journal and authoritative pending attempt with no contradictory evidence can support NotDelivered.

For planned or claimed recovery, any exact submission marker, unreadable marker inventory, submission evidence or inconsistent pending record blocks recovery. Preserve those files for reconciliation. With consistent evidence of no submission, the manager checks the authoritative version again under lock before recording NotDelivered. A changed record requires fresh reconciliation.

### Open limitations for re-review

The installer hashes the copied files. It has no independently authenticated release manifest against which to compare them. The launcher and worker bootstrap scripts, including Common.ps1 and its integrity helper, execute before the worker verifies its own package. The checks assume trusted installation media and protected local package/configuration files. Neither issue is resolved by this revision. The fixture does not establish OFFICEASSIST latency or real scheduler behavior.

The signed Codex executable remains a separate guard. UpgradeLive reviews its normal-user registered package identity, location, manifest, Authenticode signer, version behavior and stable hash via Get-LtReviewedCli. Its exact path and SHA-256 remain pinned independently. Adapter invocation continues to reject CliExecutableMissing and CliReleaseMismatch before submission. No binary is copied to an obsolete path and no pin is hand-edited.

After verified installation of 0.4.14, changes to executable code in the Git checkout cannot change this worker's loaded manager or dependencies. The manifest/client registration data remain intentionally live data subject to existing claim-time checks. This guarantee does not apply to another worker still running 0.4.13.

### Mandatory prerequisites before first rollout

* Obtain independent hashes for the reviewed commit through a trusted channel. Externally compare the source, installer, all copied worker and manager files and the configured pins against those references. Never use the installer-generated hash alone as proof of origin.
* Before executing any installer or worker code, independently verify its bootstrap chain, including launcher, PowerShell entry points, Common.ps1, integrity and CLI helpers. Verify the installed copies again before scheduling resumes.
* Check effective file and parent-directory permissions on source, release, configuration, journal and evidence paths. Prevent untrusted writes or replacement and verify the scheduled identity has only the access required. Any unverified prerequisite keeps rollout on HOLD.

## First OFFICEASSIST upgrade from 0.4.13 — future authorized maintenance only

1. Keep OFFICEASSIST paused at the upgrade step now. Do not run this sequence without separate rollout authorization. Do not change its task, pull its checkout, or stop a running tick during candidate preparation.
2. Before changing any active checkout file, capture the old scheduled action/XML, config/package hashes, CLI path/hash, manager and dependency bytes/hashes, owner/generation, destination pins and production state/journal paths. Keep existing journal and markers in place.
3. In the authorized maintenance window, disable new triggers for `BYH PR Messaging Worker - OFFICEASSIST`. Let every running instance finish. Do not call Stop-ScheduledTask or kill PowerShell. A disabled task is not necessarily idle: verify Task Scheduler registered-task GetInstances(0).Count is zero, and verify any child manager process is finished. Do not close SMB handles. If a manager is still active or evidence is uncertain, stop the rollout at this gate.
4. Reconcile every uncertain claim against the exact authoritative record, attempts, receipts and local journal/submission markers before resuming transport. Zero reported claims is not proof of zero central writes. Do not retry an uncertain message or modify attempts as a test. An unresolved condition blocks resumption.
5. Only after quiescence and reconciliation, update the active checkout to the separately approved published release commit. The old 0.4.13 worker must not run across this change: its canonical dependency files are unpinned and a pull can activate them immediately.
6. Under normal OfficeAssistLogin, record whether the separate old CLI pin exists and still matches. A missing old pin rules out resuming that package. Review the currently installed registered signed CLI with the guarded installer. If the current Store executable is missing or review fails, leave the upgrade blocked. Refresh a CLI pin only via guarded UpgradeLive.
7. Run canonical Install-LowTokenWorker.ps1 with `-Action UpgradeLive -ExpectedMachine OFFICEASSIST -DispatcherTaskId 01a09d84-a309-7591-a790-e770fcb53dee -LegacyAutomationId officeassist-morning-email-summary-and-instruction-monitor`. This version recognizes 0.4.13 as a source, preserves owner/generation/state/journal/pins and uses a new 0.4.14 directory. The installer disables new ticks and waits for registered running instances before switching only the task action. UpgradeLive never enables the task on success, failure, or old-action restoration. A wait-for-idle failure also leaves scheduling disabled. Successful output reports task_enabled=false and resume_requires_authorization=true.
8. While scheduling remains disabled, require LiveUpgraded, release 0.4.14, manager_path beneath the new version directory, correct bundle/package/manager/adapter hashes and independently reviewed CLI path/hash. Compare the captured owner generation, state/journal, destinations, task principal/identity, hidden launcher, Live mode and one-minute trigger configuration. Verify canonical queue access under the normal user and reconcile every uncertain claim. Scheduling resumption requires a separate explicit Wes authorization after this verification. Only then enable the existing task and observe two natural ticks. Do not force runs, create test production records or retry invoices. Successful empty ticks do not establish recipient delivery or business completion.

The previous candidate's failure handler re-enabled the old action; this defect is corrected. Every maintenance action update preserves the disabled task state, including restoration of the previous action. No enabled XML/task snapshot is re-registered. The old 0.4.13 action may still point at changed checkout dependencies, so it must remain disabled until verified recovery is complete. Keep the full pre-rollout code snapshot and all current evidence. See [[RECOVERY-0.4.14]].

## Verified-package restoration

For future bundle-based versions, `RestorePrevious -PreviousConfigPath <exact previous version's low-token\config.json>` validates the previous bundle, worker package, manager, adapter, CLI hash, current normal-user signed CLI review, identity/generation/state location and exact destination pins before switching only the task action. It waits for active task instances and revalidates the previous package immediately before switching. No owner, queue, journal or submission-marker reset occurs. Missing or changed previous dependencies/CLI block restoration. A failed switch restores the original action; no package is overwritten. Both success and failure leave scheduling disabled; a separate explicit authorization after verification is required to resume.

This action deliberately refuses an unbundled 0.4.13 config (PreviousPackageNotBundled). First-transition recovery to 0.4.13 therefore requires a separately reviewed maintenance recovery restoring the complete captured checkout dependency set plus the old package/config/action while new ticks remain prevented. Reconcile uncertainty and verify the old CLI before resuming. If those checks cannot pass, remain gated and repair forward. Do not use legacy `Rollback`, which removes the worker/owner, as a previous-package restore.

## Verification scope

Test-ManagerBundle uses isolated version directories and a synthetic queue. It tests checkout changes versus installed behavior, Live preflight rejection of every missing/changed bundled dependency with zero queue reads/claims/submissions, previous-package selection and successful reads after current-package damage, and rejection of a damaged previous bundle. It also executes the installer RestorePrevious block with mocked task APIs and verifies that only the task action switches to the verified previous package after the idle gate. No live Scheduled Task is switched by tests. Installer package/CLI and preservation guards are covered by the dispatcher suites.

Historical maintenance-fix verification for 3d29b933 only (not current release hashes), Windows PowerShell 5.1.26100.10248: **358 passed, 0 failed**. Totals: worker 69, serialized recovery/concurrency 42, integrity/closure 77, one-shot canary guards 34, diagnostics 8, enrollment 26, destination enrollment 19, installer/CLI 16, newest-first 3, obsolete retirement 30, destination-scoped claims 7, readiness evidence 8, manager-bundle/restoration 15, exact first-upgrade maintenance 4. The full suite ran against final unchanged executable and test files. Package SHA-256 at the start and end was 9de623d0475d5e4e6e5ba9402bb4edc84c010be7726277deb066fbfdbd057be6. Timings remain fixture-only evidence.

The exact-transition fixture materializes the actual 0.4.13 source from the local Git history and executes the current UpgradeLive block against synthetic runtime data and mocked Task Scheduler APIs. It captures every SetAction, Register, Enable, Disable and Start operation, including intermediate states. All six maintenance outcomes below had zero Enable/Register/Start calls, zero trigger windows, zero worker starts and zero replays. The first-upgrade tests retained identical record, journal, marker, old config and owner bytes; the old CLI was absent in every case. Success pins the reviewed current fixture CLI; failure does not pretend the missing old CLI is runnable.

| Path | Action updates | Scheduling afterward |
|---|---:|---|
| Upgrade success | 1 | Disabled |
| Failure during bundle installation after checkout change | 1 (old action) | Disabled |
| Failure after switching the action | 2 (new, then old) | Disabled |
| Failure waiting for idle | 0 | Disabled |
| RestorePrevious success | 1 | Disabled |
| RestorePrevious switch failure | 2 (failed switch, then old action) | Disabled |

No live Task Scheduler state or production queue was used in these tests. Scheduling resumption is deliberately outside UpgradeLive/RestorePrevious and requires separate explicit authorization after verification.

Local fixture improvements do not prove the production SMB timeout is fixed. No OFFICEASSIST action or production queue access is part of this release preparation.
