#requires -Version 7.5
# Exact before-images only. Read the supplied directory, never invoke a queue operation.
param([Parameter(Mandatory)][string]$BeforeDirectory)
$ErrorActionPreference='Stop'
$root=& "$PSScriptRoot/New-SeptemberReview.ps1"
. "$root/low-token/Common.ps1"
. "$root/RecipientPickup.ps1"
$manager="$root/Manage-ProjectRoomMessage.ps1"
$checks=0
function Assert-Route($Ok,$Name){
    if(!$Ok){throw "Failed: $Name"}
    $script:checks++
}
function Assert-Refused([scriptblock]$Operation,[string]$Expected){
    try { $null=& $Operation } catch { Assert-Route ($_.Exception.Message -ceq $Expected) $Expected; return }
    throw "Unexpected acceptance: $Expected"
}
function Read-RouteBytes($Id){
    $path=Join-Path $BeforeDirectory "$Id.json"
    if([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint){throw 'LinkedInput'}
    return ,([IO.File]::ReadAllBytes($path))
}
$decision=Get-PrMessageDigest 'offline fixture only, no production decision'
$prefix='prmsg-email-monitor-route-vendor-invoice-20260909-'
foreach($key in 'josh-time-card-sep4','josh-time-card-sep8','wes-tim-approval'){
    $id=$prefix+$key+'-001'
    $pair=Get-PrSeptemberPair $id
    $before=Read-RouteBytes $id
    $child=Read-RouteBytes $pair.Child
    $r=Read-PrSeptemberImage $before $pair.Before
    # Simulate local safeguards and the child inventory. No production task or
    # journal access. A separate byte copy stands in for the preserved backup.
    $backup=$before.Clone()
    $fixture=@{OriginalId=$id;TaskDisabled=$true;RunningInstances=0;MarkerMatches=0;JournalMatches=0
        Children=@($pair.Child);BackupHash=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($backup))}
    $json=New-PrSeptemberProjection $id $before $child $decision $fixture
    foreach($change in @(@{TaskDisabled=$false},@{RunningInstances=1},@{MarkerMatches=1},
        @{JournalMatches=1},@{BackupHash='drift'},@{Children=@($pair.Child,'other')},
        @{Children=@()},@{OriginalId='wrong'},@{MarkerMatches=$null})){
        $changed=$fixture.Clone()
        foreach($field in $change.Keys){$changed[$field]=$change[$field]}
        Assert-Refused {New-PrSeptemberProjection $id $before $child $decision $changed} 'SeptemberEvidenceConflict'
    }
    $closed=$json|ConvertFrom-Json -DateKind String
    Assert-Route (Test-PrAdministrativeClosure $closed) 'closure'
    foreach($flag in 'delivery_claimed','business_completion_claimed'){
        $bad=$json|ConvertFrom-Json -DateKind String
        $bad.administrative_closure.$flag=$true
        Assert-Route (!(Test-PrAdministrativeClosure $bad)) "reject $flag"
    }
    Assert-Refused {& $manager -Action Send -MessageId $id -QueuePath $root -SpoolPath $root -ForceOffline} 'RetiredNoticeNoReplay'
    Assert-Refused {& $manager -Action Send -MessageId 'fixture-duplicate' -DispatchId $pair.Dispatch -QueuePath $root -SpoolPath $root -ForceOffline} 'RetiredNoticeNoReplay'
    Assert-Route (!$closed.administrative_closure.delivery_claimed -and !$closed.administrative_closure.business_completion_claimed) 'no claims'
    Assert-Route (!(Test-LtDestinationOutstanding $closed)) 'outstanding'
    Assert-Route (!(Test-PrMessageTerminal $closed)) 'no invented result'
    Assert-Route (($closed.events[0]|ConvertTo-Json -Depth 30 -Compress) -ceq ($r.events[0]|ConvertTo-Json -Depth 30 -Compress)) 'initial event'
    foreach($prop in $r.psobject.Properties.Name){
        if($prop -in 'events','updated_at_utc','administrative_closure'){continue}
        Assert-Route ((ConvertTo-Json -InputObject $r.$prop -Depth 40 -Compress) -ceq (ConvertTo-Json -InputObject $closed.$prop -Depth 40 -Compress)) "preserve $prop"
    }
    foreach($image in $r,$closed){
        Assert-Route ((Test-LtRecord $image) -ceq 'AdministrativelyRetired') 'worker veto'
        Assert-Route ((Get-PrPickupReason $image @{} @() @() @{}) -ceq 'Protected') 'pickup veto'
    }
    Assert-Route (Test-PrRetiredNotice 'other' $pair.Dispatch $null) 'dispatch replay'
    Assert-Route (Test-PrRetiredNotice $id.ToUpperInvariant() '' $null) 'case alias'
    Assert-Route (!(Test-PrRetiredNotice $pair.Child $pair.Child $null)) 'correction exempt'
    Assert-Refused {New-PrSeptemberProjection $id $before $child ''} 'SeptemberScopeOrDecision'
    Assert-Refused {New-PrSeptemberProjection $id $child $before $decision $fixture} 'SeptemberImageDrift'
    Assert-Refused {New-PrSeptemberProjection $id $before $before $decision $fixture} 'SeptemberImageDrift'
    Assert-Refused {New-PrSeptemberProjection $id ([Text.Encoding]::UTF8.GetBytes($json)) $child $decision $fixture} 'SeptemberImageDrift'
    Assert-Refused {New-PrSeptemberProjection $pair.Child $before $child $decision $fixture} 'SeptemberScopeOrDecision'
    foreach($field in 'before_sha256','superseded_by','successor_sha256','successor_payload_hash','actor_task_id','authorization_reference'){
        $copy=$json|ConvertFrom-Json -DateKind String
        $copy.administrative_closure.$field='changed'
        Assert-Route (!(Test-PrAdministrativeClosure $copy)) "reject changed $field"
    }
    $closed.attempt_count=1
    Assert-Route (!(Test-PrAdministrativeClosure $closed)) 'late attempt'
}
Assert-Route (!(Test-PrRetiredNotice ($prefix+'truist-4528-statement-001') '' '')) 'unrelated route'
Assert-Route (Test-PrRetiredNotice (Get-PrRetiredNoticeId) '' '') 'prior notice protection'
Assert-Route (Test-PrRetiredNotice (Get-PrRetiredRepairId) '' '') 'prior repair protection'
[ordered]@{pairs=3;checks=$checks;result='PASS';production_writes=0}|ConvertTo-Json -Compress
