# Transaction functions are part of the pinned installer. No dispatch operation.
function Assert-KApproval([string]$Operation,[string]$Approval,[string]$ExpectedIntent,$Gates){
    if($Operation -ceq 'Preflight'){
        if($Approval -or $ExpectedIntent){throw 'Preflight takes no decision or intent'}
        return
    }
    if($Operation -cnotin 'Install','Recover','Select','Rollback'){throw 'Unknown operation'}
    if($Approval -cnotmatch '\A[0-9A-F]{64}\z' -or
       (Get-GTextHash "7K|$Operation|$Approval") -cne $Gates.$Operation){throw 'Separate operation approval required'}
    if($ExpectedIntent -cnotmatch '\A[0-9A-F]{64}\z'){
        throw 'Exact intent fingerprint required'
    }
}
function New-KContext($Base,$Review,$Spec,$Folder,$Held,$Driver){
    $root="$Base\releases"
    @{
        base=$Base;spec=$Spec;folder=$Folder;held=$Held;driver=$Driver
        review=$Review;payload="$Review\payload";baseline="$Review\Baseline.sha256"
        inventory='94CBF5D1AABF53B22989873326937D2646C4FF7713D087534C650A910B00A082'
        old="$root\0.4.15";backup="$root\0.4.16.rollback";stage="$root\0.4.16.pending"
        intent="$root\0.4.16.upgrading.json";target="$root\0.4.16"
        locks=@("$root\0.4.15.upgrade.lock","$Base\production\worker.lock")
    }
}
function Test-KExists([string]$Path){
    try{$attrs=[IO.File]::GetAttributes($Path)}catch [IO.FileNotFoundException]{return $false}
    if($attrs -band [IO.FileAttributes]::ReparsePoint){throw "Linked artifact $Path"}
    $true
}
function Assert-KProtected([string]$Path){
    Assert-GPath $Path
    $profileRoot='C:\Users\OfficeAssistLogin'
    if(!$Path.StartsWith("$profileRoot\",[StringComparison]::Ordinal)){throw 'Outside fixed profile'}
    $trusted=@('S-1-5-21-2400897705-814644915-876046736-1010','S-1-5-18','S-1-5-32-544')
    for($p=$Path;$p.Length -ge $profileRoot.Length;$p=[IO.Path]::GetDirectoryName($p)){
        $acl=Get-Acl -LiteralPath $p -ErrorAction Stop
        if($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $trusted){throw "Unexpected owner $p"}
        foreach($ace in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])){
            if($ace.AccessControlType -eq 'Allow' -and $ace.IdentityReference.Value -notin $trusted -and
               ($ace.FileSystemRights -band 0x500d0156)){throw "Untrusted writable profile path $p"}
        }
    }
}
function Write-KOnce([string]$Path,[string]$Text){
    Assert-KProtected ([IO.Path]::GetDirectoryName($Path))
    $bytes=[Text.UTF8Encoding]::new($false,$true).GetBytes($Text)
    $stream=[IO.File]::Open($Path,'CreateNew','Write','None')
    try{$stream.Write($bytes,0,$bytes.Length);$stream.Flush($true)}finally{$stream.Dispose()}
    Assert-KProtected $Path
    Assert-GValue 'Published bytes' (Get-GFileHash $Path) (Get-GDigest $bytes)
}
function Assert-KTree([string]$Root,$Expected,[switch]$AllowPartial){
    Assert-KProtected $Root
    $stack=[Collections.Generic.Stack[string]]::new()
    $stack.Push($Root)
    $present=@{}
    while($stack.Count){
        foreach($child in Get-ChildItem -LiteralPath ($stack.Pop()) -Force -ErrorAction Stop){
            $rel=$child.FullName.Substring($Root.Length+1)
            if($child.Attributes -band 1024){throw "Linked entry $rel"}
            if($child.PSIsContainer){
                if(!($Expected.Keys -clike "$rel\*") -or $rel -match '[\[\]*?]'){throw "Unknown directory $rel"}
                $stack.Push($child.FullName)
            }else{
                if($rel -cnotin $Expected.Keys){throw "Unknown file $rel"}
                Assert-KProtected $child.FullName
                Assert-GValue "Artifact $rel" (Get-GFileHash $child.FullName) $Expected[$rel]
                $present.Add($rel,$true)
            }
        }
    }
    if(!$AllowPartial -and $present.Count -ne $Expected.Count){throw 'Incomplete inventory'}
}
function Get-KDescriptor($C){
    # Record the existing owner, group and DACL without supplying replacement permissions.
    $sddl=$C.folder.GetTask($C.spec.task).GetSecurityDescriptor(7)
    if([string]::IsNullOrWhiteSpace($sddl)){throw 'Missing task security descriptor'}
    Get-GTextHash $sddl
}
function Read-KState($C,$Release,[switch]$Rollback){
    $state=Read-KBaseline $C.spec $C.folder $C.held $C.baseline -Rollback:$Rollback
    Assert-GValue 'Required disabled release' $state.release $Release
    Assert-GValue 'Exact disabled original' (Get-GTextHash $state.originalXml) $C.spec.original
    Assert-GValue 'Exact disabled candidate' (Get-GTextHash $state.proposedXml) $C.spec.candidate
    if(!$Rollback){Assert-GValue 'File identity' $state.identity $C.spec.identity}
    $state
}
function Assert-KVacant($C){
    foreach($name in 'target','stage','backup','intent'){Assert-GAbsent $C[$name]}
}
function New-KPlan($C,$State){
    $spec=$C.spec
    $source="$($C.old)\low-token\config.json"
    $media=Get-KConfigMedia $C.payload $spec.manifests
    $all=@{'Baseline.sha256'=$spec.inventory;'Payload.sha256'=$C.inventory;'Invoke-Phase7K.ps1'=$C.driver}
    foreach($file in $media.files.Keys){$all.Add("payload\$file",$media.files[$file])}
    Assert-KTree $C.review $all
    $json=New-KConfig $source $C.payload $C.base $spec
    $cfgHash=Get-GTextHash $json
    $prior=Read-GJson "$($C.base)\releases\0.4.15.upgrading.json" $spec.intent 'Prior intent'
    if($prior.owner_hash -notmatch '\A[0-9a-f]{64}\z' -or $prior.task -cne $spec.task){throw 'Predecessor binding missing'}
    $settings=$prior.settings.PSObject.Copy()
    $settings.execution_time_limit='PT6M30S'
    $preserved=Get-GTextHash (@($spec.intent,$spec.prepared,$spec.verified,$spec.inventory,$spec.config,
        $spec.holds,$spec.journal,$spec.previous,$spec.combined,$spec.return7j) -join [char]10)
    $intent=[ordered]@{
        source=$source;source_hash=$spec.config;owner_hash=$prior.owner_hash
        owner_evidence='InheritedOnly';hold_register_sha256=$spec.holds.ToLowerInvariant()
        set=$spec.manifests;preserved=$preserved;preservation_scope='Local7J'
        files=@($media.files.Keys|Where-Object {$_ -cnotlike 'manifests\*'}|Sort-Object|ForEach-Object{$_+':'+$media.files[$_]})
        task=$spec.task;triggers=$prior.triggers;settings=$settings;principal=$prior.principal
        store_transition=[ordered]@{
            sid=$spec.user;source_package=$spec.old;source_sha256=$spec.oldHash
            package=$spec.package;path=$spec.exe;sha256=$spec.cli;version=$spec.runtime
            identity=$spec.identity;signer=$spec.signer;bytes=$spec.length
        }
        phase='7K';release='0.4.16';scope='DisabledOnly';driver=$C.driver;payload=$C.inventory
        prior_intent=$spec.intent;baseline=$spec.return7j;config_sha256=$cfgHash
        original=$spec.original;candidate=$spec.candidate;security=(Get-KDescriptor $C)
    }|ConvertTo-Json -Depth 20 -Compress
    $pin=Get-GTextHash $intent
    $ticket=[ordered]@{intent_sha256=$pin;config_sha256=$cfgHash}|ConvertTo-Json -Compress
    $tree=$media.files.Clone()
    $tree.Add('low-token\config.json',$cfgHash)
    $tree.Add('low-token\holds.json',$spec.holds)
    $tree.Add('prepared.json',(Get-GTextHash $ticket))
    [pscustomobject]@{text=$intent;pin=$pin;config=$json;hash=$cfgHash;tree=$tree;ticket=$ticket
        original=$State.originalXml;proposed=$State.proposedXml;security=($intent|ConvertFrom-Json).security}
}
function Assert-KBackup($C,$Pin){
    $s=$C.spec
    Assert-KProtected $C.intent
    $tx=Read-GJson $C.intent $Pin 'Reviewed upgrade intent'
    foreach($k in 'original','candidate'){Assert-GValue $k $tx.$k $s[$k]}
    Assert-GValue 'Prior intent' $tx.prior_intent $s.intent
    Assert-GValue '7J baseline' $tx.baseline $s.return7j
    Assert-GValue 'Security descriptor' (Get-KDescriptor $C) $tx.security
    Assert-GValue 'Driver identity' $tx.driver $C.driver
    Assert-GValue 'Payload digest' $tx.payload $C.inventory
    Assert-GValue 'Transaction scope' $tx.scope 'DisabledOnly'
    Assert-GValue 'Release' $tx.release '0.4.16'
    foreach($name in 'original','candidate'){
        $xml="$($C.backup)\$name.xml"
        Assert-KProtected $xml
        Assert-GValue "$name backup" (Get-GFileHash $xml) $s[$name]
    }
    $tx
}
function Assert-KPublished($C,$Pin){
    $proof="$($C.backup)\published.json"
    Assert-KProtected $proof
    Assert-GValue 'Publication proof' (Get-GFileHash $proof) (Get-GTextHash (ConvertTo-Json -InputObject $Pin -Compress))
}
function Assert-KInstallable($C,$Plan){
    $null=Assert-KBackup $C $Plan.pin
    Assert-GAbsent $C.stage
    Assert-KTree $C.target $Plan.tree
    foreach($f in 'select-started','rollback-started','rolled-back'){
        Assert-GAbsent "$($C.backup)\$f.json"
    }
}
function Publish-KRelease($C,$Plan){
    $null=Assert-KBackup $C $Plan.pin
    if(Test-KExists $C.target){
        Assert-KInstallable $C $Plan
        return
    }
    if(!(Test-KExists $C.stage)){
        $null=New-Item -Path $C.stage -ItemType Directory -ErrorAction Stop
    }
    Assert-KTree $C.stage $Plan.tree -AllowPartial
    foreach($name in $Plan.tree.Keys|Sort-Object){
        $dest="$($C.stage)\$name"
        $parent=[IO.Path]::GetDirectoryName($dest)
        [void][IO.Directory]::CreateDirectory($parent)
        Assert-KProtected $parent
        if(Test-KExists $dest){
            Assert-GValue "Recovered $name" (Get-GFileHash $dest) $Plan.tree[$name]
            continue
        }
        if($name -ceq 'low-token\config.json'){Write-KOnce $dest $Plan.config}
        elseif($name -ceq 'prepared.json'){Write-KOnce $dest $Plan.ticket}
        else{
            $from=if($name -ceq 'low-token\holds.json'){"$($C.old)\$name"}else{"$($C.payload)\$name"}
            Assert-KProtected $from
            Assert-GValue "Source $name" (Get-GFileHash $from) $Plan.tree[$name]
            [IO.File]::Copy($from,$dest,$false)
        }
    }
    $null=Read-KState $C '0.4.15'
    $null=Assert-KBackup $C $Plan.pin
    Assert-KTree $C.stage $Plan.tree
    Assert-GAbsent $C.target
    [IO.Directory]::Move($C.stage,$C.target)
}
function Set-KDisabledTask($C,[string]$Xml,[string]$From,[string]$Digest,[string]$Security){
    # TASK_UPDATE | TASK_DISABLE | TASK_DONT_ADD_PRINCIPAL_ACE |
    # TASK_IGNORE_REGISTRATION_TRIGGERS. Interactive token, no new credentials.
    $before=Get-KTask $C.folder $C.spec
    Assert-GValue 'Task just before update' $before.release $From
    Assert-GValue 'Original task access' (Get-KDescriptor $C) $Security
    Assert-GValue 'Exact task input' (Get-GTextHash $Xml) $Digest
    if($From -ceq '0.4.15'){
        Assert-GValue 'Select XML' $Digest $C.spec.candidate
        Assert-GStore $C.spec
        Assert-GValue 'Current registration' (Get-LtFileIdentity $C.held) $C.spec.identity
    }elseif($From -ceq '0.4.16'){Assert-GValue 'Rollback XML' $Digest $C.spec.original}
    else{throw 'Invalid predecessor'}
    $flags=4 -bor 8 -bor 16 -bor 32
    [void]$C.folder.RegisterTask($C.spec.task,$Xml,$flags,$null,$null,3,$null)
}
function Invoke-KSwitch($C,$Operation,$Pin,$Plan){
    $rollback=$Operation -ceq 'Rollback'
    $s=$C.spec
    $tx=Assert-KBackup $C $Pin
    $begin="$($C.backup)\select-started.json"
    $undo="$($C.backup)\rollback-started.json"
    $selected=[ordered]@{intent=$Pin;from=$s.original;to=$s.candidate}|ConvertTo-Json -Compress
    if($rollback){
        # The old task can be restored even when the selected release or its CLI is missing.
        Assert-KProtected $begin
        Assert-GValue 'Selection evidence' (Get-GFileHash $begin) (Get-GTextHash $selected)
        Assert-GAbsent $undo
        Assert-GAbsent "$($C.backup)\rolled-back.json"
        $from='0.4.16';$to='0.4.15';$digest=$s.original
        $xml=Read-GText "$($C.backup)\original.xml" $digest 'Rollback XML'
        $reverting=[ordered]@{intent=$Pin;from=$s.candidate;to=$s.original}|ConvertTo-Json -Compress
        Write-KOnce $undo $reverting
    }else{
        Assert-KInstallable $C $Plan
        Assert-KPublished $C $Pin
        $from='0.4.15';$to='0.4.16';$digest=$s.candidate
        $xml=$Plan.proposed
        Write-KOnce $begin $selected
    }
    $null=Read-KState $C $from -Rollback:$rollback
    $null=Assert-KBackup $C $Pin
    Assert-GValue 'Start record' (Get-GFileHash $begin) (Get-GTextHash $selected)
    Assert-GAbsent "$($C.backup)\rolled-back.json"
    if($rollback){
        Assert-GValue 'Rollback start' (Get-GFileHash $undo) (Get-GTextHash $reverting)
    }else{
        Assert-GAbsent $C.stage
        Assert-GAbsent $undo
        Assert-KPublished $C $Pin
        Assert-KTree $C.target $Plan.tree
    }
    # A failed update or a failed readback is uncertain. Never retry or perform
    # another write to the task. Preserve the pre-call record for inspection.
    try{
        Set-KDisabledTask $C $xml $from $digest $tx.security
        $state=Read-KState $C $to -Rollback:$rollback
        $null=Assert-KBackup $C $Pin
        Assert-GValue 'Task readback' (Get-GTextHash $state.xml) $digest
        Assert-GValue 'Selection start' (Get-GFileHash $begin) (Get-GTextHash $selected)
        if($rollback){
            Assert-GValue 'Rollback start' (Get-GFileHash $undo) (Get-GTextHash $reverting)
            $done=[ordered]@{intent_sha256=$Pin;restored=$digest;service_restored=$false}|ConvertTo-Json -Compress
            Write-KOnce "$($C.backup)\rolled-back.json" $done
        }else{
            Assert-KPublished $C $Pin
            Assert-KTree $C.target $Plan.tree
            $proof=[ordered]@{intent_sha256=$Pin;config_sha256=$Plan.hash;verified_at=[datetime]::UtcNow.ToString('o')
                task=$digest;enabled=$false;scope='DisabledOnly'}|ConvertTo-Json -Compress
            Write-KOnce "$($C.target)\upgrade-verified.json" $proof
            $final=$Plan.tree.Clone()
            $final.Add('upgrade-verified.json',(Get-GTextHash $proof))
            Assert-KTree $C.target $final
        }
    }catch{throw "Unconfirmed $Operation or post-check. Preserve evidence. No retry. $($_.Exception.Message)"}
}
function Invoke-KTransaction($C,[string]$Operation,[string]$ExpectedIntent){
    $rollback=$Operation -ceq 'Rollback'
    $fresh=$Operation -cin 'Install','Preflight'
    if(!$fresh -and $Operation -cnotin 'Recover','Select','Rollback'){throw 'Unsupported transaction'}
    $heldLocks=[Collections.Generic.List[IO.FileStream]]::new()
    try{
        Assert-KProtected $C.base
        Assert-KProtected $C.baseline
        foreach($p in $C.locks){Assert-KProtected $p}
        if($Operation -cne 'Preflight'){
            foreach($path in $C.locks){$heldLocks.Add([IO.File]::Open($path,'Open','ReadWrite','None'))}
        }
        $before=if($rollback){'0.4.16'}else{'0.4.15'}
        $state=Read-KState $C $before -Rollback:$rollback
        if($fresh){Assert-KVacant $C}
        $plan=$null
        if($rollback){
            $pin=$ExpectedIntent
            $tx=Assert-KBackup $C $pin
            $cfg=$tx.config_sha256
        }else{
            $plan=New-KPlan $C $state
            $pin=$plan.pin
            $cfg=$plan.hash
            if($Operation -cne 'Preflight'){Assert-GValue 'Intent' $pin $ExpectedIntent}
        }
        if($Operation -ceq 'Preflight'){
            $null=Read-KState $C $before
            Assert-KVacant $C
            $verify=New-KPlan $C $state
            Assert-GValue 'Repeated preflight' $verify.pin $pin
        }elseif($Operation -cin 'Install','Recover'){
            if($Operation -ceq 'Install'){
                $null=Read-KState $C $before
                Assert-GValue 'Pre-install security' (Get-KDescriptor $C) $plan.security
                Assert-KVacant $C
                $null=New-Item -ItemType Directory -Path $C.backup -ErrorAction Stop
                Write-KOnce "$($C.backup)\original.xml" $plan.original
                Write-KOnce "$($C.backup)\candidate.xml" $plan.proposed
                Write-KOnce $C.intent $plan.text
            }else{
                $null=Assert-KBackup $C $pin
                foreach($name in 'select-started','rollback-started','rolled-back','published','recovery-started'){
                    Assert-GAbsent "$($C.backup)\$name.json"
                }
                Write-KOnce "$($C.backup)\recovery-started.json" (ConvertTo-Json -InputObject $pin -Compress)
            }
            Publish-KRelease $C $plan
            $null=Read-KState $C $before
            Assert-KInstallable $C $plan
            Write-KOnce "$($C.backup)\published.json" (ConvertTo-Json -InputObject $pin -Compress)
        }else{
            Invoke-KSwitch $C $Operation $pin $plan
        }
        $release=if($Operation -ceq 'Select'){'0.4.16'}else{'0.4.15'}
        [ordered]@{
            phase='7K';operation=$Operation;intent=$pin;candidate_config=$cfg;driver=$C.driver
            payload=$C.inventory;task_release=$release;enabled=$false;service_restored=$false
            proposed_seconds=390;holds=$C.spec.holds;baseline=$C.spec.return7j
            registration_calls=[int]($Operation -cin 'Select','Rollback');cli_calls=0
            queue_access=$false;postcheck='PASS'
            eastern=[TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([datetimeoffset]::UtcNow,'Eastern Standard Time').ToString('o')
        }
    }finally{foreach($lock in $heldLocks){$lock.Dispose()}}
}
