# Low-token dispatcher releases

## Local release candidate 0.4.14 — pinned manager bundle (2026-12-12)

See [[RELEASE-0.4.14]] for the verified manager bundle, destination-scoped claim optimization, separate CLI pin, guarded first transition from 0.4.13, and RestorePrevious constraints. This candidate is local only; no live machine has been upgraded. A 0.4.13 worker must be quiescent before its active checkout changes.

## Controlled release 0.4.13 — guarded Store CLI discovery fallback (2026-11-17)

Release `0.4.13` retains release `0.4.12` newest-first selection, bounded historical-integrity cache, and atomic fresh validation. It corrects `UpgradeLive` for a registered Microsoft Store Codex package whose normal-user PowerShell session does not expose `codex.exe` through `Get-Command`. The fallback accepts only one exact normal-user `OpenAI.Codex` AppX registration and derives only its exact `app\resources\codex.exe`; the existing package identity, manifest, Authenticode signer, executable behavior, non-reparse, and stable before/after SHA-256 checks remain mandatory.

The release preserves owner generation, state, journal, task identity, hidden launcher, one-minute schedule, destination pins, acceptance-based hold release, unresolved-submission holds, permanent markers, and duplicate protection. It creates no queue record and authorizes no business action.

## Controlled release 0.4.11 — Medicare validation enrollment (2026-11-01)

### Guarded Microsoft Store CLI preflight amendment (2026-11-17)

`UpgradeLive` accepts the normal user's currently registered Microsoft Store Codex CLI only when every exact guard passes: package name `OpenAI.Codex`, family `OpenAI.Codex_2p2nqsd0c76g0`, Store publisher identity `CN=50BDFD77-8903-4850-9FFE-6E8522F64D5B`, x64 architecture, matching AppX manifest, exact package-root-relative path `app\resources\codex.exe`, a valid `OpenAI OpCo, LLC` Authenticode signature, a non-reparse executable, stable before/after SHA-256, and successful `codex-cli <version>` behavior. No other `WindowsApps` executable is trusted. The existing reviewed `%LOCALAPPDATA%\OpenAI\Codex\bin\<build>\codex.exe` path remains supported.

CLI review occurs under the installed worker SID before the scheduled task is disabled or package files are replaced. A failed preflight leaves the existing task and runtime pin unchanged. Release `0.4.13` is the reviewed target for OFFICEASSIST; OA must not install the incomplete attempted `0.4.9` target merely because that was the first repair attempt.

Release `0.4.11` adds exactly one reviewed WESSTUDIO validation endpoint to `EnrollValidationDestination`: Medicare task `01a198bd-6bd0-7013-bd02-2b26a715e552`, skill `medicare`, manifest `medicare.json`. Codex Environment, Smart House, and House Render remain supported; every other endpoint remains rejected.

The existing guarded enrollment contract is unchanged. Medicare requires one exact WESSTUDIO client registration, a schema-2 manifest that remains `dispatchable: false` and names one exact `validation_ready` message, and one pristine remote-source synthetic with a one-attempt budget and explicit no-business-action flags. Config, manifest, payload, owner-generation, package, manager, adapter, reviewed CLI, scheduled action, journal, and registration guards all remain mandatory. Enrollment appends one exact pin while preserving existing pin order, owner generation, state, journal, hidden launcher, Live mode, one-minute schedule, message records, and repeat-idempotence evidence.

Upgrade the existing WESSTUDIO worker through guarded `UpgradeLive` before enrollment so the installed release and reviewed normal-user CLI pin are current. Do not force a tick or notify Medicare manually. A natural worker tick must discover the exact synthetic and the Medicare recipient must author `Accepted`, `Processing`, and `Completed` before Create PR may set `dispatchable: true`.

## Controlled release 0.4.10 — House Render validation enrollment (2026-10-26)

Release `0.4.10` adds exactly one reviewed WESSTUDIO validation endpoint to `EnrollValidationDestination`: House Render task `01a178f1-8292-7aa3-863d-f6de8a3c44f7`, skill `house-render`, manifest `house-render.json`. Codex Environment and Smart House remain supported; every other endpoint remains rejected.

The existing guarded enrollment contract is unchanged. House Render must have one exact WESSTUDIO client registration, a schema-2 manifest that remains `dispatchable: false` and names one exact `validation_ready` message, and one pristine remote-source synthetic with a one-attempt budget and explicit no-business-action flags. Config, manifest, payload, owner-generation, package, manager, adapter, CLI, schedule, journal, and registration guards all remain mandatory. Enrollment retains the worker lock, flushed evidence, atomic replacement, existing pin order, repeat idempotence, and production rejection.

