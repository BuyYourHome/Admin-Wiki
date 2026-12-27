---
name: invoice-entry
description: Use for Buy Your Home invoice-entry work after Doc Scan prepares a structured invoice, vendor receipt, or Statement packet; when Email Monitor or OfficeAssist routes a vendor invoice or Time Card; when Manager sends an authorized Time Card packet; when Wes invokes Reconcile; or when Wes invokes Receipt mode to document money collected and assign it to a property, including Marketplace estate-sale proceeds. Trigger for structured packets, collected-money receipts, semimonthly time, workbook routing, duplicate checks, approved insertion, Review reconciliation, validation, and uncertain routing.
---

# Invoice Entry

## Mandatory Teams Retention

Read `C:\Codex\Wiki Files\Project Rooms\Invoice Entry\Teams Retention Rule.md` before operational intake, status updates, recordkeeping, or Git work. It controls retention throughout this skill: transaction records, logs, current status, registers, validation evidence, and operational packets belong in Teams, not Git. Older references to repository `working` operational filenames resolve to the Teams equivalents defined there; they are not instructions to update or commit those repository files. The wiki retains reusable rules, schemas, templates, scripts, generic lessons, and static Teams-location pointers only. Read legacy records for duplicate safety until verified migration; never treat a missing Teams ledger as empty history.

## Messaging Readiness

- Status: Ready and dispatchable on `OFFICEASSIST`.
- Execution machine: `OFFICEASSIST`; exact task id: `01a03956-fa4f-77c1-9ab7-f709e5f1174e`.
- Manifest: `C:\Codex\Wiki Files\config\pr-messaging-manifests\invoice-entry.json`.
- The canonical messaging lifecycle completed at `2026-09-10T15:51:22.7830079Z` with one notification, one attempt, and `manual_intervention: false`. Dispatcher task `01a03956-fe55-7f62-9c0a-17c18f763320` uses automation `officeassist-morning-email-summary-and-instruction-monitor`.
- Production dispatch and intake may proceed subject to all normal Invoice Entry source, duplicate, approval, filing, workbook, QuickBooks, payment, and email-delivery gates.
- Do not claim records addressed to a retired task. Immutable records require source-owned linked correction and duplicate reconciliation.

## Source Of Truth

- Project room: `C:\Codex\Wiki Files\Project Rooms\Invoice Entry`
- Skill source: `C:\Codex\Wiki Files\skills\invoice-entry\SKILL.md`
- Teams operational-record root: SharePoint site `https://lifeisanadventure.sharepoint.com/sites/SellYourHome`, folder `Office Admin/Scanned Files/Invoice Entry Working Archive/Operational Records`
- Local fallback resolver: `C:\Codex\Wiki Files\tools\sharepoint\Resolve-SharePointSyncedPath.ps1`
- Authoritative current work: Teams `Operational Records/work-status.md`
- Teams working archive map: Teams `Operational Records/teams-working-archive-map.md`
- Scanned document action log: Teams `Operational Records/scanned-document-action-log.md`
- Template-to-project migration room: `C:\Codex\Wiki Files\Project Rooms\Template to Project`

Use this skill for operational invoices, collected-money Receipts, Time Cards, and approved statement-line insertion into project-management spreadsheets. `Invoice` records money the business pays or owes; Receipt mode records money the business actually collects and posts that collection to the project workbook as the opposite-signed equivalent of an invoice expense. For scanned vendor receipts and Statement records, Doc Scan is the normal intake workflow. After creating the packet, Doc Scan follows OFFICEASSIST packets from Doc Scan below for tracked requests. Legacy handoffs retain their existing trigger. For routed contractor/vendor invoice and Time Card emails, Email Monitor or OfficeAssist must hand off the preserved email source. Manager may separately hand off an authorized, versioned structured Time Card packet under the receiver rules below; this does not give Manager mailbox, invoice, rate, approval, filing, or workbook authority. Do not use this skill for scan inspection/OCR, document splitting, statement extraction, invoice-file routing, mailbox monitoring, Marketplace listing changes, or spreadsheet template redesign.

Doc Scan owns Lowes Statement extraction and will send extracted statement data for this skill to consume. This skill owns statement-line allocation, duplicate checks, final spreadsheet row placement, insertion, and validation after Wes approves the Statement allocation rules.

## Required Startup

1. Confirm the working folder is `C:\Codex\Wiki Files`.
2. Read `AGENTS.md`, `Admin Home.md`, `Project Room Workflow.md`, `Codex Skill Source Rule.md`, and `Git Work Scope Rule.md`.
3. Read the project-room `README.md`.
4. Read Teams `Operational Records/work-status.md` before processing a handoff or opening a workbook. Treat it as the authority for active work, pending decisions, verified actions that must not be repeated, and current blockers.
5. Read `working\invoice-packet-schema.md` and the packet and processing log for the specific item.
6. If an older summary conflicts with Teams `Operational Records/work-status.md` or the latest packet status, reconcile the authoritative source before repeating an email, workbook edit, upload, filing action, or generated-document action.
7. If older machine handoff packets, statement working files, review workbook evidence, or temporary workbook copies may matter, read Teams `Operational Records/teams-working-archive-map.md` before assuming those files are unavailable locally.
8. For scanned-document-derived invoice work, read or update Teams `Operational Records/scanned-document-action-log.md` to track what happened to the document and related spreadsheet action.
9. If the insertion is for Vendor Tabs, read:
   - `C:\Codex\Wiki Files\Project Rooms\Template to Project\Worksheet Modes\Vendor Tabs Mode Rules.md`
   - `C:\Codex\Wiki Files\Project Rooms\Template to Project\Project Spreadsheet Expense Placement Rules.md`
10. Use the SharePoint/Teams connector as the source-of-truth path for active project-management workbooks.
11. When Excel, PDF tooling, PowerShell, or another desktop tool requires a Windows path, resolve the canonical SharePoint relative path on the current machine with the local fallback resolver and an expected child. If the Codex sandbox cannot see OneDrive, run the resolver through an approved local execution path under the signed-in Windows profile. Refuse missing or multiple matches. Never use a local path copied from another computer.

### Reading Teams Markdown Status

- Resolve the exact canonical SharePoint record with the SharePoint/Teams connector or its site-and-drive-relative identity. When a local desktop read is needed, use `tools\sharepoint\Resolve-SharePointSyncedPath.ps1` with the canonical relative folder and expected filename, then read only the resolved file with `Get-Content -Raw -LiteralPath`. A listing, metadata response, search snippet, cached summary, or browser-readable link is not proof that the file text was read.
- A managed sandbox may read an existing local Teams-synced Markdown file when its ordinary file access permits it. The `CodexSandboxOffline` restriction applies to the PR messaging share and dispatcher operations; it is not a blanket prohibition on local synced-file reads. Do not infer local file access failure from the execution identity alone: verify the exact read result.
- If the local synced-file read returns access denied, the file is online-only, or authenticated download is required, stop that path and use an approved normal-user execution path under the signed-in `OfficeAssistLogin` profile. Verify `whoami` reports `OfficeAssist\OfficeAssistLogin` before accessing the file. Do not modify ACLs or credentials, grant sandbox access, or use an elevated sandbox as a substitute for normal-user execution.
- Do not open SharePoint or Teams in a browser or use browser sign-in to work around a content-read failure. Do not send signed download URLs to another tool. Connector metadata or `content: null` does not count as readable text; if neither the local synced copy nor the approved normal-user path can read the exact file, report the specific failure and do not proceed with dependent work.
- File-read permission does not authorize PR messaging-share or dispatcher access, production-queue changes, or other business actions. Those remain governed by their separate authorization and identity rules.

## Ownership Boundary

Doc Scan normally owns scanned invoice, receipt, and Statement intake, including:

- scan inspection/OCR,
- document splitting,
- invoice/receipt/statement identification,
- project/property folder routing,
- saving or copying the invoice file into Teams/project folders,
- scan log entries,
- Lowes Statement extraction,
- creating the structured packet.

Other packet handoff sources are out of scope unless Wes separately approves and documents them.

Email Monitor or OfficeAssist may route contractor/vendor invoice emails under Create Vendor Invoice. In that workflow, the routing workflow owns mailbox monitoring and source-email preservation, while Invoice Entry owns reading the routed source material, creating the structured invoice packet, and performing authorized invoice-entry work. Email Monitor's Email Delivery mode owns every outbound email send.

Invoice Entry may fetch one exact Outlook message for source reading only when the handoff supplies that message's exact ID and mailbox identity. It must not search, scan, triage, monitor, move, mark, draft, reply to, or send mailbox messages.

This skill owns:

- receiving the structured packet,
- creating a structured invoice packet from routed vendor invoice email source material when Create Vendor Invoice applies,
- processing Time Card handoffs from Email Monitor under Time Card,
- resolving the exact live project-management workbook,
- checking workbook records for duplicates,
- allocating extracted statement lines by project and worksheet/table when approved,
- deciding final spreadsheet row placement,
- inserting invoice, receipt, or approved statement-line records into approved project-spreadsheet expense areas,
- preparing complete outbound email packages for free-text invoice verification, Wes approval review, Time Card verification, and post-approval status notices,
- handing each authorized outbound email package to Email Monitor's Email Delivery mode,
- preserving workbook formulas, formatting, selectors, tables, and links,
- validating totals and downstream links,
- uploading the verified workbook back to Teams/SharePoint when authorized,
- evaluating each validated payable invoice for the exact QuickBooks company file and preparing a duplicate-safe handoff to the `Quickbooks` Project Room,
- insertion notes and review questions.

This skill does not own:

- scan inspection/OCR,
- document splitting,
- invoice/receipt/statement identification,
- project/property folder routing,
- saving or copying invoice files into Teams/project folders,
- scan log entries,
- statement-line extraction from PDFs,
- mailbox scanning or Time Card email detection,
- template redesign or worksheet-mode rollout,
- sending email directly, operating Outlook or another mailbox for delivery, invoice approval, payment, accounting entries, vendor communication outside the authorized Email Monitor delivery handoffs, or legal/financial decision-making.

## Outbound Email Boundary

Invoice Entry must not send email directly. Do not use an Outlook connector, local Outlook, or Outlook Web to draft, reply, forward, send, move, mark, or otherwise alter email from this Project Room. The exact-message source-reading exception in the ownership boundary does not authorize delivery or mailbox monitoring.

When an Invoice Entry rule authorizes an email:

1. Prepare the final delivery package inside Invoice Entry: sender, To, CC/BCC, subject, plain-text body, absolute attachment paths, authorization basis, and any stricter workflow restrictions. Before creating the central record, require one top-level `authorization` object containing nonblank `authorized_by`, the exact authorized `instruction`, explicit `scope`, a matching `evidence_reference`, and Boolean `business_action_authorized`. The referenced immutable evidence must name the same actual authorizer and support the exact delivery; a standing rule citation must identify its canonical path and section. Do not create or notify an incomplete package, and do not add or broaden authorization merely to satisfy validation.
2. Create one durable Email Delivery request for the existing Email Monitor task `01a03956-fe55-7f62-9c0a-17c18f763320` on OFFICEASSIST through the canonical manager. Reconcile existing IDs before creation. Include the verified package reference, its separate hash, `dispatch_id`, `delivery_request_id`, `originating_project_room`, `originating_task_thread_id`, `callback_project_room` and `callback_task_thread_id`. Both origin and callback are this Invoice Entry chat. For a child of an active intake use `ParentMessageId` and the parent's exact central `payload_hash` as `payload.parent_payload_hash`. Read the saved request back. Preserve any spooled or uncertain handoff without recreating it.
3. Email Monitor's Email Delivery mode must use `C:\Codex\Wiki Files\skills\email-delivery\SKILL.md` for OfficeAssist sender safety, connector/local-Outlook handling, attachment validation, Sent Items verification, delivery logging, and failure reporting.
4. Do not mark the email sent until Email Monitor returns a verified OfficeAssist Sent Items result with the sent message id and timestamp.
5. Record the handoff and returned delivery result in the Invoice Entry packet or processing log. If delivery fails or cannot be verified, keep the Invoice Entry item held and report the blocker.

