# JENNYS setup verification — 2026-12-08

Status: **local interactive installation verified with documented capability limits**. Publication, target source refresh and authoritative Computers handoff remain pending before the replication rollout is closed. This report combines Wes-supplied local Codex results with directly observed remote UI; it does not certify unrestricted resource access, every workflow or unattended operation.

## Confirmed identity and repository

- Authorized target: JENNYS, assigned to Jenny; Windows user `JENNYS\Jenny`, profile `C:\Users\Jenny`.
- Intended Microsoft 365 identity: `Jenny@BuyYourHomeLLC.com`, explicitly confirmed by Wes.
- GitHub: shared `BuyYourHome`, approved by Wes for all computers on December 7. Jenny's Credential Manager lists that username; a fetch completed without error. The GitHub connector independently reported authenticated username `BuyYourHome` and repository read access. The fetch alone does not prove which credential was used.
- Canonical repo: `C:\Codex\Wiki Files`, remote BuyYourHome/Admin-Wiki; main clean at `4c60e83dd16acedc36808f16a0f7ed1934a49067` in the latest target report, 0 ahead/behind cached origin/main. No new live target fetch was part of that report.
- Saved project: Wiki Files, ID `e732baad-16ec-4aa8-b8f6-85d5268f2df4`; primary source `C:\Codex\Wiki Files`. Initial chats retained an incorrect OneDrive cwd. After correction, a newly created project chat returned the canonical path using default Get-Location, without selecting/changing directories. No old folder was deleted from disk by this workflow.
- Local target report: all 109 files across 46 installed managed skill folders matched that target checkout by SHA-256. This is not proof of matching newer unpublished WESSTUDIO commits.
- Normal managed PowerShell, Git, reads and hashes passed without elevation. Windows 11 Pro; initial Codex 26.1201.5006.0; Git 2.56.1.windows.2. Latest reported free space: 299.16 GiB of 473.68 GiB.

## Confirmed workstation role

Wes specified general office administration, Jenny's Drawings and property work on December 8, with access to everything and **no specialized Project Room hosted on JENNYS**. Treat this as a general interactive workstation with access to all wiki-managed skills and approved business resources, not a new dedicated owner/dispatcher destination for every room. Do not duplicate or relocate specialized PR ownership, register substitute tasks, or install workflow workers/schedules merely to provide access. No new unattended job was requested by this role decision.

The shared Wiki Files project remains the source context for user-initiated work. Specialized durable edits and cross-PR handoffs continue to follow existing ownership/routing rules. Broad access does not override resource permissions, source-specific privacy, action approvals, or platform safeguards. Existing connector identities remain recorded separately and unchanged; their effective resource scopes still need verification. This decision does not authorize account, sharing, permission or tenant changes.

## Apps and desktop account observations

| Component | Evidence/result |
| --- | --- |
| Git, Chrome, Word, Excel, PowerPoint, classic Outlook, OneDrive, Teams | Present according to Jenny's local read-only verification. |
| LibreOffice | Local installation report verified 26.8.3.1 machine-wide after Wes answered its exact approval question. |
| Obsidian | Local installation report verified 1.15.1.0 in Jenny's profile. Wes confirmed opening the canonical `C:\Codex\Wiki Files` vault and Admin Home after the guided steps. |
| Word | Direct remote UI showed Jenny Hollinger Browning / Jenny@BuyYourHomeLLC.com and Microsoft 365 Apps for business subscribed to that identity, with no visible activation warning. Version 2610, build 20527.20194, Monthly Enterprise Channel. No account/license change made. |
| Classic Outlook | Jenny's local report verified Jenny's address in the running desktop app and default profile. |
| Teams | Direct remote profile menu showed Jenny Hollinger Browning / Jenny@BuyYourHomeLLC.com in Buy Your Home. No sign-in/status setting changed. |
| OneDrive | Direct remote panels separately showed Personal and Buy Your Home, each Backed up and synced. Business saved identity was verified as Jenny by the local report; Word's connected business OneDrive/Sites also showed Jenny's address. No sync settings changed. |

Connector identities are separate: local report found Outlook connector context OfficeAssist@BuyYourHomeLLC.com and Teams connector context WesWill@BuyYourHomeLLC.com. These are not evidence that Jenny's desktop apps use the wrong identity. No connector was disconnected, replaced, or granted new access. Intended connector use and identity scope must be settled before role-specific business execution; sharing GitHub does not authorize sharing other identities.

## Synthetic runtime smoke tests

Wes supplied Jenny's local Codex results on December 8:

