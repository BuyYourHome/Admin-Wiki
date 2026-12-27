# Offline only. No installed paths, task registration, CLI, network or queue calls.
$ErrorActionPreference = 'Stop'
$src = [IO.Path]::GetFullPath("$PSScriptRoot\..")
. "$src\release\Preview-StudioUpgrade.ps1"
. "$src\low-token\Common.ps1"
. "$src\StudioEvidence.ps1"

function Assert-PreviewCase($Condition,[string]$Reason) {
    if (!$Condition) { throw "Failed $Reason" }
}
function Assert-PreviewRefusal([scriptblock]$Action,[string]$Reason) {
    try { $null = & $Action } catch {
        if ($_.Exception.Message -notmatch $Reason) { throw }
        return
    }
    throw "Missing refusal for $Reason"
}

$source = Get-StudioPreviewSources $src
$files = 'Common.ps1','Process.ps1','Canary.Guards.ps1','Invoke-LowTokenWorker.ps1','Invoke-CodexQueueAdapter.ps1','Invoke-ManagerCommand.ps1','Invoke-LowTokenWorkerHidden.vbs'
$parts = @(foreach ($f in $files | Sort-Object) { $f+':'+(Get-FileHash -LiteralPath "$src\low-token\$f").Hash })
$parts += 'Message-Integrity.ps1:'+(Get-FileHash -LiteralPath "$src\Message-Integrity.ps1").Hash
Assert-PreviewCase ($source.package -ceq (Get-LtSha256 ($parts -join "`n"))) 'exact seven scripts plus parent integrity hash'
Assert-PreviewCase ($source.adapter -ceq (Get-FileHash -LiteralPath "$src\low-token\Invoke-CodexQueueAdapter.ps1").Hash) 'raw adapter bytes'

$sid = 'S-1-5-21-111-222-333-444'
$action = Get-StudioPreviewArguments '0.4.8'
$xml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.3" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
 <RegistrationInfo><Description>Preserve 0.4.8 and PT55S</Description></RegistrationInfo>
 <Triggers><TimeTrigger><Repetition><Interval>PT1M</Interval></Repetition><Enabled>true</Enabled></TimeTrigger></Triggers>
 <Principals><Principal id="Author"><UserId>$sid</UserId><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal></Principals>
 <Settings><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy><Enabled>false</Enabled><ExecutionTimeLimit>PT55S</ExecutionTimeLimit></Settings>
 <Actions Context="Author"><Exec><Command>C:\Windows\System32\wscript.exe</Command><Arguments>$action</Arguments></Exec></Actions>
</Task>
"@
foreach ($text in $xml.Replace("`r`n","`n"),$xml.Replace("`r`n","`n").Replace("`n","`r`n")) {
    $next = New-StudioPreviewTask $text $sid
    $expected = $text.Replace($action,(Get-StudioPreviewArguments '0.4.13')).Replace('>PT55S<','>PT6M30S<')
    Assert-PreviewCase ($next.Equals($expected,[StringComparison]::Ordinal)) 'exact task-only delta'
}
foreach ($bad in @(
    $xml.Replace('>false<','>true<')
    $xml.Replace('IgnoreNew','Queue')
    $xml.Replace('PT1M','PT5M')
    $xml.Replace('PT55S','PT60S')
    $xml.Replace($sid,'S-1-5-18')
    $xml.Replace('LeastPrivilege','HighestAvailable')
    $xml.Replace('wscript.exe','cmd.exe')
    $xml.Replace('"Live"','"Live" "extra"')
    $xml.Replace('</TimeTrigger>','<ExecutionTimeLimit>PT10S</ExecutionTimeLimit></TimeTrigger>')
    $xml.Replace('</Actions>','<Exec><Command>bad.exe</Command></Exec></Actions>')
    $xml.Replace('</Triggers>','<LogonTrigger/></Triggers>')
)) { Assert-PreviewRefusal { New-StudioPreviewTask $bad $sid } 'task|rewrite' }
$hash = Get-StudioPreviewHash $xml
Assert-PreviewCase ((Resolve-StudioPreviewText 'test' @($next,$xml) $hash @()) -ceq $xml) 'exact raw XML over another representation'
Assert-PreviewRefusal { Resolve-StudioPreviewText 'test' $next $hash @() } 'fingerprint'
# Exercise an encoded copy without creating a temporary file.
$fixturePath = "$src\StudioEvidence.ps1"
$fixture = [IO.File]::ReadAllText($fixturePath)
$copy = [pscustomobject]@{Path=$fixturePath; Hash=(Get-FileHash -LiteralPath $fixturePath).Hash}
$line = $fixture -replace '\r?\n\z',''
Assert-PreviewCase ((Resolve-StudioPreviewText 'test' @('other',$line) $copy.Hash @($copy)) -ceq $line) 'saved text with final newline'
Assert-PreviewRefusal { Resolve-StudioPreviewText 'test' @($xml,$next) $copy.Hash @($copy) } 'differs'
$evidence = [pscustomobject]@{
    Release='0.4.8'; TaskEnabled=$false; JeanWorkerPin=$false; ManagerPinMatch=$false
    InstalledMatch=$false; ProcedureReady=$false; MarkerCount=9; JournalCount=22
    Digest='147809D51785CE0763BE78C819ABCFE473F99FECE50EE399870E64AE79998155'
}
Assert-StudioPreviewEvidence $evidence
$evidence.MarkerCount++
Assert-PreviewRefusal { Assert-StudioPreviewEvidence $evidence } 'baseline'