Upgrade the existing WESSTUDIO worker through guarded `UpgradeLive` before enrollment so the installed release and reviewed normal-user CLI pin are current. Do not force a tick. The exact synthetic must be discovered by a natural tick and reach recipient-authored `Accepted`, `Processing`, and `Completed` before Create PR may set House Render `dispatchable: true`.

## Controlled release 0.4.9 — UTF-8 record recovery (2026-10-23)

Release `0.4.9` corrects the canonical manager's Windows PowerShell 5.1 record read. Queue records are UTF-8 JSON, including BOM-less records written by another supported runtime. `Read-Record` now supplies `-Encoding UTF8`; it does not rewrite the stored file, payload, hash, receipt, result, attempt history, or lifecycle.

The verified recovery case is an existing terminal record plus a retained `planned` journal entry with no central attempt, submission evidence, or marker. After the exact UTF-8 identity and immutable hash verify, the worker keeps the journal entry and closes it as `NotClaimed`. The terminal central record remains byte-for-byte unchanged and cannot enter candidate claim or submission. No retry, replacement record, manual journal deletion, integrity exception, or business action is permitted.

Per-tick health retains the bounded phase, manager-call, hash, and checkpoint diagnostics and adds `claim_attempts`, `failure_before_claim`, and `failure_phase`. These fields make a journal or integrity failure before `ConditionalClaim` explicit without logging payloads, command output, or secrets. The maximum production tick remains 180 seconds; List remains bounded to 60 seconds and mutation calls to 120 seconds, each capped by the remaining tick budget.

Use guarded `UpgradeLive` for an existing live machine. It preserves owner generation, state directory, journal, task identity, hidden launcher, Live mode, one-minute schedule, destination pins, central records, receipts, and results while reviewing the currently installed normal-user `codex.exe` path and SHA-256. Do not force a tick. Verify two natural ticks reach candidate evaluation and report zero or truthful claim/submission counts.

## Controlled release 0.4.8 — reconciled enrollment (2026-10-09)

`Install-LowTokenWorker.ps1 -Action EnrollValidationDestination` is restricted to two exact WESSTUDIO endpoints, both under dispatcher `01a06337-1b59-7dc2-9586-6660eb7b5da7`: Codex Environment task `019f84d0-78d4-7013-8c07-42c01f961be1` and Smart House task `01a14585-ffe6-7850-8db1-efcdd58e7071`. It is not a WES-VIDEOEDITOR enrollment action or a general destination editor.

Required inputs are `ExpectedConfigSha256`, `ExpectedOwnerGeneration`, `ExpectedManifestSha256`, `ExpectedValidationPayloadHash`, and `ValidationMessageId`, plus the exact `ExpectedMachine`, `DispatcherTaskId`, `DestinationProjectRoom`, and `DestinationTaskId`. Capture fresh guards only after reconciling the original request and any existing validation record through the canonical manager. Never invent a remote source machine or create a second validation as a retry.

The action verifies the Live identity/owner, existing client registration, schema-2 non-dispatchable `validation_ready` manifest, exact synthetic ID/hash, distinct approved source machine, zero prior attempts, one-attempt budget, current reviewed CLI and package/manager/adapter pins, and exact enabled scheduled action. It uses the existing `worker.lock`; `WorkerAlreadyRunning` means no enrollment occurred. Wait for normal completion and reconcile before another installer invocation; this grants no message retry authority.

For Smart House, Create PR must first record one cross-machine synthetic validation message and its exact hash in the Smart House manifest, then change only that manifest's readiness to `validation_ready` while keeping `dispatchable: false`. The message must come from OFFICEASSIST or WES-VIDEOEDITOR and authorize no business action. Only then may the guarded enrollment action run on WESSTUDIO. Code publication alone does not enroll or promote the destination.

Only one destination entry is appended. Existing config fields, destination order, owner mode/generation, task identity, triggers, settings, journal and central records remain untouched. A flushed prepared receipt and an atomic local `File.Replace` before-image are retained under the profile-local production `enrollments` folder. A repeat using the original guards proves the current config is exactly the additive transformation of its hash-verified before-image and returns `AlreadyEnrolled` without writing or resubmitting. Unexpected state fails closed. Failed writes retain evidence; never remove the new pin, restore the before-image, or reset an attempt while submission is unresolved.

