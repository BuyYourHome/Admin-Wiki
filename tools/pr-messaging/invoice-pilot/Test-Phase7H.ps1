#requires -Version 5.1
# Rehearse the 7H observation on WVE without invoking the CLI or Task Scheduler.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ZipPath,[Parameter(Mandatory)][string]$ExpectedHash,
      [Parameter(Mandatory)][string]$ScriptHash,[Parameter(Mandatory)][string]$EvidenceRoot)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
if($env:COMPUTERNAME -cne 'WES-VIDEOEDITOR' -or $PSVersionTable.PSVersion.ToString(2) -cne '5.1' -or
   $MyInvocation.InvocationName -eq '.'){throw 'WVE Windows PowerShell 5.1 -File only'}
$utf8=[Text.UTF8Encoding]::new($false,$true)
function Check($Ok,$Label){if(!$Ok){throw "Fixture failed $Label"}}
function Digest([byte[]]$Data){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{[BitConverter]::ToString($sha.ComputeHash($Data)).Replace('-','')}finally{$sha.Dispose()}
}
function CheckPath($Path){
    if($Path -notmatch '^C:\\' -or $Path.Substring(2).Contains(':') -or [IO.Path]::GetFullPath($Path) -ine $Path){throw 'Local input required'}
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if([IO.File]::GetAttributes($p) -band 1024 -or (Test-Path -LiteralPath ([IO.Path]::Combine($p,'.git')))){throw 'Local outside Git required'}
    }
}
function Reject($Label,[scriptblock]$Check){
    try{& $Check|Out-Null}catch{
        if($_.Exception.Message -notlike "*$Label*"){throw}
        $script:rejected++
        return
    }
    throw "Accepted invalid case $Label"
}
$script:rejected=0
Add-Type -AssemblyName System.IO.Compression
CheckPath $ZipPath
CheckPath $EvidenceRoot
function Read-Archive([byte[]]$Data,[string]$Pin){
    if((Digest $Data) -cne $Pin){throw 'ZIP hash'}
    $z=[IO.Compression.ZipArchive]::new([IO.MemoryStream]::new($Data,$false),'Read')
    try{
        $items=@{}
        Check ($z.Entries.Count -eq 2) 'entry count'
        foreach($e in $z.Entries){
            Check ($e.FullName -cin 'Version-Phase7H.ps1','Baseline.sha256' -and $e.ExternalAttributes -eq 0 -and $e.Length -le 64KB) 'entry type'
            $stream=$e.Open()
            $buf=[IO.MemoryStream]::new()
            try{$stream.CopyTo($buf);$items.Add($e.FullName,$buf.ToArray())}finally{$stream.Dispose();$buf.Dispose()}
        }
        Check ((Digest $items['Version-Phase7H.ps1']) -ceq $ScriptHash) 'inspector hash'
        Check ((Digest $items['Baseline.sha256']) -ceq '445FE9136033710CCA9E2F4E6B7D6B315FDB27742B1A15AB12678C7759F61CE1') 'inventory hash'
        $items
    }finally{$z.Dispose()}
}
$data=[IO.File]::ReadAllBytes($ZipPath)
$items=Read-Archive $data $ExpectedHash
$data[0]=$data[0] -bxor 1
Reject 'ZIP hash' {Read-Archive $data $ExpectedHash}
$driver=$utf8.GetString($items['Version-Phase7H.ps1'])
$tokens=$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseInput($driver,[ref]$tokens,[ref]$errors)
Check ($errors.Count -eq 0) 'PowerShell syntax'
Check ($driver -notmatch 'RegisterTask|Start-ScheduledTask|Set-ScheduledTask|Invoke-GCheck|Invoke-Expression|Start-Process') 'forbidden methods'
$startCalls=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.InvokeMemberExpressionAst] -and $n.Member.Value -eq 'Start'},$true))
Check ($startCalls.Count -eq 1 -and $startCalls[0].Extent.Text -ceq '[Diagnostics.Process]::Start($info)') 'one Start'
$cmds=@($ast.FindAll({param($n) $n -is [Management.Automation.Language.CommandAst]},$true))
Check (@($cmds | Where-Object {$_.GetCommandName() -eq 'Invoke-HProcess'}).Count -eq 1) 'one process call'
Check (@($cmds | Where-Object {!$_.GetCommandName()}).Count -eq 0) 'no dynamic commands'
# Compare every reused definition with the prior hash-pinned inspector, then
# load only definitions. The actual process launcher is deliberately excluded.
$old=[IO.File]::ReadAllText("$PSScriptRoot\Inspect-Phase7G.ps1").Replace(([string][char]13+[char]10),[string][char]10)
Check ((Digest ($utf8.GetBytes($old))) -ceq '4D0AF7D9B83B4C3D52517D8832C6DDDAC3D0A4E62267C9C9F0BF162DCC82F351') '7G-R source'
$reused=0
foreach($stmt in $ast.EndBlock.Statements){
    if($stmt -is [Management.Automation.Language.FunctionDefinitionAst]){
        if($stmt.Name -notmatch '-H'){
            Check ($old.Contains($stmt.Extent.Text)) "changed $($stmt.Name)"
            $reused++
        }
        if($stmt.Name -ne 'Invoke-HProcess'){. ([scriptblock]::Create($stmt.Extent.Text))}
    }
}
Check ($reused -eq 23) 'prior function count'
$spec=Get-HBinding
Reject 'Host expected OFFICEASSIST' {Assert-GHost $spec}
$reportFile="$EvidenceRoot\Phase7GR\Phase7G-R-return-WVE.txt"
CheckPath $reportFile
$line=@([IO.File]::ReadAllLines($reportFile)|Where-Object {$_.StartsWith('{"phase":')})
Check ($line.Count -eq 1 -and (Get-GTextHash $line[0]) -ceq $spec.evidence) '7G-R evidence'
$oa=$line[0]|ConvertFrom-Json
foreach($name in 'package','cli','signer','original','holds'){
    Check ($spec[$name] -ceq $oa.$name) $name
}
Check ($spec.identity -ceq $oa.oa_identity -and $spec.length -eq $oa.bytes -and $spec.combined -ceq $oa.task_markers) 'local binding'
$info=New-HStartInfo $spec
Check ($info.FileName -ceq 'C:\Program Files\WindowsApps\OpenAI.Codex_26.1215.8310.0_x64__2p2nqsd0c76g0\app\resources\codex.exe' -and
    $info.Arguments -ceq '--version' -and !$info.UseShellExecute -and $info.CreateNoWindow -and
    $info.RedirectStandardInput -and $info.RedirectStandardOutput -and $info.RedirectStandardError -and
    $info.WorkingDirectory -ceq 'C:\Users\OfficeAssistLogin\H7-8310-83239343') 'exact executable and only --version'
