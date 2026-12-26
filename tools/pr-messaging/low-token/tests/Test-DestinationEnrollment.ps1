[CmdletBinding()]
param([string]$EvidenceDirectory)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\Test-LowTokenWorker.ps1" -LibraryOnly

function EnrollmentFixture([string]$room='Codex Environment',[string]$skill='codex-environment') {
    $f=Fixture
    $machine=$env:COMPUTERNAME;$dispatcher=$f.source;$task=$f.task
    $client=[pscustomobject]@{machine=$machine;registrations=@([pscustomobject]@{project_room=$room;task_id=$task})}
    $manifest=[pscustomobject]@{
        schema_version=2;project_room=$room;skill=$skill;task_id=$task;dispatchable=$false;execution_machine=$machine
        accepted_message_types=@('status');messaging_readiness=[pscustomobject]@{status='validation_ready';validation_message_id=$f.id;dispatcher_task_id=$dispatcher;dispatcher_automation_id='pr-messaging-dispatcher';cross_machine_source='REMOTE-SOURCE';manual_intervention=$null}
    }
    $record=Record $f;$record.destination.project_room=$room;$record.destination.machine=$machine;$record.source.machine='REMOTE-SOURCE';$record.payload_hash=Get-LtPayloadHash $record
    $config=Read-LtJson $f.config;$config.expected_machine=$machine;$config.dispatcher_task_id=$dispatcher
    $config|Add-Member destinations @([pscustomobject]@{project_room='Existing Room';task_id='33333333-3333-4333-8333-333333333333';machine=$machine}) -Force
    [pscustomobject]@{f=$f;machine=$machine;room=$room;dispatcher=$dispatcher;task=$task;client=$client;manifest=$manifest;record=$record;config=$config;hash=$record.payload_hash}
}
function Enroll($x){New-LtValidationEnrollmentConfig $x.config $x.client @($x.manifest) $x.record $x.machine $x.dispatcher $x.room $x.task $x.f.id $x.hash}

