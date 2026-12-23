#requires -Version 5.1
# Offline inputs only. Never locate a replacement CLI or execute an attachment.
function Read-Phase7IEvidence([string]$Path,[string]$Hash) {
    if($Path -notmatch '^C:\\' -or $Path.Substring(2).Contains(':') -or
       [IO.Path]::GetFullPath($Path) -ine $Path -or [IO.DriveInfo]::new('C').DriveType -ne 'Fixed'){
        throw 'Nonlocal or noncanonical evidence'
    }
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if(([IO.File]::GetAttributes($p) -band 1024) -or (Test-Path -LiteralPath ([IO.Path]::Combine($p,'.git')))){
            throw 'Linked or in-repository evidence'
        }
    }
    $file=[IO.File]::Open($Path,'Open','Read','Read')
    try{
        if($file.Length -gt 16KB){throw 'Oversize observation'}
        $data=[byte[]]::new($file.Length)
        for($offset=0;$offset -lt $data.Length;$offset+=$n){
            $n=$file.Read($data,$offset,$data.Length-$offset)
            if(!$n){throw 'Short observation'}
        }
    }finally{$file.Dispose()}
    $text=[Text.UTF8Encoding]::new($false,$true).GetString($data)
    if((Get-TransitionDigest $text) -cne $Hash){throw "Observation drift $Path"}
    $text
}

function Get-Phase7IObservation([string]$Root) {
    $prior=Read-Phase7IEvidence "$Root\Phase7GR\Phase7G-R-return-WVE.txt" '8A161A76BCB9EB72F0E74E82367D7FB3E54EA5E26802CD4E66CB748BC08ECA6E'
    $pin='8F989A176097F69738CD28B17D228942E8C821666CB5D6DB697894887DE9ADB2'
    $raw=Read-Phase7IEvidence "$Root\Phase7H\Phase7H-return-OA.json" $pin
    $lines=@($prior -split '\r?\n' | Where-Object { $_.StartsWith('{"phase":') })
    $h=$raw|ConvertFrom-Json -ErrorAction Stop
    if($lines.Count -ne 1 -or (Get-TransitionDigest $lines[0]) -cne $h.evidence){throw 'Observation chain'}
    $g=$lines[0]|ConvertFrom-Json -ErrorAction Stop
    if($g.phase -cne '7G-R' -or $g.scope -cne 'ReadOnly' -or $g.windows_xml_syntax -cne 'PASS' -or
       $g.validation_calls -ne 1 -or $g.trigger_override -or $g.task_seconds_proposed -ne 390 -or
       $h.phase -cne '7H' -or $h.scope -cne 'VersionOnly' -or $h.exit -ne 0 -or $h.calls -ne 1 -or
       $h.postcheck -cne 'PASS' -or $h.version -cne 'codex-cli 0.179.0' -or $h.approved -or $h.enabled){
        throw 'Observation scope'
    }
    foreach($key in 'approved','enabled','package','cli','signer','bytes','oa_identity','original','task_markers','holds'){
        if(!$g.$key.Equals($h.$key)){throw "Observation mismatch $key"}
    }
    # Keep the comparison and observed objects independent. The Store metadata
    # and Windows syntax check came from 7G-R. Only 7H observed the version.
    [pscustomobject]@{
        review=[pscustomobject][ordered]@{
            package=$g.package;sha256=$g.cli;signer=$g.signer;bytes=$g.bytes;version='codex-cli 0.179.0'
        }
        identity=$g.oa_identity;observed=$h;proposed=$g.proposed;pin=$pin
    }
}

