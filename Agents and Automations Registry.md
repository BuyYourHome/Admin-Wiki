# Agents And Automations Registry

This is the human-readable control panel for agent-like work in the Buy Your Home admin system.

Codex does not currently show every role below in one unified "Agents" list. Some are scheduled automations, some are skills, some are durable wiki rules, and some are project rooms. This registry maps the practical role name to where it is actually defined.

Use [[Agent Unit Standard]] for the standard package behind an agent-like operating unit: Project Room, skill, registry entry, chat/thread when any, and automation only when needed. Use [[Project Room Chat Startup Rule]] when creating or resuming Project Room chats.

## Summary

| Name | Type | Status | Schedule | Primary Definition |
|---|---|---|---|---|
| Smart House | Wiki-managed skill plus project room plus dedicated chat | Ready and dispatchable for authorized planning handoffs | On demand; hourly cloud lighting-master refresh and private transcript emails enabled; first independent cloud runs unverified | `skills\smart-house\SKILL.md`; `Project Rooms\Smart House\README.md`; task `01a14585-ffe6-7850-8db1-efcdd58e7071`; WESSTUDIO; unattended synthetic validation completed 2026-10-17 |
| LED lighting | Wiki-managed skill plus project room plus dedicated task | Pending messaging registration - not dispatchable | On demand | `skills\led-lighting\SKILL.md`; `Project Rooms\LED lighting\README.md`; task `01a0b696-05a2-7291-a857-084a6f2bc2eb` |
| Jean Wright / Office Assistant | Wiki-managed skill plus project room plus assistant profile and operating role | Active | On demand and through related automations | `skills\jean-wright\SKILL.md`; `Project Rooms\Jean Wright\README.md`; `C:\Codex\Office Assistant Profile.md`; `AGENTS.md` |
| Jean Dispatcher | Jean Wright mode plus central Project Room routing rule | Active | On demand when Wes asks Jean to delegate, coordinate, or route specialized work | `Project Room Chat Startup Rule.md`; `Project Rooms\Jean Wright\working\dispatcher-routing-map.md`; `Project Rooms\Jean Wright\working\dispatcher-action-log.md`; `skills\jean-wright\SKILL.md` |
| PR Messaging Dispatcher | Machine-local deterministic worker plus dedicated dispatcher task per execution computer | WES-VIDEOEDITOR and WESSTUDIO previously validated. OFFICEASSIST last verified disabled on 0.4.16. | When enabled, every 60 seconds, 24/7. Empty polls use no model tokens. Legacy model heartbeats are fallback-only. | `Project Room Messaging Rule.md`; `Project Rooms\PR Messaging Dispatcher\README.md`; `skills\pr-messaging-dispatcher\SKILL.md` |
| Jean's Voice | Voice interface task for Jean Wright | Active | On demand while the Codex voice session and host are available | `Project Rooms\Jean Wright\working\jeans-voice-routing-contract.md`; active task `019fbe57-fcd9-7c83-be74-e377c7b9c4d0` |
| Jean Quo Text Bridge | OfficeAssist signed Quo webhook, instant OpenAI response, and Jean Wright routing bridge | Pending carrier approval | Incoming texts are webhook-driven and receive an immediate answer or routing acknowledgement; routed final states are checked every 15 seconds | `Project Rooms\Jean Wright\working\quo-text-interface.md`; `Project Rooms\Jean Wright\tools\quo-bridge\Invoke-QuoJeanBridge.ps1`; `Project Rooms\Jean Wright\tools\quo-bridge\Start-QuoJeanBridge.ps1` |
| REI Text Message Watcher | Heartbeat automation | Active | Every 15 minutes during 8:00 AM-9:00 PM Eastern; adaptive 1-minute checks during activity | `C:\Users\wesbr\.codex\automations\morning-weswill-email-summary\automation.toml` |
| OfficeAssist Instruction Inbox Monitor | Behavior inside Email Monitor heartbeat | Migration pending | Runs every day; starts at 7:45 AM Eastern, then every 15 minutes through 11:00 PM Eastern; checks email and takes defined actions | `AGENTS.md`; `C:\Users\OfficeAssistLogin\.codex\automations\officeassist-morning-email-summary-and-instruction-monitor\automation.toml` |
| Gracious Millionaire Project Room Heartbeat | Project-room heartbeat automation | Active | Every 15 minutes from 8:00 AM-11:45 PM Eastern; project-room Markdown intake processing only | `Project Rooms\Gracious Millionaire\README.md`; `Project Rooms\Gracious Millionaire\working\intake-heartbeat-rules.md`; `C:\Users\wesbr\.codex\automations\gracious-millionaire-project-room-heartbeat\automation.toml` |
| Email Monitor | Wiki-managed skill plus heartbeat automation, project room, direct Email Delivery endpoint, Organize mode, compact current state, and seven-day Teams rolling log | WESSTUDIO paused; OFFICEASSIST active and messaging-ready | Heartbeat runs every day from 7:45 AM through 11:00 PM Eastern; Project Room dispatch is handled by the OFFICEASSIST deterministic worker; direct authorized delivery handoffs remain subject to destination readiness | `skills\email-monitor\SKILL.md`; `Project Rooms\Email Monitor\README.md`; `Project Rooms\Email Monitor\config\email-monitor-log.json`; `Project Rooms\Email Monitor\working\migrations\2026-09-04-wesstudio-to-officeassist\handoff.md` |
| Email Delivery | Wiki-managed support skill | Active | Called by email-capable Admin workflows | `skills\email-delivery\SKILL.md` |
| Doc Scan | Wiki-managed skill plus heartbeat automation plus project room | Active | Every 15 minutes on weekdays from 10:00 AM through 4:45 PM Eastern | `skills\doc-scan\SKILL.md`; `Project Rooms\Doc Scan\README.md`; `C:\Users\wesbr\.codex\skills\doc-scan\SKILL.md`; app automation id `doc-scan` |
| Codex Skill Source Control | Wiki-managed skill system | Active | On demand after skill changes or wiki pulls | `Codex Skill Source Rule.md`; `tools\sync-codex-skills.ps1`; `skills\` |
| Admin Request Wrapup | Wiki-managed skill | Active | At the end of Admin wiki requests | `skills\admin-request-wrapup\SKILL.md`; `AGENTS.md` |
| Create PR | Wiki-managed skill plus project room plus dedicated chat | Active | On demand | `skills\create-pr\SKILL.md`; `Project Rooms\Create PR\README.md` |
| Brynda Suit | Wiki-managed skill plus project room plus dedicated chat | Draft | On demand | `skills\brynda-suit\SKILL.md`; `Project Rooms\Brynda Suit\README.md` |
| LD Evans | Wiki-managed skill plus project room plus dedicated chat | Draft | On demand | `skills\ld-evans\SKILL.md`; `Project Rooms\LD Evans\README.md` |
| Jennys Drawings | Wiki-managed skill plus project room plus dedicated chat | Draft | On demand | `skills\jennys-drawings\SKILL.md`; `Project Rooms\Jennys Drawings\README.md` |
| Lowes Order | Wiki-managed skill plus project room plus dedicated chat | Draft | On demand | `skills\lowes-order\SKILL.md`; `Project Rooms\Lowes Order\README.md` |
| Manager | Wiki-managed skill plus project room plus dedicated chat | Draft | On demand | `skills\manager\SKILL.md`; `Project Rooms\Manager\README.md` |
| Network Roadmap | Wiki-managed skill plus project room plus dedicated task | Active/planning | On demand | `skills\network-roadmap\SKILL.md`; `Project Rooms\Network Roadmap\README.md`; task id `01a02e19-01af-79a1-a770-42298d31eed6` |
| Home Assistant | Wiki-managed skill plus project room plus dedicated task | Active/discovery | On demand | `skills\home-assistant\SKILL.md`; `Project Rooms\Home Assistant\README.md`; task id `01a02e53-5f75-7103-b5e7-17b842547cef` |
| Bathroom Fixtures | Wiki-managed skill plus project room plus dedicated task | Active/discovery | On demand | `skills\bathroom-fixtures\SKILL.md`; `Project Rooms\Bathroom Fixtures\README.md`; task id `01a0432b-d780-7b01-aed3-e0af40daa663` |
| IRS | Wiki-managed skill plus project room; dedicated task pending | Pending setup; not dispatchable | On demand | `skills\irs\SKILL.md`; `Project Rooms\IRS\README.md` |
| Codex Environment | Wiki-managed skill plus project room plus dedicated chat | Draft | On demand | `skills\codex-environment\SKILL.md`; `Project Rooms\Codex Environment\README.md` |
| Computers | Wiki-managed skill plus project room plus dedicated chat | Draft | On demand | `skills\computers\SKILL.md`; `Project Rooms\Computers\README.md` |
| Sync Github | Wiki-managed skill plus project room, per-computer Windows safe-sync task, and status-reader heartbeat | Active; OFFICEASSIST installed and validated | Windows task at logon and daily at 5:30 AM Eastern; Codex status check daily at 5:30 AM Eastern | `skills\sync-github\SKILL.md`; `Project Rooms\Sync Github\README.md`; Windows task `BuyYourHome-SyncGithub`; heartbeat id `sync-gethub-daily` |
| Facebook Engagement | Wiki-managed skill plus project room plus dedicated chat | Active | On demand | `skills\facebook-engagement\SKILL.md`; `Project Rooms\Facebook Engagement\README.md` |
| Marketplace | Wiki-managed skill plus project room plus dedicated chat plus heartbeat automation | Paused | No recurring or on-demand Marketplace activity until Wes explicitly resumes it | `skills\marketplace\SKILL.md`; `Project Rooms\Marketplace\README.md`; app automation id `marketplace-seller-response-monitor` |
| SOPs | Wiki-managed skill plus project room | Active | On demand | `skills\sops\SKILL.md`; `Project Rooms\SOPs\README.md`; `Project Rooms\SOPs\outputs\SOP Index.md` |
| Credit Worthiness Evaluator | Wiki-managed skill plus project room | Active | On demand | `skills\credit-worthiness-evaluator\SKILL.md`; `Project Rooms\Credit Worthiness Evaluator\README.md` |
| Contract for Deed | Wiki-managed skill plus project room | Active | On demand | `skills\contract-for-deed\SKILL.md`; `Project Rooms\Contract for Deed\README.md` |
| Operating Agreement | Wiki-managed skill plus project room | Draft | On demand | `skills\operating-agreement\SKILL.md`; `Project Rooms\Operating Agreements\README.md` |
| Amortization | Wiki-managed support skill plus project room | Draft | Called by Contract for Deed or other seller-financing workflows | `skills\amortization\SKILL.md`; `Project Rooms\Amortization\README.md` |
| CMA Report | Wiki-managed skill | Active | On demand when a CMA or property report is created | `skills\cma-report\SKILL.md` |
| Grocery List Handler | Wiki rule and data workflow | Active | On demand, including approved Boss/Jenny text instructions | `operations/grocery-list/` |
| AI Project Room Workflow | Wiki workflow | Active | On demand before complex multi-source work | `Project Room Workflow.md` |
| AIOS | Wiki-managed skill plus project room | Active/planning | On demand | `skills\aios\SKILL.md`; `Project Rooms\AIOS\README.md`; `AIOS\start-here.md` |
| Entity Relationship | Wiki-managed skill plus project room plus dedicated task | Active/planning; messaging registration pending | On demand | `skills\entity-relationship\SKILL.md`; `Project Rooms\Entity Relationship\README.md`; task id `01a09295-d979-7e00-ab98-9390d005a1bf` |
| Gracious Millionaire | Wiki-managed skill plus project room plus heartbeat automation | Active | Project-room heartbeat every 15 minutes during active window; on demand otherwise | `skills\gracious-millionaire\SKILL.md`; `Project Rooms\Gracious Millionaire\README.md`; `Project Rooms\Gracious Millionaire\working\intake-heartbeat-rules.md`; automation id `gracious-millionaire-project-room-heartbeat` |
| Template to Project | Wiki-managed skill plus project room | Active | On demand | `skills\template-to-project\SKILL.md`; `Project Rooms\Template to Project\README.md`; `Project Rooms\Template to Project\Project Spreadsheet Expense Placement Rules.md` |
| Invoice Entry | Wiki-managed skill plus project room, dedicated task, and deterministic message delivery; legacy WESSTUDIO backup cron deleted | Active and dispatchable on `OFFICEASSIST`; messaging readiness verified 2026-09-10 | OFFICEASSIST worker delivers durable handoffs; obsolete WESSTUDIO backup deleted 2026-09-18. OFFICEASSIST substantive health/unqueued-packet coverage remains unverified | `skills\invoice-entry\SKILL.md`; `Project Rooms\Invoice Entry\README.md`; former automation id `invoice-entry-to-projects-backup-heartbeat`; workflow-health id `invoice-entry` |
| Quickbooks | Wiki-managed skill plus project room plus dedicated task | Active and dispatchable on `WES-VIDEOEDITOR`; renamed identity readiness verified | On demand by named mode; current `Invoice` mode receives validated Invoice Entry handoffs subject to all per-bill gates | `skills\quickbooks\SKILL.md`; `Project Rooms\Quickbooks\README.md`; destination manifest `config\pr-messaging-manifests\quickbooks.json` |
| Project Management Spreadsheet Rewrite | Planning/history project room now covered by Template to Project | Active/planning | On demand | `skills\template-to-project\SKILL.md`; `Project Rooms\Project Management Spreadsheet Rewrite\README.md` |
| Property Trade Evaluation | Wiki-managed skill plus project room | Active | On demand | `skills\property-trade-evaluation\SKILL.md`; `Project Rooms\Property Trade Evaluation\README.md` |
| Voices | Wiki-managed skill plus project room | Planning | On demand | `skills\voices\SKILL.md`; `Project Rooms\Voices\README.md` |
| Properties | Wiki-managed skill plus project room | Draft | On demand | `skills\properties\SKILL.md`; `Project Rooms\Properties\README.md` |
| Confidential | Wiki-managed skill plus project room plus dedicated chat | Draft | On demand | `skills\confidential\SKILL.md`; `Project Rooms\Confidential\README.md` |
| REI BlackBook | Wiki-managed skill plus project room plus dedicated chat | Draft | On demand | `skills\rei-blackbook\SKILL.md`; `Project Rooms\REI BlackBook\README.md`; thread id `019f4691-5466-7f72-9683-ab5d3b750c25` |
| GM Site Iteration | GM heartbeat automation plus REI BlackBook project room | Active | Every 30 minutes; each acquired run chains coherent book-site iterations for approximately 45-90 minutes, then emails Wes the remaining backlog from OfficeAssist | `skills\rei-blackbook\SKILL.md`; `Project Rooms\REI BlackBook\README.md`; automation id `gm-mode-site-iteration` |
| Investigate Computer | Wiki-managed skill plus project room plus heartbeat automation | Active | Daily at 6:00 AM Eastern; email Wes only when an issue is detected | `skills\investigate-computer\SKILL.md`; `Project Rooms\Investigate Computer\README.md`; app automation id `investigate-computer-daily-check` |
| Jenny Email Summary | Behavior inside Email Monitor heartbeat | Active | Runs once daily at/after 8:00 AM Eastern with the Email Monitor heartbeat; emails Jenny from OfficeAssist and verifies Sent Items | `skills\email-monitor\SKILL.md`; `Email Monitor` prompt notes |

## Smart House

- Dedicated task: `Smart House`, id `01a14585-ffe6-7850-8db1-efcdd58e7071`.
- Execution machine: `WESSTUDIO`; canonical Wiki Files project.
- Status: ready and dispatchable on WESSTUDIO for authorized Smart House planning handoffs; unattended synthetic validation completed 2026-10-17 with one delivered attempt and no business action. The website lighting-master automation below is separate from Project Room messaging readiness.
- Website automation: `Keep Pondster lighting in sync`, cloud task `Automation_fedd963ff67c819186343229959dd2da`, enabled hourly in `America/New_York`, starting November 25, 2026 at 6:00 AM Eastern. It reads the configured Teams/SharePoint master and calls the owner-only Site writer; no PC-dependent heartbeat, source-workbook edits, device control or routine republishing. Actual owner source import/readback passed; the first independent scheduled cloud run remains unverified. See `Project Rooms\Smart House\working\lighting-master-and-control-diagrams-20261125.md` for scope, Site identity, access, failure handling and run evidence.
- Website transcript delivery: `Pondster conversation emails`, cloud task `Automation_d233a87cc2848191997e2685bbca6833`, enabled hourly in `America/New_York`, starting November 25, 2026 at 7:45 PM Eastern. Wes requested existing and new text transcripts. The archive is sent and verified; eligible new or updated text after 2026-11-26T00:15:17Z goes only from OfficeAssist to WesWill through an owner-only immutable queue and verified OfficeAssist Sent Items. Uncertain submissions are held for reconciliation. No audio, public transcript reader, device control or routine republishing. Fresh owner queue preparation/readback and OfficeAssist access passed; the first independent scheduled run is not yet observed. See `Project Rooms\Smart House\working\conversation-email-delivery-20261125.md`.
- Room: `Project Rooms\Smart House\README.md`; skill: `skills\smart-house\SKILL.md`.
- Manifest: `config\pr-messaging-manifests\smart-house.json`.
- Scope: on-demand 908 Pond Street digital-twin, buyer experience, owner knowledge and transferable-package planning. Initial authority is room/skill/chat/context setup only.
- No automation, purchases, domain/account provisioning, website implementation/publication, or device control authorized by setup.
- Exact client registration and host access verified. Guarded worker enrollment support and unattended synthetic validation remain blocked; see `Project Rooms\Smart House\working\setup-status.md`.

## LED lighting

- Dedicated task: `LED lighting`, id `01a0b696-05a2-7291-a857-084a6f2bc2eb`.
- Execution machine: `WESSTUDIO`.
- Status: Pending messaging registration - not dispatchable.
- Room: `Project Rooms\LED lighting\README.md`; matching skill: `skills\led-lighting\SKILL.md`.
- Scope: on-demand 24-volt remodel lighting, switches/dimmers/controls, power supplies, compatibility, and load-planning documentation.
- No automation, purchases, or electrical installation authorized by setup.
- Setup evidence: `Project Rooms\LED lighting\working\setup-status.md`.

## PR Messaging Dispatcher

- Retired **Start messaging consolidation when Invoice Entry finishes** on December 22, 2026 after verifying the run ended. The temporary check was deleted. The legacy dispatcher heartbeat remains paused.
- **WES-VIDEOEDITOR 0.4.7 is disabled for maintenance** as of December 22, 2026 at 8:38:27 AM EST. The task reported `ManagerReleaseMismatch` at 5:46 AM EST. Readback confirmed zero running instances and the exact disabled definition. Automatic dispatch remains off. The 0.4.17-review source in `tools\pr-messaging\release\README.md` still requires verified Desktop access and local deployment review.

- Individual deferrals (2026-12-22) use the existing central status history and the owning room's review in `tools\pr-messaging\ProjectRoomDeferrals.psm1`. Dashboard reads the same attention snapshot. See [[Project Room Messaging Rule#Defer Individual Exceptions Across All Project Rooms]]. No new worker, queue or schedule. Source changes do not establish rollout.
- OFFICEASSIST was last verified with 0.4.16 selected, scheduling disabled and the Invoice Entry and Doc Scan holds intact. Earlier activation descriptions below describe previous deployments.

- Policy update authorized 2026-09-30: verified recipient acceptance releases the destination notification hold for subsequent eligible requests; business processing remains ordered by the destination. Unacknowledged or ambiguous submissions remain held. Worker/atomic-manager implementation and guarded deployment are pending; current `awaiting_completion` blocking must not be reported as corrected merely because the rules are published. See `Project Room Messaging Rule.md`.

- Canonical implementation owner: `PR Messaging Dispatcher - WES-VIDEOEDITOR`, task `01a05d0c-8031-7d92-9474-ab2330008ddb`, execution machine `WES-VIDEOEDITOR`.
- Owner automation: `pr-messaging-dispatcher-wes-videoeditor`.
- Matching skill: `skills\pr-messaging-dispatcher\SKILL.md`.
- Destination manifest: `config\pr-messaging-manifests\pr-messaging-dispatcher.json`.
- Recipient status as reconciled 2026-09-05: **Pending messaging registration - not dispatchable**. Local preflight `prmsg-wve-dispatcher-local-preflight-20260905-1705-001` verified exact execution-machine registration, authenticated host access, and the existing active weekday automation. Manifest status `validation_ready` permits only `prmsg-create-pr-wve-dispatcher-recipient-validation-20260905-001`; an exact-recipient unattended lifecycle, safe self-task notification, and owner readiness documentation remain required before promotion.
- Historical transport evidence: `prmsg-invoice-entry-wve-dispatcher-unattended-validation-20260901-001` completed for Quickbooks Invoice task `01a05967-9a05-7081-a62e-616b2d8e61fd`. That evidence does not validate the dispatcher itself as a recipient.
- WESSTUDIO task `01a06337-1b59-7dc2-9586-6660eb7b5da7` remains local transport only, not a substitute implementation owner. Its deterministic worker is live for Create PR and Bathroom Fixtures; the model dispatcher heartbeat remains paused. OFFICEASSIST dedicated task `01a09d84-a309-7591-a790-e770fcb53dee` (`PR Messaging Dispatcher - OFFICEASSIST`) has no Codex heartbeat or recurring dispatcher automation; its deterministic worker is live and Email Monitor's embedded dispatcher stage is removed.
- Release `0.4.1` is live on all three computers: one minute, 24/7, no model on empty polls, machine-scoped exclusive ownership, atomic claim, a durable per-attempt journal, and guarded ambiguity handling. WES-VIDEOEDITOR synthetic `prmsg-wve-low-token-worker-validation-20260913-001`, OFFICEASSIST synthetic `prmsg-officeassist-low-token-worker-docscan-validation-20260914-001`, and WESSTUDIO replacement synthetic `prmsg-officeassist-wesstudio-low-token-worker-validation-20260914-002` each completed with one delivered attempt and no business action before live promotion. Every machine passed two subsequent Live ticks with zero claims, submissions, model requests, or notifications.
- Release `0.4.6` is ready for controlled in-place deployment. It retains the hidden launcher, closed-history optimization, 180-second tick, 60/120-second manager limits, and audited integrity quarantine. A guarded upgrade now reviews and pins the current normal-user Codex CLI path/hash after an application update replaces its versioned directory; ordinary ticks still fail closed rather than auto-trusting a new executable. Worker ownership, state, journal, schedule, pins, and exactly-once submission behavior remain unchanged.
- Release `0.4.13` is the current guarded upgrade target. It retains newest-first bounded evaluation and adds an exact AppX-registration fallback when the normal-user Microsoft Store Codex CLI is not visible to `Get-Command`. Full package, manifest, signature, behavior, path, and stable-hash review remains mandatory. No live machine is upgraded merely by publishing the release; each requires guarded `UpgradeLive` and natural-tick verification.
- WESSTUDIO's first validation `prmsg-officeassist-wesstudio-low-token-worker-validation-20260914-001` remains historically `Delivery Ambiguous` with no receipt after a CLI timeout. Release `0.4.1` recorded an identity-bound administrative transport closure that releases the transport slot without claiming delivery or business completion; it is preserved without retry.
- This readiness repair changes no live automation or schedule. Existing deployment/schedule notes in the summary retain their original scope; they do not assert recipient readiness.
- Reconciliation: `prmsg-jean-dispatcher-wve-readiness-lowtoken-20260905-001`; local validation instructions: [[Project Rooms/Create PR/outputs/WES-VIDEOEDITOR Dispatcher Recipient Readiness Repair]].
- Historical September 5 heartbeat validation material is preserved under [[Project Rooms/Create PR/outputs/WES-VIDEOEDITOR Dispatcher Validation Queue 2026-09-05]] and [[Project Rooms/Create PR/outputs/WES-VIDEOEDITOR One-Hour Synthetic Exception Setup]]. It does not override the release `0.4.0` worker cutover contract.

## Jean Wright / Office Assistant

Type: assistant profile and operating role.

Status: active.

Purpose:

- Act as the office assistant for Buy Your Home, LLC.
- Handle safe administrative tasks, email drafting/sending under approved rules, grocery list updates, document workflow coordination, and office process support.

Defined in:

- `C:\Codex\Wiki Files\skills\jean-wright\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Jean Wright\README.md`
- `C:\Codex\Office Assistant Profile.md`
- `C:\Codex\Wiki Files\AGENTS.md`
- Related workflow pages in this wiki.

Current chat:

- The existing Admin Operations / Jean Wright task is `019e8e54-f8c3-7233-88dd-e1dffd79c9a6` on `WESSTUDIO`.
- Incoming messaging is pending registration and non-dispatchable. Keep direct work available. A monitored setup result from Create PR requires separate readiness proof, both exact installed skills and verified deployment. See `tools\pr-messaging\release\studio-pickup.md`.
- Do not create another Jean Wright chat unless Wes explicitly asks.
- Jean's Voice task `019fbe57-fcd9-7c83-be74-e377c7b9c4d0` is the voice interface to this chat and routes spoken Wes requests here under `Project Rooms\Jean Wright\working\jeans-voice-routing-contract.md`.

Important rules:

- The Admin Operations / Jean Wright chat functions as Jean Wright / Office Assistant unless Wes routes work to a specialized Project Room.
- Use `OfficeAssist@BuyYourHomeLLC.com` when sending as Jean or Office Assistant unless Wes explicitly names another sender for that specific message.
- Sending to `WesWill@BuyYourHomeLLC.com` and `Jenny@BuyYourHomeLLC.com` is pre-approved under the Office Assistant Profile.
- Sending to anyone else requires explicit approval before sending unless a specialized workflow grants specific authority.
- When Wes asks Jean to write a draft email, do not leave the proposed message in Outlook Drafts. Send the proposed draft to Wes from OfficeAssist with a `DRAFT:` subject prefix when the send path can be verified.
- Use the Outlook Email connector as the preferred mailbox path when documented and available.
- Route specialized work to the matching Project Room and skill when one exists.
- Jean Wright work uses `main`; do not create a new branch unless Wes explicitly asks.
- Jean Wright supports `Start PR`, `Commit`, and `Push` modes as defined in `Project Rooms\Jean Wright\README.md` and `skills\jean-wright\SKILL.md`.
- Do not delete emails, change mailbox settings, spend money, place orders, or send external texts without explicit approval.
- Return Jean's Voice handoff results to its active task for spoken delivery; Jean's Voice must not create substitute Jean worker tasks or claim completion before verification.

Where to inspect:

- Open `Project Rooms\Jean Wright\README.md` for the Jean Wright PR.
- Open `skills\jean-wright\SKILL.md` for the Jean Wright workflow skill.
- Open `AGENTS.md` for durable operating rules.
- Open `C:\Codex\Office Assistant Profile.md` for the global persona/profile.

## Jean Dispatcher

Type: Jean Wright mode and central Project Room routing rule.

Status: active.

Schedule:

- On demand when Wes asks Jean to delegate, coordinate, route work, or manage a request that belongs to a specialized Project Room.

Purpose:

- Let Wes speak to Jean as the front desk without requiring Jean to perform every specialized workflow directly.
- Preserve Project Room ownership by routing specialized work to the owning PR and matching skill.
- Prevent mixed commits, cross-PR edits, stale context, and unintended chat creation.

Defined in:

- `C:\Codex\Wiki Files\Project Room Chat Startup Rule.md`
- `C:\Codex\Wiki Files\Project Rooms\Jean Wright\README.md`
- `C:\Codex\Wiki Files\skills\jean-wright\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Jean Wright\working\dispatcher-routing-map.md`
- `C:\Codex\Wiki Files\Project Rooms\Jean Wright\working\dispatcher-action-log.md`

Current behavior:

- Jean uses `Dispatcher` when a request belongs to another PR or requires cross-PR coordination.
- Jean assigns a stable `dispatch_id` before handoff.
- Jean uses `route-and-monitor` whenever she retains the outcome, integration, verification or reporting duty. Wes need not ask separately. Use `route-and-return` only when the destination owns the final outcome and Jean has no remaining duty.
- Jean routes only to the owning task/thread id in the dispatcher routing map; a missing or `pending` id is a visible blocker, not authority to create a substitute chat or perform the specialized work in Jean.
- Destination PRs must return `accepted` with the same `dispatch_id` before substantive work, then return a final status under the central Dispatcher Intake And Return Rule.
- Destination PRs return `accepted`, `done`, `blocked`, `needs Wes`, `rejected as wrong room`, or `routed onward with approval`.
- If a destination task/thread id is unknown, Jean reports the destination and blocker instead of creating a new task unless Wes explicitly asks.
- Create PR exclusively owns new Project Room package setup. A new room remains `pending setup` and non-dispatchable until Create PR verifies the task, registration and final messaging readiness.

## REI Text Message Watcher

Type: planned heartbeat automation.

Status: pending activation.

Automation id:

- `morning-weswill-email-summary`

Note: the id is misleading. The current name and purpose are REI text watching.

Schedule:

- Active only between 8:00 AM and 9:00 PM Eastern.
- Default active-hours interval is every 15 minutes.
- Adaptive rule: switch to every 1 minute when new relevant Boss/Jenny text activity is found or an action is taken.
- Return to every 15 minutes after 5 consecutive quiet minutes.

Purpose:

- Check REI BlackBook / Profit Dial texts for Jean's assigned number `(919) 899-2310`.
- Treat internal texts from Boss `(213) 293-7539` and Mrs Boss/Jenny `(703) 346-1256` as approved instructions for safe in-scope tasks.
- Reply in REI with concise acknowledgement or action confirmation when safe.
- Notify Wes only for new messages, completed actions, blockers, or decisions needed.

Defined in:

- `C:\Users\wesbr\.codex\automations\morning-weswill-email-summary\automation.toml`

Tools/services used:

- Codex heartbeat automation.
- Browser automation against REI BlackBook / Profit Dial.

Current notification behavior:

- Quiet runs use `DONT_NOTIFY`.
- Non-Boss/Jenny texts are not answered; notify Wes if action is needed.

## OfficeAssist Instruction Inbox Monitor

Type: behavior inside the `officeassist-morning-email-summary-and-instruction-monitor` heartbeat automation.

Status: active as behavior inside the Email Monitor heartbeat.

Automation id:

- `officeassist-morning-email-summary-and-instruction-monitor`

Schedule:

- Starts at 7:45 AM Eastern.
- Then runs every 15 minutes from 8:00 AM through 11:00 PM Eastern.

Purpose:

- Monitor `OfficeAssist@BuyYourHomeLLC.com` for instruction emails from Wes, Jenny, or Josh Kennedy.
- Treat emails from Wes at `WesWill@BuyYourHomeLLC.com` or `Wes@myBrowning.net`, Jenny at `Jenny@BuyYourHomeLLC.com`, and Josh Kennedy at `IRAManager@SellYourHomeRaleigh.com` as OfficeAssist instruction intake. Both Wes addresses have the same instruction authority; replies go to the originating Wes address with `WesWill@BuyYourHomeLLC.com` copied unless Wes directs otherwise. Josh may start safe workflows but may not authorize Wes-gated purchases, payments, approvals, or account changes.
- Carry out safe, in-scope admin actions when the email instruction and applicable workflow rules allow it.
- Route Gracious Millionaire email to the Gracious Millionaire project room by Outlook reference, Teams source path when materialized, summary, and direct handoff. Do not process the manuscript from the OfficeAssist monitor thread.
- Route Brynda Suit email to the Brynda Suit project room by Outlook reference, Teams source path when materialized, summary, and direct handoff. Do not process the Brynda Suit response from the OfficeAssist monitor thread.
- Route `GM Site` / REI BlackBook website instruction emails to the REI BlackBook project room by Outlook reference, Teams source path when materialized, summary, and direct handoff. Do not process the website request from the OfficeAssist monitor thread.
- Route Lowe's product and cart requests to the existing Lowes Order task by Outlook reference and extracted order details. Lowes Order owns browser/cart work, sender confirmation, Wes cart-approval notification, and uncertainty-question emails.
- Use the formal `Route Vendor Invoice` mode to route contractor/vendor invoice emails to Invoice Entry through the durable dispatch queue before task notification. Require the same dispatch ID in the durable accepted receipt, bounded same-ID retries after reconciliation, and one verified OfficeAssist email to Wes when acknowledgment is missing. Do not approve, pay, contact vendors, make live spreadsheet entries, or move files into Teams from the OfficeAssist monitor thread.
- Report blockers, ambiguous authority, mailbox failures, or decisions needed in the attached status thread.
- Avoid repeated processing by tracking handled message ids in local monitor memory.
- Keep routine no-new-instruction checks quiet with `DONT_NOTIFY`.

Special routing:

- If an instruction email has a subject containing `gracious millionaire`, or otherwise clearly belongs to the Gracious Millionaire book/project-room workflow, route it to `Project Rooms\Gracious Millionaire\` as book source material from the OfficeAssist monitor.
- Do not routinely preserve routed Gracious Millionaire emails or attachments as Git-tracked files. Preserve Outlook message id or web link, available sender, recipient, timestamp, subject, short summary, and any external Teams source path in applicable ledgers.
- Update `Project Rooms\Gracious Millionaire\working\officeassist-intake-log.md` and the durable source inventory with references and external paths when required by the project-room rules.
- Send a direct follow-up message to the existing Gracious Millionaire project-room thread with the Outlook reference, Teams path if any, and a short summary. Direct message handoff is the primary trigger; the project-room heartbeat is only a backup processor for external source references or files already routed to the project room.
- Use plain names for this workflow. Do not call it `Project LumenScale`; refer to it as the Gracious Millionaire project-room process or Gracious Millionaire project-room heartbeat.
- Current Gracious Millionaire project-room thread id for manual project-room work: `019eb9b0-6780-7fb3-a278-29a18d17998c`.
- Do not attach an OfficeAssist mailbox-monitoring heartbeat to the Gracious Millionaire thread; the separate `gracious-millionaire-project-room-heartbeat` owns project-room Markdown/source processing in that thread and must not check email.
- Do not create a new chat for Gracious Millionaire routing unless Wes explicitly asks for a new chat.
- Do not draft, edit, or send the requested Gracious Millionaire book response from the OfficeAssist monitor thread unless Wes explicitly asks for processing there; the default action is source routing plus direct handoff only.
- If an instruction email has a subject containing `brynda suit`, or otherwise clearly belongs to the Brynda Suit workflow, route it into `Project Rooms\Brynda Suit\` as source material from the OfficeAssist monitor.
- Do not routinely preserve routed Brynda Suit emails or attachments as Git-tracked files. Preserve Outlook message id or web link, available sender, recipient, timestamp, subject, short summary, and any external Teams source path in applicable ledgers.
- Update `Project Rooms\Brynda Suit\working\source-inventory.md` with references and external paths when the routed email becomes part of the durable source set.
- Send a direct follow-up message to the existing Brynda Suit task with the Outlook reference, Teams path if any, a short summary, and the instruction to wake up and respond to the email.
- Current Brynda Suit task id: `019f61c3-d4c0-7a52-a5a0-e4066ea9b303`.
- Do not create a new Brynda Suit task for routing unless Wes explicitly asks for one.
- Do not draft, edit, or send the requested Brynda Suit response from the OfficeAssist monitor thread unless Wes explicitly asks for processing there; the default action is source routing plus direct handoff only.
- If an instruction email has a subject containing `GM Site`, or otherwise clearly belongs to the REI BlackBook WebTools Sites / Gracious Millionaire website workflow, route it into `Project Rooms\REI BlackBook\` as source material from the OfficeAssist monitor.
- Do not routinely preserve routed REI BlackBook website emails or attachments as Git-tracked files. Preserve Outlook message id or web link, available sender, recipient, timestamp, subject, short summary, and any external Teams source path in applicable ledgers.
- Update `Project Rooms\REI BlackBook\working\source-inventory.md` with references and external paths when the routed email becomes part of the durable source set.
- Send a direct follow-up message to the existing REI Blackbook project-room thread with the Outlook reference, Teams path if any, a short summary, and the instruction to process the website request.
- Current REI Blackbook project-room thread id: `019f4691-5466-7f72-9683-ab5d3b750c25`.
- Do not create a new REI Blackbook chat for routing unless Wes explicitly asks for one.
- Do not draft, edit, publish, or send the requested REI BlackBook website response from the OfficeAssist monitor thread unless Wes explicitly asks for processing there; the default action is source routing plus direct handoff only.
- In `Route Vendor Invoice` mode, if a contractor, subcontractor, vendor, supplier, utility, service-provider, or project-cost email appears to contain or request processing of an invoice, bill, receipt, statement, pay application, draw request, payment request, or other invoice-entry source, route it into `Project Rooms\Invoice Entry\` as source material from the OfficeAssist monitor.
- Route an email when the sender display name is `Josh Kennedy` and the subject is exactly `Time Card`, matched case-insensitively, even when the message has no invoice keyword or attachment.
- Do not routinely preserve routed Invoice Entry emails or attachments as Git-tracked files. Preserve Outlook message id or web link, available sender, recipient, timestamp, subject, short body summary, available attachment names/metadata, and any external Teams source path in applicable ledgers.
- Save safely retrievable invoice attachments outside Git in the Invoice Entry Teams source/working archive location required by Invoice Entry's current rules. If an apparent invoice attachment cannot be retrieved, preserve the Outlook message link and report the blocker in the Invoice Entry handoff.
- Update Teams `Invoice Entry Working Archive/Operational Records/source-inventory.md` or the current Invoice Entry intake ledger with references and external paths when the routed source becomes part of the durable source set.
- Send a direct follow-up message to the existing Invoice Entry task with the Outlook reference, external attachment paths or blocker, a short vendor/project summary, and the instruction to process the invoice under Invoice Entry rules.
- Current Invoice Entry task id: `01a03956-fa4f-77c1-9ab7-f709e5f1174e`.
- Durable dispatch queue: `\\WES-VIDEOEDITOR\BYH-PRMessaging$\records`; canonical tool: `tools\pr-messaging\Manage-ProjectRoomMessage.ps1`. The queue record is authoritative and the task message is a wake-up signal. The former Email Monitor queue is retained read-only as legacy history.
- Before each notification attempt, establish that Invoice Entry is idle. Require Invoice Entry to write `accepted` with the exact dispatch ID before substantive work. Reconcile ambiguous calls before a maximum of three same-ID attempts and email Wes once through verified OfficeAssist delivery when acceptance is missing.
- Do not create a new Invoice Entry task for routing unless Wes explicitly asks for one.
- Do not approve invoices, pay invoices, contact vendors, make live project-spreadsheet entries, or move invoice files into Teams from the OfficeAssist monitor thread unless Wes explicitly asks for processing there and the Invoice Entry rules allow it; the default action is source routing plus direct handoff only.

Defined in:

- `C:\Codex\Wiki Files\AGENTS.md`
- `C:\Users\OfficeAssistLogin\.codex\automations\officeassist-morning-email-summary-and-instruction-monitor\memory.md` for Email Monitor message-id memory after activation.

Activation note:

- The former `gracious-millionaire-officeassist-email-intake` heartbeat was deleted on 2026-06-18 at Wes's request. All OfficeAssist email monitoring now belongs to the Email Monitor heartbeat.

Tools/services used:

- Outlook Email connector for OfficeAssist mailbox reads.
- Admin wiki workflow rules for action safety.

Important limitations:

- Do not use the instruction inbox monitor to resume Jenny's morning email summary unless Wes explicitly says to resume it.
- Do not execute high-impact actions from email unless the email clearly authorizes the specific action and the applicable workflow rules allow it.
- Do not substitute another mailbox if OfficeAssist mailbox access fails.

## Gracious Millionaire Project Room Heartbeat

Type: project-room heartbeat automation.

Status: active.

Automation id:

- `gracious-millionaire-project-room-heartbeat`

Schedule:

- Every 15 minutes from 8:00 AM through 11:45 PM Eastern.

Purpose:

- Inspect `Project Rooms\Gracious Millionaire\` for routed Markdown/source files and intake-log entries dropped by OfficeAssist or another approved process when direct message handoff was missed or needs backup processing.
- Process newly routed Gracious Millionaire writing instructions into project-room working notes, chapter drafts, manuscript revisions, and ledger updates.
- This process works from emails that have already been received and routed as Markdown files into the Gracious Millionaire project room; it is not a separate branded role and should not be called `Project LumenScale`.
- Keep routine no-new-source checks silent with no user-visible notification.

Defined in:

- `C:\Codex\Wiki Files\Project Rooms\Gracious Millionaire\README.md`
- `C:\Codex\Wiki Files\Project Rooms\Gracious Millionaire\working\intake-heartbeat-rules.md`
- `C:\Users\wesbr\.codex\automations\gracious-millionaire-project-room-heartbeat\automation.toml`

Important limitations:

- This heartbeat must not read Outlook, OfficeAssist mail, Wes mail, Jenny mail, or any mailbox directly.
- OfficeAssist remains responsible for email monitoring and source routing.
- Do not create new chats, delete source files, push Git changes, or take unrelated external actions from this heartbeat.
- After a significant manuscript change, the Jenny clickable chapter review packet is the one allowed email exception: send it through the OfficeAssist email-delivery workflow from `OfficeAssist@BuyYourHomeLLC.com` to `Jenny@BuyYourHomeLLC.com`, copy `WesWill@BuyYourHomeLLC.com`, and verify the sent copy.
- If a routed source requests email sending or a major manuscript direction decision, mark the item blocked or deferred and notify Wes in the Gracious Millionaire thread.

Tools/services used:

- Local project-room Markdown files and ledgers.
- Admin wiki project-room workflow rules.
- Git for scoped local commits when durable project-room changes are made.

## Email Monitor

Type: wiki-managed skill plus heartbeat automation and direct Email Delivery endpoint.

Status: active for Wes, Jenny, and Josh.

Automation id:

- `officeassist-morning-email-summary-and-instruction-monitor`

Schedule:

- Runs every day.
- Starts at 7:45 AM Eastern.
- Then runs every 15 minutes from 8:00 AM through 11:00 PM Eastern.
- Runs in the dedicated `Email Monitor` Codex thread instead of creating a new standalone run chat each morning.

Purpose:

- Recursively review the full `WesWill@BuyYourHomeLLC.com` Outlook mailbox, including rule-routed subfolders.
- Recursively review the full `Jenny@BuyYourHomeLLC.com` Outlook mailbox, including rule-routed subfolders.
- Recursively review the full `IRAManager@SellYourHomeRaleigh.com` Outlook mailbox, including rule-routed subfolders.
- Summarize unread or newly received financial, legal, property, vendor/admin, time-sensitive, or action-oriented messages.
- Monitor the OfficeAssist mailbox for instruction emails and take defined actions when the email instruction and safety rules allow it.
- Receive complete, authorized outbound-email delivery packages directly from other Project Rooms, including Invoice Entry, and execute them immediately through the shared Email Delivery skill without mailbox scanning or heartbeat delay.
- Run Organize after every Sent Items-verified delivery where Wes is a To or CC recipient, filing messages directly inside Wes's `Inbox/Jean Wright` into the documented Email Monitor subfolders.
- Route Gracious Millionaire and Brynda Suit instruction emails into their owning project rooms as source material and hand them off to their existing threads/tasks.
- Send Wes a concise priority summary from `OfficeAssist@BuyYourHomeLLC.com`.
- Email Jenny's concise priority summary to `Jenny@BuyYourHomeLLC.com` from `OfficeAssist@BuyYourHomeLLC.com` under the current global profile, and verify the sent copy in OfficeAssist Sent Items.
- Email Josh's concise priority summary to `IRAManager@SellYourHomeRaleigh.com` from `OfficeAssist@BuyYourHomeLLC.com`, copy `WesWill@BuyYourHomeLLC.com` and `Jenny@BuyYourHomeLLC.com`, and verify the sent copy in OfficeAssist Sent Items.
- Include a Manager Task mode section in Josh's summary by reading `Project Rooms\Manager\working\task-register.md`; group by Manager status and order within each group by `Critical`, `High`, `Normal`, then `Low`. Email Monitor must not edit the Manager task register.
- Include a short token-usage section for yesterday and the current week to date when reliable token totals are available; if not available, say so rather than estimating.
- Jean is responsible for confirming the summary is actually delivered. If the summary cannot be sent, if sender verification fails, or if delivery cannot be confirmed, do not stay quiet. Notify Wes immediately in the thread and, when a reliable text/SMS path is available, text Wes that the email summary failed.
- Resume one dedicated Codex status chat for failures, blockers, and notable summary-task visibility instead of creating separate standalone run chats.
- Maintain a workflow-specific Health Check mode with plain-language option discovery, status, enable/disable, configuration, diagnostic testing, and visible test alerts through `Project Rooms\Email Monitor\tools\Manage-CodexWorkflowHealth.ps1`.

Defined in:

- `C:\Codex\Wiki Files\skills\email-monitor\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Email Monitor\README.md`
- `C:\Codex\Wiki Files\Project Rooms\Email Monitor\working\routing-action-log.md` - historical, read-only evidence through 2026-09-10
- `C:\Users\OfficeAssistLogin\.codex\automations\officeassist-morning-email-summary-and-instruction-monitor\automation.toml` after OFFICEASSIST activation
- Email safety rules in `AGENTS.md`.

Important limitations:

- Jenny's summary is active as of 2026-06-29 because Wes explicitly asked to resume it and the Outlook Email connector can read `Jenny@BuyYourHomeLLC.com`.
- Josh's summary is active as of 2026-07-21 because Wes explicitly requested it and delegated Outlook connector access to `IRAManager@SellYourHomeRaleigh.com` was verified.
- Do not substitute another mailbox for Jenny.
- Organize maintains independent Wes and Jenny rule sets for each mailbox's `Inbox/Jean Wright` root. A verified Email Delivery activates each owner whose address appears in To or CC. `Time Cards` has first filing priority for every Josh time-cycle message and for Tim Fleming messages that report his hours worked.
- Keep the automation attached to one dedicated status thread via `target_thread_id` so failure notifications and follow-up stay in one chat.
- Controlled migration target: `01a03956-fe55-7f62-9c0a-17c18f763320` on `OFFICEASSIST` under `OfficeAssistLogin`. Source task `019ecba7-f1cc-7ac1-aaf7-d89a3f21b582` on `WESSTUDIO` is retained paused for rollback. Destination activation and unattended messaging validation remain required.

Tools/services used:

- Shared send-step skill: `C:\Codex\Wiki Files\skills\email-delivery\SKILL.md`
- Outlook/email connector as the preferred production path for Wes mailbox reads and OfficeAssist send verification.
- Local Outlook profile as fallback only when the connector cannot perform the needed send or verification step.
- OfficeAssist mailbox for sending.
- Live Codex session token helper: `C:\Codex\Wiki Files\tools\get-codex-token-summary.ps1`
- Token budget config for optional weekly remaining-percent reporting: `C:\Codex\Wiki Files\tools\codex-token-summary.config.json`
- Text/SMS fallback for failed email summary delivery, when available.

Persistent send-verification rule:

- As confirmed from the successful 2026-06-09 run, a connector-verified OfficeAssist Drafts item followed by a connector-verified OfficeAssist Sent Items record is an acceptable production send path even when `OfficeAssist@BuyYourHomeLLC.com` is not mounted as a local Outlook mailbox root on that machine.

Workflow boundary:

- The morning-summary automation keeps responsibility for mailbox scanning, cutoff selection, message prioritization, summary drafting, and attachment decisions.
- The shared `email-delivery` skill handles the send step only: Outlook connector preference, sender safety, attachment input shape, Sent Items verification, local Outlook fallback, and failure reporting.
- For direct Project Room handoffs, the requester owns purpose, authorization, sender request, To/CC/BCC, subject, exact plain-text body, attachments and required status, and workflow restrictions. Email Monitor owns package completeness checks, request-ID duplicate prevention, durable delivery state, delivery coordination, callback reporting, and escalation to Wes.
- Defined mode: Email Summary scans Boss's, Jenny's, and Josh's Outlook mailboxes once daily, drafts priority summaries with usage totals, adds the read-only Manager Task mode list to Josh's summary, hands delivery to `email-delivery`, verifies OfficeAssist Sent Items, and updates summary state.
- Defined mode: Health Check owns independent mutex-protected Windows supervisors on assigned machines. WesStudio runs `workflow-health-registry.json` with Email Monitor and Invoice Entry enabled. OfficeAssist keeps Email Monitor disabled in `officeassist-workflow-health-registry.json`; Doc Scan remains unchanged pending migration evidence review. Both use the same canonical evaluator while keeping machine-local tasks, state, diagnostics, and mutexes. The control surface selects the current machine registry by default. Options, Status, Enable, Disable, Configure, Test, and TestAlert remain available.
- Defined mode: Task Health reviews Email Monitor's operational task context and durable-state readiness. It reports measured signals and stops for Wes approval; approved rollover verifies one replacement, retargets the existing heartbeat and specifically authorized task-ID dependencies, and archives the predecessor only after delivery and routing safety checks pass.
- Defined mode: Gracious Millionaire Email Routing routes Gracious Millionaire emails by Outlook reference and external Teams source path when materialized, records the Outlook message id in Email Monitor memory, and sends a direct project-room thread handoff without drafting the book response in this Email Monitor thread.
- Defined mode: Brynda Suit Email Routing routes Brynda Suit emails by Outlook reference and external Teams source path when materialized, records the Outlook message id in Email Monitor memory, and sends a direct task handoff without drafting the Brynda Suit response in this Email Monitor thread.
- Defined mode: Web Site Email Routing routes `GM Site` / REI BlackBook website emails by Outlook reference and external Teams source path when materialized, records the Outlook message id in Email Monitor memory, and sends a direct REI Blackbook thread handoff without editing or publishing the website in this Email Monitor thread.
- Defined mode: Email Delivery handles authorized Email Monitor sends and immediate direct handoffs from other Project Rooms through the shared `email-delivery` skill. Each direct package must include a unique request ID, origin Project Room and task/thread ID, authorization basis, sender, To/CC/BCC, subject, exact plain-text body, absolute attachment paths, attachment-required status, workflow restrictions, and callback task/thread ID. Email Monitor rejects incomplete packages, checks durable request records before sending, prevents duplicate sends, verifies sender/recipients/subject/attachments in OfficeAssist Sent Items, and returns a fixed success or unresolved-failure result to the callback task.
- Defined mode: Organize files direct-root messages in Wes's and Jenny's separate `Inbox/Jean Wright` scopes after verified deliveries or an explicit Organize request. Each mailbox has an independently maintained folder and precedence rule set. `Time Cards` overrides the other filing classes for all Josh reported-hours and Time Card cycle messages, regardless of sender or status, and for Tim Fleming messages that report his hours worked.
- Invoice Entry may submit properly authorized delivery packages for vendor invoice-accuracy verification, Time Card invoice verification, Wes approval/payment review, or post-Wes-approval status notices. Route Vendor Invoice's no-vendor-contact rule applies during intake routing and does not override a later delivery specifically authorized under Invoice Entry's saved rules.
- Routine routing and delivery outcomes are recorded outside Git in compact runtime state, the Teams rolling log, Outlook/Sent Items, and authoritative central Project Room messaging records as applicable. The Git routing log is historical and read-only after 2026-09-10.
- Development work, source inventory, open questions, and review-ready handoffs for this workflow live in `C:\Codex\Wiki Files\Project Rooms\Email Monitor\`.

## Email Delivery

Type: wiki-managed support skill.

Status: active.

Purpose:

- Provide shared OfficeAssist email sender-safety, Outlook connector preference, attachment input handling, sent-item verification, and failure reporting for Admin workflows that send from `OfficeAssist@BuyYourHomeLLC.com`.
- Execute Email Monitor delivery packages received directly from authorized Project Rooms while the requesting workflow retains all message and authorization decisions.
- Keep workflow-specific email content and package rules in the calling workflow.

Defined in:

- `C:\Codex\Wiki Files\skills\email-delivery\SKILL.md`

Important rules:

- The calling workflow supplies recipients, subject, body, attachments, and any stricter recipient/package limits.
- Prefer the Outlook Email connector shared/delegated mailbox send action, enable Sent Items saving, use structured recipient objects, and pass attachments as a list of absolute local paths.
- Verify the expected subject, To/CC/BCC recipients, sender, and required attachment presence in OfficeAssist Sent Items; record the sent message id, timestamp, and verification result in the calling workflow's log.
- Make one schema-correct retry only when the first connector error clearly identifies the correction; otherwise stop and report the proposed message details and attachment paths.
- Use local Outlook only as fallback when connector send or verification is unavailable.

## Doc Scan

Type: wiki-managed skill plus heartbeat automation plus dedicated task.

Status: active.

Automation id:

- `doc-scan`

Dedicated task/thread id:

- `01a07d59-9052-7623-a03c-f2b80b9116e0`

Schedule:

- Every 15 minutes on weekdays from 10:00 AM through 4:45 PM Eastern.
- The supporting `Codex - Doc Scan Scratch Downloader` Windows task checks download requests every minute through `Invoke-DocScanScratchDownloaderHidden.vbs` using `wscript.exe`; it must not launch recurring PowerShell directly or display a console.

Purpose:

- Check scanned PDFs in the Office Admin scan intake folder.
- Receive Jean Dispatcher scanned-statement intake in the dedicated Doc Scan task before any Invoice Entry handoff.
- Use the SharePoint/Teams connector as the default source and destination path for scans and destination-folder matching when available, with a verified machine-local scratch root for processing and local synced folders only as verified fallback.
- Split combined scans into separate financial/admin documents, including property closing packages and signed operating-agreement packages.
- Name outputs using approved conventions.
- Route mortgage statements, credit card statements, bank statements, invoices, receipts, property closing documents, signed operating agreements, tax forms, and related documents to the correct Teams/SharePoint folder.
- Write logs and archive original scans.
- Resume one dedicated Codex chat for status, follow-up, and automation tuning instead of creating a fresh standalone run thread each time.

Defined in:

- Canonical skill source: `C:\Codex\Wiki Files\skills\doc-scan\SKILL.md`
- Project room: `C:\Codex\Wiki Files\Project Rooms\Doc Scan\README.md`
- Scratch downloader installer: `C:\Codex\Wiki Files\Project Rooms\Doc Scan\tools\Install-DocScanScratchDownloader.ps1`
- Hidden scratch downloader launcher: `C:\Codex\Wiki Files\Project Rooms\Doc Scan\tools\Invoke-DocScanScratchDownloaderHidden.vbs`
- Historical outcome log: `C:\Codex\Wiki Files\Project Rooms\Doc Scan\working\scanned-document-action-log.md`; read-only after 2026-09-10
- Installed local skill copy on OFFICEASSIST: `C:\Users\OfficeAssistLogin\.codex\skills\doc-scan\SKILL.md`
- Automation on OFFICEASSIST: `C:\Users\OfficeAssistLogin\.codex\automations\doc-scan\automation.toml`
- Wiki support:
  - `Document Scanning SOP.md`
  - `Document Scanning Skill Spec.md`
  - `Document Scanning Folder Map.md`
  - `Invoice and Receipt Processing Notes.md`
  - `Invoice Project List.md`

Important rules:

- Never delete source scans.
- Delete a scanner-created intake subfolder after all of its sources have been resolved, archived originals and required outputs/logs have been verified, and a recursive recheck confirms the subfolder is completely empty. Leave nonempty subfolders in place, and never apply this cleanup to permanent workflow folders.
- Never overwrite filed PDFs.
- Never pay invoices or contact vendors.
- Routine scan outcomes are recorded in SharePoint/Teams `Scanned Files\Logs`, and cross-PR handoffs in the authoritative central messaging record. The Git scan-action log is historical and read-only after 2026-09-10; generated OCR, render, packet, and split-working artifacts stay out of Git unless Wes explicitly identifies one as durable source material.
- If routing confidence is low, route to review and log why.
- Assume pages absent from a scan were intentionally skipped. Page gaps alone do not block delivery or Invoice Entry handoff; file clearly identified captured pages and record the page coverage without claiming the full document was received.
- Each computer expected to process Doc Scan intake must have its own machine-local `doc-scan` heartbeat attached to that computer's current `Doc Scan` task under the `Wiki Files` project. Missing automations or automations targeting obsolete task ids are `pending automation setup`, not healthy scan processing.
- Keep the automation attached to one dedicated status thread via `target_thread_id` so the user can review run history and adjust behavior in one place.
- Use quiet-run behavior with `DONT_NOTIFY` when no new scans are found so routine empty checks do not create visible chat noise.
- OFFICEASSIST verification on 2026-09-29 found exactly one active scan-intake automation: `doc-scan`, targeting task `01a07d59-9052-7623-a03c-f2b80b9116e0`, with the established weekday 10:00 AM-4:45 PM Eastern fifteen-minute schedule and `failed_runs_only` notification policy. The run processed the accumulated intake and verified the resulting SharePoint files and logs.

## Codex Skill Source Control

Type: wiki-managed skill system.

Status: active.

Purpose:

- Keep Buy Your Home admin skills versioned in the Admin wiki.
- Sync canonical wiki skill folders into each computer's local Codex skills folder.
- Make skill updates portable across computers through the normal GitHub pull and local sync process.

Defined in:

- `C:\Codex\Wiki Files\Codex Skill Source Rule.md`
- `C:\Codex\Wiki Files\tools\sync-codex-skills.ps1`
- `C:\Codex\Wiki Files\skills\`

Important rules:

- Edit canonical skill source under `C:\Codex\Wiki Files\skills`.
- Treat `%USERPROFILE%\.codex\skills` as the installed local copy only.
- After changing a wiki-managed skill, commit locally. Sync or push only when Wes says the skill is ready, asks for it, or the skill change is a finished product.

## Admin Request Wrapup

Type: wiki-managed skill.

Status: active.

Purpose:

- Apply Wes's request wrap-up rules for Admin wiki work.
- Report one total elapsed time for each request.
- Prevent automatic Git pushes until Wes says the work is a finished product, explicitly asks for a push, or the deliverable is clearly final and ready to publish.

Defined in:

- `C:\Codex\Wiki Files\skills\admin-request-wrapup\SKILL.md`
- `C:\Codex\Wiki Files\AGENTS.md`

Important rules:

- Include total request time in final responses.
- Say whether a commit was made and whether it was pushed.
- Do not report per-step timing unless Wes asks.

## Create PR

Type: wiki-managed skill plus project room plus dedicated chat.

Status: active.

Purpose:

- Create and maintain the standard Buy Your Home Project Room package.
- Set up new Project Room folders, README files, working ledgers, matching wiki-managed skills, registry entries, and dedicated startup chats.
- Preserve the canonical Admin wiki location and leave unrelated dirty work alone.

Defined in:

- `C:\Codex\Wiki Files\skills\create-pr\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Create PR\README.md`

Dedicated chat:

- Chat name: `Create PR`
- Thread id: `019fdc5e-a1da-7e10-b388-a3be3830ac89`
- Execution machine is `WESSTUDIO`. The August 2026 validation covers the existing destination. The two-way setup procedure with Jean requires a verified rollout and both ends ready. It adds no automatic pickup.

Important rules:

- Use the standard Project Room startup text from `Project Room Chat Startup Rule.md`.
- Create new PR materials on `main` unless Wes explicitly asks for a branch.
- Add `main` working-branch guidance to each new Project Room README.
- Require one exact task and registration, directed permissions, host access and one verified synthetic lifecycle. Keep a new room pending through `-Stage PrePromotion`. Verify the authorized candidate with `-Stage Final` and confirm the deployed version. Require `-RequireCrossMachine` and verified unattended evidence for both checks on remote routes.
- Do not create Teams folders, automations, or external deliverables unless Wes explicitly asks.
- Commit only the scoped Project Room, skill, registry, and index files for the room being created.

## Brynda Suit

Type: wiki-managed skill plus project room plus dedicated chat.

Status: draft.

Purpose:

- Organize Brynda Suit source material, missing details, review questions, and outputs.
- Prepare review-ready drafts, summaries, checklists, or handoffs from authoritative source material.
- Keep external actions, email sending, filing, and legal or financial decisions gated behind explicit Wes approval and applicable workflow rules.

Defined in:

- `C:\Codex\Wiki Files\skills\brynda-suit\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Brynda Suit\README.md`

Dedicated chat:

- Chat name: `Brynda Suit`
- Thread id: `019f61c3-d4c0-7a52-a5a0-e4066ea9b303`

Important rules:

- Work on `main` unless Wes explicitly asks for a branch.
- Do not edit another Project Room's files or matching skill unless Wes explicitly authorizes that specific cross-PR edit.
- Use the Project Room source inventory before drafting review-ready outputs.
- Do not create Teams folders or automations unless Wes explicitly asks.

## LD Evans

Type: wiki-managed skill plus project room plus dedicated chat.

Status: draft.

Purpose:

- Organize LD Evans source material, missing details, review questions, and outputs.
- Prepare review-ready drafts, summaries, checklists, or handoffs from authoritative source material.
- Keep external actions, email sending, filing, and legal or financial decisions gated behind explicit Wes approval and applicable workflow rules.

Defined in:

- `C:\Codex\Wiki Files\skills\ld-evans\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\LD Evans\README.md`

Dedicated chat:

- Chat name: `LD Evans`
- Thread id: `019f6ffe-d7b7-71f0-87d7-17b8e453f59e`

Important rules:

- Work on `main` unless Wes explicitly asks for a branch.
- Do not edit another Project Room's files or matching skill unless Wes explicitly authorizes that specific cross-PR edit.
- Use the Project Room source inventory before drafting review-ready outputs.
- Do not create Teams folders or automations unless Wes explicitly asks.

## Jennys Drawings

Type: wiki-managed skill plus project room plus dedicated chat.

Status: draft.

Purpose:

- Organize Jennys Drawings source images, notes, missing details, review questions, and outputs.
- Prepare review-ready drafts, summaries, captions, checklists, or handoffs from authoritative source material.
- Keep publication, sharing, sending, and external posting gated behind explicit Wes approval and applicable workflow rules.

Defined in:

- `C:\Codex\Wiki Files\skills\jennys-drawings\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Jennys Drawings\README.md`

Dedicated chat:

- Chat name: `Jennys Drawings`
- Thread id: `019f700e-419a-7280-ba62-c01fe032b5b7`

Important rules:

- Work on `main` unless Wes explicitly asks for a branch.
- Do not edit another Project Room's files or matching skill unless Wes explicitly authorizes that specific cross-PR edit.
- Use the Project Room source inventory before drafting review-ready outputs.
- Do not publish, share, send, or externally post drawings unless Wes explicitly authorizes that specific action.
- Do not create Teams folders or automations unless Wes explicitly asks.

## Lowes Order

Type: wiki-managed skill plus project room plus dedicated chat.

Status: draft.

Purpose:

- Organize Buy Your Home Lowe's order source material, missing details, review checklists, and order handoffs.
- Use Chrome with Wes's existing Lowe's session to add email-requested items to the Lowe's cart for review.
- Prepare order drafts or summaries from authoritative source material.
- Keep purchase submission gated behind Wes's explicit approval for the specific order action.

Defined in:

- `C:\Codex\Wiki Files\skills\lowes-order\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Lowes Order\README.md`

Dedicated chat:

- Chat name: `Lowes Order`
- Thread id: `019f5845-fb96-7370-baf2-b8f00fddffae`

Important rules:

- Do not place purchases, spend money, submit orders, change payment details, or approve substitutions unless Wes explicitly approves the specific order action.
- Filling the cart is allowed from authoritative email instructions; checkout and payment remain approval-gated.
- Josh Kennedy is an authorized instruction sender for safe Lowe's cart preparation.
- When the cart is filled to the extent safely possible, confirm to the sender and separately notify Wes to approve it on the Lowe's website. If uncertainties remain, email the sender with Wes copied.
- Prefix Lowes Order follow-up subjects with `[Lowes Order]` and state that future source emails should identify the mode in the subject.
- Use the Project Room source inventory before drafting review-ready order outputs.
- Do not create Teams folders or automations unless Wes explicitly asks.

## Manager

Type: wiki-managed skill plus project room plus dedicated chat.

Status: draft.

Purpose:

- Hold Manager source material, missing details, review questions, and outputs.
- Maintain user-reported Manager attributes for Josh Kennedy and preserve the controlling MoU source once retrieved from the Sell Your Home channel.
- Define the recurring Manager workflow once Wes provides the remaining triggers and expected outputs.
- Prepare review-ready drafts, summaries, checklists, or handoffs from authoritative source material.

Defined in:

- `C:\Codex\Wiki Files\skills\manager\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Manager\README.md`

Dedicated chat:

- Chat name: `Manager`
- Thread id: `019f8274-5b7e-7170-a051-f7944954de82`

Important rules:

- Work on `main` unless Wes explicitly asks for a branch.
- Do not edit another Project Room's files or matching skill unless Wes explicitly authorizes that specific cross-PR edit.
- Use the Project Room source inventory before drafting review-ready outputs.
- Use the Admin wiki Email Delivery workflow used by Email Monitor for any authorized Manager email send.
- Do not send email, external messages, make purchases, change legal/financial documents, or perform live operational actions unless Wes explicitly authorizes the specific action.
- Do not create Teams folders or automations unless Wes explicitly asks.

## Codex Environment

Type: wiki-managed skill plus project room plus dedicated chat.

Status: draft.

Purpose:

- Inventory the WesStudio Codex/Admin wiki working environment as the baseline.
- Remote into other computers only when Wes authorizes the specific target computer and setup session.
- Install and configure approved apps, runtimes, repository paths, Codex skills, connectors, and verification checks needed to replicate the WesStudio Codex environment.
- Preserve target-computer setup notes, missing prerequisites, blockers, and verification results.

Defined in:

- `C:\Codex\Wiki Files\skills\codex-environment\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Codex Environment\README.md`

Dedicated chat:

- Chat name: `Codex Environment`
- Thread id: `019f84d0-78d4-7013-8c07-42c01f961be1`

Messaging readiness:

- Execution machine: `WESSTUDIO`.
- Dispatchable: No - pending messaging registration and validation completion.
- Manifest: `config\pr-messaging-manifests\codex-environment.json`.
- Exact local client registration and host access reverified 2026-10-09; guarded `0.4.8` worker enrollment completed. One natural-worker synthetic submission is queue-acknowledged, but the task remains `notLoaded` without acceptance. Preserve that submission; unattended lifecycle remains required before result returns or production routing.
- Evidence: `Project Rooms\Create PR\outputs\Handoff Registration Audit 2026-10-08.md`.

Important rules:

- Work on `main` unless Wes explicitly asks for a branch.
- Do not remote into any computer unless Wes authorizes that target computer and setup session.
- Do not store passwords, tokens, recovery codes, license keys, or live secrets in the wiki, Project Room, skill, git history, scripts, or chat handoff notes.
- Do not install paid apps, remote-control tools, VPNs, credential managers, browser extensions, system-level agents, or make security-setting changes unless Wes explicitly approves the exact item.
- Use `C:\Codex\Wiki Files` as the Admin wiki working repo path on target computers; do not treat Teams-synced wiki folders as the working repo.
- Use the Project Room target-computer register and verification outputs before marking a computer ready.

## Computers

Type: wiki-managed skill plus project room plus dedicated chat.

Status: draft.

Purpose:

- Track Buy Your Home business computers, including specs, configuration, user/owner, location, apps, remote-access status, security posture, and Codex/Admin wiki readiness.
- Maintain a durable computer register and inventory action log.
- Receive setup-result handoffs from Codex Environment and security-result handoffs from Investigate Computer when those workflows change a computer's known state.

Defined in:

- `C:\Codex\Wiki Files\skills\computers\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Computers\README.md`

Dedicated chat:

- Thread id: `019f96e9-c663-7550-bf20-5829f6cb6c88`

Important rules:

- Do not store passwords, tokens, recovery codes, license keys, payment details, MFA secrets, or other live secrets.
- Route remote setup and Codex environment replication to Codex Environment by default unless Wes explicitly assigns the setup run to Computers.
- Route suspected compromise or active remote-control concerns to Investigate Computer.
- Record verified computer facts in `Project Rooms\Computers\working\computer-register.md`.
- Record final inventory/configuration outcomes in `Project Rooms\Computers\working\computer-inventory-action-log.md`.
- No automation is currently attached.

## Sync Github

Type: wiki-managed skill plus project room, per-computer Windows safe-sync task, and status-reader heartbeat.

Status: active and dispatchable; OFFICEASSIST Windows task installed and validated on 2026-09-13; other computers require separate deployment.

Purpose:

- Keep `C:\Codex\Wiki Files` current with `origin/main` on every enrolled Buy Your Home computer.
- Run Git outside the Codex sandbox at logon and daily at 5:30 AM Eastern; apply only clean fast-forward pulls.
- Write an atomic local status file for Codex to read without invoking Git.
- Surface dirty worktrees, local-only commits, divergence, authentication failures, and per-computer enrollment gaps without overwriting local work.

Defined in:

- `C:\Codex\Wiki Files\skills\sync-github\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Sync Github\README.md`

Dedicated chat:

- Thread id: `01a02a26-6ffa-7e52-a8ce-825ca0bfe3f0`

Automation:

- Windows task: `BuyYourHome-SyncGithub`, non-administrator limited run level, at logon and daily at 5:30 AM Eastern.
- Runner: `C:\Codex\Wiki Files\tools\sync-github\Invoke-SafeAdminWikiSync.ps1`.
- Status: `%LOCALAPPDATA%\BuyYourHome\SyncGithub\status.json`.
- Codex heartbeat id: `sync-gethub-daily`, attached to the existing machine-local `Sync Github` task.
- Heartbeat schedule: daily at 5:30 AM Eastern; read status only and never run Git.

Important rules:

- GitHub is the exchange point; never use a Teams-synced Wiki Files folder as the repository.
- Never auto-commit, stash, reset, clean, rebase, merge, force-push, pull over dirty work, or automatically push local commits.
- Codex Environment retains remote deployment, machine setup, broader environment updates, and installed-skill synchronization.

## Facebook Engagement

Type: wiki-managed skill plus project room plus dedicated chat.

Status: active and dispatchable on demand.

Purpose:

- Review photos or references Wes explicitly makes available, including future authorized Google Photos sources.
- Prepare engaging Facebook Page post drafts, photo order, captions, optional calls to action, hashtags, and accessibility notes.
- Preserve draft outcomes and approval state without unauthorized external Google/Facebook action.

Defined in:

- `C:\Codex\Wiki Files\skills\facebook-engagement\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Facebook Engagement\README.md`

Dedicated chat:

- Thread id: `019fe20a-db88-7602-a4a7-544d1be0ceee`

Important rules:

- Do not access Google Photos or publish, schedule, react, comment, message, contact anyone, or take another external Google/Facebook action without the required authorization.
- Each external Facebook post requires Wes's specific final authorization unless a later documented workflow explicitly grants it.
- Marketplace seller and sourcing work remains owned by Marketplace.
- No automation is attached.

## Marketplace

Type: wiki-managed skill plus project room plus dedicated chat plus heartbeat automation.

Status: paused by Wes as of 2026-08-05.

Purpose:

- Pursue Facebook Marketplace tool opportunities for profitable resale.
- Evaluate listing price against likely resale value, condition, brand/model, fees, travel/pickup cost, repair risk, and target profit.
- Use authorized Facebook Messenger sessions to make offers and engage sellers within approved offer limits.
- Email Wes when a seller accepts an offer or a conversation reaches a likely agreement.

Defined in:

- `C:\Codex\Wiki Files\skills\marketplace\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Marketplace\README.md`

Dedicated chat:

- Thread id: `019fb5b0-6c29-7b32-822b-aa13b5920c29`

Automation:

- Heartbeat id: `marketplace-seller-response-monitor`.
- Status: paused.
- Configured schedule when active: every 15 minutes from 8:00 AM through 9:45 PM Eastern, daily.
- Target: Marketplace thread `019fb5b0-6c29-7b32-822b-aa13b5920c29`.
- Storage: `C:\Users\wesbr\.codex\automations\marketplace-seller-response-monitor\automation.toml`.
- Scope: check only tracked Marketplace seller conversations awaiting responses, remain quiet when nothing changed, avoid duplicate processing, record new seller messages, negotiate only at or below the recorded safe maximum, and stop before commitments.
- Agreement rule: when a seller accepts, appears ready to agree, or gives a profitable counter within the recorded safe maximum, use Email Delivery to notify Wes and do not proceed to payment, pickup, reservation, scheduling, address exchange, phone exchange, or another commitment.

Important rules:

- Marketplace activity and its seller-response heartbeat remain paused until Wes explicitly resumes Marketplace.
- While paused, do not search listings, evaluate new opportunities, message sellers, monitor conversations, negotiate, or send Marketplace notifications.
- Do not store Facebook credentials, MFA codes, payment details, seller private contact details beyond deal necessity, or other live secrets.
- Do not send a Messenger offer unless the listing is clearly identified, the maximum offer is calculated and recorded, and the message stays at or below an approved maximum.
- If no approved max-offer rule exists for the listing/search, ask Wes before sending the offer.
- Do not agree to buy, pay, place a deposit, reserve, schedule pickup, exchange addresses, exchange phone numbers, ship, or otherwise make a binding commitment without Wes's specific approval for the exact deal.
- Use Email Monitor's Email Delivery mode or `skills\email-delivery\SKILL.md` for seller-agreement email notifications to Wes.

## Credit Worthiness Evaluator

Type: wiki-managed skill plus project room.

Status: active.

Purpose:

- Refresh buyer source documents into the Credit Worthiness Evaluator project room.
- Evaluate tenant-buyer creditworthiness and ability to repay for seller-financed or Contract for Deed transactions.
- Produce/update an Investment Services, LLC formal report and copy that report back into the live buyer source folder.

Defined in:

- `C:\Codex\Wiki Files\skills\credit-worthiness-evaluator\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Credit Worthiness Evaluator\README.md`

Important rules:

- Distinguish gross business deposits from verified borrower-level net income.
- Keep project-room outputs in the project room, and copy the final formal report to the buyer folder where the source files were retrieved.
- Do not push Git changes unless Wes says the work is finished or explicitly asks for a push.

## Contract for Deed

Type: wiki-managed skill plus project room.

Status: active.

Purpose:

- Refresh and regenerate contract-for-deed seller document packages from project spreadsheets.
- Preserve Wes-edited prototypes, refresh values from the `Docs` worksheet, and generate clean drafts or attorney-review packages.
- Current active package is 320 Rose.

Defined in:

- Skill source: `C:\Codex\Wiki Files\skills\contract-for-deed\SKILL.md`
- Project room: `C:\Codex\Wiki Files\Project Rooms\Contract for Deed\README.md`

Important rules:

- Use the project room for project-specific prototypes, scripts, staged spreadsheets, outputs, and source history.
- Use the skill as the reusable workflow wrapper.
- Do not include deed documents unless Wes changes the package scope.

## Amortization

Type: wiki-managed support skill plus project room.

Status: draft.

Purpose:

- Create a formal 12-month amortization chart from a Buy Your Home project spreadsheet.
- Read the worksheet currently referred to as `amateurization`, with `amortization` as the normalized spelling for skill/output language.
- Accept a caller-supplied output folder and drop the finished chart there.
- Support Contract for Deed and other seller-financing workflows that need a reusable amortization output.

Defined in:

- `C:\Codex\Wiki Files\skills\amortization\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Amortization\README.md`

Important rules:

- Do not infer or search for the output folder when called by another skill.
- Do not modify the source spreadsheet unless Wes explicitly asks.
- Stop and report missing or ambiguous spreadsheet terms rather than guessing.

## CMA Report

Type: wiki-managed skill.

Status: active.

Purpose:

- When the owner asks for a report for a property, keep the working report in the wiki/project room and copy the completed report to the matching Teams-synced property folder.
- Use the matched property folder under `C:\Users\wesbr\Buy Your Home\Buy Your Home - Property`, then copy the report into that property's `Owning` folder.
- Avoid silent overwrites. If a report with the same name already exists, create a timestamped copy unless the owner explicitly approves replacement.

Defined in:

- `C:\Codex\Wiki Files\skills\cma-report\SKILL.md`

Important rules:

- A request for a property report counts as standing permission to copy the final report deliverable into Teams `Owning`.
- Use `Owner-provided` in report assumptions and valuation reasoning instead of the owner's personal name.
- Do not create new Teams property folders or choose between multiple possible property matches without the owner's approval.

## Grocery List Handler

Type: wiki rule and data workflow.

Status: active.

Purpose:

- Maintain the grocery list when Boss or Jenny asks through approved channels.
- For full-list requests, group items logically by how they are found in the store.

Defined in:

- `C:\Codex\Grocery List`
- `C:\Codex\Wiki Files\operations\grocery-list\`

Triggered by:

- Direct user requests in Codex.
- Approved Boss/Jenny REI texts handled by the REI Text Message Watcher.

## AI Project Room Workflow

Type: wiki workflow.

Status: active.

Purpose:

- Prepare sources before drafting or redesigning complex deliverables.
- Inventory sources, identify duplicates/conflicts, record missing context, and draft only from authoritative inputs.

Defined in:

- `Project Room Workflow.md`
- `prompts\build-project-room.md`
- `templates\project-room-readme.md`

Use when:

- A task depends on multiple source files, emails, scans, notes, spreadsheets, or prior drafts.

## Template to Project

Type: wiki-managed skill plus project room.

Status: active.

Purpose:

- Migrate approved worksheet, workbook, and worksheet-mode designs from a prototype workbook into active Buy Your Home project-management spreadsheets.
- Maintain worksheet-mode rules, rollout target lists, rollback procedures, validation logs, migration logs, and lessons learned.
- Keep active project spreadsheet structures consistent across projects after Wes approves a design change.

Defined in:

- `C:\Codex\Wiki Files\skills\template-to-project\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Template to Project\README.md`
- `C:\Codex\Wiki Files\Project Rooms\Template to Project\Project Spreadsheet Expense Placement Rules.md`
- `C:\Codex\Wiki Files\Project Rooms\Template to Project\Worksheet Modes`

Important boundaries:

- Does not insert individual invoice, receipt, or statement-line records into project spreadsheets; that belongs to Invoice Entry.
- Does not inspect scans, split documents, OCR invoices, or route invoice files; that belongs to Doc Scan.
- Does not edit another project room's files or skill source without exact Wes approval.

## Project Management Spreadsheet Rewrite

Type: planning/history project room.

Status: active/planning.

Purpose:

- Preserve earlier planning for a broader project-management spreadsheet rewrite.
- Use `Template to Project` for current template-to-active-project migration work unless Wes specifically asks to work in this planning room.

Defined in:

- `Project Rooms\Project Management Spreadsheet Rewrite\README.md`
- `Project Rooms\Project Management Spreadsheet Rewrite\working\source-inventory.md`
- `Project Rooms\Project Management Spreadsheet Rewrite\working\duplicate-and-conflict-log.md`
- `Project Rooms\Project Management Spreadsheet Rewrite\working\missing-context.md`

Next needed inputs:

- Current Project Management spreadsheet or master template.
- At least one good project instance.
- At least one messy or frustrating project instance.
- Desired reports and project lifecycle stages.

## Properties

Type: wiki-managed skill plus project room.

Status: draft.

Purpose:

- Create the folder and file package for new Buy Your Home property projects after Wes confirms the address and template source.
- Track all properties handled by this workflow, including template choice, created paths, Profit cleanup status, blockers, and review notes.

Defined in:

- `C:\Codex\Wiki Files\skills\properties\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Properties\README.md`

Important rules:

- Track each property setup request in `Project Rooms\Properties\working\property-tracker.md`.
- When Wes says to create a new project, first suggest an existing project to use as the template for the new project spreadsheet and associated folders.
- Wait for Wes to confirm the suggested template project or provide another project to use instead.
- Use the confirmed template project and Wes-provided address for the new project spreadsheet and associated folders.
- When creating the new project spreadsheet, review the `Profit` sheet and blank out prototype/template-specific values while preserving formulas, labels, structural formatting, and reusable assumptions.
- If it is unclear whether a `Profit` sheet value is template-specific or reusable, record it for review instead of deleting it.
- Do not use Properties when an existing specialized project room is the better fit.

## Confidential

Type: wiki-managed skill plus project room plus dedicated chat.

Status: draft.

Purpose:

- Hold sensitive Buy Your Home Admin wiki work that Wes explicitly routes to Confidential.
- Keep confidential source notes, working analysis, open questions, privacy notes, and review-ready outputs separated from other Admin wiki work.
- Prevent accidental sharing of Confidential materials outside the Admin wiki unless Wes specifically authorizes the transfer or an existing workflow rule clearly requires it.

Defined in:

- `C:\Codex\Wiki Files\skills\confidential\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Confidential\README.md`

Dedicated chat:

- Thread id: `019f47a8-b32a-73a0-9bc4-9e493f1b0c5e`

Important rules:

- Do not store passwords, authentication tokens, payment card numbers, bank login credentials, seed phrases, or other live secrets in the project room, skill, git history, or chat handoff notes.
- Do not copy Confidential files to Teams, SharePoint, email, another project room, or an external service unless Wes explicitly asks for that specific transfer or an existing rule clearly requires it.
- Use specialized project rooms instead when Wes names a specific workflow such as Doc Scan, Email Monitor, Contract for Deed, Credit Worthiness Evaluator, or Gracious Millionaire.
- No automation is currently attached.

## REI BlackBook

Type: wiki-managed skill plus project room.

Status: draft.

Purpose:

- Plan, draft, build, QA, and document Buy Your Home REI BlackBook work, including websites, WebTools Sites, lead/contact workflows, text or Profit Dial-related workflows, account-access notes, and future REI BlackBook modules Wes asks Codex to support.
- Use `https://my.reiblackbook.com/webtools/sites` as the current primary work surface through an authorized logged-in browser session when implementation is needed.
- Keep credentials out of the wiki, skill, project room, and git history.

