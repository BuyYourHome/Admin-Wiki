#requires -Version 5.1
# Compare the 7K baseline against the exact read-only 7J inspector and report.
# The Windows, task and installed-file boundaries below are all local fixtures.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$EvidenceRoot)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
if([Environment]::MachineName -cne 'WES-VIDEOEDITOR' -or !$PSCommandPath -or
   $PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or ![Environment]::Is64BitProcess -or
   $MyInvocation.InvocationName -eq '.'){throw 'Use WVE x64 Windows PowerShell 5.1 -File'}
function Check($Ok,$Name){if(!$Ok){throw "Check failed $Name"}}
$script:denied=0
function Reject($Expected,[scriptblock]$Case){
    try{& $Case | Out-Null}
    catch{if(!$_.Exception.Message.Contains($Expected)){throw};$script:denied++;return}
    throw "Unexpected success $Expected"
}
function Definitions([string]$Source){
    $tokens=$errors=$null
    $ast=[Management.Automation.Language.Parser]::ParseInput($Source,[ref]$tokens,[ref]$errors)
    if($errors.Count){throw $errors[0]}
    $table=@{}
    foreach($node in $ast.EndBlock.Statements){
        if($node -is [Management.Automation.Language.FunctionDefinitionAst]){
            $table.Add($node.Name,$node.Extent.Text.Replace("`r`n","`n"))
        }
    }
    $table
}
. "$PSScriptRoot\Phase7K-Baseline.ps1"
$spec=Get-KBinding
Reject 'Host expected OFFICEASSIST' {Assert-GHost $spec}
Assert-GPath $EvidenceRoot
$memo=Read-GText "$EvidenceRoot\Phase7J\Phase7J-return-WVE.txt" 'E6516A3DE0E738B1200CFD2915E008F954BFCA1E2A925E8B12F399EF28B4D31E' '7J return'
$lines=@($memo -split '\r?\n'|Where-Object {$_.StartsWith('{"phase":')})
Check ($lines.Count -eq 1 -and (Get-GTextHash $lines[0]) -ceq $spec.return7j) '7J compact report'
$return=$lines[0]|ConvertFrom-Json
Check ($return.phase -ceq '7J' -and $return.scope -ceq 'ReadOnly' -and $return.postcheck -ceq 'PASS' -and
    !$return.approved -and !$return.enabled -and !$return.target_present -and !$return.service_restored -and
    !$return.trigger_override -and $return.task_seconds_proposed -eq 390 -and $return.cli_calls -eq 0 -and
    $return.validation_calls -eq 0 -and $return.rollback -ceq 'DisabledXmlOnly') 'report scope'
foreach($key in 'installer','evidence','observation','guard','cli','package','signer','original','config','holds','journal','previous','intent','prepared','verified'){
    Check ($spec[$key] -ceq $return.$key) "7J $key"
}
Check ($spec.candidate -ceq $return.proposed -and $spec.combined -ceq $return.task_markers -and
       $spec.length -eq $return.bytes -and $spec.identity -ceq $return.oa_identity -and
       $spec.runtime -ceq $return.runtime_7h) 'reported replacement binding'
$zip="$EvidenceRoot\Phase7J\final\OFFICEASSIST-7J-Preflight.zip"
Assert-GPath $zip
$bytes=[IO.File]::ReadAllBytes($zip)
Check ((Get-GDigest $bytes) -ceq '4C88A597F323E3A88CEEEF67EF6F23182B7E3299975B9220702CA3F46E11BAA3') 'archive pin'
Add-Type -AssemblyName System.IO.Compression
$archive=[IO.Compression.ZipArchive]::new([IO.MemoryStream]::new($bytes,$false),'Read')
try{
    $reader=[IO.StreamReader]::new($archive.GetEntry('Preflight-Phase7J.ps1').Open())
    try{$prior=$reader.ReadToEnd()}finally{$reader.Dispose()}
}finally{$archive.Dispose()}
Check ((Get-GTextHash $prior) -ceq 'EE3216C321DD665D73287403EFD9E4A02DC20DBEB6046EA4BEA304761A52570A') 'inspector pin'
$before=Definitions $prior
$after=Definitions ([IO.File]::ReadAllText("$PSScriptRoot\Phase7K-Baseline.ps1"))
foreach($key in $before.Keys){
    if($key -notin 'Assert-GHost','Assert-GProcesses','Get-GTask','Assert-GRelease','Read-GBaseline','Get-JBinding','Read-JState','Invoke-JPreflight'){
        Check ($after[$key] -ceq $before[$key]) "preserved $key"
    }
}
Check ($before.Count -eq 28 -and $after.Count -eq 26) 'definition count'
$oldRelease=$before['Assert-GRelease'].Replace('    Assert-GAbsent "$Base\releases\0.4.16"'+[char]10,'')
Check ($oldRelease -ceq $after['Assert-GRelease']) 'predecessor checks preserved'
$oldHost=$after['Assert-GHost'].Replace("    Assert-GValue 'Host machine' ([Environment]::MachineName.ToUpperInvariant()) 'OFFICEASSIST'"+[char]10,'')
Check ($oldHost -ceq $before['Assert-GHost']) 'host checks preserved'
'PASS Exact 7J source, hashes and report, predecessor checks and WVE rejection.'

