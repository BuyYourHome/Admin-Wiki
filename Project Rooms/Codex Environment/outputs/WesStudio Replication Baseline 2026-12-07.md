# WesStudio replication baseline — 2026-12-07

## Readiness decision

Core setup preparation is refreshed. A new target may begin the identity/authorization and inventory stages; no target is yet authorized or verified by this report. Publication of the pending shared-main commit queue remains a separate decision. Unattended messaging, connector sign-ins, and live business workflows are not certified by source synchronization.

This is a current observational supplement to [[Project Rooms/Codex Environment/outputs/WesStudio Baseline Inventory]], not permission to install every application or downgrade a target to these versions. The July baseline is historical. Use supported releases approved for the target; installed versions below are not an independent support-status check.

## Observed source machine

| Item | Observed value |
| --- | --- |
| Computer / Windows profile | WESSTUDIO / `C:\Users\wesbr` |
| Hardware | Microsoft Surface Laptop Studio; Intel Core i7-11370H; 15.8 GB RAM |
| Windows | Windows 11 Home, 64-bit; 10.0.26300, build 26300 |
| C: capacity / free | 475.7 GB / 186.8 GB |
| Canonical source | `C:\Codex\Wiki Files`, branch `main`, BuyYourHome/Admin-Wiki |
| Codex Desktop | OpenAI.Codex 26.1201.5006.0 |
| Git | 2.54.0.windows.1 |
| LibreOffice | 26.2.3.2; `C:\Program Files\LibreOffice\program\soffice.exe` exists |
| Chrome | 158.0.8127.108; `C:\Program Files\Google\Chrome\Application\chrome.exe` exists |
| Obsidian | 1.12.7 |
| Microsoft 365 Apps for business | 16.0.20527.20194; target license and account still require confirmation |
| Optional GitHub Desktop | 3.6.4 observed; not required merely because it is installed here |

Hardware/app inventory required the approved normal-Windows-identity read-only path because managed CIM/Appx reads were denied. Normal managed repository and hash commands worked. No Windows security, account, application, worker, queue or readiness setting was changed.

## Source and installed skills

- Initial live fetch: local main 6 ahead / 0 behind GitHub. Pending commits were `d69a12e8`, `1a0fa97a`, `01c696a9`, `c3a2d569`, `860e9c2f`, `7f3990d0`, all Haig Point setup/design or its Jean handoff. Their existing no-push restriction requires explicit publication confirmation; they were not altered.
- Two pre-existing Dashboard edits were preserved: `Project Rooms/Dashboard/site/index.html` and `project-rooms.js`. They are not part of this baseline or the push queue.
- Used the approved `C:\Codex\Wiki Files\tools\sync-codex-skills.ps1`, with explicit canonical source and `C:\Users\wesbr\.codex` target. Resolved replacement targets were checked to remain under that user's installed skills root and not be directory reparse points.
- Post-sync: all **46 canonical skills, 111 source files** matched installed SHA-256 hashes; no extra files within those 46 installed folders. Unmanaged/system/legacy top-level skill folders were not deleted or certified.
- This verifies installed file content, not that an existing chat has reloaded it. Start a fresh session after syncing on the target.
- Do not clone the source user's `.codex` profile, credentials, plugin caches, connector sessions, runtime caches, worker state, machine SID pins or task IDs. Let supported target setup provision its own runtime and obtain its own account consent.

## Ordered target gates

1. Confirm exact computer, intended Windows login/profile, assigned person, business Microsoft 365 identity, designated GitHub identity with repository access, role, and authorized access method. Never default to Wes's personal login.
2. Inventory the target, free space, installed apps, licenses and existing work. Install only target-approved missing prerequisites.
3. Use [[Project Rooms/Codex Environment/outputs/Target Computer Setup Checklist]] and the verification report template. Keep the repo at `C:\Codex\Wiki Files`, main, canonical remote; fetch and fast-forward only. Stop on dirty/diverged target work.
4. Verify ownership/ACLs for the intended profile. Open the saved Codex project named **Wiki Files**, exact canonical source path, and verify a normal managed read-only command.
5. Sync the target's installed skills only from the current approved source; compare complete file hashes, then start a fresh session. Do not use skill counts alone.
6. Obtain target-specific connector sign-ins/consent and test each role-required capability. Source/plugin presence is not access verification.
7. Hand role-specific chat setup to Create PR **Min PR Set**. Register target-local task identities; do not reuse another computer's task IDs. Scheduled jobs, worker installation and security changes retain their exact approval requirements.
8. Treat unattended operation as a separate gate: test from another authorized machine with a new scoped synthetic, natural notification and recipient-authored lifecycle, no manual opening/pasting. Preserve old assisted tests; never replay them as proof.

## Explicit limitations

The October 9 Codex Environment validation completed after Wes opened its unloaded chat. It is **assisted recovery**, not unattended wake-up success. The later dispatcher source documents release 0.4.10, but this refresh did not deploy/repair workers or verify an unattended wake path. The historical recovery checklist and role-specific workflow blockers remain in force.

Required before target setup: target identity/role and exact setup authorization. Required before latest-source replication: explicit publication decision for the pending shared-main queue. No invoice, email, payment, workbook, automation, remote-machine or business action was performed.
