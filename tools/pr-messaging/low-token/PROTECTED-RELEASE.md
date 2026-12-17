# Protected dispatcher media — 0.4.14 candidate only

Base b0bd5edc9878c1ff1d54efd3ddf8c9aa8c5cde35. Hold for independent review.
This revision supersedes the checkout and manifest steps in RELEASE-0.4.14.md.
No scheduled start, migration or message is authorized by this document.

## Required OFFICEASSIST register

INSTALL WHILE DISABLED and RESUME require separate decisions from Wes.
Before an authorized installation, independently reconcile the journal, exact
markers, CLI results and authoritative records read-only. Preserve copies.
Require separate approval of the exact register bytes and SHA-256 alongside
the release hashes, bootstrap verification and effective permission checks.
No production register or actual payload hashes are included here.

Use protected low-token\holds.json alongside the verified installer. Pass
its independently approved lowercase SHA-256 as ExpectedHoldSha256 in
InstallArguments for UpgradeLive and RecoverUpgrade. Use compact Windows
PowerShell 5.1 JSON in UTF-8 without BOM or trailing newline, in this order.
The root has schema_version (integer 1), then holds (array). Each row has
message_id, attempt_id, payload_hash (verified lowercase SHA-256), task_id,
project_room, machine (OFFICEASSIST), owner (low-token-officeassist),
generation (0.4.0), disposition. All row values are strings.

1. prmsg-email-monitor-invoice-entry-capitalone-6426-statement-20261212-001,
   lt-785d0632b11d428481c2ba172bf04e4c,
   01a03956-fa4f-77c1-9ab7-f709e5f1174e, Invoice Entry, `claim outcome unknown`.
2. prmsg-codex-environment-handoff-repair-20261008-doc-scan-001,
   lt-c6c8cb86d9e64488a05fbb9504ffa46a,
   01a07d59-9052-7623-a03c-f2b80b9116e0, Doc Scan, `submitted, not accepted`.

The installer binds the digest into the upgrade intent and protected config.
Verify the installed register next to config.json, its digest and permissions,
and unchanged original evidence before requesting RESUME. Neither reservation
expires. Missing evidence or disagreement requires continued suspension for
review. Never infer non-delivery, replay, issue a receipt or return to a worker
without these guards. Any release of either reservation requires a separately
reviewed change. Other destinations retain their normal gates. New OA CLI
results use create-only cli-<attempt_id>.json files in the state directory.
The original last-cli-result.json remains evidence. An unrelated result
leaves an interrupted planned or claimed entry unresolved and blocks that
destination. Other destinations remain subject to their normal checks.
Never clear evidence to enable a retry. For a new OA plan, the worker
persists a nonce digest and passes the nonce only to its claim process.
A restarted process cannot derive the nonce from the journal. The manager
checks active journal reservations under the lock for all action casings.
This control assumes the trusted worker account and process are intact.

The expected preflight evidence is a planned Capital One entry with no
marker and zero central attempts or just the matching Pending attempt.
Doc Scan requires the matching Pending attempt, submitted journal entry,
QueuedAwaitingReceipt outcome, queue acknowledgment and exact marker.
Both require no receipt or result. Stop if actual evidence differs. Do
not adapt the evidence to the fixture or manufacture missing fields.

## Trust and reproducible verification

Use a separate, trusted review host and an independent clone with no shared
Git configuration, hooks, filters or object store. Review the candidate delta.
Export exact blob bytes (no line-ending conversion) for the paths below, rooted
at tools/pr-messaging. Deliver the approved verifier SHA-256, code digest and
per-machine set digest through an authenticated channel independent of the
installation media. Never derive approvals from a candidate on the target.
The values here are reproducibility evidence only. No independent signature
or approval of this new commit is claimed.

    Manage-ProjectRoomMessage.ps1
    Message-Integrity.ps1
    low-token\Verify-Release.ps1
    low-token\Install-LowTokenWorker.ps1
    low-token\Invoke-LowTokenWorkerHidden.vbs
    low-token\Invoke-LowTokenWorker.ps1
    low-token\Invoke-ManagerCommand.ps1
    low-token\Invoke-CodexQueueAdapter.ps1
    low-token\Common.ps1
    low-token\Canary.Guards.ps1
    low-token\Process.ps1
    low-token\Manager.Extensions.ps1
    low-token\installer\CliReview.ps1
    low-token\installer\Enrollment.ps1

For each digest sort names by ordinal value. Use relative paths exactly as
above for code and bare filenames for manifests. Join name + colon + uppercase
raw SHA-256 hex rows with LF, no trailing LF. Hash UTF-8 bytes without BOM.
Use lowercase for the manifest-set digest. Candidate measurements follow.

