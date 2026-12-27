# Offline only. Exercise the switch with synthetic XML and an in-memory scheduler.
# No live entry point, COM object, installed release or task provider.
#requires -Version 5.1
$ErrorActionPreference = 'Stop'
$src = [IO.Path]::GetFullPath("$PSScriptRoot\..")
. "$src\release\Preview-StudioUpgrade.ps1"
. "$src\release\Install-StudioSideBySide.ps1"
. "$src\low-token\Common.ps1"
. "$src\StudioEvidence.ps1"
. "$src\release\Set-StudioDisabledTask.ps1"

$sid = 'S-1-5-21-111-222-333-444'
$oldAction = Get-StudioPreviewArguments '0.4.8'
$original = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.3" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
 <RegistrationInfo><Description>Preserve 0.4.8 and PT55S</Description></RegistrationInfo>
 <Triggers><TimeTrigger><Repetition><Interval>PT1M</Interval></Repetition><Enabled>true</Enabled></TimeTrigger></Triggers>
 <Principals><Principal id="Author"><UserId>$sid</UserId><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal></Principals>
 <Settings><MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy><Enabled>false</Enabled><ExecutionTimeLimit>PT55S</ExecutionTimeLimit></Settings>
 <Actions Context="Author"><Exec><Command>C:\Windows\System32\wscript.exe</Command><Arguments>$oldAction</Arguments></Exec></Actions>
</Task>
"@
$candidate = $original.Replace($oldAction,(Get-StudioPreviewArguments '0.4.13')).Replace('>PT55S<','>PT6M30S<')
$descriptor = 'O:SYG:SYD:(A;;FA;;;SY)'
$pins = Get-StudioInstallPins
$pins.task.xml = Get-StudioPreviewHash $original
$pins.task.proposed = Get-StudioPreviewHash $candidate
$pins.task.descriptor = Get-StudioPreviewHash $descriptor

