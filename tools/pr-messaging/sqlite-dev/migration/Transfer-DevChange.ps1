#requires -Version 7.5
param([Parameter(Mandatory)][guid]$RunId,
      [Parameter(Mandatory)][ValidatePattern('^(baseline|decision|checkpoint|state-[0-9]{4})$')][string]$Stage,
      [Parameter(Mandatory)][ValidatePattern('^[a-f0-9]{64}$')][string]$Digest,
      [switch]$Publish)
. (Join-Path $PSScriptRoot 'Connect-DevLibrary.ps1')
$name="DEV-J2-$RunId-$Stage.bin"
function Assert-DevHash([byte[]]$bytes){
    if(!$bytes.Length -or $bytes.Length -gt 16MB -or
       [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes)) -ne $Digest){
        throw 'Development object failed integrity check'
    }
}
$uri=$drive+'/root:/'+$name
if($Publish){
    $bytes=[Convert]::FromBase64String([Console]::In.ReadToEnd())
    Assert-DevHash $bytes
    $put=Invoke-RestMethod -Uri ($uri+':/content?@microsoft.graph.conflictBehavior=fail') -Method Put -Body $bytes -ContentType 'application/octet-stream' -Headers $headers -SkipHttpErrorCheck -MaximumRedirection 0 -StatusCodeVariable sc
    if($sc -ne 201 -or $put.name -cne $name){throw "Publication uncertain ($sc). Do not repeat."}
}
$item=Invoke-RestMethod -Uri $uri -Headers $headers -MaximumRedirection 0 -SkipHttpErrorCheck -StatusCodeVariable sc
if($sc -ne 200 -or $item.name -cne $name -or $item.size -gt 16MB){throw "Invalid object ($sc)"}
if($Publish -and ($put.id -cne $item.id -or $put.eTag -cne $item.eTag)){throw 'Version changed'}
$dl=[uri]$item.'@microsoft.graph.downloadUrl'
if($dl.Scheme -ne 'https' -or $dl.Host -ne 'lifeisanadventure.sharepoint.com'){throw 'Download host mismatch'}
try{$data=(Invoke-WebRequest -Uri $dl -MaximumRedirection 0).Content}
catch{throw 'Readback failed'}
Assert-DevHash $data
[Console]::Write([Convert]::ToBase64String($data))
