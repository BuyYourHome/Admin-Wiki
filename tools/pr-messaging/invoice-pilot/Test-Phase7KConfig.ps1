#requires -Version 5.1
# Synthetic source for a WVE lab only. Dot-sourcing defines functions and performs no test.
function New-KFixtureConfig([string]$OriginalPath,[string]$BasePath,$Spec){
    if([Environment]::MachineName -cne 'WES-VIDEOEDITOR' -or
       $OriginalPath -cnotmatch '\\Phase7J\\v2-Clean\\lab-271dbe78486d\.tmp\\releases\\0\.4\.15\\low-token\\config\.json\z' -or
       (Get-FileHash -LiteralPath $OriginalPath).Hash -cne '30622D54928B348F48CCA2E5EA05231B5E464EEDFF25133B3DA6209B11F15920'){
        throw 'Require the original offline 7J fixture'
    }
    $old=[IO.File]::ReadAllText($OriginalPath)|ConvertFrom-Json
    $old.expected_sid=$Spec.user
    $old.dispatcher_task_id=$Spec.dispatcher
    $old.hold_register_sha256=$Spec.holds.ToLowerInvariant()
    $old.state_directory="$BasePath\production"
    $old.queue_path="$BasePath\unconnected"
    $old.client_path="$BasePath\unconnected.json"
    $old.adapter_path="$BasePath\releases\0.4.15\low-token\Invoke-CodexQueueAdapter.ps1"
    $old.manager_path="$BasePath\releases\0.4.15\manager-bundle\Manage-ProjectRoomMessage.ps1"
    $old.manifest_directory="$BasePath\releases\0.4.15\manifests\$($Spec.manifests)"
    $old|Add-Member powershell_path 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
    $old|Add-Member queued_receipt_warning_seconds 600
    $old|ConvertTo-Json -Depth 30
}

