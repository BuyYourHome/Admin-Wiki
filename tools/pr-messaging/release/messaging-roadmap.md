# Project Room messaging roadmap

Wes set this direction on December 26, 2026. Use it after the [Doc Scan integration](doc-scan-pickup.md). This is a development backlog. Inclusion here grants no routing permission, business authority, deployment approval or scheduling authority. Verify actual room names and identities against [the manifests](../../../config/pr-messaging-manifests/README.md) before implementing any path.

## One shared system

Use the existing authoritative WVE records, manager, [Workflow IDs](workflow-tracking.md), receipts, deferrals and room registry. Extend the registry with directed permissions. For each permitted operation record the source, destination, supported message types, required evidence, limits on authority, responsible owner, completion condition and required return. Identify the reverse result separately. A partner listed in one direction does not automatically authorize the reverse or every operation. Keep room-specific business checks with the owner. The PR Messaging Dispatcher provides transport and diagnostics only.

Each operational room should be able to acknowledge the exact instruction, delegate an authorized step, report progress and completion, request a decision from Wes, verify his decision and resume, and report failures or unresolved dependencies. Give each handoff its own stable message and dispatch IDs under one workflow. Distinguish queued, accepted, completed and verified business effects. Keep exceptions with their source context, responsible room and next decision. Continue unrelated eligible work individually. Reconcile uncertain actions before any repeat. Dashboard shows the decision and a safe route to the original evidence in the owning room.

## Development order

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

The [readiness checker](../Test-ProjectRoomMessagingReadiness.ps1) reports `readiness_prerequisites_passed` separately. Its overall `ready` flag and successful exit require `dispatchable=true`. In a future change, provide a distinct pre-promotion check for pending rooms and verify the final status again after authorized promotion. Record proof of unattended execution separately. Never flip the dispatchable flag merely to make a preflight pass.

See [[Project Room Messaging Rule]], [[Project Room Delegation Contract]] and the [current rollout plan](production-plan.md).
