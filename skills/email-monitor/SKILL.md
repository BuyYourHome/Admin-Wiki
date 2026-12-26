---
name: email-monitor
description: Create Wes's, Jenny's, and Josh's daily OfficeAssist mailbox summaries, run Email Routing and Wes mailbox organization, execute authorized Email Delivery handoffs, and maintain the Email Monitor Health Check watchdog pattern. Use for mailbox summaries, routed-email intake, direct delivery requests, Jean Wright folder organization, health-state diagnostics, or workflow-specific watchdog configuration.
---

# Email Monitor

## Overview

Create daily summaries for Boss at `WesWill@BuyYourHomeLLC.com`, Jenny at `Jenny@BuyYourHomeLLC.com`, and Josh at `IRAManager@SellYourHomeRaleigh.com`, then hand off delivery to the shared `email-delivery` skill. Josh's summary also includes the current Manager Task mode list. Email Monitor also receives complete, authorized outbound-email delivery packages directly from other Project Rooms, executes them immediately through Email Delivery, and organizes Jean's messages in Wes's mailbox after verified deliveries to Wes.

For summaries and routing, this skill owns mailbox scanning, cutoff selection, message prioritization, summary drafting, Wes's usage-summary inclusion, and summary-run state updates. For direct delivery handoffs, the requesting Project Room owns the message purpose, authorization, recipients, subject, body, attachments, and workflow-specific restrictions. Email Monitor owns package validation, duplicate prevention, delivery coordination through `email-delivery`, durable delivery-request state, callback reporting, and escalation. The shared `email-delivery` skill owns sender safety, connector handling, Sent Items verification, and delivery failure mechanics.

