# Phase 7H single CLI version observation

Use the existing OFFICEASSIST Dispatcher to collect the exact CLI version string for the signed Store executable already verified in [Phase 7G-R](Phase7G.md). The Store version alone cannot supply the CLI version used by the 0.4.16 transition check. Keep the old production pin and all previous evidence unchanged.

## WVE preparation

Use the original Phase 7G-R report and archive from the protected evidence root. The builder checks the prior report, extracts its exact CLI and file identity values, and copies only the reviewed read-only functions from the pinned inspector. The generated script contains no scheduler validation or registration call. The package is specific to this observation.

In PowerShell 7 from this directory, set `$evidence` to the protected external root and `$out` to a new external local folder with an existing parent.

```powershell
$pkg = .\Build-Phase7H.ps1 -EvidenceRoot $evidence -OutputDirectory $out | ConvertFrom-Json
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\Test-Phase7H.ps1 -EvidenceRoot $evidence -ZipPath $pkg.zip -ExpectedHash $pkg.sha256 -ScriptHash $pkg.script_sha256
if ($LASTEXITCODE -ne 0) { throw 'Phase 7H offline checks failed' }
```

The Windows PowerShell 5.1 tests use a local inventory file to exercise the retained handle and hash checks. They simulate process output, exit status, timeout, preflight and post-check observations and a competing launch. The mock version is test data only.

## OFFICEASSIST limits

- Require the direct instruction from Wes, correct Dispatcher chat, normal user, exact archive and both entry digests. Use only the fixed, fresh review path in the handoff. Preserve the folder and all earlier evidence.
- Inspect the whole script and parse it before invoking it. The only authorized CLI invocation uses the absolute verified executable and the single argument `--version`. Keep the same read handle open through both checks and the invocation. Recheck the exact 7G-R local identity and signed Store fingerprints, disabled task, release, holds, journal and markers.
- Immediately before starting, the script exclusively creates and flushes `version-started.txt` in the review folder. Its presence consumes the attempt even if the launch outcome is uncertain. The guard depends on preserving this folder and file. Never clear or recreate them to repeat the attempt.
- Allow 15 seconds for the process and bounded output collection. A timeout can leave the child running. Preserve any error, report the launch as uncertain if indicated and stop. A successful observation requires exit zero, empty standard error, one version line and unchanged post-checks.
- Return the exact output and review evidence to Wes. The version observation grants no permission to deploy, repin, enable, retry, release holds or process messages.

## WVE continuation

Verify the returned observation against its pinned evidence, including the exact runtime string. Use the verified values only in the offline transition rehearsal. Preserve the original review archives, actual task export and rollback proofs. Keep the rehearsal separate from live registration and any future deployment decision. See [[Project Room Messaging Rule]] and [[Project Room Confirmation And Resume Rule]].
