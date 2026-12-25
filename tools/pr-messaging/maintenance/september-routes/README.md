# September 9 routing corrections — offline review

Scope is limited to the original Josh September 4 and 8 requests and the Wes/Tim approval request. The Truist notice is excluded. Each completed correction references the earlier request whose dispatch ID omitted the prmsg- prefix. Legacy receipt dispatch IDs were absent. Preserve them as observed.

Run Test-SeptemberRoutes.ps1 with PowerShell 7.5+ and -BeforeDirectory pointing at a directory containing the six pinned record files. The test reads only those files. Never store record files or projected JSON in Git. New-SeptemberReview.ps1 creates an isolated temporary source tree, verifies LF-normalized baselines and adds the proposed guards there. Do not install that tree. Its ID reservations are unconditional in the preview, including against stale copies. The tests use an artificial decision digest, simulated prerequisite evidence and in-memory backups. They exercise the manager's offline Send veto with temporary queue and spool paths. They do not launch the worker or validate scheduler state.

New-PrSeptemberProjection returns a proposed record in memory only. The original Queued state, zero attempts, payload and original event are retained. The closure, added event and update timestamp distinguish administrative retirement from delivery. No standalone production writer or live manager action is enabled.

## Separate deployment review required

Before any application, obtain scoped approval and review integration with WVE. Require a verified Dispatcher identity and original record backups. Under the canonical queue lock, require fresh independently measured disabled task and zero activity, no journal or submission evidence, exactly the linked correction and no conflicting children. Bind the approved decision to the exact pair and check both byte hashes again immediately before atomic publication. Reject stale or incomplete evidence. Never substitute test evidence for these checks.

Verify the closure, untouched correction, preserved history, outstanding status and vetoes by readback. Stop on uncertainty without retry. Keep the dispatcher disabled. Coordinate all consumers and release pins before enabling any change.
