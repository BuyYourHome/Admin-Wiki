#requires -Version 5.1
# Installer transaction for an isolated WVE filesystem. Task I/O is a pair of
# local UTF-8 files. No Scheduler provider, launch operation or live root exists.
if($MyInvocation.InvocationName -ne '.' -or [Environment]::MachineName -cne 'WES-VIDEOEDITOR' -or
   $PSVersionTable.PSVersion.ToString(2) -cne '5.1'){throw 'Offline WVE fixture only'}

function Assert-JLab([string]$Root){
    if([Environment]::MachineName -cne 'WES-VIDEOEDITOR' -or
       $Root -cnotmatch '^C:\\[^:]*\\Phase7J\\[A-Za-z0-9-]+\\lab-[0-9a-f]{12}\.tmp\z' -or
       $Root -match '[. ]\\|\\ |[/*?"<>|]' -or [IO.Path]::GetFullPath($Root) -cne $Root -or
       [IO.DriveInfo]::new('C').DriveType -ne 'Fixed'){throw 'Offline lab required'}
    for($p=$Root;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if(([IO.File]::GetAttributes($p) -band 1024) -or
           (Test-Path -LiteralPath ([IO.Path]::Combine($p,'.git')))){throw 'Linked or repository path'}
    }
    if([IO.File]::ReadAllText("$Root\.offline-7j") -cne "Guarded fixture $Root"){throw 'Fixture marker'}
}

