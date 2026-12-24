# Invoice Entry scheduled pickup on OFFICEASSIST

**Development only, December 24, 2026.** Wes approved preparation and one supervised read. The diagnostic has ended. No recurring Invoice Entry schedule is active. Deployment requires a separate decision.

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
| Existing services | Leave Email Monitor unchanged, dispatcher 0.4.16 disabled, and both permanent holds intact. |

The owner checks the existing shared queue. This needs no worker connection to Desktop. The schedule supplies a turn only. The manager still verifies the original request and writes the receipt. A delivery request for Email Monitor remains its own linked record. A callback or later decision is a separate item. Each requires its own evidence.

## Proposed heartbeat prompt

This block preserves the reviewed timing proposal. It references only procedures already included in the reported OFFICEASSIST rollout. It lacks the development guard and cannot be used for cutover as written.

```text
Check for Email Monitor work in this existing Invoice Entry chat only. This scheduled turn is limited to that intake and its directly linked follow-ups. Skip general startup sweeps, unrelated queue cleanup, portal closures and workbook backfill. The schedule supplies no business approval.

Before queue access, verify OFFICEASSIST, non-elevated OfficeAssist\OfficeAssistLogin, Wiki Files at C:\Codex\Wiki Files and the actual Invoice Entry thread 01a03956-fa4f-77c1-9ab7-f709e5f1174e. Honor Wes's pauses, read-only limits and direct work. Skip if another turn is working, an action is still executing or the check starts outside 7:45 AM through the 11:00 PM minute Eastern. Never interrupt, stack runs or replay missed checks. Stop and report any identity or access mismatch.

Follow the installed Invoice Entry skill and C:\Codex\Wiki Files\tools\pr-messaging\release\recipient-operations.md. Use its guarded manager path and verify identity on every call. Keep dispatcher 0.4.16 disabled. Preserve the Capital One and Doc Scan holds, their dependencies and all unresolved attempts. Never send a wake-up, start a worker, change scheduling or permissions, or retry uncertainty.

Review one independent request, decision or result from OFFICEASSIST Email Monitor 01a03956-fe55-7f62-9c0a-17c18f763320 at a time. Use ReviewPickup and exact Get. Verify authorization and the originating email or document, invoice period, parent, corrections, packet, Teams work status and prior effects. Exclude protected or unverifiable items for this turn and continue independent work. Use AcceptPickup only for the exact reviewed version and verify the saved receipt before StartProcessing. On a stale selection re-evaluate. On an uncertain write or external action reconcile the original ID before continuing that item. Never use ordinary Accept for this route.

Continue only authorized steps under the owner's approval and output rules. Check existing linked delivery requests and actual delivery evidence before resuming. Keep a healthy wait in Processing with its child ID, owner and next check. Never duplicate an email, posting or request. Preserve genuine blockers individually. Recheck after each completion or deferral and once before going idle. Reuse the current snapshot where possible. Stop polling when empty. If work runs across a later interval, finish safely or checkpoint. Do not start another item after the window closes.

Review previously accepted or processing work separately with Get-ProjectRoomWork.ps1. Verify the exact Email Monitor source, Invoice Entry owner, receipt, dependencies and prior effects through Get before resuming. Exclude unrelated or waiting IDs from selection without changing those records. An empty pickup list alone cannot establish an empty backlog.

End quietly on an empty or unchanged check. Report verified progress briefly. For a new blocker give the owner, originating email or document, sender, date, prior actions and next step. If Wes must decide, ask one specific YES/NO question. Report loss of access or inconsistent evidence as unknown coverage. Never treat failure as an empty queue.
```

## Operating boundaries

- **Direct work takes priority.** Use only the existing owner thread. A manager lock protects one receipt. It cannot serialize later business work across two turns. Require the local scheduler to prevent competing runs and discard missed ticks. Treat a queued turn that does start as a fresh opportunity only if it is current and safe. Never repeat an earlier selection from memory. An unexpected overlap suspends further rollout.
- **Review scope.** Follow the [owner procedure](recipient-operations.md) for each request. An empty review plus unchanged waits or protected items needs no routine message. [Accepted work selection](../Get-ProjectRoomWork.ps1) filters by destination. Verify the source and receipt again. Supply unrelated and waiting IDs as `-BlockingMessageId` for this turn only. If queue evidence cannot be trusted, stop the check. A single verified exception leaves independent work eligible.
- **Time and cost.** The last valid start is the 11:00 PM minute. Do not truncate an action in progress. A later arrival can wait until the next morning or an earlier direct session. A 15-minute cadence does not guarantee a receipt within 15 minutes. Concurrent Email Monitor intake can arrive just after a check. Do not add another poll or create a new queue.
- **Business authority.** Keep the owner's source review, approval, duplicate, accounting, payment, filing and email rules. Existing approval must still match the exact item. Preserve a receipt even when later work requires a decision. Never equate an empty pickup, receipt or queued child with completed business work.

