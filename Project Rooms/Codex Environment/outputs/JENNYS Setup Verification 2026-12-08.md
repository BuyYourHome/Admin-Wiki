# JENNYS setup verification — 2026-12-08

Status: core installation and synthetic local document tests passed with a LibreOffice execution-path limitation; full role/workflow readiness remains pending. This report combines Wes-supplied output from Jenny's local Codex with directly observed remote UI. It is not a claim of unrestricted or unattended readiness.

## Confirmed identity and repository

- Authorized target: JENNYS, assigned to Jenny; Windows user `JENNYS\Jenny`, profile `C:\Users\Jenny`.
- Intended Microsoft 365 identity: `Jenny@BuyYourHomeLLC.com`, explicitly confirmed by Wes.
- GitHub: shared `BuyYourHome`, approved by Wes for all computers on December 7. Jenny's Credential Manager lists that username; a fetch completed without error. The GitHub connector independently reported authenticated username `BuyYourHome` and repository read access. The fetch alone does not prove which credential was used.
- Canonical repo: `C:\Codex\Wiki Files`, remote BuyYourHome/Admin-Wiki; main clean at `4c60e83dd16acedc36808f16a0f7ed1934a49067` in the latest target report, 0 ahead/behind cached origin/main. No new live target fetch was part of that report.
- Saved project: Wiki Files, ID `e732baad-16ec-4aa8-b8f6-85d5268f2df4`; primary source `C:\Codex\Wiki Files`. Initial chats retained an incorrect OneDrive cwd. After correction, a newly created project chat returned the canonical path using default Get-Location, without selecting/changing directories. No old folder was deleted from disk by this workflow.
- Local target report: all 109 files across 46 installed managed skill folders matched that target checkout by SHA-256. This is not proof of matching newer unpublished WESSTUDIO commits.
- Normal managed PowerShell, Git, reads and hashes passed without elevation. Windows 11 Pro; initial Codex 26.1201.5006.0; Git 2.56.1.windows.2. Latest reported free space: 299.16 GiB of 473.68 GiB.

## Apps and desktop account observations

| Component | Evidence/result |
| --- | --- |
| Git, Chrome, Word, Excel, PowerPoint, classic Outlook, OneDrive, Teams | Present according to Jenny's local read-only verification. |
| LibreOffice | Local installation report verified 26.8.3.1 machine-wide after Wes answered its exact approval question. |
| Obsidian | Local installation report verified 1.15.1.0 in Jenny's profile. Canonical vault opening still requires verification. |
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
- LibreOffice DOCX-to-PDF: managed attempt failed with exit 3221226505 (`0xC0000409`). An approved outside-sandbox retry used a fresh temp folder outside Git and an isolated LibreOffice profile; LibreOffice 26.8.3.1 exited 0. PDF reopened with one page and expected text.

Classify conversion as **verified through the approved outside-sandbox path**, not managed-only success or proof of unattended automation. Preserve the specific execution-path limitation; no security weakening, global runtime installation, real business document, or repo modification was needed for the tests. Exact scratch paths/logs were not supplied here, so a later automated workflow must verify its own supported path rather than assume this test grants blanket unsandboxed authority.

## Remaining gates and continuation

- Read-only verification of repo ownership/ACLs, Git author settings, security status and Obsidian canonical vault; record unknowns rather than assuming failure.
- Target source/installed-skill refresh only after the approved publication/update procedure; no pull over dirty target work.
- Settle Jenny's intended Codex connector identity/use and assigned workflow/chat set. Create PR owns Min PR Set; no new chats, routing cutover, worker, schedule or automation has been created by this report.
- Verify role-required browser, SharePoint, calendar and presentation capabilities as applicable with synthetic or least-sensitive checks. No email, payment or workbook posting smoke test is authorized.
- Unattended cross-machine messaging remains a separate validation gate; prior assisted recovery is not proof of automatic wake-up.
- Computers owns authoritative inventory/readiness. Prepare its handoff after reconciling remaining facts; this report does not mark JENNYS fully Ready.

Next source action: obtain the remaining local read-only check results and Jenny's workflow/connector decision, integrate them here, then prepare the scoped Computers/Create PR handoffs. No repeated installation is needed for the already verified apps.