Development notes, source inventory, and open questions for this workflow live in `C:\Codex\Wiki Files\Project Rooms\Email Monitor\`.

## OFFICEASSIST intake from Invoice Entry

After the two-room rollout is verified on OFFICEASSIST, use `C:\Codex\Wiki Files\tools\pr-messaging\release\recipient-operations.md` in the existing Email Monitor chat `01a03956-fe55-7f62-9c0a-17c18f763320`. During each authorized operational turn, including the normal heartbeat, review one eligible Invoice Entry request, decision or result at startup, after each completion or deferral, and before going idle. Preserve summary deadlines, mailbox checks and Wes's direct priorities. Respect pauses and read-only limits. Do not start another monitor.

Use the canonical manager's `ReviewPickup`, exact `Get` and guarded `AcceptPickup`. Check the authority, actual Teams package, delivery record, prior effects and any Sent Items evidence before taking action. Verify the receipt before `StartProcessing`. Return the recorded status for duplicate notifications. Set aside a blocked item with its source, owner and next step and continue unrelated work. Never accept for Invoice Entry or use ordinary `Accept` as a fallback.

During this rollout the dispatcher is disabled. Preserve active holds and previous retirements. For this pair the durable request is the handoff. Do not invoke the embedded dispatcher, open a room, make a task-message call, start an attempt or retry a handoff. This takes precedence over direct notification instructions elsewhere in this skill. Quiet periods outside the old dispatcher window do not prevent an active owner from reading its own inbox.

### OFFICEASSIST combined scans

Only after the separately approved three-room rollout is verified, follow `tools\pr-messaging\release\doc-scan-pickup.md` for new combined scans under the Legacy Teams Source Recovery Rule. Use the required Email Monitor sender with `-ValidateOnly` first. Send one `SplitCombinedScan` request to Doc Scan with the original email and authority references, a SharePoint `scan_reference` with SHA-256, distinct message and dispatch IDs and one `pr-workflow-v1` reference. If Email Monitor must resume, choose `route-and-monitor`, require a result and record the expected return and next action. Preserve the original in place.

At the same safe boundaries as Invoice Entry pickup, review one `ScanResult` separately via `ReviewPickup -DocScanPickup` with fresh `-PriorEffects` from operational history. Use `-Received` for existing receipts. Verify the exact terminal split, source, authority and evidence. For new intake use guarded `AcceptPickup -DocScanPickup` with the exact bindings and `-ExpectedScanReview` token. Verify the saved receipt, start processing and reconcile the result once. Preserve individual blockers and continue unrelated work. A result grants no authority to send email or repeat work. No ordinary `Accept` fallback, direct notification, wake-up, polling, replay or schedule change.

### One timecard through final delivery

After coordinated installation of this revision in both OFFICEASSIST rooms, use `tools\pr-messaging\release\workflow-tracking.md` for new timecard invoices. Import `tools\pr-messaging\ProjectRoomWorkflow.psm1`. Preserve untracked history. Never recreate a handoff to add tracking.

1. For one verified worker, period and invoice, reconcile the original source and prior handoffs first. For a new intake append `New-PrWorkflowReference -MessageId $id -DispatchId $dispatch -RootCompletionOwner Destination` to the evidence references before serialization. Keep ownership until Invoice Entry accepts the exact intake. Retain the root, Workflow ID and Outlook source locator in existing operational records. Ask IE to verify any additional source belongs to the same invoice before linking it. Never group by sender, subject or dates alone.
2. Each new handoff gets distinct message and dispatch IDs. Keep the same `workflow_id` in one `pr-workflow-v1` reference. Keep `transaction_id` specific to its original duplicate check. Use the required Email Monitor sender with `-ValidateOnly` first, then the normal creation and readback procedure. Preserve authorization and actual source references separately. Keep all internal tracking out of outgoing email.
3. For each tracked draft or final delivery, preserve the existing email, approval and Sent Items checks. Record the delivery outcome before returning its seven-field `result`. Append `New-PrWorkflowReference` using the fresh delivery record as `-ParentRecord` and its Workflow ID. Set `ParentMessageId` to that request and retain the separate reference containing its `message_id` and `payload_hash`. Preserve `delivery_request_id`. An uncertain send stays protected.
4. For Wes's actual reply, independently verify the sender, the reply's link to the exact Sent Items copy, the worker, period, current draft version and attachment hashes against the IE packet. Use `New-PrTimecardDecisionReference` as documented in the tracking guide with the current authoritative records. Parent the new `decision` to the draft delivery request. Include the reply's own source and exact scope. Preserve a correction or refusal as such. The link grants no approval.
5. When the draft, reply, authority or dependency cannot be verified, retain that exception for owner review with the originating email context and continue unrelated work. Never infer consent from a callback, silence or an accuracy check. No extra polling, wake-up, resend or schedule.

## Inputs

Before using this skill, have:

- the global profile at `C:\Codex\Wiki Files\Office Assistant Profile.md`,
- the admin rules in `C:\Codex\Wiki Files\AGENTS.md`,
- the automation memory file for this workflow at `C:\Users\OfficeAssistLogin\.codex\automations\officeassist-morning-email-summary-and-instruction-monitor\memory.md`,
- the compact-state specification at `C:\Codex\Wiki Files\Project Rooms\Email Monitor\working\memory-state-spec.md`,
- the seven-day rolling-log config at `C:\Codex\Wiki Files\Project Rooms\Email Monitor\config\email-monitor-log.json`,
- access to `WesWill@BuyYourHomeLLC.com` mailbox contents,
- access to `Jenny@BuyYourHomeLLC.com` mailbox contents when running Jenny's summary,
- access to `IRAManager@SellYourHomeRaleigh.com` mailbox contents when running Josh's summary,
- direct task messaging access to Manager task `019f8274-5b7e-7170-a051-f7944954de82`,
- the historical routing action log at `C:\Codex\Wiki Files\Project Rooms\Email Monitor\working\routing-action-log.md` only when reviewing pre-migration evidence; do not append routine operations,
- access to `C:\Codex\Wiki Files\tools\get-codex-token-summary.ps1` when Wes's usage totals are needed.

The automation path above is the only Email Monitor runtime memory file. Do not create or update `Project Rooms\Email Monitor\working\memory.md`.

## Workflow

1. Read `C:\Users\OfficeAssistLogin\.codex\automations\officeassist-morning-email-summary-and-instruction-monitor\memory.md` and find the last verified Boss, Jenny, and Josh summary send times.
2. Use that verified send time as the cutoff unless a newer verified Boss summary is already present in `OfficeAssist@BuyYourHomeLLC.com` Sent Items for the same day.
3. Use the last verified Jenny summary send time as Jenny's cutoff unless a newer Jenny summary is already recorded in the memory file for the same day. If there is no prior Jenny summary record, use the 2026-06-29 resume timestamp as the initial new-mail cutoff.
4. Use the last verified Josh summary send time as Josh's cutoff. The verified manual Josh summary sent at `2026-07-21T12:24:17Z` is the initial cutoff.
5. Scan only the intended mailbox for the current summary: `WesWill@BuyYourHomeLLC.com` for Boss, `Jenny@BuyYourHomeLLC.com` for Jenny, or `IRAManager@SellYourHomeRaleigh.com` for Josh.
6. Review only messages directly in the mailbox's top-level Inbox. Do not scan Inbox subfolders or any other mailbox folder for Email Summary.
7. Focus on:
   - unread messages, and
   - newly received messages after the cutoff.
8. Keep only messages that are financial, legal, property-related, vendor/admin-related, time-sensitive, or action-oriented.
9. Exclude routine promotional, automated, and newsletter traffic unless it is time-sensitive, financial, legal, property-related, or requires action.
10. Keep older unread items in scope when they are still priority business items. Do not treat a historic unread backlog as new.
11. For Josh, request the current formatted `Manager Tasks` section from the Manager task and use its response without reading or changing the Manager register from Email Monitor.

## Modes

Formal modes are `Email Summary`, `Health Check`, `Task Health`, `Email Routing`, `Route Vendor Invoice`, `Organize`, and `Email Delivery`. Email Routing may invoke a specialized routing mode, but the invoked mode keeps its own acceptance, state, retry, and escalation rules.

### Project Room Handoff Construction

For every future Email Monitor handoff that creates a central Project Room record, use `C:\Codex\Wiki Files\Project Rooms\Email Monitor\tools\Send-EmailMonitorProjectRoomHandoff.ps1`. Do not bypass it with a direct shared-manager `Send` call. Before creation, the builder must validate the canonical message type, exact manifest-resolved destination, nonempty payload, immutable source evidence, and the complete authorization fields: actual `authorized_by`, exact authorized `instruction`, explicit `scope`, matching `evidence_reference`, and Boolean `business_action_authorized`.

The authority evidence must name the same actual authorizer. An authorizing email reference preserves a stable reference id, Outlook message id or link, exact sender, received time, and subject. A direct task authorization preserves the task/thread and turn reference and exact authorizer. Keep a routed source as separate evidence when its sender is not the authorizer. Never infer Wes's approval from another sender, the forwarding sender, the dispatcher, or the wake-up task, and never add or broaden authorization merely to satisfy validation. An incomplete or mismatched package stops before central creation and notification.

### Email Summary

Use Email Summary for the once-daily Boss, Jenny, and Josh Outlook mailbox summaries.

This mode owns mailbox scanning, cutoff selection, priority selection, summary drafting, Wes's usage-summary inclusion, attachment decision, and summary-run state updates for:

- Boss summary mailbox: `WesWill@BuyYourHomeLLC.com`;
- Boss summary recipient: `WesWill@BuyYourHomeLLC.com`;
- Jenny summary mailbox: `Jenny@BuyYourHomeLLC.com`;
- Jenny summary recipient: `Jenny@BuyYourHomeLLC.com`;
- Josh summary mailbox: `IRAManager@SellYourHomeRaleigh.com`;
- Josh summary recipient: `IRAManager@SellYourHomeRaleigh.com`;
- Manager task source for Josh: direct request to Manager task `019f8274-5b7e-7170-a051-f7944954de82`;
- sender for all summaries: `OfficeAssist@BuyYourHomeLLC.com`.

Activation:

- run once per calendar day at the 8:00 AM Eastern heartbeat run, or the first run after 8:00 AM Eastern if the 8:00 AM run was missed;
- skip a same-day summary when that recipient's summary has already been sent and verified for the calendar day;
- later same-day heartbeat runs continue Email Routing and the owner's Invoice Entry intake check. Revisit a summary only for a send or verification failure.

Cutoff and mailbox scan:

- read `C:\Users\OfficeAssistLogin\.codex\automations\officeassist-morning-email-summary-and-instruction-monitor\memory.md`;
- use the last verified Boss summary send time as the Boss cutoff unless a newer verified Boss summary is already present in `OfficeAssist@BuyYourHomeLLC.com` Sent Items for the same day;
- use the last verified Jenny summary send time as Jenny's cutoff unless a newer Jenny summary is already recorded in memory for the same day;
- if no prior Jenny summary record exists, use the 2026-06-29 resume timestamp as Jenny's initial new-mail cutoff;
- use the last verified Josh summary send time as Josh's cutoff, with `2026-07-21T12:24:17Z` as the initial verified cutoff;
- scan only the intended mailbox for the current summary;
- review only the mailbox's top-level Inbox and do not scan Inbox subfolders or any other mailbox folder for Email Summary;
- focus on unread messages and newly received messages after the cutoff;
- include older unread messages only when they are still priority business items, and do not treat Jenny's historic unread backlog as new.

Priority selection:

- keep financial, legal, property-related, vendor/admin-related, time-sensitive, or action-oriented messages;
- prefer same-day deadlines, fraud or banking actions, invoices, insurance issues, title or closing items, property operations, direct human follow-ups, and vendor/admin items with due dates, money movement, or approvals needed;
- exclude routine promotional, automated, and newsletter traffic unless it is time-sensitive, financial, legal, property-related, or requires action.

Summary body:

- identify the top-level Inbox scanned, cutoff used, priority items, low-priority exclusions when applicable, and a clear note if no priority messages were found;
- include the Codex usage section only in Wes's summary, using `C:\Codex\Wiki Files\tools\get-codex-token-summary.ps1` when reliable totals are available;
- do not include Codex usage or token information in Jenny's or Josh's summary;
- for Josh, send Manager task `019f8274-5b7e-7170-a051-f7944954de82` a direct request for the current formatted `Manager Tasks` section, then wait for and use Manager's response;
- ask Manager to group tasks as `New`, `Delivered`, `Acknowledged`, `In Progress`, `Waiting`, `Completed`, and `Cancelled`, ordering each group `Critical`, `High`, `Normal`, then `Low`, and showing task id, priority, task, and due date when present;
- state when Manager reports no tasks; if Manager cannot respond, state that the section is unavailable, report the blocker to Wes, and do not read the register as a fallback;
- keep mailbox-derived action items in the mailbox-summary section unless they already correspond to a registered Manager task;
- use Manager's returned task labels exactly and do not infer a status change, create a task, or edit or read the Manager task register from Email Monitor;
- sign as `Jean Wright` / `Office Assistant`;
- do not say the email is on Wes's behalf unless the actual sending identity requires that wording.

Subject stability:

- treat each Monday-through-Sunday period in Eastern Time as one summary week;
- calculate the `Week of` date as the Monday that begins the current Eastern Time summary week;
- use these exact subject formats, substituting that Monday in `MM-DD-YY` format:
  - `Wes Email Summary Week of MM-DD-YY`;
  - `Jenny Email Summary Week of MM-DD-YY`;
  - `Josh Email Summary Week of MM-DD-YY`;
- use the resulting subject for every summary and retry to that recipient during the same week;
- do not change the subject midweek because of the summary date, mailbox contents, priority items, Manager tasks, missed runs, or a send retry;
- record each recipient's calculated weekly subject and Monday week-start date in monitor memory before delivery.

Delivery handoff:

- hand the send step to `C:\Codex\Wiki Files\skills\email-delivery\SKILL.md`;
- pass sender, recipient, subject, plain-text body, attachment paths if any, and the rule that send or verification failure must be reported in the OfficeAssist thread;
- let `email-delivery` handle Outlook connector preference, sender safety, attachment input format, Sent Items verification, local Outlook fallback, and failure reporting;
- if the summary cannot be sent or verified, notify Wes immediately in the OfficeAssist thread and use the available text/SMS fallback when one is available.

State update:

- after a successful verified send, rewrite compact automation memory with the summary date, weekly subject and Monday-through-Sunday week identifier, cutoff used, verified send timestamp, and any unresolved blocker;
- if mailbox access, Wes token-summary generation, Manager response, send, or verification fails, keep only the current unresolved blocker in compact memory;
- record meaningful delivery, failure, or recovery history through `Update-EmailMonitorRollingLog.ps1` rather than appending a heartbeat narrative to memory;
- do not treat a failed summary run as quiet.

### Health Check

Use Health Check to maintain the shared independent Windows workflow-health supervisor. Follow `C:\Codex\Wiki Files\Project Rooms\Email Monitor\working\health-check-spec.md`, the registry at `config\workflow-health-registry.json`, and the workflow-specific JSON configurations.

At Email Monitor heartbeat start, call the health updater with `Started` and the intended mode. Before returning, call it with `Completed`; on failure call it with `Failed`, a stage, and a concise message. Preserve the existing Email Monitor health file and its 7:45 AM through 11:00 PM active window, 35-minute warning, and 60-minute critical threshold.

The scheduled supervisor runs every 10 minutes independently on each assigned machine through `Invoke-CodexWorkflowHealthSupervisorHidden.vbs` using `wscript.exe`. Direct recurring `powershell.exe` execution is prohibited because it can display a console and interrupt the interactive user. `workflow-health-registry.json` keeps Invoice Entry enabled and Email Monitor disabled on `WESSTUDIO`. During migration, `officeassist-workflow-health-registry.json` keeps Email Monitor disabled until its correct-login task, restored runtime, connector access, and heartbeat are verified on `OFFICEASSIST`; its Doc Scan entry remains unchanged. Each supervisor evaluates only its machine's enabled entries, uses a machine-specific mutex, isolates malformed configurations, refuses the wrong machine, and does not depend on Outlook or another connector it supervises.

The separate Invoice Entry packet-backup automation remains a detached cron job, so each scheduled run receives its own execution task. A clean completed run must obtain its actual current execution task id from runtime metadata, suppress routine inbox and final output, and archive only that execution task with `set_thread_archived({ threadId: currentExecutionThreadId, archived: true })`. The id is required: never omit it, guess it from a title or timestamp, or substitute the active Invoice Entry operational task id. If the runtime does not expose an unambiguous current execution id, leave the execution visible and report the archival limitation.

After an otherwise clean packet scan, the backup cron may reconcile no more than the five most recent unarchived predecessor executions from the prior 14 days. A predecessor qualifies only when its task history explicitly records the exact automation id `invoice-entry-to-projects-backup-heartbeat`; a matching title or timestamp is insufficient. Exclude the current execution and active Invoice Entry operational task. Archive only a verified completed clean run, or an interrupted clean run conclusively superseded by a later successful run with no unique packet, unresolved blocker, decision, meaningful failure, or uncertain side effect. Leave every uncertain or attention-bearing task visible. Record reviewed ids, classifications, and outcomes compactly in automation memory. If authoritative task-history or archive tools are unavailable, do not guess; record and report the limitation on its first occurrence or material change and suppress repeated visible reports for the same unchanged limitation.

Alerts are transition-based and deduplicated: one warning when entering warning, one critical alert when entering critical, and one recovery after returning healthy. Unchanged warning or critical states and routine healthy checks write diagnostics but do not create visible notifications or operational-task messages.

Keep detailed processing history in durable Project Room files or approved Teams logs. Use concise reference-based handoffs. Keep each enrolled PR's `working\work-status.md` current after meaningful changes. Task growth beyond 150 observable turns or five observable compactions triggers review only. The supervisor may recommend rollover only when multiple measured signals support it; it must never create or archive a task. Wes must separately approve a controlled rollover, which keeps one active operational task and verifies the replacement before archiving the predecessor.

Keep the existing Email Monitor task. Routine checks remain silent. Create a visible task update only for initial failure, critical escalation, recovery, significant routing action, verified delivery, unresolved delivery, or a decision needed from Wes. Write those same meaningful events to the single seven-day Teams rolling log. Do not log routine no-activity checks.

When Wes addresses Health Check in plain language, use `C:\Codex\Wiki Files\Project Rooms\Email Monitor\tools\Manage-CodexWorkflowHealth.ps1` as the control surface. Map the request to exactly one of `Options`, `Status`, `Enable`, `Disable`, `Configure`, `Test`, or `TestAlert`, execute it, and report the resulting effective settings. When Wes asks what the mode can do, asks for available commands, or says “Health Check, what are my options?”, run `Options`; do not rely on memory to enumerate the choices.

For `Configure`, pass only values Wes requested. Ask a clarifying question when “interval” or “run every” could mean either the Email Monitor heartbeat schedule or the watchdog polling interval. Configuration changes require healthy state by default. Use `AllowUnhealthy` only when Wes explicitly authorizes changing Health Check while unhealthy. Disabling the watchdog stops independent alerts but does not stop heartbeat health-state writes. Treat machine reassignment as a guided migration: verify the destination machine and its scheduled task before disabling the current machine or changing the canonical assignment.

`Status` and `Test` may target one workflow or all workflows. `Configure` must target one workflow and distinguish heartbeat interval, supervisor polling, and substantive evaluation interval. Disabling one workflow leaves the shared supervisor active for other enabled workflows. Machine reassignment remains guided and requires destination verification before the current supervisor is disabled.

### Task Health

Use Task Health for Email Monitor task-context review and Wes-approved controlled rollover. This is distinct from Health Check: Health Check evaluates workflow and heartbeat liveness; Task Health evaluates the size, durability, and reliability of the operational Codex task. A Windows alert file alone does not invoke Codex. Activate this mode only from a Wes request, an authorized context-health alert handoff, or observable performance degradation.

#### Health Review Stage

- Read `C:\Codex\Wiki Files\Project Rooms\Email Monitor\working\work-status.md`, current delivery state, unresolved delivery requests, routing records, heartbeat state, and Git status.
- Inspect task turns, context compactions, stalled responses, timeouts, and duplicate external-action attempts when those metrics are observable. Record unavailable metrics as unavailable and never invent them.
- Confirm whether an operation or delivery is in flight, current work is durable, delivery evidence is recorded, open routing/delivery blockers are current, and Git/working files are classified.
- Keep detailed history in durable files or the approved rolling Teams log. Do not reproduce full email bodies, delivery packages, standing rules, or task history in the operational task.
- Present the measured signals, readiness findings, and recommendation to Wes. Do not create or archive a task during review.

#### Approved Rollover Stage

- Proceed only after Wes explicitly approves Email Monitor rollover and the exact dependency changes required.
- Preserve the same Project Room and skill and maintain exactly one active Email Monitor operational task.
- Create one replacement from a concise durable handoff and verify that it can read the skill, Project Room state, unresolved delivery requests, duplicate-prevention records, heartbeat contract, and authorization boundaries.
- Inventory every Email Monitor task-ID reference, direct-delivery destination, callback dependency, registry entry, and heartbeat target. Update the existing heartbeat target and specifically authorized routing references; do not create duplicate automations or delivery endpoints.
- Do not archive the predecessor while any send or delivery verification is ambiguous or in flight. Archive only after replacement verification, dependency retargeting, and durable recording of predecessor/replacement task IDs.
- Reset task-health review counters for the replacement. Do not create another Project Room, skill, or Git branch.

### Email Routing

Use Email Routing as the OfficeAssist mailbox intake funnel during the configured active window. Treat incoming instruction emails from authorized OfficeAssist senders as workflow priority even when another Email Monitor mode is still active or no longer in its preferred branch. New instruction intent must not be skipped because the current task context feels unrelated.

When the OfficeAssist Email Monitor supplies the machine-local PR Messaging Dispatcher stage, run that dispatcher stage only Monday through Friday from 7:30 AM through 7:00 PM Eastern. Outside that window, continue any separately scheduled Email Monitor work but do not poll or claim Project Room messages. Those records remain in the authoritative queue for the next dispatcher operating window. Closed-window inactivity is expected and must not be reported as stale dispatcher health.

For each new message:

- check `OfficeAssist@BuyYourHomeLLC.com` Inbox, Task Instructions, and Accts Payable;
- use monitor memory so the same Outlook message id is not processed repeatedly;
- recognize instructions from Wes at `WesWill@BuyYourHomeLLC.com` or `Wes@myBrowning.net`, Jenny at `Jenny@BuyYourHomeLLC.com`, and Josh Kennedy at `IRAManager@SellYourHomeRaleigh.com`;
- treat both Wes addresses as the same authorized instruction identity, subject to the same workflow-specific safety gates; when a reply is required, address it to the Wes address that originated the instruction and copy `WesWill@BuyYourHomeLLC.com` unless Wes directs otherwise;
- when a message clearly contains an instruction intent (for example, requests for approval, review, correction, or action), escalate it immediately through the applicable routing branch even if this run also includes non-instruction tasks;
- perform a safe, in-scope admin action or start the applicable workflow when current Admin wiki rules authorize it;
- hold and report a decision needed when authorization, routing, or high-impact action authority is incomplete;
- apply the specialized routing branch when the message matches Lowes Order, Gracious Millionaire, Web Site, Brynda Suit, Manager Routing, or Route Vendor Invoice rules;
- return quietly when no new actionable or routable message is found.

Email Routing is not the trigger for the scheduled Email Summary mode or a direct Project Room Email Delivery handoff.

#### Routed Source Retention

Do not routinely save routed email bodies, attachments, or outcome rows into Git-tracked Project Room folders. Treat the Outlook message as the authoritative source and preserve the Outlook message id or web link in compact monitor memory, the Teams rolling log when operational history is needed, and the authoritative messaging record for a cross-PR handoff.

If a routed email or attachment must be materialized as a file, save it outside the Admin wiki Git repo in the owning Project Room's Teams source/reference, working, or archive location according to that room's current rules. Preserve the path, message id, short summary, and outcome in compact state, the Teams rolling log, and the central message record as applicable. If the owning Project Room has no external retention rule yet, ask or hand off the decision to that Project Room instead of creating a new Git `sources\email` folder.

Every PDF or other attachment created, downloaded, or materialized for work that is still incomplete, pending, held, blocked, awaiting review, or awaiting final routing must have a verified durable copy in the owning workflow's approved Teams/SharePoint working or archive location. This includes PDFs created or obtained by OfficeAssist or a Project Room on any workstation: OfficeAssist and another authorized executing computer must be able to retrieve the Teams/SharePoint copy before the file is treated as available for further processing, email delivery, or routing. A copy on the executing computer's local `C:` drive may be used as disposable processing scratch, but it must never be the only retained copy or the only path supplied in a cross-machine handoff. Record the Teams/SharePoint path or link in the handoff and keep that durable copy until the owning workflow verifies the file reached its proper final destination. If the Teams copy cannot be created or verified, keep the item unresolved, preserve the source Outlook reference, and report the cross-machine attachment-access blocker; do not claim that the file is available or fully routed.

#### Legacy Teams Source Recovery Rule

For older documents processed before the current source-retention and handoff rules were established:

1. Do not assume a source document is unavailable merely because it is absent from the current computer, local scan folder, Project Room, or Invoice Entry working folder.
2. Check the original Teams/SharePoint location first, followed by its `Archived`, `Processed`, and comparable historical subfolders.
3. Search using the original filename, document date, vendor, property, statement period, amount, and any preserved Teams/SharePoint URL.
4. Treat the Teams/SharePoint copy as the authoritative source when the document was originally placed there.
5. Retrieve the source from Teams/SharePoint for processing; do not require it to remain on the computer where it was first scanned or handled.
6. Preserve the original document in Teams/SharePoint. Do not move, rename, overwrite, or delete it merely to process the older item.
7. If one legacy scan contains multiple documents or statements, route it to Doc Scan. Doc Scan must retrieve the original file, split the documents, and manage each one separately under the rules applicable to its document type. Email Monitor must not split or process the combined scan itself.
8. Preserve the relationship between every split document and the original combined scan, including the original filename, Teams/SharePoint path or URL, page range, and resulting document identity.
9. Apply all current workflow rules to the recovered document from the point of recovery forward, including duplicate checks, project identification, approval requirements, filing, and processing logs.
10. If the Teams/SharePoint source cannot be found or accessed, record the exact expected location, searches performed, and access or retrieval blocker. Do not reconstruct, replace, or declare the document missing without completing this legacy-source check.
11. Do not create a duplicate payable record, invoice, statement entry, approval, or spreadsheet entry solely because an older source has been recovered. Reconcile it against prior processing evidence first.

#### General Instruction Handling

Use General Instruction Handling for an authorized Wes, Jenny, or Josh instruction that does not match a specialized routing branch. This is a priority branch for every run when an instruction intent is present.

Determine the applicable Admin wiki rule or workflow, complete safe authorized work, or route it to the owning workflow. Josh's authorization permits safe instruction intake and workflow routing; it does not authorize purchases, payments, approvals, legal or financial changes, or another high-impact action that remains reserved to Wes or separately gated by the owning workflow. Do not invent authority or bypass a specialized Project Room's ownership boundary.

#### Lowes Order Email Routing

Use Lowes Order Email Routing when an authorized instruction email clearly requests Lowe's product research, cart preparation, cart changes, or order review.

Activation:

- the subject contains `Lowes Order`, `Lowe's Order`, or a normal reply or forward of that subject; or
- the subject or body otherwise clearly requests adding Lowe's item numbers or products to a Lowe's cart.