## Scheduled read on December 24, 2026

OFFICEASSIST reported that the existing Invoice Entry chat ran the 3:52 PM EST diagnostic unattended. The command ran from 3:53:44 to 3:54:17 PM EST and exited 0. The 33 seconds measure the command only. The start time of the chat turn and its prior load state were not reported.

- **Execution.** The normal OfficeAssistLogin account used 64-bit Windows PowerShell 5.1 with `RemoteSigned` confined to the review process. The default policy checks passed before and after. The deployed [manager](../RecipientPickup.ps1) completed one `ReviewPickup`. This verifies unattended read access only.
- **Work.** One queued item qualified for review and two were protected. The aggregate counts do not identify the protected records or their causes. They exclude previously accepted and processing work. No business action occurred. On the next normal turn, review the current queue and original evidence before accepting anything.
- **Cleanup.** The heartbeat still displayed `ACTIVE` after the command. The owner paused it, verified the pause and deleted it. Automatic expiry remains unknown. No additional expiry trial is needed to evaluate recurring pickup.

## Protecting direct and scheduled work

On December 24, OFFICEASSIST confirmed that `officeassist-morning-email-summary-and-instruction-monitor` was active in the expected Email Monitor thread, with 62 daily opportunities from 7:45 AM through 11 PM Eastern. The report contained no actual starts or finishes around a busy interval. The scheduler could skip, delay, overlap or replay a check. Leave those behaviors unknown and close the configuration review.

**Design decision for development.** A missed check may wait until the next regular opportunity. The request stays in the shared queue. Never create a second request or a backlog of catch-up work. Keep ordinary Invoice Entry activity available while recurring deployment is off.

- Direct and scheduled work must use the same protection before accepting or resuming an item and through any external action. The manager's short receipt lock ends before invoice work begins. Never hold the shared queue lock across that work.
- If a scheduled check finds the owner busy, cannot establish exclusivity, or cannot establish that its scheduled time is still current and unused, it should exit without taking work. Direct instructions have priority at the next safe stopping point. A payment, posting or send already underway must be reconciled before another turn can repeat it.
- Release exclusive ownership after a verified outcome or a saved checkpoint. A wait for approval or a linked result leaves the item pending and frees the room for unrelated work. After an interruption, reconcile the affected item against its original records before resuming it. Elapsed time alone never authorizes replay.

### Development implementation

[InvoiceEntryGuard.ps1](InvoiceEntryGuard.ps1) is a library with no automatic entry point. It never calls the manager or a business tool. The [integration fixture](../tests/Test-InvoiceEntryGuardPickup.ps1) demonstrates the sequence with real selection and receipt functions against a disposable local queue. Production does not import it.

1. At installation, initialize a single empty, protected local directory for this owner. Only the installer may initialize it. Each call must independently verify the actual account, host, thread, project and fixed directory. Reject links and any unexpected permissions. Never reset missing or damaged state, switch directories or restore a previous state automatically.
2. Use `Get-IeGuardExclusions` on the existing verified inventory. Merge those IDs with existing exclusions for review, acceptance and resumption. For a verified record use `Get-IeRecordKeys`. For direct work supply the same verified business references, including the source email, invoice, period or packet. Missing or ambiguous links require review. A match on any protected key sets the item aside.
3. Call `Enter` with the work keys and the actual turn type. For scheduled work require the scheduler's original UTC due minute. Never round the current time or trust a prompt as a substitute. The guard recognizes one Eastern quarter hour until the next slot, with the final 11 PM opportunity limited to that minute. It rejects a missing, early, stale or consumed slot. A busy check exits. No retry or catch-up.
4. Only `Acquired` returns a private token. Keep it within the acquiring turn. Recheck the source, authority, versions, prior effects and current keys before `Begin`. Only `Started` allows the guarded work to proceed under the original approval rules. A queued request still requires exact manager acceptance and verified readback. A resumed request keeps its original receipt. `Yielded` means the review ended before action. Never repeat a failed or uncertain operation.
5. Retain ownership during work across shell calls. A direct request that meets an active scheduled owner requests a yield. It cannot interrupt an action. At a verified stopping point pass the digest of the saved evidence to `Checkpoint`, or use `Next` for a freshly reviewed independent item. `Next` rotates the token, or releases the room if a direct request is waiting or the opportunity expired. Always check the returned status.
6. For an uncertain result, preserve the original evidence and use `Isolate` to protect the affected keys while releasing the room. Recovery without the token requires separate verification that the previous actor and external operation have stopped, the exact interrupted owner reference and saved evidence. `Resolve` requires the exact exception and new reconciliation evidence. It only clears the local exception. Neither operation changes the queue or either permanent hold.

