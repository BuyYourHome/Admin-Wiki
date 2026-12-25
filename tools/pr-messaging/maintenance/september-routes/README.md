# September 9 routing corrections — offline review

Scope is limited to the original Josh September 4 and 8 requests and the Wes/Tim approval request. The Truist notice is excluded. Each completed correction references the earlier request whose dispatch ID omitted the prmsg- prefix. Legacy receipt dispatch IDs were absent. Preserve them as observed.

Run Test-SeptemberRoutes.ps1 with PowerShell 7.5+ and -BeforeDirectory pointing at a directory containing the six pinned record files. The test reads only those files. Never store record files or projected JSON in Git. New-SeptemberReview.ps1 creates an isolated temporary source tree, verifies LF-normalized baselines and adds the proposed guards there. Do not install that tree. Its ID reservations are unconditional in the preview, including against stale copies. The tests use an artificial decision digest, simulated prerequisite evidence and in-memory backups. They exercise the manager's offline Send veto with temporary queue and spool paths. They do not launch the worker or validate scheduler state.

New-PrSeptemberProjection returns a proposed record in memory only. The original Queued state, zero attempts, payload and original event are retained. The closure, added event and update timestamp distinguish administrative retirement from delivery. No standalone production writer or live manager action is enabled.

## Guarded operation candidate

Only the generated review copy of the manager contains AdministrativeRetireSeptemberRoute. Its per-record authorization table is empty. It refuses requests before accessing local evidence or the queue. Neither a hash supplied by the caller nor a test flag can enable the review build.

Test-SeptemberTransaction.ps1 takes no parameters. It creates isolated synthetic cases under a fresh temporary directory. It checks rejection by the unbound manager, then tests the transaction under the canonical queue lock with test-only authority, local evidence and data. The transaction actually writes, flushes, renames and reads back local synthetic files. Tests cover a preexisting start, duplicate child, duplicate dispatch, altered successor, late marker, concurrent change and failure after publication for each pair. They do not exercise live SMB semantics, Windows scheduler or installed evidence.

The candidate holds local upgrade and worker read locks before the queue lock. The preexisting protected backup directory must be AppData/Local/BuyYourHome/PRMessaging/SeptemberRetirement under OfficeAssistLogin. The exclusive before-image is the consumed-start guard. Preserve it and any temporary files on failure. A guard alone does not prove publication. Verify any uncertain outcome by independent readback. Never retry or automatically roll back.

## Separate deployment review required

Before any application, obtain scoped approval and review integration with WVE. Bind the exact approved decision digest per original in separately reviewed source. Check deployed consumer compatibility, installed release pins and the backup directory independently. The operation requires verified Dispatcher identity, pinned local evidence, a disabled task and zero instances, no matching journal or submission evidence, exactly the linked correction and no conflicting children. It rechecks both byte hashes before same-directory replacement. Never substitute test evidence for these checks.

Verify the closure, untouched correction, preserved history, outstanding status and vetoes by readback. Stop on uncertainty without retry. Keep the dispatcher disabled. Coordinate all consumers and release pins before enabling any change.