## Concise Handoff Contract

Direct handoff messages are activation pointers, not durable processing histories. A normal Doc Scan or Email Monitor handoff should contain only:

- one authoritative SharePoint item URL/ID or site-and-drive-relative path, exact Outlook message ID/link, or packet reference; a sender-local synced path may be included only as a nonportable hint;
- external attachment paths or a concise attachment-access blocker when applicable;
- a short vendor, project, statement, or Time Card summary;
- the requested Invoice Entry operation; and
- any source-specific warning that is not already governed by the Invoice Entry skill.

Do not repeat the full Invoice Entry standing rules, safety limits, mode instructions, full email body, complete prior-thread history, or completed-delivery narrative in a routine handoff. Invoice Entry must read its canonical skill, Teams `Operational Records/work-status.md`, and the referenced packet or source record instead.

When the handoff supplies only an Outlook reference, fetch only that exact message when its full body is required. Do not broaden the operation into a mailbox search. Preserve the exact message ID/link and concise extracted facts in the packet or source inventory; do not copy the full body into repeated task messages.

If a concise handoff lacks enough information to identify or access the authoritative source, report the missing pointer or blocker. Do not ask the routing workflow to resend all standing instructions.

## Durable Dispatch Intake

For Email Monitor and Jean cross-Project-Room dispatches, the durable queue record is the authoritative handoff and a task message is only a wake-up signal.

### OFFICEASSIST intake from Email Monitor

After the two-room rollout is verified, follow `C:\Codex\Wiki Files\tools\pr-messaging\release\recipient-operations.md` in the existing Invoice Entry chat `01a03956-fa4f-77c1-9ab7-f709e5f1174e` with the guarded execution path below. Review one independent Email Monitor request, decision or result at startup, after each completion or deferral and before going idle. Respect direct work, pauses and read-only limits. Do not interrupt a healthy action or start a recurring check. A later arrival waits for the next authorized turn.

For this pair, `ReviewPickup`, exact `Get` and `AcceptPickup` take precedence over ordinary `Accept` and direct notification instructions in this skill. Verify the actual source and authorization, original dispatch, invoice or period, related requests, existing Teams records and prior effects. Never use a legacy action to bypass a protected item or failed check. Reconcile prior attempts or receipts individually. Other rooms retain their existing intake rules unless the separate Doc Scan rollout below applies. Keep dispatcher scheduling off and preserve active holds and previous retirements. No wake-up, replay or separate task message.

After verifying one receipt, use `StartProcessing` and the established workflow. Record a real obstacle and its owner, then continue independent work. For a required email, keep a healthy parent `Processing` and use an ordinary `Update` plus the Teams packet to record the child ID, Email Monitor as owner of the send, and the next check. Exclude that waiting parent from ordinary work selection. Do not defer the parent merely because its child is waiting for pickup. Check the existing child on later turns without issuing a second request.

For a returned `result`, verify the parent delivery request, immutable reference, delivery request ID, recorded outcome and actual Sent Items evidence where applicable. Reconcile the packet and resume the original intake only to the extent authorized. Preserve a delivery blocker or uncertain send. Never infer approval, send again, or create a reply to the result itself.

### OFFICEASSIST packets from Doc Scan

Only after the separately approved three-room rollout is verified, follow `tools\pr-messaging\release\doc-scan-pickup.md` for tracked `ReviewPacket` requests in this existing chat. At the same safe boundaries as Email Monitor pickup, use the guarded identity path below and `ReviewPickup -DocScanPickup` with fresh `-PriorEffects` from the packet, processing log, scanned-document action log and workbook evidence. Check accepted and processing work separately with `-Received`. This takes precedence over ordinary `Accept` and direct notification instructions. No fallback, wake-up, replay, polling or schedule change.

Verify the exact request, authority, processing split if linked, packet version, record count, SharePoint locators and actual SHA-256 hashes of both packet and filed document. For new intake use guarded `AcceptPickup -DocScanPickup` with the exact bindings and `-ExpectedScanReview` token. Verify the saved receipt before starting work. Keep duplicate, allocation, approval and workbook checks intact. A packet grants no new business authority. Preserve the source and next step for exceptions and continue independent work.

For a monitored packet, record the actual terminal outcome first. Return one `PacketResult` to Doc Scan linked to that exact request, with fresh message and dispatch IDs and the same Workflow ID in one `pr-workflow-v1` reference. Preserve whether any business action occurred. Never repeat an entry or send an email to satisfy a callback.

### Tracked timecard from Email Monitor

After coordinated installation in both OFFICEASSIST rooms, follow `tools\pr-messaging\release\workflow-tracking.md` for new intakes carrying `pr-workflow-v1`. Use the existing pickup and closure checks. Keep untracked records on their existing path. Never resubmit or rewrite them to add tracking.

1. Verify the intake, worker, period, source and invoice identity. Once accepted, IE owns completion. Keep the root `Processing` and retain its Workflow ID with the original source and exact child references in the existing Teams packet. Preserve each distinct source. Verify any link to an existing invoice before adding it.
2. Import `tools\pr-messaging\ProjectRoomWorkflow.psm1`. For each authorized draft or final Email Delivery request, append `New-PrWorkflowReference -MessageId $id -DispatchId $dispatch -ParentRecord $parent -WorkflowId $workflowId -RequireResult` to the existing evidence references. Use fresh IDs for a new action. The first draft's parent is the intake. The approved final's parent is the verified decision. Set `ParentMessageId` and `payload.parent_payload_hash` from the fresh parent. Retain all package, delivery, callback and authorization checks. Never reuse the Workflow ID as `transaction_id`.
3. Reconcile the exact delivery and callback, including recipients, Sent Items, version and actual attachment hashes. Complete the verified callback once. Only when Wes must decide on that delivered draft, use guarded `Update` on the processing root with `PR-WORKFLOW/1 WaitingForWes <draft-request-message-id>`, the actual owner task, current payload hash and exact `Get-LtVersion`. Record the wait once. Accuracy checks and drafts needing no response follow their own rules. Leave a normal wait visibly unfinished and continue independent work.
4. For a linked decision verify Wes's actual reply, exact draft request, current packet, version, recipients and permitted scope again. Follow existing worker-specific approval, correction, denial and delivery rules. A stale or ambiguous reply protects only the affected work. A new authorized revision needs its own request, result and any required decision. A link alone never authorizes email, posting or payment.
5. After the last required result, independently verify and reconcile business evidence and any remaining dependencies. Finish the decision before closing the intake, recording the actual outcome. Keep unresolved work visible to the run closure helper. Never treat a verified send as proof of filing, posting or payment.

### Required Messaging Identity And Immediate Acceptance

Use the observed command invocation below first for every read or write to the central PR-messaging share, including queue inspection, exact-record retrieval, acceptance receipts, status updates, and terminal results. It must verify `OfficeAssist\OfficeAssistLogin` on `OFFICEASSIST` and successfully retrieve the intended record through the canonical manager. Identity alone does not prove share access.

#### Select And Verify The Execution Path

- The verified tool is `tools.exec_command` called through `functions.exec`, with **`shell: "powershell"`, `workdir: "C:\\Codex\\Wiki Files"`, `login: false`, and `sandbox_permissions: "require_escalated"`**. A successful canonical `Get` under these exact settings verified `OfficeAssist\OfficeAssistLogin` on `OFFICEASSIST`. Request this supported execution setting first; do not begin messaging calls with omitted/default `sandbox_permissions` or `use_default`. The setting requests execution outside the managed restriction; it does not by itself prove the Windows identity, administrator status, or share access.
- Put `$ErrorActionPreference = 'Stop'`, `whoami.exe`, the machine check, and the canonical manager operation in the same invocation. Throw before calling the manager if either identity or machine differs. For a write, first retrieve and validate the exact current record read-only through the same settings, then retain the guard in the authorized write invocation. Existing hash, destination, authorization, receipt, state, duplicate, and action-ownership requirements still apply.
- Use this reusable read pattern, substituting only the actual message ID supplied by the authorized request; validate the returned record against its expected immutable hash and destination before any subsequent action:

```javascript
const result = await tools.exec_command({
  shell: "powershell",
  workdir: "C:\\Codex\\Wiki Files",
  login: false,
  sandbox_permissions: "require_escalated",
  justification: "Verify OfficeAssistLogin and OFFICEASSIST, then retrieve the exact authorized central record read-only.",
  cmd: String.raw`$ErrorActionPreference = 'Stop'
$identity = (& whoami.exe).Trim()
$machine = $env:COMPUTERNAME
if ($identity -ine 'OfficeAssist\OfficeAssistLogin' -or $machine -ine 'OFFICEASSIST') {
    throw "Messaging context mismatch: $identity / $machine"
}
Write-Output "IDENTITY=$identity MACHINE=$machine"
& 'C:\Codex\Wiki Files\tools\pr-messaging\Manage-ProjectRoomMessage.ps1' -Action Get -QueuePath '\\WES-VIDEOEDITOR\BYH-PRMessaging$' -MessageId '<exact-message-id>'`,
  yield_time_ms: 10000,
  max_output_tokens: 6000
});
text(result);
```

- A successful `whoami`/machine check proves the execution context only. Require the actual canonical manager result to establish record/share access. A restricted-context failure, Access Denied, or a generic host-unavailable message from another context is not proof of a messaging-host outage. Do not repeat queue reads in the restricted context or wait for Wes to restate this path.
- If `require_escalated` is absent, rejected, or denied, report the exact missing tool option, approval-review refusal, or execution denial as an environment-access blocker. If the guarded manager call fails under the verified settings, report its exact error and identity/machine/settings; distinguish permission, authentication, record-not-found, and connectivity evidence. Do not call the host unavailable from identity alone or a restricted-context failure. Do not change ACLs/credentials, grant the sandbox access, use a browser, or substitute another machine/account.

The managed `CodexSandboxOffline` identity is not the messaging identity. Use the guarded `require_escalated` invocation above for central messaging. Its availability and actual manager result control access reporting; a failed restricted call does not establish missing business authorization, missing records, or host outage. If the documented invocation is blocked, preserve the record and report the specific environment-access blocker without creating another dispatch.

An authorized, valid, nonterminal record addressed to this exact registered task is sufficient authority to accept its intake. Once it is found, retrieve it through the canonical manager, verify the exact message ID, dispatch ID, destination task/machine, payload hash, authorization fields, state, and receipts, and write the required `Accept` receipt before substantive work. Do this without waiting for the user to repeat the dispatch ID, ask why it is queued, or say “go” again. A wake-up notification prompts the check but is not required proof of delivery; startup queue inspection is also an independent trigger. Acceptance authorizes intake only: continue through the authorized workflow while preserving all separate downstream approval, email, filing, workbook, QuickBooks, payment, and other business-action gates.

