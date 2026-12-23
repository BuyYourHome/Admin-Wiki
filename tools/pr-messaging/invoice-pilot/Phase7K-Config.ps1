#requires -Version 5.1
# Derive configuration text only. The installer separately checks the live host,
# task, original tree, held CLI identity, fingerprints and authorization.
# Load the reviewed Phase7K-Baseline functions first. Never run payload code here.
function Get-KConfigMedia([string]$Root,[string]$ManifestSet) {
    Assert-GPath $Root
    # Order and case here match the original Common.ps1 hash routines.
    $worker=@('Canary.Guards.ps1','CliReview.ps1','Common.ps1','Invoke-CodexQueueAdapter.ps1',
        'Invoke-LowTokenWorker.ps1','Invoke-LowTokenWorkerHidden.vbs','Invoke-ManagerCommand.ps1','Process.ps1')
    $manager=@('Manage-ProjectRoomMessage.ps1','Message-Integrity.ps1','low-token\Common.ps1',
        'low-token\Canary.Guards.ps1','low-token\Manager.Extensions.ps1','low-token\installer\CliReview.ps1')
    $manifests=@('doc-scan.json','email-monitor.json','invoice-entry.json')
    $paths=@('Message-Integrity.ps1')
    foreach($file in $worker){$paths+="low-token\$file"}
    foreach($file in $manager){$paths+="manager-bundle\$file"}
    foreach($file in $manifests){$paths+="manifests\$ManifestSet\$file"}
    $files=@{}
    $dirs=[Collections.Generic.Stack[string]]::new()
    $dirs.Push($Root)
    while($dirs.Count){
        foreach($item in Get-ChildItem -LiteralPath ($dirs.Pop()) -Force -ErrorAction Stop){
            $name=$item.FullName.Substring($Root.Length+1)
            if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw 'Linked configuration media'}
            if($item.PSIsContainer){
                if(!($paths.Where({$_.StartsWith("$name\",[StringComparison]::Ordinal)}))){throw 'Unexpected payload directory'}
                $dirs.Push($item.FullName)
            }else{
                if($name -cnotin $paths -or ($item.Attributes -band [IO.FileAttributes]::Hidden)){throw 'Unexpected payload file'}
                $files.Add($name,(Get-GFileHash $item.FullName))
            }
        }
    }
    if($files.Count -ne 18){throw 'Incomplete payload'}
    $lf=[char]10
    [string[]]$sorted=$paths|ForEach-Object {$_.Replace('\','/')}
    [Array]::Sort($sorted,[StringComparer]::Ordinal)
    $rows=foreach($path in $sorted){$files[$path.Replace('/','\')].ToLowerInvariant()+'  '+$path}
    Assert-GValue '7K production payload' (Get-GTextHash (($rows -join $lf)+$lf)) '94CBF5D1AABF53B22989873326937D2646C4FF7713D087534C650A910B00A082'
    $rows=foreach($file in $manifests){$file+':'+$files["manifests\$ManifestSet\$file"]}
    Assert-GValue 'Destination manifests' (Get-GTextHash ($rows -join $lf)).ToLowerInvariant() $ManifestSet
    $rows=foreach($file in $manager){$file+':'+$files["manager-bundle\$file"]}
    $bundle=(Get-GTextHash ($rows -join $lf)).ToLowerInvariant()
    $rows=foreach($file in $worker){$file+':'+$files["low-token\$file"]}
    $rows+=@('Message-Integrity.ps1:'+$files['Message-Integrity.ps1'])
    $rows+=@('manager-bundle:'+$bundle)
    $package=(Get-GTextHash ($rows -join $lf)).ToLowerInvariant()
    @{
        files=$files
        package_sha256=$package
        manager_bundle_sha256=$bundle
        adapter_sha256=$files['low-token\Invoke-CodexQueueAdapter.ps1']
        manager_sha256=$files['manager-bundle\Manage-ProjectRoomMessage.ps1']
    }
}

function Assert-KAdapterPaths($Old,[string]$BasePath) {
    # Match the live adapter's literal checks without opening either path.
    $client=[IO.Path]::Combine([IO.Path]::GetDirectoryName($BasePath),'client.json')
    Assert-GValue 'Adapter queue path' $Old.queue_path '\\WES-VIDEOEDITOR\BYH-PRMessaging$'
    Assert-GValue 'Adapter client path' $Old.client_path $client
}

function New-KConfig([string]$OldConfigPath,[string]$PayloadRoot,[string]$BasePath,$Spec) {
    $ErrorActionPreference='Stop'
    $binding=Get-KBinding
    foreach($field in 'version','package','cli','runtime','length','exe','identity','signer','old','oldHash','manifests'){
        Assert-GValue "Configuration binding $field" $Spec.$field $binding.$field
    }
    $prior="$BasePath\releases\0.4.15"
    $target="$BasePath\releases\0.4.16"
    Assert-GValue 'Source configuration path' $OldConfigPath "$prior\low-token\config.json"
    $old=Read-GJson $OldConfigPath $Spec.config 'Source configuration'
    Assert-GValue 'Source holds' (Get-GFileHash "$prior\low-token\holds.json") $Spec.holds
    # Source digests use the independently reproduced 0.4.15 worker and manager.
    $source=@{
        release='0.4.15';expected_machine='OFFICEASSIST';expected_sid=$Spec.user
        owner='low-token-officeassist';generation='0.4.0';dispatcher_task_id=$Spec.dispatcher
        state_directory="$BasePath\production";adapter_kind='CodexQueue'
        adapter_path="$prior\low-token\Invoke-CodexQueueAdapter.ps1"
        manager_path="$prior\manager-bundle\Manage-ProjectRoomMessage.ps1"
        powershell_path='C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
        manifest_directory="$prior\manifests\$($Spec.manifests)";manifest_set_sha256=$Spec.manifests
        cli_trust_model='RegisteredSignedOpenAICodexPackage';cli_package_full_name=$Spec.old
        cli_path="C:\Program Files\WindowsApps\$($Spec.old)\app\resources\codex.exe"
        hold_register_sha256=$Spec.holds.ToLowerInvariant()
        package_sha256='0466f1b693cda37d66fbd40d25169ccd9b682d1636943a772724c9e09c8c76bf'
        manager_bundle_sha256='f0d110a3427b12b48a99c8bb7f54e19b40151a1dd3bc4cf3f7866c3b46d43094'
    }
    foreach($field in $source.Keys){Assert-GValue "Source $field" $old.$field $source[$field]}
    $sourcePins=@{
        adapter_sha256='811C84D799A6ECA64BE880D2F305653D3E298FB4AE81237D362EE6408142AC38'
        manager_sha256='9FA55E02FBB3878B17576093F00B81A6335572CD818481E83B5B31BDC22D2051'
        cli_sha256=$Spec.oldHash
    }
    foreach($field in $sourcePins.Keys){Assert-GValue "Source $field" $old.$field.ToUpperInvariant() $sourcePins[$field]}
    foreach($field in 'schema_version','max_tick_seconds','queued_receipt_warning_seconds'){
        if($old.$field -isnot [int] -and $old.$field -isnot [long]){throw "Noninteger $field"}
    }
    if($old.schema_version -ne 1 -or $old.max_tick_seconds -ne 180 -or
       $old.queued_receipt_warning_seconds -lt 1 -or $old.queued_receipt_warning_seconds -gt 86400){
        throw 'Invalid source limits'
    }
    # The exact source hash pins both references. Local test data must stay disconnected.
    foreach($field in 'client_path','queue_path'){
        if($old.$field -isnot [string] -or [string]::IsNullOrWhiteSpace($old.$field)){throw "Missing $field"}
    }
    if($Spec.config -ceq $binding.config){Assert-KAdapterPaths $old $BasePath}
    $media=Get-KConfigMedia $PayloadRoot $Spec.manifests
    if($old.destinations -isnot [array] -or $old.destinations.Count -ne 3 -or $Spec.pins.Count -ne 3){throw 'Destination count'}
    foreach($room in $binding.pins.Keys){
        $id=$binding.pins[$room]
        Assert-GValue "Bound $room" $Spec.pins[$room] $id
        $path='manifests\'+$Spec.manifests+'\'+$room.ToLowerInvariant().Replace(' ','-')+'.json'
        $item=Read-GJson "$PayloadRoot\$path" $media.files[$path] "$room manifest"
        $pins=@($old.destinations|Where-Object project_room -CEQ $room)
        if($pins.Count -ne 1 -or $pins[0].machine -cne 'OFFICEASSIST' -or $pins[0].task_id -cne $id -or
           $item.schema_version -ne 2 -or $item.project_room -cne $room -or $item.execution_machine -cne 'OFFICEASSIST' -or
           $item.task_id -cne $id -or $item.dispatchable -isnot [bool] -or !$item.dispatchable){throw "Destination drift $room"}
    }
    # All fields outside this explicit list must survive serialization unchanged.
    $changes=@{
        release='0.4.16';max_tick_seconds=360
        cli_path=$Spec.exe;cli_package_full_name=$Spec.package;cli_sha256=$Spec.cli
        adapter_path="$target\low-token\Invoke-CodexQueueAdapter.ps1";adapter_sha256=$media.adapter_sha256
        manager_path="$target\manager-bundle\Manage-ProjectRoomMessage.ps1";manager_sha256=$media.manager_sha256
        manifest_directory="$target\manifests\$($Spec.manifests)"
        package_sha256=$media.package_sha256;manager_bundle_sha256=$media.manager_bundle_sha256
    }
    $next=$old.PSObject.Copy()
    foreach($name in $changes.Keys){$next.$name=$changes[$name]}
    $json=$next|ConvertTo-Json -Depth 30
    $roundTrip=$json|ConvertFrom-Json
    foreach($prop in $old.PSObject.Properties){
        $name=$prop.Name
        if($changes.ContainsKey($name)){
            if($roundTrip.$name -cne $changes[$name]){throw "Candidate field drift $name"}
        }else{
            $before=ConvertTo-Json -InputObject $prop.Value -Depth 30 -Compress
            $after=ConvertTo-Json -InputObject $roundTrip.$name -Depth 30 -Compress
            if($before -cne $after){throw "Preserved field drift $name"}
        }
    }
    $json
}
