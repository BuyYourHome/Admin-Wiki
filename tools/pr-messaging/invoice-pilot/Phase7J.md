# Phase 7J offline installer and OFFICEASSIST preflight

The WES-VIDEOEDITOR lab tests a guarded 0.4.16 file installation and rollback with the [Phase 7I evidence](Phase7I.md). Only the inspector and its baseline inventory go to OFFICEASSIST. The installer has no live task provider. It uses a local file for the selected task and simulated registration and process state.

## What the rehearsal proves

The installer takes exclusive fixture locks, preserves the old XML and plan, and publishes an intent before staging the guarded release. It verifies all 20 files, including the candidate configuration and unchanged hold register, before selecting the new disabled task. It records the XML displaced by each change. The [independent comparison](Phase7F.md) allows only the three release paths and the task-wide limit of 390 seconds to change. The trigger has no override and retains the one-minute interval. Both tasks use `IgnoreNew`.

Recovery requires the exact reviewed intent and preserved files. If interrupted before the intent exists, preserve the backup for review. After selection, inspect the saved task and swap evidence before deciding how to recover. Rollback uses the original task and predecessor evidence even if the new files or CLI disappear. The result is the disabled 0.4.15 task. Its original executable is missing, so delivery remains unavailable.

## Reproduce on WES-VIDEOEDITOR

Keep the archives, reports, lab and output outside Git and synchronization roots. Use the original protected `$root` described in Phase 7I. Run from this source folder. Use a fresh case directory for each run. The Windows PowerShell 5.1 driver reads the historical release from local Git objects. It verifies the 7D review ZIP, then runs one of these scenarios.

| Case | Expected outcome |
| --- | --- |
| Clean | Guarded release selected and exact disabled XML restored |
| Backup | Pre-intent interruption leaves the original task and backup in place |
| Interrupted | Partial copies, publication and interrupted swaps checked against saved evidence |
| Conflicts | Occupied paths, altered files, busy locks and changes before selection rejected |
| AfterSelection | Simulated loss of registration after selection detected and disabled rollback verified |

```powershell
$ErrorActionPreference = 'Stop'
$pin = 'B120EA0CA108FC214D98D1FA2893024EA8C45FEC9D0DF34F5A671E474C15E3BB'
$export = "$root\Phase7E\Task-7E-R.utf8.txt"
foreach ($case in 'Clean','Backup','Interrupted','Conflicts','AfterSelection') {
    $out = "$root\Phase7J\check-$case"
    New-Item -ItemType Directory -Path $out | Out-Null
    $zip = "$out\OFFICEASSIST-7D-Review.zip"
    [IO.File]::Copy("$root\Phase7D\final\OFFICEASSIST-7D-Review.zip", $zip)
    powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\Test-Phase7D.ps1 -ZipPath $zip -ExpectedSha256 $pin -ExactExportPath $export -Phase7IEvidenceRoot $root -Phase7JCase $case
    if ($LASTEXITCODE -ne 0) { throw "Lab failed for $case" }
}
```

## Build the read-only handoff

Use PowerShell 7.2 or later with the preserved 7G-R and 7H archives and reports, original 7E-R export and pinned 7I lab. The builder checks the exact installer bytes. Match the digest printed by the successful tests before packaging. A checkout with changed line endings requires a new test of those bytes.

```powershell
$tested = (Get-FileHash -LiteralPath .\Install-Phase7J.ps1).Hash
$pkg = .\Build-Phase7J.ps1 -EvidenceRoot $root -OutputDirectory "$root\Phase7J\check-build" -InstallerSha256 $tested | ConvertFrom-Json
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\Test-Phase7JPreflight.ps1 -EvidenceRoot $root -ZipPath $pkg.zip -ExpectedHash $pkg.sha256 -ScriptHash $pkg.script_sha256 -InstallerSha256 $tested
if ($LASTEXITCODE -ne 0) { throw 'Preflight package failed' }
```

Retain both build outputs and compare their SHA-256 values when checking reproducibility. The archive contains only `Preflight-Phase7J.ps1` and `Baseline.sha256`. On OFFICEASSIST the inspector checks the preserved 7H guard and current signed file identity, compares both disabled task strings in memory, and rechecks the baseline. It never repeats the consumed version observation or registers a task. Any drift stops the review.

A passing preflight leaves both business holds intact. Installation, task changes, delivery and any hold decision remain separate from this review. See [[Project Room Messaging Rule]].
