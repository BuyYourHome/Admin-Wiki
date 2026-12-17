# SQLite dispatcher cross-machine development package 0.1.0-dev.2

Prepared for review. No deployment or cross-machine run authorized by this package.
Base source is BuyYourHome/Admin-Wiki commit c43d1c6dac8f20a68fd43d7df479b5140d769d51.
The protocol wraps the unchanged dev.1 core. The Windows bridge adapts the OA 25–30
test transport to a fixed, one-delivery rehearsal. The core still reports dev.1.

## Inventory and verification

Use SHA256SUMS relative to the parent sqlite-dev folder. Inventory includes the
six base files required for operation and tests and the cross-machine scripts, tests and this guide.
Require an independently obtained manifest hash and compare all named files
before running the wrapper. Its internal check does not authenticate itself.
Use a private, trusted checkout. Reject unexpected code, missing files, reparse
points or a changed package. Do not run from a share. No npm installation.

For local testing only, use PowerShell 7 and Node 24.24.0 on Windows. From
sqlite-dev with the independently verified digest in $trustedManifestHash:

~~~powershell
.\cross-machine\Test-PipeFrame.ps1
node --test regression.test.cjs cross-machine/protocol.test.cjs
.\cross-machine\Invoke-Development.ps1 -Mode Offline -ManifestSha256 $trustedManifestHash
~~~

The frame tests use memory streams. The wire format permits one outstanding
UTF-8 JSON frame, at most 16,384 bytes followed by LF. The receiver uses a
16,385-byte buffer and rejects overflow, premature EOF and malformed UTF-8.
Offline connects child processes by standard streams only. It uses local Node
and a simulated transport identity. The local test does not authenticate Windows
peers, validate a remote executable or exercise named-pipe access.

## Separate approval required before any connected test

1. Review these scripts and the precise proposed test with Wes. Verify the
   trusted digest, registered runtime path, architecture, signer, package status
   and SHA-256 independently on each machine. Stop on drift. Neither this package
   nor a newly observed digest authorizes a new pin. Confirm Windows PowerShell
   policy permits the scripts in their normal PowerShell 7 launch contexts.
2. HostWVE and ClientOA require ApprovedTest plus the reviewed machine-local
   NodePath and NodeSha256 and trusted manifest digest. The switch records intent
   only. Keep the human approval record separately. The package has no persistent
   endpoint, installer, remote access setup, real CLI, or schedule controls.
3. WVE alone creates disposable SQLite state, two simulated held records and
   one synthetic handoff. The listener has one pipe instance and a five-minute
   cancellation deadline, plus bounded shutdown. WVE verifies the local account
   mapping and checks the Windows client SID on each request. The run ID is
   fresh routing metadata. It is not authentication.
4. Only the normal OA dispatcher may initiate the client session with the exact
   RunId returned by WVE. No manual chat or recipient prompt. OA uses separate
   temporary sender, fake recipient and collector processes. Only request,
   simulation marker and acknowledgment files go in the local client workspace.
   WVE serializes one reservation, authorization, submission report, lookup,
   acceptance relay, receipt lookup and open-attempt check. The parent assigns
   logical sessions by protocol phase, not by caller input. A second SQLite
   connection verifies the committed attempt before the grant can be forwarded.
5. Compare host and client attempt ID, reference and receipt digest. Require
   one grant, one simulated submission, one acceptance, zero business results,
   both holds intact and no open attempts. Verify host process exit and exact
   pipe absence. Stop on any error. Never relaunch to resolve ambiguity.
   Preserve both temporary directories and console evidence while available.
   Follow the parent README recovery guidance. Do not reconstruct missing files.
   Temporary files may disappear when a sandbox exits.

## Limits and open checks

The bridge imports no live registrations. A Windows SID identifies the transport
account only. The SQLite policy and receipt remain explicitly simulated. The
server trusts the local bridge. The client relies on the existing Windows network
configuration and does not independently attest the server process. The new
Identification-level pipe, ACL readback, runtime checks and host/client shutdown
must be exercised in a separately authorized Windows test. Do not weaken them
to make a test pass. No service, migration, real notification, automatic retry,
business operation or production resumption is part of this release.
