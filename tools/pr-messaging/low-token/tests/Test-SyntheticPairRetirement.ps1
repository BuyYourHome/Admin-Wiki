# Explicit opt-in. Use only the four approved synthetic before-images, never the live queue.
param([Parameter(Mandatory)][string]$BeforeDirectory)
$ErrorActionPreference='Stop'
$source=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. "$source\low-token\Common.ps1"
$manager="$source\Manage-ProjectRoomMessage.ps1"
$root=Join-Path ([IO.Path]::GetTempPath()) ('pair-'+[guid]::NewGuid().ToString('N'))
$dir=Join-Path $root 'records'
New-Item -ItemType Directory -Path $dir|Out-Null
New-Item -ItemType File -Path "$root\.administrative-closure-fixture"|Out-Null
$script:checks=0
function VerifyPairTest($ok,$label){
    if(!$ok){throw "Failed: $label"}
    $script:checks++
}
function ExpectPairError($expected){
    $before=(Get-FileHash $original).Hash
    $actual='no rejection'
    try{& $manager @params|Out-Null}catch{$actual=$_.Exception.Message}
    VerifyPairTest ($actual -ceq $expected -and (Get-FileHash $original).Hash -ceq $before) "$expected / got $actual"
}
foreach($id in 'prmsg-email-monitor-officeassist-validation-20260904-001','prmsg-jean-email-monitor-create-wesstudio-worker-validation-20260914-001'){
    $pair=Get-PrRetirementPair $id
    $original="$dir\$id.json"
    $successor="$dir\$($pair.successor).json"
    foreach($name in $id,$pair.successor){Copy-Item -LiteralPath "$BeforeDirectory\$name.json" -Destination $dir}
    $params=@{Action='AdministrativeRetireSyntheticPair';QueuePath=$root;MessageId=$id;ActorProjectRoom='PR Messaging Dispatcher'
        ActorTaskId='01a05d0c-8031-7d92-9474-ab2330008ddb';ExpectedHash=$pair.hash;ExpectedRecordVersion=$pair.before
        AuthorizationReference='Wes 2026-12-16 A1 and A2 only'}
    $params.ActorTaskId='wrong'
    ExpectPairError 'AdministrativeClosureActorMismatch'
    $params.ActorTaskId='01a05d0c-8031-7d92-9474-ab2330008ddb'
    foreach($k in 'ExpectedHash','ExpectedRecordVersion','AuthorizationReference'){
        $saved=$params[$k];$params[$k]='wrong';ExpectPairError 'SyntheticRetirementNotAuthorized';$params[$k]=$saved
    }
    Copy-Item $original "$dir\unrelated.json"
    $params.MessageId='unrelated';ExpectPairError 'SyntheticRetirementNotAuthorized';$params.MessageId=$id
    [IO.File]::AppendAllText($successor,' ')
    ExpectPairError 'AdministrativeClosureSuccessorNotVerified'
    Copy-Item "$BeforeDirectory\$($pair.successor).json" $successor -Force
    [IO.File]::AppendAllText($original,' ')
    ExpectPairError 'AdministrativeClosureVersionConflict'
    Copy-Item "$BeforeDirectory\$id.json" $original -Force
    $old=Get-Content $original -Raw|ConvertFrom-Json -DateKind String
    $bad=Get-Content $original -Raw|ConvertFrom-Json -DateKind String
    $bad.receipt=@{unexpected=$true}
    $bad|ConvertTo-Json -Depth 30|Set-Content $original
    ExpectPairError 'SyntheticOriginalMismatch'
    Copy-Item "$BeforeDirectory\$id.json" $original -Force
    & $manager @params|Out-Null
    $after=Get-Content $original -Raw|ConvertFrom-Json -DateKind String
    VerifyPairTest (Test-PrAdministrativeClosure $after) 'closure'
    VerifyPairTest ((Test-LtRecord $after) -ceq 'AdministrativelyRetired') 'worker rejection'
    VerifyPairTest (!(Test-LtDestinationOutstanding $after)) 'no new hold'
    VerifyPairTest ($after.events.Count -eq $old.events.Count+1 -and $after.events[-1].event -ceq 'AdministrativelyRetired') 'audit'
    foreach($property in $old.psobject.Properties.Name){
        if($property -eq 'updated_at_utc'){continue}
        $v=$after.$property
        if($property -eq 'events'){$v=@($v|Select-Object -First $old.events.Count)}
        VerifyPairTest ((ConvertTo-Json -InputObject $v -Depth 30 -Compress) -ceq (ConvertTo-Json -InputObject $old.$property -Depth 30 -Compress)) $property
    }
    $fingerprint=(Get-FileHash $original).Hash
    & $manager @params|Out-Null
    VerifyPairTest ((Get-FileHash $original).Hash -ceq $fingerprint) 'repeat'
    VerifyPairTest ((Get-FileHash $successor).Hash -ceq $pair.successor_file) 'replacement'
    foreach($op in 'Accept','StartAttempt','ConditionalClaim','ReconcileAttempt','Complete'){
        $params.Action=$op;ExpectPairError 'MessageAdministrativelyRetired'
    }
    $after.administrative_closure.business_completion_claimed=$true
    VerifyPairTest ((Test-LtRecord $after) -ceq 'InvalidAdministrativeClosure') 'false completion rejected'
}
"PASS checks=$script:checks isolated=$root"
