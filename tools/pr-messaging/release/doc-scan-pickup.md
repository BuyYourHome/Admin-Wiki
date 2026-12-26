# Doc Scan pickup development

On December 26, 2026, Wes authorized development alongside the [Email Monitor and Invoice Entry rollout](production-plan.md). The [preview](DocScanPickup.psm1) uses supplied records in memory. It cannot claim, accept, wake a chat, file a scan, submit a packet or alter a schedule. The current two-room release stays in place.

## One request at a time

| Sender | Receiving owner | Proposed review |
|---|---|---|
| Email Monitor | Doc Scan | A combined legacy scan needs splitting. Retain the original SharePoint source and email reference. |
| Doc Scan | Invoice Entry | Review one structured packet and its filed document. Invoice Entry owns duplicate review, allocation, approvals and workbook validation. |
| Invoice Entry | Doc Scan | Return the verified outcome of the exact packet request when Doc Scan owns follow-up. |
| Doc Scan | Email Monitor | Return the verified scan outcome when Email Monitor owns follow-up. |

For example, Email Monitor sends a combined scan. Doc Scan accepts the request, starts processing and preserves the source, page ranges and resulting document identities. If Invoice Entry must review a packet before Doc Scan can finish, Doc Scan records the child ID, owner, expected result and next action. The parent stays in Processing. Invoice Entry can review the exact linked child. Its result lets Doc Scan reconcile that packet and finish the remaining scan work. If required, Doc Scan then returns its own result to Email Monitor. Each owner verifies its own evidence before closing its part.

No room needs to wait in a polling loop. A deferred decision on that scan protects its dependent work. Other eligible records can continue. A result conveys evidence only. Preserve the original email or scan, prior actions, responsible room, reason and exact decision for Wes in the owner's existing records. Keep sensitive details off the Dashboard.

## Preview inputs and limits

Run [the offline checks](../tests/Test-DocScanPickup.ps1) with PowerShell 5.1 or 7. They construct fictitious records in memory. The only exported function, `Get-PrDocScanPlan`, takes a room, a complete set of records and an evidence object shaped like the existing owner evidence. Supply additional blocked IDs and prior effects when available. It returns at most one candidate for review in creation order, plus protected references and reasons. Empty results say nothing about previously accepted work. This preview has no way to attest that input history or external evidence is complete.

The field names below are proposals for the compact message. The [invoice packet](../../../Project%20Rooms/Invoice%20Entry/working/invoice-packet-schema.md) remains in SharePoint. The canonical message also requires its existing authorization, evidence reference, immutable hash, endpoints and event history.

- Each request includes a summary and a completion mode of `route-and-return` or `route-and-monitor`. Use the latter when the sending owner must resume.
- `SplitCombinedScan` identifies the original using `scan_reference`. Never replace or move a legacy original merely to recover it.
- `ReviewPacket` identifies Doc Scan as the source workflow. Include packet ID, packet version, record count, confidence, `packet_reference` and `saved_document_reference`. Carry warnings separately. Review corrections, uncertain confidence and superseded versions individually. A child of a split must bind the exact processing parent by message ID, dispatch ID and payload hash.
- Use a tenant SharePoint site URL plus an item ID or drive-relative path. Include the content hash for retained bytes. The preview compares known hashes, item IDs, paths, packet IDs and existing owner keys against earlier requests, including former destination tasks. Supply prior filing or handoff identities as `PriorEffects` entries with the affected room and corresponding locator or packet ID. A prior filing must prevent a second filing while still allowing a verified result to be reconciled.
- For monitored returns, include the exact parent link, hash, dispatch ID, terminal state, summary and whether an action occurred. Require a matching accepted receipt, terminal result, author and unique link. Do not infer authority from the outcome.

## Before production

1. Check a real Email Monitor and Invoice Entry outcome under the current rollout. Confirm any required result and actual business evidence. Confirm the local Doc Scan heartbeat target and the next appropriate owner turn without changing the schedule.
2. Compare the proposed pointers with actual sender formats in the owning rooms. Preserve existing IDs and formats. Review the source log, page boundaries, packet contents and retained files separately. The preview does not open files or decide whether a scan has already been filed. A new or revised packet cannot authorize a second obligation.
3. Integrate the exact directed routes in the owner inventory, evidence checks, accepted-work review and locked manager recheck together. Never expand the worker's two-room map to enable this. Revalidate both parent and child versions, dependencies, local evidence and previous effects before a receipt. Leave the separate Dispatcher lookup, retired notices, Doc Search and Jean routing alone. Never replay an uncertain action.
4. Obtain separate rollout approval and coordinate an idle window. Use the existing Doc Scan chat. Preserve direct work and verify one normal request with its durable receipt, outcome and any required return. No new worker, schedule or queue is part of this development.

## Sources and differences

The [Doc Scan modes](../../../Project%20Rooms/Doc%20Scan/working/doc-scan-modes.md), [legacy source recovery rule](../../../skills/email-monitor/SKILL.md#legacy-teams-source-recovery-rule), [Doc Scan handoff rules](../../../skills/doc-scan/SKILL.md) and [delegation contract](../../../Project%20Room%20Delegation%20Contract.md) govern the work. The [registry](../../../Agents%20and%20Automations%20Registry.md) lists a weekday Doc Scan heartbeat. That listing does not confirm the local schedule. Older references to an Invoice Entry backup heartbeat do not establish unattended pickup. The current manager filters its inventory to two rooms and assumes a single peer. A published module alone would not change those limits.
