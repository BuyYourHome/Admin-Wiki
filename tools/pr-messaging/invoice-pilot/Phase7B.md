# Disabled dispatcher upgrade rehearsal

Phase 7B builds one guarded 0.4.16 review archive on WVE. The earlier 0.4.16-rc1 pilot and the installed 0.4.15 release stay separate. The archive has no installer, approval, business records or live configuration. The worker, queue adapter, manager relay, manager and hidden launcher stop before any action. Keep those barriers intact.

## Build and verify offline

Run these commands from this folder in PowerShell 7 on WVE. Use a new local output folder outside Git. The builder reads the pinned Git objects without fetching, normalizes text and writes reproducible ZIP entries. Keep the verifier and expected digest independent of the candidate.

```powershell
$dir = Join-Path $env:LOCALAPPDATA ('PRReview-' + [guid]::NewGuid().ToString('N'))
.\Build-Phase7B.ps1 -OutputDirectory $dir
$zip = Join-Path $dir 'OA-Phase7B.zip'
$hash = (Get-FileHash -LiteralPath $zip).Hash
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\Test-Phase7B.ps1 -ZipPath $zip -ExpectedSha256 $hash
```

The locally calculated hash is for the build rehearsal. A reviewer on another computer uses the separately supplied WVE digest. The independent verifier checks 22 entries without extracting them. The WVE suite rechecks extracted bytes, imports selected functions and uses synthetic records. It preserves its isolated lab under the output directory. Its task action is a file, the CLI is a mock and the scheduler is simulated. It never opens the shared queue. Actual installation, task switching, recovery, clock fit, wake-up and business processing require separate validation.

## What the package tests

- The audited 18-file inventory from commit `9a70cca0` includes the three original manifests. The worker and adapter retain destination holds, one claim per tick, the existing journal and the exclusive marker. The two simulated pairs share the same eligibility, receipt and destination checks. No pilot hold exclusions or batching are introduced.
- The original release, installation intent, preparation and verification records are immutable. A second configuration is proposed in memory with changed release paths and dependent hashes, the reviewed CLI identity and a 360-second worker budget. The transition calculation consumes verified, normalized observations. It cannot discover or approve an installation. Guarded hashes cannot be used as the hashes of a future runnable release.
- The worker reserves 225 seconds before planning, 215 before claiming and 70 before launching the adapter. This allows 135 seconds for initial checks. The previous failure reached its claim after about 81 seconds. The full claim allowance is 120 seconds, the adapter allowance is 60 seconds and the inner CLI allowance stays at 10 seconds. A lack of time can defer work repeatedly. Measure it under load. Count a confirmed submission only with a matching queue acknowledgment and the expected marker on the live path. A recipient receipt and completion remain separate.
- Verify that the installed task ignores overlapping starts. Check both task and trigger limits. A finite limit under 390 seconds fails this proposed 360-second budget plus 30 seconds for launch and cleanup. Only a verified unlimited setting can be normalized to zero. Missing evidence remains unknown. Keep scheduling disabled.
- A rollback in this rehearsal restores the disabled old reference and preserves both sets of evidence. The missing old CLI remains missing. Rollback cannot restore service or undo a submission.

## Invoice Entry first

For each room, verify the exact manifest, task, machine and project, any unresolved attempts and current runtime. For Invoice Entry, reconcile the original claim against the central record, local journal and business evidence before considering a change to its permanent hold. Account for all prior private pilot attempts before any production recovery scan. The protected release reserves Invoice Entry and Doc Scan in code as well as in the local register. Replacing the CLI alone cannot clear those reservations. Preserve the Doc Scan hold independently.

After separate authorization for a runnable release, prove one eligible individual handoff end to end before increasing traffic. Count a durable acceptance separately from the resulting business work. Reconcile uncertain attempts by the same ID before any retry decision. Keep the backlog visible by destination, oldest waiting age, held reason and the precise decision needed. The existing newest-first ordering needs a fairness check under sustained arrivals before wider use.
