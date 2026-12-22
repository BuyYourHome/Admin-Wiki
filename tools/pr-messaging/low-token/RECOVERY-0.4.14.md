# OFFICEASSIST recovery — USE ONLY IF ROLLOUT FAILS

No recovery or rollout is authorized by this document. The candidate's UpgradeLive and RestorePrevious paths never enable scheduling. Restoring an action never restores its prior enabled state. Resume is a separate explicit Wes decision after all checks pass.

Paste into the existing OFFICEASSIST dispatcher chat if an authorized rollout fails:

```text
USE ONLY IF ROLLOUT FAILS

Keep BYH PR Messaging Worker - OFFICEASSIST disabled. Verify new ticks
are prevented; do not stop an existing instance or kill its manager process.
Do not register an enabled task/XML snapshot or restore an old enabled state.
Wait for all registered instances and manager processes to finish. Do not
close SMB handles. If idle cannot be established, keep scheduling disabled.

Preserve the CURRENT journal, markers, owner, config, record and attempt
evidence. Never replace them with older runtime backups. Reconcile every
uncertain claim using the exact authoritative record and submission evidence.
Do not resend, recreate, clear, reset attempts or perform invoice work.

For recovery to 0.4.13, verify the pre-rollout code snapshot and its recorded
hashes. Restore the matching complete manager/dependency set only while idle:
Manage-ProjectRoomMessage.ps1, Message-Integrity.ps1, low-token/Common.ps1,
low-token/Canary.Guards.ps1 and low-token/Manager.Extensions.ps1.
Verify every restored hash, the config's manager hash, worker/package/adapter
pins, task action/identity, owner/generation, destination pins and state path.
Missing snapshot or expected hashes means recovery remains blocked.

Check the selected config's exact Codex CLI path. If it is missing or its
hash differs, the restored config is not runnable. Do not copy another binary
into the obsolete path or hand-edit the pin. Review the current registered
signed Codex executable as OfficeAssistLogin and use only a reviewed guarded
installer to refresh the pin. UpgradeLive can repair forward to a fresh
versioned package, but it must leave scheduling disabled throughout. Preserve
any incomplete version directory/config as failure evidence; do not delete
it or bypass ReleaseAlreadyInstalled to force another installation.

RestorePrevious is for a previously verified bundled package; it refuses
unbundled 0.4.13. It switches only the action and always stays disabled.
Legacy Rollback removes the worker/owner and is not a previous-package restore.

Report verified code/package/CLI hashes, preserved state, unresolved claims,
and final Disabled status. Request separate explicit Wes authorization to
resume only when the selected package and signed CLI are verified, no old
process remains, and every uncertain claim is reconciled. Any failed or missing
verification requires scheduling to REMAIN DISABLED. Only after that separate
authorization enable the existing task and observe natural ticks. Do not force
a run or retry an invoice.
```
