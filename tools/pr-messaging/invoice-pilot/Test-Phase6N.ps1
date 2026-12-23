param([string]$FixtureRoot,[string]$Media,[string]$Diagnostic)
$ErrorActionPreference='Stop'
if($env:BYH_PHASE6N_FIXTURE -cne 'local-only' -or $FixtureRoot -cne $env:TEMP -or
    $FixtureRoot -notmatch '^[A-Za-z]:\\.+\\phase6j-[a-f0-9]{32}\.tmp$'){throw 'Local timeout fixture required'}
$pilot="$FixtureRoot\BuyYourHome\PRMessaging\low-token\pilot-5de7a039"
$pkg="$pilot\low-token"
$state="$pilot\state"
$queue="$FixtureRoot\queue\records"
$cfg=Read-LtJson "$pkg\config.json"
$id=$cfg.invoice_pilot.id
$journal=Read-LtJson "$state\journal.json"
$attempt=$journal.entries[-1].attempt_id
$journal.entries=@(foreach($i in 1..10352){@{phase='closed';attempt_id="closed-$i";destination_task_id=$journal.entries[0].destination_task_id}})+$journal.entries
Write-LtJson "$state\journal.json" $journal
$original=if($Diagnostic){[IO.File]::ReadAllText($Diagnostic)}else{[IO.File]::ReadAllText("$PSScriptRoot\Measure-Phase6N.ps1")}
$errors=$null
[void][Management.Automation.Language.Parser]::ParseInput($original,[ref]$null,[ref]$errors)
if($errors){throw $errors[0]}
$code=$original.Substring($original.IndexOf('function Confirm-LocalFile'))
$code=$code.Remove($code.IndexOf('. "$media\low-token\CliReview.ps1"'),('. "$media\low-token\CliReview.ps1"').Length)
$code=$code.Replace('1719D1508BA7BF4DA9184539E5E521CDDCD7D080281786DB4134C140391F78CD',(Get-FileHash "$state\health.json").Hash)
$code=$code.Replace('A493944376205884CD3BCC7B254C123ACCF31A4896DFCCF35CEBFDCD98600D2E',(Get-FileHash "$state\last-cli-result.json").Hash)
$scriptPath="$FixtureRoot\measure-fixture.ps1"
$header=@'
param($homeDir,$media,$pilot,$pkg,$state,$queue,$id,$attempt,$configHash,$adapterHash,$recordHash)
$ErrorActionPreference='Stop'
'@
$mock=@'
Set-StrictMode -Version 2
function Assert-Phase6Disabled {}
function Assert-Phase6Binding {}
function Assert-LtOfficeCliPin($Config){if($Config.cli_path -notlike '*\fake.txt'){throw 'Test CLI only'}}
function Open-LtVerifiedCli($Pin){Assert-LtOfficeCliPin $Pin;@{file=[IO.MemoryStream]::new()}}
function Assert-Phase6Cli($Config,$Proof){Assert-LtOfficeCliPin $Config}
'@
$code=$code.Replace('function Confirm-Quiet {',$mock+[Environment]::NewLine+'function Confirm-Quiet {')
if($code.Contains('WES-VIDEOEDITOR') -or $code.Contains('. "$media\low-token\CliReview.ps1"')){throw 'Nonlocal reference'}
[IO.File]::WriteAllText($scriptPath,$header+[Environment]::NewLine+$code)
$params=@($FixtureRoot,$Media,$pilot,$pkg,$state,$queue,$id,$attempt,(Get-FileHash "$pkg\config.json").Hash,
    (Get-FileHash "$pkg\Invoke-CodexQueueAdapter.ps1").Hash,(Get-FileHash "$queue\$id.json").Hash)
function Get-Snapshot {
    (Get-ChildItem -LiteralPath $pilot,$queue -Force -Recurse -File|Sort-Object FullName|ForEach-Object {
        $_.FullName+':'+(Get-FileHash -LiteralPath $_.FullName).Hash
    }) -join '|'
}
$before=Get-Snapshot
$report=& $scriptPath @params|ConvertFrom-Json
if($report.status -cne 'ProfileOnly' -or (Get-Snapshot) -cne $before){throw 'Profile failed or modified evidence'}
if($Diagnostic){
    foreach($mode in 'baseline','revised'){
        $sample=$report.$mode
        $keys=$sample.ms.PSObject.Properties.Name
        $old=$mode -eq 'baseline'
        if($sample.entries -ne 10355 -or @($keys|Where-Object {$_ -match '(^|\.)read\.'}).Count -ne 7 -or
           @($keys|Where-Object {$_ -match '(^|\.)task\.'}).Count -ne (3+2*[int]$old) -or
           ($keys -contains 'cli.static') -ne $old -or $keys -notcontains 'cli.locked' -or $keys -notcontains 'cli.identity' -or
           $sample.margin_before_unmeasured_costs_ms -ne (50000-40000*[int]$old-$sample.approximate_ms)){throw 'Incorrect profile'}
    }
    if($report.difference_ms -ne ($report.baseline.approximate_ms-$report.revised.approximate_ms)){throw 'Wrong delta'}
}elseif($report.entries -ne 10355 -or @($report.ms.PSObject.Properties.Name|Where-Object {$_ -match '(^|\.)read\.'}).Count -ne 7){throw 'Profile incomplete'}
$report|ConvertTo-Json -Depth 4 -Compress
Write-LtJson "$state\cli-$attempt.json" @{late=$true}
Refuse {& $scriptPath @params} 'Late evidence'
. "$pkg\Common.ps1"
$rows=@(Read-LtHolds $cfg $pkg)
$records=@(foreach($row in $rows){Read-LtJson "$queue\$($row.message_id).json"})
$j=Read-LtJson "$state\journal.json"
Assert-LtHoldEvidence $cfg $rows $j $records
$j.entries+=@([pscustomobject]@{attempt_id=$rows[0].attempt_id.ToUpperInvariant()})
Refuse {Assert-LtHoldEvidence $cfg $rows $j $records} 'HoldJournalMismatch'
'PASS 10355-entry local profile, unchanged evidence, late result and duplicate hold refusal'
