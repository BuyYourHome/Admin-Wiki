# Automatic backup simulation

Run `node --test --test-reporter=spec backup-sim.test.cjs` in this directory
on a trusted development host using Node 24, PowerShell 7.5+ and private
fixed-drive temporary storage. Use synthetic fixtures only. All storage
locations are disposable local directories. The code has no network client,
real credentials, D: destination, attached-drive discovery or scheduler.

## Covered workflow

- Start from the full sealed Phase 1 fixture and the Phase 3 authority with
  two permanent holds, an uncertain attempt and a submitted attempt.
  The first mirror contains the complete G1 archive, database, attempt
  evidence and checkpoint. Verify the uploaded copy independently on readback.
  Bootstrap requires verified G1-only source evidence and an empty destination.
  A G2 source stops before creating any destination reservation or object.
- The trusted simulation keeps an ordered hash chain in a separate directory.
  Reserve each unique object name and digest before transfer. Refuse overwrites.
  An object with missing or inconsistent data cannot satisfy its reservation.
- During the one supported Submitted to Accepted transition, automatically
  transfer the pending intent, exact change and sealed decision in order.
  A local decision file is only staging for this simulation. The authoritative
  decision is the complete matching remote object and independent reservation.
  Use only the simulator recovery interface after an ambiguous transfer.
  Read back the decision and its dependencies before the primary SQLite commit.
  Transfer the resulting G2 checkpoint and reconstruct against its manifest
  before returning success. On error preserve the original evidence and stop.
- A fresh recovery process receives only the simulated remote directory and
  independent hash chain. It never calls a sender or recipient. A lost reply
  may leave a valid decision. Inspect it without repeating the operation.
  An incomplete change or bad decision blocks recovery. A missing G2 object
  with an outstanding reservation also blocks recovery. Never roll back to G1
  to resolve uncertainty. All recovered states prohibit dispatch.
- A simulated UTC clock drives one local copy per hour, a full remote copy
  during the midnight hour, and a weekly copy at the seven-day boundary when
  a simulated drive is attached. Slots start at Unix epoch. Repeated calls
  in a slot check the saved digest. There is no catch-up scheduler. A G2
  full copy includes G1 plus the entire G2 change and checkpoint. Historical
  copies are for inspection only. A failed new copy cannot replace a prior one.
  No pruning runs, including for unresolved work.
- Validate the common local source before attempting any destination. Open
  each due destination separately. A cloud outage cannot cancel the hourly
  or attached weekly copy. Only the nightly job requires matching remote
  evidence. Report all failures together after checking the remaining jobs,
  with completed slot names kept separately. Never retry an ambiguous upload.
  Historical copies always require reconciliation and cannot enable dispatch,
  including when the remote decision is unavailable.

## Limits

This test uses one trusted writer, one acceptance and no other live state
transitions. It does not establish that Microsoft 365 supports append-only
writes, independent retention, unattended access, quota, throughput or
rollback detection. Real hardware loss, power loss and directory durability
are outside the proof. Replacing both the simulated anchor and all stored
objects with a matching old set cannot be detected. A production design needs
independent control of the latest anchor, single-writer enforcement, protection
for every state change, stable backup capture, access and retention review,
reconciliation of partial transfers and a separately approved restore drill.
Do not connect this fixture to a live tenant or production dispatcher.