The helper is installer-only, in `installer\Enrollment.ps1`; it is not installed into or loaded by worker ticks. The owner-published `0.4.8` worker and adapter must first be installed with guarded `UpgradeLive`. Enrollment then changes only the destination configuration. A tick that read the prior config before acquiring the lock may finish with the prior pin set; the next natural tick sees the new pin. No existing pin is removed, and no tick is forced.

Enrollment does not promote readiness. Existing worker and atomic-manager gates admit only the manifest-authorized synthetic record while `validation_ready`; other synthetic IDs and production messages remain ineligible. Wait for the natural WESSTUDIO tick and the exact recipient's Accepted/Processing/Completed lifecycle, then use the Create PR readiness promotion procedure. Do not manually notify, accept, process, complete, or retry the recipient record.

Run isolated tests with Windows PowerShell 5.1:

```powershell
& 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -NoProfile -ExecutionPolicy Bypass -File 'C:\Codex\Wiki Files\tools\pr-messaging\low-token\tests\Test-Enrollment.ps1'
```

The merge retains the owner's `0.4.8` release and parameter interface, uses its pure eligibility validator, and replaces schedule toggling/rollback with the required lock and atomic evidence-preserving application. Also run `tests\Test-DestinationEnrollment.ps1` for owner-validator coverage.

Tests preserve temporary evidence and use only fixture queues, files, fake scheduled-task evidence, and hidden child processes. They do not call the real Codex CLI or mutate production configuration. A passing fixture suite is not unattended delivery or overall system recovery.

## Controlled release 0.4.7

Release `0.4.7` implements acceptance-based notification release without changing business-processing state:

- A canonical `Accepted` or `Processing` record releases its destination notification hold only after the immutable hash, message ID, dispatch ID, destination task, destination machine, receipt timestamp, and either the new receipt binding fields or the exact legacy `Accepted` event are verified.
- The worker reconciles the attempt as `Delivered` and closes, but never deletes, its journal entry. It leaves the central record, receipt, events, attempts, result, and unfinished business-work state intact.
- Missing, invalid, mismatched, ambiguous, or conflicting evidence remains a destination hold. A submitted or ambiguous attempt is never resubmitted.
- `ConditionalClaim` repeats the same destination predicate over a freshly reread inventory inside the canonical queue lock, so concurrent workers still produce at most one claim and submission.
- New canonical receipts carry their message ID, dispatch ID, and payload hash explicitly. Legacy receipts remain eligible only when their containing record and exact destination-authored `Accepted` event verify the same acceptance.
- `UpgradeLive` accepts `0.4.6` and preserves owner generation, production state, journal, task identity, hidden launcher, schedule, Live mode, destination pins, attempts, receipts, results, and central records.

## Controlled release 0.4.6

### Scheduled phase diagnostics (2026-09-28)

Guarded `UpgradeLive` refreshes the release-pinned diagnostic build without changing schedule, time bounds, priority, identity, or delivery rules. Health includes preflight, List, journal reconciliation, candidate evaluation, manager-call durations, hash-check counts/time, process identity/priority, and the elapsed/remaining budget immediately before the claim gate. Phase and candidate checkpoints preserve progress during a long or interrupted tick. Timings are inclusive; manager-call durations inside a phase must not be added again.

Failed preflight writes only a separate `preflight-health.json` at the fixed local transport directory (or validated isolated fixture state directory), never an untrusted configuration path or another worker's lock-protected health. Diagnostics contain counts/timings and safe error codes plus an error digest, not payloads or command output. `Test-WorkerDiagnostics.ps1` covers successful phases, preflight failure preservation, and failure recovery without duplicate submission.

Natural diagnostic ticks identified repeated immutable verification as the dominant candidate cost. Candidate evaluation now reuses evidence only under a digest of the complete unchanged inventory record, discarding it before ConditionalClaim and at tick exit. Changed payload, hash, state, receipt, or attempts miss that cache. The atomic manager separately rereads state and owner under the queue lock, verifies target hash/version, then creates and destroys its own cache for that locked inventory; worker evidence is never passed in. There is no persistent cache or reuse across ticks. Identical canonical and legacy-date representations share their already-calculated hashes; different representations retain all compatibility checks. Health reports requested checks, actual calculations, and cache hits.

