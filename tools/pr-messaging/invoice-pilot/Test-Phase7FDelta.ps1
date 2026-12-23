#requires -Version 5.1
# Independent, read-only check of three local copies of the exported task string.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$OriginalPath,
    [Parameter(Mandatory)][string]$CandidatePath,
    [Parameter(Mandatory)][string]$RestoredPath
)
$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
$utf8=[Text.UTF8Encoding]::new($false,$true)
$pin='5574F61F55B0B45B14C2A90E34D0C76951F103D1E35B4645E34414CAB4E6E157'
$paths=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$repo=[IO.Path]::GetFullPath("$PSScriptRoot\..\..\..").TrimEnd('\')+'\'

function Read-DeltaText([string]$Path) {
    if($Path -notmatch '^[a-z]:\\' -or $Path.Substring(2).Contains(':') -or
       [IO.DriveInfo]::new($Path.Substring(0,1)).DriveType -ne 'Fixed'){throw 'Local fixed path required'}
    $full=[IO.Path]::GetFullPath($Path)
    if($full.StartsWith($repo,[StringComparison]::OrdinalIgnoreCase) -or !$paths.Add($full)){
        throw 'Require separate evidence files outside the repository'
    }
    for($p=$full;$p;$p=[IO.Path]::GetDirectoryName($p)){
        if([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint){throw 'Linked evidence path'}
    }
    $stream=[IO.File]::Open($full,'Open','Read','Read')
    try{
        if($stream.Length -lt 1 -or $stream.Length -gt 16KB){throw 'Invalid task length'}
        $bytes=[byte[]]::new($stream.Length)
        for($offset=0;$offset -lt $bytes.Length;$offset+=$n){
            $n=$stream.Read($bytes,$offset,$bytes.Length-$offset)
            if(!$n){throw 'Short task read'}
        }
        $utf8.GetString($bytes)
    }finally{$stream.Dispose()}
}

function Assert-DeltaText([string]$Before,[string]$After,[string]$Restored) {
    # Strict UTF-8 round trips without normalization. Compare the entire export,
    # including its original UTF-16 declaration, spacing and line endings.
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$digest=[BitConverter]::ToString($sha.ComputeHash($utf8.GetBytes($Before))).Replace('-','')}
    finally{$sha.Dispose()}
    if($digest -cne $pin){throw 'Unrecognized original export'}
    if(!$Before.Equals($Restored,[StringComparison]::Ordinal)){throw 'Rollback differs from original export'}
    $settings=[Xml.XmlReaderSettings]::new()
    $settings.XmlResolver=$null
    $settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit
    $settings.MaxCharactersInDocument=16384
    $reader=[Xml.XmlReader]::Create([IO.StringReader]::new($After),$settings)
    $doc=[Xml.XmlDocument]::new()
    $doc.XmlResolver=$null
    try{$doc.Load($reader)}finally{$reader.Dispose()}
    $ns=[Xml.XmlNamespaceManager]::new($doc.NameTable)
    $ns.AddNamespace('t','http://schemas.microsoft.com/windows/2004/02/mit/task')
    $limit=$doc.SelectSingleNode('/t:Task/t:Settings/t:ExecutionTimeLimit',$ns)
    if($doc.SelectNodes('//t:ExecutionTimeLimit',$ns).Count -ne 1 -or !$limit -or
       $limit.InnerText -cne 'PT6M30S'){throw 'Expected one task limit and no trigger override'}
    $action=$doc.SelectSingleNode('/t:Task/t:Actions/t:Exec/t:Arguments',$ns)
    $new='\releases\0.4.16\low-token\'
    if(!$action -or [regex]::Matches($action.InnerText,[regex]::Escape($new)).Count -ne 3){
        throw 'Expected three release paths in the launcher arguments'
    }
    # Reverse only the permitted changes in the raw text. Any other edit,
    # including a change to the disabled state or principal, fails equality.
    $undo=$After.Replace($new,'\releases\0.4.15\low-token\').Replace(
        '<ExecutionTimeLimit>PT6M30S</ExecutionTimeLimit>','<ExecutionTimeLimit>PT55S</ExecutionTimeLimit>')
    if(!$Before.Equals($undo,[StringComparison]::Ordinal)){throw 'Unexpected task change'}
}

Assert-DeltaText (Read-DeltaText $OriginalPath) (Read-DeltaText $CandidatePath) (Read-DeltaText $RestoredPath)
'PASS Independent comparison. Only three release paths and the task-wide limit changed. Rollback matched exactly.'