Check 'validation destination enrollment is additive and preserves config identity' {
    $x=EnrollmentFixture;$answer=Enroll $x
    Assert (!$answer.already_enrolled -and @($answer.config.destinations).Count -eq 2)
    Assert (@($answer.config.destinations|Where-Object project_room -eq 'Existing Room').Count -eq 1)
    Assert (@($answer.config.destinations|Where-Object {$_.project_room -ceq $x.room -and $_.task_id -ceq $x.task -and $_.machine -ceq $x.machine}).Count -eq 1)
    Assert ($answer.config.owner -ceq $x.config.owner -and $answer.config.generation -ceq $x.config.generation -and $answer.config.state_directory -ceq $x.config.state_directory)
}
Check 'validation destination enrollment is idempotent without duplicate pin' {$x=EnrollmentFixture;$first=Enroll $x;$x.config=$first.config;$second=Enroll $x;Assert ($second.already_enrolled -and @($second.config.destinations).Count -eq 2)}
Check 'Smart House validation endpoint is eligible only with its matching skill' {
    $x=EnrollmentFixture 'Smart House' 'smart-house';Assert ((Enroll $x).config.destinations.Count -eq 2)
    $x.manifest.skill='codex-environment';$rejected=$false
    try{Enroll $x|Out-Null}catch{$rejected=$true};Assert $rejected
}
Check 'House Render validation endpoint is eligible only with its matching skill' {
    $x=EnrollmentFixture 'House Render' 'house-render';Assert ((Enroll $x).config.destinations.Count -eq 2)
    $x.manifest.skill='smart-house';$rejected=$false
    try{Enroll $x|Out-Null}catch{$rejected=$true};Assert $rejected
}
Check 'Medicare validation endpoint is eligible only with its matching skill' {
    $x=EnrollmentFixture 'Medicare' 'medicare';Assert ((Enroll $x).config.destinations.Count -eq 2)
    $x.manifest.skill='house-render';$rejected=$false
    try{Enroll $x|Out-Null}catch{$rejected=$true};Assert $rejected
}
Check 'Jean Wright enrollment is limited to the reviewed room, task, machine and dispatcher' {
    $task='019e8e54-f8c3-7233-88dd-e1dffd79c9a6'
    $dispatcher='01a06337-1b59-7dc2-9586-6660eb7b5da7'
    $other='11111111-1111-4111-8111-111111111111'
    Assert ((Get-LtValidationEnrollmentSkill 'Jean Wright' $task 'WESSTUDIO' $dispatcher) -ceq 'jean-wright')
    foreach ($identity in @(
        @('Smart House',$task,'WESSTUDIO',$dispatcher),
        @('Jean Wright',$other,'WESSTUDIO',$dispatcher),
        @('Jean Wright',$task,'OFFICEASSIST',$dispatcher),
        @('Jean Wright',$task,'WESSTUDIO',$other)
    )) {
        $errorText=$null
        try { Get-LtValidationEnrollmentSkill @identity | Out-Null } catch { $errorText=$_.Exception.Message }
        Assert ($errorText -ceq 'EnrollmentEndpointNotAuthorized')
    }
}
Check 'unreviewed validation endpoint is rejected' {
    $x=EnrollmentFixture 'Other Room' 'other-room';$rejected=$false
    try{Enroll $x|Out-Null}catch{$rejected=$true};Assert $rejected
}
foreach($fault in @('record-hash','record-machine','record-task','record-attempt','business','manifest-status','manifest-message','manifest-dispatcher','manifest-automation','manifest-manual','registration-duplicate','destination-conflict')){
    Check ('validation destination enrollment rejects '+$fault) {
        $x=EnrollmentFixture
        switch($fault){
            'record-hash'{$x.hash='a'*64}
            'record-machine'{$x.record.destination.machine='OTHER';$x.record.payload_hash=Get-LtPayloadHash $x.record;$x.hash=$x.record.payload_hash}
            'record-task'{$x.record.destination.task_id='44444444-4444-4444-8444-444444444444';$x.record.payload_hash=Get-LtPayloadHash $x.record;$x.hash=$x.record.payload_hash}
            'record-attempt'{$x.record.attempt_count=1;$x.record.attempts=@([pscustomobject]@{attempt_id='attempt-one';outcome='NotDelivered'});$x.record.payload_hash=Get-LtPayloadHash $x.record;$x.hash=$x.record.payload_hash}
            'business'{$x.record.payload.business_action_authorized=$true;$x.record.payload_hash=Get-LtPayloadHash $x.record;$x.hash=$x.record.payload_hash}
            'manifest-status'{$x.manifest.messaging_readiness.status='ready'}
            'manifest-message'{$x.manifest.messaging_readiness.validation_message_id='other-message'}
            'manifest-dispatcher'{$x.manifest.messaging_readiness.dispatcher_task_id='44444444-4444-4444-8444-444444444444'}
            'manifest-automation'{$x.manifest.messaging_readiness.dispatcher_automation_id='other-automation'}
            'manifest-manual'{$x.manifest.messaging_readiness.manual_intervention=$false}
            'registration-duplicate'{$x.client.registrations=@($x.client.registrations)+@($x.client.registrations[0])}
            'destination-conflict'{$x.config.destinations+=@([pscustomobject]@{project_room=$x.room;task_id='44444444-4444-4444-8444-444444444444';machine=$x.machine})}
        }
        $rejected=$false;try{Enroll $x|Out-Null}catch{$rejected=$true};Assert $rejected
    }
}
Check 'installer enrollment is scoped and preserves runtime structures' {
    $text=Get-Content -Raw -LiteralPath (Join-Path $release 'Install-LowTokenWorker.ps1');$start=$text.IndexOf("if(`$Action -eq 'EnrollValidationDestination')");$end=$text.IndexOf("if(`$Action -eq 'UpgradeLive')",$start)
    Assert ($start -ge 0 -and $end -gt $start);$block=$text.Substring($start,$end-$start)
    Assert ($block.Contains("`$ExpectedMachine -cne 'WESSTUDIO'") -and $block.Contains('Codex Environment') -and $block.Contains('019f84d0-78d4-7013-8c07-42c01f961be1'))
    Assert ($block.Contains('Smart House') -and $block.Contains('01a14585-ffe6-7850-8db1-efcdd58e7071') -and $block.Contains('smart-house.json'))
    Assert ($block.Contains('House Render') -and $block.Contains('01a178f1-8292-7aa3-863d-f6de8a3c44f7') -and $block.Contains('house-render.json'))
    Assert ($block.Contains('Medicare') -and $block.Contains('01a198bd-6bd0-7013-bd02-2b26a715e552') -and $block.Contains('medicare.json'))
    Assert ($block.Contains('Jean Wright') -and $block.Contains('019e8e54-f8c3-7233-88dd-e1dffd79c9a6') -and $block.Contains('jean-wright.json'))
    foreach($required in @('ExpectedManifestSha256','ExpectedValidationPayloadHash','ExpectedConfigSha256','ExpectedOwnerGeneration','Get-LtReviewedCli','Invoke-LtValidationEnrollment')){Assert $block.Contains($required) ('Missing guard '+$required)}
    Assert (!$block.Contains('Set-ScheduledTask') -and !$block.Contains('Write-LtJson $ownerPath') -and !$block.Contains('Write-LtJson $journalPath'))
    Assert (!$block.Contains('Disable-ScheduledTask') -and !$block.Contains('Enable-ScheduledTask'))
    $application=Get-Content -Raw -LiteralPath (Join-Path $release 'installer\Enrollment.ps1')
    foreach($required in @('worker.lock','FileShare]::None','File]::Replace','New-LtValidationEnrollmentConfig','journalHash','ownerHash')){Assert $application.Contains($required) ('Missing application guard '+$required)}
    Assert (!$application.Contains('WriteAllBytes($configPath') -and !$application.Contains('Remove-Item'))
}
$summary=@{passed=@($results|Where-Object passed).Count;failed=@($results|Where-Object {!$_.passed}).Count;tests=$results;production_actions=0;real_cli_submissions=0}
if($EvidenceDirectory){New-Item -ItemType Directory -Path $EvidenceDirectory -Force|Out-Null;Write-LtJson (Join-Path $EvidenceDirectory 'destination-enrollment-tests.json') $summary}
$summary|ConvertTo-Json -Depth 8
if($summary.failed){exit 1}
