# OFFICEASSIST Invoice Entry | Read-only command check

**Completed on OFFICEASSIST. Do not rerun.** Wes returned all six passes on December 25, 2026. The observation time was not supplied.

| Direct turn evidence | Reported result |
|---|---|
| Identity and machine | Pass |
| Unchanged direct user turn | Pass |
| Command ID match | Pass |
| Command completed | Pass |
| Numeric zero exit | Pass |
| Wiki Files folder | Pass |

This establishes that the owner chat could match a command after it finished. Live command supervision and unattended processing remain unverified. The [production plan](production-plan.md) tracks those separately.

## Original request retained for reference

---

Check whether Desktop identifies the local command that just finished in this direct turn. Use only supported local Desktop metadata and the single identity command below. Skip all regular startup, pickup and business work for this check. Do not open other chats, read the queue, call the manager, access private storage, change files or settings, schedule anything, retry or request elevated access.

1. Verify the current chat is OFFICEASSIST Invoice Entry, thread `01a03956-fa4f-77c1-9ab7-f709e5f1174e`. Use local list_threads for the active, unarchived Wiki Files project `3750c6a8-356e-41b1-b3af-3bdcec5543c3` at `C:\Codex\Wiki Files`. Use local read_thread with includeTurns true, turnLimit 1, itemLimit 100, includeOutputs false and maxOutputCharsPerItem 0. Require one current inProgress turn initiated by userMessage. Retain the turn ID and the IDs of its existing commandExecution items privately. Stop if any prerequisite is missing, incomplete or different.
2. Run exactly one tools.exec_command in PowerShell, login false, workdir `C:\Codex\Wiki Files`. Use the block unchanged. Keep the returned command ID internal. If the tool returns a session ID, collect only that same command to completion. Stop on denial, intervention, any error, nonzero exit or missing ID.

```powershell
$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
if ([Environment]::MachineName -cne 'OFFICEASSIST' -or
    $identity.Name -ine 'OfficeAssist\OfficeAssistLogin' -or
    $identity.User.Value -cne 'S-1-5-21-2400897705-814644915-876046736-1010' -or
    [Security.Principal.WindowsPrincipal]::new($identity).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) -or
    (Get-Location).Path -ine 'C:\Codex\Wiki Files' -or
    $env:CODEX_THREAD_ID -cne '01a03956-fa4f-77c1-9ab7-f709e5f1174e' -or
    [string]::IsNullOrWhiteSpace($env:CODEX_TOOL_CALL_ID)) { throw 'Wrong context or missing command ID' }
$env:CODEX_TOOL_CALL_ID
```

3. Before any further shell command, use the same two Desktop reads. Verify the project, chat, active turn and direct origin are unchanged. Require exactly one new commandExecution item. Its id must equal the value returned above exactly, status must be completed, exitCode must be numeric zero and cwd must be the Wiki Files folder. If unsupported or incomplete, report the missing field or mismatch and stop.
4. Return only the pass or unknown result for identity, unchanged direct turn, command ID match, completion, exit and folder. Include Eastern time and total elapsed time. Omit raw identifiers, content and command output. This checks a completed command only. It gives no authority for queue access, scheduled work or deployment.

**END CHECK**
