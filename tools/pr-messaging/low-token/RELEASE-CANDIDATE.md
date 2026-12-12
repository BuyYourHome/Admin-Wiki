# Destination-scoped ConditionalClaim release candidate

Historical candidate 5576b851. Superseded locally by the versioned candidate described in [[RELEASE-0.4.14]]. The load-path gap described below applies to 0.4.13, not to the new packaged manager.

Candidate based on release 0.4.13 at ddcac37398175c8ea2c524d122ae7cbacff6f035. Local review only; no publication or deployment. Runtime version identifiers remain unchanged so this is a source candidate, not an installable independently versioned package. Assign a distinct release and verify installer source-version selection before eventual deployment; do not overwrite an installed 0.4.13 package.

The manager keeps its full fresh queue read inside the exclusive lock, then uses `-ieq` to select records for the target task before constructing the fresh hold index. This matches the existing PowerShell hashtable's case-insensitive task-ID keys. Target hash, duplicate-attempt, version/configuration, atomic write, timeouts and candidate ordering remain unchanged.

## Actual load and pin behavior

The hidden scheduled action runs the installed profile-local `Invoke-LowTokenWorker.ps1`. Its config pins the package SHA-256, adapter path/hash, canonical manager path/hash and CLI path/hash. `Get-LtPackageHash` covers top-level installed PS1/VBS files plus the adjacent installed Message-Integrity.ps1. The installer does not include Manager.Extensions.ps1 in its installed file list.

The live manager path is `C:\Codex\Wiki Files\tools\pr-messaging\Manage-ProjectRoomMessage.ps1`. Both the worker preflight and installed Invoke-ManagerCommand.ps1 compare only this top-level file with `manager_sha256`. During ConditionalClaim, that canonical manager dot-sources canonical `low-token\Common.ps1`, `low-token\Canary.Guards.ps1`, and `low-token\Manager.Extensions.ps1`; Common loads canonical Message-Integrity.ps1. These canonical dependency bytes are not bound by that top-level manager pin or by the installed package hash.

**Yes: an OFFICEASSIST pull changing only Manager.Extensions.ps1 can activate this code on the next claim without UpgradeLive**, provided the other preflights pass. A pull changing the pinned top-level manager instead fails ManagerReleaseMismatch until repinned. A missing CLI can separately prevent submission; it does not make a pull a safe staging boundary. This conclusion is from the actual source load chain, not a new inspection of OA runtime state.

## Guarded future rollout (not authorized by this candidate)

1. Keep this candidate isolated and unpublished. Keep OA paused at the upgrade decision; leave its scheduled worker alone now.
2. Before any future OA pull, obtain a coordinated maintenance window. Capture the scheduled action/XML, owner/generation, config hashes, pins, state/journal paths and hashes, existing package and all canonical manager dependencies. Do not copy or alter production queue records for testing.
3. Resolve the pull-time activation hazard first: either a separately reviewed dependency-bundle pin change or an explicitly authorized maintenance pause/drain covering every local consumer before canonical files change. Do not use git pull as staging on a running consumer. Do not stop an in-flight claim or retry a timeout; reconcile any uncertain attempt through canonical evidence first.
4. Allocate a distinct release directory; ensure UpgradeLive recognizes 0.4.13 as a source. Review and preserve owner generation, production state/journal, destination pins, SID, task identity, hidden launcher, Live mode and one-minute schedule. Keep mailbox/legacy automation policy unchanged.
5. Under normal OfficeAssistLogin, separately verify the CLI pin using the existing task action's exact ConfigPath: `Test-Path -LiteralPath $cfg.cli_path -PathType Leaf`, then `(Get-FileHash -LiteralPath $cfg.cli_path -Algorithm SHA256).Hash -ieq $cfg.cli_sha256`. A missing path is CliExecutableMissing; an existing changed file is CliReleaseMismatch. Do not copy another executable into that path or hand-edit the pin.
6. Review the currently registered executable through canonical installer/CliReview.ps1 `Get-LtReviewedCli` under the normal user. This verifies exact registered OpenAI package identity/path, manifest, signature, non-reparse executable, version behavior, and stable before/after SHA-256. CLI `--version` is not a queue submission. Only guarded UpgradeLive may refresh the runtime CLI path/hash. Failure here leaves upgrade blocked.
7. Only after separate rollout authorization, use canonical Install-LowTokenWorker.ps1 -Action UpgradeLive -ExpectedMachine OFFICEASSIST -DispatcherTaskId 01a09d84-a309-7591-a790-e770fcb53dee -LegacyAutomationId officeassist-morning-email-summary-and-instruction-monitor. Require LiveUpgraded and all captured invariants, correct distinct release and CLI pin. Verify a canonical-manager read and two natural ticks; inspect lock wait/hold, candidate evaluation, claims/submissions and exact receipts. Never infer invoice completion from TickComplete or CLI acknowledgment.

## Rollback

No rollback is executed now. The installer's `-Action Rollback` unregisters the worker/removes its owner after journal/attempt guards; it is not a previous-release restore and must not be used as a shortcut here. Restoring only the task action cannot roll back canonical manager dependencies.

For an authorized future recovery, first resolve any in-flight/uncertain claims without retrying. In the coordinated maintenance window restore the captured complete canonical manager dependency set and the previous reviewed installed package/config/action using a reviewed recovery procedure. Restore the matching top-level manager hash, package/adapter/CLI pins through a guarded installer, not manual pin edits. Preserve journals, markers, owner/generation and all queue history. If the old CLI is missing, review and repin the current registered executable through the guarded installer before resuming. Verify the restored hashes, task structure and natural ticks. If a guarded previous-package restore is unavailable, remain at the deployment gate; the current installer does not supply an automatic previous-release recovery action.

## Tests

Test-DestinationScopedClaim.ps1 runs all seven scenarios against 1,000 records (371 complex, 20 destinations). Optional -BaselineDirectory compares with a separately instrumented baseline copy. Development-manager timing instrumentation records lock wait/hold and hash counts only in isolated fixture execution. The legacy integrity/closure suite now generates synthetic snapshots and a disposable verifier with fixture-specific legacy constants, avoiding its previous production snapshot reads. No production constants are changed in canonical code.

Local fixture improvement is not proof that the production SMB timeout is fixed. No production queue, journal or pin is accessed by the candidate tests.

## Verified local results

Windows PowerShell `5.1.26100.10248`: **339 passed, 0 failed** across all eleven low-token test scripts plus the readiness notification suite: worker 69, serialized recovery/concurrency 42, integrity/closure 77, one-shot canary guards 34, diagnostics 8, enrollment 26, destination enrollment 19, installer CLI review 16, newest-first selection 3, obsolete rollback retirement 30, destination-scoped claim 7, readiness notification evidence 8.

All tests execute separate Windows PowerShell processes. Package review requires normal-user package access; the exact legacy closure fixture requires the normal Windows identity. Initial sandbox access/long-path failures were rerun outside that restriction. The retirement suite supplies OFFICEASSIST only as a process-local synthetic machine identity and restores it afterward. No production fixture snapshots are required.

The previous paired 1,000-record verification measured eligible total time 8.459 / 2.509 seconds, lock hold 8.421 / 2.470 seconds, and hash calls 373 / 20 (before / after). This RC's seven-scenario regression rerun measured eligible total 2.973 seconds, hold 2.925 seconds, 20 hash calls while the other suites were running. Every expected decision and target attempt count passed; the duplicate returned may_submit=false and retained one attempt. These measurements are local filesystem results, not OA SMB evidence.
