# Isolated claim retirement rehearsal

Run `node --test retirement.test.cjs stage.test.cjs` from this directory.
Only anonymous fixtures and temporary SQLite files participate. This experiment
does not authorize production retirement or change the migration source set.

## Procedure under test

1. Preserve the original inventory and both holds. Model a planned claim timeout
   without a submission marker, central attempt, receipt or result. Keep the
   outcome unknown. The fixture represents the outstanding journal entry only.
2. Under a SQLite write transaction compare the full evidence snapshot with
   the expected synthetic snapshot. Require a simulation decision bound to the
   exact held identity and snapshot digest. Append the decision once and roll
   back on interruption.
3. Recheck the evidence and decision under the reservation lock. Permanently
   exclude the held message, matching dispatch, payload, direct children and
   attempt. Preserve the other destination hold. Allow only two reviewed
   unrelated controls to compete for one destination slot. All other records
   remain excluded.
4. Reopen and verify the original evidence and duplicate protection. Stop on
   any evidence change, including late submission indicators.

## Limits

The decision is a test constant. This is a reservation model with no production
approval verifier, live journal import, dispatch, slot completion or proof of
business resolution. It cannot identify a reworded duplicate invoice.
Before deployment, independently reconcile the business identity, protect
approval and audit evidence against rollback, and enforce the same exclusion
in every writer, recovery and replay path. Test on an isolated copy of the
actual worker with synthetic data before considering a live change.

## Isolated worker integration

Run `Test-RetirementWorker.ps1` in a separate Windows PowerShell 5.1 process
from a checkout containing Git revision `9a70cca0fbe46718a99b995d8f913fafafd05882`.
The harness uses a short Git-ignored scratch directory and retains its synthetic
records for review. It sets machine and temporary-directory variables in the
test process. Never dot-source it or install the generated files.

The harness copies the historical worker, development queue manager, integrity
checks and fixtures. It exercises Validation mode with the fixture release
label 0.2.0. The Store check is simulated and the fake adapter records a local
submission after the adapter hold checks. No installed worker or real CLI runs.

The simulation decision binds one synthetic peer, the prior uncertain entry,
the held record, configuration and register. The worker excludes only that
exact plan from destination occupancy. The locked manager and the fake adapter
recheck evidence. Only the reviewed peer may proceed. The second destination
and the unresolved record remain held. The model test above and this file-based
worker test use separate simulated decisions.

Check normal completion and an interruption immediately after adapter output.
On restart the interrupted submission must become ambiguous without replay.
Simulate recipient acceptance, processing and completion through the development
manager. Require one submission per case, a delivered attempt, a closed peer
journal entry, unchanged prior entries and no resend on another tick. Reject
an invalid decision digest and stop on a late marker. The fixture digest is
test input, not an authenticated production authorization.