- Verifier C6E74B9BC0982D68F9BCB9723BABCA418419CCDE626A9F51CA6335090CEA5EA2
- Code 92E3069ACFFE7F5CB029260EADF81C4896B256099578C246BEF36EF9143D0954
- OA set 39f94a58c21a8e3a852e17251e09649e2e89530d712e3c9650162efee4d4f57f
- doc-scan.json 26133B4B6E2C01D0819FAAD748DC5EBDA3DB41881D1B970D8C90E6ABD16EDAAC
- email-monitor.json B1B6548949CE37C8C361357EF13D1C98DCCEED3849A5BA906469F6F1602307EF
- invoice-entry.json CB4FD14D841992060FAF96F8CF60EC8518D24F63D09D4F5492C62653ED6ED984

The three raw manifest hashes were derived separately from GitHub at the base
revision under config/pr-messaging-manifests. Check the approved room, task,
machine, readiness and message types again at deployment.

Use protected, local profile media outside Temp, the Wiki and synced folders.
Place only the approved JSON files in low-token\approved-manifests. In a clean
Windows PowerShell process with no profile, independently check ACLs, owners,
absence of reparse points, and hash Verify-Release.ps1 with the OS before
executing it. Stop for any mismatch. Pass -ExpectedCodeSha256 and
-ExpectedSetSha256 from the independent review. With no InstallArguments the
verifier performs checks only. It checks the installer and bootstrap before
loading Common, verifies the exact manifest inventory and rejects untrusted
writers. For authorized installation only, supply the same verifier with
-InstallArguments as a hashtable. Direct installer invocation is unsupported.
The installer compares all 15 copied executable paths with the approved
source hashes before switching the task. Protect both code and configuration
throughout. The same Windows identity can install and run code, so compromise
of that identity or an administrator is outside this guarantee.

## First transition from 0.4.13 — future maintenance window only

1. Obtain independent review and explicit rollout authority. Verify the host,
   normal worker SID, registered signed Store CLI, protected paths and media
   before task changes. Capture task XML, owner, generation, package/config,
   pinned destinations and state evidence. Independently verify the previous
   worker and preserve verified copies of the five original manager files.
   The launcher and manager on 0.4.13 remain exposed until cutover. Do not
   pull or change the active checkout.
2. Disable new starts. Drain registered instances and child processes without
   killing them or closing SMB handles. Reconcile every uncertain claim,
   including Clay, with record, attempt, journal, markers and CLI evidence.
   Missing or conflicting evidence keeps scheduling disabled. No replay.
3. Only then use the verified entry point with Action UpgradeLive,
   ExpectedMachine OFFICEASSIST, DispatcherTaskId
   01a09d84-a309-7591-a790-e770fcb53dee and LegacyAutomationId
   officeassist-morning-email-summary-and-instruction-monitor. Require a new
   release directory and LiveUpgraded with scheduling disabled. Do not
   register a replacement, run Stage, or use legacy Rollback.
4. Compare all installed hashes against independent media again, including
   the launcher, worker bootstrap, manager bundle, protected set and CLI.
   Verify client.json remains protected and local, exact pins, unchanged
   transport identity, journal history, markers, schedule and hidden action.
   Stop disabled on any uncertainty. Preserve incomplete installations.
   Recovery to unbundled 0.4.13 requires separate review. This verifier does
   not expose Rollback or RestorePrevious. A separate approval is required
   for scheduling and subsequent natural-tick validation.

## Gate A proposal for the failed b0bd5edc installation only

Previous authorization cannot approve this correction. Obtain new approval
for the exact corrective commit, verifier, executable set, OFFICEASSIST
manifest set, existing hold digest and independently verified SHA-256 of
the original 0.4.14.upgrading.json. Keep all local evidence outside Git.
Do not execute the partial package or run UpgradeLive again.

1. Use the protected media and independent bootstrap checks above. On
   OFFICEASSIST as the normal user, verify effective permissions, the
   registered signed Store CLI and current executable hash. Confirm the
   old disabled 0.4.13 Live action and idle instances. Preserve evidence
   hashes, owner, task XML and both reservations as described above.
   Confirm holds.json exists in the partial low-token folder, with no new
   config.json or upgrade-verified.json. The old missing CLI is not needed.
2. Only after approval, use Windows PowerShell 5.1 from the newly reviewed
   protected low-token media. Supply independently approved values below.
   Never compute an approval from unverified local files.

```powershell
$ErrorActionPreference='Stop'
$verifier=(Resolve-Path .\Verify-Release.ps1).Path
if($approvedVerifier -notmatch '^[0-9a-fA-F]{64}$' -or
   (Get-FileHash -LiteralPath $verifier).Hash -ine $approvedVerifier){throw 'VerifierMismatch'}
$install=@{
    Action='RecoverUpgrade'
    RecoverB0Partial=$true
    ExpectedPriorIntentSha256=$approvedPriorIntent
    ExpectedHoldSha256=$approvedHolds
    ExpectedMachine='OFFICEASSIST'
    DispatcherTaskId='01a09d84-a309-7591-a790-e770fcb53dee'
    LegacyAutomationId='officeassist-morning-email-summary-and-instruction-monitor'
}
& $verifier -ExpectedCodeSha256 $approvedCode -ExpectedSetSha256 $approvedSet -InstallArguments $install
```