Treat any later user turn that names an open dispatch or asks why it remains queued, unaccepted, or unfinished as a continuation trigger—not as discussion-only—unless that turn explicitly limits the work to read-only diagnosis or says not to change queue state. Before replying, reconcile that exact central record and perform its next authorized state transition and workflow step; do not answer only with an explanation when the record is actionable. Acknowledgment, criticism, correction, “yes,” or “go” does not replace identity verification or record validation, but must not be required again when the already-verified record and authorization remain valid. If the approved execution path is unavailable, report the exact missing capability or denial and preserve the record; never substitute sandbox queue access, claim that a sandbox failure proves the approved path unavailable, or imply that stronger wording can create an unavailable execution path.

Do not require the wake-up to originate from the source task or treat the dispatcher, Jean, Email Monitor, or another relaying task as the authorization source. Retrieve the exact same-ID central record and validate its immutable source Project Room/task, destination Project Room/task/machine, payload hash, and recorded authorization. When those checks pass and the request is in scope, write `Accept` even though a different task delivered the wake-up. Queue presence authorizes intake only and never bypasses a separate approval, payment, filing, workbook, vendor-contact, email-delivery, or other business-action gate.

An explicitly rescinded temporary instruction to avoid inspecting or processing the production queue must not continue to block later turns. After Wes supersedes or rescinds such a hold, apply the correction to the current operational task and future valid Invoice Entry dispatches. A verified same-ID central record with the required authorization fields is sufficient authority to inspect and accept its in-scope intake; do not require Wes to repeat a separate dispatch-specific approval unless the requested downstream business action is independently reserved for Wes by this skill. This rule does not revive a completed or rejected record, permit duplicate processing, or bypass any downstream business-action gate.

- Queue location: `\\WES-VIDEOEDITOR\BYH-PRMessaging$\records`.
- Queue tool: `C:\Codex\Wiki Files\tools\pr-messaging\Manage-ProjectRoomMessage.ps1`.
- Protocol: `C:\Codex\Wiki Files\Project Rooms\Email Monitor\working\dispatch-queue-spec.md`.

Use `scripts\Get-InvoiceEntryQueueDrain.ps1` to inspect the exact task queue without changing record state. The helper is a queue-ordering aid, not a substitute for validating each authoritative record through the canonical queue tool.

At every Invoice Entry startup and whenever a new dispatch is received:

1. Inspect nonterminal queue records whose destination task ID is `01a03956-fa4f-77c1-9ab7-f709e5f1174e` and destination machine is `OFFICEASSIST`.
2. For a newly received dispatch, validate the same-ID record and write its durable receipt first using the applicable intake procedure. An ordinary notification slot can clear after verified acceptance. Permanent holds remain in place. Acceptance proves intake only.
3. Finish new actionable requests end to end before revisiting older broken or blocked work. Do not interrupt a healthy active request merely because another arrives. Use creation time and message ID within the new-work and recovery classes; age alone does not establish a blocker.
4. Deduplicate the trigger, write `StartProcessing`, perform all authorized steps including downstream handoffs and verified callbacks, and record one valid terminal action. Acceptance, a PDF, or a queued delivery alone is not completion. If a concrete blocker prevents continuation, record its reason and responsible owner, then handle other new actionable requests without asking Wes to repeat existing authorization.
5. Review older records for genuine dependencies, same-source/invoice/period corrections, superseding versions, and duplicate or uncertain-action risks. Reconcile related evidence before taking the dependent action. Unrelated older work must not gate new output. Never repeat a verified external action or bypass an uncertain submission.
6. Inspect the queue with `Get-InvoiceEntryQueueDrain.ps1 -TriggerMessageId <id>`. Older/aged lists are advisory. After actual dependency and duplicate review, rerun with `-DependenciesReviewed`, passing each unresolved dependency with `-BlockingMessageId`. Recheck before output. `external_output_allowed` covers queue-order readiness only, not integrity, authorization, approval, or business-action permission. Never assert review without performing it.
7. Revisit older broken or blocked work when no new actionable request is waiting, unless it is a genuine prerequisite of the active request. Reconcile evidence before recovery; do not replay terminal work, reset attempts, or edit immutable records. Keep unresolved blockers visible instead of claiming backlog completion.
8. If the same accepted or completed dispatch is received again, return its existing status without repeating work or external actions.

Treat records at least 60 minutes old as aged queue records for visibility, not automatic priority. The startup check surfaces them; recovery waits until new actionable work is completed or concretely blocked. Do not create or revive a separate recurring monitor merely to duplicate this check; a new scheduled monitor requires its own explicit authorization.

Queue presence authorizes intake only. It does not authorize approval, payment, filing, workbook posting, vendor contact, email delivery, or another gated action. A malformed, conflicting, or inaccessible record must be blocked; wrong-room work must be rejected with the same dispatch ID and a concise reason.

### Availability-Only Financial Notices

An automated or outside-party email that only says a bank, lender, credit-card issuer, utility, or other provider has made a statement or document available online is not an invoice, Statement packet, or actionable Invoice Entry source when all of these are true:

- the actual invoice, statement, receipt, or other financial document is not attached or otherwise supplied;
- the routed source supplies no payable amount, balance, minimum due, due date, transaction detail, or other facts requiring Invoice Entry processing;
- Wes did not explicitly instruct Invoice Entry to retrieve the document or take another specific action; and
- accessing an account or portal would be required to obtain the missing document.

Do not create a transaction packet, missing-document blocker, payable, follow-up request, or `Needs Wes` item from an availability-only notice. For a verified central record already addressed to Invoice Entry, deduplicate repeated copies, write the required `Accepted` and `Processing` lifecycle events, then use `Complete` with a result of `No Processing Required - Availability Notice Only`. The terminal result must state that no document was supplied and no account access, financial action, or business action occurred. The central result is sufficient routine audit evidence; do not add transaction-specific Teams records merely to record the ignored notice.

At startup or during an authorized queue cleanup, apply this classification to unresolved Invoice Entry records that clearly satisfy every criterion above and close them individually without portal access. Preserve existing terminal history; use only the canonical correction or administrative lifecycle when a previously terminal record must be reclassified. Do not apply this rule to an attached or supplied financial document, a Time Card, an email containing actionable financial facts, an explicit retrieval instruction, or any record whose classification is uncertain.

## QuickBooks Routing

Every received document that is a validated payable invoice must be evaluated for routing to the exact `Quickbooks` Project Room, task `01a05967-9a05-7081-a62e-616b2d8e61fd`, on `WES-VIDEOEDITOR`. This is a standing routing requirement after source validation and duplicate classification; it does not authorize Invoice Entry to operate QuickBooks itself. Do not use the retired destination name `Quickbooks Invoice`.

Before creating the immutable `Quickbooks` handoff:

1. Confirm the source represents one actual payable invoice rather than a draft, estimate, statement, receipt, payment confirmation, duplicate, superseded presentation, denied item, or other non-payable evidence.
2. Determine the exact QuickBooks company file from authoritative entity, bill-to, contract, property-ownership, or accounting evidence. A property address, mailbox, source folder, or vendor name alone is not proof of the company file.
3. Resolve the exact vendor identity, invoice number, invoice date, amount, due date or terms when required, and the supported account/item, customer/project/job, class, location, tax, and line-allocation mappings required by the destination workflow.
4. If the company file or another required accounting mapping is missing or conflicting, retain the invoice as `Needs Wes - QuickBooks Company Or Mapping` and state the exact decision required. Do not route an incomplete or guessed handoff.
5. Deduplicate the handoff by source invoice identity and prior Invoice Entry/QuickBooks results. Require `Quickbooks` to perform a live duplicate search, save no more than one bill only when absent, and return a complete saved-bill read-back with the QuickBooks transaction ID when available.
6. Preserve the invoice's actual approval and payment states. Routing or bill entry does not approve the invoice, authorize payment, prove payment, or create paid status.

Project-related invoices have two independent destinations. They must continue through the applicable project-management spreadsheet workflow in addition to QuickBooks routing. QuickBooks entry does not replace project-cost recording, and project-spreadsheet insertion does not replace QuickBooks routing. Each destination keeps its own duplicate, authority, validation, and read-back requirements. If the project or worksheet is unresolved, hold that spreadsheet action without suppressing an otherwise complete QuickBooks handoff; if the responsible entity or QuickBooks company file is unresolved, hold the QuickBooks handoff without inventing a company.

### Approved Invoice Completion Contract

- Wes's approval of a project-related invoice is standing authorization and an instruction to complete the supported non-payment downstream workflow. Without another `go`, Invoice Entry must finalize and file the approved invoice, insert every supported project allocation into its proper authoritative SharePoint project workbook, validate and read back each inserted row, and create any otherwise-ready QuickBooks handoff required by this skill.
- Approval satisfies the workbook-posting authority gate. Do not reinterpret project-spreadsheet insertion as a separate Wes authorization after the invoice is approved. Workbook mapping, duplicate risk, missing required data, unavailable authoritative files, or an unsafe save may still block an individual allocation, but each blocker must identify the exact invoice, project, workbook, worksheet or missing mapping, and required resolution.
- Use the exact invoice ID plus project/allocation identity as the stable duplicate key. Amount-only matches are not duplicate proof. Reopen or reread the authoritative SharePoint workbook after saving and verify the exact row values and destination.
- An approved project-related invoice is not operationally complete while any supported allocation is unposted. Do not return `Completed` merely because the PDF was generated, approved, filed, archived, emailed, or routed to QuickBooks. Return `Completed` only when every supported allocation is verified present and every other required non-payment destination has either completed or returned its own valid terminal result.
- If one or more allocations cannot be posted, preserve successful verified insertions and return `Blocked` or `Needs Wes` with an itemized allocation result. Never silently record `workbook_posted: false`, omit the allocation, or convert a posting blocker into a completed workflow.
- Approval does not authorize payment, a payment transaction, paid status, or unsupported accounting judgment. Those remain separately gated even when filing, spreadsheet insertion, and supported QuickBooks routing proceed.
- At every startup and backup-monitor run, reconcile approved project-related invoices in durable Invoice Entry state against their authoritative project workbooks. Automatically resume any supported missing insertion under the existing approval; do not ask Wes to repeat approval. Report an itemized blocker only when the insertion cannot be completed safely. This backstop applies to Tim Fleming, Josh Kennedy, and other approved project-related invoices.

### Poyner Spruill Special Routing

- Treat validated Poyner Spruill payable invoices as project-related legal expenses for `20-HM - 115 Rosebrooks Dr`. Insert each bill once into that project's spreadsheet with work category `Legal Expenses` after the normal duplicate, rollback, save/reopen, and read-back controls.
- If the workbook has no approved `Legal Expenses` vendor worksheet, keep the bill in `Review!tblInvoiceReview`, set `Work category` and `Recommended worksheet` to `Legal Expenses`, leave `Destination Worksheet` blank, and use `Needs Review`. Do not invent or create a vendor worksheet from Invoice Entry; Template to Project owns that structure.
- The responsible entity and QuickBooks company are `Buy Your Home LLC`. The QuickBooks vendor is `Poyner Spruill LLP` (vendor ID `1389`), the intended customer/project/job is `115 Rosebrooks Dr`, and the expense category is `Legal Expenses`. Require the `Quickbooks` task to verify the exact displayed project and any other required mappings before one duplicate-safe save.
- File authoritative invoices and statements in the established synced folder `Property/20-HM-115 Rosebrooks Dr/Lawsuit/Billing`.
- Before naming a new file, inspect the current authoritative `Billing` folder and follow the naming convention established by comparable files there. If the existing names do not establish one clear convention for that document type, keep the proposed file held and ask Wes instead of inventing a new pattern.
- Statements and payment confirmations are reconciliation evidence only unless the document independently establishes a payable invoice. Filing a statement does not authorize creation of a QuickBooks bill.

## Task Health

