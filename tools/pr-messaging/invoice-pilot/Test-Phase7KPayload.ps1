#requires -Version 5.1
# Compare the WVE payload with the separately preserved review bytes.
# Only selected functions and the mock budget fixture run, never an entry point.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Media,
    [Parameter(Mandatory)][string]$ReviewZip
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
if([Environment]::MachineName -cne 'WES-VIDEOEDITOR' -or $env:COMPUTERNAME -cne 'WES-VIDEOEDITOR' -or
    $PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or $MyInvocation.InvocationName -eq '.'){
    throw 'Use dedicated Windows PowerShell 5.1 on WVE'
}
Add-Type -AssemblyName System.IO.Compression
$utf8=[Text.UTF8Encoding]::new($false,$true)
function Assert-LocalFilePath([string]$Path){
    if($Path -notmatch '^C:\\[^\\]' -or $Path.Substring(2) -match '[:/*?"<>|\x00-\x1f]|[. ](\\|$)' -or
       [IO.Path]::GetFullPath($Path) -cne $Path -or [IO.DriveInfo]::new('C').DriveType -ne 'Fixed'){
        throw 'Require canonical local path'
    }
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if(([IO.File]::GetAttributes($p) -band 1024) -or (Test-Path -LiteralPath ([IO.Path]::Combine($p,'.git')))){
            throw 'Use unlinked lab paths outside Git'
        }
    }
}
function Get-FileMap([string]$Root){
    foreach($entry in Get-ChildItem -LiteralPath $Root -Force){
        if($entry.Attributes -band 1024){throw 'Linked media'}
        if($entry.PSIsContainer){Get-FileMap $entry.FullName}
        else{$entry.FullName.Substring($Media.Length+1).Replace('\','/')}
    }
}
function Digest([byte[]]$Bytes){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{[BitConverter]::ToString($sha.ComputeHash($Bytes)).Replace('-','')}finally{$sha.Dispose()}
}
function Get-Definition($Tree,[string]$Name){
    $fn=@($Tree.EndBlock.Statements|Where-Object {
        $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -ceq $Name
    })
    if($fn.Count -ne 1){throw "Missing or ambiguous definition $Name"}
    [scriptblock]::Create($fn[0].Extent.Text)
}
Assert-LocalFilePath $Media
Assert-LocalFilePath $ReviewZip
$names=[string[]]@(Get-FileMap $Media)
if($names.Count -ne 18){throw 'Require exactly 18 files'}
[Array]::Sort($names,[StringComparer]::Ordinal)
$archive=[IO.File]::ReadAllBytes($ReviewZip)
if((Digest $archive) -cne 'D5515E7405F4CC58977CC13AD5993F09547C4E478AC1DBFAC280006D98B31524'){throw '7B review drift'}
$zip=[IO.Compression.ZipArchive]::new([IO.MemoryStream]::new($archive,$false),'Read')
$entryPoints=@('low-token/Invoke-LowTokenWorker.ps1','low-token/Invoke-CodexQueueAdapter.ps1',
    'low-token/Invoke-ManagerCommand.ps1','manager-bundle/Manage-ProjectRoomMessage.ps1')
$trees=@{}
$rows=''
try{
    foreach($name in $names){
        $original=$zip.GetEntry("media/$name")
        if(!$original -or $original.FullName -cne "media/$name"){throw "Unexpected file $name"}
        $inputStream=$original.Open()
        $buf=[IO.MemoryStream]::new()
        try{$inputStream.CopyTo($buf);$pin=Digest $buf.ToArray()}finally{$inputStream.Dispose();$buf.Dispose()}
        $bytes=[IO.File]::ReadAllBytes("$Media\$name")
        $rows+=(Digest $bytes).ToLowerInvariant()+'  '+$name+[char]10
        $text=$utf8.GetString($bytes)
        if($text -match 'UnboundPhase|UnboundReview|PilotUnbound|PilotExclusion|Assert-PilotConfig|0\.4\.15'){
            throw "Review or pilot policy present in $name"
        }
        # Reinsert only the first review barrier in memory to compare all original bytes.
        if($entryPoints -ccontains $name){
            $anchor=if($name.StartsWith('manager-bundle/')){'$ErrorActionPreference = "Stop"'}else{"`$ErrorActionPreference='Stop'"}
            $index=$text.IndexOf($anchor,[StringComparison]::Ordinal)
            if($index -lt 0){throw "Missing launch anchor $name"}
            $bytes=$utf8.GetBytes($text.Insert($index,"throw 'UnboundPhase7B'"+[char]10))
        }elseif($name.EndsWith('.vbs')){
            if(!$text.StartsWith('Option Explicit'+[char]10) -or [regex]::Matches($text,'WScript\.Quit 87').Count -ne 2){
                throw 'Launch argument checks changed'
            }
            $bytes=$utf8.GetBytes($text.Insert(('Option Explicit'+[char]10).Length,'WScript.Quit 87'+[char]10))
        }
        if((Digest $bytes) -cne $pin){throw "Difference from reviewed bytes in $name"}
        if($name.EndsWith('.ps1')){
            $tokens=$errors=$null
            $tree=[Management.Automation.Language.Parser]::ParseInput($text.TrimStart([char]0xfeff),[ref]$tokens,[ref]$errors)
            if($errors.Count){throw "PowerShell syntax error in $name"}
            if($entryPoints -ccontains $name -and $tree.EndBlock.Statements[0].Extent.Text -cne $anchor){
                throw "Unexpected first statement $name"
            }
            $trees.Add($name,$tree)
        }
    }
}finally{$zip.Dispose()}
$sum=Digest $utf8.GetBytes($rows)
if($sum -cne '94CBF5D1AABF53B22989873326937D2646C4FF7713D087534C650A910B00A082' -or $trees.Count -ne 14){throw '7K inventory drift'}
"PASS 18 files equivalent to 7B except five launch guards. Both VBS argument checks retained. 14 scripts parsed. Inventory $sum"

$worker=$trees['low-token/Invoke-LowTokenWorker.ps1']
$common=$trees['low-token/Common.ps1']
$adapter=$trees['low-token/Invoke-CodexQueueAdapter.ps1']
$manager=$trees['manager-bundle/low-token/Manager.Extensions.ps1']
foreach($name in 'Get-LtReservations','Get-LtPackageHash','Get-LtManagerBundleHash','Get-LtSha256','Assert-LtReservedTransport','Test-LtHeld'){
    . (Get-Definition $common $name)
}
$packageHash=Get-LtPackageHash "$Media\low-token"
$bundleHash=Get-LtManagerBundleHash "$Media\manager-bundle"
if($packageHash -cne '7e20c5b5243d3dcd36a4bd05c4633efa2602a0d88125f72a8c32fc6cf2ef95ae' -or
    $bundleHash -cne '8128f7c0446e818a98d3823fa52555dbf4645c90d203cf2a1d0c2d0a3a09ce48'){
    throw 'Incorrect runtime package binding'
}
"PASS Package $packageHash and manager bundle $bundleHash"
$holds=@(Get-LtReservations)
if($holds.Count -ne 2 -or $holds[0].project_room -cne 'Invoice Entry' -or $holds[1].project_room -cne 'Doc Scan'){
    throw 'Missing reservation'
}
foreach($h in $holds){
    $candidate=@{message_id='fixture-new';destination=@{task_id=$h.task_id;project_room=$h.project_room}}
    try{Assert-LtReservedTransport $candidate 'lt-new';throw 'Missing veto'}catch{if($_.Exception.Message -cne 'PersistentDestinationHold'){throw}}
}
Assert-LtReservedTransport @{message_id='fixture-independent';destination=@{task_id='fixture-other';project_room='fixture-other'}} 'lt-new'
if(!$worker.Extent.Text.Contains('Test-LtHeld $holds $r.message_id $null $r.destination.task_id $r.destination.project_room') -or
    !$manager.Extent.Text.Contains('Test-LtHeld $rows $MessageId $AttemptId') -or
    !$manager.Extent.Text.Contains("if(`$pin.release -cne '0.4.16'") -or
    !$adapter.Extent.Text.Contains('low-token\releases\0.4.16\low-token') -or
    [regex]::Matches($adapter.Extent.Text,'Assert-LtAdapterHolds \$cfg \$package').Count -ne 2){
    throw 'Missing release or hold checks'
}
'PASS Both reservations veto synthetic requests and an unrelated target passes. Worker, manager and adapter checks present.'

# Pass the observed build into the worker's pure evidence functions. Do not
# look up a Store registration, access WindowsApps or launch a version probe.
& {
    $cli=$trees['low-token/CliReview.ps1']
    . (Get-Definition $cli 'Assert-LtPackagedCliStaticEvidence')
    . (Get-Definition $cli 'Assert-LtPackagedCliEvidence')
    $pkg='OpenAI.Codex_26.1215.8310.0_x64__2p2nqsd0c76g0'
    $hash='682A6CDCB52E465A186EC5F075D12A38D1CF49A9B220BB2303303E922FDC5F4E'
    $publisher='CN=50BDFD77-8903-4850-9FFE-6E8522F64D5B'
    $evidence=@{
        exists=$true;file_name='codex.exe';is_reparse=$false;package_name='OpenAI.Codex'
        package_publisher=$publisher;package_family_name='OpenAI.Codex_2p2nqsd0c76g0'
        package_architecture='X64';package_full_name=$pkg;package_version='26.1215.8310.0'
        install_location="C:\Program Files\WindowsApps\$pkg"
        path="C:\Program Files\WindowsApps\$pkg\app\resources\codex.exe"
        manifest_name='OpenAI.Codex';manifest_publisher=$publisher;manifest_architecture='x64'
        manifest_version='26.1215.8310.0';signature_status='Valid'
        signer_subject='CN="OpenAI OpCo, LLC", O="OpenAI OpCo, LLC", L=San Francisco, S=California, C=US'
        version_output='codex-cli 0.179.0';version_exit_code=0;sha256_before=$hash;sha256_after=$hash
    }
    Assert-LtPackagedCliEvidence $evidence
    foreach($case in @(
        @('signature_status','Invalid','UnreviewedCliSignature'),
        @('manifest_version','26.1215.5372.0','UnreviewedCliManifestIdentity'),
        @('version_exit_code',1,'UnreviewedCliBehavior'),
        @('sha256_after',('0'*64),'CliChangedDuringReview')
    )){
        $bad=$evidence.Clone()
        $bad[$case[0]]=$case[1]
        try{Assert-LtPackagedCliEvidence $bad;throw 'Bad evidence admitted'}catch{if($_.Exception.Message -cne $case[2]){throw}}
    }
    'PASS Simulated 7H CLI evidence accepted, signature, manifest, exit code and digest conflicts rejected.'
}

# Reuse the immutable 7B decision suite after substituting the independently
# checked production ASTs for its two review ASTs. All calls are mocked.
$test=[IO.File]::ReadAllText("$PSScriptRoot\Test-Phase7BBudget.ps1").Replace(([string][char]13+[char]10),[string][char]10)
if((Digest $utf8.GetBytes($test)) -cne 'E30B49E604E745E3F968554BCF0A90533BCDB172751EFE9EA912081CB0B8812A'){
    throw 'Changed worker fixture'
}
$start=$test.IndexOf('$statements=$worker.EndBlock.Statements+$common.EndBlock.Statements',[StringComparison]::Ordinal)
if($start -lt 0){throw 'Missing mock fixture'}
& ([scriptblock]::Create($test.Substring($start)))

# Check exact adapter acknowledgment parsing. The mock supplies stdout and no executable path.
& {
    . (Get-Definition $adapter 'Invoke-ReviewedQueueSubmission')
    $ThreadId=[guid]::NewGuid().ToString()
    $MessageId='synthetic';$AttemptId='lt-synthetic';$TimeoutSeconds=10
    $CliPath='mock';$argv=@('mock')
    $reference=[guid]::NewGuid().ToString()
    $response=@{exit_code=0;timed_out=$false;stdout="Queued message $reference for thread $ThreadId.";stderr=''}
    function Invoke-LtProcess($Exe,$ArgumentList,$Seconds){
        if($Exe -cne 'mock' -or $ArgumentList[0] -cne 'mock' -or $Seconds -ne 10){throw 'Mock only'}
        $response
    }
    $ok=Invoke-ReviewedQueueSubmission
    if(!$ok.submitted -or $ok.accepted -or $ok.queue_message_id -cne $reference){throw 'Wrong acknowledgment'}
    foreach($key in 'exit_code','timed_out','stdout'){
        $saved=$response[$key]
        $response[$key]=@{exit_code=1;timed_out=$true;stdout="Queued message $reference for thread $reference."}[$key]
        $result=Invoke-ReviewedQueueSubmission
        if($result.submitted -or $result.accepted -or $result.queue_message_id){throw "False positive $key"}
        $response[$key]=$saved
    }
    'PASS Adapter decision logic with mocked CLI. Success, wrong thread, error and timeout. No queue connection.'
}
