# SQLite dispatcher 0.1.0-dev.1

Local development only. The PR Messaging Dispatcher owns this package. It has no live mode,
network listener, Codex integration, installer, service, schedule, migration or business handler.
It does not replace the existing queue or the installed worker. Use the canonical
Project Room Messaging Rule for operational work.

## Run on a trusted development host

Use Node 24 with built-in node:sqlite (tested on Windows using 24.24.0). No downloads
or package install. From this directory, verify the files against a separately trusted
Git commit before executing any code. Use a normal non-elevated shell.

~~~powershell
git status --short -- .
node --test --test-reporter=spec regression.test.cjs
node demo.cjs
~~~

Expect 25 tests and a demo with two different synthetic acceptance digests, two held
destinations and zero business results. Each run creates fresh prmsg-dev-* directories
in the current user’s temporary directory. The disposable SQLite file, fixture marker,
requests, submission markers and acknowledgments stay outside Git. Keep them private.
Temporary storage can disappear at process or sandbox exit. Never place real records,
credentials, room registrations or approvals here.

## Components and trust boundary

- authority.cjs owns synthetic.db using schema.sql. One parent serializes requests
  with BEGIN IMMEDIATE, foreign keys and synchronous FULL. No grant leaves the
  request function before commit. The demo checks the exact attempt again from a
  separate database connection before forwarding a grant.
- policy.json fixes synthetic routes, distinct worker and sender roles, owner,
  generation, machine and two permanent simulated holds. Changes require review,
  a new policy digest in the source and a fresh fixture. Missing or changed
  configuration, holds, or the marker block operations. The digest covers the
  parsed JSON serialized by JSON.stringify in file key order. This is a drift
  check within a trusted checkout, not independent approval or rollback protection.
- demo.cjs launches two worker processes per round through local child-process IPC.
  The parent assigns simulated identity and session outside the request body.
  It limits child operations by role. The workers share a disposable workspace.
  The fixture trusts local processes, filesystem, runtime and clock. No OS boundary
  prevents another same-account process from modifying local evidence. The
  authenticated_principal value SIMULATED records this limitation explicitly.
- worker.cjs implements pull, a create-new fake adapter, a separate synthetic
  recipient and a collector. The recipient writes the challenge and exact request
  bytes. Only a matching receipt releases the notification hold. Acceptance leaves
  the message unfinished. No business completion is implemented.
- regression.test.cjs tests concurrent clients, stale reservations, duplicate grants,
  missing evidence, changed payloads, holds, recovery, and the 15-delivery scenario.
  The integrated contention path uses one SQLite owner. It does not test multiple
  independent database writers.

## Recovery procedure for a surviving synthetic fixture

1. Stop on a failed mutation or lost response. Preserve the database, any SQLite
   sidecar, marker and workspace files together. Never initialize over a missing
   database. Do not edit evidence, reconstruct a receipt, or replay a grant.
2. The harness closes the prior connection and calls reopen(dir) on the exact
   temporary fixture. Startup validates SQLite integrity, foreign keys, policy,
   holds, message hashes, consumed reservation identity and receipt bindings.
   If any check fails, isolate that fixture and retain the failure for review.
3. A reservation can be released by its original session or expire after 60 seconds.
   It consumes no attempt. An authorized attempt remains Uncertain without a report,
   even after reservation expiry. GetAttempt and OpenAttempts never return grants.
4. For a submitted or uncertain attempt, the collector checks the exact original
   request, attempt, local marker when a report exists, acknowledgment and stored
   destination. RelayAcceptance can reconcile a missing report with an exact
   matching challenge and acknowledgment. Missing or conflicting evidence stays
   held. No time-based replay exists. Other eligible destinations may advance.
5. After a lost receipt confirmation, the collector uses GetAttempt with the exact
   attempt ID and verifies the stored receipt digest and local acknowledgment.
   It makes no second relay. The tests also check idempotence of an identical
   repeated relay and that read-only lookups append no submission events.
6. Inspect audit() for dispositions and event references. A surviving Uncertain
   attempt must have a null report, no receipt and no second attempt. Preserve
   unresolved evidence for human review. A new demo uses entirely new data.

## Release boundary

The source inventory, differences from OA 30, test evidence and open gates are in
[the dispatcher release note](../../../Project%20Rooms/PR%20Messaging%20Dispatcher/outputs/SQLite%20Dispatcher%200.1.0-dev.1.md).
The local demo is bounded. It does not start the earlier timed Windows test listeners.