For each routed email:

- preserve the Outlook message id or web link, sender, recipients, sent time when available, received time, subject, body summary, item numbers, quantities when stated, project/property clues, pickup or delivery instructions, and attachment metadata in the handoff and monitor memory;
- record missing quantities, project/property context, pickup or delivery method, timing, budget, or product ambiguity in the handoff without guessing;
- record the routed Outlook message id in monitor memory so the message is not routed repeatedly;
- send a direct follow-up message to the existing Lowes Order task with the Outlook reference, sender, extracted order details, missing details, and the instruction to process the request under Lowes Order Cart Fill Workflow;
- mark the source email read only after the durable handoff is accepted.

Current Lowes Order task id: `019f5845-fb96-7370-baf2-b8f00fddffae`.

The Lowes Order task owns Lowe's website work and the required follow-up emails. When the cart is filled to the extent safely supported by the source, it sends the sender a confirmation and sends Wes a separate approval notification. If uncertainties prevent or limit cart preparation, it sends the questions to both the sender and Wes. These messages must use an `[Lowes Order]` subject prefix and state that future source emails should identify `Lowes Order` mode in the subject. Email Monitor does not check out, place the order, spend money, choose paid services, or approve substitutions.

#### Gracious Millionaire Email Routing

Use Gracious Millionaire Email Routing when Email Routing sees an email that belongs to Gracious Millionaire.