Invoice Entry is enrolled in the shared Windows workflow-health supervisor owned by Email Monitor. Follow `C:\Codex\Wiki Files\Project Rooms\Invoice Entry\README.md` for Invoice Entry context controls, Teams `Operational Records/work-status.md` for current health fields, and `C:\Codex\Wiki Files\Project Rooms\Email Monitor\working\health-check-spec.md` for the shared supervisor contract. Do not copy the full supervisor implementation into this skill.

Activate Task Health when Wes requests it, when an authorized handoff reports an Invoice Entry context-health transition, or when observable performance degradation requires review. A Windows alert file alone does not invoke Codex; do not claim the mode ran unless the Invoice Entry task or an authorized coordinating task actually performed the review.

### Health Review Stage

- Keep detailed processing history in packet files, processing logs, or approved Teams locations instead of task messages.
- Keep exactly one active Invoice Entry operational task. Quiet health and backup checks must not add turns to it.
- Update Teams `Operational Records/work-status.md` after meaningful state changes and before a substantial run ends. Maintain the operation state and start time, current-work durability, delivery evidence, open packets and blockers, Git/working-file classification, recent timeout/stall/duplicate-action counts, explicit health-follow-up status, and any observable task-turn or context-compaction measurements with source and observation time.
- Treat more than 150 observable task turns or five observable context compactions as review triggers only. If exact counts are unavailable, record them as unavailable; do not invent metrics.
- The supervisor may recommend controlled rollover only when multiple measured signals support review. It must not create or archive a task, repeat an external action, move Git state, or change the operational queue.
- Actual rollover requires Wes's separate approval. Before rollover, confirm no ambiguous external operation is in flight and that current work, delivery evidence, open packets, blockers, and Git classification are durable and current.

### Approved Rollover Stage

- After approval, keep this Project Room and skill, create one concise replacement-task handoff from durable state, and verify the replacement can read the canonical sources and authorization boundaries.
- Inventory every hardcoded Invoice Entry task ID, direct-routing destination, callback dependency, and automation target. State the exact cross-PR or shared-file edits required and obtain explicit authorization where Project Room ownership rules require it.
- Update the authorized routing references to the verified replacement. Do not create a duplicate backup automation; the existing detached noon/4:00 PM backup cron remains separate.
- Archive the predecessor only after replacement verification and authorized routing updates. Record predecessor and replacement task IDs and reset task-health review counters for the replacement.
- Do not create another Project Room, skill, or Git branch. Maintain exactly one active Invoice Entry operational task.

## Create Vendor Invoice

Use Create Vendor Invoice when Email Monitor or OfficeAssist routes a contractor/vendor invoice email to Invoice Entry.

Trigger:

- A direct handoff message from Email Monitor or OfficeAssist says to process a routed vendor invoice.
- The routed source is an email saved under `C:\Codex\Wiki Files\Project Rooms\Invoice Entry\sources\email\`.
- The handoff may include invoice attachment paths, an Outlook message link, attachment-access blockers, vendor clues, project clues, and a short summary.

Invoice Entry responsibilities:

- Read the routed email source and any saved invoice attachments.
- If the routed email has an attached invoice, treat the attachment as the source invoice. Do not create a new invoice and do not send it back to the vendor for verification merely because it arrived by email.
- For attached-invoice emails, identify the vendor, project/property, invoice date, invoice number if available, amount, work category, and source traceability, then continue under the normal Invoice Entry rules.
- For attached-invoice emails, choose the correct active project-management workbook and worksheet, check duplicate risk, move or copy the invoice file to the correct Teams/SharePoint project folder when authorized, insert only when confidence and rules allow, validate the workbook, and record the result.
- If the routed email has no attached invoice and the invoice information exists only as free text, treat the email body as invoice source material, not as a finished invoice.
- For free-text invoice emails, create a formal invoice document from the email body and preserved source details.
- Every generated free-text invoice must have an invoice date and invoice number. If the source does not provide an invoice date, use the date Invoice Entry generates the draft and record that basis. If the source does not provide an invoice number, Invoice Entry must create one using the approved invoice-number pattern and record that it was generated by Invoice Entry.
- Use the polished Create Vendor Invoice PDF template for generated free-text invoices unless Wes requests a different invoice style. Template: `C:\Codex\Wiki Files\skills\invoice-entry\templates\create-vendor-invoice-polished-invoice-template.md`.
- For invoices Invoice Entry creates internally for an outside person or vendor, make that outside person or vendor the invoice issuer and visual identity. Show Buy Your Home as the customer. Never present Buy Your Home as the issuer of an invoice payable to the outside person.
- Generate this format with `C:\Codex\Wiki Files\skills\invoice-entry\scripts\create-outside-person-invoice.py` and structured JSON inputs so later verification and approval stages can be regenerated without changing invoice facts.
- Render and visually inspect the generated invoice PDF before attaching it to a review or vendor-verification email.
- Before handing off, filing, or replacing any generated free-text invoice PDF, run a Create Vendor Invoice preflight check: verify the PDF and packet show the current invoice date, invoice number, project/property, vendor, service period if applicable, amount, and status wording for the current stage. If the generator/template has hardcoded invoice number, date, or status text, update the generator/template first and regenerate the PDF before continuing.
- Prepare the generated formal invoice PDF and verification-request email package for the proper vendor when vendor identity, vendor email address, project/property, and source evidence are clear. This verification request has standing approval and does not require separate Wes review before the Email Monitor handoff. Set To to the vendor and CC `WesWill@BuyYourHomeLLC.com` and `Jenny@BuyYourHomeLLC.com`, then hand the package to Email Monitor's Email Delivery mode.
- Use the draft as the correction mechanism. A correctable ambiguity in dates, hours, quantity, or another invoice fact does not by itself justify holding the draft when the source supports one reasonable working interpretation. Show that interpretation and the exact ambiguity prominently in the draft and delivery body, send the draft to the payee with Wes and Jenny copied, and ask for corrections by exception. The ambiguity still blocks vendor-verified, approval, filing, posting, payment, and paid status until corrected or accepted through the applicable review rule.
- Missing payee identity or delivery contact remains a delivery blocker because Invoice Entry may not guess or misroute an invoice. Prepare the supported draft facts, record the missing contact, and obtain the payee's identity/email before the Email Delivery handoff.
- Distinguish the worker from the invoice issuer/payee. When the authoritative source or Wes states that one person's labor is billed through another vendor or contractor, keep that vendor/contractor as the invoice issuer and payee, identify the actual worker on the applicable line items, and send the correction-review draft to the issuer/payee. Do not create a separate invoice or require a separate delivery contact for the worker unless the source says the worker bills independently.
- Every project-related Create Vendor Invoice email subject must include the property address. Vendor-verification subjects should also identify the vendor and invoice purpose or service period, such as `908 Pond St - Tim Fleming Pond Hours Invoice - Verification Requested`.
- Do not include or forward the routed free-text source email in the vendor delivery package. Preserve it in the project room for traceability; the Email Monitor handoff may include only the polished generated invoice and the verification request.
- Sign Create Vendor Invoice vendor verification emails as `Jean Wright`.
- Treat vendor verification as confirmation that the generated invoice facts are accurate, not approval to pay, approval to file, or approval to insert into a project spreadsheet.
- After the vendor verifies a generated free-text invoice, prepare the verified invoice package for Wes's approval/payment review with Jenny copied and hand it to Email Monitor's Email Delivery mode. Include the property address, vendor, invoice date, invoice number, service period if applicable, amount, generated invoice PDF, vendor confirmation evidence, and any unresolved spreadsheet-placement issue.
- Use the exact subject pattern `Invoice Approval - <Vendor Name>` for every invoice package sent to Wes for approval. This approval-stage pattern is the exception to the property-address subject rule. Do not add property addresses, `Wes Approval Requested`, project names, amounts, service periods, or other variable suffixes. Example: `Invoice Approval - Tim Fleming`.
- Do not copy a verified free-text invoice to Teams/project folders, insert it into a project spreadsheet, mark it posted, or treat it as complete until Wes approves it by email.
- Until Wes approves by email, keep the generated and vendor-verified invoice in the Invoice Entry working files with status `Verified - Awaiting Wes Approval`.
- After Wes approves a verified free-text invoice by email, prepare an updated-status email package for the vendor, Wes, and Jenny unless Wes gives a different recipient list for that invoice, then hand it to Email Monitor's Email Delivery mode. The subject must include the property address and the body must identify the status as approved by Wes, the vendor, invoice date, invoice number, service period if applicable, amount, Teams/project-folder filing path once filed, spreadsheet insertion status, and any insertion blocker.
- Every invoice approved by Wes must result in one Sent Items-verified approved-invoice email to `WesWill@BuyYourHomeLLC.com` with the exact approved PDF attached. A verified vendor/status delivery that includes Wes and the exact approved PDF satisfies this rule; otherwise prepare a separate Wes-only package through Email Monitor's Email Delivery mode. A restriction against contacting the vendor does not suppress the required Wes copy. Filing, workbook posting, an unsent Outlook draft, or approval evidence alone is not delivery. Deduplicate by invoice number, approved PDF identity, recipient, and delivery request before sending so the rule never causes a second Wes copy.
- Every final Tim Fleming or Josh Kennedy Time Card invoice approved by Wes must be delivered through Email Monitor to both `WesWill@BuyYourHomeLLC.com` and `Jenny@BuyYourHomeLLC.com` with the exact approved PDF attached. A single Sent Items-verified approved-status delivery containing both recipients and the exact PDF satisfies this requirement; otherwise prepare one duplicate-safe supplemental package for the missing recipient. Jenny's receipt, review, or response does not constitute invoice approval, payment approval, or paid status; Wes remains the sole final approver.
- Record routing decisions, workbook edits, duplicate checks, validation results, and unresolved questions in the Invoice Entry project room.

Safety limits:

- Do not approve invoices.
- Do not pay invoices.
- Do not contact vendors or send email directly. Invoice Entry may prepare only the authorized Create Vendor Invoice and Time Card email packages described here and must route every send through Email Monitor's Email Delivery mode.
- Do not request delivery of a vendor verification email when the routed email already includes an attached invoice.
- Do not request delivery when the proper vendor email address is unclear, the free-text source evidence is insufficient, the invoice appears misrouted, or the message would imply approval, payment, or acceptance of the invoice.
- Do not guess the project, vendor, amount, invoice number, or destination worksheet when evidence is unclear.
- If the routed email lacks required fields or the attachment cannot be accessed, preserve the source link and report the blocker.
- If duplicate risk is found, stop before insertion and report the risk.
- If the invoice appears to be a statement with multiple project lines, handle it under Statement rules instead of treating it as one vendor invoice.

Completion:

- Preserve the routed email source and any invoice attachments as durable source material.
- For attached-invoice emails, keep enough traceability to link the workbook entry back to the email, attachment, and handoff.
- For free-text invoice emails, preserve the routed email, generated invoice, Email Monitor delivery handoff, verified sent-email evidence, copied recipients, and vendor response before final filing or spreadsheet insertion.
- For free-text invoice emails, preserve Wes's approval email before final Teams filing or spreadsheet insertion.
- For free-text invoice emails, record vendor verification, Wes approval, payment-review notice, Teams filing, spreadsheet insertion, and updated-status email as separate logged events.
- Record the vendor verification email result for free-text invoices, including whether it was sent, held, blocked, or needs Wes review.
- Report completed entries, held items, duplicate risks, filing results, and any open review questions.

## Time Card

### Josh Delivery Address

Send email intended for Josh Kennedy only to `IRAManager@SellYourHomeRaleigh.com`. This restriction applies to To, CC, and BCC on drafts, corrections, verification requests, final invoices, status notices, and other correspondence. Never use `profcyber0077@gmail.com` or another address to deliver to Josh. The Gmail address printed as the Josh Kennedy LLC invoice contact is document content only, not delivery authority. Preserve the otherwise-required Wes and Jenny copies.

If an unsent immutable package specifies a different Josh recipient, hold that package as history and issue a new linked version with the IRA Manager recipient and a new payload hash. Do not edit or silently substitute recipients in the held package. Reconcile prior submission and Sent Items evidence before issuing the corrected delivery; a potentially sent package remains ambiguous until resolved.

Use Time Card when either:

- Email Monitor sends a direct handoff for an email with subject or body wording that resembles `Time Card`, `time sheet`, `timesheet`, or similar time-reporting language; or
- Manager sends a versioned structured Time Card packet after Wes requests draft/final processing or otherwise authorizes Invoice Entry processing.

Email Monitor remains the only supported email/mailbox intake and outbound-delivery path. Manager packets are structured ledger handoffs, not email handoffs and not authority for Invoice Entry to inspect a mailbox.

Trigger:

- Email Monitor detects and routes the Time Card or timesheet email.
- The routed source email is preserved under `C:\Codex\Wiki Files\Project Rooms\Invoice Entry\sources\email\`.
- The handoff includes the routed source path, sender, received time, subject, attachment paths or attachment blockers, and any project/vendor/person clues.
- Or Manager sends a direct handoff containing a packet that satisfies `working\invoice-packet-schema.md#manager-time-card-packets` and cites the authorizing Wes instruction.
- Invoice Entry must not scan inboxes, search for Time Card emails, or start this workflow from raw mailbox access on its own.

