# Phase 7I offline dispatcher upgrade and rollback

Use the exact [7H version observation](Phase7H.md) from OFFICEASSIST and its [7G-R comparison](Phase7G.md) to rehearse the disabled 0.4.15 to 0.4.16 change on WES-VIDEOEDITOR. The one-time version check has been consumed. Never run it to reproduce this test.

## Inputs and scope

Keep the original reports, exported task, archives and generated files outside Git and installation paths. The test reads the following files under the protected evidence root.

- `Phase7GR\Phase7G-R-return-WVE.txt` contains the preserved comparison and syntax-validation observation.
- `Phase7H\Phase7H-return-OA.json` contains the single exact compact JSON line, UTF-8 without a BOM or trailing newline.
- `Phase7E\Task-7E-R.utf8.txt` contains the original exported task string. Preserve its declaration, whitespace and line endings.
- `Phase7D\final\OFFICEASSIST-7D-Review.zip` contains the guarded review and nested 7B archive.

The observation reader checks the two saved report hashes and their relationship. The Store package, signer, size, executable hash, file identity, original XML, task and marker snapshot, and hold register must agree. Build `26.1215.8310.0` reported `codex-cli 0.179.0`. The test supplies the comparison and observed values separately in memory. It preserves the previous review archives and their historical CLI references. A different build needs its own verified evidence.

## Reproduce in an isolated lab

From this folder in PowerShell, set `$root` to the protected local evidence root and `$out` to a new local directory outside Git. Use 64-bit Windows PowerShell 5.1 for the test. Node reads the historical release from local Git objects.

```powershell
$archive = 'OFFICEASSIST-7D-Review.zip'
$pin = 'B120EA0CA108FC214D98D1FA2893024EA8C45FEC9D0DF34F5A671E474C15E3BB'
$export = Join-Path $root 'Phase7E\Task-7E-R.utf8.txt'
$zip = Join-Path $out $archive
New-Item -ItemType Directory -Path $out -ErrorAction Stop | Out-Null
[IO.File]::Copy("$root\Phase7D\final\$archive", $zip)
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\Test-Phase7D.ps1 -ZipPath $zip -ExpectedSha256 $pin -ExactExportPath $export -Phase7IEvidenceRoot $root
if ($LASTEXITCODE -ne 0) { throw 'Offline rehearsal failed' }
```

The first line names the lab directory. In addition to the [7D recovery cases](Phase7D.md), the test rejects changes to individual CLI fields and matching changes to both sides of the comparison after the plan is sealed. It checks both saved versions of the exported task and the candidate configuration after simulated damage. Verify the SHA-256 of `offline-7I.json` against the console. It links the reports, archives, plan, configuration, selected XML and restored XML. The lab paths and simulated dispatcher ID vary across runs.

Use the independent [7F comparison](Phase7F.md) to check the separate task export. The disabled candidate changes three paths and the task-wide limit to 390 seconds. Preserve the one-minute interval, `IgnoreNew` and absence of a trigger override. The older two-limit task is synthetic. Never register it. The lab deliberately damages the successor and uses simulated installation, process, lock, journal, hold, queue and marker data. No generated artifact is deployable.

## Recovery boundary

The original export must be recoverable byte for byte, even with an unusable successor and missing replacement CLI. The historical `RestorePrevious` path in revision `9a70cca0` checks the old executable before changing the task. The lab exercises its package verification helper with the old path reported missing and requires `CliExecutableMissing`. A restored disabled reference to 0.4.15 still points to the missing executable.

Keep service activation separate from restoring a disabled task. A future installer must verify the original task and predecessor evidence, preserve both holds and refuse service activation on a missing or unverified CLI. Recheck all live evidence before any separately authorized changes. No registration, deployment, scheduling, business processing, hold release or replay is authorized by this rehearsal. See [[Project Room Messaging Rule]] and [[Project Room Confirmation And Resume Rule]].