The JSON escape verifier processes unchanged literal text in runs instead of invoking a PowerShell callback per character. Escape sequences and the five HTML-sensitive characters remain separate atomic tokens; canonical bytes and accepted hashes are unchanged. This avoids interpreter overhead without relaxing integrity validation or changing execution budgets.

### Exact obsolete Doc Scan rollback retirement

`AdministrativeRetireObsoleteRollback` is restricted to `prmsg-doc-scan-rollback-review-20260824-001`, its fixed immutable digest, obsolete Doc Scan destination, original Queued state, and three exact completed attempts (one ambiguous, two NotDelivered). It is separate from `AdministrativeCloseExhaustedAmbiguous`; that guard is unchanged.

Only the current OFFICEASSIST Live owner `low-token-officeassist`, generation `0.4.0`, dispatcher task `01a09d84-a309-7591-a790-e770fcb53dee`, matching Windows SID, and the exact September 25 Wes cancellation reference may retire it. The caller must retrieve a fresh record and supply `ExpectedHash` and `ExpectedRecordVersion`. Recipient activity, pending/incomplete attempts, identity drift, and version conflicts fail closed.

The operation appends `ObsoleteRollbackRetired` administrative evidence and one event without changing payload, stored hash, state, or attempts. Delivery remains unresolved; neither delivery nor business completion is claimed. The canonical manager rejects subsequent dispatch and recipient mutation actions; worker eligibility recognizes retirement. Repeated retirement calls also reject rather than rewriting evidence. Publish reviewed changes and use the existing `UpgradeLive` procedure to refresh the manager/package pins before applying retirement. Do not hand-edit runtime pins or records.

`tests\Test-ObsoleteRollbackRetirement.ps1` exercises the canonical manager in a marked temporary fixture queue. Its isolated source copy substitutes only the hardcoded digest for a synthetic fixture digest; production exposes no fixture override. It tests evidence preservation, dispatch/late-processing rejection, and authority, identity, hash, version, attempt, and recipient-activity failures.

Release `0.4.6` preserves all `0.4.5` transport controls and corrects the versioned Codex CLI pin during guarded in-place upgrades:

- `UpgradeLive` resolves `codex.exe` under the normal user's local Codex `bin` directory, rejects unreviewed locations and reparse points, and pins the current absolute path and SHA-256.
- The worker still never discovers or trusts a replacement CLI during an ordinary tick. A Codex application update therefore fails closed until a guarded upgrade reviews and pins the replacement executable.
- A missing pinned executable now reports the safe code `CliExecutableMissing`. The journal and health may retain that allowlisted code while command output remains represented only by hashes.
- Owner generation, journal, state directory, task identity, hidden launcher, schedule, destination pins, attempts, and central records remain unchanged.

## Controlled release 0.4.5

Release `0.4.5` preserves all `0.4.4` ownership, quarantine, journal, duplicate-prevention, and 180-second tick controls. It corrects the manager-call bounds after OFFICEASSIST measured `ManagerTimeoutUncertain` during otherwise eligible claim processing:

- Read-only manager list calls may use up to 60 seconds.
- Other manager calls, including the atomic conditional claim under the queue lock, may use up to 120 seconds.
- Every manager call remains capped by the time left in the existing 180-second overall tick; this release does not permit an unbounded call.
- `UpgradeLive` accepts release `0.4.4` and preserves the existing owner generation, state, journal, scheduled task, hidden launcher, and destination pins.

## Controlled release 0.4.4

Release `0.4.4` preserves `0.4.3` journal-backlog controls and addresses two conditions verified during the OFFICEASSIST upgrade:

- Production ticks remain bounded but may run for up to 180 seconds when the authoritative SMB queue scan exceeds one minute. Task Scheduler still requests a tick every 60 seconds and does not create overlapping worker instances.
- A structurally terminal record with an invalid immutable hash remains a hard destination hold unless Wes authorizes `AdministrativeQuarantineIntegrityFailure` under the exact machine-local dispatcher owner.
- Integrity quarantine preserves the stored hash, immutable content, receipt, result, and event history. It appends observed recomputed hashes and releases only the transport slot; it does not claim delivery or business completion.
- `UpgradeLive` accepts release `0.4.3` and preserves the existing owner generation, state, journal, scheduled task, and destination pins.

## Controlled release 0.4.3

Release `0.4.3` preserves the `0.4.2` transport, ownership, exactly-once, and hidden-launcher contracts while preventing closed journal history from exhausting a live tick before new work can be claimed:

- Every journal entry is still schema- and identity-validated, but routine recovery processes only entries whose phase is not `closed`.
- Closed entries remain in the journal unchanged and are reported through `journal_closed_skipped`; they are not reconciled or rewritten merely because a tick ran.
- Attempt lookup uses one in-memory index instead of repeatedly searching the complete journal for each central attempt.
- After the one permitted successful claim, the tick stops candidate traversal instead of spending its remaining budget classifying historical records.
- `UpgradeLive` accepts an existing `0.4.2`, `0.4.1`, or `0.4.0` installation and preserves owner generation, state, journal, task identity, schedule, and destination pins.
- The regression suite includes 750 retained closed entries plus one eligible record and requires the record to be claimed and submitted within half of the 50-second production budget.

## Controlled release 0.4.2

Release `0.4.2` preserves the `0.4.1` transport contract and changes only scheduled task launch behavior:

- The task executes `wscript.exe` with `Invoke-LowTokenWorkerHidden.vbs` instead of executing `powershell.exe` directly.
- The wrapper starts the same hash-pinned PowerShell worker with window style `0`, waits for its exit code, and accepts only the expected worker arguments and modes.
- `UpgradeLive` accepts an existing live `0.4.0`, `0.4.1`, or partially installed `0.4.2` package and preserves owner generation, state, journal, task identity, schedule, and destination pins.
- Package integrity now includes both `.ps1` and `.vbs` release files.

## Controlled release 0.4.1

Release `0.4.1` preserves the `0.4.0` transport contract and adds two controls discovered during three-machine rollout:

- `Stage` now rejects legacy manifests that have bare `dispatchable: true` without explicit `messaging_readiness.status: ready`. The only alternate staging state is `validation_ready`, `dispatchable: false`, with one exact validation message id.
- The production adapter creates a permanent message/attempt marker immediately before invoking `codex queue`. A non-timeout, nonzero adapter exit with no marker is proven pre-submission failure and is reconciled as `NotDelivered`; timeout, acknowledgment, marker-present, or conflicting evidence remains ambiguous and is never retried automatically.
- `AdministrativeCloseExhaustedAmbiguous` can release an exhausted, old no-receipt transport hold only with exact immutable hash, record version, live owner, dispatcher task, machine, Windows identity, generation, and Wes-authorization evidence. It preserves the ambiguous state and attempts and claims neither delivery nor business completion.
- `AdministrativeCancelAuthorizedStatus` can release an old, non-exhausted ambiguity only for a status record that authorized and performed no business or production action. It requires exact immutable hash, record version, completed attempts, live owner and attempt ownership, dispatcher task, machine, Windows identity, generation, and Wes-authorization evidence. It preserves the ambiguous delivery evidence, records delivery as unresolved, and prevents late acceptance.
- `AdministrativeCancelAcknowledgedStatus` is a separate, explicitly authorized recovery for an old status-only `Delivery Attempted` record with one exact Pending attempt, a successful queue acknowledgment, and no receipt/result. It additionally pins release `0.4.6`, the worker config, adapter and CLI hashes, journal identity, permanent marker and exact notification, adapter output, queue UUID, owner/generation, destination, record version, immutable hash, and Wes authorization. It preserves the Pending attempt and evidence, records delivery as unresolved, releases only the transport slot, and prevents late acceptance.
- `ReconcileProvenPreSubmissionFailure` is a guarded repair for an already-recorded ambiguity only when the matching local `0.4.1` journal proves a non-timeout/nonzero adapter exit and the derived permanent marker is absent. It restores `Queued` with the exact attempt marked `NotDelivered`, preserving the prior ambiguity detail in correction evidence.
- `UpgradeLive` refreshes an existing live `0.4.0` installation in place while preserving its owner generation, state directory, journal, dispatcher identity, schedule, and machine-local destination pins.

The worker scopes manager inventory to its own destination machine, avoids a redundant second queue read when recovery did not alter a central record, and allows a longer bounded inventory read within the existing 50-second tick budget.

## Production baseline 0.4.0

Release `0.4.0` is the generalized, staged 24/7 transport worker. It discovers exact local registrations and manifest identities, pins those destinations at staging, polls once per minute without a model call, atomically claims at most one record per tick, and queues one wake-up to the exact destination task. Empty ticks report `model_requests: 0`. Release `0.4.1` supersedes its staging and ambiguity-handling controls.

