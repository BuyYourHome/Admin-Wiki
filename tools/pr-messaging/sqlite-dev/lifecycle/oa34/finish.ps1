
$summary=($child.StandardOutput.ReadLine()|ConvertFrom-Json).summary
if(!$child.WaitForExit(3000) -or $child.ExitCode -or $summary.seen -cne $seen -or $roles.Count -ne 2 -or $summary.held -ne 2){throw 'Missing proof'}
foreach($role in $roles){if(!$role.WaitForExit(2000) -or $role.ExitCode){throw 'Room failed'}}
'PASS two roles'