function Test-KConfig([string]$EvidenceRoot,[string]$PayloadRoot){
    $ErrorActionPreference='Stop'
    Set-StrictMode -Version 2
    if([Environment]::MachineName -cne 'WES-VIDEOEDITOR' -or
       $PSVersionTable.PSVersion.ToString(2) -cne '5.1'){throw 'Offline WVE Windows PowerShell 5.1 only'}
    . "$PSScriptRoot\Phase7K-Baseline.ps1"
    . "$PSScriptRoot\Phase7K-Config.ps1"
    $spec=Get-KBinding
    $out="$EvidenceRoot\Phase7K\config-tests"
    Assert-GPath $out
    $source="$EvidenceRoot\Phase7J\v2-Clean\lab-271dbe78486d.tmp\releases\0.4.15\low-token"
    Assert-GPath "$source\config.json"
    Assert-GPath "$source\holds.json"
    $spec.holds=Get-GFileHash "$source\holds.json"
    Assert-GValue 'Synthetic holds' $spec.holds '1E8C466E150B824152D4E1CFCE351C3BFC704F7C251EFB4329EC1E487AB47100'
    $map=(Get-KConfigMedia $PayloadRoot $spec.manifests).files
    $base="$out\c"+[guid]::NewGuid().ToString('N').Substring(0,6)
    for($p=$out;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if(Test-Path -LiteralPath (Join-Path $p '.git')){throw 'Use an external evidence directory'}
    }
    [void](New-Item -ItemType Directory -Path $base)
    $old="$base\releases\0.4.15\low-token"
    $next="$base\releases\0.4.16"
    [void](New-Item -ItemType Directory -Path $old)
    [IO.File]::Copy("$source\holds.json","$old\holds.json")
    $path="$old\config.json"
    $enc=[Text.UTF8Encoding]::new($false,$true)
    $text=New-KFixtureConfig "$source\config.json" $base $spec
    [IO.File]::WriteAllText($path,$text,$enc)
    $spec.config=Get-GFileHash $path
    foreach($name in $map.Keys){
        $target="$next\$name"
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
        [IO.File]::Copy("$PayloadRoot\$name",$target)
    }
    $result=New-KConfig $path $next $base $spec
    if($result -isnot [string] -or $result -cne (New-KConfig $path $next $base $spec)){throw 'Nonrepeatable candidate'}
    $cfg=$result|ConvertFrom-Json
    # Independently apply the worker library to candidate paths and bytes.
    # No config is installed alongside the payload and no entry point runs.
    $pkg="$next\low-token"
    Assert-GValue 'Library' (Get-GFileHash "$pkg\Common.ps1") 'FE433AB4289A45ACB02845D2E142F2CB8AF0718A343BAD3A6487DBD0F358D7AF'
    Assert-GValue 'Integrity library' (Get-GFileHash "$next\Message-Integrity.ps1") '87ABED83E97F7A601FD9B83EFA33663BA7F37DD5F7331FAFFAE86380DEE21FF9'
    . "$pkg\Common.ps1"
    Assert-LtManagerBundle $cfg $pkg
    if(@(Read-LtPinnedManifests $cfg $pkg).Count -ne 3){throw 'Incorrect number of manifest pins'}
    Assert-GValue 'Package' (Get-LtPackageHash $pkg) $cfg.package_sha256
    Assert-GValue 'Adapter' (Get-GFileHash $cfg.adapter_path) $cfg.adapter_sha256
    Assert-GValue 'Manager' (Get-GFileHash $cfg.manager_path) $cfg.manager_sha256
    $oldConfig=$text|ConvertFrom-Json
    foreach($prop in 'queue_path','client_path','expected_sid','generation','dispatcher_task_id','hold_register_sha256','state_directory'){
        Assert-GValue "Preserved $prop" $cfg.$prop $oldConfig.$prop
    }
    if($cfg.release -cne '0.4.16' -or $cfg.max_tick_seconds -ne 360 -or $cfg.cli_path -cne $spec.exe -or
       $cfg.cli_sha256 -cne $spec.cli -or $cfg.cli_package_full_name -cne $spec.package){throw 'Wrong candidate binding'}
    $cases=[Collections.Generic.List[string]]::new()
    $references=@{queue_path='\\WES-VIDEOEDITOR\BYH-PRMessaging$';client_path=[IO.Path]::Combine($out,'client.json')}
    Assert-KAdapterPaths $references $base
    foreach($field in 'queue_path','client_path'){
        $wrong=$references.Clone()
        $wrong[$field]='changed'
        try{Assert-KAdapterPaths $wrong $base;throw "Accepted $field"}catch{
            if(!$_.Exception.Message.StartsWith('Adapter ',[StringComparison]::Ordinal)){throw}
            $cases.Add($field)
        }
    }
    function Reject-KChange($label,$reason,$candidate){
        try{[void](New-KConfig $path $next $base $candidate)}catch{
            if(!$_.Exception.Message.StartsWith($reason,[StringComparison]::Ordinal)){throw}
            $cases.Add($label)
            return
        }
        throw "Accepted $label"
    }
    foreach($field in 'cli','signer','runtime','package','version','identity','length','exe','old','oldHash','manifests'){
        $bad=$spec.Clone()
        $bad[$field]='changed'
        Reject-KChange $field "Configuration binding $field" $bad
    }
    foreach($field in 'config','holds'){
        $bad=$spec.Clone()
        $bad[$field]='0'*64
        $label=if($field -ceq 'config'){'Source configuration SHA256'}else{'Source holds'}
        Reject-KChange $field $label $bad
    }
    $bad=$spec.Clone()
    $bad.pins=$spec.pins.Clone()
    $bad.pins['Invoice Entry']=$spec.pins['Email Monitor']
    Reject-KChange 'Destination binding' 'Bound Invoice Entry' $bad
    foreach($field in 'owner','generation','release','state_directory','adapter_path','manager_path','cli_path','package_sha256','hold_register_sha256','dispatcher_task_id','expected_sid','powershell_path','max_tick_seconds','destinations'){
        $change=$text|ConvertFrom-Json
        $label="Source $field"
        if($field -ceq 'max_tick_seconds'){$change.$field=360;$label='Invalid source limits'}
        elseif($field -ceq 'destinations'){$change.destinations[0].task_id=$change.destinations[1].task_id;$label='Destination drift'}
        else{$change.$field='changed'}
        [IO.File]::WriteAllText($path,($change|ConvertTo-Json -Depth 30),$enc)
        $bad=$spec.Clone()
        $bad.config=Get-GFileHash $path
        try{Reject-KChange $field $label $bad}finally{[IO.File]::WriteAllText($path,$text,$enc)}
    }
    foreach($name in $map.Keys){
        $target="$next\$name"
        $bytes=[IO.File]::ReadAllBytes($target)
        [IO.File]::AppendAllText($target,' ')
        try{Reject-KChange $name '7K production payload' $spec}finally{[IO.File]::WriteAllBytes($target,$bytes)}
    }
    Assert-GValue 'Source preserved' (Get-GFileHash $path) $spec.config
    Assert-GValue 'Holds preserved' (Get-GFileHash "$old\holds.json") $spec.holds
    Assert-GValue 'Final candidate' (New-KConfig $path $next $base $spec) $result
    [pscustomobject]@{
        status='OfflineConfigurationPassed';lab=$base;drift_rejections=$cases.Count
        package=$cfg.package_sha256;bundle=$cfg.manager_bundle_sha256;release=$cfg.release
        destinations=$cfg.destinations.Count;seconds=$cfg.max_tick_seconds;approved=$false
    }
}
