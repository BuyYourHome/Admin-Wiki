#requires -Version 5.1
# OFFICEASSIST Dispatcher only. Static evidence and a single Windows syntax check.
# WVE supplies an independent comparison string. No CLI execution or approval.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$WveReview)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2

function Get-GPolicy([string]$Reference) {
    # No local discovery, default version or fallback to the observed digest.
    if($Reference -cnotmatch '\A([0-9]{1,5}(?:\.[0-9]{1,5}){3}):([1-9][0-9]{0,11}):([0-9A-F]{64}):([0-9A-F]{40})\z'){
        throw 'Require the exact independent WVE version:bytes:SHA256:signer reference'
    }
    $version=$Matches[1]
    $bytes=[long]$Matches[2]
    $digest=$Matches[3]
    $signer=$Matches[4]
    if($digest -ceq ('0'*64) -or $signer -ceq ('0'*40)){throw 'Missing WVE fingerprints'}
    @{
        user='S-1-5-21-2400897705-814644915-876046736-1010'
        dispatcher='01a09d84-a309-7591-a790-e770fcb53dee'
        task='BYH PR Messaging Worker - OFFICEASSIST'
        original='5574F61F55B0B45B14C2A90E34D0C76951F103D1E35B4645E34414CAB4E6E157'
        candidate='4F58F95AF6B3A81E6DCE5D77E985322906D88D418FB4EBA2B739C0AADC8F792F'
        arguments='435FB598E8AE929678DFCEAF8D97D64AEE95B9585BFDAD68778BB207671BBA32'
        combined='C7B8AE9DC4F809502C3FD9B6CCB2B935AEA3430E7C508706192AFAE997837BA3'
        inventory='445FE9136033710CCA9E2F4E6B7D6B315FDB27742B1A15AB12678C7759F61CE1'
        intent='53F1EB0BE1BC897C9FDCB9514ACC01A2277D58E1102ACB336394BB10FD6AC135'
        prepared='6B7CDD92E0404CA8DD64498E699CEBE21AA52C9F84E307D94CF9FC1B6A2D987A'
        verified='DE80A5C7A6C2D509DC2DFB1813E1E46EC6649B5E8D06EBC904D69D09FCC42CEA'
        config='12C2CB716DA889C1B90BF34535EEECAA232E262DCAF34FB22F4FD53964F35257'
        holds='62D75169B867BFD6D5C61B9E8F209FDE972D7B5A6C47EA692F75D2E9CBAF3FEA'
        journal='3DC529495B27595C8328BA3011A465504F90F079E77E083464EC8EA6C7F69B5A'
        previous='A493944376205884CD3BCC7B254C123ACCF31A4896DFCCF35CEBFDCD98600D2E'
        entry='928BA347258F249723D11DB300C737670430C855CE3C44645497DC6C598172A8'
        manifests='39f94a58c21a8e3a852e17251e09649e2e89530d712e3c9650162efee4d4f57f'
        pins=@{
            'Email Monitor'='01a03956-fe55-7f62-9c0a-17c18f763320'
            'Invoice Entry'='01a03956-fa4f-77c1-9ab7-f709e5f1174e'
            'Doc Scan'='01a07d59-9052-7623-a03c-f2b80b9116e0'
        }
        attempts=@{
            'Invoice Entry'='lt-785d0632b11d428481c2ba172bf04e4c'
            'Doc Scan'='lt-c6c8cb86d9e64488a05fbb9504ffa46a'
        }
        old='OpenAI.Codex_26.1212.2500.0_x64__2p2nqsd0c76g0'
        oldHash='936F05BAE8F0EC31AA43CA681B6FA026EE1A5ED89FEFF92B106A7B91A1650DEE'
        package="OpenAI.Codex_$($version)_x64__2p2nqsd0c76g0"
        version=$version;length=$bytes;cli=$digest;signer=$signer
    }
}