- Bundled workspace dependency load, Node.js and Python execution: PASS.
- Synthetic DOCX creation/reopen with exact text verification: PASS.
- Synthetic XLSX creation/reopen with text/numeric verification: PASS.
- Browser: local report confirmed the in-app browser opened public Example Domain without sign-in or submitting data. This does not prove Chrome-control availability.
- Presentations: local report confirmed a synthetic one-slide PPTX was created outside Git, reopened, text checked, rendered to PNG and visually inspected: PASS.
- LibreOffice DOCX-to-PDF: managed attempt failed with exit 3221226505 (`0xC0000409`). An approved outside-sandbox retry used a fresh temp folder outside Git and an isolated LibreOffice profile; LibreOffice 26.8.3.1 exited 0. PDF reopened with one page and expected text.

Classify conversion as **verified through the approved outside-sandbox path**, not managed-only success or proof of unattended automation. Preserve the specific execution-path limitation; no security weakening, global runtime installation, real business document, or repo modification was needed for the tests. Exact scratch paths/logs were not supplied here, so a later automated workflow must verify its own supported path rather than assume this test grants blanket unsandboxed authority.

## Final local configuration and protection reports

- Local Git author was set and verified as `Jenny Hollinger Browning <Jenny@BuyYourHomeLLC.com>` using repository-local settings. Git author identity is separate from shared GitHub authentication. Target working tree remained clean; no commit/push occurred there.
- Active Malwarebytes protection: local report confirmed its service and protection, file-filter, web-protection and anti-exploit drivers were running. Separate `fltmc` inspection was denied (`0x80070005`), so that inspection is not claimed as passed. Defender was stopped with real-time protection off; no security setting was changed, and Defender being off is not by itself treated as failure when the reported third-party protection is active.
- Calendar connector: unavailable in Jenny's chat. Default desktop Outlook Calendar folder presence was previously confirmed, but no appointments were opened and no calendar operation was tested. Do not claim calendar connector capability or install a substitute without authorization.
- Repository/ACL check: local report confirmed `JENNYS\Jenny` owns both `C:\Codex\Wiki Files` and `.git`, has Modify through Authenticated Users and owner rights to read/change ACLs in the normal non-elevated Windows session. Administrators Full Control is inactive in that session; sandbox `.git` write restrictions are separate. No permission repair is needed from this evidence.
- Firewall: local report confirmed Domain, Private and Public profiles all enabled. The query succeeded outside the sandbox. No firewall/security settings were changed.

## Remaining gates and continuation

- Local installation checklist checks for repo ownership/ACLs, firewall, Git author and canonical Obsidian vault are now verified above. Calendar connector and managed LibreOffice limitations remain disclosed; no unattended service-host role is requested for JENNYS.
- Target source/installed-skill refresh only after the approved publication/update procedure; no pull over dirty target work.
- Workstation role is confirmed above. No specialized hosted PR/Min PR Set ownership duplication is needed. Verify approved connector resource scopes and disclose their actual identities before business use; do not silently substitute a Jenny identity or expand permissions.
- Browser and presentation smoke tests passed above. Connector access was reported verified for the resources checked, not universally for every resource. Calendar connector remains unavailable; no email, payment or workbook posting smoke test is authorized.
- Unattended cross-machine messaging remains a separate validation gate; prior assisted recovery is not proof of automatic wake-up.
- Computers owns authoritative inventory/readiness. Its expected `config\pr-messaging-manifests\computers.json` was absent when inspected; no automatic handoff/delivery is claimed and no substitute task or manifest was created. The handoff below is prepared, not delivered.

## Prepared Computers handoff and publication continuation

- Destination: existing Computers task `019f96e9-c663-7550-bf20-5829f6cb6c88`, per current routing map. Request: reconcile its JENNYS inventory using this report; preserve unknown hardware details and distinguish local verification from unrestricted/automated readiness. No owner files were edited here.
- Outcome to record: JENNYS / Jenny / `C:\Users\Jenny`; Windows 11 Pro; intended business identity Jenny@BuyYourHomeLLC.com; shared GitHub BuyYourHome; general office/Jenny's Drawings/property workstation, no specialized hosted PR. Core apps, canonical Wiki Files project/vault, managed commands, exact local skill checks, synthetic document/spreadsheet/browser/presentation tests, active third-party protection and enabled firewall verified with the specific limitations above.
- Remaining rollout step: publish the approved shared-main queue, then perform a safe target fetch/fast-forward and skill sync only from a clean target checkout, and verify the fresh default-cwd session/hashes. Do not repeat installations or change accounts/security/automation merely to update source instructions.
- Publication decision `CE-JENNYS-PUBLISH-20261208-001`: source main was 16 ahead / 0 behind after live fetch before this closing evidence commit. The next queue includes this commit: 17 total, comprising Jenny/Codex Environment setup evidence/shared-account policy and existing Haig Point documentation. Dashboard edits remain uncommitted and excluded. No push is authorized by this report itself. If the queue changes, re-review before publishing.
- Resume on exact approval: revalidate queue and remote ancestry, push without force, verify GitHub, then guide the clean target update and reconcile the Computers delivery path. Calendar access is not invented and the original assisted wake tests are not replayed.
