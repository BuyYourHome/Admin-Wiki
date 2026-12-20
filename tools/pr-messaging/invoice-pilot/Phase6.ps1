# Scope shared by the worker, the locked manager and the adapter.
function Assert-Phase6Binding($Config){
    $p=$Config.invoice_pilot
    $name='OpenAI.Codex_26.1215.5372.0_x64__2p2nqsd0c76g0'
    if($p.id -cne 'test-em-invoice-5de7a0392ad4439d8b1944d7a061c7bd' -or
       $p.payload -cne 'e45dc0cad9a0da6f81ebcc569fd7892422f26ca93f9d71003e104e85a4ef420a' -or
       $p.package -cne $name -or $p.path -cne "C:\Program Files\WindowsApps\$name\app\resources\codex.exe" -or
       $p.cli -ine 'EEC68E349BE489DAE916A63C8D63DED1E5ED4467D8938672F48FD8FCD3F47E57' -or
       $p.identity -cnotmatch '^(?:[0-9A-F]{2}-){23}[0-9A-F]{2}$' -or
       $p.record -cnotmatch '^[0-9a-f]{64}$' -or $p.entry -cnotmatch '^[0-9a-f]{64}$' -or
       $p.previous -notmatch '^[0-9a-f]{64}$'){throw 'PilotBindingDrift'}
}
function Assert-Phase6Disabled {
    $task=Get-ScheduledTask -TaskPath '\' -TaskName 'BYH PR Messaging Worker - OFFICEASSIST' -ErrorAction Stop
    if(@($task).Count -ne 1 -or [string]$task.State -cne 'Disabled' -or
       $task.Settings.Enabled -isnot [bool] -or $task.Settings.Enabled){throw 'PilotSchedulerActive'}
}
function Assert-Phase6Cli($Config,$Proof){
    Assert-LtCurrentCli $Config $Proof
    if($Proof.identity -cne $Config.invoice_pilot.identity -or $Proof.file.Length -ne 405880112 -or
       (Get-AuthenticodeSignature -LiteralPath $Proof.path).SignerCertificate.Thumbprint -cne
       '1D47A8C0157255558C70884B5C748AE544424FAC'){throw 'PilotCliDrift'}
}