Deployment is deliberately three-phase: `Stage` installs a disabled task and writes no transport owner; `StartValidation` disables the prior WES-VIDEOEDITOR assisted task, installs a machine-scoped validation owner, and permits only one exact queued synthetic; `PromoteLive` requires that synthetic's verified one-attempt Completed lifecycle before enabling general local delivery. `Rollback` removes only this release and its owned machine record while preserving journals and central records. It does not silently reactivate an older dispatcher.

Machine-scoped ownership lives under `.transport-owners\<COMPUTERNAME>.json`. The canonical manager rejects legacy `StartAttempt` for records addressed to that owned machine while leaving other machines unchanged. The worker's journal and per-message/per-attempt CreateNew submission markers prevent repeat submission after restart or ambiguous CLI output. A CLI queue acknowledgment is not acceptance; the destination slot remains held until exact authoritative receipt and terminal evidence arrive.

The source is ready for WES-VIDEOEDITOR staging and a fresh synthetic validation. It is not deployed by this repository change. The existing `0.3.0-assisted` QuickBooks task remains the current WES-VIDEOEDITOR runtime until that cutover.

## Historical development release 0.2.0

Owner: PR Messaging Dispatcher on WES-VIDEOEDITOR. Direct Wes authorization and central record `prmsg-jean-wve-lowtoken-worker-development-20260905-001` control; older WESSTUDIO-first wording is superseded for implementation ownership only.

Wes directly authorized the serialized-worker change and isolated restart, concurrency, outage and duplicate-prevention tests in owning task `01a05d0c-8031-7d92-9474-ab2330008ddb` on 2026-09-07. Keep all heartbeats paused. Passing these development tests does not activate or authorize production deployment.

## Deployment boundary

Release `0.2.0` was a development package, not an installed recurring worker. The statements in this historical section describe that release, not `0.4.0`.

## Bounded assisted deployment 0.3.0

The separately authorized `prmsg-jean-wve-assisted-worker-deployment-20260907-001` installed `Invoke-AssistedWorker.ps1` only for Quickbooks task `01a05967-9a05-7081-a62e-616b2d8e61fd` on `WES-VIDEOEDITOR`. This remains current runtime history until release `0.4.0` cutover. Its old installer switches are superseded by `0.4.0` `Plan`, `Stage`, `StartValidation`, `PromoteLive`, and `Rollback` actions.

## September 7 one-shot authorization

Wes directly authorized `authorize one real synthetic worker canary` in the owning task. `Canary` mode is limited in code to `prmsg-wve-serialized-worker-canary-20260907-001`, the existing Quickbooks task `01a05967-9a05-7081-a62e-616b2d8e61fd`, WES-VIDEOEDITOR/IRAMa, one attempt and one hour of submission authority. It requires exact explicit synthetic/no-business flags and immutable hash, pinned package/manager/adapter/CLI, unchanged paused heartbeat, existing dispatchable destination manifest and registration, and no outstanding same-destination work. It is not a readiness exception and does not replace the manifest's historical readiness validation ID. No onboarding/readiness or general production rule is changed.

`Invoke-OneShotCanary.ps1 -Action Prepare` creates the one fresh canonical record and its profile-local pinned configuration, never a claim. `-Action Tick` invokes the existing serialized worker and journal, with atomic central `ConditionalClaim` and receipt-aware `ReconcileAttempt` restricted to this exact canary. Canonical legacy `StartAttempt` rejects only this ID, preventing the paused heartbeat or legacy helper from stealing it. No global transport owner is installed. All other canonical record operations retain their previous behavior.

The real adapter requires that exact Pending claim and the matching flushed `submission_started` journal entry, then flushes an exclusive CreateNew `submission-once.json` before invoking the reviewed CLI. This marker is never deleted or overwritten, even after errors. Missing acknowledgment, timeout or uncertainty never authorizes a repeat. Expiry stops new claims/submissions, not read-only reconciliation. `-Action Inspect` captures the authoritative lifecycle, real CLI evidence, journal and before/after record fingerprints. Only the recipient may write Accepted/Processing/final results. A Completed transport synthetic is not production readiness or business completion.

For historical release `0.2.0`, only the pinned `CanaryConfigPath` could reach the one-shot adapter and `Live` remained disabled. Release `0.4.0` supersedes that limitation only through its pinned staged configuration and machine-scoped ownership gate. Runtime evidence stays outside Git.

