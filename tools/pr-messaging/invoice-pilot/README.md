# Email Monitor to Invoice Entry pilot · 0.4.16-rc1

**Review only.** This scoped candidate uses the existing shared record transport.
It does not migrate to SQLite or enable the scheduler. No installer, live decision,
configuration, journal, invoice data, CLI binary or credentials ship with it.
The worker, manager, relay and adapter stop at entry. No production run is authorized.

## Sources and limits

- The protected dispatcher review tree at 9a70cca0fbe46718a99b995d8f913fafafd05882
  supplies the manager, integrity code, worker, CLI checks and three manifests.
  The main branch has different manager and integrity code. Compare those changes
  before approving any installed package. The historical source is not proof of
  installed identity. Building requires that Git object on WVE.
- The OFFICEASSIST Phase 1 and 2 reports identify a disabled task, missing
  production CLI, an unresolved planned claim and a separate submitted hold.
  The uncertain outcome remains unknown. The candidate does not close or replay
  either request or change the hold register.
- [[Project Room Messaging Rule]] governs acceptance. The only proposed exception
  covers one separately reviewed synthetic status with one attempt, no business
  action, an exact source and destination, and a maximum 30-minute window.
  Unrelated journal entries stay outside pilot recovery. A hold still prevents
  general dispatch. No automatic room activation or return notification is included.

## Build and test

From the repository root, run `node tools/pr-messaging/invoice-pilot/build.cjs`.
Each build writes a new ignored directory. Check the 17 file hashes in SHA256SUMS.
Package its contents outside the repository. ZIP metadata may differ between builds.

Run Test-Candidate.ps1 in a separate Windows PowerShell 5.1 process. It builds
fresh media and tests an isolated copy using the original fixture manager,
fake adapter and simulated CLI check. It substitutes fixture identity, mode and
pins only in scratch copies. It checks unbound refusal, manifest integrity,
wrong source, wrong target, invalid decision, expiration, normal acceptance,
processing, completion, interrupted submission, late acceptance, restart,
no duplicate submission, unchanged held evidence and late marker rejection.
The simulated recipient uses manager actions. No Desktop turn is exercised.

The independent reviewer should inspect Verify-Review.ps1 and verify its digest
before using it with -Zip (absolute path) and -ExpectedZipSha256 (supplied
separately). It reads the archive in memory without extracting or invoking it.
Expected inventory SHA-256 is
`47cdb854704e9e10783184791e76c4f9fb6a94a85c4250e4bb3d8b82284c2973`.

## Before a separately approved pilot

Reinspect the current signed CLI and file identity, disabled task, release,
canonical owner, manifests, held record and journal versions, retained prior CLI
result, marker inventory and both rooms. Reconcile pending notifications before
activation. Review the exact synthetic payload, unique dispatch ID and authorization.
A future bound build must independently pin those observations and its authorization,
test the protected manager and actual adapter boundary, verify rollback and receive
separate approval. Recheck the full package after any change. If the window expires
or a claim is uncertain, stop and reconcile without replay. Never edit the review
archive in place or install it as a replacement for 0.4.15.