Manager packet receiver:

1. Return `accepted` with the same dispatch id before substantive processing when the request is within Invoice Entry scope. Finish with `done`, `blocked`, `needs Wes`, or `rejected as wrong room`, preserving that dispatch id.
2. Validate the dispatch id, positive packet version, worker, semimonthly period, requested operation, canonical Manager entry ids, active-line details, period total, source references, correction relationships, and missing/disputed fields against `working\invoice-packet-schema.md`.
3. Deduplicate on the combined identity of dispatch id, packet version, canonical Manager entry id, and semimonthly period. An unchanged packet is one intake, even if the handoff is repeated.
4. Treat a higher packet version as a correction candidate, preserve the prior version as history, apply explicit superseded/cancelled relationships, and recalculate the active-line total. Do not count `Superseded` or `Cancelled` lines.
5. Compare Manager's stated period total with the sum of active accepted lines. Hold the affected packet if the totals disagree, a canonical entry identity is missing, correction lineage is ambiguous, or the packet would overlap an existing Email Monitor-derived line without source-supported reconciliation.
6. Preserve Manager canonical entry ids in Invoice Entry's semimonthly source record so later corrections update the same line rather than create a new payable obligation.
7. Manager owns the source time ledger, source traceability, clarification, display, correction history, active-line totals, and packet production. Invoice Entry owns semimonthly accumulation, rates and amounts, invoice numbering, draft/final invoice generation, correction review, Wes approval, filing, allocation, and spreadsheet insertion.
8. A Manager packet never authorizes a rate, amount, invoice number, approval, filing destination, workbook entry, email, payment, or external action unless Invoice Entry previously returned that value or Wes separately authorized the action under Invoice Entry rules. No supplied packet means no invoice-generation action.

Semimonthly accumulation:

1. Each accepted Time Card email or validated Manager packet updates the accumulated, source-traceable record for that worker's authorized billing period. Josh's periods are semimonthly: the 1st through the 15th and the 16th through the last calendar day. Tim Fleming is paid weekly; the current established Tim week runs Monday through Saturday. Do not put Tim on Josh's semimonthly cycle. The accumulated record is the source of truth; a generated PDF is a replaceable output, not the editable source.
2. Split actual time by project and BackOffice destination inside one invoice for the worker-specific period.
3. Generate one payable `INVOICE` for the complete worker-specific period. The invoice both requests payment and shows the project/BackOffice allocation; do not generate separate payable invoices per destination unless Wes expressly directs a supported exception.
4. For Josh Kennedy, identify the issuer as `Josh Kennedy LLC`, show `profcyber0077@gmail.com` as the invoice contact, and show Buy Your Home as the customer even when Time Card source emails arrive from `IRAManager@SellYourHomeRaleigh.com`.
5. Calculate Josh's fixed semimonthly invoice amount by dividing his authorized annual compensation by `24`, then allocate that complete amount proportionally across all accepted time in the period. The current authorized annual basis is `$65,000.00`, so each semimonthly invoice is `$2,708.33`; this supersedes accumulating `$1,250.00` weekly amounts or carrying forward the prior `$2,500.00` invoice total. The line and destination allocations must reconcile exactly to the single invoice total.
6. After each meaningful time update, regenerate the draft invoice and route it through Email Monitor's Email Delivery workflow to the worker/payee, copying `WesWill@BuyYourHomeLLC.com` and `Jenny@BuyYourHomeLLC.com`, unless a worker-specific rule or Wes's exact recipient restriction says otherwise. Preserve that restriction exactly and do not add omitted recipients. The draft is the correction mechanism: show any reasonable working interpretation of correctable source wording, identify the uncertainty in the PDF and email, and state that no reply is needed when the time, project allocation, and totals are correct; the sender should reply only when a correction is needed. Do not hold a draft merely because a correctable time detail may change. A previously held correctable interval must not suppress later drafts: carry it under the most reasonable source-supported working allocation, label that interpretation in the PDF and delivery body, and reconcile any correction in place without creating another line. When a later correction changes any displayed time, project, allocation, description, or total, regenerate and redistribute the corrected draft to the authorized recipients, even if an earlier version was already delivered. The corrected delivery supersedes the earlier presentation for review but does not itself approve or finalize the invoice. If the worker/payee identity or delivery address is missing, prepare and preserve the source-supported draft facts but do not guess a recipient; request the missing contact before worker delivery. Tim Fleming is the worker-specific exception in rule 7 and must not receive Time Card emails.
7. Tim Fleming has a specific internal update-and-review rule. Incorporate every meaningful Tim time update into the current weekly accumulated record, regenerate the draft, and send that refreshed version through Email Monitor only to `WesWill@BuyYourHomeLLC.com` and `Jenny@BuyYourHomeLLC.com`, exactly once for that version. Tim must not appear in To, CC, or BCC on a Tim Time Card draft, approval request, correction, approved-invoice delivery, or status email. Do not wait for the pay period to close before sending an updated draft. Label an open-period request as accuracy review rather than payment approval. A response from Wes that contains no correction confirms the current draft version as factually correct. A response from Wes containing a correction authorizes applying that correction to the accumulated record and requires another refreshed draft to Wes and Jenny only. Jenny is included for visibility and recordkeeping; her response does not constitute accuracy confirmation or payment approval. An accuracy-review response never authorizes payment, filing, posting, finalization, or paid status.
8. An invoice cannot become final before its worker-specific billing period closes. Josh's semimonthly periods close on the 15th or last calendar day; Tim's current weekly period closes on Saturday. After the close, send the final Tim draft to Wes for explicit approval with Jenny copied. Only Wes may approve Tim's closed-period invoice for filing, posting, or payment eligibility. Do not infer that approval from an earlier accuracy-review response.
9. When Wes asks to see, review, or receive drafts for all Tim periods that are not approved, reconcile the complete accepted Tim period inventory before responding. Classify every period as `Approved`, `Closed - Awaiting Wes Approval`, or `Open - Not Yet Eligible For Approval`; exclude approved periods from the approval package and show the current open period separately for visibility. A request from Wes for those drafts authorizes delivery of the current closed-period drafts to Wes with Jenny copied, but it is not approval of any invoice and does not authorize payment, filing, posting, finalization, or paid status. Do not require another `go` after the inventory is reconciled.
10. For every closed Tim period without Wes approval, prepare the latest complete weekly draft and route it through Email Monitor to `WesWill@BuyYourHomeLLC.com` with `Jenny@BuyYourHomeLLC.com` copied, under the exact subject `Time Card Approval - Tim Fleming`. Tim must not receive or be copied on the approval request. A single approval-review email may contain multiple closed periods when each attachment and its period, hours, and amount are clearly identified. Do not include an open period in that approval email, do not resend an already delivered unchanged approval package, and do not omit a closed unapproved period merely because the current open-period draft also exists.
11. Before notifying Email Monitor, materialize the complete immutable Email Delivery package in the authoritative Teams operational packet folder. Include the unique delivery request ID, origin and callback identities, exact sender and recipients, subject, plain-text body, attachment paths and hashes, restrictions, and payload hash. Include the same complete top-level authorization object required by the Outbound Email Boundary: nonblank `authorized_by`, exact authorized `instruction`, explicit `scope`, matching `evidence_reference`, and Boolean `business_action_authorized`, backed by immutable evidence naming the same authorizer. Validate those fields and their evidence before creating the central record. Verify the saved Teams file by read-back, then hand Email Monitor both the canonical SharePoint identity and the current-machine resolved path; task-message text alone is not the delivery package. Invoice Entry retains ownership through the callback: monitor until OfficeAssist Sent Items verification or an exact blocker, resolve any safe recoverable pre-submission package or pointer defect by issuing a new linked immutable version when the earlier record was already created, resume without asking Wes to repeat valid authorization, and update Teams `work-status.md` with the terminal delivery result. Never modify or retry an immutable record that failed package validation; preserve it as history and link the corrected successor.

