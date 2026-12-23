# Windows PowerShell 5.1. Only materialize the fixture subset of the reviewed Git tree.
$ErrorActionPreference='Stop'
$revision='9a70cca0fbe46718a99b995d8f913fafafd05882'
if($MyInvocation.InvocationName -eq '.' -or $PSVersionTable.PSVersion.Major -ne 5){throw 'Run in a new Windows PowerShell process'}
$repo=(& git -C $PSScriptRoot rev-parse --show-toplevel)
if($LASTEXITCODE -ne 0 -or !$repo){throw 'Git checkout required'}
Set-Location -LiteralPath $repo
$scratch=Join-Path (Get-Location).Path ('retire-'+[guid]::NewGuid().ToString('N')+'.tmp')
git check-ignore -q -- ([IO.Path]::GetFileName($scratch))
if($LASTEXITCODE -ne 0){throw 'Scratch must be ignored'}
New-Item -ItemType Directory -Path $scratch | Out-Null
$env:TEMP=$scratch
$env:TMP=$scratch
$base=Join-Path ([IO.Path]::GetTempPath()) ('retirement-'+[guid]::NewGuid().ToString('N'))
$pkg=Join-Path $base 'low-token'
New-Item -ItemType Directory -Path "$pkg\tests","$pkg\installer" -Force | Out-Null
$utf=[Text.UTF8Encoding]::new($true)
function Export-FixtureSource($name,$target){
    $lines=git show ("{0}:tools/pr-messaging/{1}" -f $revision,$name)
    if($LASTEXITCODE -ne 0 -or !$lines){throw "Missing source $name"}
    [IO.File]::WriteAllLines($target,$lines,$utf)
}
Export-FixtureSource 'Message-Integrity.ps1' "$base\Message-Integrity.ps1"
foreach($name in 'Common','Process','Invoke-LowTokenWorker','Invoke-ManagerCommand',
  'Manage-ProjectRoomMessage.Development','Canary.Guards','Manager.Extensions',
  'tests/Test-LowTokenWorker','tests/HoldFixtures','tests/FakeAdapter'){
    Export-FixtureSource "low-token/$name.ps1" "$pkg\$name.ps1"
}
function Replace-Once($path,$from,$to){
    $s=[IO.File]::ReadAllText($path)
    if($s.IndexOf($from) -lt 0 -or $s.IndexOf($from) -ne $s.LastIndexOf($from)){throw "Revision mismatch $from"}
    [IO.File]::WriteAllText($path,$s.Replace($from,$to),$utf)
}
# Same development CLI stub as the protected release's Test-PersistentHolds.
[IO.File]::WriteAllText("$pkg\installer\CliReview.ps1",'function Open-LtVerifiedCli { @{file=[IO.MemoryStream]::new()} };function Assert-LtCurrentCli {}',$utf)
$common="$pkg\Common.ps1"
$workerFile="$pkg\Invoke-LowTokenWorker.ps1"
$build=node "$PSScriptRoot\build.cjs" --phase6 | ConvertFrom-Json
if($LASTEXITCODE -or !$build.out){throw 'Build failed'}
$media=$build.out
Write-Host "Review $media $($build.inventory)"
foreach($path in Get-ChildItem -LiteralPath $media -File -Recurse -Filter '*.ps1'){
    $errors=$null
    [void][System.Management.Automation.Language.Parser]::ParseFile($path.FullName,[ref]$null,[ref]$errors)
    if($errors){throw ($errors|Out-String)}
}
Copy-Item "$media\low-token\Common.ps1" $common -Force
Copy-Item "$media\low-token\Invoke-LowTokenWorker.ps1" $workerFile -Force
Copy-Item "$media\manager-bundle\low-token\Manager.Extensions.ps1" "$pkg\Manager.Extensions.ps1" -Force
try{
    & $workerFile -Mode Live -ConfigPath "$scratch\absent.json"
    throw 'Review worker unexpectedly ran'
}catch{if($_.Exception.Message -ne 'UnboundReviewMedia'){throw}}
Replace-Once $workerFile "throw 'UnboundReviewMedia'" '# isolated fixture only'
. $common
Get-LtManifestSnapshot "$media\manifests\$($build.digest)" $build.digest | Out-Null
Get-LtManagerBundleHash "$media\manager-bundle"
try{Assert-PilotConfig $null 'test';throw 'Unbound media accepted'}catch{if($_.Exception.Message -ne 'PilotUnbound'){throw}}
# Substitute only the temporary fixture's environment and pins. No production adapter.
Replace-Once $workerFile 'if($Mode -cne ''Live''){throw ''PilotManualScopeRequired''}' 'if($Mode -cne ''Validation''){throw ''FixtureOnly''}'
Replace-Once $common "'UNBOUND_REVIEW_ONLY'" '$env:TEST_DECISION'
Replace-Once $common "'0.4.16-rc1'" "'0.2.0'"
Replace-Once $common "'01a09d84-a309-7591-a790-e770fcb53dee'" "'22222222-2222-4222-8222-222222222222'"
Replace-Once $common "'S-1-5-21-2400897705-814644915-876046736-1010'" '[Security.Principal.WindowsIdentity]::GetCurrent().User.Value'
Replace-Once $common "'62d75169b867bfd6d5c61b9e8f209fde972d7b5a6c47ea692f75d2e9cbaf3fea'" '$env:TEST_REGISTER'
$status=Read-LtJson "$PSScriptRoot\pilot-status.json"
Replace-Once "$pkg\tests\Test-LowTokenWorker.ps1" "id='test-synthetic-001'" ("id='"+$status.payload.pilot_id+"'")
Replace-Once $common 'function Assert-Phase6Disabled {' 'function Assert-Phase6Disabled { return;'
Replace-Once "$pkg\installer\CliReview.ps1" 'function Assert-LtCurrentCli {}' 'function Assert-LtCurrentCli {};function Assert-Phase6Cli {}'
Replace-Once $common '& $Config.manager_path -Action Get -MessageId $row.message_id' '& $Config.manager_path -FixtureRoot $Config.fixture_root -Action Get -MessageId $row.message_id'
Replace-Once $common '& $Config.manager_path -Action Get -MessageId $Id' '& $Config.manager_path -FixtureRoot $Config.fixture_root -Action Get -MessageId $Id'
$guard='. '''+$common.Replace("'","''")+''''
$guard+=[Environment]::NewLine+'Assert-LtAdapterHolds (Read-LtJson "$FixtureRoot\config.json") $FixtureRoot $MessageId $AttemptId $ThreadId'
Replace-Once "$pkg\tests\FakeAdapter.ps1" '# Each invocation' ($guard+[Environment]::NewLine+'# Each invocation')
. "$pkg\tests\Test-LowTokenWorker.ps1" -LibraryOnly
. "$pkg\tests\HoldFixtures.ps1"
$env:COMPUTERNAME='OFFICEASSIST'
foreach($fault in 'None','AfterAdapter'){
    $f=Fixture
    Initialize-HoldFixture $f absent
    Add-FixtureManifests $f | Out-Null
    $row=$f.rows[0]
    $f.task=$row.task_id
    $peer=Record $f
    $peer.destination.task_id=$f.task
    $peer.destination.project_room=$row.project_room
    $peer.source.task_id='01a03956-fe55-7f62-9c0a-17c18f763320'
    $peer.source.project_room='Email Monitor'
    $peer.payload=$status.payload
    $peer.authorization=$status.authorization
    $peer.references=@()
    $peer.payload_hash=Get-LtPayloadHash $peer
    SaveRecord $f $peer
    $jp="$($f.state)\journal.json"
    $saved=Get-LtVersion (Read-LtJson $jp).entries
    $hashes=@{}
    foreach($p in $f.evidence){$hashes[$p]=(Get-FileHash $p).Hash}
    $cfg=Read-LtJson $f.config
    $held=Read-LtJson "$($f.queue)\records\$($row.message_id).json"
    $now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $packageName='OpenAI.Codex_26.1215.5372.0_x64__2p2nqsd0c76g0'
    $prior=Join-Path $f.state 'last-cli-result.json'
    Write-LtJson $prior @{message_id='unrelated';attempt_id='prior';thread_id=$f.source}
    $cfg|Add-Member invoice_pilot ([ordered]@{id=$f.id;start=$now-2;end=$now+600;approval='simulation-only'
      cli='EEC68E349BE489DAE916A63C8D63DED1E5ED4467D8938672F48FD8FCD3F47E57';package=$packageName
      path="C:\Program Files\WindowsApps\$packageName\app\resources\codex.exe";record=(Get-LtVersion $held)
      previous=(Get-FileHash $prior).Hash;identity=(('AB-'*23)+'AB')
      entry=(Get-LtVersion (Read-LtJson $jp).entries[0]);payload=$peer.payload_hash})
    $cfg|Add-Member cli_sha256 $cfg.invoice_pilot.cli
    $cfg|Add-Member cli_package_full_name $cfg.invoice_pilot.package
    $cfg|Add-Member cli_path $cfg.invoice_pilot.path
    Write-LtJson $f.config $cfg
    $cfg=Read-LtJson $f.config
    $env:TEST_REGISTER=$cfg.hold_register_sha256
    $env:TEST_DECISION=Get-LtVersion $cfg.invoice_pilot
    Assert-Phase6Binding $cfg
    $drift=Read-LtJson $f.config
    $drift.invoice_pilot.cli='0'*64
    try{Assert-Phase6Binding $drift;throw 'CLI drift accepted'}catch{Assert ($_.Exception.Message -eq 'PilotBindingDrift') $_.Exception.Message}
    $expired=Read-LtJson $f.config
    $expired.invoice_pilot.end=$now-1
    $env:TEST_DECISION=Get-LtVersion $expired.invoice_pilot
    try{Assert-PilotConfig $expired $f.id;throw 'Expired decision accepted'}catch{Assert ($_.Exception.Message -eq 'PilotWindow') $_.Exception.Message}
    $env:TEST_DECISION=Get-LtVersion $cfg.invoice_pilot
    $wrong=Record $f
    $wrong.source.task_id=$row.task_id
    try{Assert-PilotPeer $cfg $wrong;throw 'Wrong source accepted'}catch{Assert ($_.Exception.Message -eq 'PilotRecord') $_.Exception.Message}
    $holds=@(Read-LtHolds $cfg $f.root)
    Assert (Test-LtHeld $holds $row.message_id 'new-attempt' $row.task_id $row.project_room)
    foreach($wrong in $row.message_id,$holds[1].message_id,'unrelated'){
        try{Assert-PilotConfig $cfg $wrong;throw 'Other message accepted'}catch{Assert ($_.Exception.Message -eq 'PilotScope') $_.Exception.Message}
    }
    if($fault -eq 'None'){
        $pin=$env:TEST_DECISION
        $env:TEST_DECISION='invalid'
        $blocked=Tick $f
        Assert ($blocked.status -eq 'Blocked' -and !$blocked.claims -and !(CountSubmissions $f)) 'Wrong decision accepted'
        $env:TEST_DECISION=$pin
    }
    $first=Tick $f Validation $fault
    Assert ($first.claims -eq 1 -and $first.submissions -eq 1 -and (CountSubmissions $f) -eq 1) ($first|Select-Object status,claims,submissions,candidates,attention,error,failure_phase|ConvertTo-Json -Depth 5)
    $sent=Read-LtJson (Get-ChildItem $f.root -Filter 'submission-*.json').FullName
    $r=Record $f
    Assert ($sent.message_id -ceq $f.id -and $sent.thread_id -ceq $f.task -and $r.attempt_count -eq 1 -and $sent.attempt_id -ceq $r.attempts[0].attempt_id)
    if($fault -eq 'AfterAdapter'){
        Assert ($first.status -eq 'Blocked')
        $recovery=Tick $f
        Assert ((Record $f).state -eq 'Delivery Ambiguous' -and (CountSubmissions $f) -eq 1) ($recovery|ConvertTo-Json -Depth 5)
    }else{Assert ($first.status -eq 'TickComplete') ($first|Select-Object status,error,attention|ConvertTo-Json -Depth 5)}
    $argsForManager=@{FixtureRoot=$f.root;QueuePath=$f.queue;MessageId=$f.id;ActorTaskId=$f.task;ActorProjectRoom=$row.project_room}
    & $manager @argsForManager -Action Accept | Out-Null
    Assert ((Record $f).state -eq 'Accepted')
    & $manager @argsForManager -Action StartProcessing | Out-Null
    Assert ((Record $f).state -eq 'Processing')
    & $manager @argsForManager -Action Complete -ResultJson '{"fixture":true}' | Out-Null
    $end=Tick $f
    $final=Record $f
    Assert ($end.status -eq 'TickComplete' -and $final.state -eq 'Completed' -and $final.receipt -and $final.result -and
      $final.attempts[0].outcome -eq 'Delivered') ($end|ConvertTo-Json -Depth 6)
    $again=Tick $f
    Assert ($again.status -eq 'TickComplete' -and !$again.claims -and (CountSubmissions $f) -eq 1)
    $journal=Read-LtJson $jp
    Assert ($journal.entries.Count -eq 3 -and (Get-LtVersion $journal.entries[0..1]) -ceq $saved -and $journal.entries[2].phase -eq 'closed')
    foreach($p in $hashes.Keys){Assert ((Get-FileHash $p).Hash -ceq $hashes[$p]) $p}
    if($fault -eq 'AfterAdapter'){
        $late=Get-LtSubmissionMarkerPath $f.state $row.message_id $row.attempt_id
        Write-LtJson $late @{message_id=$row.message_id;attempt_id=$row.attempt_id}
        $blocked=Tick $f
        Assert ($blocked.status -eq 'Blocked' -and !$blocked.claims -and (CountSubmissions $f) -eq 1) 'Late evidence ignored'
    }
    Write-Output "PASS $fault one simulated submission, delivered and completed, both holds preserved"
}