$base = 'C:\Users\wesbr\AppData\Local\BuyYourHome\PRMessaging'
$rooms = @(foreach ($name in 'create-pr','bathroom-fixtures','smart-house','codex-environment','jean-wright') {
    $manifest = Read-LtJson "$src\..\..\config\pr-messaging-manifests\$name.json"
    [pscustomobject]@{project_room=$manifest.project_room; task_id=$manifest.task_id; machine=$manifest.execution_machine}
})
$config = [pscustomobject]@{
    schema_version=1; release='0.4.8'; expected_machine='WESSTUDIO'; expected_sid=$sid
    owner='low-token-wesstudio'; generation='0.4.0'; dispatcher_task_id='01a06337-1b59-7dc2-9586-6660eb7b5da7'
    client_path="$base\client.json"; queue_path='\\WES-VIDEOEDITOR\BYH-PRMessaging$'
    state_directory="$base\low-token\production"; adapter_kind='CodexQueue'
    adapter_path="$base\low-token\releases\0.4.8\low-token\Invoke-CodexQueueAdapter.ps1"; adapter_sha256='A'*64
    manager_path='C:\Codex\Wiki Files\tools\pr-messaging\Manage-ProjectRoomMessage.ps1'
    manager_sha256='EB131C0E98AC6D169F9A5A38E4F55D4EA4CD4DE41519CEC625D7721083BEB4D1'
    manifest_directory='C:\Codex\Wiki Files\config\pr-messaging-manifests'; destinations=$rooms[0..3]
    cli_path='C:\Users\wesbr\AppData\Local\OpenAI\Codex\bin\abcdef12\codex.exe'
    cli_sha256='E98C516F1C8935789AABE9122EE7E05EC4C3EFD1BA6ACF179242E031C495B99E'
    powershell_path='C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
    queued_receipt_warning_seconds=600; max_tick_seconds=55; package_sha256='b'*64
}
$client = [pscustomobject]@{schema_version=1; machine='WESSTUDIO'; queue_path=$config.queue_path; registrations=$rooms}
$journal = [pscustomobject]@{schema_version=2; machine='WESSTUDIO'; sid=$sid; owner=$config.owner; generation=$config.generation; entries=@()}
$path = 'C:\Program Files\WindowsApps\OpenAI.Codex_26.1218.6710.0_x64__2p2nqsd0c76g0\app\resources\codex.exe'
$cli = '354298E06C4272B6E5413BFD0554BC8F35E7862BC0DABE432909948964751BEB'
function Get-FixturePreview { New-StudioPreviewConfig $config $client $journal $sid $source $path $cli }
$original = Get-LtVersion $config
$new = Get-FixturePreview
Assert-PreviewCase ($original -ceq (Get-LtVersion $config)) 'preserve predecessor'
$changed = @($new.PSObject.Properties.Name | Where-Object { (Get-LtVersion $config.$_) -cne (Get-LtVersion $new.$_) } | Sort-Object)
Assert-PreviewCase (($changed -join ',') -ceq 'adapter_path,adapter_sha256,cli_path,cli_sha256,manager_sha256,max_tick_seconds,package_sha256,release') 'only proposed configuration fields'
Assert-PreviewCase ($new.max_tick_seconds -eq 180 -and $new.package_sha256 -ceq $source.package -and $new.cli_sha256 -ceq $cli) 'candidate pins and budget'
Assert-PreviewRefusal { $cli='0'*64; Get-FixturePreview } 'candidate executable'
Assert-PreviewRefusal { $config=$config.PSObject.Copy(); $config.cli_sha256='F'*64; Get-FixturePreview } 'prior executable'
Assert-PreviewRefusal { $config=$config.PSObject.Copy(); $config.destinations=$rooms; Get-FixturePreview } 'Jean pin'
Assert-PreviewRefusal { $config=$config.PSObject.Copy(); $config.destinations=$rooms[0,1,1,3]; Get-FixturePreview } 'binding'
Assert-PreviewRefusal { $journal=$journal.PSObject.Copy(); $journal.entries=@([pscustomobject]@{destination_task_id=$rooms[4].task_id}); Get-FixturePreview } 'Jean history'
'PASS offline Studio upgrade preview. Exact disabled task changes, reversible XML, worker hashes, configuration scope and refusals.'
