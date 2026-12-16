# Phase 1 · offline legacy history import

Use Node 24 and PowerShell 7.5 or later from a trusted checkout on a private
fixed-drive development host. Run `node --test --test-reporter=spec legacy.test.cjs`
from this directory. No live data, SQL server, scheduling, mail, network,
Codex executable, permissions or legacy worker are needed. The temporary
database has no grant, candidate, release, notification or activation path.

## Development input contract

The earlier stage.cjs proof remains a frozen test. legacy.cjs accepts a
variable-size, in-memory synthetic bundle. importSnapshot(input, pin)
creates a new disposable snapshot. reconcile(dir, input, pin) is the
only supported restart and second-import operation for the same snapshot.
It audits every row in a read-only transaction. Never merge two databases.

- revision is a dev- prefixed label. policy supplies the expected test
  identities, owner generations, registry routes and two precise hold bindings.
  The trusted test driver supplies a separate SHA-256 over the revision, policy
  and sorted [source slot, kind, host, raw digest] list. Input order may vary.
  Changing the source and calculating a new digest is not independent approval.
- Each source has a unique physical slot and its original bytes. Supported kinds
  are record, spool, fragment, journal, marker, cli and holds. A journal is a
  schema-2 envelope for each host. The synthetic schema-1 register includes the
  two protected dispositions, host, owner, SID and generation. No file paths or
  shell commands are obtained from those inputs. The test driver adapts
  fictional registrations and markers to these shapes.
- Source bytes, hashes, attempts in ordinal order, receipt and result fields,
  references, authorization, events, status history and disposition evidence
  remain recoverable from the source blobs. The history projection uses physical
  slot and ordinal. Central and journal attempt IDs share a case-insensitive
  collision check. Their message and attempt IDs must match exactly to join.
  A closed NotClaimed row requires explicitly null submission timestamps and
  evidence, no matching central attempt and no attached signal. Only the exact
  synthetic marker notice, task and argument sequence qualify in this fixture.
  No executable or argument is run.
- The canonical PowerShell integrity library supplies four legacy hash methods,
  bound and legacy receipt checks, terminal outcome and closure checks. The
  verifier receives base64 synthetic bytes on stdin. Unparseable artifacts,
  duplicate properties, precision-sensitive numbers and unsupported records
  go to quarantine without changing source bytes. Broken required journals,
  a missing or conflicting protected hold, or a mismatched inventory abort the
  import. Preserve the original input and investigate before rebuilding.
- The two permanent vetoes remain distinct from transport history. An unknown
  planned claim is never converted into a central attempt. A submitted attempt
  is never turned into acceptance by a marker or CLI output. No retry is
  possible here, even with an empty veto table. Conflict, quarantine and
  unresolved evidence must be reconciled before any downstream use.
- Quarantine is separate from administrative retirement. Identical spooled
  intake cannot override central history. Conflicting message, dispatch or
  attempt identities retain distinct evidence. Related results require a
  matching reverse route and terminal parent. No business status is inferred.
- DDL, blobs, projections, holds, vetoes and inventory are committed together.
  After interruption, preserve partial files and rebuild a fresh directory from
  the same verified source. The interruption test reopens the full rebuild
  read-only and compares its database digest with an uninterrupted import.
  Do not repair, resume or activate a partial file.

## Limits

These are development checks. Fixture generation, simulated authorization,
policy, hold shape, historical timestamps and synthesized journal rows are not
a live export or a verified conversion of all actual machines. The fixture
includes additional conflicts beyond the frozen 141-message test. Do not
compare its quarantine count with the production inventory. Exact legacy
actions pinned to specific production IDs cannot be positively exercised with
fictional IDs. The common verifier rejects unsupported evidence. File ownership,
SID authentication, writer fencing, stable source capture, externally protected
generation history, recovery after host loss and production release approval
remain separate gates. No live conversion or release of staged work is provided.
