# WESSTUDIO dispatcher maintenance

**Selection complete.** WESSTUDIO reported a successful selection at 8:21:58 a.m. Eastern on December 27, 2026. The later live check confirmed disabled 0.4.13, 390 seconds, zero instances, the approved XML and an intact backup with all 29 inventoried files, including 26 protected copies. Preserve the single-use marker. Do not repeat installation or selection.

The machine reported clean local commit `67c37860` on top of `d7e3b1be`. Its three Computers documents are unrelated to this release. Preserve that commit. The [two-file skill update](studio-pickup.md#update-only-the-two-installed-instructions) passed on December 27 at 4:01 p.m. Eastern. [Jean's unattended return route](studio-pickup.md#jeans-return-route) remains pending.

The steps below document the original upgrade from the disabled 0.4.8 baseline on December 26. That release had a missing CLI and a manager mismatch.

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

## Select the installed release while disabled

WESSTUDIO reported installation at `29242f56` on December 27, 2026 at 8:05:52 a.m. Eastern. All nine installed files and 26 protected copies matched. The selected task remained disabled on 0.4.8 with a 55-second limit. The installation inventory and the proposed disabled XML are the two arguments below.

After Wes authorizes publication and selection, use the existing WESSTUDIO Dispatcher. Repeat the identity, quiet-window, backup, policy and Git checks above. Fast-forward only to the authorized revision without skill synchronization. Verify [the switch](Set-StudioDisabledTask.ps1) against its Git blob and confirm the installed inventory, original disabled XML and permissions still match. Run once from the wiki root.

```powershell
& 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\tools\pr-messaging\release\Set-StudioDisabledTask.ps1 -Operation Select -ExpectedInventory '23a7b505b9533810bc5835759031afc666ae163ce914ce8c57f98b2ef939f27c' -ExpectedXml '52F4BD3DF68140CD8818952108FEAFB232B61314DD896C812EA7B42BF27DCDFD'
```

The script uses [Windows Task Scheduler validation](https://learn.microsoft.com/en-us/windows/win32/taskschd/taskfolder-registertask) before one update of the existing disabled task. The update changes only the three release paths and the task limit. Require exit 0, `DisabledTaskOnly`, `selected=0.4.13` and `postcheck=PASS`. Independently verify the following before reporting the compact JSON, exit code and Eastern time.

- Both XML views match the target fingerprint. The limit is 390 seconds, the interval is one minute, overlap is `IgnoreNew`, the task is disabled and no instance is running.
- The principal and security descriptor remain unchanged. The descriptor SHA-256 is `F6E2C230FB14C4A429887F272888E9619EC0BC74C3C7976D556B743672B6C776`.
- Four pins, 22 journal entries, nine markers, both installed skills and the protected baseline are unchanged. Jean still has no worker pin. Leave Smart House and Development & QA untouched.

Keep delivery off. Skill installation, Jean's return route and [owner readiness](studio-pickup.md) remain separate. Never start the worker, call the CLI or access the queue during this change.

## Interrupted switch and rollback

The rollback guard checks the two original installed skills and their original evidence. After a skill update, restoring the original skill bytes would require separate approval before dispatcher rollback. Preserve both originals and the new copies. Never weaken the guard to accommodate a changed installation.

Each direction creates a single-use `studio-0413-<operation>.started.json` file in the releases directory before attempting the update. It records intent only. On any failure, preserve it and all other evidence. Read back the actual task state, both XML fingerprints, permissions and instances, report the first failure and stop. Never retry or automatically reverse a change.

Only with separate rollback approval, repeat the same checks and command with `-Operation Rollback` and `-ExpectedXml '98A2EF3340345F3A6B37DF15AB8D36F7574D689F6010992E079AE50AD1EDADF8'`. Keep the same installation inventory argument. Rollback requires the selection marker, exact disabled 0.4.13 XML and intact evidence for both releases. A damaged package or unexpected XML requires review. Verify disabled 0.4.8, 55 seconds and zero instances. This restores the old task definition only. Its pinned CLI is missing.