- When another Time Card email or validated Manager packet arrives for the same worker and billing period, reconcile it against the existing period record, add only new active lines, update explicit corrections in place, and retain the same invoice number.
- Generate Time Card invoices with `C:\Codex\Wiki Files\skills\invoice-entry\scripts\create-project-cost-allocation-report.py`; despite the retained compatibility filename, its output is an invoice and must not use `Project Cost Allocation Report` as a document title or payable identity.
- For both Tim Fleming and Josh Kennedy, invoice line descriptions must state only the supported work performed and relevant project context. Omit time-reporting and administrative commentary such as `no break taken`, `source`, references to source emails, repeated `hours` quantities, and `without start or end times`. Put dates, hours/quantities, rates, and amounts in their designated fields. Preserve original wording, breaks, source references, and missing-time details in internal supporting records; do not delete evidence or change calculations. If work detail is absent, do not invent a task. Keep any material unresolved interpretation visible in the appropriate review note or delivery body, outside the work description. Apply this to new and revised drafts and final invoices, and check the rendered description column before delivery. Description-only cleanup preserves invoice identity and approval when dates, accepted time, allocations, rates, and totals are unchanged; it does not authorize a duplicate email or new obligation.
- For Josh's invoice layout, place `Josh Kennedy LLC` and `profcyber0077@gmail.com` above `INVOICE` on the upper left, keep the approval status aligned with the invoice heading, and omit explanatory allocation, method, and traceability panels from the bottom. Preserve the allocation summary, time-detail table, exact hours-and-minutes display, stable invoice number, period, customer, project totals, and amount due.
- Every new or revised Josh invoice uses this page order: page 1 is the invoice with every current-period time line itemized once, grouped by project and then chronological work date, with project hours/amount subtotals and the reconciled invoice total. Page 2 lists every task included in that invoice, by project, showing earlier matched recorded hours, this period's hours, and total recorded hours to date through the invoice period's end. Do not put the current-period itemization on a separate later statement or substitute a project-cost-only cover page. Keep the invoice identity, status, date, period, customer, exact hours/minutes, allocations and amount due. Keep material review notes on page 2 when they fit legibly; retain full source detail and earlier daily history in the Teams supporting records rather than adding unnecessary PDF pages. Verify that all current-period lines fit page 1 and the task summary is page 2; if volume genuinely requires continuation, preserve readable detail and report the specific page-count limitation instead of omitting lines or shrinking them beyond legibility. A format-only revision keeps the same invoice number, facts, amount and approval state and is sent only to its authorized revision recipients.
- Task totals must use the actual source-supported tasks on the invoice, with project boundaries preserved. Do not merge sanding, priming, painting, and general project review into a broad category and call its sum one task's hours. Earlier time never changes the invoice's hours, allocation, or amount. Reuse verified period snapshots and exact corrections/source references, count each matched interval once, and exclude superseded copies and time after the period end. Keep unsplit current-period multi-task blocks as clearly labeled combined rows; never invent per-task splits. Earlier related work or combined blocks with uncertain task allocation remain unallocated in the supporting record and do not inflate a task-specific total. Disclose coverage/gaps and that no located earlier match is not proof of zero lifetime time. The generator requires `task_history` boundaries, coverage, task identities and traceable directly matched earlier lines, and refuses overlap/later dates, duplicate intervals, missing references and project/task mismatches. Operational history and matching decisions remain in Teams, outside Git.
- Title Josh's second page **Task Hours Statement**. Maintain a source-backed running hourly average in Teams `Operational Records/josh-running-hourly-average.json`: cumulative recorded invoice compensation divided by cumulative reported hours across all projects and BackOffice for the covered periods through that invoice's period end. Use each stable invoice once, the latest supported amount and complete recorded-period minutes, and preserve historical compensation changes; do not average period rates or use only the tasks on the current invoice. Include the exact current invoice/period once and disclose draft/uncertain hours or compensation and coverage gaps. Carry the rollup forward for each new invoice; reconcile corrections in place by invoice identity while preserving the prior evidence. Page 2 shows the rate, numerator/denominator and coverage, and estimates each included task's compensation to date as its total recorded task hours times the unrounded running average, rounded to cents. Label the column `Est. task compensation`; it is an estimate from recorded invoice compensation, not proof of actual payment or paid status. Do not change invoice amounts, project allocations, approval or payment state. Keep unrelated/mixed uncertain historical task hours outside task-specific estimates. The generator rejects duplicate/overlapping/future periods, missing sources, another worker, invalid hours/compensation, and a current-period mismatch. If the basis is incomplete or unavailable, preserve the requested statement and identify the missing basis; never invent a rate or payment evidence.
- After Wes approves an invoice, show `APPROVED BY WES`. Later format-only revisions keep that approval when the invoice number, service period, accepted time, allocations, and amount remain unchanged; regenerate and reverify the PDF without creating a new obligation.
- After final approval, route the exact approved Time Card invoice PDF to both Wes and Jenny under the approved-invoice delivery rule. Do not mark the Time Card delivery complete until Email Monitor returns Sent Items verification showing both required recipients, whether in one message or one reconciled supplemental delivery.
- Preserve work dates, descriptions, hours, project allocation, period cost, allocation method, source traceability, duplicate decisions, delivery evidence, and approval responses.
- Draft Time Card invoices use correction-by-exception review. Silence from the sender means no correction was reported; it is not a separate affirmative verification requirement. For Tim, only Wes's no-correction response affirmatively confirms that the current draft version is factually correct, and it is never payment approval; Jenny's response is visibility-only under the Tim-specific rule.
- Use the exact subject pattern `Time Card Approval - <Worker Name>` when sending a final Time Card report/invoice to Wes for approval. Do not use the Create Vendor Invoice subject `Invoice Approval - <Vendor Name>` for Time Card approval packages.
- If Wes approves the closed-period invoice, finalize it immediately. If Wes corrects or denies it, process the correction or hold the package as directed. Do not use the former Monday automatic-finalization rule.
- Fast path for an already finalized approved invoice: when the exact invoice identity and Wes approval are verified, the invoice is finalized, and the exact approved PDF is already filed at the canonical destination with its bytes/hash verified against the approved version, reuse that artifact. Do not regenerate or re-file an unchanged PDF. First reconcile only the exact invoice/version/request/required-recipient Sent Items history: if a matching send is verified, reuse its evidence and do not resend; if submission is ambiguous, stop and reconcile; otherwise prepare the validated immutable delivery package and hand it to Email Monitor without waiting for project-workbook posting. This fast path changes sequencing only: keep posting and current-state reconciliation as explicit parent obligations, and do not report the workflow complete until each is verified or specifically blocked. Preserve exact sender, recipients, exclusions, subject/body, PDF identity/hash, and Sent Items verification. It does not authorize approval, payment, or paid status.
- For each operational run, record lightweight UTC start/end checkpoints in the Teams processing log (never Git): approval lookup; source and approved-PDF verification; generation when needed; filing; delivery-package preparation; handoff creation; acceptance; delivery verification; and workbook reconciliation. Record elapsed seconds when both timestamps are available; mark skipped work `not needed` and unavailable historical timing `unknown`. Do not repeat completed work just to reconstruct timing. Keep checkpoints to one row per stage and avoid broad searches when an exact identity/request lookup suffices.
- Preserve every routed Time Card email and accepted Manager packet version as source evidence and retain traceability from each invoice line back to its source email or canonical Manager entry id.
- If the source does not state the worked date, use the email received date as the worked date and record that assumption in the packet.
- Use the invoice number pattern `INV-JKLLC-<YYYYMMDD>-001`, where the date is the semimonthly period end. Use the period-end date as the invoice date.
- If no accepted hours exist for the period, the fixed service amount is unclear, or project allocation is unclear, hold the invoice rather than inventing an allocation.

Project handling:

- Split the semimonthly time by project and BackOffice inside the single payable invoice.
- Show a destination-allocation summary on the invoice so each project and BackOffice receives its supported share without creating multiple payment obligations.
- Maintain the current project-spreadsheet lookup list in Teams `Operational Records/project-spreadsheet-register.md`.
- Use the register to identify the proposed workbook, then verify the exact current workbook at the SharePoint `Property` root before every edit. The register is a lookup aid, not authority to use a stale file.
- Invoice Entry owns this register until Wes explicitly transfers that duty to a Project PR or another named workflow.
- After the closed-period invoice is approved by Wes, insert each project's allocated cost into that project's correct project-management spreadsheet under existing Invoice Entry insertion rules.
- Do not put all time into one project unless the source clearly applies only to that project.
- If project, date, worker/vendor, hours, period cost, or destination worksheet is unclear, hold the affected line for review rather than guessing.
- Before inserting, check for existing entries for the same worker/vendor, semimonthly period, project, date, and source Time Card line so repeated updates do not duplicate prior additions.
- When a semimonthly invoice is updated after a prior insertion, reconcile against existing project spreadsheet rows and update or add only the delta allowed by the current workbook rules.

Teams filing:

- Do not copy a Time Card invoice to Teams/project folders until the semimonthly period has closed and Wes has approved it.
- After approval, save the single invoice in Teams `Office Admin/Invoices & Receipts` and preserve the project-allocation detail needed for supported project-workbook entries.
- If an invoice already exists for the same worker and semimonthly period after final processing, replace it with the updated invoice rather than creating a duplicate.
- Use a stable semimonthly filename so updates overwrite the same file.
- Standard filename: `YY-MM-DD - Josh Kennedy LLC - Time Card Invoice - <YYYY-MM-DD to YYYY-MM-DD>.pdf`.

Safety limits:

- Do not treat a draft invoice as final, paid, or proof of payment. The period must be closed and Wes must approve it before it is eligible for the normal payment process; Invoice Entry does not make payment.
- Do not request delivery if the sender identity is unclear, the invoice cannot be verified visually, or the destination allocations do not reconcile to the invoice total.
- Do not create workbook entries without enough project, date, hours, period-cost, allocation-method, and source traceability.
- Preserve unresolved lines in the project room and report what Wes must review.

## Receipt

Receipt is a user-callable mode for documenting money the business has actually collected. It produces a formal document titled `RECEIPT` and assigns the proceeds to one exact property. A vendor receipt showing money the business paid remains an Invoice/Doc Scan intake source; it is not this mode.

Authorized triggers:

- Wes directly requests `Receipt` or asks Invoice Entry to document collected money and identifies the property.
- An authorized Dashboard handoff names Invoice Entry mode `Receipt`, the exact property, the requester, and the collected-money facts.
- An authorized Marketplace handoff supplies item identity and completed-sale evidence. Marketplace source material can support the receipt but does not transfer Marketplace ownership to Invoice Entry.

Required receipt facts:

- exact property/project identity;
- receipt date and collision-checked receipt number;
- receiving entity;
- buyer or payer name, or an explicit statement that the cash buyer's name was not recorded;
- who collected the money;
- payment method;
- authoritative confirmation that the sale occurred and the money was collected;
- each item description, quantity, and actual amount collected;
- application of funds, such as `Estate Sale Proceeds / Project Credit`;
- separate collection and deposit statuses; and
- durable source references.

Marketplace reference rules:

- Receipt mode may read a Marketplace Estate Sale item ID, inventory row, listing title, listing URL, draft/listing ID, or Marketplace source path to identify the item.
- During the current Rosebrooks Estate Sale, Wes may invoke the complete shorthand `Receipt item #<item number>`. That direct command confirms that the exact item sold and cash was collected, defaults the receipt amount to the current established price in the sale-scoped Marketplace item record, and uses the request date as the receipt date. If Wes states another price or payment method, use the stated exception.
- `Established price` means the one current public sale price associated with that stable item number. Do not use an old price, private minimum, expected range, comparable value, or price belonging to another item. If the current record has no single price or conflicts with the listing, hold the request and ask Wes.
- Outside Wes's complete shorthand or another authoritative completed-sale source, an asking price, draft, active listing, buyer inquiry, offer, or appointment is not proof of a completed sale or the amount collected.
- Do not mark an item sold, edit a listing or Marketplace record, contact a buyer, negotiate, accept money, or perform another Marketplace action from Invoice Entry.
- Preserve the Marketplace identifier and source reference on the receipt packet so Marketplace and Invoice Entry records can later be reconciled without duplicating the sale. When the buyer and physical collector are not stated in the shorthand, record them explicitly as not recorded rather than inventing names.

Generation and accounting rules:

1. Use `C:\Codex\Wiki Files\skills\invoice-entry\scripts\create-cash-receipt.py` with a validated JSON input packet. Use `templates\cash-receipt-template.md` as the field and layout reference.
2. Use receipt number pattern `RCPT-<YYYYMMDD>-<property-number>-<sequence>`, and check existing receipt evidence before choosing the sequence.
3. Prefer one receipt per sold estate-sale item. If multiple items were sold in one cash transaction, use one itemized receipt whose line total equals the actual total collected.
4. Run visual PDF QA before filing or delivery. Do not leave placeholders, clipped text, unsupported facts, or approval language.
5. `Cash Received` proves collection only. It does not prove that the money was deposited. Use deposit status `Not Recorded`, `Pending Deposit`, or `Deposited` only as separately supported.
6. Deduplicate first by project plus receipt number. Use Marketplace item ID plus sale date plus actual amount as the fallback transaction key.
7. Assign supported Estate Sale proceeds in the current workflow to `20-HM - 115 Rosebrooks Dr` with application `Estate Sale Proceeds / Project Credit`.
8. Preserve the historical invoice or purchase record. A collected-money Receipt does not delete, overwrite, mark refunded, or otherwise change the original expense evidence.
9. Post every supported Receipt to the project workbook as an opposite-signed invoice transaction: keep the formal Receipt and collection record positive, but use the negative of the collected amount in the workbook so the transaction offsets project expense.
10. Apply the normal invoice-placement rules to the negative workbook entry. When the receipt has a source-supported expense category, use the matching approved Vendor Tab and its actual-invoice section; for example, stove-sale proceeds belong in `Appliances`. Preserve the receipt number and source reference so the negative entry is not mistaken for a vendor refund or duplicate invoice.
11. When the project is certain but no existing expense category is defensible, insert the negative transaction into `Review`, leave `Destination Worksheet` blank, and explain the category decision needed. Do not guess a Vendor Tab merely because the cash was found or collected during a particular activity.
12. Use the same duplicate, rollback, Excel-save/reopen, formula, link, upload, and read-back safeguards required for invoices. Receipt amount in the workbook must equal `-1 x total collected`; never enter both a positive and negative copy.
13. File the finished receipt only in the freshly resolved authoritative property location under the established receipt destination. If no receipt destination exists or its ownership is unclear, report the filing blocker instead of inventing or using a similar folder. A filing hold does not prevent a separately authorized, source-supported workbook entry.
14. Invoice Entry never sends the receipt directly. If Wes requests delivery, prepare the exact package and hand it to Email Monitor's Email Delivery workflow; require verified OfficeAssist Sent Items evidence.
15. After the exact item, current established or overridden price, and confirmed cash collection are durably recorded, send one direct sold-status handoff to the registered Marketplace task `019fb5b0-6c29-7b32-822b-aa13b5920c29`. Use dispatch id `invoice-entry-marketplace-sold-<YYYYMMDD>-<item-number>-v1` and include the stable item number, exact listing URL or listing identifier, sale date, amount, payment method, receipt number, property, and the direct Wes command as authorization evidence.
16. Marketplace owns the Facebook action. Require it to return the same dispatch id with `accepted` before action and then `confirmed`, `blocked`, or `needs Wes`. Record the result with the receipt. Do not claim or infer that Facebook was updated before Marketplace returns verification.
17. If the item number is missing, duplicated, does not map to exactly one current item/listing, or conflicts with the supplied price or listing, hold both receipt generation and the sold-status handoff. Do not guess or mark a nearby item sold.
18. Do not repeat a Marketplace handoff after a verified `confirmed` result or an ambiguous result that might have changed Facebook. Reconcile the existing dispatch and listing status first.

For `20-HM - 115 Rosebrooks Dr`, the shorthand itself supplies completed-sale evidence, cash as payment method, current established price as the amount, request date as receipt date, and explicit not-recorded treatment for buyer and collector when omitted. Resolve the receiving entity and exact item/listing from the authoritative current sale record. Any unresolved required fact remains a blocker.

## Required Inputs

Before editing a workbook, obtain or build an invoice packet with:

- project/property,
- vendor,
- invoice date,
- invoice number if available,
- invoice amount,
- work category,
- source scan path for Doc Scan packets,
- saved invoice file path,
- recommended workbook,
- recommended worksheet,
- confidence/status,
- notes or uncertainty.

If required fields are missing, ask Wes or route the packet for review unless the missing value can be safely derived from the filed invoice and approved packet.

For Statement packets, set or treat `confidence/status` as `Needs Review - Statement` and stop before insertion unless Wes has approved the exact Statement allocation rule being applied. Do not treat the statement as a single invoice or route it to a single worksheet unless a later approved Statement process explicitly allows that for the specific line item.

## Workbook Rules

- Confirm the exact target workbook before editing.
- Active project-management spreadsheets live directly under the Teams/SharePoint `Property` drive root.
- Do not look for the project-management workbook inside individual property folders such as `Owning`, `Buying`, or `Renting`.
- Use the SharePoint/Teams connector to retrieve the current bytes of the exact authoritative workbook item. Record its canonical item identity and version/eTag (or other available version marker) before editing. Do not treat a locally synced copy as current until its version is checked against SharePoint; if it is stale, use the connector-fetched current copy.
- Stage the fetched workbook as a temporary local working copy under the signed-in `OfficeAssistLogin` profile, outside the Git repository. Keep an unchanged rollback copy before editing. Do not put workbook binaries, backups, or generated working copies in the Admin wiki repository.
- Create a rollback copy before every workbook edit.
- Edit through Excel-controlled saves for `.xlsm` project workbooks.
- Open and edit the staged copy in native desktop Microsoft Excel through the approved local execution path under the signed-in `OfficeAssistLogin` profile. Use Excel's native macros and workbook controls when required by the workbook's established workflow. A missing Codex “connected Excel editing session” is not a blocker: workbook access is through the SharePoint connector for file transfer and native desktop Excel for editing; do not search for or require a separate connected editing session.
- Never edit, save, or upload a project workbook through Excel in a browser (including Excel for the web). Browser sign-in does not establish desktop credentials, and browser Excel may not provide equivalent behavior for `.xlsm` macros, controls, or workbook modes. If the approved local execution path or native desktop Excel is genuinely unavailable, stop and report the specific unavailable capability; do not substitute browser-based editing.
- Before uploading, verify the workbook opens cleanly in native Excel and that required values, formulas, totals, links, and workbook-specific validation checks pass. Recheck the authoritative SharePoint item version/eTag; if it changed since retrieval, reconcile the newer version before replacing anything rather than overwriting concurrent work.
- After validation, upload the edited bytes through the Teams/SharePoint connector to the same exact authoritative item. Read the saved item back through the connector, open/inspect that read-back in native Excel when needed, and verify the persisted values and resulting version before reporting completion.

## Reconcile

Use Reconcile as the user-callable mode for acting on existing workbook Review rows after their intended Vendor Tab has been specified.

Authorized triggers:

- Wes directly requests `Reconcile` and identifies the exact project/property.
- An implemented Dashboard action sends an authorized handoff naming Invoice Entry mode `Reconcile`, the exact project/property, and Wes as the requester. A mode selection, preview, log entry, or button that does not actually deliver the handoff is not a trigger.
- Invoice Entry opens an active project workbook for another authorized workbook action. In that case, run Reconcile before the other workbook work.

Reconcile requires an exact project/property identity. A supplied workbook name or path is only a lookup hint; resolve the fresh authoritative workbook from the SharePoint `Property` root. If the project is missing or ambiguous, stop and report the blocker. Reconcile processes rows already present in `Review`; it does not import new packet items unless a separately authorized intake mode is also part of the request.

For Reconcile:

- use worksheet `Review`,
- use Review table `tblInvoiceReview`,
- read the request checkbox through the defined name `invoiceEntryReviewRequest`,
- require `invoiceEntryReviewRequest` to reopen in Excel as `=Review!$B$1`,
- treat `TRUE` as a visible workbook request pending,
- treat `FALSE` or blank as no checkbox request pending, but do not let that block an explicit Reconcile invocation or the authorized workbook-open trigger,
- do not use the obsolete `Review!Q2` text selector,
- read Review rows by table name and column headers, not by visible row numbers, filters, hidden rows, or fixed cell ranges.

When Reconcile is triggered:

1. Confirm the exact Teams workbook before editing.
2. Retrieve a fresh copy using the SharePoint/Teams connector.
3. Confirm the workbook has worksheet `Review`, table `tblInvoiceReview`, and defined name `invoiceEntryReviewRequest` pointing to `=Review!$B$1`. If any are missing or invalid, report that the workbook is not Reconcile-ready and make no workbook change.
4. Read `invoiceEntryReviewRequest` by defined name.
5. Read `tblInvoiceReview` by column header name regardless of the checkbox value because the authorized Reconcile trigger is sufficient.
6. Build the request packet inside the Invoice Entry process. Do not add packet formulas, scripts, or duplicate-check logic to the workbook.
7. Include the workbook identity, request timestamp, Review Row IDs, current row values, destinations, statuses, and source traceability.
8. Treat rows as eligible when `Destination Worksheet` is filled, `Review Row ID` is present, required vendor, date, amount, and source information is present, and status is not an explicit stop. When Wes invokes Reconcile, a filled `Destination Worksheet` is approval to move the row even if an older status still says `Needs Review`.
9. Exclude rows when status is `Moved`, `Hold`, `Do Not Move`, `Duplicate Risk`, or `Missing Data`, `Destination Worksheet` is blank, or required traceability is insufficient. Treat `Hold` as a hard stop until Wes changes it.
10. Perform duplicate checks before inserting anything.
11. Insert approved records only into the yellow actual-invoice section of the correct destination worksheet; never write into orange template-estimate rows.
12. Preserve formulas, formatting, tables, controls, selectors, names, and workbook links.
13. After a successful insertion, retain the Review row, correct `Status` to `Moved`, and record the destination worksheet/table and movement date in the existing review or notes field. Correct an older `Needs Review` status during the move unless Wes set the status to `Hold`.
14. Preserve excluded or uncertain rows and explain what still needs review.
15. If `invoiceEntryReviewRequest` was `TRUE`, clear it to `FALSE` only after the request has been fully handled and validation passes. If it was already `FALSE` or blank, do not change it merely because Reconcile was invoked.
16. Do not clear a `TRUE` checkbox before the request has been processed and the workbook has passed validation.
17. Create a rollback copy before editing.
18. Save through Excel, reopen cleanly, validate destination totals and `Gnatt Chart` values, confirm zero unintended workbook links, and replace the same Teams workbook only after validation passes.
19. Report the project/workbook identity and counts for moved, held, duplicate-risk, missing-data, already-moved, and failed rows. Report whether the checkbox was cleared and whether the verified workbook replaced the authoritative SharePoint copy.

## Vendor Tabs Insertion

For Vendor Tabs:

- Route only to tabs included in the Vendor Tabs rules.
- Insert invoice records only into the yellow actual-invoice section.
- Never write invoice imports into the orange template-estimate area.
- Preserve the `M1` selector behavior.
- Preserve each tab's existing template-estimate formulas.
- Validate the affected tab total and the `Gnatt Chart` source cell after insertion.
- Treat `STR` as a special case until Wes approves its final design.

## Statement Packet Handling

If a Statement packet is received:

- hold processing before workbook insertion,
- consume the extracted statement data from Doc Scan,
- do not allocate charges across projects or tabs by guesswork,
- do not insert it as one invoice into one tab,
- report that the Statement allocation process still needs design and testing unless that exact allocation rule has been approved.

This hold exists because a common invoice usually maps to one project and one tab, while a statement can contain line items for multiple projects and multiple tabs inside each project.

## Lowes Statement Operations

Lowes statements have one supported intake path:

- Doc Scan handoff processing: Doc Scan receives or is asked to process one or more Lowes statements, extracts the detail, and passes a structured Statement packet to Invoice Entry.

Do not request statement processing directly in this Invoice Entry project room or skill. If Wes or another workflow wants one statement or a set of statements processed, route the request to Doc Scan first. Invoice Entry must wait for the Doc Scan Statement packet and must not substitute its own OCR, statement extraction, or raw-PDF parsing.

Do not commit machine handoff packets, OCR scratch files, generated statement working files, review workbook copies, or temporary workbook copies merely because they supported an invoice-entry action. Preserve the original scan and final filed document in Teams/SharePoint, archive working artifacts in the Teams working archive when useful, and record the durable outcome in Teams `Operational Records/scanned-document-action-log.md`.

For Statement handoffs:

- treat each statement as potentially containing entries for multiple projects,
- never process the whole statement as belonging to one workbook merely because one line belongs to that project,
- route each retained line by project first, then worksheet/table,
- import a line into a project workbook only when that project workbook is ready to receive that class of line,
- when a line applies to a project that is not yet ready for insertion, retain the detail in the Invoice Entry held-detail register until that project is ready,
- keep enough source traceability to import later, including statement account, statement closing date, row/reference number, transaction date, description, amount, project clue, confidence/status, and source statement path,
- do not drop, ignore, or overwrite retained statement detail merely because the current project workbook is not ready,
- when the same statement is later processed across active projects, use the held-detail register and processing logs to avoid duplicate Review or vendor-table rows.

