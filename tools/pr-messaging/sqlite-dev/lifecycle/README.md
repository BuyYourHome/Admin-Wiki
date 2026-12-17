# Local SQLite lifecycle development test

From this directory in a trusted checkout, run
`pwsh -NoProfile -NonInteractive -File ./Test-Lifecycle.ps1` using Node 24.
The runner verifies the original local package inventory. It stages the
unchanged transport tests and their dependencies with this authority in
a new temporary directory and runs the additional lifecycle tests here.
All actors and payloads are synthetic. No endpoint, scheduler or production
queue is involved.

## Implementation and evidence

This authority is an isolated derivative of the pinned dev.1 authority.
It uses the parent schema and policy plus lifecycle.sql and registry.json.
It cannot reopen a dev.1 database. Keep the two implementations separate
until review. No existing package manifest, installation or backup changes.
The Project Room Messaging Rule governs the lifecycle and linked returns.
The fixture simulates a trusted shared application and one machine.
A supplied peer represents a role assigned by the test driver. It does
not authenticate an individual chat.

- Send writes a request. The normal worker reserves, authorizes and submits
  once. The synthetic recipient writes its own acknowledgment. The collector
  validates the acknowledgment and relays the Accepted receipt.
- Work lists only that recipient's Accepted and Processing requests in
  stable creation order. The list does not establish business priority.
  Processing requires the exact request identity, payload hash, machine,
  delivered attempt and receipt hash. This leaves the original acceptance
  intact and allows another notification.
- Completed or Failed requires Processing, a summary and evidence reference.
  Failed also requires an exact blocker. Only the stored destination can
  finalize. No business or external action is authorized or performed.
  A missing result route returns ReturnRouteBlocked and leaves Processing
  intact. Duplicate finals are idempotent and conflicting finals fail.
- The final state and one reverse result message commit together. A distinct
  deterministic return ID links the original message, dispatch and hash.
  Result messages use the ordinary transport and cannot generate another
  result. Both return routes and request routes retain the hold checks.
- Outbox lists the sender's own requests. GetResult verifies the stored
  relationship and returns Waiting until the source accepts the result.
  Repeated lookups return the same evidence without another action.
  Receipt and result identities remain distinct. The source must separately
  authorize any subsequent work.

The integrity-first fixture audits all messages within each request.
No performance or scale claim follows from these tests. Live routing,
Windows authentication, real recipient execution, independent backup
coverage and production use are outside this test.