function Assert-GValue($Label,$Actual,$Expected) {
    if($null -eq $Actual){throw "$Label expected $Expected, observed null"}
    if($Actual.GetType() -ne $Expected.GetType() -or
       ![object]::Equals($Expected,$Actual)){
        $type=$Actual.GetType().Name
        $safe=if([string]$Actual -cmatch '\A[0-9A-Za-z._ \\:-]{1,125}\z'){[string]$Actual}else{'[withheld]'}
        throw "$Label expected $Expected ($($Expected.GetType().Name)), observed $safe ($type)"
    }
}
function Get-GDigest([byte[]]$Data){
    $sha=[Security.Cryptography.SHA256]::Create()
    try{[BitConverter]::ToString($sha.ComputeHash($Data)).Replace('-','')}finally{$sha.Dispose()}
}
function Get-GTextHash([string]$Text){Get-GDigest ([Text.UTF8Encoding]::new($false,$true).GetBytes($Text))}
function Assert-GPath([string]$Path){
    if($Path -notmatch '^C:\\' -or $Path.Substring(2).Contains(':') -or
       [IO.Path]::GetFullPath($Path) -ine $Path){throw 'Require absolute local C drive path'}
    for($p=$Path;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){throw "Linked path $p"}
    }
}
function Read-GText([string]$Path,[string]$Pin,[string]$Label) {
    Assert-GPath $Path
    $b=[IO.File]::ReadAllBytes($Path)
    Assert-GValue "$Label SHA256" (Get-GDigest $b) $Pin
    [Text.UTF8Encoding]::new($false,$true).GetString($b).TrimStart([char]0xfeff)
}
function Read-GJson($Path,$Pin,$Label){(Read-GText $Path $Pin $Label)|ConvertFrom-Json -ErrorAction Stop}
function Get-GFileHash($Path){
    Assert-GPath $Path
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash
}
function Assert-GAbsent($Path){
    Assert-GPath ([IO.Path]::GetDirectoryName($Path))
    try{[void][IO.File]::GetAttributes($Path)}catch [IO.FileNotFoundException]{return}
    throw "Unexpected path $Path"
}
function Assert-GHost($Spec){
    Assert-GValue 'Host' $env:COMPUTERNAME 'OFFICEASSIST'
    Assert-GValue 'Dispatcher chat' $env:CODEX_THREAD_ID $Spec.dispatcher
    Assert-GValue 'PowerShell' $PSVersionTable.PSVersion.ToString(2) '5.1'
    Assert-GValue '64-bit process' ([Environment]::Is64BitProcess) $true
    Assert-GValue 'LocalAppData' $env:LOCALAPPDATA 'C:\Users\OfficeAssistLogin\AppData\Local'
    $me=[Security.Principal.WindowsIdentity]::GetCurrent()
    Assert-GValue 'Current SID' $me.User.Value $Spec.user
    Assert-GValue 'User' $me.Name.ToUpperInvariant() 'OFFICEASSIST\OFFICEASSISTLOGIN'
    $administrator=[Security.Principal.WindowsPrincipal]::new($me).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    Assert-GValue 'Elevated' $administrator $false
}
function Assert-GProcesses {
    $filter="Name='powershell.exe' OR Name='pwsh.exe' OR Name='wscript.exe' OR Name='cscript.exe'"
    $processes=@(Get-CimInstance Win32_Process -Filter $filter -ErrorAction Stop)
    Assert-GValue 'Inspector in inventory' @($processes|Where-Object ProcessId -EQ $PID).Count 1
    $pattern='Invoke-(?:LowTokenWorker|CodexQueueAdapter|ManagerCommand|Phase6[JTYZ]|AssistedWorker|OneShotCanary)|Manage-ProjectRoomMessage|Install-(?:LowTokenWorker|Phase6G)|Claim-ProjectRoomDispatch'
    foreach($proc in $processes){
        if([string]::IsNullOrWhiteSpace($proc.CommandLine)){throw "Unknown process PID $($proc.ProcessId)"}
        if($proc.CommandLine -match $pattern){throw "Possible dispatcher PID $($proc.ProcessId)"}
    }
}