This mode owns source routing and direct project-room handoff only. It does not own Gracious Millionaire manuscript processing, book-response drafting, external email sending, or mailbox monitoring from the Gracious Millionaire project-room heartbeat.

Activation:

- the email subject contains `gracious millionaire`; or
- the email otherwise clearly belongs to the Gracious Millionaire book/project-room workflow.

For each routed email:

- preserve the Outlook message id or web link, sender, recipients, sent time when available, received time, subject, and a short summary in the handoff and monitor memory;
- if Gracious Millionaire rules require a materialized source file, save it outside Git in the room's Teams source/reference location and record that external path;
- update `C:\Codex\Wiki Files\Project Rooms\Gracious Millionaire\working\officeassist-intake-log.md` when the current Gracious Millionaire project-room rules require the intake ledger;
- include the Outlook reference, Teams path if any, summary, and status in the central handoff; do not edit the receiving room's Git-tracked source inventory during routine routing;
- record the routed Outlook message id in this workflow's monitor memory so the same email is not routed repeatedly;
- send a direct follow-up message to the existing Gracious Millionaire project-room thread with the Outlook reference, Teams path if any, and a short summary of the email.

Direct message handoff is the primary trigger for Gracious Millionaire project-room processing. The `gracious-millionaire-project-room-heartbeat` remains only a backup processor for external source references or files that have already been routed to the project room.

Current Gracious Millionaire project-room thread id: `019eb9b0-6780-7fb3-a278-29a18d17998c`.

Do not attach mailbox checking to the Gracious Millionaire heartbeat. Do not create a new Gracious Millionaire chat. Do not draft, edit, or send the requested book response from this Email Monitor task unless Wes explicitly asks for processing here. The default action is source routing plus direct project-room handoff only.

#### Web Site Email Routing

Use Web Site Email Routing when Email Routing sees an instruction email from Wes or Jenny that belongs to REI BlackBook website work.

This mode owns source routing and direct REI BlackBook project-room handoff only. It does not own live REI BlackBook website editing, browser automation, public-site publishing, external email sending, or creating a new REI BlackBook chat.

Activation:

- the email subject contains `GM Site`; or
- the email otherwise clearly belongs to REI BlackBook WebTools Sites or Gracious Millionaire website workflow.

For each routed email:

- preserve the Outlook message id or web link, sender, recipients, sent time when available, received time, subject, and a short summary in the handoff and monitor memory;
- if REI BlackBook rules require a materialized source file, save it outside Git in the room's Teams source/reference location and record that external path;
- include the Outlook reference, Teams path if any, summary, and status in the central handoff; do not edit the receiving room's Git-tracked source inventory during routine routing;
- record the routed Outlook message id in this workflow's monitor memory so the same email is not routed repeatedly;
- send a direct follow-up message to the existing REI Blackbook project-room thread with the Outlook reference, Teams path if any, a short summary of the email, and the instruction to process the website request.

Current REI Blackbook project-room thread id: `019f4691-5466-7f72-9683-ab5d3b750c25`.

Do not create a new REI Blackbook chat for this routing unless Wes explicitly asks. Do not process the REI BlackBook website request from this Email Monitor task unless Wes explicitly asks for processing here. The default action is source routing plus direct project-room handoff only.

#### Brynda Suit Email Routing

Use Brynda Suit Email Routing when Email Routing sees an instruction email from Wes or Jenny that belongs to Brynda Suit.

This mode owns source routing and direct Brynda Suit task handoff only. It does not own Brynda Suit response drafting, external email sending, or creating a new Brynda Suit task.

Activation:

- the email subject contains `brynda suit`; or
- the email otherwise clearly belongs to the Brynda Suit workflow.

For each routed email:

- preserve the Outlook message id or web link, sender, recipients, sent time when available, received time, subject, and a short summary in the handoff and monitor memory;
- if Brynda Suit rules require a materialized source file, save it outside Git in the room's Teams source/reference location and record that external path;
- include the Outlook reference, Teams path if any, summary, and status in the central handoff; do not edit the receiving room's Git-tracked source inventory during routine routing;
- record the routed Outlook message id in this workflow's monitor memory so the same email is not routed repeatedly;
- send a direct follow-up message to the existing Brynda Suit task with the Outlook reference, Teams path if any, a short summary of the email, and the instruction to wake up and respond to the email.

Current Brynda Suit task id: `019f61c3-d4c0-7a52-a5a0-e4066ea9b303`.

Do not create a new Brynda Suit task for this routing unless Wes explicitly asks. Do not process the Brynda Suit response from this Email Monitor task unless Wes explicitly asks for processing here. The default action is source routing plus direct project-room handoff only.

#### Manager Routing

Use Manager Routing when Email Routing sees an email whose subject contains `Manager Task`, matched case-insensitively. This includes the established `[Manager Task][<Priority>][<Task ID>] <short title>` format and normal reply or forward prefixes.

Preserve the Outlook message id or web link, sender, summary, and attachment metadata in Email Monitor memory and the Manager handoff. Save safely retrievable attachments outside Git in Manager's Teams source/reference or working location according to Manager rules; otherwise preserve the Outlook link and report the blocker. Do not edit Manager's Git-tracked source inventory during routine routing. Send Manager task `019f8274-5b7e-7170-a051-f7944954de82` a direct handoff with the Outlook reference, external attachment paths or blocker, sender, summary, and instruction to process it under Manager Tasks mode.

Manager must determine whether the email is a new task request, delivery-related message, or status update and apply its existing sender, task-id, status, authorization, and task-register rules. Email Monitor must not infer a status change, create or edit a Manager task, or perform the requested business action from this routing branch.

### Route Vendor Invoice

Use Route Vendor Invoice when Email Routing sees a contractor or vendor email that appears to contain or request processing of an invoice, bill, receipt, payment request, statement, pay application, draw request, or project-cost document.

#### Availability-only exclusion

Before applying any Route Vendor Invoice activation rule, classify an automated or outside-party email as `No Routing Required - Availability Notice Only` only when all of these are true:

- the email merely says that a statement or other financial document is available online;
- the actual invoice, statement, receipt, or other document is not attached or otherwise supplied;
- the email contains no payable amount, balance, minimum due, due date, transaction detail, or other actionable financial information;
- Wes did not explicitly instruct Email Monitor or Invoice Entry to retrieve or process the document; and
- obtaining the document would require logging into an account or portal.

For an availability-only notice:

- do not create an Invoice Entry dispatch, missing-document blocker, or request that Wes retrieve the document;
- do not access the provider account or portal;
- consolidate duplicate copies and retain only the compact Email Monitor deduplication state needed to avoid processing the source again;
- do not create a transaction-specific Teams or Git record merely to record the ignored notice; and
- take no approval, payment, filing, workbook, accounting, paid-status, or other business action.

Do not apply this exclusion when an invoice, statement, receipt, or Time Card is attached or otherwise supplied; the email contains actionable financial information; Wes explicitly requested retrieval or processing; or classification is uncertain. Continue normal routing evaluation in those cases without inferring missing facts.

During an authorized review of previously routed unresolved records, use the immutable central record to verify every criterion. Preserve the original payload and event history, consolidate known duplicate sources, and have Invoice Entry close each qualifying record through its own canonical lifecycle as `Completed - No Processing Required - Availability Notice Only`. Do not create a replacement dispatch or ask Invoice Entry to process or retrieve the missing document. Clarify an already terminal record only through a new linked correction or the authorized administrative closure process; never overwrite the original record.

For files preserved in SharePoint/Teams, hand Invoice Entry the canonical SharePoint item URL/ID or the site, library, and drive-relative path. Do not make a Windows path from OFFICEASSIST or another sender machine the authoritative file reference. Include a local synced path only as a clearly labeled nonportable hint; Invoice Entry resolves its own local path if a desktop tool requires one.

This is a formal Email Monitor mode, not an informal Email Routing label. It owns source routing, durable dispatch creation, Invoice Entry notification, acceptance verification, bounded retry, and missing-acknowledgment escalation. It does not own invoice approval, payment, vendor contact, final accounting judgment, live project-spreadsheet entry, Teams filing, or creating a new Invoice Entry chat.

Activation:

- the sender display name is `Josh Kennedy` and the subject is exactly `Time Card`, matched case-insensitively;
- the email is from a contractor, subcontractor, vendor, supplier, utility, service provider, or property/project cost sender and the subject, body, attachment name, or message context contains `invoice`, `bill`, `receipt`, `statement`, `pay app`, `payment request`, `draw`, or another clear invoice-entry signal;
- the email is from Wes or Jenny and forwards, attaches, or explicitly routes a contractor/vendor invoice or project-cost email for processing;
- the email otherwise clearly belongs to the Invoice Entry workflow.

For each routed email:

- preserve the exact mailbox identity, Outlook message id and web link when available, attachment names/metadata, sender/recipient metadata, subject, timestamps, and routing evidence in Email Monitor compact state, the Teams rolling log, and the authoritative central message record as applicable; do not append routine outcomes to the historical Git routing log;
- when the connector or local mailbox path can safely retrieve attachments, save invoice attachments outside Git in the Invoice Entry Teams source/working archive location required by Invoice Entry's current rules, verify the Teams copy, and reference that durable external path; a local-only attachment is a routing blocker;
- if an apparent invoice attachment cannot be retrieved, preserve the Outlook link and exact attachment-access blocker;
- include the Outlook reference, external path if any, summary, and status in the central handoff; do not edit Invoice Entry's Git-tracked source inventory or work-status file during routine routing;
- record the routed Outlook message id in Email Monitor compact state so the same source is not routed repeatedly;
- build every new durable Project Room handoff through `C:\Codex\Wiki Files\Project Rooms\Email Monitor\tools\Send-EmailMonitorProjectRoomHandoff.ps1`; never call the shared manager's `Send` action directly from Email Monitor and never create a new record in the legacy Email Monitor queue;
- before central creation, require the builder to validate the canonical message type, exact manifest-resolved destination Project Room/task/machine, nonempty payload, and immutable source references; validation failure is a blocker and must not create a central record or send a wake-up;
- require every authorization object to contain nonblank `authorized_by`, the exact authorized `instruction`, explicit `scope`, a matching `evidence_reference`, and Boolean `business_action_authorized`; the authority evidence must name the same actual authorizer or sender;
- for email authority, preserve a stable reference id, Outlook message id or link, exact sender, received time, and subject; for direct task authority, preserve the task/thread and turn reference and the exact authorizer; keep routed-source evidence separate when it is not itself the authority;
- never infer Wes's approval from Jenny, Josh, a vendor, a forwarding sender, or a wake-up task; never insert `authorized_by: Wes` or broaden scope merely to pass validation; if the authoritative evidence does not establish the requested action, preserve the actual sender and narrower instruction or stop with an authorization blocker;
- resolve Invoice Entry's exact execution machine from its active destination manifest and pass it explicitly as `DestinationMachine` on every central `Send`; a missing, wildcard, inferred, or blank destination machine is a creation blocker and must never be serialized as `null`;
- use one stable dispatch ID and immutable payload; idempotent creation with the same payload is safe, but the same ID with different content is a blocker;
- store the source and concise handoff fields in the queue record. Include the dispatch ID and keep the queue-record reference. During the disabled rollout leave notification to the existing transport policy. Use these fields in order:
  - `mailbox`: exact mailbox identity;
  - `outlook_message_id`: exact Outlook message id;
  - `outlook_link`: direct Outlook link when available. If missing, keep the Outlook message ID and omit the link from the structured data. Display `unavailable` in summaries only.
  - `attachments`: absolute saved paths, `none`, or `blocked: <exact blocker>`;
  - `summary`: short factual source summary;
  - `requested_operation`: the specific operation requested by the source;
  - `unique_warning`: only a warning specific to this source, such as a duplicate, amount conflict, missing quantity, ambiguous project, or authority limit; otherwise `none`.

Dispatch lifecycle:

1. Treat the durable queue record as the authoritative handoff and task messaging as a best-effort wake-up signal.
   The task that sends or relays the wake-up is not the authorization source. Invoice Entry must retrieve the same-ID central record and evaluate its immutable source, destination, payload hash, and recorded authorization.
2. Verify central creation. A spooled `Pending Host` request is undelivered. Leave a queued item available for the owner. Only the authorized transport owner can attempt a wake-up under the shared messaging rules. Preserve all attempts and holds.
3. Verify acceptance on the exact central record against the message and dispatch IDs, immutable hash, Invoice Entry room, thread, machine and acceptance history. Owner pickup can produce a valid receipt with zero notification attempts. Preserve uncertainty and reconcile the original record on conflicting evidence.
4. If no accepted receipt exists before the routing run ends, send Wes one OfficeAssist email with subject `[Email Monitor] Invoice Entry dispatch not acknowledged - <short source>` and verify it in OfficeAssist Sent Items. Record the verified message ID with `MarkAlertSent`. This first alert is required even when Health Check is already warning or critical. Later unchanged checks do not resend it.
5. Continue queue reconciliation on later Email Monitor runs. On acceptance, record recovery in the routing log and compact state. Do not repeat the failure email unless the incident materially changes or Wes directs another notice.
6. Mark the source email read only after verifying the durable acceptance receipt, including when the owner has already progressed beyond `Accepted`.

Do not reproduce Invoice Entry's standing rules, the full email body, quoted thread text, or prior processing history in the task handoff. Keep detailed routing evidence in Email Monitor's own state and logs. Use the same concise field format for Time Card, approval, correction, and paid-receipt routing.

On each heartbeat, reconcile every unresolved `Route Vendor Invoice` queue record before treating the run as a quiet no-mail check. A queued or ambiguous record is meaningful unresolved work, not `DONT_NOTIFY`; suppress only duplicate visible/chat and email alerts after the first verified alert.

Current Invoice Entry task id: `01a03956-fa4f-77c1-9ab7-f709e5f1174e`.

Do not create a new Invoice Entry task for this routing unless Wes explicitly asks. During intake routing, do not approve, pay, reply to the contractor/vendor, make live spreadsheet entries, or move files into Teams from this Email Monitor task unless Wes explicitly asks for processing here and the Invoice Entry rules allow it. This intake-stage prohibition on contractor/vendor contact does not block a later Email Delivery request when Invoice Entry's saved rules and the delivery package explicitly authorize that specific message. The default intake action remains source routing plus direct Invoice Entry handoff only.

### Organize

Use Organize to file messages that Outlook rules have already moved into each supported mailbox's `Inbox/Jean Wright` folder. Maintain Wes and Jenny as separate filing scopes with separate rule sets. A later change to one mailbox's rules does not automatically change the other mailbox's rules.

Activation:

- run for Wes after every successful, Sent Items-verified Email Delivery when `WesWill@BuyYourHomeLLC.com` appears in To or CC;
- run for Jenny after every successful, Sent Items-verified Email Delivery when `Jenny@BuyYourHomeLLC.com` appears in To or CC;
- when both addresses appear, organize both mailboxes independently;
- do not run merely because a send was attempted or remains unverified;
- an explicit Organize request may target Wes, Jenny, or both;
- for each activated mailbox, process all messages sitting directly in `Inbox/Jean Wright` so the mode is idempotent and also clears any prior backlog.

Wes mailbox and folder root:

- mailbox: `WesWill@BuyYourHomeLLC.com`;
- root: `Inbox/Jean Wright`.