Defined in:

- `C:\Codex\Wiki Files\skills\rei-blackbook\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\REI BlackBook\README.md`
- Current REI Blackbook project-room thread id: `019f4691-5466-7f72-9683-ab5d3b750c25`

Important rules:

- Do not buy domains, paid add-ons, ads, templates, or subscriptions without Wes's explicit approval for the specific purchase.
- Do not publish a site, change DNS, change tracking pixels, replace live content, send texts, alter live lead workflows, or change account settings without Wes's explicit approval for that specific action.
- Record missing website goals, brand assets, compliance language, and access blockers in the project room before drafting final public-facing copy.

## GM Site Iteration

Type: GM heartbeat automation plus REI BlackBook project room.

Status: active.

Automation id:

- `gm-mode-site-iteration`

Schedule:

- Every 30 minutes.
- Current anchor after 2026-07-09 schedule update: first run at 7:52 PM Eastern, then every 30 minutes.

Purpose:

- Run the routine Gracious Millionaire website development loop by auditing, implementing comprehensive live site improvements, QAing the result, and refreshing the local map.
- Inspect the public Gracious Millionaire site and refresh or supersede the local element map.
- Update the improvement backlog or recommendations.
- Draft or implement replacement copy, design cleanup, navigation/page-structure improvements, sidebar/footer cleanup, approved image placement, and form-presentation improvements for mapped generic/off-topic elements when useful.
- Record QA findings for page titles, navigation, links, forms, images, sidebars, footer, generic-template remnants, public privacy risk, SSL/domain status, and next live-edit actions.