$oldXml=Read-GText "$EvidenceRoot\Phase7E\Task-7E-R.utf8.txt" $return.original 'Original XML'
$newXml=Read-GText "$EvidenceRoot\Phase7I\verified\lab-a0b1ef63c34e.tmp\candidate.utf8.txt" $return.proposed 'Candidate XML'
Check ((New-GProposal $oldXml $spec) -ceq $newXml) 'pinned XML pair'
$oldArgs=([xml]$oldXml).Task.Actions.Exec.Arguments
$newArgs=([xml]$newXml).Task.Actions.Exec.Arguments
Check ((Get-GTextHash $oldArgs) -ceq $spec.arguments -and (Get-GTextHash $newArgs) -ceq $spec.candidateArguments) 'both action digests'
$basePath='C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging\low-token'
$taskFixture=[pscustomobject]@{
    State='Disabled';Settings=@{Enabled=$false;Hidden=$false};Principal=@{UserId=$spec.user}
    Actions=@(@{Execute='C:\Windows\System32\wscript.exe';WorkingDirectory=$null;Arguments=$oldArgs})
}
$folder=[pscustomobject]@{Enabled=$false}
$folder|Add-Member ScriptMethod GetTask {param($name) $this}
$folder|Add-Member ScriptMethod GetInstances {param($flags) [pscustomobject]@{Count=$script:instances}}
function Assert-GHost($Spec){$script:called.Add('Host')}
function Get-CimInstance($ClassName,$Filter,$ErrorAction){
    [pscustomobject]@{ProcessId=$PID;CommandLine='powershell.exe -File "C:\Review Folder\Invoke-Phase7K.ps1"'}
    [pscustomobject]@{ProcessId=($PID+1);CommandLine=$script:other}
}
function Get-ScheduledTask($TaskPath,$TaskName,$ErrorAction){
    Check ($TaskPath -ceq '\' -and $TaskName -ceq $spec.task) 'task query'
    $taskFixture
}
function Export-ScheduledTask($TaskPath,$TaskName,$ErrorAction){
    Check ($TaskPath -ceq '\' -and $TaskName -ceq $spec.task) 'export query'
    $script:called.Add('Export')
    $script:current
}
function Get-GFileHash($Path){
    Check ($Path -ceq 'C:\Users\OfficeAssistLogin\H7-8310-83239343\version-started.txt') '7H guard'
    $script:called.Add('Guard')
    if($script:fault -ceq 'Guard'){'0'*64}else{$return.guard}
}
function Get-GInventory($File,$Spec){
    Check ($File -ceq 'fixture.sha256' -and $Spec.inventory -ceq '445FE9136033710CCA9E2F4E6B7D6B315FDB27742B1A15AB12678C7759F61CE1') 'pinned inventory'
    $script:called.Add('Inventory')
    @{pin=$Spec.inventory}
}
function Assert-GRelease($Base,$Spec,$Inventory){
    Check ($Base -ceq $basePath -and $Inventory.pin -ceq $Spec.inventory) 'old release'
    $script:called.Add('Release')
    if($script:fault -ceq 'Release'){throw 'Predecessor drift'}
}
function Assert-GOldMissing($Spec){
    $script:called.Add('OldCLI')
    if($script:fault -ceq 'OldCLI'){throw 'Old CLI returned'}
}
function Assert-GCli($Spec){
    $script:called.Add('CLI')
    Assert-GOldMissing $Spec
    if($script:fault -ceq 'CLI'){throw 'CLI unavailable'}
    if($script:fault -ceq 'Identity'){return '00-'+$Spec.identity.Substring(3)}
    $Spec.identity
}
function Assert-GMarkers($State,$Spec,$Xml){
    Check ($State -ceq "$basePath\production" -and $Spec.combined -ceq $return.task_markers -and
           $Xml.Equals($oldXml,[StringComparison]::Ordinal)) 'markers always checked against original XML'
    $script:called.Add('Markers')
    if($script:fault -ceq 'Markers'){throw 'Markers changed'}
    @{pin=$Spec.combined}
}
function Assert-GHolds($Base,$Spec,$Markers){
    Check ($Base -ceq $basePath -and $Markers.pin -ceq $return.task_markers) 'holds and journal'
    $script:called.Add('Holds')
    if($script:fault -ceq 'Holds'){throw 'Hold evidence changed'}
}
function Assert-HFile($Spec,$File){
    Check ($File -ceq 'retained') 'retained handle'
    $script:called.Add('Retained')
    if($script:fault -ceq 'Retained'){throw 'Changed handle'}
}
function Assert-GStore($Spec){
    $script:called.Add('Store')
    if($script:fault -ceq 'Store'){throw 'Store drift'}
}
function ReadCase([string]$Fault,[bool]$Rollback){
    $script:called=[Collections.Generic.List[string]]::new()
    $script:fault=$Fault
    $handle=if(!$Rollback){'retained'}
    Read-KBaseline $spec $folder $handle 'fixture.sha256' -Rollback:$Rollback
}
$script:instances=0
$safeParent='pwsh.exe -Command "Get-FileHash -LiteralPath C:\Test\Invoke-Phase7K.ps1 "'
$script:other=$safeParent
$always=@{Release='Predecessor drift';Guard='Consumed 7H guard';Markers='Markers changed';Holds='Hold evidence changed';OldCLI='Old CLI returned'}
$forward=@{CLI='CLI unavailable';Identity='7H OA identity';Retained='Changed handle';Store='Store drift'}
foreach($proposed in $false,$true){
    $script:current=if($proposed){$newXml}else{$oldXml}
    $release=if($proposed){'0.4.16'}else{'0.4.15'}
    $taskFixture.Actions[0].Arguments=if($proposed){$newArgs}else{$oldArgs}
    foreach($rollback in $false,$true){
        $answer=ReadCase '' $rollback
        Check ($answer.xml -ceq $script:current -and $answer.release -ceq $release -and
               $answer.originalXml -ceq $oldXml -and $answer.proposedXml -ceq $newXml) 'exact task readback'
        if($rollback){
            Check ($null -eq $answer.identity -and ($script:called -join '/') -ceq 'Host/Guard/Inventory/Release/OldCLI/Export/Markers/Holds') 'recovery guards'
            Check ((ReadCase CLI $true).release -ceq $release) 'rollback without Store CLI'
        }else{
            Check ($answer.identity -ceq $return.oa_identity -and ($script:called -join '/') -ceq 'Host/Guard/Inventory/Release/CLI/OldCLI/Export/Markers/Holds/Retained/Store') 'normal guards'
            foreach($key in $forward.Keys){Reject $forward[$key] {ReadCase $key $false}}
        }
        foreach($key in $always.Keys){Reject $always[$key] {ReadCase $key $rollback}}
        $script:instances=1
        Reject 'Running instances' {ReadCase '' $rollback}
        $script:instances=0
        $folder.Enabled=$true
        Reject 'COM enabled' {ReadCase '' $rollback}
        $folder.Enabled=$false
        $taskFixture.Settings.Enabled=$true
        Reject 'Settings.Enabled' {ReadCase '' $rollback}
        $taskFixture.Settings.Enabled=$false
        $script:current+=' '
        Reject 'Unrecognized task XML' {ReadCase '' $rollback}
        $script:current=if($proposed){$newXml}else{$oldXml}
        $taskFixture.Actions[0].Arguments=if($proposed){$oldArgs}else{$newArgs}
        Reject 'Arguments digest' {ReadCase '' $rollback}
        $taskFixture.Actions[0].Arguments=if($proposed){$newArgs}else{$oldArgs}
    }
}
foreach($line in 'powershell.exe -File "C:\Review Folder\Invoke-Phase7K.ps1" -Mode Test',
                 'pwsh.exe -f .\Invoke-Phase7K.ps1','pwsh.exe C:\K7\Invoke-Phase7K.ps1'){
    $script:other=$line
    Reject 'Competing installer PID' {Assert-GProcesses}
}
$script:other='wscript.exe C:\Lab\Invoke-LowTokenWorkerHidden.vbs'
Reject 'Possible dispatcher PID' {Assert-GProcesses}
$script:other=$null
Reject 'Unknown process PID' {Assert-GProcesses}
"PASS $script:denied rejections. Original and proposed disabled task readbacks, marker preservation, disabled rollback with missing replacement and process checks."
'PASS Offline fixtures only. No scheduler, operational file, CLI or worker accessed.'
