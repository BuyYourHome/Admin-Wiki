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
