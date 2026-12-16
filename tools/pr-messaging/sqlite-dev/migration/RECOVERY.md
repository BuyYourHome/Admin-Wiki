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
The synthetic authority must pass its own audit and file checks.

G2 is deliberately limited to a single recipient acceptance of the submitted
G1 attempt. It stores the exact changed authority database and acknowledgment
bytes, chained to G1. This coarse file delta costs a database copy per change.
It is a recovery proof for this transition only. No generic incremental log,
live acknowledgment barrier or business-completion protocol is implemented.

## Commit and recovery contract

1. Keep the previous verified backup. Flush new data into a fresh partial
   directory. Reconstruct it from saved bytes and verify inventory, integrity
   and logical state before writing the manifest and renaming the directory.
2. Maintain a separately protected, monotonic checkpoint containing generation,
   manifest SHA-256 and archive inventory pin. Only acknowledge recoverability
   after the data and checkpoint are durably stored and verified independently.
   The test simulates this checkpoint with a trusted driver value passed into
   each fresh restore process. A local generation alone cannot establish freshness.
3. Reject missing, damaged, stale or uncheckpointed generations. Ignore incomplete
   staging directories. Preserve uncertain publication for reconciliation.
   A prior valid backup may be inspected but cannot establish that later
   uncheckpointed application work is safe to replay.
4. Restore the chain into fresh temporary directories. Compare the recovered
   receipt, attempts and events with the pre-loss state. Never invoke the adapter,
   regenerate the acknowledgment or issue a grant during recovery. Repeating the
   restore creates a separate identical logical snapshot. It cannot activate it.

## Remaining gates

The driver withholds the source paths from recovery children. Original synthetic
files stay in temporary storage. Process exit tests do not simulate power loss,
media failure, Windows file permissions or an actual off-host restore. Rolling
back the checkpoint together with all local files remains undetectable without
a genuinely independent witness. Production would require verified external
retention and access controls, atomic writer fencing, per-change persistence
before success, complete evidence coverage for other transitions, and an
approved recovery and resumption procedure. Neither installation nor dispatch
is authorized by these tests.
