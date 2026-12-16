# Phase 2 · offline SQLite recovery proof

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
2. The driver supplies a separate trusted witness directory to every reader.
   The offline relay exclusively creates, flushes and reads back a pending
   entry binding G1, the attempt and the acknowledgment digest before invoking
   SQLite. The internal commit stays private until the G2 data and witness
   entry are written and verified. Only then can the relay return Accepted.
   A missing or incomplete witness blocks restore. Never remove a pending
   entry to force recovery. Preserve the files for reconciliation.
3. Reject missing, damaged, stale or uncheckpointed generations. Ignore incomplete
   staging directories. Preserve uncertain publication for reconciliation.
   A crash before G2 confirmation leaves recovery blocked even if the G1
   backup still verifies. After confirmation, recover by reading the original
   receipt without repeating the relay. The witness records a digest, so a
   pending entry alone cannot reconstruct a lost uncheckpointed receipt.
4. Restore the chain into fresh temporary directories. Compare the recovered
   receipt, attempts and events with the pre-loss state. Never invoke the adapter,
   regenerate the acknowledgment or issue a grant during recovery. Repeating the
   restore creates a separate identical logical snapshot. It cannot activate it.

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