Wes folder set:

- `Brynda Law Suit`
- `Daily Summaries`
- `Invoice Entry`
- `Manager Tasks`
- `Project Rooms`
- `Drafts for Review`
- `Approvals Needed`
- `Sent Confirmations`
- `Health and Failures`
- `Time Cards`
- `Time Cards\Tim`
- `Time Cards\Josh`
- `Other`

Create any missing Wes folder beneath `Inbox/Jean Wright`. Leave all additional existing Wes folders, including `Fraud` and `Invoices`, intact.

For Wes, `Time Cards\Tim` and `Time Cards\Josh` are final-approved-invoice archives. A message qualifies only when its controlling subject, body, or attachment establishes Wes's final approval of the invoice or transmits the exact final Wes-approved invoice. A factual-accuracy confirmation, correction response, open-period draft, daily or refreshed draft, approval request, or other review copy is not a final approved invoice.

Wes classification precedence:

1. `Time Cards\Tim`: a Tim Fleming message containing or transmitting the exact final Wes-approved invoice.
2. `Time Cards\Josh`: a Josh Kennedy or Josh Kennedy LLC message containing or transmitting the exact final Wes-approved invoice.
3. `Time Cards`: every other message whose controlling subject or content concerns Josh Kennedy's reported or worked hours or his Time Card invoice cycle, including source reports, corrections, clarifications, daily or refreshed drafts, approval requests, factual confirmations, and other time-related status. Also use `Time Cards` for a Tim Fleming message that reports Tim's hours worked or carries an open or unapproved Tim draft. Tim messages that do not concern hours or the invoice cycle continue through the remaining rules. These three Time Card classifications take precedence even when another folder label would otherwise match.
4. `Health and Failures`: failures, failed checks, health alerts, fraud alerts, or rollback instructions.
5. `Brynda Law Suit`: subjects identifying Brynda Suit or the associated mediation, possession, counterclaim, witness, settlement-position, or settlement-proposal work.
6. `Drafts for Review`: subjects identifying a draft, revised draft, or draft attachment.
7. `Approvals Needed`: subjects requesting approval, asking Wes to approve, or stating that Wes approval is needed.
8. `Daily Summaries`: Wes, Boss, Morning, OfficeAssist, Jenny, or Josh email/mailbox summaries.
9. `Manager Tasks`: subjects containing `Manager Task`, matched case-insensitively.
10. `Sent Confirmations`: approved-status notices, sent-and-verified notices, delivery verification, completed/run-complete notices, sender tests, or display-name verification.
11. `Invoice Entry`: invoices, cost-allocation reports, vendor verification, and related payment-report messages that do not match `Time Cards` and were not already classified as approval or confirmation.
12. `Project Rooms`: Gracious Millionaire, GM Site, manuscript, Codex/dispatcher/computer setup, document-scan, closing-document, MOU, insurance-report, or other identifiable Project Room work.
13. `Other`: anything that does not match a class above.

Jenny mailbox and folder root:

- mailbox: `Jenny@BuyYourHomeLLC.com`;
- root: `Inbox/Jean Wright`.

Jenny folder set:

- `Brynda Law Suit`
- `Daily Summaries`
- `Invoice Entry`
- `Manager Tasks`
- `Project Rooms`
- `Drafts for Review`
- `Approvals Needed`
- `Sent Confirmations`
- `Health and Failures`
- `Time Cards`
- `Time Cards\Tim`
- `Time Cards\Josh`
- `Other`

Create any missing Jenny folder beneath `Inbox/Jean Wright`. Leave all additional existing Jenny folders intact.

For Jenny, `Time Cards\Tim` and `Time Cards\Josh` use the same final-approved-invoice standard as Wes's folders. Jenny's review, visibility, or factual response does not establish Wes's final approval.

Jenny classification precedence:

1. `Time Cards\Tim`: a Tim Fleming message containing or transmitting the exact final Wes-approved invoice.
2. `Time Cards\Josh`: a Josh Kennedy or Josh Kennedy LLC message containing or transmitting the exact final Wes-approved invoice.
3. `Time Cards`: every other message whose controlling subject or content concerns Josh Kennedy's reported or worked hours or his Time Card invoice cycle, including source reports, corrections, clarifications, daily or refreshed drafts, approval requests, factual confirmations, and other time-related status. Also use `Time Cards` for a Tim Fleming message that reports Tim's hours worked or carries an open or unapproved Tim draft. Tim messages that do not concern hours or the invoice cycle continue through the remaining rules. These three Time Card classifications take precedence even when another folder label would otherwise match.
4. `Health and Failures`: failures, failed checks, health alerts, fraud alerts, or rollback instructions.
5. `Brynda Law Suit`: subjects identifying Brynda Suit or the associated mediation, possession, counterclaim, witness, settlement-position, or settlement-proposal work.
6. `Drafts for Review`: subjects identifying a draft, revised draft, or draft attachment.
7. `Approvals Needed`: subjects requesting approval, asking Jenny to approve or review, or stating that Jenny action is needed.
8. `Daily Summaries`: Jenny, Josh, Wes, Boss, Morning, OfficeAssist, or other email/mailbox summaries delivered to Jenny.
9. `Manager Tasks`: subjects containing `Manager Task`, matched case-insensitively.
10. `Sent Confirmations`: approved-status notices, sent-and-verified notices, delivery verification, completed/run-complete notices, sender tests, or display-name verification.
11. `Invoice Entry`: invoices, cost-allocation reports, vendor verification, and related payment-report messages that do not match `Time Cards` and were not already classified as approval or confirmation.
12. `Project Rooms`: Gracious Millionaire, GM Site, manuscript, Codex/dispatcher/computer setup, document-scan, closing-document, MOU, insurance-report, or other identifiable Project Room work.
13. `Other`: anything that does not match a class above.

Execution rules:

- prefer the Outlook Email connector for delegated Wes and Jenny mailbox folder discovery, message listing, and moves;
- use the mounted local Outlook profile only when the connector cannot create the required delegated-mailbox folders or cannot complete the move safely;
- never hardcode folder IDs; resolve the exact mailbox and folder path independently each run;
- classify messages directly inside the activated mailbox's `Inbox/Jean Wright`; additionally inspect messages directly inside its `Time Cards` child folder and move only qualifying final Wes-approved invoices into `Time Cards\Tim` or `Time Cards\Josh` so an existing backlog is corrected;
- leave daily drafts, refreshed drafts, source reports, correction threads, factual confirmations, approval requests, and all other non-final Time Card messages in the parent `Time Cards` folder; do not reclassify messages already inside `Time Cards\Tim`, `Time Cards\Josh`, or any other child folder;
- preserve read/unread state, flags, categories, attachments, conversation state, and message content;
- if Outlook rule processing has not yet placed the newly sent message in `Jean Wright`, retry the folder check briefly, then leave it for the next Organize run rather than moving a message from another folder;
- record and report a folder-access, creation, or move failure; routine successful organization does not require a user notification.

### Email Delivery

Use Email Delivery when this project room has an authorized email ready to send, another Email Monitor mode reaches its send step, or another authorized Project Room sends Email Monitor a complete direct delivery handoff. Invoice Entry is an authorized requesting Project Room when its package is supported by Invoice Entry's saved rules and includes a specific authorization basis.

A direct delivery handoff triggers immediate review without a mailbox scan or a wait for the next heartbeat. For Invoice Entry, reconcile the exact durable record first. A prompt alone never authorizes delivery.

#### Ownership Boundary

The requesting Project Room owns:

- message purpose and authorization;
- sender requested, To, CC, and BCC recipients;
- subject and exact plain-text body;
- attachment selection and whether each attachment is required;
- workflow-specific restrictions.

Email Monitor owns:

- validating the delivery package and request ID;
- checking durable delivery records before sending;
- invoking `C:\Codex\Wiki Files\skills\email-delivery\SKILL.md`;
- recording the delivery result;
- immediately returning the result to the callback task/thread;
- reporting unresolved failures to Wes.

Email Delivery owns OfficeAssist sender safety, shared/delegated Outlook connector use, attachment-path validation and connector parameter-shape handling, Sent Items verification, the documented retry, and failure reporting. Email Monitor must not reinterpret or alter caller-owned fields.

#### Required Delivery Package

Require every direct delivery handoff to contain all of these fields:

- `delivery_request_id`: stable, unique request ID;
- `originating_project_room`: requesting Project Room name;
- `originating_task_thread_id`: task/thread that owns the request;
- `authorization_basis`: the exact saved rule or specific Wes authorization allowing this delivery;
- `applicable_wes_instruction_or_standing_authorization`: the exact preserved Wes instruction or canonical standing rule being exercised;
- `dispatch_id` when the package arrived through Project Room messaging;
- `payload_hash`: hash of the immutable delivery package;
- `sender_mailbox`;
- `to_recipients`;
- `cc_recipients`, explicitly `none` or an empty list when unused;
- `bcc_recipients`, explicitly `none` or an empty list when unused;
- `subject`;
- `plain_text_body`;
- `absolute_attachment_paths`, explicitly an empty list when there are no attachments;
- `durable_attachment_locations`, listing the verified Teams/SharePoint path or link for every required attachment, or explicitly an empty list when there are no attachments;
- `attachment_required_status`, identifying whether attachments are required and which paths are mandatory;
- `workflow_specific_restrictions`;
- `callback_project_room` for the result;
- `callback_task_thread_id` for the result.