function Get-GTask($Folder,$Spec){
    Assert-GProcesses
    $items=@(Get-ScheduledTask -TaskPath '\' -TaskName $Spec.task -ErrorAction Stop)
    Assert-GValue 'Task count' $items.Count 1
    $t=$items[0]
    Assert-GValue 'Task state' ([string]$t.State) 'Disabled'
    Assert-GValue 'Settings.Enabled' $t.Settings.Enabled $false
    $sid=$t.Principal.UserId
    if($sid -notlike 'S-1-*'){$sid=[Security.Principal.NTAccount]::new($sid).Translate([Security.Principal.SecurityIdentifier]).Value}
    Assert-GValue 'Task SID' $sid $Spec.user
    $actions=@($t.Actions)
    Assert-GValue 'Action count' $actions.Count 1
    Assert-GValue 'Executable' $actions[0].Execute.ToLowerInvariant() 'c:\windows\system32\wscript.exe'
    Assert-GValue 'Arguments digest' (Get-GTextHash $actions[0].Arguments) $Spec.arguments
    Assert-GValue 'Working directory empty' ([string]::IsNullOrEmpty($actions[0].WorkingDirectory)) $true
    $registered=$Folder.GetTask($Spec.task)
    Assert-GValue 'COM enabled' $registered.Enabled $false
    $instances=$registered.GetInstances(0).Count
    Assert-GValue 'Running instances' $instances 0
    $text=Export-ScheduledTask -TaskPath '\' -TaskName $Spec.task -ErrorAction Stop
    Assert-GValue 'Original task SHA256' (Get-GTextHash $text) $Spec.original
    Write-Host "PASS disabled 0.4.15, zero instances. Settings.Hidden=$($t.Settings.Hidden) (informational)"
    $text
}
function New-GProposal([string]$Text,$Spec){
    Assert-GValue 'Input XML hash' (Get-GTextHash $Text) $Spec.original
    $before='\releases\0.4.15\low-token\'
    $after='\releases\0.4.16\low-token\'
    $proposal=$Text.Replace($before,$after).Replace('<ExecutionTimeLimit>PT55S</ExecutionTimeLimit>','<ExecutionTimeLimit>PT6M30S</ExecutionTimeLimit>')
    Assert-GValue 'Proposed XML hash' (Get-GTextHash $proposal) $Spec.candidate
    if(!$proposal.Replace($after,$before).Replace('PT6M30S','PT55S').Equals($Text,[StringComparison]::Ordinal)){
        throw 'Rollback text mismatch'
    }
    $proposal
}

function Get-GInventory($File,$Spec){
    $text=Read-GText $File $Spec.inventory 'Baseline inventory'
    $map=@{}
    foreach($line in $text.TrimEnd().Split([char]10)){
        if($line -cnotmatch '^([a-f0-9]{64})  ([A-Za-z0-9./-]+)$' -or $line.Contains('..')){throw 'Invalid inventory row'}
        $map.Add($Matches[2].Replace('/','\'),$Matches[1].ToUpperInvariant())
    }
    Assert-GValue 'Review inventory length' $map.Count 18
    $map
}
function Assert-GTree($Release,$Map){
    Assert-GPath $Release
    $todo=[Collections.Generic.Stack[string]]::new()
    $todo.Push($Release)
    $count=0
    while($todo.Count){
        foreach($item in Get-ChildItem -LiteralPath ($todo.Pop()) -Force){
            $key=$item.FullName.Substring($Release.Length+1)
            if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Link in predecessor $key"}
            if($item.PSIsContainer){
                if(!($Map.Keys -clike "$key\*")){throw "Unexpected release folder $key"}
                $todo.Push($item.FullName)
            }else{
                if($key -cnotin $Map.Keys){throw "Unexpected release file $key"}
                Assert-GValue "Installed $key" (Get-GFileHash $item.FullName) $Map[$key]
                $count++
            }
        }
    }
    Assert-GValue 'Release files' $count 22
}
function Assert-GRelease($Base,$Spec,$Inventory){
    $root="$Base\releases\0.4.15"
    Assert-GAbsent "$Base\releases\0.4.16"
    $map=$Inventory.Clone()
    $map.Add('low-token\config.json',$Spec.config)
    $map.Add('low-token\holds.json',$Spec.holds)
    $map.Add('prepared.json',$Spec.prepared)
    $map.Add('upgrade-verified.json',$Spec.verified)
    Assert-GTree $root $map
    $intent=Read-GJson "$Base\releases\0.4.15.upgrading.json" $Spec.intent 'Original upgrade intent'
    foreach($key in 'prepared.json','upgrade-verified.json'){
        $proof=Read-GJson "$root\$key" $map[$key] $key
        Assert-GValue "$key intent" $proof.intent_sha256.ToUpperInvariant() $Spec.intent
        Assert-GValue "$key configuration" $proof.config_sha256.ToUpperInvariant() $Spec.config
    }
    $origin="$Base\releases\0.4.14\low-token\config.json"
    Assert-GValue 'Previous source' $intent.source $origin
    Assert-GValue 'Previous source digest' (Get-GFileHash $origin) $intent.source_hash.ToUpperInvariant()
    Assert-GValue 'Intent CLI' $intent.store_transition.package $Spec.old
    Assert-GValue 'Intent CLI digest' $intent.store_transition.sha256.ToUpperInvariant() $Spec.oldHash
    Assert-GValue 'Intent holds' $intent.hold_register_sha256.ToUpperInvariant() $Spec.holds
    Assert-GValue 'Intent manifest set' $intent.set $Spec.manifests
    $recorded=@{}
    foreach($line in $intent.files){
        $key,$digest=$line.Split(':')
        if($key -cnotin $Inventory.Keys -or $key -like 'manifests\*'){throw 'Unexpected intent file'}
        $recorded.Add($key,$digest)
        Assert-GValue "Intent $key" $digest.ToUpperInvariant() $Inventory[$key]
    }
    Assert-GValue 'Intent file count' $recorded.Count 15
    $cfg=Read-GJson "$root\low-token\config.json" $Spec.config 'Configuration'
    Assert-GValue 'Release' $cfg.release '0.4.15'
    Assert-GValue 'Machine' $cfg.expected_machine 'OFFICEASSIST'
    Assert-GValue 'Config SID' $cfg.expected_sid $Spec.user
    Assert-GValue 'Dispatcher' $cfg.dispatcher_task_id $Spec.dispatcher
    Assert-GValue 'Owner' $cfg.owner 'low-token-officeassist'
    Assert-GValue 'Generation' $cfg.generation '0.4.0'
    Assert-GValue 'State directory' $cfg.state_directory "$Base\production"
    Assert-GValue 'Config hold digest' $cfg.hold_register_sha256.ToUpperInvariant() $Spec.holds
    Assert-GValue 'Production CLI pin' $cfg.cli_package_full_name $Spec.old
    Assert-GValue 'Production CLI digest' $cfg.cli_sha256.ToUpperInvariant() $Spec.oldHash
    Assert-GValue 'Old path' $cfg.cli_path "C:\Program Files\WindowsApps\$($Spec.old)\app\resources\codex.exe"
    Assert-GValue 'Intent CLI path' $intent.store_transition.path $cfg.cli_path
    Assert-GValue 'Destination count' $cfg.destinations.Count 3
    Assert-GValue 'Manifest path' $cfg.manifest_directory "$root\manifests\$($Spec.manifests)"
    foreach($room in $Spec.pins.Keys){
        $id=$Spec.pins[$room]
        $m='manifests\'+$Spec.manifests+'\'+$room.ToLowerInvariant().Replace(' ','-')+'.json'
        $manifest=Read-GJson "$root\$m" $Inventory[$m] "$room manifest"
        Assert-GValue "$room manifest ID" $manifest.task_id $id
        Assert-GValue "$room manifest name" $manifest.project_room $room
        Assert-GValue "$room manifest machine" $manifest.execution_machine 'OFFICEASSIST'
        Assert-GValue "$room enabled for dispatch" $manifest.dispatchable $true
        $pins=@($cfg.destinations|Where-Object project_room -CEQ $room)
        Assert-GValue "$room pin count" $pins.Count 1
        Assert-GValue "$room pin machine" $pins[0].machine 'OFFICEASSIST'
        Assert-GValue "$room pin ID" $pins[0].task_id $id
    }
}
function Assert-GMarkers($State,$Spec,$Xml){
    $dir="$State\submissions"
    Assert-GPath $dir
    $markers=@(Get-ChildItem -LiteralPath $dir -Force|Sort-Object Name)
    Assert-GValue 'Production markers' $markers.Count 36
    $map=@{}
    $rows=foreach($marker in $markers){
        if($marker.PSIsContainer -or $marker.Attributes -band 1024){throw 'Unexpected marker type'}
        $digest=Get-GFileHash $marker.FullName
        $map.Add($marker.Name,$digest)
        $marker.Name+':'+$digest
    }
    $lf=[string][char]10
    Assert-GValue 'Task and marker snapshot' (Get-GTextHash ($Xml+$lf+($rows -join $lf))) $Spec.combined
    $map
}
function Assert-GHolds($Base,$Spec,$Markers){
    $state="$Base\production"
    $register=Read-GJson "$Base\releases\0.4.15\low-token\holds.json" $Spec.holds 'Holds'
    $journal=Read-GJson "$state\journal.json" $Spec.journal 'Journal'
    $last=Read-GJson "$state\last-cli-result.json" $Spec.previous 'Previous CLI result'
    Assert-GValue 'Hold count' $register.holds.Count 2
    Assert-GValue 'Journal SID' $journal.sid $Spec.user
    Assert-GValue 'Journal machine' $journal.machine 'OFFICEASSIST'
    Assert-GValue 'Journal owner' $journal.owner 'low-token-officeassist'
    Assert-GValue 'Journal generation' $journal.generation '0.4.0'
    $open=@($journal.entries|Where-Object phase -CNE 'closed')
    Assert-GValue 'Open journal rows' $open.Count 2
    foreach($room in $Spec.attempts.Keys){
        $attempt=$Spec.attempts[$room]
        $holds=@($register.holds | Where-Object attempt_id -CEQ $attempt)
        $entries=@($journal.entries | Where-Object attempt_id -IEQ $attempt)
        Assert-GValue "$room hold count" $holds.Count 1
        Assert-GValue "$room attempt count" $entries.Count 1
        $h=$holds[0]
        $j=$entries[0]
        Assert-GValue "$room record" $h.project_room $room
        Assert-GValue "$room destination" $h.task_id $Spec.pins[$room]
        Assert-GValue "$room attempt" $j.attempt_id $attempt
        Assert-GValue "$room journal task" $j.destination_task_id $h.task_id
        Assert-GValue "$room dispatch" $j.dispatch_id $h.message_id
        Assert-GValue "$room message" $j.message_id $h.message_id
        Assert-GValue "$room payload" $j.payload_hash $h.payload_hash
        if($last.attempt_id -ieq $attempt -or $last.message_id -ieq $j.message_id){throw "$room CLI evidence conflict"}
        $name=$h.message_id+'--'+$attempt+'.json'
        if($room -ceq 'Invoice Entry'){
            Assert-GValue 'Capital One disposition' $h.disposition 'claim outcome unknown'
            Assert-GValue 'Capital One phase' $j.phase 'planned'
            foreach($field in 'submission_started_at_utc','submission_completed_at_utc','submission_evidence','outcome'){
                if($null -ne $j.$field){throw "Capital One unexpected $field"}
            }
            Assert-GValue 'Capital One digest' (Get-GTextHash ($j|ConvertTo-Json -Compress -Depth 30)) $Spec.entry
            Assert-GValue 'Capital One marker' $Markers.ContainsKey($name) $false
        }else{
            Assert-GValue 'Doc Scan disposition' $h.disposition 'submitted, not accepted'
            Assert-GValue 'Doc Scan phase' $j.phase 'submitted'
            Assert-GValue 'Doc Scan outcome' $j.outcome 'QueuedAwaitingReceipt'
            Assert-GValue 'Doc Scan acknowledgment' $j.submission_evidence.queue_acknowledged $true
            Assert-GValue 'Doc Scan acceptance' $j.submission_evidence.accepted $false
            Assert-GValue 'Doc Scan recorded marker' $j.submission_evidence.submission_marker_present $true
            Assert-GValue 'Doc Scan marker' $Markers.ContainsKey($name) $true
            $proof=Read-GJson "$state\submissions\$name" $Markers[$name] 'Doc Scan marker'
            Assert-GValue 'Doc Scan marker attempt' $proof.attempt_id $attempt
            Assert-GValue 'Doc Scan marker message' $proof.message_id $h.message_id
            Assert-GValue 'Doc Scan marker thread' $proof.arguments[2] $h.task_id
            Assert-GValue 'Doc Scan marker payload' $proof.arguments[4].Contains($h.payload_hash) $true
        }
    }
}

function Get-LtFileIdentity([IO.FileStream]$Stream){
    if(!('Byh.PrMessaging.FileIdentity014' -as [type])){
        # Concurrent PowerShell runspaces can share the same AppDomain.
        [Threading.Monitor]::Enter([AppDomain]::CurrentDomain)
        try{
            if(!('Byh.PrMessaging.FileIdentity014' -as [type])){
                Add-Type -TypeDefinition @'
using System;
using System.Linq;
using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;
namespace Byh.PrMessaging {
    public static class FileIdentity014 {
        [DllImport("kernel32.dll", SetLastError=true)]
        static extern bool GetFileInformationByHandleEx(SafeFileHandle h, int infoClass,
            [Out] byte[] data, uint length);
        public static string Read(SafeFileHandle h) {
            // FileIdInfo = 18. FILE_ID_INFO is an 8-byte volume serial and 16-byte file ID.
            byte[] data = new byte[24];
            if (!GetFileInformationByHandleEx(h, 18, data, 24))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            if (Array.TrueForAll(new ArraySegment<byte>(data,8,16).ToArray(), b => b == 0))
                throw new InvalidOperationException("FileIdentityUnavailable");
            return BitConverter.ToString(data);
        }
    }
}
'@
            }
        }finally{[Threading.Monitor]::Exit([AppDomain]::CurrentDomain)}
    }
    [Byh.PrMessaging.FileIdentity014]::Read($Stream.SafeFileHandle)
}

function Assert-GStore($Spec){
    $apps=@(Get-AppxPackage -Name OpenAI.Codex -ErrorAction Stop)
    Assert-GValue 'Store registrations' $apps.Count 1
    $app=$apps[0]
    Assert-GValue 'Store package' $app.PackageFullName $Spec.package
    Assert-GValue 'Store installation' $app.InstallLocation "C:\Program Files\WindowsApps\$($Spec.package)"
    Assert-GValue 'Store development mode' $app.IsDevelopmentMode $false
    Assert-GValue 'Store status' ([string]$app.Status) 'Ok'
    Assert-GValue 'Store signature kind' ([string]$app.SignatureKind) 'Store'
    Assert-GValue 'Store architecture' ([string]$app.Architecture).ToUpperInvariant() 'X64'
    $manifest=(Get-AppxPackageManifest -Package $Spec.package -ErrorAction Stop).Package.Identity
    Assert-GValue 'Manifest name' $manifest.Name 'OpenAI.Codex'
    Assert-GValue 'Manifest version' $manifest.Version $Spec.version
    Assert-GValue 'Manifest architecture' $manifest.ProcessorArchitecture 'x64'
    Assert-GValue 'Manifest publisher' $manifest.Publisher 'CN=50BDFD77-8903-4850-9FFE-6E8522F64D5B'
}
function Assert-GOldMissing($Spec){
    $p="C:\Program Files\WindowsApps\$($Spec.old)\app\resources\codex.exe"
    try{$stream=[IO.File]::Open($p,'Open','Read','Read')}
    catch [IO.DirectoryNotFoundException]{return}
    $stream.Dispose()
    throw 'Old pinned executable reappeared'
}
function Assert-GCliProof($Spec,$Length,$Identity,$Signature,$Hash,$Fresh,$Retained){
    Assert-GValue 'CLI size' $Length $Spec.length
    # A filesystem identity is local to the host. Return it only after
    # checking both handles and every independent cross-machine fingerprint.
    if($Identity -isnot [string] -or $Identity -cnotmatch '\A[0-9A-F]{2}(?:-[0-9A-F]{2}){23}\z' -or
       $Identity -cmatch '(?:-00){16}\z'){throw 'Invalid CLI file identity'}
    Assert-GValue 'CLI signature' ([string]$Signature.Status) 'Valid'
    Assert-GValue 'CLI signer' $Signature.SignerCertificate.Thumbprint $Spec.signer
    Assert-GValue 'CLI digest' $Hash $Spec.cli
    Assert-GValue 'Fresh CLI identity' $Fresh $Identity
    Assert-GValue 'Retained CLI identity' $Retained $Identity
    $Identity
}
function Assert-GCli($Spec){
    Assert-GOldMissing $Spec
    Assert-GStore $Spec
    $path="C:\Program Files\WindowsApps\$($Spec.package)\app\resources\codex.exe"
    Assert-GPath $path
    $file=[IO.File]::Open($path,'Open','Read','Read')
    try{
        $identity=Get-LtFileIdentity $file
        $sig=Get-AuthenticodeSignature -LiteralPath $path -ErrorAction Stop
        $hash=(Get-FileHash -InputStream $file).Hash
        Assert-GStore $Spec
        $fresh=[IO.File]::Open($path,'Open','Read','Read')
        try{
            Assert-GCliProof $Spec $file.Length $identity $sig $hash (Get-LtFileIdentity $fresh) (Get-LtFileIdentity $file)
        }finally{$fresh.Dispose()}
    }finally{$file.Dispose()}
}
function Read-GBaseline($Folder,$Base,$Spec,$Baseline){
    Assert-GProcesses
    $inventory=Get-GInventory $Baseline $Spec
    Assert-GRelease $Base $Spec $inventory
    $identity=Assert-GCli $Spec
    $xml=Get-GTask $Folder $Spec
    $markers=Assert-GMarkers "$Base\production" $Spec $xml
    Assert-GHolds $Base $Spec $markers
    Write-Host 'PASS 22 files, upgrade chain, 3 pins, both holds, journal, CLI result, 36 markers and signed Store CLI. Original CLI directory missing.'
    [pscustomobject]@{xml=$xml;identity=$identity}
}
function Test-GWindowsSyntax($Folder,[string]$Xml,$Spec){
    # ITaskFolder.RegisterTask with TASK_VALIDATE_ONLY (1) alone checks syntax.
    # No CREATE, UPDATE, credentials, security descriptor or alternate flags.
    Assert-GValue 'Windows input digest' (Get-GTextHash $Xml) $Spec.candidate
    [void]$Folder.RegisterTask($Spec.task,$Xml,1,$null,$null,3,$null)
}
function Invoke-GCheck($Folder,$Base,$Spec,$Baseline){
    $before=Read-GBaseline $Folder $Base $Spec $Baseline
    $original=$before.xml
    $proposal=New-GProposal $original $Spec
    Write-Host "PASS original=$($Spec.original) candidate=$($Spec.candidate) CLI=$($Spec.cli) identity=$($before.identity)"
    $errorsFound=[Collections.Generic.List[string]]::new()
    try{
        Test-GWindowsSyntax $Folder $proposal $Spec
    }catch{
        $e=$_.Exception.GetBaseException()
        $errorsFound.Add(('Windows syntax check failed. HRESULT 0x{0:X8} {1}' -f $e.HResult,$e.Message))
    }finally{
        # Read the task and markers first even if the CLI, release or holds have drifted.
        try{
            $after=Get-GTask $Folder $Spec
            Assert-GValue 'Unchanged raw export' $after.Equals($original,[StringComparison]::Ordinal) $true
            $markers=Assert-GMarkers "$Base\production" $Spec $after
            Assert-GHolds $Base $Spec $markers
            Assert-GRelease $Base $Spec (Get-GInventory $Baseline $Spec)
            $afterIdentity=Assert-GCli $Spec
            Assert-GValue 'CLI identity across observations' $afterIdentity $before.identity
            Write-Host 'PASS post-check task XML, 36 markers, holds, journal, rollback chain and CLI unchanged.'
        }catch{$errorsFound.Add('Post-check failed. '+$_.Exception.Message)}
    }
    if($errorsFound.Count){throw ($errorsFound -join ' | ')}
    [ordered]@{
        phase='7G-R';scope='ReadOnly';approved=$false;enabled=$false
        package=$Spec.package;bytes=$Spec.length;signer=$Spec.signer;oa_identity=$before.identity
        windows_xml_syntax='PASS';validation_calls=1;task_seconds_proposed=390
        trigger_override=$false;original=$Spec.original;proposed=$Spec.candidate
        task_markers=$Spec.combined;cli=$Spec.cli;holds=$Spec.holds;rollback='VerifiedEvidenceOnly'
        eastern=[TimeZoneInfo]::ConvertTimeBySystemTimeZoneId([datetimeoffset]::UtcNow,'Eastern Standard Time').ToString('o')
    }|ConvertTo-Json -Compress
}
if($MyInvocation.InvocationName -eq '.' -or !$PSCommandPath){throw 'Windows PowerShell -File only'}
$spec=Get-GPolicy $WveReview
Assert-GHost $spec
Assert-GPath $PSCommandPath
$service=New-Object -ComObject 'Schedule.Service'
$service.Connect()
$folder=$service.GetFolder('\')
Invoke-GCheck $folder "$env:LOCALAPPDATA\BuyYourHome\PRMessaging\low-token" $spec "$PSScriptRoot\Baseline.sha256"
