# Phase 7F offline rehearsal using the OFFICEASSIST task export

Use the Phase 7E-R export for the disabled 0.4.15 to 0.4.16 transition. The [Phase 7D](Phase7D.md) tests still run against a separate synthetic task. Keep both fixtures, the review ZIP and all captured task data outside Git and installation paths. No file in a rehearsal directory is approved for deployment.

## Exact changes

- Change only the three release directories in the launcher arguments for the hidden launcher, worker and configuration. Preserve the principal, command, Live argument and all other text.
- Increase the task-wide limit from `PT55S` to `PT6M30S`. A 360-second worker budget leaves 30 seconds of margin. Preserve the one-minute trigger, `IgnoreNew`, disabled state, idle and battery behavior and unified scheduling engine.
- Preserve the absent trigger override. Microsoft lists [trigger limits among unified engine restrictions](https://learn.microsoft.com/en-us/windows/win32/taskschd/what-s-new-in-task-scheduler). The model uses [the documented 72-hour default for an omitted trigger limit](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-tsch/849c131a-64e4-46ef-b015-9d4c599c5167) when comparing budgets. It writes no such field.

The input is a UTF-8 copy of the exported string with no BOM or trailing newline. Preserve its UTF-16 declaration and CRLFs. Decode the bytes strictly and parse the resulting string. Avoid XML reserialization. Check the exact SHA-256 values below.

| Export | Bytes | SHA-256 |
| --- | ---: | --- |
| Original and restored | 2,047 | `5574F61F55B0B45B14C2A90E34D0C76951F103D1E35B4645E34414CAB4E6E157` |
| Proposed disabled task | 2,049 | `4F58F95AF6B3A81E6DCE5D77E985322906D88D418FB4EBA2B739C0AADC8F792F` |

## Reproduce on WES-VIDEOEDITOR

From this folder, set `$zip` to the full path of the reviewed `OFFICEASSIST-7D-Review.zip` and `$export` to the full path of `Task-7E-R.utf8.txt`. Use a protected local folder for both. The test pins the original ZIP digest, uses Node for the synthetic predecessor and creates a fresh lab beside the ZIP.

```powershell
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\Test-Phase7F.ps1 -ReviewZip $zip -TaskExport $export
if ($LASTEXITCODE -ne 0) { throw 'Phase 7F rehearsal failed' }
```

The first output line identifies the lab. The test checks the guarded candidate and release evidence, rejects altered exports and simulates failure of the new release and replacement CLI. It restores the saved original with the task disabled. Set `$lab` to the reported folder to repeat the independent comparison. This verifier reverses only the allowed text edits and compares the restored file directly with the original input.

```powershell
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File .\Test-Phase7FDelta.ps1 -OriginalPath $export -CandidatePath "$lab\candidate.utf8.txt" -RestoredPath "$lab\restored.utf8.txt"
if ($LASTEXITCODE -ne 0) { throw 'Export comparison failed' }
```

## Limits of the evidence

Only the exported task text comes from OFFICEASSIST. Release paths on disk, identities used for process checks, locks, marker files, holds and queue evidence in the release tests are simulated. The rehearsal does not contact Task Scheduler or verify registration, live CLI availability or runtime enforcement. [An on-demand start bypasses the task limit](https://learn.microsoft.com/en-us/windows/win32/api/taskschd/nf-taskschd-itasksettings-get_executiontimelimit).

Before any proposed switch, compare a fresh disabled export and the original rollback evidence on OFFICEASSIST. Recheck the installed baseline, running instances, signed CLI, pins, markers, journals and both holds. Any discrepancy stops the switch. Restoring the previous task leaves its missing CLI unresolved. Keep Capital One and Doc Scan held. This test authorizes no installation, scheduling, hold release or message delivery. See [[Project Room Messaging Rule]] and [[Project Room Confirmation And Resume Rule]].
