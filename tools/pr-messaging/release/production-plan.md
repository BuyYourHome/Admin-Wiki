# Email Monitor and Invoice Entry production plan

Wes approved this scope on December 23, 2026. Start with the two existing OFFICEASSIST rooms, one shared queue and one request at a time. Keep the dispatcher disabled during recipient rollout. The separate 0.4.17 review build remains guarded.

On December 25 Wes directed development to continue under the existing authorization without waiting for another instruction between steps. Keep working on independent items when one is blocked. Resume a blocked step when its prerequisite is met. Separate production decisions remain with Wes.

## December 26 update plan

**Current priority.** Continue the [Jean Wright and Create PR rollout](studio-pickup.md) on WESSTUDIO before the QuickBooks handoff. GitHub merge `c9067a77` preserved the tested Dashboard changes. Publication leaves the installed skills and dispatcher unchanged. Preserve the existing Development & QA request and keep the Smart House ambiguity separate.

**Deferred by Wes.** Plan coordinated skill updates for WES-VIDEOEDITOR, WESSTUDIO and OFFICEASSIST after the current rollout. This is a backlog item. It does not authorize installation, new schedules or worker changes.

- Have Sync Github report repository status and Codex Environment compare each profile's installed skills and helpers with the approved release, even when Git is already current. The [current runner](../../sync-github/Invoke-SafeAdminWikiSync.ps1) only calls the [full skill copier](../../sync-codex-skills.ps1) after its own fast-forward unless configured to skip it.
- During a verified quiet window, back up the affected copies and install only approved changes. Preserve local work and defer conflicts. Verify installed files by hash, retain rollback copies and distinguish installation from confirmed use in a room.
- Report missing, outdated, unverified or failed installations by machine and room on Dashboard, with the responsible owner and next action. Keep dispatcher upgrades and activation under separate approval.

## December 26 Doc Scan development

