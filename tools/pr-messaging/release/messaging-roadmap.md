# Project Room messaging roadmap

Wes set this direction on December 26, 2026. Use it after the [Doc Scan integration](doc-scan-pickup.md). This is a development backlog. Inclusion here grants no routing permission, business authority, deployment approval or scheduling authority. Verify actual room names and identities against [the manifests](../../../config/pr-messaging-manifests/README.md) before implementing any path.

## One shared system

Use the existing authoritative WVE records, manager, [Workflow IDs](workflow-tracking.md), receipts, deferrals and room registry. Extend the registry with directed permissions. For each permitted operation record the source, destination, supported message types, required evidence, limits on authority, responsible owner, completion condition and required return. Identify the reverse result separately. A partner listed in one direction does not automatically authorize the reverse or every operation. Keep room-specific business checks with the owner. The PR Messaging Dispatcher provides transport and diagnostics only.

Each operational room should be able to acknowledge the exact instruction, delegate an authorized step, report progress and completion, request a decision from Wes, verify his decision and resume, and report failures or unresolved dependencies. Give each handoff its own stable message and dispatch IDs under one workflow. Distinguish queued, accepted, completed and verified business effects. Keep exceptions with their source context, responsible room and next decision. Continue unrelated eligible work individually. Reconcile uncertain actions before any repeat. Dashboard shows the decision and a safe route to the original evidence in the owning room.

## Shared room validation