Defined in:

- `C:\Codex\Wiki Files\skills\rei-blackbook\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\REI BlackBook\README.md`
- App automation id `gm-mode-site-iteration`

Important limitations:

- Use `Project Rooms\REI BlackBook\working\gm-mode-run-lock.md` to prevent overlapping GM runs. If a fresh lock exists, do not inspect or edit the live site. If the lock is 3 hours old or older, record a stale-lock takeover, replace the lock, and proceed.
- Wes broadened GM on 2026-07-10: live comprehensive design, site-structure, navigation, layout, sidebar/footer, approved image-placement, visible-copy, and form-presentation improvements are authorized for the Gracious Millionaire site.
- Wes established the creative charter on 2026-07-15: treat Gracious Millionaire as a book-centered editorial experience, work in coherent 45-90 minute design iterations when useful backlog remains, preserve each run's learning in `working\gm-mode-iteration-ledger.md`, and resume from the exact prior continuation point instead of repeatedly auditing from zero.
- Current activation state: `ACTIVE`. The 30-minute cadence is a wake-up schedule, not a run-duration limit. After acquiring the lock, one invocation should complete and QA successive unblocked objectives for approximately 45-90 minutes, or until the backlog is exhausted, a required approval or external dependency blocks progress, or browser instability makes continued live work unsafe. Do not clear the lock and end merely because one small iteration finished.
- Wes authorized a standing GM completion-backlog email on 2026-07-17. At the end of every substantive GM run, send one concise email from `OfficeAssist@BuyYourHomeLLC.com` to `WesWill@BuyYourHomeLLC.com` listing completed live changes, QA status, remaining backlog in priority order, blockers or approvals needed, the recommended next objective, and lock-clear status. Follow `skills\email-delivery\SKILL.md` and verify the sent copy in OfficeAssist Sent Items. Do not send this email for fresh-lock overlap exits, no-op heartbeat checks, or runs that never began substantive work. Report send or verification failures visibly in the project-room thread.
- Do not activate outbound form/SMS/email/lead workflows, change who receives submitted leads or messages, upload personal Google Photos publicly, expose or change public contact details, change DNS/domain settings, purchase anything, push Git changes, send messages, publish manuscript content, or make legal/financial/compliance claims from the automation unless Wes explicitly approves that specific action.
- Use DONT_NOTIFY only when another fresh run owns the lock or no authorized useful design work remains. A failed builder path should cause the run to switch objectives, not end. Notify Wes when live changes were made, meaningful findings remain, new blockers occur, high-risk approval is needed, or QA finds broken pages, generic/off-topic content, public privacy risk, workflow/form risk, SSL/domain issues, or recommended next actions.

