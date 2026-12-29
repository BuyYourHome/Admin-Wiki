# Development & QA kickoff

Wes asked Jean to start the iterative development proposal discussed in Dashboard. The goal is for Wes to specify the outcome once, without carrying scripts and test results between rooms. This is a development pilot, not a change to the operating rules for every room.

## First handoff

Create PR owns finding or setting up one Development & QA room, its skill and its dedicated chat. Jean owns the business objective and the return to Wes. Development & QA will coordinate each test and revision; the implementing room owns its code. WVE retains ownership of the dispatcher rollout. The person or room implementing a change cannot be its only reviewer.

## Charter from Wes - December 29

Work alongside the current PR Messaging development and deployment, not on its critical path. Create PR owns one canonical room package, matching skill, one dedicated Codex task on **WESSTUDIO**, registry and routing entries, and messaging registration when supported. Use the standard delegation, confirmation, file ownership and completion rules. Report package creation and messaging readiness separately. This brief preserves Wes's instructions; it does not create the room, change the queued request or grant new transport authority.

### Modes and responsibilities

| Mode | Deliverable |
| --- | --- |
| Develop | An authorized new assignment with a named implementing PR and testable acceptance criteria. |
| Improve | An improvement to existing behavior with a baseline, scope and success measure. |
| Review | Independent findings tied to the exact implementation revision. |
| Test | Functional, acceptance and regression results with reproducible evidence. |
| Iterate | Findings returned to the implementing owner, followed by correction and independent retest. |
| Validate | Criterion-by-criterion verdict with exceptions and release status kept separate. |
| Monitor | Assignment status, iteration, dependencies, blockers, next owner and result. |

**Recommended architecture:** Start with one coordinator on WesStudio, not a permanent reviewer task on every computer. WesStudio owns requirements, architecture and acceptance management. OFFICEASSIST tests operational behavior, usability and workflows. WES-VIDEOEDITOR supplies independent technical review, infrastructure validation, reliability and performance tests. Assign an existing qualified reviewer and tester for each job; if WVE authored the change, choose an independent reviewer instead. A second process on another machine is not independent review by itself. If no independent owner or supported route is available, report the gap. Bring evidence of recurring unmet need to Wes before adding reviewer tasks or automations.

### Assignment and iteration contract

| Record at | Required fields |
| --- | --- |
| Intake | Unique assignment ID; original objective and authorization reference; implementing PR, developer, independent reviewer and tester; requirements, exclusions, dependencies, development/test environments, baseline, measurable acceptance criteria and usage budget. |
| Each round | Iteration number; source commit and relevant artifact fingerprints; findings and severity; corrections or documented reason for revisiting a failed approach; test results, evidence and outstanding decisions. Keep prior rounds. |
| Close or escalate | Criteria passed/failed; independent verification of each correction; unresolved findings; next owner or exact decision; final validation and release status; one correlated report to Jean for Wes. |

The owner implements; the reviewer evaluates the exact revision; the tester runs the acceptance and regression cases. Return failures to the owner with expected versus observed behavior. A fix produces a new revision; retest it rather than carrying a prior pass forward. Close only on independent evidence, not on implementation completion. No concurrent edits to the same owned files or duplicate assignments.

Cap each assignment at five rounds; escalate after two consecutive rounds with no measurable improvement against the agreed criteria. Stop sooner for an exhausted budget, ambiguous requirements, a consequential decision, or an approval boundary. Set the budget before work starts: for a small synthetic pilot, a proposed planning ceiling is one implementation, one review and one test turn per round (at most 15 substantive turns), within a stated time or usage cap. No new spend or automated retry is authorized. Preserve financial, security and production gates even on a passing result.

### Git, transport and visibility

- Keep one implementation owner and use the existing Admin Wiki Git rules. Review and test isolated copies of the same recorded commit and package; record the environment and fixture. A different hash or material environment mismatch invalidates the affected test. Reviewers return findings rather than editing the owner's files. Identify the last known-good revision and evidence, integration owner, rollback trigger and verification before recommending release. No global Git-policy change, new branching strategy, automatic rollback or deployment.
- Reuse the existing [workflow tracking contract](../../../tools/pr-messaging/release/workflow-tracking.md) for root and child IDs, immediate parents, immutable dispatches and correlated returns. An assignment ID identifies the whole job; individual messages retain their own IDs, hashes and receipts. Map iteration, role, source revision, findings, severity, decisions and evidence references into the reviewed message payload design rather than creating a parallel queue or status database.
- Reuse the existing SQLite authority where applicable; do not substitute a new authority for the current records. The following questions are prepared for the existing WVE dispatcher development owner, not represented as delivered requirements or validated production capabilities.
- Dashboard proposal only: project assignment, current round, owner, last verified evidence, outstanding decision and release status from the authoritative records. A missing feed means unknown, not zero work. No Dashboard registration or implementation as part of setup.

