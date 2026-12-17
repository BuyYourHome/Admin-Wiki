# Dispatcher development backup and recovery

## Independent local checkpoint drill

Use the WVE development prerequisites below. Run `node --test checkpoint.test.cjs ../regression.test.cjs`
for offline tests. `node checkpoint.cjs synthetic-test` starts a fresh synthetic
run in the restricted development library. Preserve its printed ledger slot,
run UUID and latest verified seal outside the dispatcher and SharePoint.
Do not replace an unavailable seal with one read from the restored data.

A separate local process commits an intent to a SQLite ledger in a fresh
WVE temporary directory before each upload. Another process reads the object
from SharePoint, checks its hash, run, sequence and link to the prior confirmed
generation, and commits verification before the dispatcher may respond.
One unresolved intent stops further publication and recovery. Never retry
delivery because a backup or response is missing.

For read-only recovery use `node checkpoint.cjs restore $slot $run $seal`.
The sealed ledger chooses the latest required generation. Recovery must
find the entire matching chain and the ledger must still be current at the
end. A missing intermediate object, stale backup, older ledger with a
different seal or unavailable witness blocks recovery. Earlier unguarded
restore tools are historical inspection only. No restore enables dispatch.

The local ledger survives rollback of SharePoint alone. It uses the same WVE
account as the writer and is disposable. A separate process does not establish
administrative isolation. Loss of the ledger blocks this drill. Replacing the
ledger, backup and trusted seal together cannot be detected. Production
requires a durable independently controlled latest record outside the shared
restore boundary. Neither this ledger nor its digest replaces missing data.

## Full synthetic authority drill

Run `node --test state-chain.test.cjs ../regression.test.cjs` offline.
Under the development prerequisites below, `node state-drill.cjs synthetic-test`
uses the real restricted library and a fake delivery adapter. Each new run
creates a separate set of objects. Never start a second run to resolve
an ambiguous response. Keep the latest intent and verified head outside
the library. Neither console output nor this test provides a durable
independent latest-generation service.

Only the driver can call the isolated writer. It starts with a sealed
legacy fixture, policy, two simulated holds and empty authority. Send,
ReserveNext (including expiry), ReleaseReservation, AuthorizeAttempt
(including expiry), ReportSubmission and RelayAcceptance all use the same
path. Each call uses a private SQLite candidate with no open writer at
capture. A changed database produces a compressed replacement image linked
to the preceding generation. The baseline includes legacy evidence once.
Report and acceptance add the corresponding synthetic workspace evidence.
An authorization stores an uncertain attempt before handing out a grant.
No grant token is returned by recovery. Read-only and duplicate calls with
unchanged bytes do not advance the chain.

The remote object is the recovery decision. No response is returned to
the client until create-only publication and matching readback succeed
and the local writer selects that generation. A failed operation blocks
the writer. A lost reply can leave an authoritative object even if the
local generation was never selected. An external submission without a
report remains uncertain. Never infer permission to resend from a timeout.

In a new process use `node state-drill.cjs restore $run $seq $digest`
with the last independently retained intent. Read all objects by exact
name back to sequence zero. Verify all parent hashes, snapshots, fixture
identity, SQLite integrity, hold records, history, requests, reports and
receipt evidence. A missing object or mismatch requires reconciliation.
Compare the recovered snapshot with the last confirmed snapshot when
available. Recovery creates isolated audit copies and never starts dispatch.

This prototype assumes one trusted writer, a trusted development package
and an already provisioned certificate. It covers the synthetic authority's
current operations only. It cannot prove freshness from an older valid
head, ensure immutable retention, recover a lost private key, or reconstruct
unreported client-side activity. Full database images per change and
sequential downloads are for correctness tests, without a production
latency or capacity guarantee. No scheduler, machine rebuild or production
migration is included.

## Acceptance protected before the primary commit

Run `node sharepoint-change.cjs synthetic-test` under the same development
prerequisites below. This mode generates a new fixture. It processes one
Submitted → Accepted transition after sealing the baseline. It does not accept
external data or run a scheduled job. Run the offline failure checks with
`node --test sharepoint-change.test.cjs`.

1. Capture the emitted run, stage and digest before each transfer outside
   the backup library. The console is diagnostic output and provides no
   independent durable record of the latest generation.
2. Read back the sealed G1 baseline. Prepare the receipt on an isolated copy.
   Upload the exact intent, change and decision in one create-only object
   linked to G1. A valid remote decision commits the logical change for
   recovery even if its response is lost. Never resubmit the attempt.
3. Reconstruct from the two downloaded objects before applying the change
   to primary SQLite. Recheck local integrity, write the linked checkpoint,
   download all three objects and compare the complete audit state and
   snapshot before returning Accepted.
4. On interruption, retain all evidence and inspect only. With the original
   recorded values, use `node sharepoint-change.cjs inspect $run $stage $digest`.
   Use the latest reserved stage. A missing object or a hash conflict blocks
   recovery. A decision inspection intentionally reconstructs without using
   a checkpoint. It cannot establish that no later checkpoint exists.
   Never substitute a baseline or earlier pin to override a failed check.
   Inspection creates disposable local copies and cannot activate dispatch.

This development run assumes one writer and a trusted host. It does not cover
the earlier sends, grants or submission reports individually, simultaneous
writers, power loss, deletion of SharePoint data or independent rollback
protection. No background backup or live acceptance handler is installed.

## Earlier export after local acceptance

This separate WVE development adapter transfers only a freshly generated synthetic
fixture. The local simulator remains offline. Run from this directory in a trusted
non-elevated WVE IRAMa session with private local temporary storage, Node 24,
PowerShell 7.5+ and the approved nonexportable development certificate.

```powershell
node --test sharepoint-fixture.test.cjs
pwsh -NoProfile -NonInteractive -File ./Test-DevBackup.ps1 -SyntheticTest
```

The second command creates a unique run. Keep its RunId and ManifestHash in
a trusted record outside SharePoint. No user password or interactive login is
needed. The app must have only the selected-list role, access to the pinned
development library, and a denied metadata probe against the previously verified
synthetic restore folder in Documents. A failed control stops the run.

The single-writer fixture seals G1 before simulating one acceptance. It verifies
G2 reconstruction against the original audit state before exporting. The baseline
contains the SQLite snapshot, legacy evidence and attempt files. The delta
includes the intent, exact change, decision and checkpoint. Uploads use unique
names with conflict rejection. The adapter reads both objects back, checks
digests and runs reconstruction before uploading the completion manifest.
Only report success after downloading the manifest and both objects into a
new directory and verifying the reconstructed state again.

For a separate read-only restore, supply the recorded GUID and SHA-256 as
$runId and $manifestHash in PowerShell.

```powershell
pwsh -NoProfile -NonInteractive -File ./Test-DevBackup.ps1 -RunId $runId -ManifestHash $manifestHash
```

On ambiguity preserve the identifiers and staged evidence. Use only the
read-only restore command for that run. Never retry publication, select a
previous generation automatically, or enable dispatch. Missing or mismatched
objects require reconciliation. Local temporary copies and remote test objects
are retained. No pruning or scheduling occurs.

This proves reconstruction of an exported, sealed synthetic generation.
The acceptance commits inside the simulator before the SharePoint transfer.
A crash before transfer can lose that change. Production requires an independent
latest-generation record, verified retention, durable transfer of every change
before acknowledgment, live writer coordination, certificate rotation and
separate approval. Hashes alone cannot detect replacement of both a backup
and its trusted record. Recovery always leaves dispatch prohibited.