Use the [Doc Scan owner procedure](doc-scan-pickup.md) for the separately approved three-room rollout. Local development covers the four directed handoffs, verified packet returns and Dashboard visibility. OFFICEASSIST verified installation on December 26. Live pickup remains a separate check. Follow [Wes's messaging roadmap](messaging-roadmap.md) for subsequent work.

## December 26 workflow tracking development

Wes authorized [shared Workflow IDs and a read-only transaction summary](workflow-tracking.md) as a separate development change. Keep individual message and duplicate protections. This adds no production sender changes, backfill, Dashboard deployment or automatic pickup. The existing OFFICEASSIST coordination and release gates still apply.

## December 25 coordination with Invoice Entry

Wes is handling Invoice Entry separately in its existing OFFICEASSIST chat. Leave the room, its pickup work and any schedule decisions there. Do not open the room, start a parallel pickup, send a second notification or deploy over direct work from WVE. Keep the dispatcher disabled, preserve both retirements and never replay either notice. Before a coordinated release, check the room's actual progress and any schedule it adopted so only one automatic trigger can act on the same request.

For dispatcher development, rely on the demonstrated deep link to open an unloaded room. Revisit that assumption if a failure or relevant change occurs. Phase 6Z-A opened the room. Phase 6Z-B separately sent one synthetic notification and verified its receipt and result. Opening alone does not start work. The exact durable receipt establishes acceptance.

The worker still needs a supported way to observe the correct Desktop session, idle state and pending notifications. An unavailable count stays unknown. The Capital One notice was retired in the OFFICEASSIST change merged from `78d3e9df`. OFFICEASSIST retired the Doc Scan repair notice in `8c232c46`. The updated reader requires an empty hold register and zero open journal entries. Normal owner pickup of unrelated eligible requests remains available.

## Release scope

1. **Let each room pick up its own work.** Verify the source and destination, local registrations, holds, journal, immutable request, authorization, dependencies and prior effects. Before acceptance, verify the exact version under the central queue lock. Write one receipt before substantive work.
2. **Protect one exception at a time.** Keep uncertain work, possible duplicates and dependent corrections together. Leave transport holds intact. Preserve the exact record and owner. After acceptance, use the existing deferral history and Dashboard. Show Wes the originating email or document, sender, date, prior actions, risk and specific decision. Continue independent work.
3. **Keep direct work available.** Finish a healthy operation or reach a safe stopping point before switching. Honor Wes's direct priorities and read-only instructions. Reconcile work on the same invoice, period, source or delivery before taking action. Never create a second copy because Wes asked directly.
4. **Check during normal turns.** At startup, after completing or deferring one item and before going idle, check for eligible work. Reuse one snapshot and refresh it for changes. A final refresh can catch messages received during the turn. An arrival after that refresh waits for the next legitimate turn. Keep empty polling out of model turns.
5. **Provide a next check.** Use Email Monitor's existing heartbeat for its own intake and follow-up. Verify the next authorized Invoice Entry opportunity separately. No recurring Invoice Entry trigger is currently verified. Until one exists, report pickup during active turns only. A request waiting without a receipt stays visible and Email Monitor retains its first-alert duty.

The deployed procedure covers normal turns. Preserve invoice, payment, workbook, filing, email, callback and approval requirements. Opening a room, writing a receipt and completing an invoice are separate events.

## Permanent automatic pickup development

On December 23, Wes approved [automatic pickup development](notified-pickup.md) for the two existing OFFICEASSIST rooms. Use one machine worker with the shared queue. Keep production scheduling disabled. Do not create a temporary Invoice Entry heartbeat. Batching, transaction tracking, expansion to other rooms, new queues, new chats and release of existing holds remain outside this approval.

OFFICEASSIST reported installing the owner procedures from `e3b90515`. Invoice Entry reported completing three Josh delivery callbacks individually without repeating a send or posting. Its last check found no eligible item. Protected and deferred items still require follow-up. This establishes progress during an active turn. Automatic pickup after the room goes idle remains unverified.

### December 25 pickup changes under development

The revised selector checks queued and previously accepted work against the same dispatch, source, invoice and delivery history. A verified delivery result can cite its original email. A second result for that delivery, a missing parent or a protected dependency stays out of selection. A new independent arrival can wait its turn without interrupting acceptance of the reviewed item.

Offline checks covered a competing claim, changed parent, duplicate return, prior task, retired notice and independent arrival. The full review runs before taking the queue lock. Confirmation checks the inventory and rechecks the affected records under the lock. These changes still require coordinated publication and installation on OFFICEASSIST. They add no automatic trigger.

On a read, one refresh can catch an arrival during an otherwise empty review. A competing claim removes the stale candidate. Missing history or a second change stops the review before it can report a selection. Use the [backlog comparison](README.md#compare-the-original-backlog) to separate first receipts, completed work and new arrivals for the same group of requests.

### Capital One and Doc Scan retirements on December 25, 2026

The [guarded pickup build](notified-pickup.md) now uses the updated configuration, empty hold register and journal. Preserve the uncertain Capital One claim and the submitted but unaccepted Doc Scan repair notice. Neither retirement establishes delivery or business completion. Never replay either notice, dispatch or attempt. Leave the separate Doc Scan lookup untouched.

The next release check is to match the OFFICEASSIST operating environment to this revision in a coordinated quiet window. Verify the installed source and local evidence, the current approved CLI binding and the existing Desktop connection. Review any trigger already established in the IE chat before selecting one automatic route. Do not infer deployment, authorization or an empty backlog from a local build.

### September route review on December 25, 2026

OFFICEASSIST published the [offline proposal](../maintenance/september-routes/README.md) in `6ea1875e` and `fe6a1277`. Its three original routes target the former Invoice Entry task. The proposed originals have no attempts, receipts or results. Under `Test-LtDestinationOutstanding` they do not reserve the current destination. Continue independent work and protect related invoice and source identities. Leave Truist out of scope.

WVE verified the three normalized source pins and 24 isolated transaction cases. The six original and corrected images were not supplied for this review. The proposal remains unbound. No live closure is authorized. The pickup build now rejects a change that would omit the September identity helper or the closure check from a dispatcher copy.

Before any retirement, the OFFICEASSIST owner should address these findings in the proposal.

- Keep the generated manager and claim helper isolated from live defaults. Restrict the review to its temporary files and refuse any unrelated action before opening a live path.
- Preserve a separate, immutable expected publication digest with each approved decision, original, successor and timestamp before replacement. After interruption, compare the observed file to both expected versions. If neither matches, preserve the evidence and stop. Never replay or automatically roll back.
- Check each approved decision against the exact pair. Verify the original event, retirement actor, time and typed state fields, plus the correction's attempt outcome and all available receipt bindings. Preserve absent legacy fields.
- Hold the client registration read lock through publication and readback. Prepare slow inventory and machine checks outside the global queue lock, then revalidate the inventory and both exact records under lock. The isolated tests do not establish shared-host timing.
- Verify the proposed protections in every deployed reader before any separately authorized write. The new build check prevents partial integration. It does not install the proposal or establish its operational readiness.

### Desktop decision on December 24, 2026

At 11:10:29 AM EST the OFFICEASSIST Dispatcher confirmed the same Store build `26.1215.9514.0`, no explicit listener, no default control socket and no `CODEX_HOME` override. The [local check](notified-pickup.md#local-connection-check) ended at the unchanged prerequisite. The ZIP stayed unopened. Neither the inspector nor the CLI ran. The live notification count remains unknown. The schema comparison on WES-VIDEOEDITOR applies only to that machine.

**Pause the unattended notification path here.** Resume when there is evidence of a supported connection to the existing OFFICEASSIST Desktop or a relevant change in its build or configuration. Do not repeat the unchanged check, submit a test notification, start a separate server or prepare an operational package. The worker must still establish the exact live session, destination identity, idle state and complete pending count before a claim. At this earlier check the Capital One claim was still open.

**Keep the [existing owner procedure](recipient-operations.md) available.** Email Monitor retains its intake and alert duties. Invoice Entry can review independent requests during normal operational turns. A new arrival after its last check has no guaranteed pickup time. Keep protected records and their dependencies out of selection. Preserve both retirements and avoid replay.

### Invoice Entry schedule alternative

The following schedule design and estimates are historical context for the Invoice Entry chat. WVE has no parallel schedule rollout in progress.

On December 24 Wes authorized development only of [scheduled owner pickup](invoice-entry-schedule.md) in the existing OFFICEASSIST Invoice Entry chat. The proposed daily window is 7:45 AM through 11:00 PM Eastern at 15-minute intervals. There are 62 possible starts, including empty checks. The proposed turn uses the installed owner procedure for Email Monitor work. It leaves the dispatcher disabled and requires no live Desktop connection from a worker.

**Unattended read verified.** On December 24, OFFICEASSIST reported one supervised, scheduled Invoice Entry read from 3:53:44 to 3:54:17 PM EST. The manager returned one queued candidate for review and two protected items. No request was accepted or processed. The owner paused and deleted the diagnostic. See the [scope and limits of the result](invoice-entry-schedule.md#scheduled-read-on-december-24-2026).

**Schedule review closed.** OFFICEASSIST verified Email Monitor's existing 62 daily slots. Its report contained no busy interval or run history. Skip, overlap and catch-up behavior remain unknown. Do not repeat this configuration check or infer Invoice Entry behavior from Email Monitor.

**Direct and scheduled entry integrated in development.** [InvoiceEntryOwner.ps1](InvoiceEntryOwner.ps1) reserves the same local state before queue access for both paths, verifies the reviewed selection again before starting work and retains ownership through the checkpoint. The offline fixture confirmed direct priority, individual exclusions and recovery of a saved receipt after a lost reply without another acceptance. A Windows PowerShell 5.1 correction makes the absence of a parent explicit in the shared pickup plan. The [revised prompt and operating instructions](invoice-entry-schedule.md#protecting-direct-and-scheduled-work) remain development material.

**Heartbeat capability review complete.** OFFICEASSIST identified the [initiating item](invoice-entry-schedule.md#officeassist-heartbeat-format) by its `agent` namespace and `automation_run` name. Its `output.text` string contains XML with the automation ID and actual invocation time. The original scheduled occurrence remains unknown. The deleted December 24 diagnostic established unattended read access only.

**Timing approved for development, December 24.** Wes selected [one fresh review per window](invoice-entry-schedule.md#heartbeat-evidence-and-timing-choice). Admit a scheduled session only in the first five minutes of its actual invocation quarter hour, with one minute at 11 PM Eastern. A delayed heartbeat may use the current opportunity. Never replay missed intervals. Direct work retains priority. The offline checks cover this rule. Production activation still requires separate approval.

**Desktop evidence and command lifetime verified offline.** The [reader](invoice-entry-schedule.md#desktop-evidence-for-the-current-command) refuses mixed project, turn and command evidence. The [in-memory collector](invoice-entry-schedule.md#command-lifetime-in-development) releases the observation on command completion and invalidates interrupted or competing work. A changed turn stops acceptance. A change after acceptance preserves the receipt without starting processing.

**Windows command handoff verified offline, December 25.** The [supervisor](invoice-entry-schedule.md#command-lifetime-in-development) and pickup helper ran in separate Windows PowerShell processes. With simulated Desktop results and a simulated manager, the child stopped before acceptance on interruption or a missing reply. A turn change after a receipt kept the item accepted without starting processing. WVE observed an active turn during a local command but saw its command history entry only after exit.

**Owner priority and exceptions, December 25.** In an isolated queue, two successive waits left independent work available in the same review. A direct request during acceptance caused the scheduled owner to yield after verifying one receipt. A later review resumed that receipt exactly once. A stopped read-only review can be released with [verified stop evidence](invoice-entry-schedule.md#development-implementation). An uncertain write still requires reconciliation.

**Receipt handoff, December 25.** Acceptance and processing now require separate commands in development. The second must match the receipt, the same active turn and the successful exit of the first command. A different request cannot take its place. For a queued item without prior exclusions in the local guard, the offline fixture counted three full inventory checks through acceptance, down from five. Processing still requires a fresh check. End-to-end timing is unknown.

**Completed command check closed, December 25.** WVE matched a completed command in its own direct turn. OFFICEASSIST then [reported all six checks passed](invoice-entry-turn-check.md) in the existing Invoice Entry chat. The account and machine matched, the direct turn stayed active, and the new command ID, completion, numeric zero exit and Wiki Files folder all matched. The exact observation time was not reported. Do not repeat this check. The historical heartbeat format was exercised offline only.

**One command between observations.** The [development reader](invoice-entry-schedule.md#checking-the-previous-command-inside-the-room) and owner guard now compare the full ordered list of command IDs across the receipt handoff. The prior history must remain intact with exactly the successful acceptance command appended. A discrepancy stops this continuation before another queue read. Preserve and reconcile the original receipt. No second acceptance is authorized.

**Correction to the deployment plan, December 25.** The [owner procedure](recipient-operations.md) requires the correct account, machine and actual thread on each invocation, verified authority, an exact receipt and a safe stopping point. Continuous process supervision was a development choice. The [supervised implementation](invoice-entry-schedule.md#command-lifetime-in-development) still requires its own live host. Keep it unbound. Stop looking for a Desktop socket or repeating checks of completed commands for scheduled owner pickup.

**Schedule development handoff.** [Checks between commands](invoice-entry-schedule.md#one-operation-at-a-time) match each individual exit to the exact receipt and record version read back by the manager. Offline checks stopped on a missing reply, wrong record, changed receipt or reused step. Binding the verified chat and reviewed item to the launch of one local operation remains unresolved. Keep the owner reservation across commands, check direct priority and time at the local write boundary, and refuse another operation when the original outcome is unclear. The observer cannot launch a command or authorize a write. The existing PowerShell entry point still requires its supervised channel. Do not substitute untrusted input for either identity check.

**Production stays separate.** WVE cannot access the OFFICEASSIST Desktop session. Keep normal owner turns available. Recurring pickup requires separate approval, a quiet interval and a distinct schedule binding. Preserve Email Monitor's heartbeat, both retirements and all business approvals.


## Automatic pickup release checklist

This checklist applies only if the room chooses scheduled pickup and Wes approves deployment. It does not set a dispatcher release date.

As of December 25, normal active-turn pickup is installed. Automatic Invoice Entry pickup remains in development. The initial 7–12 hour estimate did not cover the missing launch integration. Allow roughly one to two working days of active work to reach a limited pilot if OFFICEASSIST supports the local handoff. That estimate excludes waiting for machine access, approval, a quiet interval and an eligible request. Reassess after the first step. Do not promise a date for unattended operation from offline results.

| Remaining work | What closes it |
|---|---|
| 1. Connect the existing chat to one guarded operation | The local launcher obtains current turn evidence itself, verifies the reviewed item and identity, runs a single permitted transition and checks the saved result. No manual transfer of identity or authority. The existing helper still requires a host it does not have. |
| 2. Prepare the OFFICEASSIST release | Review the outgoing changes and exact revision. Confirm the correct owner, local execution path, protections for direct work and behavior when the room is busy. Confirm duplicate prevention, both retirements and recovery without replay. Reuse the completed read and identity checks. |
| 3. Authorize and run the limited pilot | Wes approves the exact rollout. Publish and install in a quiet window, verify the installed revision and schedule binding, then observe one eligible request through its receipt and verified disposition. Keep the dispatcher disabled. |

After the pilot, decide on routine operation using actual scheduled behavior, direct-work priority, any duplicate activity and the oldest waiting eligible requests. Do not expand to other rooms or batch invoices as part of this release.

## Release sequence and evidence

Wes accepted the priority on December 23. Keep source preparation separate from production work. Change the owner procedures only in a verified quiet interval for both rooms. Preserve both notice retirements. Never duplicate the existing lookup. See the [rollout steps](recipient-rollout.md) and [owner procedure](recipient-operations.md).

| Stage | Required evidence |
|---|---|
| Source | Review the shared pickup code and the two owner procedures. Check only the scenarios needed for safe release, including an independent item beside a hold, duplicate protection, a late arrival and a linked result. |
| Publish | Commit scoped changes, review the pending main history, push the reviewed source and identify the exact revision for OFFICEASSIST. |
| OFFICEASSIST | In the existing Dispatcher chat, compare the checkout, installed skills, room pins, disabled worker, journal, empty hold register and both retirement records. Preserve existing local changes. Update only the reviewed owner procedures and verify the installed copies before use. |
| First live request | The authorized owner chooses one real independent request. Verify the exact central receipt, one final outcome, any required callback and the actual business evidence. Stop the affected item on uncertainty. Never replay it. |
| Continued work | Continue one eligible request at a time. Compare the same starting cohort for oldest unreceived age, completed work, verified business actions, decisions, blocked items and unverifiable evidence. Count new arrivals separately. |

If rollout fails, stop using the changed pickup procedure, retain the original record and evidence, and restore only verified previous local skill copies through the owning machine. Do not roll back receipts or external actions. Keep unrelated work available wherever the shared evidence is trustworthy.

## Baseline and decisions

- [Recipient design and source inventory](recipient-pickup.md) explains the difference between recording, receiving and notifying. The older Dispatcher README predates the maintenance pause. Use the [registry](../../../Agents%20and%20Automations%20Registry.md) and current machine evidence for deployment status.
- [Messaging rules](../../../Project%20Room%20Messaging%20Rule.md) govern holds and deferrals. The [delegation contract](../../../Project%20Room%20Delegation%20Contract.md) governs results. [Email Monitor](../../../skills/email-monitor/SKILL.md) and [Invoice Entry](../../../skills/invoice-entry/SKILL.md) own business work. A result is evidence to reconcile against its parent. It cannot authorize an extra send.
- OFFICEASSIST last reported disabled 0.4.16. Both notices are retired. The Doc Scan repair submission remains unaccepted in the historical evidence. WES-VIDEOEDITOR is paused for maintenance. Owner pickup does not require the Desktop socket or restore either notification worker.
- Production readiness depends on verified local deployment, an authorized next-turn mechanism and business evidence. No dispatch, host change or backlog completion follows from publishing code.
