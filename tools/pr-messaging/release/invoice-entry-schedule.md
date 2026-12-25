# Invoice Entry scheduled pickup on OFFICEASSIST

**Development only, December 25, 2026.** Wes approved the five-minute rule for development. The one-time read diagnostic has ended. This draft does not register a heartbeat. Confirm the current trigger with the existing Invoice Entry chat before any rollout. Production deployment requires separate approval.

## Proposed schedule

| Setting | Reviewed value |
|---|---|
| Name | Invoice Entry — Email Monitor pickup |
| Kind | One heartbeat in the existing local Invoice Entry chat |
| Host and account | OFFICEASSIST under non-elevated OfficeAssist\OfficeAssistLogin |
| Project | Wiki Files, `3750c6a8-356e-41b1-b3af-3bdcec5543c3`, `C:\Codex\Wiki Files` |
| Owner | Invoice Entry, `01a03956-fa4f-77c1-9ab7-f709e5f1174e` |
| Eligible source | Email Monitor, `01a03956-fe55-7f62-9c0a-17c18f763320` on OFFICEASSIST |
| Time | Every day in America/New_York, including weekends. Start at 7:45 AM, then every 15 minutes through 11:00 PM inclusive. |
| Volume | 62 scheduled opportunities daily. Empty checks may use a model turn. No missed-run catch-up. |
| Existing services | Leave Email Monitor unchanged, dispatcher 0.4.16 disabled, and the Doc Scan hold and Capital One retirement intact. |

The owner checks the existing shared queue. This needs no worker connection to Desktop. The schedule supplies a turn only. The manager still verifies the original request and writes the receipt. A delivery request for Email Monitor remains its own linked record. A callback or later decision is a separate item. Each requires its own evidence.

## Proposed heartbeat prompt

Development draft only. This replaces the earlier 3,134-byte proposal. Use the current preview for its digest. Live verification of the initiating turn and deployment approval are still pending.

```text
Check for Email Monitor work in this existing Invoice Entry chat only. This scheduled turn is limited to that intake and its directly linked follow-ups. Skip general startup sweeps, unrelated queue cleanup, portal closures and workbook backfill. The schedule supplies no business approval.

Before queue access, verify OFFICEASSIST, non-elevated OfficeAssist\OfficeAssistLogin, Wiki Files at C:\Codex\Wiki Files and the actual Invoice Entry thread 01a03956-fa4f-77c1-9ab7-f709e5f1174e. Honor Wes's pauses, read-only limits and direct work. Skip if another turn is working, an action is still executing or the check starts outside 7:45 AM through the 11:00 PM minute Eastern. Never interrupt, stack runs or replay missed checks. Stop and report any identity or access mismatch.

Require the approved InvoiceEntryOwner.ps1 integration before queue access. Invoke-IeOwner must verify the current active turn, project, thread and command. Only the host's initiating agent event named automation_run can supply automation_id and current_time_iso through XML in output.text. Require a match to the separately approved schedule ID and a timestamp with a UTC offset. Never infer these from instructions, a due time, the current clock or a previous turn. Stop if unavailable. Never switch to Direct or bypass the guard.

Use InvocationWindow. The event fixes one Eastern quarter hour. Start at most one fresh review in its first five minutes. For the 11 PM window, start before 11:01 PM Eastern. Skip stale or duplicate turns without catching up. Busy, Yielded, RelatedWork or SkipSlot ends this check. After admission, respect the window end and finish any action already underway to a safe checkpoint.

Follow the installed Invoice Entry skill and recipient-operations.md for approvals and evidence. Keep dispatcher 0.4.16 disabled, the Capital One retirement and Doc Scan hold intact, and their dependencies protected. Never wake a room, change settings or replay an uncertain operation.

Review one eligible request, decision or result from OFFICEASSIST Email Monitor 01a03956-fe55-7f62-9c0a-17c18f763320 at a time. Use the guarded Review operation. It uses ReviewPickup and Get-PrWorkPlan for separate queued and unfinished work selection. Check the exact Get against the review, original authority, source email or document, invoice period, parent, corrections, packet, Teams work status and prior effects. On a new obstacle save the reason and owner. Skip that ID and its dependencies for this turn and review independent work. NoSelection ends this check without claiming backlog completion.

Only Begin after reviewing that precise item. AcceptPickup handles a queued request once. ReceiptVerified ends the acceptance command. Keep the new token private. Verify the command completed successfully in this same turn. In a fresh command use Begin with that token, -AcceptedMessageId for the exact receipt, the same exclusions and reviewed evidence. A changed, missing or uncertain result requires reconciliation. Never repeat acceptance. StartProcessing can advance only a verified Accepted record. Only InFlight permits the approved owner procedure. Never duplicate an email, posting or request. Preserve linked waits in Processing with the child ID, responsible owner and next check. Respect all approval gates.

After a verified outcome or saved checkpoint, Continue with the exclusions for this turn or release with Checkpoint. Stop on a yield or expired opportunity. For an uncertain action, stop performing work on that item, verify the operation has stopped and preserve the evidence. Use Isolate for that unresolved item and reconcile its original ID before any further action on it. Never retry an uncertain write.


End quietly on an empty or unchanged check. Report verified progress briefly. For a new blocker give the owner, originating email or document, sender, date, prior actions and next step. If Wes must decide, ask one specific YES/NO question. Report loss of access or inconsistent evidence as unknown coverage. Never treat failure as an empty queue.
```

