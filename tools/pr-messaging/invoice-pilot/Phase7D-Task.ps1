# In-memory OFFLINE model only. Accept the exact synthetic predecessor,
# never the XML from a registered task. Nothing here contacts Task Scheduler.
function New-Phase7DTaskFixture {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$OldPackage,[Parameter(Mandatory)][string]$Principal)
    if($OldPackage -cnotmatch '\A[A-Za-z]:\\(?:[^\\/:*?"<>|%\x00-\x1f]+\\)*releases\\0\.4\.15\\low-token\z' -or
       $OldPackage -match '[. ]\\|\\ '){throw 'Invalid predecessor package path'}
    if($Principal -cnotmatch '\A(?:S-1-[0-9]+(?:-[0-9]+)+|(?:[A-Za-z0-9_.-]+\\)?[A-Za-z0-9_.-]+)\z'){
        throw 'Invalid fixture principal'
    }
    $pkg=[Security.SecurityElement]::Escape($OldPackage)
    $argsXml='//B //NoLogo "'+$pkg+'\Invoke-LowTokenWorkerHidden.vbs" "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" "'+$pkg+'\Invoke-LowTokenWorker.ps1" "'+$pkg+'\config.json" "Live"'
    $fixture=@"
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><URI>\BYH PR Messaging Worker - OFFICEASSIST</URI></RegistrationInfo>
  <Triggers>
    <TimeTrigger>
      <Enabled>true</Enabled>
      <StartBoundary>2026-12-01T00:00:00</StartBoundary>
      <Repetition><Interval>PT1M</Interval><Duration>P3650D</Duration><StopAtDurationEnd>false</StopAtDurationEnd></Repetition>
    </TimeTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author"><UserId>$Principal</UserId><LogonType>InteractiveToken</LogonType><RunLevel>LeastPrivilege</RunLevel></Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <StartWhenAvailable>true</StartWhenAvailable>
    <Enabled>false</Enabled>
    <ExecutionTimeLimit>PT55S</ExecutionTimeLimit>
  </Settings>
  <Actions Context="Author"><Exec><Command>C:\Windows\System32\wscript.exe</Command><Arguments>$argsXml</Arguments></Exec></Actions>
</Task>
"@
    $fixture.Replace(([string][char]13+[char]10),[string][char]10)
}

function New-Phase7DTask {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Xml,[Parameter(Mandatory)][string]$OldPackage,
          [Parameter(Mandatory)][string]$NewPackage,[Parameter(Mandatory)][string]$Principal)
    $previous=New-Phase7DTaskFixture -OldPackage $OldPackage -Principal $Principal
    # Exact ordinal comparison rejects hidden nodes, entities, DTDs, additional
    # triggers and changed principals before parsing any caller-supplied XML.
    if(!$Xml.Equals($previous,[StringComparison]::Ordinal)){throw 'Unexpected predecessor task'}
    $target=$OldPackage.Substring(0,$OldPackage.Length-'0.4.15\low-token'.Length)+'0.4.16\low-token'
    if(!$NewPackage.Equals($target,[StringComparison]::Ordinal)){throw 'Unexpected target package'}
    $doc=[Xml.XmlDocument]::new()
    $doc.XmlResolver=$null
    $doc.PreserveWhitespace=$true
    $doc.LoadXml($Xml)
    $task=$doc.DocumentElement
    $trigger=$task.Triggers.TimeTrigger
    $limit='PT6M30S'
    $task.Settings.ExecutionTimeLimit=$limit
    $node=$doc.CreateElement('ExecutionTimeLimit',$task.NamespaceURI)
    $node.InnerText=$limit
    [void]$trigger.InsertAfter($node,$trigger.Repetition)
    $exec=$task.Actions.Exec
    $exec.Arguments=$exec.Arguments.Replace($OldPackage,$NewPackage)
    # The caller retains the unchanged input string for exact rollback.
    $doc.OuterXml
}
