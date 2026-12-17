# SQLite dispatcher 0.1.0-dev.3 — one-shot development canary

The PR Messaging Dispatcher owns this opt-in extension to a5345482. The earlier
local and cross-machine simulator packages remain unchanged. This package
contains a real queue adapter. No command in this document authorizes delivery.
No installer, production route, recurring launch, migration or business work.

## Review and offline checks

Use a trusted clean checkout and Node 24 with no startup hooks. Verify the Git
commit and both inventories independently before execution. From sqlite-dev run

~~~powershell
node --test --test-reporter=spec regression.test.cjs cross-machine/protocol.test.cjs canary/canary.test.cjs
pwsh -NoProfile -File cross-machine/Test-PipeFrame.ps1
~~~

These exercise simulated identities and local files. The renderer test builds
inert script text for a random ID. Never execute test output. The earlier OA 32
canary took 45.807 seconds against a 44-second development goal. That run
predates this package. No installed runtime or scheduler behavior is certified.

## Separate approval required for each new run

1. Wes must approve one fresh, isolated, nonproduction project-backed recipient,
   one harmless synthetic notice and a five-minute Windows test endpoint. Record
   the approved thread and slot independently. Verify passive Desktop metadata,
   READY-only history, idle unopened status, and an empty unsynced local project
   C:\Users\OfficeAssistLogin\OA-Canary- followed by 16 random lowercase hex digits.
   Do not point at a real room. Neither GUID syntax nor an empty directory verifies
   project membership. Stop on drift, prior use or uncertainty.
2. Under the normal WVE identity run node canary/prepare.cjs prepare with separate
   arguments for the approved thread UUID, slot and independently checked lowercase
   SHA-256 of canary/SHA256SUMS. Preserve the returned JSON and generated directory
   outside Git. The builder verifies the dev.2 inventory and produces a fresh
   policy, message ID, payload hash, host inventory and bound client template.
   Recheck each binding against approval. Never rebuild to resolve uncertainty.
3. Use the generated directory only. Verify the complete inventory, trusted WVE Node
   path, registration, signer and SHA-256 before starting the generated
   cross-machine/Invoke-Development.ps1 in HostWVE mode with ApprovedTest,
   NodePath, NodeSha256 and the returned ManifestSha256 value (manifest).
   Capture WVE UTC immediately before launch in ISO milliseconds. Preserve logs.
   The generated host consumes started.once even on downstream failure.
   It admits the approved OA transport SID and validates each frame.
4. On READY use node canary/prepare.cjs render with the generated directory,
   original client digest, READY run ID and captured ISO UTC timestamp in order.
   Transfer Client.ps1 intact and communicate its digest independently. Verify
   that digest before execution. Require the unchanged separately staged dev.2
   package, development config and OA static verifier at the reviewed paths.
   Use normal non-elevated OA dispatcher PowerShell 7 with RemoteSigned, no
   transcripts or debug tracing. Run once with -ApprovedOneShot before cutoff.
   Never change pins, use a bypass, or issue a manual recipient prompt.
5. Require one committed attempt, one grant, one CLI reference, one token-bound
   report, one recipient-only acknowledgment and one matching stored receipt.
   Compare WVE host summary and SQLite audit with OA output and passive Desktop
   turn evidence. Check both held controls, zero business results, process exit
   and exact pipe absence. Preserve the private evidence outside Git. Stop after
   verification. Acceptance leaves business work unfinished.

## Limits

The worker retains the verified OA executable through authorization and queue
submission. WVE trusts that client check. Windows authenticates the transport
account. The collector declares the task, and recipient_turn remains null.
Independent Desktop corroboration is required. The client relies on existing
Windows network trust. Local users with the same rights could alter files.
The two logical roles use a single connection. No client reconnect is attempted.
The grant is private to the sender. The acknowledgment challenge goes to the
recipient. Console logs must exclude grants, pipe frames and raw requests.

On any disconnect, timeout, unexpected result or crash stop immediately. Preserve
the original fixture including SQLite sidecars, marker, host log and local files.
Inspect the exact existing attempt read-only. Never replay, rebuild, remove the
start marker or infer non-delivery from silence. The start guard is per directory,
not a machine-wide registry. Loss of local temporary storage, independent backup,
remote attestation, repeated production use and cross-run deduplication are outside
this development package.

The generated client checks exact response fields and scalar types. The CLI gets
a ten-second wait with at least 100 seconds left at launch. On timeout only the
launched CLI process is targeted for termination. That does not cancel a queued
message. Any unrecognized output, timeout or missing report leaves the attempt
for reconciliation. No raw CLI output is relayed.
