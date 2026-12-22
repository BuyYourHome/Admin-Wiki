#requires -Version 5.1
# Isolated WVE tests of the exact packaged transaction. No task provider or payload runs.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$EvidenceRoot,[Parameter(Mandatory)][string]$BuildDirectory)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
if([Environment]::MachineName -cne 'WES-VIDEOEDITOR' -or $PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or
   $MyInvocation.InvocationName -eq '.' -or $EvidenceRoot -cnotmatch '^C:\\' -or
   $BuildDirectory -cne [IO.Path]::GetFullPath($BuildDirectory) -or
   !$BuildDirectory.StartsWith("$EvidenceRoot\Phase7K\",[StringComparison]::Ordinal)){throw 'Use WVE evidence folders'}
for($p=$BuildDirectory;$p;$p=[IO.Path]::GetDirectoryName($p)){
    if(([IO.File]::GetAttributes($p) -band 1024) -or (Test-Path -LiteralPath "$p\.git")){throw 'Unlinked local files outside Git required'}
}
$pkg=Get-Content -LiteralPath "$BuildDirectory\report.json" -Raw|ConvertFrom-Json
$zip="$BuildDirectory\OFFICEASSIST-7K.zip"
$verifier="$BuildDirectory\Verify-Phase7K.ps1"
if((Get-FileHash -LiteralPath $verifier).Hash -cne $pkg.verifier_sha256 -or
   (Get-FileHash -LiteralPath $zip).Hash -cne $pkg.sha256){throw 'Test archive drift'}
& $verifier -ZipPath $zip -ExpectedSha256 $pkg.sha256 -ExpectedDriverSha256 $pkg.driver_sha256
$lab="$EvidenceRoot\Phase7K\t-"+[guid]::NewGuid().ToString('N').Substring(0,8)
$null=New-Item -Path $lab -ItemType Directory
"Lab $lab"
Add-Type -AssemblyName System.IO.Compression.FileSystem
$review="$lab\review"
[IO.Compression.ZipFile]::ExtractToDirectory($zip,$review)
$path="$review\Invoke-Phase7K.ps1"
if((Get-FileHash -LiteralPath $path).Hash -cne $pkg.driver_sha256){throw 'Extracted installer drift'}
$tokens=$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$tokens,[ref]$errors)
if($errors.Count){throw $errors[0]}
foreach($stmt in $ast.EndBlock.Statements){
    if($stmt -is [Management.Automation.Language.FunctionDefinitionAst]){
        . ([scriptblock]::Create($stmt.Extent.Text))
    }
}
. "$PSScriptRoot\Test-Phase7KConfig.ps1"
$rejections=@{count=0}
function Refuse-K([string]$Message,[scriptblock]$Action){
    try{$null=& $Action}catch{
        if($_.Exception.Message -notlike "*$Message*"){throw}
        $rejections.count++
        return
    }
    throw "Expected refusal $Message"
}
$inputs=[ordered]@{}
foreach($op in 'Install','Select','Rollback','Recover'){
    $inputs[$op]=Get-GTextHash "7K|$op|$('B'*64)"
}
$testGates=[pscustomobject]$inputs
$actual=Get-Content -LiteralPath "$EvidenceRoot\Phase7K\commitments.json" -Raw
if(![IO.File]::ReadAllText($path).Contains("'$actual'")){throw 'Wrong shipped gates'}
Assert-KApproval Preflight '' '' $testGates
foreach($op in $inputs.Keys){
    Assert-KApproval $op ('B'*64) ('A'*64) $testGates
    Refuse-K 'Separate operation' {Assert-KApproval $op ('B'*64) ('A'*64) ($actual|ConvertFrom-Json)}
    Refuse-K 'Exact intent' {Assert-KApproval $op ('B'*64) '' $testGates}
    Refuse-K 'Separate operation' {Assert-KApproval $op '' ('A'*64) $testGates}
}
Refuse-K 'Unknown operation' {Assert-KApproval Enable '' '' $testGates}
Refuse-K 'Preflight takes no decision' {Assert-KApproval Preflight ('B'*64) '' $testGates}
Refuse-K 'Host expected' {Assert-GHost (Get-KBinding)}
Refuse-K 'Outside fixed profile' {Assert-KProtected $path}
'PASS independent call gates and WVE host and profile refusal'
$source="$EvidenceRoot\Phase7J\v2-Clean\lab-271dbe78486d.tmp\releases\0.4.15\low-token"
$original=[IO.File]::ReadAllText("$EvidenceRoot\Phase7E\Task-7E-R.utf8.txt")
$proposed=New-GProposal $original (Get-KBinding)
$utf8=[Text.UTF8Encoding]::new($false,$true)
# Only these boundaries are simulated. The live wrapper, task discovery and
# ACL provider never execute. Test-Phase7KBaseline covers the evidence reader.
function Assert-KProtected([string]$Path){
    Assert-GPath $Path
    if(!$Path.StartsWith("$lab\",[StringComparison]::Ordinal)){throw 'Outside fixture'}
}
function Get-KTask($Folder,$Spec){
    if($Folder.active){throw 'Task no longer idle'}
    $text=[IO.File]::ReadAllText($Folder.path)
    if($text -ceq $original){$version='0.4.15'}
    elseif($text -ceq $proposed){$version='0.4.16'}else{throw 'Task drift'}
    [pscustomobject]@{xml=$text;originalXml=$original;proposedXml=$proposed;release=$version;identity=$Spec.identity}
}
function Assert-GStore($Spec){if(!$scheduler.cli){throw 'Store unavailable'}}
function Get-LtFileIdentity($Held){$Held}
function Read-KBaseline($Spec,$Folder,$File,$BaselinePath,[switch]$Rollback){
    if(!$Rollback){Assert-GStore $Spec}
    Assert-GValue 'Fixture configuration' (Get-GFileHash "$($Folder.root)\releases\0.4.15\low-token\config.json") $Spec.config
    Assert-GValue 'Fixture holds' (Get-GFileHash "$($Folder.root)\releases\0.4.15\low-token\holds.json") $Spec.holds
    Assert-GValue 'Fixture baseline' (Get-GFileHash $BaselinePath) $Spec.inventory
    if($Folder.fault){& $Folder.fault}
    Get-KTask $Folder $Spec
}
function New-KLab([string]$Label){
    $root="$lab\$Label"
    $s=Get-KBinding
    $null=New-Item "$root\releases\0.4.15\low-token" -ItemType Directory
    $null=New-Item "$root\production" -ItemType Directory
    $mock=[pscustomobject]@{path="$root\task.xml";root=$root;active=$false;calls=0;cli=$true;fault=$null;after=$null;security='unchanged'}
    $mock|Add-Member ScriptMethod GetTask {param($name) if($name -cne 'BYH PR Messaging Worker - OFFICEASSIST'){throw 'Wrong task'};return $this}
    $mock|Add-Member ScriptMethod GetSecurityDescriptor {param($mask) if($mask -ne 7){throw 'Wrong mask'};return $this.security}
    $mock|Add-Member ScriptMethod RegisterTask {
        param($name,$xml,$flags,$user,$password,$type,$sddl)
        if($name -cne 'BYH PR Messaging Worker - OFFICEASSIST' -or $flags -ne 60 -or
            $null -ne $user -or $null -ne $password -or $type -ne 3 -or $null -ne $sddl -or
            $xml -cnotin $original,$proposed -or $xml -cnotmatch '<Enabled>false</Enabled>'){throw 'Unexpected registration'}
        $this.calls++
        [IO.File]::WriteAllText($this.path,$xml,$utf8)
        if($this.after){& $this.after}
    }
    $x=New-KContext $root $review $s $mock $s.identity $pkg.driver_sha256
    foreach($lock in $x.locks){Write-KOnce $lock ''}
    Write-KOnce $mock.path $original
    [IO.File]::Copy("$source\holds.json","$($x.old)\low-token\holds.json")
    $s.holds=Get-GFileHash "$($x.old)\low-token\holds.json"
    $old="$($x.old)\low-token\config.json"
    Write-KOnce $old (New-KFixtureConfig "$source\config.json" $root $s)
    $s.config=Get-GFileHash $old
    $intent=[ordered]@{owner_hash=('A'*64);task=$s.task;settings=@{execution_time_limit='PT55S'}
        triggers=@(@{repetition_interval='PT1M'});principal=@{user_id=$s.user}}|ConvertTo-Json -Depth 10
    Write-KOnce "$root\releases\0.4.15.upgrading.json" $intent
    $s.intent=Get-GFileHash "$root\releases\0.4.15.upgrading.json"
    $x
}
function Test-KOld($Context,$Calls){
    $mock=$Context.folder
    if($mock.calls -ne $Calls -or (Get-GFileHash $mock.path) -cne $Context.spec.original -or
       (Get-GFileHash "$($Context.old)\low-token\config.json") -cne $Context.spec.config -or
       (Get-GFileHash "$($Context.old)\low-token\holds.json") -cne $Context.spec.holds){throw 'Predecessor or call count drift'}
}
function Check-KReadback($Result,$Action){
    if($Result.operation -cne $Action -or $Result.enabled -or $Result.queue_access -or $Result.cli_calls -ne 0 -or
       $Result.service_restored -or $Result.postcheck -cne 'PASS' -or
       $Result.registration_calls -ne [int]($Action -cin 'Select','Rollback')){throw "Bad readback $Action"}
}
function Park-K([string]$From,[string]$To){
    Assert-KProtected $From
    if(!$To.StartsWith("$lab\",[StringComparison]::Ordinal) -or [IO.Path]::GetFullPath($To) -cne $To){throw 'Fixture scope'}
    [IO.Directory]::Move($From,$To)
}
$ctx=New-KLab 'clean'
$scheduler=$ctx.folder
$read=Invoke-KTransaction $ctx Preflight ''
Check-KReadback $read Preflight
$pin=$read.intent
Test-KOld $ctx 0
Assert-KVacant $ctx
Refuse-K 'Intent expected' {Invoke-KTransaction $ctx Install ('A'*64)}
$scheduler.security='changed'
Refuse-K 'Intent expected' {Invoke-KTransaction $ctx Install $pin}
$scheduler.security='unchanged'
foreach($item in $ctx.locks){
    $lockHandle=[IO.File]::Open($item,'Open','ReadWrite','None')
    try{Refuse-K 'Open' {Invoke-KTransaction $ctx Install $pin}}finally{$lockHandle.Dispose()}
}
Assert-KVacant $ctx
Check-KReadback (Invoke-KTransaction $ctx Install $pin) Install
Test-KOld $ctx 0
Refuse-K 'Unexpected path' {Invoke-KTransaction $ctx Install $pin}
Refuse-K 'Unexpected path' {Invoke-KTransaction $ctx Recover $pin}
Assert-GAbsent "$($ctx.backup)\recovery-started.json"
$scheduler.active=$true
Refuse-K 'Task no longer idle' {Invoke-KTransaction $ctx Select $pin}
$scheduler.active=$false
foreach($file in "$($ctx.target)\low-token\config.json","$($ctx.target)\prepared.json","$($ctx.target)\low-token\holds.json",
    "$($ctx.target)\low-token\Invoke-CodexQueueAdapter.ps1","$($ctx.backup)\original.xml",$ctx.intent){
    $oldBytes=[IO.File]::ReadAllBytes($file)
    try{
        [IO.File]::AppendAllText($file,' ')
        Refuse-K 'expected' {Invoke-KTransaction $ctx Select $pin}
    }finally{[IO.File]::WriteAllBytes($file,$oldBytes)}
}
Assert-GAbsent "$($ctx.backup)\select-started.json"
Check-KReadback (Invoke-KTransaction $ctx Select $pin) Select
if($scheduler.calls -ne 1 -or (Get-GFileHash $scheduler.path) -cne $ctx.spec.candidate){throw 'Selection drift'}
$proof=Get-Content "$($ctx.target)\upgrade-verified.json" -Raw|ConvertFrom-Json
if($proof.intent_sha256 -cne $pin -or $proof.config_sha256 -cne $read.candidate_config -or $proof.enabled){throw 'Proof mismatch'}
Refuse-K 'Required disabled release' {Invoke-KTransaction $ctx Select $pin}
Check-KReadback (Invoke-KTransaction $ctx Rollback $pin) Rollback
Test-KOld $ctx 2
Refuse-K 'Required disabled release' {Invoke-KTransaction $ctx Rollback $pin}
Refuse-K 'Unknown file upgrade-verified.json' {Invoke-KTransaction $ctx Select $pin}
Test-KOld $ctx 2
'PASS preflight, exclusive locks, before/after digests, drift, disabled selection, exact rollback and duplicate refusals'
foreach($scenario in 'partial','published','corrupt','proofRace','badRollback','failedAck','damaged'){
    $ctx=New-KLab $scenario
    $scheduler=$ctx.folder
    $pin=(Invoke-KTransaction $ctx Preflight '').intent
    if($scenario -cin 'partial','published','corrupt'){
        $state=Get-KTask $scheduler $ctx.spec
        $plan=New-KPlan $ctx $state
        $null=New-Item $ctx.backup -ItemType Directory
        Write-KOnce "$($ctx.backup)\original.xml" $original
        Write-KOnce "$($ctx.backup)\candidate.xml" $proposed
        Refuse-K 'Unexpected path' {Invoke-KTransaction $ctx Install $pin}
        Write-KOnce $ctx.intent $plan.text
        $null=New-Item $ctx.stage -ItemType Directory
        [IO.File]::Copy("$review\payload\Message-Integrity.ps1","$($ctx.stage)\Message-Integrity.ps1")
        if($scenario -ceq 'corrupt'){
            [IO.File]::AppendAllText("$($ctx.stage)\Message-Integrity.ps1",' ')
            Refuse-K 'Artifact' {Invoke-KTransaction $ctx Recover $pin}
            Refuse-K 'Unexpected path' {Invoke-KTransaction $ctx Recover $pin}
            Test-KOld $ctx 0
            Assert-GAbsent $ctx.target
            'PASS corrupt partial staging preserved without publication'
            continue
        }
        if($scenario -ceq 'published'){Publish-KRelease $ctx $plan}
        Check-KReadback (Invoke-KTransaction $ctx Recover $pin) Recover
        Test-KOld $ctx 0
    }else{Check-KReadback (Invoke-KTransaction $ctx Install $pin) Install}
    if($scenario -ceq 'proofRace'){
        $scheduler.fault={if([IO.File]::Exists("$($ctx.backup)\select-started.json")){
            [IO.File]::AppendAllText("$($ctx.backup)\published.json",' ')
        }}
        Refuse-K 'Publication proof' {Invoke-KTransaction $ctx Select $pin}
        Test-KOld $ctx 0
        'PASS late proof change blocked before registration'
        continue
    }
    if($scenario -ceq 'failedAck'){
        $scheduler.after={throw 'Lost reply'}
        Refuse-K 'Unconfirmed Select' {Invoke-KTransaction $ctx Select $pin}
        Assert-GAbsent "$($ctx.target)\upgrade-verified.json"
        $scheduler.after=$null
        if($scheduler.calls -ne 1){throw 'Unexpected retry'}
    }else{Check-KReadback (Invoke-KTransaction $ctx Select $pin) Select}
    if($scenario -ceq 'badRollback'){
        $scheduler.fault={if([IO.File]::Exists("$($ctx.backup)\rollback-started.json")){
            [IO.File]::AppendAllText("$($ctx.backup)\rollback-started.json",' ')
        }}
        Refuse-K 'Rollback start' {Invoke-KTransaction $ctx Rollback $pin}
        if($scheduler.calls -ne 1){throw 'Damaged decision allowed'}
        'PASS late rollback evidence change blocked before registration'
        continue
    }
    if($scenario -ceq 'damaged'){
        $scheduler.cli=$false
        Park-K $ctx.target "$lab\unavailable-release"
        Park-K $ctx.payload "$lab\unavailable-media"
    }
    Check-KReadback (Invoke-KTransaction $ctx Rollback $pin) Rollback
    Test-KOld $ctx 2
    "PASS $scenario exact disabled restoration"
}
"PASS $($rejections.count) refusals. Exact driver $($pkg.driver_sha256). Scheduler, worker, CLI, holds and queue untouched."