Current rollout status: active project workbooks are being prepared for Lowe's Review/vendor-table processing. When Doc Scan supplies a structured Statement packet, Invoice Entry may iterate through ready active projects and import only the rows that apply to each ready project. Non-ready or unclear rows remain held.

## Lowes Statement Project-First Review Rule

For Lowes Statement packets:

- expect item-level rows, not transaction-summary rows, when the Lowe's statement detail shows multiple purchased or returned items under one transaction/reference number,
- preserve the shared transaction header on each item row, including statement date, transaction/posting dates, receipt/reference number, store number, PO/project clue, and source/filing paths,
- treat rows marked `Needs Review - Amount Split` or `Needs Review - Allocation` as not ready for final vendor-tab copy until amount allocation is resolved,
- route each extracted statement item by project/workbook first,
- exclude rows that clearly do not belong to the target project,
- insert statement items that certainly belong to the target project into that project's workbook `Review` table,
- also insert statement items that may belong to the target project but have project, PO, destination, mixed-tab, or allocation uncertainty into that project's workbook `Review` table,
- keep Home/non-project, clearly non-matched-project, accounting-review, and other clearly non-project lines outside project workbooks until the project/accounting status is resolved,
- exclude sales-tax-only and tax-credit-only rows from Statement insertion because tax will be calculated or allocated later by an approved spreadsheet tax method,
- do not insert Lowes statement items directly into vendor tabs during the initial packet-consumption pass,
- populate `Review[Description]` with the clean item description that will later map into the vendor-table description field,
- when Lowe's item numbers are available, use reliable Lowe's product-page matches to improve `Review[Description]`; keep statement-derived text when no reliable product match is found,
- fill `Review[Destination Worksheet]` only when the destination tab is clear for a line already matched to that project,
- leave `Review[Destination Worksheet]` blank when the line belongs or may belong to the project but the vendor tab or project proof is unclear,
- use the review/status fields to explain what is needed before the line can be copied,
- treat a filled `Destination Worksheet` as a routing recommendation, not proof that the row has already been inserted into the destination vendor table.

Moving or copying a reviewed Lowes statement row from `Review` into a vendor table happens only after the review/approval rule for that row is satisfied.

Provisional vendor-tab copy exception: if Wes explicitly authorizes post-copy review for a Statement batch, Invoice Entry may copy high-confidence Lowe's statement rows directly from `Review` into a vendor tab when project, amount, description, and destination worksheet are defensible from the packet and approved worksheet-mode rules. This is a copy-for-review, not final approval. Keep the source `Review` row, set or leave its status as `Copied - Needs Owner Verification` or another clear review status rather than `Moved`, and record the destination worksheet/table and copy date in the review or notes field. Do not use this exception for rows with unclear project, blank or guessed destination, tax-only amounts, missing/fragmented amount evidence, mixed destination items, incomplete-source-only summary rows, or an explicit stop status such as `Hold`.

Rows not inserted into a particular project workbook must still be retained. Use Teams `Operational Records/lowes-statement-held-detail-register.md` for statement detail that is Home/non-project, accounting-review, unclear-project, belongs to a project whose workbook is not ready, or otherwise cannot yet be inserted into the appropriate project workbook.

## Duplicate Checks

Check likely duplicates before insertion:

- strongest key: project + vendor + invoice number,
- fallback key: project + vendor + invoice date + amount,
- supporting evidence: saved source filename and Doc Scan packet/source identifier.

If a duplicate is likely, stop and report the duplicate risk instead of inserting.

## Validation

Before marking an insertion complete:

- verify inserted values match the invoice packet,
- verify source traceability was recorded,
- verify affected worksheet totals,
- verify downstream `Gnatt Chart` value when applicable,
- verify workbook-link count is zero,
- verify there are no unintended external-link package parts,
- reopen the saved workbook cleanly in Excel before upload.

## Iteration Lessons

After each workbook or workflow iteration, record, refine, or expand reusable lessons in the project room before marking the work complete. Use:

- `C:\Codex\Wiki Files\Project Rooms\Invoice Entry\working\iteration-lessons.md`

Lessons should include failed attempts, workbook-specific hazards, safer next-step constraints, and validation checks that should be repeated in future iterations.

## End-Of-Run Working File Cleanup Rule

Treat `Project Rooms\Invoice Entry\working\` as temporary workspace, not durable storage.

At the end of every Invoice Entry run, clean up the generated working files created by that run before considering the job complete.

Required end-of-run steps:

1. Preserve the authoritative source material in Teams, SharePoint, the routed email source, the filed project document, or the active project workbook as applicable.
2. Preserve durable process records in Teams Markdown logs, packet summaries, source inventories, held-detail registers, and action logs under the Teams Retention Rule; never in Git.
3. Do not keep generated workbook backups, temporary workbook downloads, rendered page previews, generated invoice PDFs, PDF render images, machine handoff packets, packet experiments, or statement working folders in the Admin wiki Git repo merely to show how work was performed.
4. If generated working artifacts need retention, archive them in the connector-verified Teams Invoice Entry Working Archive defined by the Teams Retention Rule, not a hardcoded Windows user profile.
5. Preserve the same relative folder structure when moving generated working artifacts to the Teams archive.
6. Verify the Teams copy by file count and byte total before removing the local working copy.
7. Record transaction-specific archive locations in the Teams `teams-working-archive-map.md`; repository pointers contain only static location instructions.
8. After successful verification and mapping, remove the local generated working files from `Project Rooms\Invoice Entry\working\`.
9. If the run cannot safely determine whether a file is durable source material, generated output, or needed evidence, leave it in place and record the decision needed instead of deleting it.

An Invoice Entry job is not complete until its generated working files have either been removed, moved to the Teams Working Archive and mapped, or explicitly recorded as needing human review.

## Source Packet And Email Retention Rule

Invoice Entry source material and transaction-specific operational records are not durable Admin wiki repo content. Follow `Project Rooms\Invoice Entry\Teams Retention Rule.md` for the authoritative locations, legacy migration, and precedence over older paths in this skill.

The Admin wiki repo keeps reusable rules, SOP pointers, schemas, templates, scripts, generic process lessons, and static Teams-location pointers only. Source inventories, action logs, transaction archive maps, held-detail registers, review decisions, current status, packet summaries, and processing histories belong in Teams alongside the operational evidence. Do not commit them merely because they are Markdown, JSON, or described as durable records. Central dispatch records remain under the established messaging protocol.

Source material should live in Teams, SharePoint, routed mailbox evidence, property folders, Office Admin folders, or the Invoice Entry Teams Working Archive.

Invoice Entry may temporarily use local copies only when needed for processing, duplicate review, workbook insertion, or traceability. After the durable outcome is logged, the source material must either remain preserved at its authoritative Teams/SharePoint/mailbox location, be filed into the correct Teams/property/Admin destination, be moved to the Invoice Entry Teams Working Archive with count/byte verification and map logging, or be recorded as needing human review.

Do not leave source packets, routed emails, attachments, generated PDFs, workbook copies, or other operational source artifacts under `Project Rooms\Invoice Entry\sources` unless Wes explicitly approves a specific file as durable repo source material.

## Minimum Safe Progress

When a requested final action is blocked or requires separate approval, continue through every safe, authorized preparatory step. Validate and reconcile the source, complete duplicate checks, resolve all supported project and accounting facts, prepare drafts or packets, identify the exact destination, route permitted handoffs, preserve evidence, and report the specific remaining gate. Do not stop merely because a later approval, filing, workbook posting, QuickBooks save, payment, email delivery, overwrite, or ambiguous external action is prohibited.

If Invoice Entry remains responsible for the final requested outcome after another PR performs a child action, use `route-and-monitor` under the Project Room Delegation Contract. Persist the waiting state and next authorized action, then resume when the linked result returns. Ask Wes only for the exact decision that cannot be resolved from authoritative sources. Never interpret minimum progress as permission to guess mappings, bypass approval, repeat an ambiguous action, or perform another PR's work.

## Completion

- For a run that worked on inbound records, include all of them in the closure check below. A documented wait or deferral can still return `AcceptedWorkHasNoFinalOutcome`. Keep it visibly unfinished with the child or deferral reference, responsible owner and next action. Continue independent work. Never force a terminal state to clear the check, omit the ID, or count a wait as completion. Recheck when the evidence arrives. When no inbound item was worked, do not invent a message ID or pass an outbound child owned by Email Monitor.
- Before ending an operational run, invoke `scripts\Test-InvoiceEntryRunClosure.ps1 -MessageId <every exact intake/callback ID accepted, started, or otherwise worked in this run> -FailIfUnfinished` through the guarded `require_escalated` command settings above. It reads only those exact records through the canonical manager, verifies hash/destination/receipt/final-result integrity, and fails on unexplained `Accepted` or `Processing`, false completion, and a blocker without an owner and next action. Do not omit an unfinished ID to pass the check or report a saved `Processing` label as active execution. Continue the next authorized step; if blocked, record the exact blocker and required action first. A user pause overrides continuation: stop promptly and preserve the actual stage.
- The check verifies run disposition, not invoice approval, delivery, posting, or payment. Those claims still require their actual evidence. When a later callback resolves an earlier hold, reconcile the latest verified result into Teams current status while preserving terminal history; close the callback only after that save is verified. Keep any remaining invoice obligations open.
- Return `attention_items` with owner, required action, and central record reference for blocked work. User decisions are identified by `requires_user_attention`; ordinary unfinished execution remains Invoice Entry's responsibility. Jean owns Dashboard attention presentation. This check creates no recurring task, independent notifier, or Dashboard edit.
- Record insertion decisions, duplicate findings, and unresolved questions in Teams operational records.
- Update the Teams `work-status.md` after every substantive run; preserve current work, pending decisions, verified non-repeatable actions, blockers, and next permitted actions there. Keep chronology in Teams packet and processing logs, not repository copies.
- Capture genuinely reusable lessons without transaction-specific facts in the project-room rules when warranted.
- Routine operational completion requires no Git commit. Commit only scoped reusable wiki/skill changes; never include operational records in a policy commit.
- Do not push Git changes unless Wes says the work is finished, explicitly asks for a push, or the task defines the deliverable as final.
## Start PR Pointer

Before durable work, follow the Start PR workflow in `C:\Codex\Wiki Files\Project Room Chat Startup Rule.md`.

Interpret unqualified requests under the Current PR Scope Rule in that file. Work on `main` unless Wes explicitly asks for a branch.
## Delegation Contract

Delegation Contract: Follow `C:\Codex\Wiki Files\Project Room Delegation Contract.md`. Jean may delegate this PR's work only to its registered task in `Project Rooms\Jean Wright\working\dispatcher-routing-map.md`; accept and return the same `dispatch_id` under the central contract.

## Action Ownership

Action Ownership: Follow `C:\Codex\Wiki Files\Project Room Delegation Contract.md`. Perform only this PR's documented actions. Delegate another PR's action to its registered task; a missing task/thread id is a blocker, never permission to perform it locally. Return `accepted`, `done`, `blocked`, `needs Wes`, or `rejected as wrong room`.

## PR Messaging

PR Messaging: Follow `C:\Codex\Wiki Files\Project Room Messaging Rule.md`. The central message record is authoritative; task messages are wake-up signals, not delivery proof.
