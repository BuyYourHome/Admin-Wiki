# OFFICEASSIST recipient pickup rollout

Use the [production plan](production-plan.md) for scope. This release lets Email Monitor and Invoice Entry take one eligible request during an existing turn. Keep dispatcher 0.4.16 disabled, the Doc Scan hold and Capital One retirement intact and the Email Monitor heartbeat unchanged. No worker upgrade, CLI call, room opening, new schedule or synthetic delivery is needed.

## Before publishing to main

Get a fresh, passive report from the existing **PR Messaging Dispatcher - OFFICEASSIST** chat. Without loading or prompting either owner, report the current Eastern time, exact thread IDs, active turns, timing of the next heartbeat, disabled worker status, Git revision and local changes. Check the registered `BuyYourHome-SyncGithub` action, next run, logon trigger and any active sync. No queue access, installation, repair or schedule changes are needed for this report.

The [standard scheduled runner](../../sync-github/Invoke-SafeAdminWikiSync.ps1) runs [full skill synchronization](../../sync-codex-skills.ps1) after a fast-forward unless configured to skip it. A push can therefore cause installation on a later automatic pull. Confirm a quiet interval on all affected machines before publishing. Keep direct work available until then. During that interval verify backups and local work first, publish the reviewed commits, then fast-forward the clean OA checkout to that revision with Git alone. Verify that no sync or owner turn intervened. Never force a pull, replace unrelated skills, or rely on a dirty checkout to prevent deployment.

## Read-only comparison

Use the existing **PR Messaging Dispatcher - OFFICEASSIST** chat under non-elevated `OfficeAssist\OfficeAssistLogin`. Obtain the reviewed full commit ID from WVE independently of the local checkout. Preserve unrelated work. Apply the published revision to local `main` only when both rooms are between turns. Never replace files during a direct session, heartbeat or invoice operation. If either room is busy or its activity is unknown, wait for a verified quiet interval.

Replace the quoted placeholder with that commit ID. Run this from the reviewed checkout in 64-bit Windows PowerShell 5.1.

```powershell
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "C:\Codex\Wiki Files\tools\pr-messaging\release\Inspect-RecipientPickup.ps1" -ExpectedCommit 'REVIEWED_40_CHARACTER_COMMIT'
```

Save the exit code and JSON locally. For the revision including the development command channel, expect exit 0, `scope=OfficeAssistReadOnly`, the supplied revision, 22 files, 15 parsed scripts, 1 hold for Doc Scan and an evidence digest. The comparison checks the disabled task, local installation, registrations, journal and submission evidence. It never reads the central queue or determines chat activity. `approved=false` is expected. A source-only report cannot establish machine readiness.

Check both installed Invoice Entry helpers against the reviewed sources. A missing or changed helper is a separate discrepancy. Keep the rollout paused and preserve the owner's copy. The built-in safety check compares both installed skill files to the checkout before any owner pickup. During the disabled rollout keep the two procedures together. A Git update by itself does not authorize traffic.

| Installed status | Action |
|---|---|
| `Match` | Leave that file alone. |
| `LineEndingsOnly` | Use the exact checkout bytes for the final comparison. |
| `Different` | Compare the two files. Preserve any local-only work and resolve unexplained differences before replacement. |
| `Absent` | Check the installation and required support files. A lone Markdown file cannot reconstruct a missing skill. |

## Install and verify only the two procedures

1. After deployment is authorized, confirm both rooms remain between turns. Verify current source and installed SHA-256 values against the comparison. Keep a verified backup of each changed original in protected local storage outside Git and synchronization folders. Record any original absence.
2. Copy only `skills\email-monitor\SKILL.md` and `skills\invoice-entry\SKILL.md` to their corresponding paths under `C:\Users\OfficeAssistLogin\.codex\skills`. Stage each changed file beside its target under a unique name, verify its hash, then replace only the unchanged target atomically. Publish a missing file without overwriting. Preserve all scripts, templates and other skills. Avoid the general `tools\sync-codex-skills.ps1` here because it replaces every matching skill directory.
3. Repeat the same comparison with `-RequireInstalled` appended. Require exit 0, unchanged revision and local evidence, two `Match` results and `installed_match=true`. On their next normal turns, have the two existing owners read their updated procedures before relying on pickup. Disk checks cannot confirm what a running chat has loaded.
4. If interrupted or verification fails, pause use of the changed procedure and inspect both actual targets before any further write. While the rooms are quiet, restore only changed files still matching the deployed bytes from the verified backups. If originally absent, set aside just the new verified file. Verify the original hashes or absence. Preserve unexpected edits for owner review. Leave receipts, business effects, journals, holds and scheduling untouched.

## First real item

Use the [owner instructions](recipient-operations.md) for one existing authorized independent request in the owning room. Verify its original source, exact dispatch, payload, dependencies, approval scope and prior actions. Confirm one durable receipt and follow the item to its documented outcome. Check any required return against its parent and any email against Sent Items. A receipt alone proves intake. An unresolved or uncertain action stays protected without replay. Continue the next independent item at a safe stopping point, preserving Wes's direct priorities.

Record the first verified business outcome and remaining exceptions separately. Check once more before ending the turn. Later arrivals wait for the next legitimate turn. Email Monitor keeps its heartbeat and missing-receipt alert duties. Invoice Entry has no verified recurring trigger, so report only the pickup actually observed.
