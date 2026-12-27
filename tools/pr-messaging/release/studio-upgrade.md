# WESSTUDIO dispatcher maintenance

WESSTUDIO reported a disabled 0.4.8 task with zero instances at 9:35 p.m. Eastern on December 26, 2026. The missing CLI, manager mismatch and older installed room instructions are expected in this snapshot. Jean is registered locally but has no worker pin. Follow [Jean and Create PR pickup](studio-pickup.md) for the separate owner workflow.

## One read-only comparison on WESSTUDIO

Use the existing WESSTUDIO Dispatcher under the normal, non-elevated `WESSTUDIO\wesbr` account. Verify the approved Git revision, quiet rooms, no synchronization or worker, disabled task and unchanged backup inventory. Recheck all 26 saved copies against their original inventory and paths locally. Preserve both original exports. The enabled export has SHA-256 `32927AF7B98D530BC0A4133F6FC0C3F332FA725DDFE04CE518E905D228F10A01`. Never import it for rollback.

From `C:\Codex\Wiki Files`, inspect [the preview](Preview-StudioUpgrade.ps1) and verify its Git blob at the approved revision. Check execution policies in 64-bit Windows PowerShell 5.1 before and after either operation. WESSTUDIO reported all five scopes undefined and the default restricted. For that baseline, use `RemoteSigned` only in the child process as shown. Respect Group Policy, saved policies and approval controls. Stop on a changed policy or a blocked launch. Never change saved policy or unblock files.

```powershell
& 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\tools\pr-messaging\release\Preview-StudioUpgrade.ps1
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

## Install alongside the disabled task

On December 26 at 9:57 p.m. Eastern, WESSTUDIO reported a successful preview at `bb286cf9`. Both XML representations matched the disabled backup. The task still uses 0.4.8 and 55 seconds. WESSTUDIO verified 26 backup copies independently and matched 25 contents in the preview. The 20 reviewed inputs matched after line-ending normalization. WVE could not reproduce WESSTUDIO's exact raw package and inventory hashes from its checkout. Keep both raw pins machine-specific. Do not substitute WVE bytes or alter line endings.

Only after Wes approves the exact release and side-by-side installation, confirm the existing Dispatcher identity, quiet window, clean approved checkout, no active sync, disabled task, zero instances and unchanged backup. Use a direct fast-forward to the approved commit without skill synchronization. Review [the installer](Install-StudioSideBySide.ps1) against the published Git blob. It repeats the preview internally before creating files. Do not start another standalone preview.

```powershell
& 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\tools\pr-messaging\release\Install-StudioSideBySide.ps1 -Install -ExpectedConfig '3005D4EC05B86ADB989A28A78582679BF43D848375C6CCDFC94DACE5ED018BA7'
```

Require exit 0, `SideBySideOnly`, nine verified files, configuration matching the command, package `2481b2f5fe9ad5435ee972068dab7c81bcb7b4bc44c0861fa3889e312dcc2b4d`, and `postcheck=PASS`. Verify the selected 0.4.8 action, disabled state, 55-second clock, zero instances, XML, permissions, 22 journal entries, nine markers and both original skills independently. Return compact JSON, exit status and Eastern time.

If interrupted, preserve the evidence. Report the first error, which of `0.4.13.pending` and `0.4.13` exists under the local releases directory, and the actual task state. A failure after the directory rename can leave a complete but unverified release. Do not repeat, remove files, select a release, enable a task, run a worker or process any messages. If a fingerprint differs, report the observed and expected hashes only. A separate decision covers any task selection.