function Export-ScheduledTask {
    [CmdletBinding()]
    param([string]$TaskName,[string]$TaskPath)
    $mock = $script:studioFixture
    if ($TaskName -cne $mock.Name -or $TaskPath -cne '\') { throw 'Unexpected export request' }
    $mock.Exports++
    $mock.Export
}

function New-StudioTaskFixture([string]$Direction,[string]$Fault) {
    $task = [pscustomobject]@{
        Name='BYH PR Messaging Worker - WESSTUDIO'; Path='\BYH PR Messaging Worker - WESSTUDIO'
        Enabled=$false; State=1; Instances=0; Descriptor=$descriptor; Fault=$Fault
        Direction=$Direction; From='0.4.8'; To='0.4.13'; Xml=$original; Export=$original; Target=$candidate
        Exports=0; Calls=@(); Checks=@(); Reservations=@()
    }
    if ($Direction -ceq 'Rollback') {
        $task.From='0.4.13'; $task.To='0.4.8'
        $task.Xml=$candidate; $task.Export=$candidate; $task.Target=$original
    }
    $task | Add-Member ScriptMethod GetTask {
        param($name)
        if ($name -cne $this.Name) { throw 'Unexpected task name' }
        $this
    }
    $task | Add-Member ScriptMethod GetInstances {
        param($flags)
        if ($flags -ne 0) { throw 'Unexpected instance flags' }
        [pscustomobject]@{ Count=$this.Instances }
    }
    $task | Add-Member ScriptMethod GetSecurityDescriptor {
        param($mask)
        if ($mask -ne 7) { throw 'Unexpected descriptor mask' }
        $this.Descriptor
    }
    $task | Add-Member ScriptMethod RegisterTask {
        param($name,$xml,$flags,$user,$password,$logon,$sddl)
        $this.Calls += $flags
        if ($name -cne $this.Name -or $flags -notin 1,60 -or $null -ne $user -or
            $null -ne $password -or $logon -ne 3 -or $null -ne $sddl -or
            !$this.Target.Equals($xml,[StringComparison]::Ordinal)) { throw 'Unexpected registration' }
        if ($flags -eq 1) {
            if ($this.Fault -ceq 'Validate') { throw 'Rejected by scheduler validation' }
            if ($this.Fault -ceq 'ValidationRace') { $this.Instances=1 }
            return
        }
        if (($this.Reservations -join ',') -cne $this.Direction -or $this.From -cnotin $this.Checks) {
            throw 'Missing reservation or source check before update'
        }
        $this.Xml=$xml; $this.Export=$xml
        switch ($this.Fault) {
            'LostAck'    { throw 'Lost reply after update' }
            'PostAcl'    { $this.Descriptor += ' ' }
            'PostExport' { $this.Export += ' ' }
            'PostCom'    { $this.Xml += ' ' }
            'PostBusy'   { $this.Instances=1 }
            'PostEnable' { $this.Enabled=$true }
        }
        $this
    }
    $task
}

function Test-StudioTaskCase([string]$Direction,[string]$Fault,[string]$ExpectedCalls) {
    $script:studioFixture = New-StudioTaskFixture $Direction $Fault
    $fake = $script:studioFixture
    switch ($Fault) {
        'Enabled' { $fake.Enabled=$true }
        'Ready'   { $fake.State=3 }
        'Busy'    { $fake.Instances=1 }
        'Acl'     { $fake.Descriptor += ' ' }
        'Export'  { $fake.Export += ' ' }
        'Com'     { $fake.Xml += ' ' }
        'Both'    { $fake.Xml += ' '; $fake.Export=$fake.Xml }
        'Already' { $fake.Xml=$fake.Target; $fake.Export=$fake.Target }
    }
    $start = $fake.Xml
    $failure = $null
    try {
        $result = Invoke-StudioTaskChange -Folder $fake -Sid $sid -Pins $pins -Operation $Direction -Verify {
            param($release)
            $mock = $script:studioFixture
            $mock.Checks += $release
            if ($mock.Fault -ceq 'Verify' -and $release -ceq $mock.From) { throw 'Source evidence changed' }
            if ($mock.Fault -ceq 'PostVerify' -and $release -ceq $mock.To) { throw 'Post-check failed' }
        } -Reserve {
            param($operation)
            $mock = $script:studioFixture
            $mock.Reservations += $operation
            if ($mock.Fault -ceq 'Reserved') { throw 'Already reserved' }
            if ($mock.Fault -ceq 'ReservationRace') { $mock.Descriptor += ' ' }
        }
    } catch { $failure = $_ }
    $label = "$Direction $Fault"
    if ($Fault -ceq 'Success') {
        if ($failure) { throw $failure }
        if (@($result).Count -ne 1 -or $result.selected -cne $fake.To -or $result.enabled -ne $false -or
            $result.xml -cne (Get-StudioPreviewHash $fake.Target) -or $fake.Exports -lt 2 -or
            $fake.Checks[0] -cne $fake.From -or $fake.Checks[-1] -cne $fake.To) { throw "Bad result for $label" }
    } elseif (!$failure) { throw "Expected refusal for $label" }
    if (($fake.Calls -join ',') -cne $ExpectedCalls) { throw "Unexpected scheduler calls for $label ($($fake.Calls))" }
    if (60 -in $fake.Calls) {
        if (($fake.Reservations -join ',') -cne $Direction) { throw "Unexpected reservation for $label" }
        if ($Fault -ceq 'PostCom') {
            if ($fake.Export -cne $fake.Target) { throw "Update missing for $label" }
        } elseif ($fake.Xml -cne $fake.Target) { throw "Wrong update for $label" }
    } elseif ($fake.Xml -cne $start) { throw "Unexpected task change for $label" }
}

foreach ($direction in 'Select','Rollback') {
    Test-StudioTaskCase $direction 'Success' '1,60'
    foreach ($fault in 'Enabled','Ready','Busy','Acl','Export','Com','Both','Already','Verify') {
        Test-StudioTaskCase $direction $fault ''
    }
    foreach ($fault in 'Validate','Reserved','ValidationRace','ReservationRace') { Test-StudioTaskCase $direction $fault '1' }
    foreach ($fault in 'LostAck','PostAcl','PostExport','PostCom','PostBusy','PostEnable','PostVerify') {
        Test-StudioTaskCase $direction $fault '1,60'
    }
}
'PASS offline disabled selection and rollback, exact XML and permissions, drift refusals and no retries.'

function Assert-SwitchBlocked([scriptblock]$Call,[string]$Pattern) {
    try { $null = & $Call } catch {
        if ($_.Exception.Message -notmatch $Pattern -and $_.Exception.InnerException -isnot [IO.IOException]) { throw }
        return
    }
    throw "Expected failure for $Pattern"
}

# Model the old and new digests separately, as the production evidence reader does.
$client = 'A'*64
$exclusions = [pscustomobject]@{BlockingMessageIds=@('a','b');UnresolvedMessageIds=@('b')}
$inputs = [ordered]@{
    config=$pins.previous_config; client=$client; manager=$pins.source.manager
    skills=@($pins.source.jean,$pins.source.create); holds=@(); exclusions=$exclusions
}
$pins.baseline = (Get-LtVersion $inputs).ToUpperInvariant()
$inputs.config = $pins.candidate_config
$report = [pscustomobject]@{
    Release='0.4.13'; TaskEnabled=$false; JeanWorkerPin=$false; ManagerPinMatch=$true
    InstalledMatch=$false; ProcedureReady=$false; MarkerCount=9; JournalCount=22; Holds=@()
    BlockingMessageIds=@('a','b'); UnresolvedMessageIds=@('b'); Digest=(Get-LtVersion $inputs).ToUpperInvariant()
}
Assert-StudioSwitchEvidence $report '0.4.13' $pins $client
$report.UnresolvedMessageIds = @()
Assert-SwitchBlocked { Assert-StudioSwitchEvidence $report '0.4.13' $pins $client } 'Exclusions'
$report.UnresolvedMessageIds = @('b')
$report.Digest = $pins.baseline
Assert-SwitchBlocked { Assert-StudioSwitchEvidence $report '0.4.13' $pins $client } 'differs'

# Exercise real exclusive creation in a fresh, private local fixture only.
$parent = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
if ($parent.StartsWith('\\')) { throw 'Local fixture only' }
$lab = [IO.Path]::Combine($parent,('StudioGuard-'+[guid]::NewGuid().ToString('N')))
$locks = [pscustomobject]@{
    Handles=[Collections.Generic.List[IO.FileStream]]::new(); Checked=@{}
    Sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
}
$null = New-Item -ItemType Directory -Path $lab -ErrorAction Stop
try {
    $inventory = 'f'*64
    New-StudioSwitchGuard $lab 'Select' $pins $inventory $locks
    Assert-SwitchBlocked { New-StudioSwitchGuard $lab 'Select' $pins $inventory $locks } 'already exists'
    Assert-SwitchBlocked { New-StudioSwitchGuard $lab 'Rollback' $pins ('e'*64) $locks } 'selection evidence'
    New-StudioSwitchGuard $lab 'Rollback' $pins $inventory $locks
    Assert-SwitchBlocked { New-StudioSwitchGuard $lab 'Rollback' $pins $inventory $locks } 'already exists'
    Assert-SwitchBlocked { New-StudioSwitchGuard $lab 'Select' $pins $inventory $locks } 'unavailable'
    if ([IO.Directory]::GetFiles($lab).Length -ne 2) { throw 'Unexpected guard count' }
} finally {
    foreach ($stream in $locks.Handles) { $stream.Dispose() }
    [IO.File]::Delete("$lab\studio-0413-select.started.json")
    [IO.File]::Delete("$lab\studio-0413-rollback.started.json")
    [IO.Directory]::Delete($lab,$false)
}
'PASS evidence changes and single-use guards in a local temporary fixture.'
