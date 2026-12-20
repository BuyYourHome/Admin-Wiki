# Phase 3 · offline SQLite recovery proof

Run `node --test --test-reporter=spec recovery.test.cjs` here on a trusted
development host with Node 24, PowerShell 7.5+ and private fixed-drive temp
storage. Only disposable synthetic fixtures are supported. No service,
network, real queue, external backup drive or scheduled worker is involved.
The G1 and G2 names are scoped to a new random vault each time.

## Consistency boundary

The test driver is the sole writer. It finishes the fake adapter and any
recipient file writes, closes SQLite and keeps writers stopped until capture,
verification and publication finish. Only the two closed databases, fixture
marker and recognized per-attempt files qualify. SQLite sidecars block capture.
The source inventory must still match after reconstructing and auditing the
staged data. This second comparison supplements the exclusive writer assumption.
It cannot fence concurrent production writers.

G1 stores the complete Phase 1 archive as SQLite artifacts with original bytes,
journal rows, markers, hold bindings, quarantine decisions and vetoes. The
separate synthetic authority includes its own two fixture holds, messages,
attempts, events, policy binding and request/submission evidence. The archive
is never activated. Restoration reconstructs the legacy input from archived
blobs and repeats the Phase 1 audit against the independently pinned digest.
The synthetic authority must pass its own audit and file checks. Each saved
request must equal the canonical bytes reconstructed from the message body,
identity and attempt nonce. Each acknowledgment must contain the exact request
and the proof matching the committed delivery digest.

G2 is deliberately limited to a single recipient acceptance of the submitted
G1 attempt. It stores the exact changed authority database and acknowledgment
bytes, chained to G1. This coarse file delta costs a database copy per change.
The verifier compares the schema and all eight authority tables. Only the
target message and attempt states, one exact receipt, its digest and the
matching acceptance event may change. This proof covers one transition only.

## Commit and recovery contract

1. Keep the previous verified backup. Flush new data into a fresh partial
   directory. Reconstruct it from saved bytes and verify inventory, integrity
   and logical state before writing the manifest and renaming the directory.
2. The driver simulates independent storage using a separate trusted directory.
   The wrapper verifies G1 and exclusively writes a pending record binding the
   parent manifest, attempt and original acknowledgment digest. The authority
   validates the recipient acknowledgment on a temporary clone. No success
   or mutation of the primary database occurs during preparation.
3. Preserve the exact base64 acknowledgment, receipt text including timestamp,
   event including sequence, attempt ID and parent digest in the change file.
   Flush it, verify readback and check that the source has stayed unchanged.
   Flush a create-new decision binding the parent and both evidence hashes.
   A complete valid decision is the logical commit point. Before that point
   a pending operation must remain blocked. Afterward the only permitted
   outcome is the recorded acceptance, even if the primary database is lost.
4. Apply the sealed change to the primary database in one transaction. Validate
   the original request, delivery proof, exact receipt and event, and compare all
   rows before commit. Publish and verify G2 and its linked checkpoint before
   replying to the caller. An interrupted reply never authorizes resubmission.
5. Ordinary restore still requires a complete checkpoint. For host loss,
   recoverDecision takes a clean G1 backup and the independent witness only.
   It applies the saved decision to a fresh temporary copy of G1 and audits
   the reconstructed state, including the legacy archive and both holds.
   No clock, recipient, acceptance relay, grant or adapter is needed to recreate
   the saved state. Repeated recovery starts from G1 again. It never merges
   into an existing store, advances the witness or enables dispatch.
   When a G2 checkpoint exists, the reconstructed files must reproduce
   its exact manifest digest. A conflict or missing digest stops recovery
   for reconciliation, including when only the G1 vault survives. Changes
   to SQLite byte layout across runtime versions can also cause a safe stop.
   A match verifies the reconstruction against the checkpoint. It does
   not establish that the original G2 archive is intact. Without a G2
   checkpoint, the result explicitly reports Absent. Both outcomes require
   reconciliation and prohibit dispatch. Use ordinary restore to verify
   an available G2 archive separately.
6. Preserve incomplete, inconsistent or damaged evidence for reconciliation.
   A pending intent or prepared change without a valid decision does not
   authorize recovery. A partial checkpoint may require investigation even
   when the underlying change survives. Never delete evidence to force restore.

## Remaining gates

Only the offline wrapper enforces this barrier. Other authority callers have
no such protection. The witness is simulated on the same host with create-new
files under a trusted single writer. Its path and non-rollback are assumptions.
The driver withholds the source paths from recovery children. Original synthetic
files stay in temporary storage. Process exit tests do not simulate power loss,
media failure, Windows file permissions or an actual off-host restore. Rolling
back the checkpoint together with all local files remains undetectable without
a genuinely independent witness. Production would require verified external
retention and access controls, atomic writer fencing, per-change persistence
before success, complete evidence coverage for other transitions, and an
approved recovery and resumption procedure. Neither installation nor dispatch
is authorized by these tests.