function Test-JEntry([string]$Path){
    # Only absence is negative. Access failures and reparse points block.
    try{$a=[IO.File]::GetAttributes($Path)}
    catch [IO.FileNotFoundException]{return $false}
    catch [IO.DirectoryNotFoundException]{return $false}
    if($a -band 1024){throw 'Linked fixture entry'}
    return $true
}
function Get-JHash([string]$Path){
    if(!(Test-JEntry $Path)){throw 'Missing fixture entry'}
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}
function Read-JText([string]$Path,[string]$Pin){
    if(!(Test-JEntry $Path)){throw 'Missing text'}
    $text=[Text.UTF8Encoding]::new($false,$true).GetString([IO.File]::ReadAllBytes($Path))
    if((Get-TransitionDigest $text) -cne $Pin){throw ('Evidence drift '+[IO.Path]::GetFileName($Path))}
    $text
}
function Write-JNew([string]$Path,[string]$Text){
    $data=[Text.UTF8Encoding]::new($false,$true).GetBytes($Text)
    $file=[IO.File]::Open($Path,'CreateNew','Write','None')
    try{$file.Write($data,0,$data.Length);$file.Flush($true)}finally{$file.Dispose()}
    if((Get-JHash $Path) -cne (Get-TransitionDigest $Text)){throw 'Write readback'}
}
function Publish-JText([string]$Path,[string]$Text){
    $tmp=$Path+'.'+[guid]::NewGuid().ToString('N').Substring(0,10)+'.tmp'
    Write-JNew $tmp $Text
    [IO.File]::Move($tmp,$Path)
    $null=Read-JText $Path (Get-TransitionDigest $Text)
}
function Get-JTree([string]$Root){
    if(!(Test-JEntry $Root)){throw 'Missing tree'}
    $rows=@{}
    $dirs=[Collections.Generic.Stack[string]]::new()
    $dirs.Push($Root)
    while($dirs.Count){
        $dir=$dirs.Pop()
        $children=[IO.Directory]::GetFileSystemEntries($dir)
        foreach($file in $children){
            $attr=[IO.File]::GetAttributes($file)
            if($attr -band 1024){throw 'Linked fixture entry'}
            if($attr -band 16){$dirs.Push($file);continue}
            $rows.Add($file.Substring($Root.Length+1),(Get-JHash $file))
        }
    }
    $rows
}
function Get-JTreeDigest($Rows){
    $list=@($Rows.Keys|Sort-Object|ForEach-Object {$_+':'+$Rows[$_]})
    Get-TransitionDigest ($list -join [char]10)
}
function Get-JOldEvidence([string]$Root){
    $old="$Root\releases\0.4.15"
    $tree=Get-JTree $old
    $prod=Get-JTree "$Root\production"
    $pilots=Get-JTree "$Root\private-pilots"
    if($tree.Count -ne 22 -or $prod.Count -ne 38 -or $pilots.Count -ne 3 -or
       @($prod.Keys|Where-Object {$_ -like 'submissions\*'}).Count -ne 36){throw 'Preserved inventory'}
    $hash=Get-TransitionDigest ((Get-JTreeDigest $tree)+(Get-JTreeDigest $prod)+(Get-JTreeDigest $pilots))
    $oldIntent=Get-JHash "$Root\releases\0.4.15.upgrading.json"
    $configHash=$tree['low-token\config.json']
    foreach($name in 'prepared.json','upgrade-verified.json'){
        $ticket=(Read-JText "$old\$name" $tree[$name])|ConvertFrom-Json
        if($ticket.intent_sha256 -cne $oldIntent -or $ticket.config_sha256 -cne $configHash -or
           ($name -eq 'upgrade-verified.json' -and $ticket.verified -ne $true)){throw 'Broken predecessor chain'}
    }
    [pscustomobject]@{
        source_sha256=$configHash;predecessor_intent=$oldIntent;predecessor_ticket=$tree['prepared.json']
        predecessor_proof=$tree['upgrade-verified.json'];preserved=$hash
        candidate_sha256=$null;review_inventory=$null;candidate_tree=$null
    }
}
function Get-JPayloadMap([string]$Root,$Proposal,$Expected){
    if(!(Test-JEntry "$Root\zip")){throw 'Missing guarded package'}
    $rows=@{}
    $inventory=Read-JText "$Root\zip\PACKAGE.sha256" 'A00A57CB3B087E0ADD978E349075B6550135B803A94FD28E4FB8DC37393F740D'
    foreach($item in $inventory.Split([char]10)){
        if($item -cmatch '^([a-f0-9]{64})  media/(.+)$'){
            $rows.Add($Matches[2].Replace('/','\'),$Matches[1].ToUpperInvariant())
        }
    }
    if($rows.Count -ne 18 -or (Get-JTreeDigest (Get-JTree "$Root\zip\media")) -cne (Get-JTreeDigest $rows)){
        throw 'Guarded media drift'
    }
    $rows.Add('low-token\config.json',$Proposal.candidate_sha256)
    $rows.Add('low-token\holds.json',$Expected.holds)
    $rows
}
function New-JInstallerPlan([string]$Root,$Inputs,$Observation,$Recovery,[string]$Export,[string]$InstallerHash){
    Assert-JLab $Root
    if($Inputs.Expected.root -cne $Root -or $Recovery.scope -cne 'SyntheticOnly' -or
       $InstallerHash -cnotmatch '^[0-9A-F]{64}$'){throw 'Wrong plan scope'}
    $reported=$Observation.observed
    if($reported.approved -or $reported.enabled -or $reported.scope -cne 'VersionOnly' -or
       $reported.oa_identity -cne $Observation.identity -or $Observation.pin -cne '8F989A176097F69738CD28B17D228942E8C821666CB5D6DB697894887DE9ADB2'){
        throw 'Observation scope drift'
    }
    $comparison=@{cli=@{package=$reported.package;sha256=$reported.cli;signer=$reported.signer
        version=$reported.version;bytes=$reported.bytes}}
    Assert-TransitionCli $comparison $Inputs.Observed $reported.oa_identity
    $original=Read-Phase7IEvidence $Export $Observation.observed.original
    $proposed=New-Phase7FTask $original
    if((Get-TransitionDigest $proposed) -cne $Observation.proposed){throw 'Unverified target'}
    $proposal=New-TransitionProposal @Inputs
    $media=Get-JPayloadMap $Root $proposal $Inputs.Expected
    $Inputs.Expected.candidate_tree=Get-JTreeDigest $media
    $old=Get-JOldEvidence $Root
    $synthetic=New-Phase7DTaskFixture -OldPackage "$Root\releases\0.4.15\low-token" -Principal $Inputs.Expected.sid
    $plan=New-Phase7DPlan -Inputs $Inputs -Xml $synthetic -Recovery $Recovery -Preserved $old.preserved -CandidateTree $Inputs.Expected.candidate_tree
    $sealed=$plan|ConvertTo-Json -Compress -Depth 15
    if($plan.identity -cne $Observation.identity -or $plan.proof.review_inventory -cne 'A00A57CB3B087E0ADD978E349075B6550135B803A94FD28E4FB8DC37393F740D'){
        throw 'Unverified release'
    }
    $intent=[ordered]@{
        scope='GuardedOfflineOnly';enabled=$false;approved=$false;service_restored=$false
        source='0.4.15';target='0.4.16';installer=$InstallerHash;plan=(Get-TransitionDigest $sealed)
        archive='B120EA0CA108FC214D98D1FA2893024EA8C45FEC9D0DF34F5A671E474C15E3BB'
        original=$Observation.observed.original;proposed=$Observation.proposed;observation=$Observation.pin
        identity=$Observation.identity;cli=$Inputs.Review.cli
    }|ConvertTo-Json -Depth 5 -Compress
    [pscustomobject]@{intent=$intent;plan=$sealed;original=$original;expected=(Get-TransitionDigest $intent)}
}

function Assert-JOld($Root,$Plan,$Inputs){
    Assert-TransitionInactive $Inputs.Task $Inputs.Processes $Inputs.InspectorPid
    $before=Get-JOldEvidence $Root
    foreach($key in 'source_sha256','predecessor_intent','predecessor_ticket','predecessor_proof','preserved'){
        if($before.$key -cne $Plan.proof.$key){throw "Preservation drift $key"}
    }
    $before
}

function Read-JTransaction($Root,[string]$Pin,[string]$Installer,$Inputs) {
    $parent="$Root\releases"
    $intent=Read-JText "$parent\0.4.16.upgrading.json" $Pin|ConvertFrom-Json
    if($intent.scope -cne 'GuardedOfflineOnly' -or $intent.approved -or $intent.enabled -or
       $intent.service_restored -or $intent.installer -cne $Installer -or $intent.source -cne '0.4.15' -or
       $intent.target -cne '0.4.16' -or $intent.observation -cne '8F989A176097F69738CD28B17D228942E8C821666CB5D6DB697894887DE9ADB2'){
        throw 'Intent binding'
    }
    $backup="$parent\0.4.16.rollback"
    if(!(Test-JEntry $backup)){throw 'Rollback files absent'}
    $raw=Read-JText "$backup\plan.json" $intent.plan
    $plan=$raw|ConvertFrom-Json
    if($plan.scope -cne 'OfflineReviewOnly' -or $plan.enabled -or $plan.approved -or
       $plan.release_allowed -or $plan.dispatch_allowed -or $plan.identity -cne $intent.identity -or
       $plan.proof.observed_identity -cne $intent.identity -or $plan.principal -cne $Inputs.Expected.sid -or
       $Inputs.Expected.root -cne $Root){throw 'Plan scope'}
    $original=Read-JText "$backup\original.xml" $intent.original
    $oldTask=Read-Phase7FTask $original '0.4.15'
    $candidate=New-Phase7FTask $original
    if((Get-TransitionDigest $candidate) -cne $intent.proposed){throw 'Proposal mismatch'}
    $evidence=Assert-JOld $Root $plan $Inputs
    $active=Get-JHash "$Root\current.xml"
    $selected=Test-JEntry "$backup\selected.xml"
    $restored=Test-JEntry "$backup\restored.xml"
    if($selected){$null=Read-JText "$backup\selected.xml" $intent.original}
    if($restored){$null=Read-JText "$backup\restored.xml" $intent.proposed}
    # Derive recovery state from the actual file and both atomic swap backups.
    # A crash after replacement needs no second write.
    if($active -ceq $intent.original -and $selected -eq $restored){
        $state=if($restored){'Restored'}else{'Original'}
    }elseif($active -ceq $intent.proposed -and $selected -and !$restored){
        $state='Selected'
    }else{throw 'Unknown task or swap history'}
    [pscustomobject]@{state=$state;plan=$plan;raw=$raw;intent=$intent;original=$original;candidate=$candidate
        principal=$oldTask.principal;evidence=$evidence;active=$active;pin=$Pin}
}

function Assert-JSuccessor($Root,$Tx,$Inputs,$Recovery,[string]$Directory){
    $proof=$Tx.plan.proof
    Assert-TransitionCli $Tx.intent $Inputs.Observed $Tx.intent.identity
    $null=Assert-JOld $Root $Tx.plan $Inputs
    $files=Get-JPayloadMap $Root $proof $Inputs.Expected
    $tree=Get-JTree $Directory
    $treeHash=Get-JTreeDigest $tree
    if($tree.Count -ne 20 -or $treeHash -cne $proof.candidate_tree -or
       $treeHash -cne (Get-JTreeDigest $files)){throw 'Guarded tree mismatch'}
    $config=Read-JText "$Directory\low-token\config.json" $proof.candidate_sha256
    $cfg=$config|ConvertFrom-Json
    if(!$config.Equals($proof.config) -or $cfg.release -cne '0.4.16' -or $cfg.max_tick_seconds -ne 360 -or
       $cfg.cli_package_full_name -cne $Tx.intent.cli.package -or $cfg.cli_sha256 -cne $Tx.intent.cli.sha256 -or
       $cfg.hold_register_sha256 -ine $tree['low-token\holds.json']){throw 'Config drift'}
    $Tx.evidence.candidate_sha256=$proof.candidate_sha256
    $Tx.evidence.review_inventory=Get-JHash "$Root\zip\PACKAGE.sha256"
    $Tx.evidence.candidate_tree=$treeHash
    $Tx.evidence
}

function Get-JReceipt($Tx,$IntentHash){
    [ordered]@{intent=$IntentHash;tree=$Tx.plan.proof.candidate_tree;enabled=$false}|ConvertTo-Json -Compress
}

function Assert-JPublication($Root,$Tx,$IntentHash){
    if(Test-JEntry "$Root\releases\0.4.16.pending"){throw 'Conflicting publication'}
    $receiptHash=Get-TransitionDigest (Get-JReceipt $Tx $IntentHash)
    $null=Read-JText "$Root\releases\0.4.16.rollback\published.json" $receiptHash
}

function Get-JDecision($Root,$Tx,$Inputs,$Recovery,$Operation){
    $copy=$Inputs.Clone()
    $copy.Task=$Inputs.Task.Clone()
    $rollback=$Operation -ceq 'Rollback'
    if($rollback){
        if($Tx.state -cne 'Selected'){throw 'Not selected'}
        $copy.Task.release='0.4.16'
        $fixtureXml=$Tx.plan.new_xml
    }else{
        if($Tx.state -cne 'Original'){throw 'Already switched'}
        $copy.Task.release='0.4.15'
        $fixtureXml=$Tx.plan.old_xml
        $null=Assert-JSuccessor $Root $Tx $Inputs $Recovery "$Root\releases\0.4.16"
    }
    # 7D two-limit XML is solely a release-policy test. Only the exact 7F
    # export returned by Get-Phase7FChange can be passed to the file swap.
    $params=@{
        Operation=$Operation;Current=(Read-JText "$Root\current.xml" $Tx.active)
        Original=$Tx.original;Candidate=$Tx.candidate;SealedPlan=$Tx.raw;PlanPin=$Tx.intent.plan
        Inputs=$copy;Evidence=$Tx.evidence;Recovery=$Recovery;ObservedPrincipal=$Tx.principal;LabXml=$fixtureXml
    }
    $decision=Get-Phase7FChange @params
    $pin=if($rollback){$Tx.intent.original}else{$Tx.intent.proposed}
    if($decision.enabled -or $decision.resume_authorized -or
       (Get-TransitionDigest $decision.xml) -cne $pin){throw 'Disabled decision required'}
    $decision
}

function Invoke-JCheckpoint([string]$Name){
    # An offline test may inject a fault at this boundary in its own scope.
}

function Publish-JCandidate($Root,$Tx,$Inputs,$Recovery){
    $stage="$Root\releases\0.4.16.pending"
    $target="$Root\releases\0.4.16"
    if(Test-JEntry $target){throw 'Target occupied'}
    $map=Get-JPayloadMap $Root $Tx.plan.proof $Inputs.Expected
    if(!(Test-JEntry $stage)){
        $null=New-Item -ItemType Directory -Path $stage -ErrorAction Stop
    }
    $existing=Get-JTree $stage
    foreach($name in $existing.Keys){
        if(!$map.ContainsKey($name) -or $map[$name] -cne $existing[$name]){throw 'Interrupted copy drift'}
    }
    foreach($name in ($map.Keys|Sort-Object)){
        if($existing.ContainsKey($name)){continue}
        $path="$stage\$name"
        $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($path))
        if($name -ceq 'low-token\config.json'){
            Write-JNew $path $Tx.plan.proof.config
        }else{
            $src=if($name -ceq 'low-token\holds.json'){"$Root\releases\0.4.15\$name"}else{"$Root\zip\media\$name"}
            [IO.File]::Copy($src,$path,$false)
        }
        if((Get-JHash $path) -cne $map[$name]){throw 'Copy drift'}
        Invoke-JCheckpoint 'Copy'
    }
    $null=Assert-JSuccessor $Root $Tx $Inputs $Recovery $stage
    Invoke-JCheckpoint 'BeforePublish'
    if((Get-JHash "$Root\current.xml") -cne $Tx.intent.original){throw 'Task changed'}
    $null=Assert-JSuccessor $Root $Tx $Inputs $Recovery $stage
    $null=Read-JText "$Root\releases\0.4.16.upgrading.json" $Tx.pin
    $null=Read-JText "$Root\releases\0.4.16.rollback\plan.json" $Tx.intent.plan
    $null=Read-JText "$Root\releases\0.4.16.rollback\original.xml" $Tx.intent.original
    if(Test-JEntry $target){throw 'Target occupied'}
    [IO.Directory]::Move($stage,$target)
    Invoke-JCheckpoint 'Published'
    $null=Assert-JSuccessor $Root $Tx $Inputs $Recovery $target
}

function Invoke-JInstaller {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Root,
          [ValidateSet('Install','Recover','Select','Rollback','Inspect')][string]$Operation='Inspect',
          [Parameter(Mandatory)][ValidatePattern('^[0-9A-F]{64}$')][string]$IntentHash,
          [Parameter(Mandatory)][string]$InstallerHash,
          [Parameter(Mandatory)][hashtable]$Inputs,$Recovery,$Package)
    $ErrorActionPreference='Stop'
    Set-StrictMode -Version 2
    if($Operation -cnotin 'Install','Recover','Select','Rollback','Inspect'){throw 'Exact operation required'}
    Assert-JLab $Root
    if($InstallerHash -cne (Get-JHash "$PSScriptRoot\Install-Phase7J.ps1")){throw 'Installer drift'}
    $parent="$Root\releases"
    $backup="$parent\0.4.16.rollback"
    $intent="$parent\0.4.16.upgrading.json"
    $stage="$parent\0.4.16.pending"
    $target="$parent\0.4.16"
    $handles=@()
    try{
        foreach($name in 'maintenance','worker'){
            $lock="$Root\$name.lock"
            if(!(Test-JEntry $lock)){throw 'Missing lock'}
            try{$handles+=[IO.File]::Open($lock,'Open','ReadWrite','None')}
            catch{throw 'Lock busy'}
        }
        foreach($path in $parent,"$Root\production","$Root\private-pilots","$Root\current.xml"){
            if(!(Test-JEntry $path)){throw 'Lab incomplete'}
        }
        $argsTx=@{Root=$Root;Pin=$IntentHash;Installer=$InstallerHash;Inputs=$Inputs}
        if($Operation -ceq 'Install'){
            foreach($path in $backup,$intent,$stage,$target){
                if(Test-JEntry $path){throw 'Upgrade path occupied'}
            }
            if((Get-TransitionDigest $Package.intent) -cne $IntentHash){throw 'Unreviewed intent'}
            $draft=$Package.intent|ConvertFrom-Json
            if($draft.installer -cne $InstallerHash -or (Get-TransitionDigest $Package.plan) -cne $draft.plan -or
               (Get-TransitionDigest $Package.original) -cne $draft.original -or
               (Get-JHash "$Root\current.xml") -cne $draft.original){throw 'Draft mismatch'}
            $null=Read-Phase7FTask $Package.original '0.4.15'
            $proposal=$Package.plan|ConvertFrom-Json
            $null=Assert-JOld $Root $proposal $Inputs
            $null=Get-JPayloadMap $Root $proposal.proof $Inputs.Expected
            Assert-TransitionCli $Inputs.Review $Inputs.Observed $draft.identity
            $null=New-Item -ItemType Directory -Path $backup -ErrorAction Stop
            Publish-JText "$backup\original.xml" $Package.original
            Publish-JText "$backup\plan.json" $Package.plan
            Invoke-JCheckpoint 'Backup'
            Publish-JText $intent $Package.intent
            Invoke-JCheckpoint 'Intent'
        }
        $tx=Read-JTransaction @argsTx
        if($Operation -cin 'Install','Recover'){
            if($tx.state -cne 'Original'){throw 'Installation no longer pending'}
            Assert-TransitionCli $tx.intent $Inputs.Observed $tx.intent.identity
            if(!(Test-JEntry $target)){
                Publish-JCandidate $Root $tx $Inputs $Recovery
            }elseif($Operation -ceq 'Install' -or (Test-JEntry $stage)){
                throw 'Conflicting publication'
            }
            $tx=Read-JTransaction @argsTx
            $null=Get-JDecision $Root $tx $Inputs $Recovery Select
            if(Test-JEntry $stage){throw 'Conflicting publication'}
            $proof="$backup\published.json"
            $receipt=Get-JReceipt $tx $IntentHash
            if(!(Test-JEntry $proof)){Publish-JText $proof $receipt}
            Assert-JPublication $Root $tx $IntentHash
        }elseif($Operation -cin 'Select','Rollback'){
            if($Operation -ceq 'Select'){
                if($tx.state -cne 'Original'){throw 'Already switched'}
                Assert-JPublication $Root $tx $IntentHash
                $save="$backup\selected.xml"
            }else{
                if($tx.state -cne 'Selected'){throw 'Not selected'}
                $save="$backup\restored.xml"
            }
            $decision=Get-JDecision $Root $tx $Inputs $Recovery $Operation
            $temp="$backup\swap-$([guid]::NewGuid().ToString('N')).tmp"
            Write-JNew $temp $decision.xml
            Invoke-JCheckpoint "Before$Operation"
            $tx=Read-JTransaction @argsTx
            $fresh=Get-JDecision $Root $tx $Inputs $Recovery $Operation
            if($Operation -ceq 'Select'){Assert-JPublication $Root $tx $IntentHash}
            $null=Read-JText $temp (Get-TransitionDigest $fresh.xml)
            if(Test-JEntry $save){throw 'Swap already attempted'}
            [IO.File]::Replace($temp,"$Root\current.xml",$save)
            Invoke-JCheckpoint "After$Operation"
            $tx=Read-JTransaction @argsTx
            if($tx.active -cne (Get-TransitionDigest $fresh.xml)){throw 'Uncertain task readback'}
            if($Operation -ceq 'Select'){
                try{
                    Assert-JPublication $Root $tx $IntentHash
                    $null=Assert-JSuccessor $Root $tx $Inputs $Recovery $target
                    Assert-TransitionCli $tx.intent $Inputs.Observed $tx.intent.identity
                }catch{throw "Selected disabled, verification failed. $($_.Exception.Message)"}
            }
        }
        [pscustomobject]@{
            scope='GuardedOfflineOnly';operation=$Operation;state=$tx.state;xml=$tx.active;intent=$IntentHash
            enabled=$false;approved=$false;dispatch_allowed=$false;service_restored=$false
        }
    }finally{foreach($handle in $handles){$handle.Dispose()}}
}