The short file lock protects local transitions. The saved owner survives process exit. The state contains digests and references, with business evidence kept in the existing owner records. The library cannot infer who invoked it, authenticate a supplied timestamp, prove an operation stopped, or decide that a checkpoint is true. The owner integration must enforce those checks and protect all routes to the same external actions. Do not enable recurring pickup on the strength of the offline tests.

Offline verification in 64-bit Windows PowerShell 5.1 covers [transitions and missed checks](../tests/Test-InvoiceEntryGuard.ps1), [competing processes](../tests/Test-InvoiceEntryGuardRace.ps1) and [receipt and resumption](../tests/Test-InvoiceEntryGuardPickup.ps1). No additional Email Monitor settings check or live collision is needed.

## Before any deployment

1. Require Wes's separate deployment decision for this exact scope. Use the existing Invoice Entry chat locally on OFFICEASSIST. The [production plan](production-plan.md) preserves the separate worker pause. Require verified [owner procedures](recipient-rollout.md), both holds and the disabled task. Review the shared guard integration and revised prompt together. Coordinate between turns with both owners.
2. Check for an existing matching schedule, including paused entries. Preserve its ID and settings for recovery. Do not duplicate it or revive an old backup monitor. Require one existing-chat heartbeat for the exact project and thread. Leave Email Monitor, other chats and Windows Task Scheduler alone. The [Desktop scheduling guide](https://learn.chatgpt.com/docs/automations) documents existing-chat schedules and unattended sandbox restrictions. Require local evidence for timing, busy-turn behavior and the approved manager access path. A successful interactive read cannot establish unattended access.
3. Compare the proposed settings and exact prompt with local readback before enabling. Check weekday, weekend and daylight-saving dates. Reject extra starts, a fixed UTC offset, a standalone job, overlapping runs or unknown ownership. If the local app cannot represent this window or if the owner requires a wider startup sweep, keep the schedule off and report the difference. Never approximate with overnight runs or a prompt-only time guard.
4. After any separately approved activation, verify the target and first natural turn. Check that a quiet run leaves records alone or that an independent real item receives exactly one verified receipt and a traceable disposition. Observe a busy interval without forcing an extra turn. Do not manufacture a message or repeat a send. Record the approved schedule and its actual ID in the registry through the authorized owner. Keep access and business exceptions visible.
5. On a wrong target, overlap, unexpected unrelated action, repeated access failure or duplicate risk, stop new pickup, preserve evidence and pause only this exact heartbeat under the deployment authorization. Restore any prior approved settings only after verification. Leave all receipts, business effects and holds intact. Reconcile an uncertain action by its original ID.

## Review evidence

The [Invoice Entry skill](../../../skills/invoice-entry/SKILL.md) includes wider startup duties. The proposed trigger explicitly limits its own turn to the two-room route. The [manager](../RecipientPickup.ps1) protects pending work with exact owner and version checks. The [Email Monitor timing specification](../../../Project%20Rooms/Email%20Monitor/config/email-monitor-health.json) supplies the Eastern window. Historical exported schedules do not prove current OFFICEASSIST configuration.

From `tools/pr-messaging`, run `node release/invoice-entry-schedule.cjs` to preview the target, start times and prompt digest. Run `node tests/test-invoice-entry-schedule.cjs` for the offline comparison. Neither command reads any live service, registers an automation or authorizes activation.

For a later independent readback, pipe a local review JSON object into `node release/invoice-entry-schedule.cjs --compare`. Supply the observed `machine`, `project`, `owner_thread`, `source_thread`, `kind`, `time_zone`, `recurrence` (daily), `interval_minutes`, complete `prompt`, `schedules` count, and verified Boolean `allow_overlap` and `catch_up`. Each entry in `days` contains an Eastern `date` in YYYY-MM-DD form and the ordered `starts_utc` for that date in ISO UTC seconds with a Z suffix. Never substitute predicted settings for missing observations. The result covers supplied dates only. Missing evidence remains unverified.