September 7 integrity/closure revision, directly approved by Wes: the active manager now has one additive `AdministrativeCloseSuperseded` operation, restricted to the exact invalid `prmsg-invoice-entry-poyner-spruill-qb-existence-audit-20260831-001` record/hash and normal WVE dispatcher identity. It preserves Blocked state, Failed attempt and absent receipt/result, adding a distinct SupersededUndelivered disposition after verifying the exact Completed successor. No existing Send/claim/receipt operation or production dispatch policy changed. `Close-WveSupersededRecord.ps1` defaults to read-only preflight; `-Apply` performs only this approved closure with backup and changed-record verification. No general administrative-close capability is authorized.

`..\Message-Integrity.ps1` is a required hash-pinned package dependency. Verification supports the two observed legacy JSON string escape encodings (PowerShell default and HTML escaping) and a read-only Windows PowerShell round-trip date candidate when a runtime has materialized an immutable timestamp as `DateTime` or shortened its fractional zero suffix in an exact ISO UTC timestamp string. Only typed dates or exact timestamp-shaped strings in the verification copy receive seven-digit UTC round-trip formatting; property order, numbers, other strings, literal backslash text, stored hashes, and payloads remain unchanged. All verification boundaries—eligibility, locked claim, recovery and slot release—use it. Existing payload creation hashing is unchanged.

- `Manage-ProjectRoomMessage.Development.ps1` is a staged copy of the active manager with additive conditional claim/reconciliation operations. Every operation requires a marked fixture under the current profile's temporary directory. It cannot be used against the central share.
- `Invoke-LowTokenWorker.ps1` runs one bounded tick. Release `0.2.0` retains its original development gates. Release `0.4.0` additionally permits canonical `Validation` and `Live` only with a matching machine-scoped owner and pinned production configuration. `Paused` does no queue processing.
- `Invoke-CodexQueueAdapter.ps1` validates exact IDs, forbids self-notification, pins the CLI executable, and builds the constant argv message. `-DescribeOnly` is safe. General real submissions fail closed; only the exact one-shot gate above is enabled. `Process.ps1` supplies tested structured Windows argument quoting, redirected output and bounded child execution.
- `Install-LowTokenWorker.ps1 -Action Plan` describes the current staged release. `Stage` is non-activating; validation and live promotion are separate guarded actions.

## Atomic manager behavior

`ConditionalClaim` re-reads the record under the existing `.queue.lock`, verifies immutable hash, expected full-record version, client/manifest snapshot, exact recipient identity and registration, explicit synthetic authorization, one-attempt budget, validation-manifest ID, retry delay and no outstanding same-destination work. Accepted/Processing, ambiguous or invalid final records retain the destination. A verified final (Completed, Blocked, Needs Wes or Rejected as Wrong Room) releases only the transport slot: exact receipt identity, matching final state/machine, valid immutable hash and final time after acceptance are required. Business state and original attempt history remain intact. Proven non-submission and the one exact verified administrative closure also release their holds. Mere terminal labels without evidence do not. The fixture ownership file binds worker name, generation, machine, Windows SID and exact synthetic ID. Existing same-attempt claims are idempotent and **never** grant another submission.

`ReconcileAttempt` operates under the same lock, requires the original hash/attempt/ownership, validates recipient identity, and lets an exact receipt win over prior ambiguity. It does not overwrite newer recipient state/result. Legacy `StartAttempt` is rejected once exclusive ownership is installed in the staged fixture manager; without ownership, existing operations retain their original behavior. The active manager reserves only the one explicit canary ID; general transport ownership is not deployed.

## Journal and bounded execution

The per-profile singleton lock encloses the tick. Manager subprocesses are bounded by the remaining tick budget (maximum 55 seconds); adapter subprocesses are bounded too. `Invoke-ManagerCommand.ps1` is a fixed, hash-pinned UTF-8 relay: general real manager access is List-only; mutations require the staged fixture manager or the exact Canary gate. No polling loop, sleep, direct model API request, task creation or business operation is used by the worker. The real CLI wake-up does start a recipient model turn and consumes its normal tokens.

Journal schema 2 phases are `planned`, `claimed`, `submission_started`, `submitted`, legacy `awaiting_completion`, `unresolved`, and `closed`. Entries retain message/dispatch/destination/attempt/hash, UTC timestamps, adapter release/hash, queue acknowledgment ID and hashed output/exit/timeout evidence, never payload copies. Journal/health writes use flushed sibling temporary files plus atomic replacement. The submission-start marker precedes the external effect. Recovery never re-submits an existing attempt: pre-submission proof closes NotDelivered; possible submission without a verified durable queue acknowledgment becomes ambiguous and retains its destination. Exact acceptance marks delivery and closes only the notification slot while the canonical request remains unfinished business work; closing a transport journal is not a business-completion claim. Missing journals reconstruct owned attempts conservatively, including already ambiguous or accepted attempts. A corrupt/old-schema journal or missing/stale canonical record blocks without discarding evidence. Legacy `awaiting_completion` entries are reconciled in place after verified acceptance and are never erased.

