# Project Room Messaging Destination Manifests

Each dispatchable Project Room must have one canonical JSON manifest in this folder. The filename should use the matching skill slug, such as `create-pr.json`.

## Mandatory Readiness Gate

New Project Rooms begin with `"dispatchable": false`. Keep the deployed room disabled throughout validation. Document the approved sender, operation, evidence, limits, decision owner and required return for each direction. A partner name alone grants no authority. Create PR checks the following before proposing promotion.

1. The exact task id is recorded in the Project Room README, `Agents and Automations Registry.md`, and Jean's dispatcher routing map.
2. The manifest records the exact Project Room, skill, task id, and execution machine.
3. The exact Project Room/task identity is registered on that execution machine with `tools\pr-messaging\Register-ProjectRoomMessagingClient.ps1`.
4. The normal Codex Windows profile on that machine has authenticated access to `\\WES-VIDEOEDITOR\BYH-PRMessaging$`.
5. A synthetic message is created with `Manage-ProjectRoomMessage.ps1`, `StartAttempt` is written before exactly one task notification, and the destination writes `Accepted`, `Processing`, and `Completed` under the exact registered identity.
6. For a cross-machine destination, the execution computer has one verified machine-local dispatcher task/heartbeat and completes an unattended lifecycle initiated from another computer without manual pasting or direct user activation.
7. On the exact execution computer, the pre-promotion check below exits successfully with `promotion_eligible=true` while `ready=false`. This result permits review of the candidate. It does not enable delivery.

If any check fails, use `Pending messaging registration - not dispatchable` in the Project Room README, registry, routing map, and setup report. A task id by itself is not messaging readiness.

### Validation-Ready Exception

After checks 1–4 and before the authorized synthetic run, set `messaging_readiness.status` to `validation_ready` with `dispatchable: false`. Reserve one exact `validation_message_id`. For a remote route first verify the machine-local dispatcher and its separate task, then record its task ID, automation ID or deterministic worker name and transport kind, cross-machine source, and `manual_intervention: null`. Only this synthetic record may be notified. Explicitly deny business authority in the authorization and payload and record no action in both payload and terminal data. Preserve the validation hash, attempt ID, verified UTC timestamps and one notification. Confirm independent evidence of unattended delivery before recording `manual_intervention: false`. No second validation message is needed between stages.

## Required Manifest Fields

Use schema version 2 for newly created or newly validated manifests:

```json
{
  "schema_version": 2,
  "project_room": "Example",
  "skill": "example",
  "task_id": "exact-task-id",
  "dispatchable": false,
  "execution_machine": "EXACT-COMPUTER-NAME",
  "owned_actions": [],
  "accepted_message_types": ["request", "question", "status", "decision", "result", "improvement"],
  "related_project_rooms": [],
  "limitations": [],
  "messaging_readiness": {
    "status": "pending",
    "machine_registration_verified_at_utc": null,
    "host_access_verified_at_utc": null,
    "validation_message_id": null,
    "lifecycle_completed_at_utc": null,
    "notification_count": 0,
    "dispatcher_task_id": null,
    "dispatcher_automation_id": null,
    "cross_machine_source": null,
    "manual_intervention": null
  }
}
```

Do not store credentials, tokens, passwords, SMB secrets, or copied payloads in a manifest.

## Two-stage readiness check

Use the same verified synthetic record and normal profile on the destination for both stages. The example is a cross-machine route. Omit `-RequireCrossMachine` only for a strictly local check. A local pass cannot certify remote readiness.

```powershell
& "C:\Codex\Wiki Files\tools\pr-messaging\Test-ProjectRoomMessagingReadiness.ps1" `
  -ProjectRoom "Example" `
  -TaskId "exact-task-id" `
  -ReadmePath "C:\Codex\Wiki Files\Project Rooms\Example\README.md" `
  -ManifestPath "C:\Codex\Wiki Files\config\pr-messaging-manifests\example.json" `
  -Stage PrePromotion -RequireCrossMachine
```

1. **Before promotion** run the command above. Require exit 0, `readiness_prerequisites_passed=true`, `promotion_eligible=true`, `dispatchable_declared=false` and `ready=false`.
2. **After approval** set `status=ready` within `messaging_readiness` and `dispatchable=true` in a separate candidate copy. Repeat with the candidate path, `-Stage Final` and the same cross-machine requirement. Require exit 0, `readiness_prerequisites_passed=true`, `dispatchable_declared=true` and `ready=true`. For a remote route require `cross_machine_evidence=true` on both checks.
3. **At rollout** publish only the verified candidate under the release authorization and verify the installed bytes and final status. If either check fails, keep the destination pending. The validator changes nothing. Preserve existing registrations on conflicts. Never enable a live destination to get a passing preflight.