3. The guarded transition checks the prior 15-file map, exact partial
   inventory, unchanged intent fields and held evidence under maintenance
   locks. It replaces the intent atomically, preserving the original as
   0.4.14.b0bd5edc.intent.json. It archives the partial tree and restages
   all files from approved media. Verify the backup and archive against
   original hashes. Confirm the new intent, completion marker, config,
   installed files, both hold bindings, signed CLI, owner, unchanged
   journal, markers, CLI evidence, records and actual registered hidden
   action, principal and schedule. Require Disabled and zero starts,
   claims or submissions. Stop here. Never enable scheduling.
4. Stop on any mismatch or interruption. Preserve all evidence. After
   the intent swap a second interruption requires separate review of the
   matching corrected intent and original backup. Only ordinary matching
   RecoverUpgrade applies then, without either transition parameter.
   Never delete, edit or reuse partial files.

## Interrupted UpgradeLive

Keep scheduling disabled and drain all instances. Preserve the journal, markers,
task XML, prior manager and central evidence. Reconcile uncertain claims before
any future resumption. Never run the previous action just to test recovery.

The installer records 0.4.14.upgrading.json beside the release directory.
Only after verifying installed files, the registered Live action and disabled
state does it publish upgrade-verified.json inside the release. A completed
release refuses recovery. Independently recheck its current files and action.

For an interrupted upgrade with a matching intent and no completion record,
use the independently verified entry point with RecoverUpgrade and the same
approved inputs and machine arguments in a separately authorized window.
Recovery requires the original source configuration, ownership and task
structure, a disabled task with the old or intended new action, and fresh
CLI review. It restores the disabled old action if necessary and archives
the incomplete directory unchanged as a sibling beginning with p followed
by nine hex digits. Preserve these directories. Recovery restages from the
reviewed media and repeats verification. Missing intent, action mismatch,
restoration failure or unresolved evidence requires review while disabled.
Never treat the old CLI pin as runnable. No recovery step enables scheduling.

## Routing and Create PR

The installed config selects releases\0.4.14\manifests\<set digest>. Both
the worker and locked ConditionalClaim use Read-LtPinnedManifests. Exact
inventory and byte hashes are checked before parsing the same bytes.
Only integer schema version 2 is supported, including for direct claims. Claims
check the config hash, client and set location, exact destination pin, current
ownership, eligibility and holds. A second check precedes publication. A
changed set or stale config fails closed. Live submissions require the installed 0.4.14 configuration and the exact
configuration digest recorded in the submission journal. The live adapter uses the bundled
manager in its notice. The legacy canary and independent producer/recipient
tools remain outside this deployment and may still reference the Wiki.

Create PR proposes a complete reviewed per-machine set. Registration in the
protected client remains separate. Use the existing approval and validation
rules for a new destination. A new file never grants a pin. For a reviewed
change, prepare fresh protected media with identical approved code and a new
independent set digest. In a disabled, drained window pass RefreshManifests,
the same machine and dispatcher, ExpectedConfigSha256 and ExpectedOwnerGeneration
to the verifier via InstallArguments. It verifies task and owner, obtains the
worker lock, checks existing pins, stages a new digest directory and replaces
only the config atomically with a before-image. Preserve previous sets. A
corrupt active snapshot requires separate recovery review. Never edit it.
A refresh cannot remove or redirect an existing destination pin.

For existing authorized WESSTUDIO validation destinations, after separately
authorized resumption use EnrollValidationDestination through the verifier
with the updated config hash, destination identity, owner generation,
approved manifest and synthetic payload hashes and exact validation ID.
The existing allowlist, live task, machine, registration, journal, ownership
and cross-machine synthetic evidence checks still apply. After authoritative
validation, a separately approved refresh can publish readiness. New endpoint
identities outside that allowlist require dispatcher-owner review. No general
enrollment capability or production authorization is added.

## Isolated verification

Run each test in a separate Windows PowerShell process with TEMP and TMP
pointing at a short private fixture root. Use a protected independent checkout
with raw LF source blobs. Test-ReleaseMedia creates sibling fixture media.
Test-FirstUpgradeMaintenance uses local Git object ea6601a4c7b0936b9e815ffe06039e4faad3d615
and mocked scheduler/CLI/ACL interfaces. Test-ManifestSnapshot uses the real
bundled claim operation through the synthetic queue harness. No transport
submission, registered task, network queue or business data is needed.

Run all low-token test scripts and the readiness evidence suite. The
standalone adapter fixture substitutes local paths and a process stub.
Interruption fixtures exit before rollback and reopen preserved state
under the installer locks. They do not simulate physical power loss.
Production timing, Store verification,
the live maintenance window and actual recipient delivery remain untested.
