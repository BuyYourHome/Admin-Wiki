# OA 34 local candidate

Use a trusted Git checkout and Node 24 with PowerShell 7. Start in this
directory. Only the following commands are for local rehearsal.

```
node --test test.cjs ../../canary/canary.test.cjs ../../cross-machine/protocol.test.cjs
pwsh -NoProfile -NonInteractive -File ../Test-Lifecycle.ps1
```

The tests parse the Windows scripts without launching them. The integrated
trial runs the shared PowerShell flow with simulated identity and CLI checks,
child standard streams and disposable SQLite. Child processes write send,
acknowledgments, processing, completion and seen evidence. The trusted client
relays it. No standalone chat authentication is claimed. The earlier
[OA 34 plan](../OA34.md) remains the setup and reconciliation contract.

## Review before any use on OA

Verify the checkout including the builder before executing it. Independently
approve the SHA256SUMS digest and generated artifacts. The inventory covers
the builder, client template and protocol. The builder checks the two
parent inventories and the lifecycle authority and schema separately.
The other scripts here are test-only. Never copy a simulation to OA.

The prepare command takes source and recipient thread UUIDs, then their
distinct 16-character lowercase hex workspace suffixes, then the approved
lowercase inventory digest. Validate Desktop membership, local unsynced
roots, and READY-only turns separately. The program cannot verify Desktop
membership. Use only the exact two fresh projects specified by Wes.
The returned private temporary directory contains a one-use HostWVE package
and bound client template. Preserve the metadata and verify both inventories.
The client expects the exact isolated OA 31 dependencies at the original
staging path. Stop on drift.

After separate approval the source initiation turn alone creates send
in its empty workspace with exactly the UTF-8 task string from the bound
policy, no BOM or newline. The other workspace must remain empty.
Record UTC just before host launch. The render command takes the generated
directory, approved client template digest, host run ID and that UTC
timestamp in ISO format with milliseconds and Z. Start within 60 seconds.
Client deadline is 295 seconds after that timestamp. Host cutoff is 300
seconds. Require independent review of the rendered client before use.
If time is insufficient, stop. Never retry a partial exchange.

The host checks the transport SID on each frame. Role assignment follows
the fixed sequence over one trusted connection. The final OpenAttempts
frame additionally carries the source confirmation digest. The host
records it in source_seen and verifies from another SQLite connection.
An ordinary status read cannot substitute for that final frame.
Compare both summaries and the two Desktop turns before declaring success.
Preserve evidence on any failure. No backup, automatic recovery, live
routing, credentials, service, scheduler or release changes are included.