'PASS archived script, prior definitions, 7G-R binding, no scheduler validation, one fixed --version call site.'
$lab=Join-Path (Split-Path -Parent $ZipPath) ('test-'+[guid]::NewGuid().ToString('N').Substring(0,8)+'.tmp')
[void](New-Item -Path $lab -ItemType Directory)
CheckPath $lab
$local="$lab\Baseline.sha256"
[IO.File]::WriteAllBytes($local,$items['Baseline.sha256'])
$localSpec=$spec.Clone()
$localSpec.exe=$local
$localSpec.cli=$spec.inventory
$localSpec.length=([IO.FileInfo]::new($local)).Length
$file=[IO.File]::OpenRead($local)
try{
    $localSpec.identity=Get-LtFileIdentity $file
    Assert-HFile $localSpec $file
    Assert-HFile $localSpec $file
    $localSpec.identity=$spec.identity
    Reject 'Retained identity' {Assert-HFile $localSpec $file}
    $localSpec.identity=Get-LtFileIdentity $file
    $localSpec.cli='0'*64
    Reject 'Retained hash' {Assert-HFile $localSpec $file}
}finally{$file.Dispose()}
'PASS retained file checks on local inventory, including repeated hash and independent handle.'
$inputPath="$EvidenceRoot\Phase7E\Task-7E-R.utf8.txt"
CheckPath $inputPath
$script:xml=$utf8.GetString([IO.File]::ReadAllBytes($inputPath))
Check ((Get-GTextHash $script:xml) -ceq $oa.original) 'original XML'
$sample='codex-cli 0.0.0-test.1'
foreach($s in $sample,($sample+[char]10),($sample+[char]13+[char]10)){
    Check ((Get-HVersion @{exit=0;stdout=$s;stderr=''}) -ceq $sample) 'single line'
}
foreach($s in 'codex-cli 0.0.0','codex-cli 0.0.0-alpha.0.1+build.2'){
    Check ((Get-HVersion @{exit=0;stdout=$s;stderr=''}) -ceq $s) 'version format'
}
foreach($s in @($null,'','0.0.0',(' '+$sample),($sample+' '),($sample+[char]10+'extra'),('codex-cli 0.0.0-'+'a'*129),
    'codex-cli unknown','codex-cli error','codex-cli 1','codex-cli 1.2','codex-cli 1.2.3+','codex-cli 1.2.3.4')){
    Reject 'Expected one codex-cli' {Get-HVersion @{exit=0;stdout=$s;stderr=''}}
}
$script:scenario='ok'
$script:launches=0
$script:reads=0
function Assert-GHost($Spec){}
function Assert-GStore($Spec){}
function Assert-HFile($Spec,$File){}
function Read-GBaseline($Folder,$Base,$Spec,$Baseline){
    $script:reads++
    $state=[pscustomobject]@{identity=$spec.identity;xml=$script:xml}
    if($script:scenario -eq 'pre-id' -or ($script:scenario -eq 'post-id' -and $script:reads -eq 2)){$state.identity='changed'}
    if($script:scenario -eq 'pre-xml' -or ($script:scenario -eq 'post-xml' -and $script:reads -eq 2)){$state.xml+=' '}
    if($script:scenario -eq 'race') {[IO.File]::WriteAllText("$($spec.folder)\version-started.txt",'other')}
    $state
}
function Invoke-HProcess($Spec){
    $script:launches++
    Check ([IO.File]::Exists("$($spec.folder)\version-started.txt")) 'prelaunch guard'
    if($script:scenario -eq 'launch-error'){throw 'Simulated startup error'}
    $stdout=if($script:scenario -eq 'extra'){$sample+[char]10+'extra'}else{$sample+[char]10}
    $stderr=if($script:scenario -eq 'stderr'){'warning'}else{''}
    $exitCode=if($script:scenario -eq 'nonzero'){1}else{0}
    $proc=[pscustomobject]@{
        StandardInput=[IO.StringWriter]::new()
        StandardOutput=[IO.StringReader]::new($stdout)
        StandardError=[IO.StringReader]::new($stderr)
        ExitCode=$exitCode
    }
    $proc|Add-Member ScriptMethod WaitForExit {param($timeout) ($timeout -eq 15000 -and $script:scenario -ne 'timeout')}
    Read-HProcess $proc
}
$driverTest={Invoke-HObservation $spec $null $null}
foreach($case in 'ok','pre-id','pre-xml','race','post-id','post-xml','timeout','launch-error','extra','stderr','nonzero'){
    $script:scenario=$case
    $script:reads=0
    $script:launches=0
    $spec.folder="$lab\$case"
    [void][IO.Directory]::CreateDirectory($spec.folder)
    $expect=@{'pre-id'='7G-R OA identity';'pre-xml'='Task export';race='already exists';'post-id'='Post-check failed*7G-R OA identity'
        'post-xml'='Post-check failed*Task export';timeout='Version timeout';'launch-error'='Simulated startup error'
        extra='Expected one codex-cli';stderr='Unexpected version stderr';nonzero='Version exit'}
    if($case -eq 'ok'){
        $result=(& $driverTest 6>$null)|ConvertFrom-Json
        Check ($result.version -ceq $sample -and $result.exit -eq 0 -and $result.calls -eq 1 -and
            $result.postcheck -ceq 'PASS' -and !$result.approved -and !$result.enabled) 'result scope'
    }else{Reject $expect[$case] {& $driverTest 6>$null}}
    if($case -in 'pre-id','pre-xml','race'){
        Check ($script:launches -eq 0 -and $script:reads -eq 1) "$case preflight"
    }else{
        Reject 'Unexpected path' $driverTest
        Check ($script:launches -eq 1 -and $script:reads -eq 2) "$case duplicate and post-check"
    }
}
"PASS $script:rejected negative cases. One simulated call on success, no replay on timeout, error or evidence change."
'PASS WVE simulation only. No scheduler, CLI, worker, live queue or production activity.'
