# Dispatcher development backup and recovery

This separate WVE development adapter transfers only a freshly generated synthetic
fixture. The local simulator remains offline. Run from this directory in a trusted
non-elevated WVE IRAMa session with private local temporary storage, Node 24,
PowerShell 7.5+ and the approved nonexportable development certificate.

```powershell
node --test sharepoint-fixture.test.cjs
pwsh -NoProfile -NonInteractive -File ./Test-DevBackup.ps1 -SyntheticTest
```

The second command creates a unique run. Keep its RunId and ManifestHash in
a trusted record outside SharePoint. No user password or interactive login is
needed. The app must have only the selected-list role, access to the pinned
development library, and a denied metadata probe against the previously verified
synthetic restore folder in Documents. A failed control stops the run.

The single-writer fixture seals G1 before simulating one acceptance. It verifies
G2 reconstruction against the original audit state before exporting. The baseline
contains the SQLite snapshot, legacy evidence and attempt files. The delta
includes the intent, exact change, decision and checkpoint. Uploads use unique
names with conflict rejection. The adapter reads both objects back, checks
digests and runs reconstruction before uploading the completion manifest.
Only report success after downloading the manifest and both objects into a
new directory and verifying the reconstructed state again.

For a separate read-only restore, supply the recorded GUID and SHA-256 as
$runId and $manifestHash in PowerShell.

```powershell
pwsh -NoProfile -NonInteractive -File ./Test-DevBackup.ps1 -RunId $runId -ManifestHash $manifestHash
```

On ambiguity preserve the identifiers and staged evidence. Use only the
read-only restore command for that run. Never retry publication, select a
previous generation automatically, or enable dispatch. Missing or mismatched
objects require reconciliation. Local temporary copies and remote test objects
are retained. No pruning or scheduling occurs.

This proves reconstruction of an exported, sealed synthetic generation.
The acceptance commits inside the simulator before the SharePoint transfer.
A crash before transfer can lose that change. Production requires an independent
latest-generation record, verified retention, durable transfer of every change
before acknowledgment, live writer coordination, certificate rotation and
separate approval. Hashes alone cannot detect replacement of both a backup
and its trusted record. Recovery always leaves dispatch prohibited.
