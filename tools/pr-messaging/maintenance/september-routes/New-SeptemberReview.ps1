#requires -Version 7.5
# Build an isolated review tree only. Never patch an existing checkout or release.
$ErrorActionPreference='Stop'
$source=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
function Read-ReviewSource($Name,$Hash) {
    $path=Join-Path $source $Name
    $text=[IO.File]::ReadAllText($path).Replace("`r`n","`n")
    $digest=[Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($text)))
    if($digest -cne $Hash){throw "Review baseline changed: $Name"}
    return $text
}
function Add-ReviewHook($Text,$Anchor,$Hook) {
    if($Text.IndexOf($Anchor,[StringComparison]::Ordinal) -lt 0 -or
        $Text.IndexOf($Anchor,[StringComparison]::Ordinal) -ne $Text.LastIndexOf($Anchor,[StringComparison]::Ordinal)){
        throw 'Missing or ambiguous review anchor'
    }
    return $Text.Replace($Anchor,($Anchor+"`n"+$Hook))
}
$integrity=Read-ReviewSource 'Message-Integrity.ps1' 'B5CD5664550C1330A4E057C2483E2705038A73F9EF6E0FF11CA47106BC77EC05'
$manager=Read-ReviewSource 'Manage-ProjectRoomMessage.ps1' 'F8E063741CCBC27F800EA1217DB1A2291C117E8F1ECBC181BCC21CBDBD9CB9D3'
$claim=Read-ReviewSource 'Claim-ProjectRoomDispatch.ps1' '3D8AAB59B32C6A9B2AA5326D173B1A1F7396D791C3B088431AA6A2C0D02F8756'
# Embed the functions so consumers copying Message-Integrity have no new dependency.
$integrity=Add-ReviewHook $integrity 'function Test-PrRetiredNotice($Id,$Dispatch,$Attempt) {' '    if(Test-PrSeptemberIdentity $Id $Dispatch){return $true}'
$integrity=Add-ReviewHook $integrity '    try{[void][DateTimeOffset]::Parse($c.closed_at_utc)}catch{return $false}' "    if(`$c.disposition -ceq 'SeptemberRouteSuperseded'){return Test-PrSeptemberClosure `$Record}"
$integrity+="`n"+[IO.File]::ReadAllText("$PSScriptRoot/SeptemberRoutes.ps1")
$claim=Add-ReviewHook $claim 'foreach ($record in $candidates) {' '    if(Test-PrSeptemberIdentity $record.message_id $record.dispatch_id){$skipCounts.administrative_closure++;continue}'
$manager=$manager.Replace('"AdministrativeRetireSyntheticPair",','"AdministrativeRetireSeptemberRoute", "AdministrativeRetireSyntheticPair",')
$entry=@'
if ($Action -eq 'AdministrativeRetireSeptemberRoute') {
    . "$PSScriptRoot/low-token/Common.ps1"
    . "$PSScriptRoot/RecipientPickup.ps1"
    . "$PSScriptRoot/RecipientEvidence.ps1"
    . "$PSScriptRoot/SeptemberTransaction.ps1"
    . "$PSScriptRoot/SeptemberManager.ps1"
    Invoke-PrSeptemberRetirement | ConvertTo-Json -Depth 6 -Compress
    return
}
'@
$anchor='if ($Action -in ''ReviewPickup'',''AcceptPickup'') {'
if ($manager.Split($anchor,[StringSplitOptions]::None).Count -ne 2) { throw 'September manager anchor mismatch' }
$manager=$manager.Replace($anchor,$entry+"`n"+$anchor)
$folder=[IO.Directory]::CreateTempSubdirectory('SeptemberReview-').FullName
$null=[IO.Directory]::CreateDirectory("$folder/low-token")
$files=@{
    'Message-Integrity.ps1'=$integrity
    'Manage-ProjectRoomMessage.ps1'=$manager
    'Claim-ProjectRoomDispatch.ps1'=$claim
    'low-token/Common.ps1'=[IO.File]::ReadAllText("$source/low-token/Common.ps1")
    'RecipientPickup.ps1'=[IO.File]::ReadAllText("$source/RecipientPickup.ps1")
    'RecipientEvidence.ps1'=[IO.File]::ReadAllText("$source/RecipientEvidence.ps1")
    'SeptemberTransaction.ps1'=[IO.File]::ReadAllText("$PSScriptRoot/SeptemberTransaction.ps1")
    'SeptemberManager.ps1'=[IO.File]::ReadAllText("$PSScriptRoot/SeptemberManager.ps1")
}
foreach($name in $files.Keys){
    $err=$null
    [void][Management.Automation.Language.Parser]::ParseInput($files[$name],[ref]$null,[ref]$err)
    if($err){throw "Review syntax error: $name"}
    $stream=[IO.File]::Open("$folder/$name",'CreateNew','Write','None')
    try{$stream.Write([Text.Encoding]::UTF8.GetBytes($files[$name]))}finally{$stream.Dispose()}
}
$folder
