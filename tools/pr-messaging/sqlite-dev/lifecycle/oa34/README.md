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
the builder, client template, closure check, runtime verifier and protocol. The builder checks the two
parent inventories and the lifecycle authority and schema separately.
The other scripts here are test-only. Never copy a simulation to OA.

The prepare command takes source and recipient thread UUIDs, then their
distinct 16-character lowercase hex workspace suffixes, then the approved
lowercase inventory digest, setup JSON file path and its independently
approved lowercase SHA-256. Require an OA Desktop observation of both
project memberships, local unsynced roots and READY-only setup turns.
Use only two fresh test projects. Record compact UTF-8 JSON without BOM
or trailing newline. Use keys machine (OFFICEASSIST), test (OA34), source
and recipient in that order. Each room contains project, thread and turn
(distinct lowercase UUIDs, turn is the setup turn) and workspace (full
assigned path). Keep these private files outside both workspaces and Git.
The approval must come from WVE review of that exact setup, never from
hashing the client-supplied mapping at launch.

Immediately before execution, independently read the mapping again from
Desktop on OA and supply this fresh observation in the same format through
`-ObservedSetup` using an absolute local C drive path. Never copy the
expected mapping as an observation. Stop if that readback is unavailable.
The client checks the observation against the pinned digest before Send
and before each grant and queue invocation. It cannot query Desktop or
independently authenticate the room. Desktop verification remains external.
The returned private temporary directory contains a one-use HostWVE package
and bound client template. Preserve the metadata and verify both inventories.
The client expects the exact isolated OA 31 dependencies at the original
staging path. Stop on drift.

OA 34 alone pins the x64 Primary Runtime 26.1216.1161.0. Before setup,
verify the OA 34 inventory against the independently reviewed digest.
From the verified OA 34 directory under normal OfficeAssistLogin,
dot-source `./runtime.ps1` and call `Confirm-OA34Runtime` before and after
checking the OA 31 dependencies. Both calls must pass on OFFICEASSIST.
These checks inspect registration, manifest, signature, path and executable
bytes without invoking Node. The rendered client repeats them. WVE results
cannot replace OA verification. Never change the installed CLI configuration
or accept a different runtime automatically.

After the second runtime check, dot-source `./cli.ps1` from the same
verified directory and call `Test-OA34Cli` in that PowerShell process.
It verifies the unchanged original OA test configuration (26.1212.4238.0)
and 0.4.15 verifier, then uses a separate in-memory development pin for
Store package 26.1215.2850.0. The installed configuration and original
test file must remain unchanged. The approved CLI and Node executables
share signer thumbprint E49E91C012D2EB8F796D1BA92AE23880F2779FFA.
The static check never invokes the CLI. Stop on any drift. Only a later
separately authorized run may use the bound client for delivery.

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
the fixed sequence over one trusted connection. Processing commits before
WVE issues the random challenge required in started and completed. The
client locks first-leg evidence against writes before committing completion
and rechecks it before reverse authorization and submission. The final OpenAttempts
frame additionally carries the source confirmation digest. The host
records it in source_seen and verifies from another SQLite connection.
An ordinary status read cannot substitute for that final frame.
The bridge withholds the last response until the database audit succeeds.
AwaitingWveClosure is provisional. Require a matching WVE summary with
closureVerified true after exact-name absence readback. The offline suite
simulates enumeration outcomes only. Compare both summaries and the two
Desktop delivery turns before declaring success.
Preserve evidence on any failure. No backup, automatic recovery, live
routing, credentials, service, scheduler or release changes are included.