## Dashboard

The read-only Deferred work view under Needs Wes groups exceptions by owning room from the existing attention snapshot. The owner can resolve the displayed reference to the original message. See [[Project Room Messaging Rule#Defer Individual Exceptions Across All Project Rooms]].

Type: wiki-managed skill plus project room and local dashboard.

Status: active initial design.

Purpose:

- Provide a locally hosted, searchable directory of all Project Rooms and their recorded functionality.
- Show functional grouping, current status, matching skill, and canonical README navigation.
- Refresh dashboard data from canonical Project Room README files without changing those source rooms.

Defined in:

- `C:\Codex\Wiki Files\skills\dashboard\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Dashboard\README.md`

Dedicated task:

- Thread id: `019fc52f-858a-72e1-926b-a0f6fbf0fd89` (`Start the Buy Your Home Dashboard Project Room.`)

Automation:

- None. Refresh and launch are local, on-demand actions.

Important limitations:

- Local-only; no external publication is authorized.
- Dashboard grouping is navigation metadata and does not change Project Room ownership or routing.
- Dashboard does not edit another Project Room to improve its displayed information.

## Invoice Entry

Type: wiki-managed skill plus project room plus backup heartbeat automation, Josh biweekly payment-invoice automation, and dedicated chat.

Status: active.

Purpose:

- Receive structured invoice packets after Doc Scan has completed the normal scanned invoice/receipt intake path: inspection/OCR, splitting when needed, invoice/receipt identification, project/property routing, Teams/project-folder save or copy, scan log entry, and packet creation.
- Other intake sources are out of scope unless Wes separately approves and documents them.
- Resolve the active Teams/SharePoint project-management workbook and target worksheet.
- Check for duplicate invoice records.
- Insert invoice records into approved project-spreadsheet expense areas, starting with Vendor Tabs Mode yellow actual-invoice sections.
- Validate affected totals, downstream `Gnatt Chart` values, workbook links, and clean Excel open/save behavior.
- Report uncertain routing or duplicate risk to Wes instead of guessing.

Defined in:

- `C:\Codex\Wiki Files\skills\invoice-entry\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Invoice Entry\README.md`

Dedicated chat:

- Thread id: `01a03956-fa4f-77c1-9ab7-f709e5f1174e`
- Execution machine: `OFFICEASSIST`.
- Messaging status: `Ready and dispatchable` on `OFFICEASSIST`. Canonical task `01a03956-fa4f-77c1-9ab7-f709e5f1174e`; lifecycle completed `2026-09-10T15:51:22.7830079Z` with one notification, one attempt, dispatcher task `01a03956-fe55-7f62-9c0a-17c18f763320`, automation `officeassist-morning-email-summary-and-instruction-monitor`, and `manual_intervention: false`. Canonical manifest: `config\pr-messaging-manifests\invoice-entry.json`.

Automation:

- Standalone cron id: `invoice-entry-to-projects-backup-heartbeat`; display name: `Invoice Entry Backup Monitor`.
- Status: **DELETED on WESSTUDIO as of 2026-09-18**, explicitly authorized by Wes after pausing. App deletion confirmed; the three redundant execution tasks were previously archived. Do not recreate the obsolete monitor without new authorization.
- Historical schedule: noon and 4:00 PM Eastern as backup; no longer scheduled.
- Current transport coverage: the OFFICEASSIST deterministic worker delivers durable messages to current Invoice Entry task `01a03956-fa4f-77c1-9ab7-f709e5f1174e`. Transport delivery is not a substitute for finding unqueued packets or substantive workflow health review. The canonical OFFICEASSIST health registry currently lists Email Monitor and Doc Scan only; Invoice Entry coverage must be verified locally before declaring those responsibilities migrated. No replacement automation was created.
- Historical app automation id: `invoice-entry-to-projects-backup-heartbeat` (deleted).
- Execution: local `C:\Codex\Wiki Files` project job with no target task or `target_thread_id`; quiet checks do not wake the operational Invoice Entry task.
- Primary trigger: Doc Scan sends a direct follow-up message to the dedicated Invoice Entry chat with the packet path and summary.
- Primary routed-email trigger: Email Monitor creates an authoritative central Project Room message, then sends the dedicated Invoice Entry task a best-effort wake-up message.
- Backup scope: inspect the Invoice Entry project room for new or changed structured invoice/receipt packets and inspect unresolved central Project Room messaging records addressed to Invoice Entry. Deduplicate by message id, dispatch id, and payload hash. The monitor may write `StartAttempt` and send one same-id wake-up after confirming the operational task is idle, but it must not accept or process work on behalf of Invoice Entry. Uncertain notification is `Delivery Ambiguous`; never invent acceptance, replace the record, or change the immutable payload. Do not scan inboxes, inspect raw scan folders, copy files into Teams, approve or pay invoices, contact vendors, redesign workbook templates, or create new chats.
- Execution lifecycle: the scheduler owns cron execution-task completion and visibility. The monitor does not inspect terminal metadata or prior automation tasks and does not archive execution tasks. On 2026-08-22, two stale executions from August 20 and August 21 were stopped and archived after both were found stalled in terminal-inspection calls; the self-inspection, predecessor cleanup, and self-archival prompt logic was removed.
- Live workbook edits remain gated by clear Wes authorization or an approved automation rule for the exact insertion type.

Shared Windows health supervisor:

- Workflow id: `invoice-entry`.
- Windows task: `Codex - Workflow Health Supervisor`, every 10 minutes on `WESSTUDIO`, launched invisibly through the canonical `wscript.exe` wrapper rather than direct recurring PowerShell.
- Substantive Invoice Entry health evaluation: no more than daily unless warning, critical, or active-operation follow-up is required.
- Canonical status source: Teams `Invoice Entry Working Archive/Operational Records/work-status.md`.
- Task-growth thresholds of 150 turns and five context compactions are review triggers only. The supervisor cannot create or archive tasks; controlled rollover requires Wes's separate approval.
- Defined Invoice Entry mode: Task Health performs the measured health/readiness review and, only after Wes approval, verifies one replacement and updates specifically authorized routing references before archiving the predecessor.

Important limitations:

- Does not scan inboxes or copy invoice attachments into Teams folders.
- Does not design or roll out workbook templates; that belongs to Template to Project.
- Does not approve invoices, pay invoices, contact vendors, or make accounting entries.
- Uses Teams/SharePoint as the source of truth for active project-management workbooks.

Current status:

- First supported worksheet group is Vendor Tabs Mode.
- First workbook for proving the workflow is Outrigger after Wes approves the Vendor Tabs Mode design.
- Durable records are authoritative for cross-PR dispatches; direct messages are wake-up signals. The backup automation checks at noon and 4:00 PM Eastern for missed project-room packet handoffs and unresolved Invoice Entry queue records.

## Quickbooks

Type: wiki-managed skill plus project room plus dedicated task with named operating modes.

Status: active and dispatchable on `WES-VIDEOEDITOR`; renamed `Quickbooks` identity registration and linked unattended correction `prmsg-quickbooks-renamed-identity-validation-20260902-correction-001` are complete.

Purpose:

- Run authorized QuickBooks workflows through explicitly named modes.
- In `Invoice` mode, receive validated, authorized, structured vendor-bill handoffs from the registered Invoice Entry task.
- Use the authorized authenticated QuickBooks execution method to create exactly one matching bill.
- Protect against duplicates, read the created record back, log the outcome, and return the verified result to Invoice Entry.

Defined in:

- `C:\Codex\Wiki Files\skills\quickbooks\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Quickbooks\README.md`
- `C:\Codex\Wiki Files\config\pr-messaging-manifests\quickbooks.json`

Dedicated task:

- Task name: `Quickbooks`
- Thread id: `01a05967-9a05-7081-a62e-616b2d8e61fd`
- Execution machine: `WES-VIDEOEDITOR`

Readiness and operating gates:

- Wes authorized authenticated Chrome browser control as the interim execution method; the earlier Zapier MCP setup path is superseded while that authorization remains active.
- No-production-impact authenticated company-chooser validation passed on `WES-VIDEOEDITOR`; no company was selected and no QuickBooks data changed.
- Every invoice still requires a validated Invoice Entry handoff, visible exact-company confirmation, action-log and QuickBooks duplicate search, one save, complete read-back, and reconciliation before any retry after an ambiguous browser result.
- Exact task registration, host access, one-notification linked correction lifecycle, and no-production-impact authenticated company-chooser validation passed on `WES-VIDEOEDITOR`. The correction completed at `2026-09-02T09:40:19.2516703Z` with `manual_intervention: false` and no business action.

Important limitations:

- Do not send invoices to customers, apply or receive payments, mark invoices paid, void/delete records, perform unrelated bookkeeping, contact external parties, create/change QuickBooks entities or settings, or use Chrome outside the exact authorized workflow.
- Invoice Entry retains intake, source validation, mappings, approval gates, and structured handoff preparation.

## Investigate Computer

Type: wiki-managed skill plus project room plus heartbeat automation.

Status: active.

Purpose:

- Run repeatable Windows compromise diagnostics for Wes's computer.
- Check for ScreenConnect/RMM services, processes, known folders, uninstall entries, startup entries, scheduled tasks, known suspicious remote connections, and known RMM download indicators.
- Preserve and document incident evidence before cleanup.
- Support post-reboot verification and OfficeAssist email reporting.

Defined in:

- `C:\Codex\Wiki Files\skills\investigate-computer\SKILL.md`
- `C:\Codex\Wiki Files\Project Rooms\Investigate Computer\README.md`

Current schedule:

- On demand.
- Daily heartbeat at 6:00 AM Eastern.
- Automation id: `investigate-computer-daily-check`.
- Clean runs should stay quiet with `DONT_NOTIFY`.
- If any issue is detected, send Wes an OfficeAssist email from `OfficeAssist@BuyYourHomeLLC.com` to `WesWill@BuyYourHomeLLC.com`, attach the diagnostic report when practical, and verify the sent copy in OfficeAssist Sent Items.

Important rules:

- Do not delete evidence unless Wes explicitly asks.
- If active remote access is found, tell Wes plainly and recommend disconnecting the computer from the internet.
- Use `email-delivery` for OfficeAssist email reports and verify sent copies in OfficeAssist Sent Items.

## Jenny Email Summary

Type: behavior inside the Email Monitor heartbeat.

Status: active as of 2026-06-29.

Purpose:

- Produce a daily summary of Jenny's new email at the same first eligible Email Monitor heartbeat run used for Wes's morning summary.
- Email Jenny's summary to `Jenny@BuyYourHomeLLC.com` from `OfficeAssist@BuyYourHomeLLC.com` unless Wes explicitly changes the routing.

Activation note:

- Wes explicitly asked to resume Jenny's daily email summary on 2026-06-29.
- The Outlook Email connector can read `Jenny@BuyYourHomeLLC.com` folders, including Inbox and rule-routed subfolders.
- Initial cutoff for new Jenny mail is the 2026-06-29 resume timestamp unless a prior Jenny summary record is later found. Older unread items may still be included when they are clearly priority business items.

Defined in:

- `C:\Users\OfficeAssistLogin\.codex\automations\officeassist-morning-email-summary-and-instruction-monitor\automation.toml` after OFFICEASSIST activation
- `C:\Codex\Wiki Files\skills\email-monitor\SKILL.md`

Operating rule:

- Run once per calendar day at the first eligible Email Monitor heartbeat at or after 8:00 AM Eastern if Jenny's daily summary has not already been sent and verified.
- Email Jenny's summary to Jenny under the current global profile, verify the OfficeAssist Sent Items copy, and report any send or verification failure in the Email Monitor thread.

## How To Inspect Actual Automations

Local automation definitions live under:

```text
C:\Users\wesbr\.codex\automations\
```

Current automation folders:

```text
doc-scan\
gracious-millionaire-project-room-heartbeat\
investigate-computer-daily-check\
marketplace-seller-response-monitor\
morning-weswill-email-summary\
officeassist-morning-email-summary-and-instruction-monitor\
```

Each active automation folder contains an `automation.toml` file with the real schedule, prompt, status, and execution settings. Use `officeassist-morning-email-summary-and-instruction-monitor\` for the active OfficeAssist heartbeat and its `memory.md` instruction-email monitor state.

## Related Connector Rules

Use `Connector and Plugin Usage Rules.md` to see which installed plugins/connectors should be preferred for GitHub, spreadsheet, browser, and Outlook/email work.

## House Render

- Type: Project Room with matching skill and dedicated chat.
- Status: package and verified render archive created; Pending messaging registration - not dispatchable. One historical render remains missing.
- Execution machine: WESSTUDIO. Task id: `01a178f1-8292-7aa3-863d-f6de8a3c44f7`; exact local registration and host access verified 2026-10-26.
- Trigger: on-demand authorized house rendering and asset intake; no automation.
- Primary definitions: `Project Rooms\House Render\README.md`, `skills\house-render\SKILL.md`, and `config\pr-messaging-manifests\house-render.json`. Guarded worker enrollment currently rejects this endpoint; no synthetic delivery attempted.
- Scope: house visual concepts, provenance and external asset archive, initially 908 Pond Street. Smart House retains website/publication; LED lighting retains technical lighting design.

## Medicare

- Type: Project Room with matching skill and required dedicated chat.
- Status: package prepared; Pending messaging registration - not dispatchable. Prescription source and coverage year not yet confirmed.
- Execution machine: WESSTUDIO. Task id: `01a198bd-6bd0-7013-bd02-2b26a715e552`; exact local registration and host access verified 2026-11-01. Installer 0.4.10 does not admit Medicare; worker-owner support and unattended validation remain pending.
- Trigger: on-demand Medicare plan comparison and verified authorized intake; no automation or mailbox polling added.
- Primary definitions: `Project Rooms\Medicare\README.md`, `skills\medicare\SKILL.md`, and `config\pr-messaging-manifests\medicare.json`.
- Scope: Jenny's prescription-based plan comparison with current official evidence; no enrollment, insurance changes, treatment advice or health data in Git. Outlook intake and official Medicare/insurer sources are dependencies.

## General Contractor

- On-demand NC general-contractor licensing and exam study. No automation, purchases, registration or application filing.
- WESSTUDIO task ID: `01a1c741-3a28-7850-9554-10df08cedf4b`. Pending messaging registration - not dispatchable. Exact local registration verified; guarded enrollment and unattended validation pending.
- Definitions: `Project Rooms/General Contractor/README.md` and `skills/general-contractor/SKILL.md`. Binary study sources belong outside Git.

## House Render - Haig Point

- Type: separate Project Room with matching skill and required dedicated chat.
- Status: clean local package and dedicated chat created; Pending messaging registration - not dispatchable.
- Execution machine: WESSTUDIO. Task id: `01a2478e-38b3-7c70-8c12-b6c0966b3c80`, verified in the canonical local Wiki Files project.
- Trigger: on-demand authorized Haig Point rendering and source intake; no automation.
- Definitions: `Project Rooms/House Render - Haig Point/README.md`, `skills/house-render-haig-point/SKILL.md`, and exact-task manifest `config/pr-messaging-manifests/house-render-haig-point.json` with dispatchable=false. Routing/client registration and unattended validation remain pending under the no-dispatcher-change restriction.
- Scope: Haig Point visual concepts, comparisons, provenance and external deliverable references. Image-generation capability required for future authorized renders. Address, inputs and external storage are not yet provided. Original House Render/Pond Street records remain separate and untouched.
- Setup restrictions: no renders, Teams copies, dispatcher changes or push; automatic messaging remains pending.

## Diet

- Type: Project Room, matching skill and dedicated chat. On demand; no automation.
- Status: dedicated chat available for direct use. Pending messaging registration - not dispatchable.
- Execution machine: WESSTUDIO. Task id: `01a27501-bb24-7ae0-b122-466f9c7a9355`.
- Manifest: `C:\Codex\Wiki Files\config\pr-messaging-manifests\diet.json`. Automatic messaging deferred pending dispatcher update and unattended validation.
- Definitions: `Project Rooms/Diet/README.md` and `skills/diet/SKILL.md`.
- Scope: diet questions, meal ideas and planning. No personal records in Git or dispatch messages.

## Maintenance Rule

When creating, renaming, pausing, deleting, or materially changing an agent-like function, update this registry in the same change.