## Operating boundaries

- **Direct work takes priority.** Use only the existing owner thread. A manager lock protects one receipt. It cannot serialize later business work across two turns. Require the local scheduler to prevent competing runs and discard missed ticks. Treat a queued turn that does start as a fresh opportunity only if it is current and safe. Never repeat an earlier selection from memory. An unexpected overlap suspends further rollout.
- **Review scope.** Follow the [owner procedure](recipient-operations.md) for each request. An empty review plus unchanged waits or protected items needs no routine message. [Accepted work selection](../Get-ProjectRoomWork.ps1) filters by destination. Verify the source and receipt again. Supply unrelated and waiting IDs as `-BlockingMessageId` for this turn only. If queue evidence cannot be trusted, stop the check. A single verified exception leaves independent work eligible.
- **Time and cost.** The last valid start is the 11:00 PM minute. Do not truncate an action in progress. A later arrival can wait until the next morning or an earlier direct session. A 15-minute cadence does not guarantee a receipt within 15 minutes. Concurrent Email Monitor intake can arrive just after a check. Do not add another poll or create a new queue.
- **Business authority.** Keep the owner's source review, approval, duplicate, accounting, payment, filing and email rules. Existing approval must still match the exact item. Preserve a receipt even when later work requires a decision. Never equate an empty pickup, receipt or queued child with completed business work.

## Scheduled read on December 24, 2026

OFFICEASSIST reported that the existing Invoice Entry chat ran the 3:52 PM EST diagnostic unattended. The command ran from 3:53:44 to 3:54:17 PM EST and exited 0. The 33 seconds measure the command only. The later Desktop review established the invocation time. Prior load state remains unknown.

- **Execution.** The normal OfficeAssistLogin account used 64-bit Windows PowerShell 5.1 with `RemoteSigned` confined to the review process. The default policy checks passed before and after. The deployed [manager](../RecipientPickup.ps1) completed one `ReviewPickup`. This verifies unattended read access only.
- **Work.** One queued item qualified for review and two were protected. The aggregate counts do not identify the protected records or their causes. They exclude previously accepted and processing work. No business action occurred. On the next normal turn, review the current queue and original evidence before accepting anything.
- **Cleanup.** The heartbeat still displayed `ACTIVE` after the command. The owner paused it, verified the pause and deleted it. Automatic expiry remains unknown. No additional expiry trial is needed to evaluate recurring pickup.

## Heartbeat evidence and timing choice

OFFICEASSIST reviewed the deleted diagnostic through supported Desktop metadata. The initiating item distinguishes `userMessage` from the scheduled `agent` event named `automation_run`. The current turn ID and status are available through `read_thread` and the thread's project through `list_threads`. The [reported event format](#officeassist-heartbeat-format) exposes the actual invocation time. The prompt and configured recurrence cannot establish which original occurrence fired.

