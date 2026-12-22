function Initialize-HoldFixture($f,$variant='absent'){
    Assert-LtFixture $f.root @($f.queue,$f.state,$f.config)
    $cap='prmsg-email-monitor-invoice-entry-capitalone-6426-statement-20261212-001'
    $doc='prmsg-codex-environment-handoff-repair-20261008-doc-scan-001'
    $ca='lt-785d0632b11d428481c2ba172bf04e4c'
    $da='lt-c6c8cb86d9e64488a05fbb9504ffa46a'

    $cfg=Read-LtJson $f.config
    $cfg.owner='low-token-officeassist';$cfg.generation='0.4.0'
    $opath=Join-Path $f.queue '.transport-owner.json'
    $o=Read-LtJson $opath;$o.owner=$cfg.owner;$o.generation=$cfg.generation;Write-LtJson $opath $o
    $rows=@()
    $entries=@();$dest=@();$hashes=@()
    $seed=Record $f
    $dest+=@($seed.destination)
    foreach($i in 0,1){
        $id=@($cap,$doc)[$i];$att=@($ca,$da)[$i]
        $room=@('Invoice Entry','Doc Scan')[$i]
        $taskId=@('01a03956-fa4f-77c1-9ab7-f709e5f1174e','01a07d59-9052-7623-a03c-f2b80b9116e0')[$i]
        $r=$seed|ConvertTo-Json -Depth 30|ConvertFrom-Json
        $r.message_id=$id;$r.dispatch_id=$id;$r.max_attempts=3
        $r.destination.project_room=$room;$r.destination.task_id=$taskId
        $r.payload_hash=Get-LtPayloadHash $r
        $dest+=@($r.destination)
        $rows+=[ordered]@{message_id=$id;attempt_id=$att;payload_hash=$r.payload_hash;task_id=$taskId;project_room=$room;machine='OFFICEASSIST';owner=$cfg.owner;generation=$cfg.generation;disposition=@('claim outcome unknown','submitted, not accepted')[$i]}
        if($i -or $variant -eq 'pending'){
            $r.attempt_count=1;$r.state='Delivery Attempted'
            $r.attempts=@(@{attempt_id=$att;outcome='Pending';transport_owner=$cfg.owner;transport_generation=$cfg.generation;started_at_utc='2026-10-08T00:00:00Z';completed_at_utc=$null;detail=$null})
        }
        $entry=[ordered]@{message_id=$id;dispatch_id=$id;attempt_id=$att;destination_task_id=$taskId;payload_hash=$r.payload_hash;phase='planned';outcome=$null;submission_started_at_utc=$null;submission_completed_at_utc=$null;submission_evidence=$null;adapter_release='0.4.13'}
        if($i){
            $entry.phase='submitted';$entry.outcome='QueuedAwaitingReceipt';$entry.submission_started_at_utc='2026-10-08T00:00:01Z';$entry.submission_completed_at_utc='2026-10-08T00:00:02Z'
            $entry.submission_evidence=@{queue_acknowledged=$true;accepted=$false;submission_marker_present=$true}
            $marker=Get-LtSubmissionMarkerPath $f.state $id $att
            Write-LtJson $marker @{message_id=$id;attempt_id=$att;arguments=@('queue','--thread',$taskId,'--message',('synthetic '+$r.payload_hash))}
            $hashes+=@($marker)
            if($variant -eq 'conflict'){
                $last=Join-Path $f.state 'last-cli-result.json'
                Write-LtJson $last @{message_id=$id;attempt_id=$att;thread_id=$taskId;submitted=$true}
                $hashes+=@($last)
            }
        }
        $entries+=@($entry)
        $p=Join-Path $f.queue ('records\'+$id+'.json');Write-LtJson $p $r;$hashes+=@($p)
    }
    $jp=Join-Path $f.state 'journal.json'
    Write-LtJson $jp @{schema_version=2;machine=$cfg.expected_machine;sid=$cfg.expected_sid;owner=$cfg.owner;generation=$cfg.generation;entries=$entries}

    $reg=Join-Path $f.root 'holds.json'
    [IO.File]::WriteAllText($reg,([ordered]@{schema_version=1;holds=$rows}|ConvertTo-Json -Depth 5 -Compress),[Text.UTF8Encoding]::new($false))
    $cfg|Add-Member hold_register_sha256 ((Get-FileHash $reg).Hash.ToLowerInvariant())
    $cfg|Add-Member destinations $dest
    Write-LtJson $f.config $cfg
    $f.evidence=$hashes+@($reg)
    $f.rows=$rows
}
function Add-FixtureManifests($f){
    $client=Read-LtJson $f.client
    foreach($row in $f.rows){
        $m=Read-LtJson (Join-Path $f.manifests 'test.json')
        $m.project_room=$row.project_room;$m.task_id=$row.task_id
        $client.registrations+=@(@{project_room=$row.project_room;task_id=$row.task_id})
        Write-LtJson (Join-Path $f.manifests ($row.task_id.Substring(0,8)+'.json')) $m
    }
    Write-LtJson $f.client $client
    $names=[string[]]@(Get-ChildItem $f.manifests -File|ForEach-Object {$_.Name})
    [Array]::Sort($names,[StringComparer]::Ordinal)
    Get-LtSha256 ((@($names|ForEach-Object {$_+':'+(Get-FileHash (Join-Path $f.manifests $_)).Hash})) -join [char]10)
}
