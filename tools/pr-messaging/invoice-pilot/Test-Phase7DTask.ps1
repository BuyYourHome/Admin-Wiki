#requires -Version 5.1
# Offline structural checks. Dot-source only the reviewed task definitions.
[CmdletBinding()]
param([string]$ModulePath)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
if(!$ModulePath){$ModulePath=Join-Path $PSScriptRoot 'Phase7D-Task.ps1'}
if($ModulePath -notmatch '^[A-Za-z]:\\'){throw 'Absolute local path required'}
$local=[IO.File]::ReadAllText("$PSScriptRoot\Phase7D-Task.ps1").Replace([string][char]13,'')
if(![IO.File]::ReadAllText($ModulePath).Replace([string][char]13,'').Equals($local)){throw 'Task definition drift'}
. $ModulePath
$before='C:\Offline Test & Review\releases\0.4.15\low-token'
$after=$before.Replace('0.4.15','0.4.16')
$account='S-1-5-21-111-222-333-1001'
$source=New-Phase7DTaskFixture -OldPackage $before -Principal $account
$original=$source
$result=New-Phase7DTask -Xml $source -OldPackage $before -NewPackage $after -Principal $account
if($result -isnot [string] -or !$result.Equals((New-Phase7DTask $source $before $after $account))){
    throw 'Nondeterministic output'
}
[xml]$checked=$result
$limits=$checked.GetElementsByTagName('ExecutionTimeLimit')
if($limits.Count -ne 2){throw 'Missing limit'}
foreach($limit in $limits){
    if($limit.NamespaceURI -cne $checked.DocumentElement.NamespaceURI -or
       [Xml.XmlConvert]::ToTimeSpan($limit.InnerText).TotalSeconds -ne 390){throw 'Invalid time limit'}
}
$expected=$original.Replace('\releases\0.4.15\low-token','\releases\0.4.16\low-token').Replace('PT55S','PT6M30S')
$expected=$expected.Replace('</Repetition>','</Repetition><ExecutionTimeLimit>PT6M30S</ExecutionTimeLimit>')
if(!$result.Equals($expected) -or !$source.Equals($original)){throw 'Unapproved task difference'}
if($checked.Task.Settings.Enabled -cne 'false' -or $checked.Task.Settings.MultipleInstancesPolicy -cne 'IgnoreNew' -or
   $checked.Task.Principals.Principal.UserId -cne $account -or $checked.Task.Triggers.TimeTrigger.Repetition.Interval -cne 'PT1M'){
    throw 'Task invariants'
}

function Reject-TaskChange([string]$Doc,[string]$Old=$before,[string]$New=$after,[string]$User=$account){
    try{New-Phase7DTask $Doc $Old $New $User|Out-Null}
    catch{
        if($_.Exception.Message -cnotin 'Unexpected predecessor task','Unexpected target package','Invalid predecessor package path','Invalid fixture principal'){throw}
        return
    }
    throw 'Task drift accepted'
}
$cases=@(
    $source.Replace('<Enabled>false','<Enabled>true')
    $source.Replace('IgnoreNew','Parallel')
    $source.Replace('LeastPrivilege','HighestAvailable')
    $source.Replace('PT1M','PT5M')
    $source.Replace('PT55S','PT0S')
    $source.Replace('</Repetition>','</Repetition><ExecutionTimeLimit>PT55S</ExecutionTimeLimit>')
    $source.Replace('</Actions>','<Exec><Command>extra.exe</Command></Exec></Actions>')
    $source.Replace('</Triggers>','<TimeTrigger/></Triggers>')
    $source.Replace('wscript.exe','other.exe')
    $source.Replace('0.4.15','0.4.14')
    $source.Replace('IgnoreNew','Ignore&#78;ew')
    $source.Replace('xmlns=','xmlns:other="urn:other" xmlns=')
    ('<!DOCTYPE Task [<!ENTITY label "example">]>'+$source)
    $result
)
foreach($bad in $cases){Reject-TaskChange $bad}
Reject-TaskChange $source $before ($after+'\extra')
Reject-TaskChange $source $before $after 'OtherUser'
Reject-TaskChange $source 'C:\..\releases\0.4.15\low-token'
Reject-TaskChange $source '\\server\share\releases\0.4.15\low-token'
Reject-TaskChange $source $before $after '<UserId>tampered</UserId>'
"PASS Offline task XML. Disabled, both 390 s limits, IgnoreNew, preserved predecessor, $($cases.Count+5) drift cases rejected."