Reject or hold an incomplete or internally conflicting package. Return the missing or conflicting fields to the callback task/thread and record the request as unresolved. Do not invent, infer, remove, add, or change recipients, content, attachments, authorization, or workflow restrictions.

#### Delegated Authorization

Josh Kennedy's only permitted delivery address is `IRAManager@SellYourHomeRaleigh.com`. Check To, CC, and BCC on every Josh delivery, including drafts, final invoices, corrections, summaries, and replies. His printed invoice contact `profcyber0077@gmail.com` is not an email destination. Hold any package naming another Josh address and return the recipient correction to the originating PR for a new immutable version and hash; never substitute recipients inside an existing package. Preserve required Wes and Jenny copies, and reconcile any prior submission before sending the corrected version.

Apply `Project Room Delegation Contract.md`, section `Email Delivery Authorization Evidence`. Before the send tool call, read the cited authority into this task's current execution context and record the package-bound authority check. On refusal, preserve the exact sanitized response and distinguish platform review from Outlook service errors and local interpretations. Do not announce a universal direct-in-this-task approval requirement without evidence. Rule changes alone do not demonstrate that a platform denial is resolved.

A complete package from another registered Project Room carries Wes's authorization into Email Monitor when all of these conditions pass:

1. The source Project Room and exact source task are registered and authorized for the workflow.
2. Email Monitor retrieves and verifies the authoritative central record or durable delivery package rather than relying only on inter-task message text.
3. The source identity, Email Monitor destination identity, delivery request ID, dispatch ID when applicable, and payload hash match exactly.
4. Every required package field above is present and internally consistent, including one top-level `authorization` object with nonblank `authorized_by`, the exact authorized `instruction`, explicit `scope`, a matching `evidence_reference`, and Boolean `business_action_authorized`; the referenced immutable evidence names the same actual authorizer and supports the exact delivery.
5. The requested send stays within the cited Wes instruction, canonical standing authorization, or previously authorized workflow whose required next step is the specified delivery.
6. No prior successful or unresolved ambiguous send exists for the same delivery request ID and payload hash.

An originating Project Room cannot manufacture authority by merely stating that a send is authorized. Verify the cited instruction or standing rule and ensure the package does not broaden it. Dispatcher notification is transport only and never creates authority. When the complete immutable package passes these checks, do not require Wes to repeat the same authorization directly inside Email Monitor.

##### Standing Authorization - Routine Time Card Delivery

Wes Browning's 2026-09-30 standing instruction authorizes Email Monitor to send every routine Invoice Entry Time Card accuracy-review or approved-copy email without case-by-case confirmation when the immutable package conforms exactly to the applicable canonical recipient, attachment, and workflow rules. Preserve this authority as:

- `authorized_by`: `Wes Browning`;
- `instruction`: `Implement standing authorization for Email Monitor to send all routine Invoice Entry timecard accuracy-review and approved-copy emails that conform exactly to the canonical recipient, attachment, and workflow rules, without requesting case-by-case confirmation. This authorizes email delivery only—not approval, payment, accounting entry, filing, or paid status.`;
- `scope`: delivery of a canonical routine Invoice Entry Time Card accuracy-review or approved-copy email only;
- `evidence_reference`: `email-monitor-standing-authorization-timecard-review-and-approved-copy-20260930`;
- `business_action_authorized`: `true` for the email-delivery action only.

This standing authority applies only when all of these conditions pass:

1. The authoritative package comes from the registered Invoice Entry Project Room and task, and its request ID, dispatch ID when applicable, and payload hash reconcile exactly.
2. The message is classified as either a routine Time Card accuracy-review email or an approved-copy email; it is not a request to approve, pay, post, file, change accounting records, or mark an item paid.
3. The exact sender, To/CC/BCC recipients, subject, body, required attachments, durable attachment locations, and workflow restrictions match the current canonical Invoice Entry and Email Monitor rules for the named worker and period.
4. An approved-copy package includes immutable evidence that Wes already approved the underlying Time Card invoice and identifies the status as approved, not paid. This standing authorization never supplies the underlying approval.
5. Duplicate prevention and OfficeAssist Sent Items reconciliation show that the same immutable package was not already sent and is not in an ambiguous submission state.

Do not ask Wes to repeat `send the email` when these conditions pass. If the package is incomplete or does not cite this standing authority correctly, return it to Invoice Entry for one corrected immutable package; do not ask Wes for case-by-case delivery approval and do not invent or repair the package inside Email Monitor. Continue to ask Wes only for a genuinely reserved decision or a material exception outside this scope.

Stop and request Wes only when authorization is absent, unverifiable, ambiguous, or narrower than the requested send; the source Project Room, source task, or destination identity is wrong; the request ID, dispatch ID, or payload hash does not match; the immutable package changed; recipients, subject, body, or attachments materially differ; a required recipient or attachment is unknown; the request includes payment, legal approval, account changes, filing approval, or another Wes-reserved decision; or connector submission may have occurred and Sent Items cannot resolve it.

#### Duplicate Prevention And Durable State

Before any send attempt, deduplicate by both `delivery_request_id` and `payload_hash`. Search compact Email Monitor state, the seven-day Teams rolling log, and OfficeAssist Sent Items for the exact package. Consult the historical Git routing log only for pre-migration evidence.

- If that request is already `Sent and Verified`, do not send it again; return the existing verified result to the callback task/thread.
- If it is `Sending`, `Held`, `Delivery Ambiguous`, or otherwise possibly submitted, do not create a second send attempt until Sent Items and the durable record resolve the existing attempt.
- If a prior attempt definitively failed before connector submission, record it as `NotDelivered`. The same immutable request may be retried under its existing verified authorization after reconfirming that no matching OfficeAssist Sent Items copy exists.
- If it is new and complete, create a durable request record before invoking the connector, then update that same record with the final result.

Keep unresolved delivery requests and requests completed within the last seven days in compact state. Record meaningful outcomes in the seven-day Teams rolling log. Cross-PR routing remains auditable in the authoritative central message record, and sent email remains auditable in Outlook Sent Items. Do not append routine operations to `working\routing-action-log.md` or full completed delivery narratives indefinitely to `memory.md`.

#### Invoice Entry Requests

A properly authorized Invoice Entry delivery handoff may request:

- vendor invoice-accuracy verification;
- Time Card invoice verification;
- Wes approval/payment review;
- a post-Wes-approval status notice.

The Invoice Entry package still controls the exact recipient set, content, attachments, required-attachment status, and restrictions. Authorization for one category or message does not authorize a different recipient, purpose, or follow-up.

Tim Fleming has standing Invoice Entry authorization for each meaningful time update to produce and send one refreshed accuracy-review draft through Email Monitor only to `WesWill@BuyYourHomeLLC.com` with `Jenny@BuyYourHomeLLC.com` copied. Tim must not appear in To, CC, or BCC on a Tim draft, approval request, correction, approved-invoice delivery, or status email. A no-correction response from Wes confirms factual correctness; a correction from Wes requires a revised draft to Wes and Jenny only. Jenny is included for visibility and recordkeeping only. No response at this stage authorizes payment, filing, posting, finalization, or paid status, and only Wes may approve the final invoice after the weekly period closes. A complete immutable package from registered Invoice Entry task `01a03956-fa4f-77c1-9ab7-f709e5f1174e` that matches this canonical rule does not require another direct authorization in Email Monitor.

Josh Kennedy's routine accuracy-review draft must be sent only to `IRAManager@SellYourHomeRaleigh.com`, with `WesWill@BuyYourHomeLLC.com` and `Jenny@BuyYourHomeLLC.com` copied, when the complete immutable Invoice Entry package matches the canonical open-period or period-close review rule. The standing authorization above covers that email-delivery action without another confirmation. It does not approve Josh's time, finalize the invoice, authorize payment, create an accounting entry, authorize filing, or establish paid status.

For a canonical Tim or Josh approved-copy package, send automatically under the standing authorization above only after the package supplies immutable evidence of Wes's prior approval and preserves the canonical approved-copy recipient set and required PDF. Describe the status as `Approved by Wes - Not Paid` or the exact canonical equivalent. The delivery does not authorize or imply payment, posting, filing, or paid status.

#### Send And Verification

For each accepted package:

- use `OfficeAssist@BuyYourHomeLLC.com` unless the package contains specific Wes authorization for another sender;
- prefer the Outlook Email connector shared/delegated mailbox send action with Sent Items saving enabled;
- pass To, CC, and BCC as structured recipient objects;
- pass the caller's subject and body as plain-text values without rewriting them;
- validate every attachment's durable Teams/SharePoint location and its absolute local path on the executing computer before sending, then pass attachments as a list of absolute local paths;
- do not accept a required attachment whose only verified location is another computer's local drive; keep the request unresolved until the durable Teams/SharePoint copy is available to the executing computer;
- never silently omit a required attachment;
- when required attachments cannot be sent through the connector because of size or transport limits, preserve the package as unresolved unless the shared `email-delivery` skill can use a verified OfficeAssist-capable fallback; do not replace required attachments with links, reduced files, split emails, or a no-attachment message without explicit authorization from the requesting workflow or Wes;
- make only the schema-correct retry documented in `email-delivery`, and only when the first connector error clearly explains the correction;
- after sending through the connector, query OfficeAssist Sent Items and verify sender, To, CC, BCC, subject, and required attachment presence;
- after a successful verified send, run Organize when Wes appears in To or CC;
- if the connector is definitively unavailable before a send attempt and no message was sent, the temporary current-computer fallback may use only `WesWill@BuyYourHomeLLC.com` through local Outlook under the shared Email Delivery rules;
- do not use `Wes@myBrowning.net` as a sending-account fallback; it remains authorized only as Wes's instruction identity and as the reply destination for messages originating there;
- do not use the fallback after an ambiguous connector result, a connector send attempt that might have succeeded, or a Sent Items verification failure.

