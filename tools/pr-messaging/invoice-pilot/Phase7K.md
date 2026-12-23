# Phase 7K disabled dispatcher deployment package

Use the [Phase 7J review](Phase7J.md) and the original [Phase 7I inputs](Phase7I.md) for OFFICEASSIST only. The package contains production code. Keep it on WES-VIDEOEDITOR pending a separate decision from Wes. No approval value is included in the ZIP or the repository.

## Package and boundaries

- `build-phase7k.cjs` regenerates 18 files from the pinned `9a70cca0` Git objects and the reviewed 7B transformations. The independent comparison removes only the five review launch barriers from the expected bytes. Both VBS argument checks remain. The exact 18-file inventory SHA-256 is `94CBF5D1AABF53B22989873326937D2646C4FF7713D087534C650A910B00A082`.
- `Build-Phase7K.ps1` packages the files, both inventories and the generated installer. `Verify-Phase7K.ps1` checks the unopened installation content against separately supplied archive and driver fingerprints. Verify the verifier itself separately before use. Keep it outside the 21-file extraction directory.
- Use only the designated Dispatcher chat with non-elevated OfficeAssistLogin on OFFICEASSIST. The installer requires 64-bit Windows PowerShell 5.1 and the exact local directory `C:\Users\OfficeAssistLogin\K7-e95c3c3f`. Require a protected new folder off Git and sync roots. Preserve prior reviews. Review the complete driver and verify all extracted bytes before running it.
- The installer checks the existing disabled task, 22-file installation, upgrade chain, 36 markers, production journal, both holds, destination pins and signed CLI. It uses the 7H version observation and retained file identity for Store `26.1215.8310.0`. Stop on drift. Never probe the version again using that authorization.
- The task proposal changes three release references and the task limit from 55 to 390 seconds. It retains `IgnoreNew`, the one-minute interval, no trigger override and the disabled state. Candidate configuration uses a 360-second tick, a 120-second claim bound, a 60-second adapter limit and a 10-second CLI limit. The production generation, state, destinations, queue and hold references are preserved.

## Decision boundaries

| Operation | Required evidence and effect |
| --- | --- |
| Preflight | Verify the exact driver digest, run the baseline twice and derive a repeatable intent and candidate configuration digest. No operational write or lock. |
| Install | Require a separate decision, operation-specific approval value and the matching preflight intent. Take both existing locks. Save the disabled XML pair, record intent, verify and publish the 21-file side-by-side release, and record publication. The task still points to 0.4.15. |
| Recover | Only after inspecting an interrupted install. Require the original intent and intact backups. Preserve incomplete or conflicting evidence. Accept only matching staged files or the exact complete tree awaiting publication evidence. No second recovery attempt. |
| Select | Require a new decision, matching intent and verified publication. Persist the start marker before the one task update. Check the disabled export, task access, previous evidence and replacement files. Record the 22nd file only after success. |
| Rollback | Require an independent decision, original intent and exact disabled candidate task. Restore the saved disabled 0.4.15 task even if the replacement CLI, media or installed tree is unavailable. Retain existing evidence. The predecessor CLI is missing and delivery remains unavailable. |

For each change use the exact package and the prior verified intent. Only the commitments to four independent operation values are packaged. The corresponding protected material stays with WVE outside Git. An operation value guards the installer entry point. The individual worker files are executable and must never be run as a verification shortcut.

Both [task updates](https://learn.microsoft.com/en-us/windows/win32/taskschd/taskfolder-registertask) use the existing interactive principal, update-only, disabled, no added principal ACE and no registration triggers. Check the [task security descriptor](https://learn.microsoft.com/en-us/windows/win32/taskschd/registeredtask-getsecuritydescriptor) and the exact XML before and after. Any failed call or unverified readback is uncertain. Preserve the start marker, inspect the actual task and do not issue another update automatically. A pre-intent interruption also requires review.

## Offline reproduction

Use the original external evidence tree, including the verified 7B archive, 7E export, 7J report, ZIP and synthetic clean fixture, and the same `Phase7K\commitments.json`. Keep the private approval material separate. Run from this folder in PowerShell 7.2 or later on WVE with `$root` set to the protected evidence root. Use a new folder name per build.

```powershell
$ErrorActionPreference = 'Stop'
$out = "$root\Phase7K\rebuild"
$pkg = .\Build-Phase7K.ps1 -EvidenceRoot $root -OutputDirectory $out | ConvertFrom-Json
$pkg | ConvertTo-Json -Compress | Set-Content -LiteralPath "$out\report.json" -Encoding utf8NoBOM -NoNewline
$win = "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"
$flags = @('-NoProfile','-NonInteractive','-ExecutionPolicy','RemoteSigned')
& $win @flags -File .\Test-Phase7KBaseline.ps1 -EvidenceRoot $root
if ($LASTEXITCODE) { throw 'Baseline test failed' }
& $win @flags -Command ". .\Test-Phase7KConfig.ps1; Test-KConfig '$root' '$out\payload'"
if ($LASTEXITCODE) { throw 'Configuration test failed' }
& $win @flags -File .\Test-Phase7KPayload.ps1 -Media "$out\payload" -ReviewZip "$root\Phase7B\verified\OA-Phase7B.zip"
if ($LASTEXITCODE) { throw 'Payload test failed' }
& $win @flags -File .\Test-Phase7KArchive.ps1 -ZipPath $pkg.zip -ExpectedSha256 $pkg.sha256 -ExpectedDriverSha256 $pkg.driver_sha256 -ExpectedVerifierSha256 $pkg.verifier_sha256
if ($LASTEXITCODE) { throw 'Archive test failed' }
& $win @flags -File .\Test-Phase7KTransaction.ps1 -EvidenceRoot $root -BuildDirectory $out
if ($LASTEXITCODE) { throw 'Transaction test failed' }
```

Compare the two ZIPs byte for byte. Use a separate working copy for the destructive-input tests. Retain the test folders as offline evidence only. The transaction suite loads definitions from the fingerprinted installer, substitutes a file for the scheduler, and uses synthetic configuration, permissions, CLI and evidence. The test intentionally leaves one disabled candidate selected in a fixture whose rollback evidence was damaged.

## Before any service activation

Neither the package nor these tests verify Windows registration privileges or live runtime behavior. The new intent inherits the old local owner digest. Central ownership and queued attempts require independent reconciliation. Keep the two completed private pilots and the retired ambiguous pilot out of any replay. Worker recovery can inspect attempts beyond a selected message. The worker does not wake unloaded rooms. Verify availability separately. Retain both the Capital One and Doc Scan restrictions in the register and code. The installer has no enable, worker launch, notification, batch or hold-release operation.

See [[Project Room Messaging Rule]] and [[Project Room Confirmation And Resume Rule]].
