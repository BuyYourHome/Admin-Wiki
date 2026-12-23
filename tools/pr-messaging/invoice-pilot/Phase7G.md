# Phase 7G-R read-only OFFICEASSIST check

Use this check to compare the local installation against the recovered [Phase 7F](Phase7F.md) baseline and ask Windows to validate the proposed task syntax. The package contains one inspector and one pinned inventory. It carries no installer, executable worker, exported XML, journal or business data.

## Reproduce on WES-VIDEOEDITOR

In PowerShell 7 from this directory, set `$evidence` to the protected local evidence root outside Git containing the Phase 6E inventory, the Phase 7E-R export and the verified Phase 7F rehearsal. Set `$out` to a new absolute local directory outside Git with an existing parent.

```powershell
$pkg = .\Build-Phase7G.ps1 -OutputDirectory $out -BaselinePath "$evidence\Phase6E-final\Baseline.sha256" | ConvertFrom-Json
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\Test-Phase7G.ps1 -ZipPath $pkg.zip -ExpectedHash $pkg.sha256 -EvidenceRoot $evidence
if ($LASTEXITCODE -ne 0) { throw 'Offline inspection test failed' }
```

Keep fresh rehearsal directories separate from the handoff. The test compares the inspector with source, checks its syntax, reads the reviewed function definitions and exercises those functions under Windows PowerShell 5.1. It reuses the actual captured XML and 18 static files. The scheduler, registration and signature observations are simulated. The local file-identity test opens the same inventory twice. The remaining release evidence, journal, hold register, process list and markers are fixtures. No actual Task Scheduler operation runs on WVE.

## OFFICEASSIST handoff

Use `OFFICEASSIST-7G-R-Review.zip`. Preserve the earlier Phase 7G package and report separately. A run that stopped on Store version drift before validation has no Windows XML result.

WVE independently inspects the exact replacement package and manifest, the executable's byte count, Authenticode signer and status, and the stable SHA-256 from a retained and a fresh read. WVE supplies the four comparison values in the separate handoff as one `-WveReview` string in the form `version:bytes:SHA256:signerThumbprint`. Use four numeric version components, decimal bytes and uppercase hexadecimal digests. Keep the supplied value separate from observations on OFFICEASSIST. Never use the local executable to fill a missing comparison value.

The reviewed script accepts no fallback package. It checks the fixed publisher, family, architecture, Store status, manifest, signature and supplied values. It measures the local file identity from independent handles on OFFICEASSIST and checks it again after validation. The returned identity records this observation for review. The previous production pin and approval status remain unchanged.

For a subsequent Store update, stop on the mismatch and preserve evidence. A separately reviewed, newly authorized comparison can use the same verified ZIP if the inspector, safety requirements and rollback inventory are unchanged. Each request allows at most one Windows validation call. Never replace the reference mid-run, substitute a local value, or retry a validation with an uncertain outcome.

Use only the original OFFICEASSIST Dispatcher with the normal non-elevated account. Provide the archive digest, file lengths and both entry digests through the separate handoff. Verify all three before running anything, extract only the two exact regular root files to a new protected local review folder, recheck the bytes and review the entire inspector. Use Windows PowerShell 5.1 in a dedicated 64-bit process. Keep review commands and worker names out of the launching command line. The process inventory checks every matching process, including parents.

- Require an unchanged disabled 0.4.15 task, correct principal, no running instance and no competing dispatcher. The hidden launcher and the task's visibility setting are separate.
- Check all 22 installed files, both upgrade proofs, the prior configuration, the production CLI pin and the signed replacement's registration, signature, bytes and file identity. The missing old CLI is an expected finding. Keep the production pin unchanged.
- Compare the production journal and previous CLI result, exact held attempt IDs, destination pins and the task plus 36-marker fingerprint. Neither an absent marker nor a syntax check settles a business claim.
- Derive the proposal in memory and compare it against both reviewed XML digests. Preserve the disabled state. Only the three release references and the 390-second task-wide timeout may change.
- Invoke [Task Scheduler's validation-only option](https://learn.microsoft.com/en-us/windows/win32/taskschd/taskfolder-registertask) once using flag 1 alone. [Windows returns after the XML check](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tsch/849c131a-64e4-46ef-b015-9d4c599c5167). This leaves registration permissions, runtime behavior and actual rollback untested.
- Recheck local evidence after the call even on rejection. Report any discrepancy, preserve the original evidence and stop. Do not retry, repair, deploy, enable, process a backlog or release either hold.

A successful report confirms syntax and the observed baseline only. The Dispatcher retains separate authorization requirements for operational changes under [[Project Room Messaging Rule]] and [[Project Room Confirmation And Resume Rule]].