function Test-Phase7IDrift($Observation,$Policy,$Store,$Review,$Expected,[scriptblock]$Select) {
    # The old runtime is syntactically valid. Even changing both inputs to it
    # must fail when the previously sealed plan is checked again.
    foreach($field in 'version','sha256','bytes','package'){
        $saved=$Store.$field
        $Store.$field=$Policy.cli.$field
        Reject "CliDrift-$field" $Select
        $Review.cli.$field=$Store.$field
        $Store.path="C:\Program Files\WindowsApps\$($Store.package)\app\resources\codex.exe"
        Reject RevalidationFailed $Select
        $Review.cli.$field=$Store.$field=$saved
        $Store.path="C:\Program Files\WindowsApps\$($Store.package)\app\resources\codex.exe"
    }
    $Store.identity=$Store.fresh_identity='11-22-33-44-55-66-77-88-11-22-33-44-55-66-77-88-11-22-33-44-55-66-77-88'
    Reject RegistrationDrift $Select
    $Expected.identity=$Store.identity
    Reject RevalidationFailed $Select
    $Expected.identity=$Store.identity=$Store.fresh_identity=$Observation.identity
    'PASS Single and paired changes rejected for runtime, executable digest, size, package and identity.'
}

function Test-Phase7IPreviousCli([string]$PriorRoot,$Current){
    # Exercise the 0.4.15 helper loaded from the verified historical fixture.
    # Only the missing executable is simulated. Never probe a WVE Store path.
    $previousPath="$PriorRoot\low-token\config.json"
    $oldPath=(Read-LtJson $previousPath).cli_path
    if($oldPath -cne 'C:\Program Files\WindowsApps\OpenAI.Codex_26.1212.2500.0_x64__2p2nqsd0c76g0\app\resources\codex.exe'){
        throw 'Wrong predecessor CLI'
    }
    $probe=@{calls=0}
    function Test-Path([string]$LiteralPath,[string]$PathType='Any'){
        if($LiteralPath -ceq $oldPath -and $PathType -ceq 'Leaf'){
            $probe.calls++
            return $false
        }
        $fullPath=[IO.Path]::GetFullPath($LiteralPath)
        if($fullPath -ine $PriorRoot -and !$fullPath.StartsWith($PriorRoot+'\',[StringComparison]::OrdinalIgnoreCase)){
            throw 'Unexpected path in previous package check'
        }
        Microsoft.PowerShell.Management\Test-Path -LiteralPath $LiteralPath -PathType $PathType
    }
    Reject CliExecutableMissing {Get-LtVerifiedPreviousPackage $previousPath $Current}
    if($probe.calls -ne 1){throw 'Missing CLI test inactive'}
    'PASS Historical package recovery check refused the simulated missing predecessor CLI. Service recovery remains blocked.'
}

function Assert-Phase7IResult($Verified,[string]$LabRoot,[string]$ExpectedPlan){
    # The lab deliberately damaged another file in the successor. The config
    # must still be the one checked at selection, even after rollback.
    $planText=[IO.File]::ReadAllText("$LabRoot\plan.json")
    if((Get-TransitionDigest $planText) -cne $ExpectedPlan){throw 'Final plan changed'}
    $sealed=$planText|ConvertFrom-Json -ErrorAction Stop
    $path="$LabRoot\releases\0.4.16\low-token\config.json"
    $raw=Read-Phase7IEvidence $path $sealed.proof.candidate_sha256
    $cfg=$raw|ConvertFrom-Json -ErrorAction Stop
    $oa=$Verified.observed
    if(!$raw.Equals($sealed.proof.config,[StringComparison]::Ordinal) -or
       $sealed.identity -cne $oa.oa_identity -or $sealed.proof.observed_identity -cne $oa.oa_identity -or
       $cfg.cli_package_full_name -cne $oa.package -or $cfg.cli_sha256 -cne $oa.cli -or
       $cfg.cli_path -cne "C:\Program Files\WindowsApps\$($oa.package)\app\resources\codex.exe" -or
       $cfg.release -cne '0.4.16' -or $cfg.max_tick_seconds -ne 360){throw 'Final CLI binding drift'}
    # Each swap retains the exact file it replaced. Verify both intermediate
    # states independently of the final contents of the simulated task.
    $history=@(Get-ChildItem -LiteralPath $LabRoot -File -Filter 'export-*.tmp.backup' |
        ForEach-Object { (Get-FileHash -LiteralPath $_.FullName).Hash })
    if($history.Count -ne 2 -or $history -cnotcontains $oa.original -or
       $history -cnotcontains $Verified.proposed){throw 'Incomplete export history'}
}