The temporary WesWill fallback is standing Wes authorization for Email Monitor delivery continuity only under the exact pre-send connector-unavailable conditions above. It does not change caller-owned recipients, content, attachments, authorization, or restrictions. Preserve the requested OfficeAssist sender in the delivery record and report the actual verified fallback sender.

#### Callback Contract

For an Invoice Entry delivery picked up through the shared queue, record the verified delivery outcome or exact final blocker on that delivery request first. Keep any uncertain send unresolved in the delivery log. Use the Email Monitor handoff builder once for the correlated `result` with its own stable message and dispatch IDs. Set `ParentMessageId` to the delivery message ID. Include one immutable reference with that `message_id` and its exact central `payload_hash`, alongside the actual authorization evidence. Keep the same `delivery_request_id` in the callback body. Preserve the originating package and its separate hash. Reconcile an existing result before any new creation. A return failure never justifies sending the email again. A received result never triggers a result in reply.

After successful delivery, immediately return this result to `callback_task_thread_id`:

- `delivery_request_id`;
- `status: Sent and Verified`;
- `sent_message_id`;
- `sent_timestamp`;
- `recipients`, listing verified To, CC, and BCC values;
- `subject`;
- `attachment_verification`, listing verified attachment names or the verified no-attachment state.

Keep the callback to those fields. Preserve sender verification, connector retry details, and other evidence in Email Monitor's own delivery records unless a mismatch or blocker must be reported.

If sending or verification fails:

- do not report success;
- do not send through another mailbox;
- keep the durable request status unresolved;
- immediately report the blocker to Wes;
- return a compact failure result to `callback_task_thread_id` with the request ID, unresolved status, failure stage, exact blocker, whether a send might have occurred, and required next decision.

## Priority Selection

Prefer these message classes in the summary:

- same-day deadlines or fraud/banking actions,
- legal bills, invoices, insurance issues, or title/closing items,
- property-specific operational issues,
- direct human follow-ups that block work,
- vendor/admin items with due dates, money movement, or approvals needed.

Do not pad the summary with low-signal marketing mail just because it is unread.

## Usage Section

Before finalizing the summary body, run:

`powershell -ExecutionPolicy Bypass -File "C:\Codex\Wiki Files\tools\get-codex-token-summary.ps1"`

Use the helper's JSON output to include only in Wes's daily summary: yesterday and week-to-date wall-clock process time, yesterday and week-to-date tokens, rate-limit remaining percentages, and weekly token budget remaining when configured.

Lead this section with total wall-clock time. Tokens and rate-limit details are secondary.

If the helper fails or returns unreliable totals, state that usage totals were unavailable. Do not estimate them.

## Summary Body

Write a concise plain-text email to Boss.

Include:

- the cutoff used,
- a short priority list ordered by urgency,
- the usage section,
- a one-line note that low-priority promotional/newsletter traffic was excluded when applicable,
- signature as `Jean Wright` / `Office Assistant`.

Do not say the email is on Wes's behalf unless the actual sending identity requires that wording.

For Jenny's summary, write a concise plain-text email to Jenny. Include the top-level Inbox scanned, cutoff used, priority items, low-priority exclusions when applicable, and a clear note if no priority messages were found.

For Josh's summary, write a concise plain-text email to Josh. Include the top-level Inbox scanned, cutoff used, priority items, low-priority exclusions when applicable, a clear note if no priority messages were found, and the Manager Tasks section defined above.

Do not include Codex usage, token totals, rate-limit information, or process-time totals in Jenny's or Josh's summary.

## Attachment Decision

Default to no attachments.

Only include attachments when the workflow specifically requires them and the exact files are already known. This skill decides whether attachments are needed, but it does not perform attachment-upload logic itself.

## Delivery Handoff

For Boss's send step, call the shared `email-delivery` skill and pass:

- sender: `OfficeAssist@BuyYourHomeLLC.com`,
- recipient: `WesWill@BuyYourHomeLLC.com`,
- subject,
- plain-text body,
- attachment paths if any,
- the rule that send or verification failure must be reported in the OfficeAssist thread.

Let `email-delivery` handle Outlook connector preference, sender safety, attachment input format, Sent Items verification, local Outlook fallback, and failure reporting.

For Jenny's send step, call the shared `email-delivery` skill and pass:

- sender: `OfficeAssist@BuyYourHomeLLC.com`,
- recipient: `Jenny@BuyYourHomeLLC.com`,
- subject,
- plain-text body,
- attachment paths if any,
- the rule that send or verification failure must be reported in the OfficeAssist thread.

Jenny's summary is emailed to Jenny under the current global profile unless Wes explicitly changes the routing.

For Josh's send step, call the shared `email-delivery` skill and pass:

- sender: `OfficeAssist@BuyYourHomeLLC.com`,
- recipient: `IRAManager@SellYourHomeRaleigh.com`,
- CC: `WesWill@BuyYourHomeLLC.com` and `Jenny@BuyYourHomeLLC.com`,
- subject,
- plain-text body,
- attachment paths if any,
- the rule that send or verification failure must be reported in the OfficeAssist thread.

Josh's summary is emailed to Josh with Wes and Jenny copied under the current global profile unless Wes explicitly changes the routing.

## Failure Handling

If mailbox access, Wes token-summary generation, Manager response, or message selection is blocked before handoff, notify Wes in the OfficeAssist thread with:

- what failed,
- the summary draft if one was generated,
- what action was or was not taken.

Do not treat a failed summary run as quiet.

## State Update

After a successful verified Boss send, update the automation memory with:

- the subject,
- the cutoff used,
- the summary topics sent,
- the verified send timestamp from OfficeAssist Sent Items,
- any note about a verification draft remaining in OfficeAssist Drafts.

After a successful verified Jenny send, update the automation memory with:

- the summary date,
- the cutoff used,
- the summary topics sent,
- the verified send timestamp from OfficeAssist Sent Items,
- any mailbox-access blocker or unusual routing note.

After a successful verified Josh send, update the automation memory with:

- the summary date and subject,
- the cutoff used,
- the mailbox topics and Manager task statuses sent,
- the verified send timestamp and message id from OfficeAssist Sent Items,
- any mailbox-access, Manager-response, send, or verification blocker.

If the send fails or verification fails, record the blocker and the action taken.

Use `C:\Users\OfficeAssistLogin\.codex\automations\officeassist-morning-email-summary-and-instruction-monitor\memory.md` only as compact current state under `working\memory-state-spec.md`. Rewrite it instead of appending heartbeat history.

Use `C:\Codex\Wiki Files\Project Rooms\Email Monitor\tools\Update-EmailMonitorRollingLog.ps1` with `config\email-monitor-log.json` for meaningful operational history. Retain seven days in the single Teams file at `Office Admin/Codex Logs/Email Monitor/Email Monitor - Rolling 7 Days.md`. Exclude routine no-activity checks. If Teams is unavailable, use the one capped pending file defined by the config and merge it on the next successful log write.

For routed emails and direct Email Delivery requests that matter for audit, debugging, or follow-up, record the outcome in compact runtime state while unresolved, the seven-day Teams rolling log, Outlook/Sent Items, and the authoritative central message record as applicable. `C:\Codex\Wiki Files\Project Rooms\Email Monitor\working\routing-action-log.md` is historical and read-only after the 2026-09-10 operational-log migration. Ordinary Email Monitor processing must not modify Git or require a commit, push, or immediate pull. Do not commit connector search scratch output, temporary drafts, duplicate fetched message bodies, routed email body files, routed attachments, or routine outcome rows merely to show how the routing decision was made.
## Start PR Pointer

Before durable work, follow Start PR in `C:\Codex\Wiki Files\Project Room Chat Startup Rule.md`.

Interpret unqualified requests under the Current PR Scope Rule in that file. Work on `main` unless Wes explicitly asks for a branch.
## Delegation Contract

Delegation Contract: Follow `C:\Codex\Wiki Files\Project Room Delegation Contract.md`. Jean may delegate this PR's work only to its registered task in `Project Rooms\Jean Wright\working\dispatcher-routing-map.md`; accept and return the same `dispatch_id` under the central contract.

## Action Ownership

Action Ownership: Follow `C:\Codex\Wiki Files\Project Room Delegation Contract.md`. Perform only this PR's documented actions. Delegate another PR's action to its registered task; a missing task/thread id is a blocker, never permission to perform it locally. Return `accepted`, `done`, `blocked`, `needs Wes`, or `rejected as wrong room`.

## PR Messaging

PR Messaging: Follow `C:\Codex\Wiki Files\Project Room Messaging Rule.md`. The central message record is authoritative; task messages are wake-up signals, not delivery proof.
