# WESSTUDIO dispatcher maintenance

WESSTUDIO reported a disabled 0.4.8 task with zero instances at 9:35 p.m. Eastern on December 26, 2026. The missing CLI, manager mismatch and older installed room instructions are expected in this snapshot. Jean is registered locally but has no worker pin. Follow [Jean and Create PR pickup](studio-pickup.md) for the separate owner workflow.

## One read-only comparison on WESSTUDIO

Use the existing WESSTUDIO Dispatcher under the normal, non-elevated `WESSTUDIO\wesbr` account. Verify the approved Git revision, quiet rooms, no synchronization or worker, disabled task and unchanged backup inventory. Recheck all 26 saved copies against their original inventory and paths locally. Preserve both original exports. The enabled export has SHA-256 `32927AF7B98D530BC0A4133F6FC0C3F332FA725DDFE04CE518E905D228F10A01`. Never import it for rollback.

From `C:\Codex\Wiki Files`, inspect [the preview](Preview-StudioUpgrade.ps1) and verify its Git blob at the approved revision. Once authorized, run the following once under 64-bit Windows PowerShell 5.1 with the existing policy controls.

```powershell
& .\tools\pr-messaging\release\Preview-StudioUpgrade.ps1
```

Return the compact JSON and exit status or the first specific discrepancy. Do not send raw configuration, XML, journal or messages. The script matches required file contents to separate backup copies and checks the pinned inventory digest. The independent 26-file path check covers the complete backup. Compare both installed room instructions with their source hashes before a later, separately approved targeted installation.

The preview checks 20 source inputs from `c9067a77`, allowing only Git line-ending differences for the source comparison. It fingerprints the actual local bytes separately. It rechecks the signed Store executable without launching it, the disabled task, its permissions and the Dispatcher evidence. It returns the proposed configuration and task fingerprints in memory. It makes no registration call and cannot establish that Windows has accepted the proposed XML.

## Review the proposed change

- Use the checkout's 0.4.13 worker, the version required by [validation enrollment](../low-token/installer/Enrollment.ps1). Preserve the owner, generation, production state, journal, nine markers, four destination pins, command mode, one-minute trigger and `IgnoreNew`. Retain the original 0.4.8 files.
- Rebind the manager, adapter, package and signed Store CLI to verified bytes. Keep the task disabled. Change only the three release references in the action and the task limit from 55 to 390 seconds. Require an exact reverse transformation. The worker still has 180 seconds per tick, the adapter 20 seconds and the CLI 10 seconds. The longer scheduler limit cannot establish delivery timing.
- Before authorizing installation, compare the returned fingerprints and evidence to the preserved baseline. If anything changed, review the difference without retrying or changing production. A later installation must revalidate the same inputs and the disabled state, protect the new release separately, and verify the old task and evidence before selection. Restore only the verified disabled task if selection must be reversed. Its old executable pins cannot restore service.
- Do not use `UpgradeLive`. It enables the task, including on error. Do not run a filtered Live tick as a probe. Journal recovery can touch other records before filtering. Existing enrollment requires an enabled task. Resolve that constraint before any isolated validation. Keep Jean pending until the authorized cross-machine check and both [readiness checks](../../../config/pr-messaging-manifests/README.md#two-stage-readiness-check) pass.
- Keep the Smart House ambiguity separate. Preserve the original queued Development & QA kickoff for its owner. No replay, replacement request, skill sync, delivery, activation or business action follows from a successful preview.

Run [the offline tests](../tests/Test-StudioUpgrade.ps1) against this release before publication. They use synthetic configuration and task data and never exercise a live task.