A verified adapter acknowledgment must bind the exact message, destination and attempt to a queue UUID, report submitted=true and accepted=false, and have a successful process result. A queue acknowledgment is not a recipient receipt. Long waits retain Pending and the slot; `queued_receipt_warning_seconds` (recommended 600, allowed 1–86400) emits `QueuedReceiptOverdue` attention only, not a retry or automatic failure/release. Error/timeout/malformed/wrong-target responses remain uncertain. There is no deadline that makes a possibly submitted message safe to repeat.

Reconciliation precedes candidate evaluation. The local durable slot and the central manager's locked same-destination check serialize worker submissions, including workers with separate journals. Other destinations remain evaluable unless evidence integrity blocks the tick. No busy inventory or desktop busy/pending-status connection is required. This change relies on the bounded real CLI test on 2026-09-07, which queued one follow-up behind a controlled active turn and delivered it in a separate subsequent turn without interruption. It is not universal crash/outage proof. Terminal/exhausted exact validation never selects another ID; live mode remains unavailable.

## Testing

Run `powershell.exe -NoProfile -ExecutionPolicy Bypass -File <release>\tests\Test-LowTokenWorker.ps1 -EvidenceDirectory <profile-temp-output>` under the intended Windows identity. Tests create unique marked temporary fixtures and fake adapters. They never notify real tasks. Test evidence/fixtures stay outside Git and are retained for review.

Run `tests\Test-SerializedWorker.ps1 -EvidenceDirectory <profile-temp-output>` through the same PowerShell wrapper for hard process termination at four durable boundaries, actual competing worker processes with shared/separate journals, delayed acceptance/completion, outage recovery, stale/lost/corrupt journals and duplicate-prevention checks. `CrashTestPauseAt` is a fixture-only 30-second rendezvous; the harness kills only its own validated child PID. This is worker-process restart and simulated queue/adapter outage testing, not a machine reboot, desktop restart, SMB credential outage or power-loss test. Fake receivers do not prove real CLI crash durability.

Use `Invoke-LowTokenWorker.ps1 -ConfigPath <profile-local-shadow-config> -Mode Shadow` for a separately authorized bounded real-queue observation. Config pins `package_sha256` (Get-LtPackageHash), `manager_sha256`, expected machine/SID, `release: 0.2.0`, `max_tick_seconds` (5–55), `queued_receipt_warning_seconds` (1–86400), canonical manager/share, normal client path, manifest directory and separate state directory under `%LOCALAPPDATA%\BuyYourHome\PRMessaging\low-token`. `tests/Invoke-BoundedShadow.ps1 -Ticks 3` creates that isolated evidence configuration under the normal WVE identity, captures before/after record fingerprints and verifies zero claims/submissions/model requests. No owner file or live queue configuration is written by shadow mode.

## Review before canary or installation

1. Preserve the successful CLI gate (`prmsg-wve-cli-queue-wakeup-validation-20260905-001`); do not repeat it or either prior synthetic.
2. Review the staged manager diff and all failure results. The existing heartbeat must stay unchanged until a separately approved cutover.
3. Review serialized queue recovery and duplicate controls. The unavailable desktop status connection is not a dependency of release 0.2.0; the fixture adapter is not real CLI restart/outage proof.
4. Approve one fresh exact synthetic for the worker canary, with one submission and exclusive test ownership; update its validation manifest only through the owning workflow.
5. Pin the reviewed adapter/release, exercise actual worker-to-recipient receipts and tool parity, then restart/login/offline behavior without production work.
6. Only after reviewed compatibility and exclusive ownership may the active manager be replaced. If deployment requires pausing transport, obtain approval first. Live activation remains a separate decision.

Integration ownership: Jean owns shared policy/registry cutover; Email Monitor owns removal of its embedded dispatcher and mailbox regression after OFFICEASSIST worker validation; Dashboard owns transport/stalled-work attention views; Create PR owns onboarding/readiness changes. WESSTUDIO Email Monitor remains paused.
