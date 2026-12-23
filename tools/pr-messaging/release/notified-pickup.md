# Receiving a request after an automatic notification

Development review, December 23, 2026. The [installed owner procedure](recipient-operations.md) stays in force. The new [notification evidence check](NotifiedPickup.ps1) runs only against supplied snapshots. It has no live caller, schedule, queue connection, receipt writer or authority to run a room.

## Why the current worker must stay disabled

The installed owner procedure requires the disabled 0.4.16 task and unchanged journal, markers and holds. It accepts a verified original Queued record with zero attempts during a legitimate owner turn. A dispatcher claim would first change that record to Delivery Attempted and create a Pending attempt. Simply enabling the task would invalidate the local evidence and prevent that request from passing the current owner procedure.

The current Invoice Entry reservation also covers the entire destination for automatic notifications. Both the dispatcher hold check and the outstanding journal check apply. Independent requests can still enter through normal owner turns. Keep the existing hold, uncertain record and dependencies protected. Do not open a room to bypass a hold.

## Contract for the single machine worker

1. Before changing the deployed procedure, require a reviewed local release, trusted current CLI binding, verified room readiness from the same Desktop session, and a permitted destination. Empty or protected work needs no model turn. Reconsider outstanding queued work on later passes, including arrivals after the owner's final check. A busy room keeps its current work.
2. Use the existing atomic claim and one verified submission. Preserve the attempt ID, exact marker, raw adapter output and journal. An uncertain submission remains for reconciliation. Never generate a second notification to resolve uncertainty.
3. On receipt of a signal, wait for the worker to release its lock before reading local evidence. The future reader must verify the installed release, machine and owner identity, access controls, registrations, current configuration and hash, complete journal, holds, marker inventory, per-attempt CLI result, and a consistent canonical inventory including former tasks and linked parents. Never take evidence from the prompt. Missing or incomplete input must stop the reader.
4. Evaluate the supplied snapshots with `Get-PrNotifiedPickupReview`. A matching, verified receipt yields `AlreadyReceived`. A matching destination hold yields `DestinationHeld`. A single confirmed first submission with consistent identity, timeline, dependency and duplicate checks yields `SubmissionConfirmed`. All three results carry `approved=false`. Other conflicts stop the review. The checker accepts only the observed Desktop route and the exact manager path used by the live adapter.
5. Before enabling this path, the owner still needs a guarded acceptance operation. It must verify the source and scope, compare fresh local evidence and the same message, attempt and parent versions under lock, mark that one attempt Delivered and save one bound receipt in the same atomic record write. Verify the readback before starting work. If another owner turn already accepted it, return that status. Never reset a claim to Queued or fall back to ordinary acceptance.

## Verification boundary

Run [Test-NotifiedPickup.ps1](../tests/Test-NotifiedPickup.ps1) in Windows PowerShell 5.1 and PowerShell 7. The fixtures exercise confirmation, a late signal, conflicting or uncertain evidence, a held destination, protected or related work, and independent arrivals. They exercise no actual worker, CLI, Desktop session or business operation.

The [production plan](production-plan.md) excludes per-room scheduled checks. A temporary in-chat schedule would be a separate decision for Wes and OFFICEASSIST. It would start turns even when nothing is waiting. No such exception is active under this review.
