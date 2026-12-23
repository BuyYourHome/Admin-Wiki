# Read-only profile of the expired pilot. No worker, manager, adapter or CLI execution.
[CmdletBinding()]param()
$ErrorActionPreference='Stop'
$who=[Security.Principal.WindowsIdentity]::GetCurrent()
if($PSVersionTable.PSVersion.Major -ne 5 -or $MyInvocation.InvocationName -eq '.' -or
   $env:COMPUTERNAME -cne 'OFFICEASSIST' -or $who.User.Value -cne 'S-1-5-21-2400897705-814644915-876046736-1010' -or
   ([Security.Principal.WindowsPrincipal]::new($who)).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Wrong context'}
$homeDir='C:\Users\OfficeAssistLogin'
$media="$homeDir\K6-d639f51a\media"
$pilot="$homeDir\AppData\Local\BuyYourHome\PRMessaging\low-token\pilot-5de7a039"
$queue='\\WES-VIDEOEDITOR\BYH-PRMessaging$\records'
$pkg="$pilot\low-token"
$state="$pilot\state"
$id='test-em-invoice-5de7a0392ad4439d8b1944d7a061c7bd'
$attempt='lt-aecb31636abb42288bb1a38d3861b5e1'
$configHash='0BFB2E2C06B4D67959B3754F0937195E76725ACBF569CD0D1BADAAE4A7695CCF'
$adapterHash='74C8931273AA52D1B2155755FA1A0118ADBB68C0C89AA5710DEDB3C4EC2DDEFE'
$recordHash='3CE0A63D70E79B5FD3016A4C38C2BC3159ED7CD022DB19288455FA316FBE0770'
function Confirm-LocalFile($path,$digest){
    $part=$path
    while($part.Length -ge $homeDir.Length){
        if([IO.File]::GetAttributes($part) -band 1024){throw 'Linked path'}
        $part=Split-Path -Parent $part
    }
    if((Get-FileHash -LiteralPath $path).Hash -ine $digest){throw "Drift $path"}
}
Confirm-LocalFile "$media\Message-Integrity.ps1" '87abed83e97f7a601fd9b83efa33663ba7f37dd5f7331faffae86380dee21ff9'
Confirm-LocalFile "$media\low-token\Common.ps1" '62636855f43e0a94cd2bd41eedefce696612df6fb7da1d08f9079832404625b8'
Confirm-LocalFile "$media\low-token\CliReview.ps1" '89db208516573dcfb31096245a1caf02cc5996fe4bc573747c2a472c59550c60'
. "$media\low-token\Common.ps1"
. "$media\low-token\CliReview.ps1"
function Confirm-Quiet {
    Assert-Phase6Disabled
    Confirm-LocalFile "$pkg\config.json" $configHash
    Confirm-LocalFile "$pkg\Invoke-CodexQueueAdapter.ps1" $adapterHash
    Confirm-LocalFile "$state\health.json" '1719D1508BA7BF4DA9184539E5E521CDDCD7D080281786DB4134C140391F78CD'
    Confirm-LocalFile "$state\last-cli-result.json" 'A493944376205884CD3BCC7B254C123ACCF31A4896DFCCF35CEBFDCD98600D2E'
    Assert-LtUnder "$state\submissions" $homeDir
    Assert-LtUnder "$state\journal.json" $homeDir
    if([IO.Directory]::GetFileSystemEntries("$state\submissions").Length -ne 36 -or
       [IO.Directory]::GetFileSystemEntries("$state\submissions","$id--$attempt.json").Length -or
       [IO.Directory]::GetFileSystemEntries($state,"cli-$attempt.json").Length){throw 'Late evidence'}
    if((Get-FileHash -LiteralPath "$queue\$id.json").Hash -ine $recordHash){throw 'Central record changed'}
}
Confirm-Quiet
$journalHash=(Get-FileHash -LiteralPath "$state\journal.json").Hash
$cfg=Read-LtJson "$pkg\config.json"
if($cfg.state_directory -cne $state -or $cfg.invoice_pilot.id -cne $id -or $cfg.adapter_sha256 -ine $adapterHash){throw 'Wrong pilot'}
Assert-Phase6Binding $cfg
$times=[ordered]@{}
function Measure-Step([string]$label,[scriptblock]$action){
    $timer=[Diagnostics.Stopwatch]::StartNew()
    try{& $action}catch{throw "Stopped at $label ($($_.Exception.GetType().Name))"}
    finally{$times[$label]=[math]::Round($timer.Elapsed.TotalMilliseconds,2)}
}
function Read-ProbeRecord($key){
    $row=Read-LtJson "$queue\$key.json"
    if($row.message_id -cne $key -or $row.dispatch_id -cne $key -or !(Get-PrMessageHashEvidence $row).valid){throw 'Record drift'}
    if($key -ceq $id -and ($row.state -cne 'Delivery Attempted' -or $row.attempt_count -ne 1 -or
       $row.attempts[0].attempt_id -cne $attempt -or $row.attempts[0].outcome -cne 'Pending' -or
       $row.payload_hash -cne $cfg.invoice_pilot.payload -or $row.receipt -or $row.result)){throw 'Pilot advanced'}
    $row
}
function Measure-Holds($pass){
    $rows=@(Measure-Step "$pass.register" {Read-LtHolds $cfg $pkg})
    if($rows.Count -ne 2){throw 'Hold count'}
    $records=@(foreach($h in $rows){Measure-Step "$pass.read.$($h.project_room)" {Read-ProbeRecord $h.message_id}})
    $journal=Measure-Step "$pass.journal" {Read-LtJson "$state\journal.json"}
    Measure-Step "$pass.evidence" {Assert-LtHoldEvidence $cfg $rows $journal $records}
    $peer=Measure-Step "$pass.read.pilot" {Read-ProbeRecord $id}
    Measure-Step "$pass.repeatEvidence" {Assert-LtHoldEvidence $cfg $rows $journal $records}
    Measure-Step "$pass.exclusionChecks" {
        $entry=@($journal.entries|Where-Object attempt_id -CEQ $rows[0].attempt_id)
        if($entry.Count -ne 1 -or (Get-LtVersion $entry[0]) -cne $cfg.invoice_pilot.entry -or
           (Get-LtVersion $records[0]) -cne $cfg.invoice_pilot.record -or
           (Get-LtSubmissionConflict $state $entry[0]) -ne 'SubmissionResultInconclusive'){throw 'Hold drift'}
        Assert-LtJournalDestination $journal $attempt $peer.destination.task_id $rows[0].attempt_id
    }
}
try{
    $watch=[Diagnostics.Stopwatch]::StartNew()
    Measure-Step 'cli.initialHash' {if((Get-FileHash -LiteralPath $cfg.cli_path).Hash -ine $cfg.cli_sha256){throw 'CLI drift'}}
    Measure-Step 'package' {if((Get-LtPackageHash $pkg) -cne $cfg.package_sha256){throw 'Package drift'}}
    Measure-Step 'managerBundle' {Assert-LtManagerBundle $cfg $pkg}
    Measure-Holds 'first'
    Measure-Step 'manifest.first' {Read-LtPinnedManifests $cfg $pkg|Out-Null}
    Measure-Step 'task.first' {Assert-Phase6Disabled}
    Measure-Step 'read.pilot' {Read-ProbeRecord $id|Out-Null}
    $journal=Measure-Step 'journal.load' {Read-LtJson "$state\journal.json"}
    $matched=Measure-Step 'journal.lookup' {
        $entries=@($journal.entries|Where-Object attempt_id -CEQ $attempt)
        if($entries.Count -ne 1 -or $entries[0].message_id -cne $id -or $entries[0].phase -cne 'submitted' -or
           $entries[0].outcome -cne 'SubmissionUncertain' -or !$entries[0].submission_evidence.timed_out){throw 'Journal drift'}
        $entries[0]
    }
    Measure-Step 'manifest.final' {Read-LtPinnedManifests $cfg $pkg|Out-Null}
    Measure-Step 'cli.static' {Assert-LtOfficeCliPin $cfg}
    Measure-Step 'config.final' {Confirm-LocalFile "$pkg\config.json" $configHash}
    Measure-Holds 'final'
    Measure-Step 'task.final' {Assert-Phase6Disabled}
    $proof=Measure-Step 'cli.locked' {Open-LtVerifiedCli $cfg}
    try{Measure-Step 'cli.identity' {Assert-Phase6Cli $cfg $proof}}finally{$proof.file.Dispose()}
    $watch.Stop()
    Measure-Step 'comparison.lookup' {
        $fast=@(foreach($item in $journal.entries){if($item.attempt_id -ceq $attempt){$item}})
        if($fast.Count -ne 1 -or (Get-LtVersion $matched) -cne (Get-LtVersion $fast[0])){throw 'Lookup disagreement'}
    }
    Confirm-Quiet
    Confirm-LocalFile "$state\journal.json" $journalHash
    [ordered]@{status='ProfileOnly';approximate_ms=$watch.ElapsedMilliseconds;entries=$journal.entries.Count
        outer_limit_ms=20000;cli_allowance_ms=10000
        remaining_before_startup_and_cli_ms=(20000-$watch.ElapsedMilliseconds)
        ms=$times}|ConvertTo-Json -Depth 4
}catch{
    $times|ConvertTo-Json -Compress
    throw
}