**Approved for development.** `InvocationWindow` is the only scheduled entry rule. The event's actual invocation fixes one Eastern quarter hour. Under the local lock, check both the event time and the current time before reserving a new review. Both must fall inside the first five minutes of that same window, or the first minute at 11 PM. Skip missing, future, stale or duplicate observations. A due time alone cannot authorize entry.

At 8:02 AM, one turn can open the 8:00 review. Another at 8:03 cannot repeat it. At 8:05, the window closes to new reviews. An 8:02 event first handled at 8:15 cannot move into the next window. The five-minute limit applies to starting a review. An admitted session can consider independent items individually until the quarter ends or direct work takes priority. Finish any action in progress to a safe checkpoint.

A delayed heartbeat first invoked at 8:02 can use the 8:00 opportunity even if it was originally due at 7:45. It reviews the current queue once without replaying missed intervals. Unprocessed requests stay in the shared queue for normal direct work or the next opportunity. Desktop may still start additional model turns. Scheduler behavior and cost remain unverified.

### Desktop evidence for the current command

[InvoiceEntryDesktop.ps1](InvoiceEntryDesktop.ps1) checks the results of `list_threads` and `read_thread` against the command requesting pickup. [Codex tool hooks](https://learn.chatgpt.com/docs/hooks#tool-coverage) can supply tool events but have incomplete coverage. The [Interrupt hook](https://learn.chatgpt.com/docs/hooks#interrupt) reports an interrupted main turn. Its timing relative to the next manager write is unverified. The absence of an interruption cannot establish continued authority.

On December 25, a WVE metadata check during a 16-second local command showed the newest turn in progress. The command ID appeared in history only after exit. Verify process identity from the supervisor's child handle and the original command association. Use Desktop for the current room, project and turn. The observation applies to WVE only.

1. **Host requirement.** A trusted provider must associate the actual local tool results with the exact command in the same session and active turn. The development reader expects `PostToolUse` for the two Desktop tools and `PreToolUse` for the command. Verify these event names, field locations and call ID correlation on OFFICEASSIST before binding them. Revoke the observation on interruption, completion or a change of turn. Never use a prompt, pasted JSON, a user-writable cache or an environment variable alone as authority. Keep the provider unavailable until this is established.
2. **Room and turn.** Check unarchived local Codex history for the exact active Invoice Entry room in Wiki Files. Request the newest turn only. Follow its item cursors to the first item. Keep ordinary tool outputs off. If the initiating output is needed, limit output to a single item on the earliest page. Reject any unrelated output request, gap, mixed turn, duplicate item or ambiguous initiator. Read the event metadata only from the verified starting item.
3. **Before effects.** The owner rechecks the origin after selection, before acceptance, before starting processing and before returning authority to proceed. A changed turn stops work. After a receipt, retain the original receipt and ownership for reconciliation. The provider must supply a current observation each time. Rechecking an unchanged cached result cannot establish that the turn is still active.
4. **Remaining evidence.** The historical fields are known. The open issue is whether the host can deliver trustworthy current events and revocations to the running helper. Do not repeat the scheduled read, install a hook, open a worker connection or register a schedule under development approval.

### Checking the previous command inside the room

[The in-chat reader](invoice-entry-turn.cjs) has access to two read operations only. It uses the active local project listing and current turn pages. It checks the initiating event, then verifies the room and turn again. It requests output only for a single confirmed heartbeat item at the start of the turn. It accepts the documented metadata as simple XML fields, optionally inside one `automation_run` element. A different envelope needs review. Keep user messages, commands, tool output and receipt details out of reports.

For a receipt continuation, require the same active turn and exactly one new command. All earlier command IDs must remain in order, even if Desktop splits the history into different pages. The added command must match the acceptance command ID, working folder, completed status and numeric exit code zero. A missing, extra, reordered or failed command prevents this continuation. Reconcile the previous outcome by its original ID. Never accept it again.

In one reader session, retain the original frozen result from `readInvoiceTurn` before acceptance. Supply that exact object as `before` with the expected turn, mode, scheduled automation ID if applicable, and command ID on the next read. The reader consumes the baseline once. It retains the ordered IDs in memory only. Copies or saved results cannot resume a check. The separate PowerShell guard retains only fingerprints. It computes the expected history when it records the receipt and checks it before the next queue read and again before processing.

On December 25 both WVE and [OFFICEASSIST](invoice-entry-turn-check.md) confirmed completed command metadata in a direct turn. The [offline fixture](../tests/test-invoice-entry-turn.cjs) covers the reported OFFICEASSIST heartbeat fields, changed commands, multiple pages and a changed turn. The reader has no shell capability. It cannot prove that a different machine ran the intended command or stop a command already underway. Its result always carries `approved=false`. Never feed a model-supplied result to the guard as an authenticated observation.

### One operation at a time

Use the existing owner chat to check the current turn immediately before and after each command. The [owner procedure](recipient-operations.md) requires identity checks on every invocation. A continuously supervised child is one possible implementation. This alternative treats one authorized manager transition and its exact readback as a single operation. It cannot cancel a write after launch.

1. Keep one local owner reservation through the handoff. Check current project, origin, actual turn, approved schedule binding when applicable, window, local identity and the exact reviewed request before starting. A direct request can ask for a yield at a safe boundary. Preserve the separate manager lock and exact version check.
2. Use `openInvoiceStep` with current Desktop access and the reviewed queued item's IDs, payload hash and version. Keep the result in memory. After the single acceptance command exits, use `verifyInvoiceStep` with its real exit status and private reply. The helper supplies a narrow projection from the canonical Get it already performs. The reader compares command history, request, dispatch, payload, destination, receipt and version. Keep these values out of user reports.
3. Only a matching receipt can advance this observation to the second command. Require the owner's independent identity, lock, eligibility, version, approval and priority checks again. Verify the processing command in the same turn against the unchanged receipt. A missing reply, intervening command, changed record or lost session consumes the observation. Reconcile the original ID without replay. If a direct request or expiry caused a verified yield, preserve the receipt and end the opportunity.
4. `ReceiptObserved` and `ProcessingObserved` are read-only findings. An actual business action still needs its own approval and evidence. No code here launches a shell or grants permission to the PowerShell helper. The remaining integration is to bind one approved command at launch, using the live local turn and existing execution controls. Until that integration is verified, keep the launch path unbound.

### Command lifetime in development

This section describes the separate supervisor implementation. Its live host requirement applies to that implementation only.

The in-memory collector in [InvoiceEntryDesktop.ps1](InvoiceEntryDesktop.ps1) accepts an ordered sequence for one verified Invoice Entry turn. A local history result and every page of the current turn belong to one command. When the command starts, the collector drops the raw results and exposes only a copy of the matched identifiers, event type, status and timing fields. It checks the command ID on every lookup.

A matching command completion clears that observation. Another command in the same turn needs fresh results and distinct call IDs. An interrupt, stop, session end, changed turn, conflicting command or malformed event closes the collector. An interrupted action still requires reconciliation under the existing owner rules. Clearing the observation never clears an owner lock or receipt.

[InvoiceEntryCommand.ps1](InvoiceEntryCommand.ps1) connects a supervising process to one Windows PowerShell child through its private input and output streams. The [offline child](../tests/Test-InvoiceEntryCommandChild.ps1) uses a simulated manager. The parent supplies simulated Desktop results. Launching a process or redirecting its input cannot establish Desktop identity.

1. The trusted parent must verify the approved command before launch, own its process handle and bind it once through `New-IeCommandSession`. Keep the command channel separate from regular output. No owner tokens, record data or instructions belong on it.
2. At each boundary the child supplies a new random value, increasing sequence and its process ID. The parent verifies the process against its handle. While waiting for the next question, service lifecycle events and maintain a single pending read. There is no deadline between questions. In development the child waits two seconds for a fresh answer to each individual question. This limit does not time out a manager operation.
3. After each question the supervisor must independently obtain new local history and newest-turn results. Restrict the turn read to one item, with outputs off and preview length zero. Return the challenge and the two results to `Assert-IeCurrentDesktop` inside the supervisor. Reused tool calls, a wrong project, an inactive room or a changed turn fail verification. The challenge correlates one answer with one request. It cannot authenticate a caller that controls both sides.
4. Process any interruption before replying. Close on loss of the child, bad data, a missed answer or loss of the host. Never reopen from history. If a write could already have started, retain ownership and reconcile that exact item. A positive check cannot cancel a later write atomically.

**WVE observation on December 25.** A running local PowerShell console command requested two fresh checks of the current WVE chat. Desktop returned the active room and turn each time. The first reply took 9.614 seconds including the initial terminal wait. The second took 0.600 seconds. This establishes that two-way communication was possible in that WVE session. The console route would miss the private channel's two-second deadline on the first reply. Keep terminal input outside the authorization path. A copied observation, a matching challenge or a longer timeout cannot prove who supplied it.

**Live integration remains unbound.** The missing capability is a trusted OFFICEASSIST host that can supervise the exact command and independently query its own Desktop session during that command. The available WVE tools do not reach that session. A command hook by itself does not supply this capability. Resume this integration only when a supported host can provide both operations. Do not set up a polling service, reuse the diagnostic ID or infer identity from a shell argument.


### OFFICEASSIST heartbeat format

The completed December 24 diagnostic was due at 3:52:00 PM EST. Its invocation was `2026-12-24T20:52:20.008Z`, or 3:52:20.008 PM EST. The reported position `$.turns[1].items[0]` identifies that historical sample only. For a new command locate the beginning of the verified current turn.

| Location within the initiating item | Use |
| --- | --- |
| `namespace` and `name` | Require the JSON strings `agent` and `automation_run` respectively. |
| `output.text` | Read the XML elements `automation_id` and `current_time_iso` inside this JSON string. Verify the ID independently and preserve the timestamp offset and fractional seconds. |

The report did not include a complete XML envelope. The synthetic fixture covers sibling elements and one enclosing `automation_run` element. Reject duplicate, misplaced, truncated or malformed fields. An absent time skips admission. Never scan user messages or instructions for these tags. The deleted diagnostic's ID cannot authorize recurring pickup.


## Protecting direct and scheduled work

On December 24, OFFICEASSIST confirmed that `officeassist-morning-email-summary-and-instruction-monitor` was active in the expected Email Monitor thread, with 62 daily opportunities from 7:45 AM through 11 PM Eastern. The report contained no actual starts or finishes around a busy interval. The scheduler could skip, delay, overlap or replay a check. Leave those behaviors unknown and close the configuration review.

**Design decision for development.** A missed check may wait until the next regular opportunity. The request stays in the shared queue. Never create a second request or a backlog of catch-up work. Keep ordinary Invoice Entry activity available while recurring deployment is off.

- Direct and scheduled work must use the same protection before accepting or resuming an item and through any external action. The manager's short receipt lock ends before invoice work begins. Never hold the shared queue lock across that work.
- If a scheduled check finds the owner busy, cannot establish exclusivity, or cannot establish that its scheduled time is still current and unused, it should exit without taking work. Direct instructions have priority at the next safe stopping point. A payment, posting or send already underway must be reconciled before another turn can repeat it.
- Release exclusive ownership after a verified outcome or a saved checkpoint. A wait for approval or a linked result leaves the item pending and frees the room for unrelated work. After an interruption, reconcile the affected item against its original records before resuming it. Elapsed time alone never authorizes replay.

### Development implementation

[InvoiceEntryOwner.ps1](InvoiceEntryOwner.ps1) uses the Desktop reader and [InvoiceEntryGuard.ps1](InvoiceEntryGuard.ps1) for both entry paths. The live skill does not call them. Only the offline fixture supplies simulated host evidence and a schedule binding. By default `Get-IeHostChannel` is unbound and `Get-IeScheduleBinding` has no approved automation ID. A normal invocation stops before queue access or state creation.

1. Require [verified turn identity and timing](#heartbeat-evidence-and-timing-choice) for each operation. Only the host's current `automation_run` event can open a scheduled review. Only a verified `userMessage` can use the direct path. Preserve the owner's existing normal procedure during development.
2. During an approved installation only, prepare one protected directory at `C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging\InvoiceEntry`. Initialize it once. Development schema 2 uses a window start and a digest of the last admitted scheduled turn. It rejects the earlier development schema. No production migration has occurred. Check the path, account, permissions and links. Never reset missing or damaged state. Reconcile interrupted ownership before release. An old token cannot authorize a new turn.
3. Use `Invoke-IeOwner Review` for room pickup. Direct work outside the queue must supply the complete verified `-DirectKeys` on both Review and Begin. Use the existing business key formats, including `mail/<id>`, `invoice/<vendor>/<number>`, `period/<vendor>/<period>` and `packet/<id>` as applicable. A source match returns `ReviewExisting`. Reconcile that exact original instead of starting a parallel request. Missing references, uncertain aliases or an unresolved prior effect require owner review.
4. Reserve before the first queue read, including empty checks. Busy, stale or duplicate checks stop. Direct work can request a yield at the next safe boundary. A busy file lock alone does not prove the yield was recorded. Review merges protected aliases and current `-BlockingMessageId` values with existing pickup checks. Unfinished work must have the exact Email Monitor source, valid receipt and no open deferral. `NoSelection` describes this review only.
5. Keep the token private. Verify the returned message, version and parent through exact Get and the owner's source and approval checks. Call `Begin` with the same token, exclusions, direct keys if applicable and `-EvidenceReviewed`. A change of identity, eligibility, dependency, local evidence or version invalidates the review. `Cancel` releases only an unstarted review. `Skip` uses the saved reason's digest and the expanded ID exclusions to review another item in this opportunity.
6. Each `Begin` can make at most one central change. For a queued request, the manager checks acceptance under lock and the owner verifies the exact saved receipt. `ReceiptVerified` is an intermediate stop. It rotates the token and retains the same turn and window. Use a fresh command after [checking the previous command](#checking-the-previous-command-inside-the-room). Call `Begin` with the new token, `-AcceptedMessageId`, unchanged exclusions and `-EvidenceReviewed`. Verify that the same receipt is eligible in the full duplicate and dependency index. New arrivals cannot replace that record. `StartProcessing -RequireReviewedStart` checks the accepted version and owner under lock. An existing Processing item retains its receipt and history. Only `InFlight` permits the owner's separately authorized business procedure. All effect paths must participate before cutover.
7. After saving a verified outcome or wait, use `Checkpoint` with the evidence digest to release, or `Continue` with the digest and current exclusions for fresh selection. Keep waiting and completed IDs excluded. Check the returned status. A direct request or expired time ends scheduled continuation. `RelatedWork` requires an explicit review of the link. A write exception leaves ownership in place. Reconcile the original record and verify the prior operation has stopped. If the outcome is still uncertain, use `Isolate` with verified evidence to set aside the affected keys and release the room. It ends this opportunity. A later independent item may proceed. Recovery after a lost token requires separate proof the previous actor and operation stopped, exact reference and evidence. Never age out a live operation or clear a transport hold.

**Queue reads.** With no prior or isolated keys, the ordinary queued path uses the manager's verified review and exact record and parent versions. It avoids an extra owner scan at review and again at acceptance. The manager still scans for review, recheck and locked acceptance. A separate receipt continuation needs fresh checks of unfinished work. Direct work and protected aliases keep the full comparison. No performance result for OFFICEASSIST has been measured.

**Several waits in one review.** The guard carries forward the combined key digests from each skipped or checkpointed item. Exclude matching requests and their aliases before selecting the next item and when rechecking it in `Begin`. A changed selection still stops the action. These temporary exclusions end when the owner releases the session. The original holds, protected items and saved waits remain authoritative. Continue supplying known blocked IDs for other dependencies.

**Direct priority.** An arriving direct request can ask for a yield. Check `yield_recorded` on a busy reservation. A new scheduled reservation never waits. A direct reservation, an existing token transition or a stopped review release can wait briefly for a local file handle, with a 500 ms waiting budget. No queue write is repeated. At the last verified point before acceptance, starting processing or handing work back to the owner, check for a yield or window end. If one is pending, save the verified version and release. If a manager call already began, verify its outcome first. A saved receipt stays valid. Never infer a safe stop from a missing reply or from elapsed time.

**Stopped read-only work.** If the token was lost, independently establish that the owner stopped and save the evidence. Use `Inspect` to match the exact owner reference and phase. `ReleaseReview` requires that reference, `-ExpectedPhase Scanning` or `Review`, `-StoppedVerified` and the evidence digest. The guard checks the match under lock and revokes the old token. A phase change, wrong reference or `InFlight` state prevents release. For an uncertain operation, use the existing reconciliation procedure.

Only references and digests belong in local guard state. Keep original evidence and the decision context in the owner's existing operational records. Neither a digest nor a review flag proves approval. The caller must verify the source, authority, prior actions, checkpoint and stopped status. This integration performs no invoice, payment, filing or email operation.


Offline verification in 64-bit Windows PowerShell 5.1 covers [transitions and missed checks](../tests/Test-InvoiceEntryGuard.ps1), [competing processes](../tests/Test-InvoiceEntryGuardRace.ps1) and [receipt and resumption](../tests/Test-InvoiceEntryGuardPickup.ps1). The pickup test includes the two-process checks for normal direct and scheduled entry, interruption, disconnect, silence, a changed turn after acceptance, a stale answer, the wrong process, replay, a malformed reply, completion after processing starts and a reused Desktop call. No additional Email Monitor settings check or live collision is needed.

## Before any deployment

1. Require Wes's separate deployment decision for this exact scope. Use the existing Invoice Entry chat locally on OFFICEASSIST. The [production plan](production-plan.md) preserves the separate worker pause. Require verified [owner procedures](recipient-rollout.md), the Doc Scan hold, the Capital One retirement and the disabled task. Review the shared guard integration and revised prompt together. Coordinate between turns with both owners.
2. Check for an existing matching schedule, including paused entries. Preserve its ID and settings for recovery. Do not duplicate it or revive an old backup monitor. Require one existing-chat heartbeat for the exact project and thread. Leave Email Monitor, other chats and Windows Task Scheduler alone. The [Desktop scheduling guide](https://learn.chatgpt.com/docs/automations) documents existing-chat schedules and unattended sandbox restrictions. Require local evidence for timing, busy-turn behavior and the approved manager access path. A successful interactive read cannot establish unattended access.
3. Compare the proposed settings and exact prompt with local readback before enabling. Check weekday, weekend and daylight-saving dates. Reject extra starts, a fixed UTC offset, a standalone job, overlapping runs or unknown ownership. If the local app cannot represent this window or if the owner requires a wider startup sweep, keep the schedule off and report the difference. Never approximate with overnight runs or a prompt-only time guard.
4. After any separately approved activation, verify the target and first natural turn. Check that a quiet run leaves records alone or that an independent real item receives exactly one verified receipt and a traceable disposition. Observe a busy interval without forcing an extra turn. Do not manufacture a message or repeat a send. Record the approved schedule and its actual ID in the registry through the authorized owner. Keep access and business exceptions visible.
5. On a wrong target, overlap, unexpected unrelated action, repeated access failure or duplicate risk, stop new pickup, preserve evidence and pause only this exact heartbeat under the deployment authorization. Restore any prior approved settings only after verification. Leave all receipts, business effects and holds intact. Reconcile an uncertain action by its original ID.

## Review evidence

The [Invoice Entry skill](../../../skills/invoice-entry/SKILL.md) includes wider startup duties. The proposed trigger explicitly limits its own turn to the two-room route. The [manager](../RecipientPickup.ps1) protects pending work with exact owner and version checks. The [Email Monitor timing specification](../../../Project%20Rooms/Email%20Monitor/config/email-monitor-health.json) supplies the Eastern window. Historical exported schedules do not prove current OFFICEASSIST configuration.

From `tools/pr-messaging`, run `node release/invoice-entry-schedule.cjs` to preview the target, start times and prompt digest. Run `node tests/test-invoice-entry-schedule.cjs` for the offline comparison. Neither command reads any live service, registers an automation or authorizes activation.

For a later independent readback, pipe a local review JSON object into `node release/invoice-entry-schedule.cjs --compare`. Supply the observed `machine`, `project`, `owner_thread`, `source_thread`, `kind`, `time_zone`, `recurrence` (daily), `interval_minutes`, complete `prompt`, `schedules` count, and verified Boolean `allow_overlap` and `catch_up`. Include `timing`, `admission_minutes` and `closing_admission_minutes` from the verified owner policy. Each entry in `days` contains an Eastern `date` in YYYY-MM-DD form and the ordered `starts_utc` for that date in ISO UTC seconds with a Z suffix. Never substitute predicted settings for missing observations. The result covers supplied dates only. Missing evidence remains unverified.