Use one validation procedure for new or moved rooms. The [WESSTUDIO review](studio-pickup.md#jeans-return-route) is the first implementation. The [isolated worker](RoomValidationWorker.ps1) and [two-stage readiness checker](../Test-ProjectRoomMessagingReadiness.ps1) share the same evidence requirements. Automatic onboarding and production activation remain separate.

| Scope | Reuse and verification |
| --- | --- |
| Machine | Verify the dispatcher identity, normal account, signed CLI, package and manager versions, task settings and transport ownership. Reuse the review for unchanged components. Recheck the bindings before a live change. A machine's read check does not prove another machine's access. |
| Room | Create PR verifies the exact registration, task, skill, routing, permitted operations and return contract. A protected draft stays separate from live files. Check the reviewed ID and hash and one unattended lifecycle under the destination identity before proposing promotion. |
| Message | Keep the existing receipt, approval, dependency and duplicate rules. Defer affected work individually. An unresolved destination attempt still blocks a conflicting notification. Reconcile uncertainty before any replay. |

The [review helper](RoomReviewCopy.ps1) accepts separately approved bytes and digest for an unused, disabled validation manifest. After confirming a normal local profile, no earlier copy and a location outside synchronization and live state, Create PR can use `New-PrReviewCopy` for a new review. It creates a private, digest-named folder under local application data with permissions set at creation, uses a new file only, and checks user and SYSTEM access and readback. It never installs or replaces a manifest. Leave a partial or existing artifact in place for inspection.

The [validation helpers](RoomValidation.ps1) take evidence as input. `Get-PrValidationHealth` evaluates an existing Health response field by field without accessing the queue. `Get-PrValidationScope` checks a single synthetic route against the full inventory. `New-PrValidationClaimPlan` checks the local journal, owner, guard, holds, markers, results and spool for conflicting evidence. `Assert-PrValidationClaim` compares a fresh claim with independent readback and rejects a second attempt, identity changes or a new conflict. Keep room-specific allowlists and any stricter local baseline in the caller.

Each machine supplies its approved identities, configuration, inventory, locks and transport operations. Reuse the [single-record procedure](studio-pickup.md#single-unattended-return-check) for each eligible route. Keep both general recovery loops out of the validation run. Retain the manager's independent check under lock, the durable guard and a permanent submission marker. Never infer an empty inventory from unavailable evidence. The [offline tests](../tests/Test-RoomValidationWorker.ps1) verify refusal of repeat attempts and preservation of unrelated work. Passing them grants no live authority.

### Recipient check for isolated validation

These checks apply to `ObservedDefaultSocket`. The December 30 Jean permit is spent. Missing observations never authorize switching transports.

1. Verify the unused synthetic record, local registration, conflicts, authority and delivery history first. Use the [shared Desktop check](DispatchReadiness.ps1) with opening disabled. The machine supplies trusted project and workspace pins independently of the message. One authenticated session must show the exact unarchived task idle twice, unchanged complete history, zero active turns and a complete empty notification list. A scheduled Dispatcher turn establishes only the sender's origin.
2. Return `Deferred` before creating the private directory if the room is unloaded, busy, already has a pending notification, or evidence or time is insufficient. No claim, retry, deep link, alternate route or new queue follows. Continue independent work under its existing rules.
3. Bind the session, room and history to the message, dispatch ID, payload, registration digest and attempt in `guard.json`. Repeat the observations immediately before claim and after independently rechecking the claim, before submission. If either check changes, stop and preserve the guard. A confirmed claim stays claimed for reconciliation. Never reuse the directory.
4. Verify the endpoint before writing the exclusive marker. Record the exact command and attempt digest. Require a matching CLI result and [acknowledgment](RoomValidationAck.ps1). The observer and submission use separate connections. A race is still possible. Only the recipient can write the authoritative receipt and result.

### Isolated activation on WESSTUDIO

The [new Jean proposal](studio-pickup.md#before-any-live-validation) is offline and unapproved. Only a fresh `SingleSyntheticWithActivation` permit can select [this path](RoomValidationActivation.ps1). It grants no production or scheduling authority.

1. Require the [verified local host](LocalActivationHost.ps1), signed CLI, pinned Jean thread and project, normal profile and a locked Windows session. Reject any process, user or machine `CODEX_HOME` override, control socket or ambiguous host. Recheck before claim, submission and activation. Lock observations cannot establish continuous lock, an idle thread, an empty pending list or unattended pickup.
2. Allow one local `queue --thread <id> --message <notice>` submission under the original claim and exclusive marker. No socket fallback. Require the exact CLI acknowledgment, queue ID, marker and saved result. Save `proof.json` before considering activation. Wait until 30 seconds after submission completes. A verified receipt ends the check without opening the thread.
3. Only an unchanged pending claim within the warning window and under ten minutes old can proceed. [Reserve the opening](QueuedActivation.ps1) by exclusively creating and flushing `activation-<attempt_id>.json`. Recheck the owner, host, claim, lock and time budget before asking the signed app to open `codex://threads/<Jean task ID>` once. Opening may change the visible window or mark the thread read. A failed final check, crash or uncertain launch spends the reservation. Never replay the submission or opening.
4. After a requested or uncertain opening, check only that record up to eight times with delays of 5, 5, 10, 15, 20, 20, 20 and 20 seconds. Start no read at or after 120 seconds. Stop on a receipt, changed or unreadable evidence, or insufficient time. Delivery requires the matching authoritative receipt and consistent lifecycle events. An opening request cannot establish what loaded the thread. Completion, unattended execution and service readiness require separate evidence.

## Development order

Wes prioritized [Jean Wright and Create PR](studio-pickup.md) before the QuickBooks handoff. Verify both directions using one existing setup request, its own receipt and one linked result. The December 26 OFFICEASSIST report verified installation of the Doc Scan release. Its first normal live pickup is still separate evidence.

| Order | Path | Evidence to obtain |
|---|---|---|
| 1 | Doc Scan → Invoice Entry | One real packet, one accepted receipt, verified outcome and any required return. Preserve original scan and prevent duplicate filing. |
| 2 | Invoice Entry → QuickBooks | Define the approved accounting handoff and verify sequential processing with one linked return. An invoice approval alone grants no posting or payment authority. |
| 3 | Email Monitor → operational rooms | Validate automated intake, source preservation and follow-up without duplicate notifications. |
| 4 | Jean Wright ↔ operational rooms | Verify direct delegation, acceptance, escalation and return to Jean. |
| 5 | Dashboard ↔ operational rooms | Show what needs Wes, retrieve the original context and route an authorized decision back to the right owner exactly once. |
| 6 | Remaining specialized paths | Add direct paths when a specific dependency warrants them. Use Jean Wright for other authorized routing in the meantime. |

Reuse the common checks for each new route. Test its business-specific requirements and one representative end-to-end outcome. Track remaining eligible work, unresolved exceptions and time to acceptance. A room can be registered while unattended pickup remains unverified.

## Universal paths

| Project Room | Proposed reach |
|---|---|
| Jean Wright | Every operational room |
| Dashboard | Every operational room requiring Wes's intervention |
| Email Monitor | Every room receiving instructions or documents by email |
| Create PR | Every room requiring creation, modification or retirement |
| Manager | Every room assigned work through Manager |

## High-priority operational paths

| Project Room | Proposed direct partners |
|---|---|
| Doc Scan | Invoice Entry, Email Monitor, IRS, Properties |
| Invoice Entry | Doc Scan, Email Monitor, QuickBooks, Manager, Marketplace, Properties |
| QuickBooks | Invoice Entry, IRS |
| Email Monitor | Invoice Entry, Doc Scan, Manager, Lowes Order, Brynda Suit, Gracious Millionaire, REI BlackBook |
| Manager | Invoice Entry, Email Monitor, General Contractor |
| Marketplace | Invoice Entry, Facebook Engagement |
| Lowes Order | Email Monitor, Manager, General Contractor |
| Properties | Invoice Entry, CMA Report, Template to Project, Contract for Deed |

## Real estate and finance

| Project Room | Proposed direct partners |
|---|---|
| Contract for Deed | Credit Worthiness Evaluator, Amortization, Properties, Email Monitor |
| Credit Worthiness Evaluator | Contract for Deed |
| Amortization | Contract for Deed, Property Trade Evaluation |
| CMA Report | Properties, Property Trade Evaluation |
| Property Trade Evaluation | CMA Report, Amortization, Properties |
| Operating Agreements | Entity Relationship, IRS |
| Entity Relationship | Operating Agreements, IRS, Estate Documents |
| IRS | QuickBooks, Invoice Entry, Doc Scan, Entity Relationship |

## Construction and design

| Project Room | Proposed direct partners |
|---|---|
| General Contractor | Manager, Properties, Lowes Order, Invoice Entry |
| Smart House | Home Assistant, House Render, LED Lighting, General Contractor |
| House Render | House Render - Haig Point, Smart House, Jennys Drawings |
| Jennys Drawings | House Render, General Contractor |
| Bathroom Fixtures | General Contractor, Lowes Order |
| LED Lighting | Smart House, Home Assistant, Lowes Order |
| Template to Project | Properties, Invoice Entry |

## Infrastructure and administration

| Project Room | Proposed direct partners |
|---|---|
| Computers | Codex Environment, Network Roadmap, Investigate Computer |
| Codex Environment | Computers, Sync Github, Network Roadmap |
| Network Roadmap | Computers, Codex Environment, Home Assistant |
| Admin Wiki Maintenance | Create PR, Sync Github, SOPs, AIOS |
| SOPs | Create PR, Admin Wiki Maintenance |
| Gracious Millionaire | Email Monitor, REI BlackBook |
| Facebook Engagement | Marketplace, REI BlackBook |

## Create PR registration

Keep registration mandatory at creation. [Create PR](../../../skills/create-pr/SKILL.md#mandatory-messaging-readiness-gate) already requires the exact thread and machine, room documentation, Jean routing, a manifest, local registration and verified readiness. Extend that checklist to include authorized callers, operation types, return obligations and intervention handling. Preserve pending, non-dispatchable status until the checks and approvals pass. Block conflicting mappings before replacing an existing registration.

Use the [two-stage readiness check](../../../config/pr-messaging-manifests/README.md#two-stage-readiness-check). Require `promotion_eligible=true` while dispatch is disabled. After approval, require `ready=true` on the separate enabled candidate and verify the deployed copy. Use the same validation record for both checks. Record proof of unattended execution separately.

See [[Project Room Messaging Rule]], [[Project Room Delegation Contract]] and the [current rollout plan](production-plan.md).
