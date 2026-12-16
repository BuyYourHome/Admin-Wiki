# SQLite dispatcher 0.1.0-dev.1

December 16, 2026 • WES-VIDEOEDITOR • Local development review only

[Run instructions and recovery procedure](../../../tools/pr-messaging/sqlite-dev/README.md)

## Scope and sources

This is the first local package of the synthetic outbound-pull design. The existing
production messaging rule, worker, owner and deployment process remain unchanged.
The version is on a separate development track from the installed low-token worker.

- OA 15, 16 and 19 informed the disposable workspace request, independently produced
  acknowledgment and separated collector. The test recipient is a process.
- OA 25 through 30 informed the SQLite schema, exact grant and session binding,
  competing pull clients, unresolved-attempt isolation and receipt lookup.
  The source OA 30 authority SHA-256 was
  24CA4530787EF66573DBA3FE092F745B9B91B3540BD5F90474B42A5834F646ED.
- OA 30 ran two clients for four hours against the earlier disposable Windows
  transport. Its 15 simulated submissions yielded 15 acceptances and one separate
  uncertain attempt. That run predates this source package. The new suite repeats
  the scenario in compressed form and tests real local process boundaries separately.
- The canonical [[Project Room Messaging Rule]] governs the distinction between
  transport acceptance and business completion. No business processing is included.

## Conflicts resolved

The prior test listeners used per-run identities, synthetic fault scripts and
temporary named pipes. None is a deployable host. This package separates the
authority, explicit development policy, worker, recipient, collector and local
IPC harness. GetAttempt now reads the existing receipt inside the authority and
returns a digest for comparison. The diagnostic ledger records successful mutations
only, each bound to the exact attempt. A status lookup cannot append a submission.

The first review found a replay check that omitted the local request body and
nonce. The collector now requires the acknowledgment to contain the entire original
request and compares the digest against the committed receipt. The fake adapter
hands off before the submission report so loss of that response leaves an
acknowledgment available. An acknowledgment alone cannot authorize business work.

## Verification and open gates

25 local tests on Windows with Node 24.24.0. The independent source reviewer
inspected the six source, policy, schema and test files. The reviewer did not run
the tests. The review is scoped to synthetic development. See the package SHA256SUMS
for LF checkout fingerprints. Hashes in the same checkout cannot establish
independent release approval.

Before any production proposal, separately review and authorize the Windows
transport and SID policy, workspace protections and CLI verifier, independent
release trust, installation and rollback, unattended restart and monitoring,
backup consistency and off-host rollback detection, writer migration and
preservation of all existing evidence and permanent holds. Repeat fault and
duration tests against the actual candidate on both machines. The local harness
does not establish cross-machine compatibility, machine-loss recovery, durable
retention, production scale or scheduling performance. No rollout authorized.
