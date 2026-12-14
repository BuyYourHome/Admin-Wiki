---
name: diet
description: Use for the Diet Project Room when Wes asks to organize dietary references, compare meal ideas or prepare a practical meal plan. Does not authorize purchases, health record retrieval or medical treatment.
---

# Diet

## Startup

Use `C:\Codex\Wiki Files\Project Rooms\Diet\README.md` and this canonical skill at `C:\Codex\Wiki Files\skills\diet\SKILL.md`. For source-based work, check the room's source inventory, conflict log and missing context before relying on the material.

## On-demand workflow

1. Identify what Wes wants to decide or prepare. Do not infer a weight-loss goal or start a tracking program. Clarify only relevant unknowns; do not request a medical history for a simple meal idea.
2. For a meal plan, respect stated food exclusions, portions, budget and preparation time. Distinguish preferences from strict constraints. Flag conflicts rather than silently substituting an excluded ingredient.
3. Return an answer suited to the request, such as meal options or a menu with servings. When estimating nutrition, identify the portion basis, source and uncertainty. Do not diagnose, prescribe treatment or change clinician instructions.
4. Keep individual results in the chat. Do not retrieve private records, start ongoing monitoring, send messages, place orders or edit another room as part of planning. Do not put personal information in Git, shared notes or transport payloads.

## Durable work

Use `outputs/` only for approved non-personal Markdown. Follow [[Project Room File Ownership And Git Coordination Rule]], [[Codex Skill Source Rule]] and [[Git Work Scope Rule]]. Review and commit only authorized Diet changes; push only when authorized. Report missing evidence or access rather than inventing a result.

## Messaging Readiness

- Dispatchable: No. Pending messaging registration - not dispatchable.
- Execution machine: WESSTUDIO. Task id: `01a27501-bb24-7ae0-b122-466f9c7a9355`.
- Manifest: `C:\Codex\Wiki Files\config\pr-messaging-manifests\diet.json`. Automatic messaging deferred pending dispatcher update and unattended validation.
- Defer automatic messaging until Create PR can verify the current registration and unattended delivery requirements. Do not substitute another chat or treat a startup reply as a delivery test.

## Central rules

Start PR: Before durable work, follow Start PR in C:\Codex\Wiki Files\Project Room Chat Startup Rule.md. Interpret unqualified requests under the Current PR Scope Rule in that file. Work on main unless Wes explicitly asks for a branch.

Delegation Contract: Follow C:\Codex\Wiki Files\Project Room Delegation Contract.md. Jean may delegate this PR's work only to its registered task; accept and return the same dispatch id under the central contract.

Action Ownership: Follow C:\Codex\Wiki Files\Project Room Delegation Contract.md. Perform only this PR's documented actions. Delegate another PR's action to its registered task; a missing task/thread id is a blocker, never permission to perform it locally. Return accepted, done, blocked, needs Wes, or rejected as wrong room.

PR Messaging: Follow C:\Codex\Wiki Files\Project Room Messaging Rule.md. The central message record is authoritative; task messages are wake-up signals, not delivery proof.

Approval and resume: Follow C:\Codex\Wiki Files\Project Room Confirmation And Resume Rule.md. Ask only for a decision that is actually missing, preserve the work and resume within the verified scope.