| Capability | Evidence today | What the synthetic pilot must prove |
| --- | --- | --- |
| Correlation and dependencies | Existing workflow reference binds root, immediate parent, dispatch and hash. | Link implementation, review and test to the exact round; a missing required branch prevents closure. |
| Findings, decisions and retests | Requests, decisions and results exist. A transport receipt is not a QA verdict. | Round, tested revision, severity, verdict, evidence and next owner survive the round trip. A stale revision, wrong parent or self-only signoff cannot validate the change. |
| Completion and automatic resumption | The monitored-return contract calls for one linked result and a recorded continuation. The Jean return route is pending. | Restart after receipt but before processing the result: resume once, preserve the previous findings, issue no duplicate assignment and verify the final evidence before reporting completion. |
| Delay, recovery and intervention | Existing rules distinguish queued, ambiguous, deferred and waiting-for-Wes states. | A timeout reports a wait; it never replays an uncertain side effect. Enforce iteration/budget limits and route one exact consequential decision to Wes. |
| Visibility | The existing read-only workflow view distinguishes incomplete evidence from completion. | Show who acts next, iteration and source revision; reconcile the displayed counts to the same underlying records without a second queue. |

**Continuous improvement:** The supplied section 8 ends at "eventually identify improvement". Its remaining scope is pending the original text. Do not infer recurring scans, automatic new assignments, additional approvals or rollout from that fragment.

## First pilot to prepare

Use a disposable Doc Scan to Invoice Entry handoff. No production invoice, real held destination or existing uncertain attempt is test material. Before execution, identify the implementing room, an independent reviewer, the OA test operator and WVE infrastructure contact, their available test routes, the fixture, and the approved usage ceiling. Do not start a live transport test or incur new spend on the strength of this brief.

| Scenario | Passing evidence |
| --- | --- |
| Normal handoff | One synthetic notification, one durable attempt and one matching recipient acknowledgment. Acceptance is not invoice completion. |
| Lost reply or restart | Recover the original attempt by ID without resending. A matching acknowledgment yields one receipt; missing or conflicting evidence stays held. |
| Unrelated eligible work | An uncertain fixture item remains unchanged while a separately authorized, unrelated synthetic item completes its handoff once. |
| Review finds a defect | Record the failing case, the owner's revision and the independent rerun. Keep both results; a code change alone does not close a finding. |

Each round records the parent and child IDs, owner, revision, failed or passed criterion, evidence, and next decision. Stop when the criteria pass independent review, after five rounds, after two consecutive rounds without measurable progress, or sooner on a budget or authority limit. Return the evidence and smallest unresolved decision to Jean. Do not enroll Dashboard, change schedules, pins or holds, or deploy the result.

## Waiting for Create PR

- Parent dispatch: `devqa-kickoff-20261226-001`. Setup request: `prmsg-jean-createpr-devqa-kickoff-20261226-001`.
- Workflow: `wf-850703cbfb0b6d4dedad04385c55fefa7ea975169c5a72a07bbf581eea46a49b`. Original payload SHA-256: `8ff51267ff244e02ebbfad5691c68d42669c673cfc32221cd5c18d402e6d4e31`.
- December 29 readback: authoritative and queued, zero attempts, no receipt or result. Jean's WESSTUDIO manifest is pending and not dispatchable. The [Studio pickup procedure](../../../tools/pr-messaging/release/studio-pickup.md) reserves this original request for Create PR's first eligible pickup after rollout. Do not replay, separately notify, use a substitute task, or treat the charter as a second setup request.
- Destination: Create PR on WESSTUDIO, task `019fdc5e-a1da-7e10-b388-a3be3830ac89`. Return to Jean on WESSTUDIO, task `019e8e54-f8c3-7233-88dd-e1dffd79c9a6`.
- Verify the acceptance and exactly one linked setup result against the original request. Expect the owning task ID, room and skill references, actual readiness and any unmet prerequisite.
- Once the setup result is verified, Jean can pass the December 29 charter and pilot brief to the verified owner on the supported route. Compare the returned package with the charter, note any missing deliverables and route only the outstanding design work. The original setup request is not proof that the later charter was received.

Source: [Dashboard discussion](codex://threads/019fc52f-858a-72e1-926b-a0f6fbf0fd89), proposal turn `01a2b44f-2698-7021-a42a-91648103743d` and pilot discussion `01a2b452-118a-7632-af82-625337b245db`.
