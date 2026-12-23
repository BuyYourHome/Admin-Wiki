# Phase 7D offline dispatcher rehearsal

This review combines the guarded [Phase 7B candidate](Phase7B.md), a simulated task switch, disabled rollback and an Invoice Entry duplicate review. No installer or operational authorization is included. The proposed release is 0.4.16. The three private 0.4.16-rc1 pilots stay separate.

## Reproduce on WVE

In PowerShell 7.2 or later, start in this folder. Set `$prior` to the verified folder with the original `OA-Phase7B.zip` and `Verify-Phase7B.ps1`. The builder checks both pinned digests. Use a fresh output folder outside Git. Preserve the ZIP, its separately reported digest and the test output together for review.

```powershell
$dest = Join-Path $env:LOCALAPPDATA ('PRReview-' + [guid]::NewGuid().ToString('N'))
$build = .\Build-Phase7D.ps1 -PriorDirectory $prior -OutputDirectory $dest | ConvertFrom-Json
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\Test-Phase7D.ps1 -ZipPath $build.zip -ExpectedSha256 $build.sha256
if ($LASTEXITCODE -ne 0) { throw 'Offline test failed' }
```

The Windows PowerShell 5.1 test uses a fresh local directory beside the ZIP. It reconstructs the old release from pinned Git objects using Node, checks both archives and loads only the reviewed definitions. The task is a local XML file. The configuration, identities, task history, locks, submission markers and message evidence are simulated. It never registers a task or contacts a queue. The final fixture deliberately contains a damaged candidate to exercise recovery. Keep it out of installation paths.

A separate reviewer uses an independently verified copy of `Verify-Phase7D.ps1` and the expected ZIP digest supplied outside the archive. The verifier accepts only `-ZipPath` and `-ExpectedSha256` as review inputs. It checks the eight exact names, hashes, policy, syntax and prior review pins in memory. The WVE test also checks the nested archive and all five launch guards. The transport regression tests remain in `Test-Phase7B.ps1`.

## What to check before a real switch

- Keep the current task disabled. Confirm no active instance, unknown process or competing maintenance operation. Compare the actual exported XML and original installation proofs against independently preserved evidence. The generated fixture covers the observed settings. It cannot certify the complete registered XML or Windows registration behavior.
- Compare CLI registration, signer, file identity, bytes, version and digest again immediately before switching. Verify all destination pins. Check the original evidence and candidate tree against the reviewed plan. A concurrent change stops selection.
- The synthetic model keeps the one-minute interval and `IgnoreNew`. A 360-second tick plus 30 seconds of margin requires 390 seconds. The original 55-second limit fails. The two explicit limits in this fixture are for regression testing only. Follow [Phase 7F](Phase7F.md) for the actual OFFICEASSIST export, which uses the unified engine and omits a trigger override.
- Restore only the exact disabled predecessor from verified evidence. The simulated rollback tolerates a damaged successor and an unavailable replacement CLI. Restoring the old task still leaves its missing CLI unresolved. A task rollback never rolls back delivery.

## Invoice Entry review

The recovery model uses generated records and upstream verification flags. It tests identity, attempt, receipt, result and administrative closure conflicts. Keep the unknown planned claim and the separate submitted Doc Scan attempt held. Review private pilots independently before any production recovery scan. Two completed synthetic attempts and a retired ambiguous attempt stay excluded from replay. A new fingerprint cannot certify a missing historical fingerprint.

Treat queued requests, result messages, older destination IDs, exhausted attempts and already receipted work separately. Keep accepted or processing work with its recipient. Check existing intake and processing evidence before considering any repeat. Matching source, attachment or document references across distinct messages require review. Missing references and unmatched keys cannot prove business uniqueness. The simulation performs no business reconciliation and authorizes no replay, batching or release of a hold.

See [[Project Room Messaging Rule]] and [[Project Room Confirmation And Resume Rule]] for operating authority.
