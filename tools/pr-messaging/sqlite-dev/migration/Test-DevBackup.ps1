#requires -Version 7.5
[CmdletBinding(DefaultParameterSetName='Restore')]
param(
 [Parameter(Mandatory,ParameterSetName='Test')][switch]$SyntheticTest,
 [Parameter(Mandatory,ParameterSetName='Restore')][guid]$RunId,
 [Parameter(Mandatory,ParameterSetName='Restore')][ValidatePattern('^[0-9a-f]{64}$')][string]$ManifestHash
)
. (Join-Path $PSScriptRoot 'Connect-DevLibrary.ps1')
$fixture=Join-Path $PSScriptRoot 'sharepoint-fixture.cjs'
if($SyntheticTest){
    $json=& node $fixture build
    if($LASTEXITCODE -ne 0){throw 'Synthetic build failed'}
    $built=$json | ConvertFrom-Json
    $RunId=[guid]$built.run
    $ManifestHash=$built.pin
    if($ManifestHash -cnotmatch '^[0-9a-f]{64}$'){throw 'Manifest digest missing'}
}
"RunId=$RunId ManifestHash=$ManifestHash"
$folder=Join-Path ([IO.Path]::GetTempPath()) ('prmsg-read-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $folder
function Read-DevObject($part,$hash){
    $name="DEV-$RunId-$part.bin"
    $item=Invoke-RestMethod -Uri ($drive+'/root:/'+$name) -Headers $headers -MaximumRedirection 0 -SkipHttpErrorCheck -StatusCodeVariable code
    if($code -ne 200 -or $item.name -cne $name -or $item.size -gt 32MB){throw "Missing or invalid $part ($code)"}
    $url=[uri]$item.'@microsoft.graph.downloadUrl'
    if($url.Scheme -ne 'https' -or $url.Host -ne 'lifeisanadventure.sharepoint.com'){throw 'Invalid host'}
    $target=Join-Path $folder $part
    try{Invoke-WebRequest -Uri $url -OutFile $target -MaximumRedirection 0 -ErrorAction Stop}
    catch{throw "Download failed for $part"}
    if((Get-FileHash -LiteralPath $target).Hash -ne $hash){throw "Digest mismatch for $part"}
    Write-Host "$part verified bytes=$($item.size)"
}
function Write-DevObject($part,$hash){
    $name="DEV-$RunId-$part.bin"
    $file=Join-Path $built.folder $part
    if((Get-FileHash -LiteralPath $file).Hash -ne $hash){throw 'Staging mismatch'}
    $uri=$drive+'/root:/'+$name+':/content?@microsoft.graph.conflictBehavior=fail'
    $item=Invoke-RestMethod -Method Put -Uri $uri -Headers $headers -InFile $file -ContentType 'application/octet-stream' -SkipHttpErrorCheck -MaximumRedirection 0 -StatusCodeVariable code
    if($code -ne 201 -or $item.name -cne $name){throw "Stop and reconcile $name ($code)"}
}
function Test-Recovery{
    & node $fixture restore $folder "$RunId" $ManifestHash.ToLowerInvariant()
    if($LASTEXITCODE -ne 0){throw 'Recovery failed'}
}
if($SyntheticTest){
    $path=Join-Path $built.folder manifest
    if((Get-FileHash $path).Hash -ne $ManifestHash){throw 'Manifest changed'}
    $m=Get-Content $path -Raw | ConvertFrom-Json
    foreach($part in 'baseline','delta'){
        Write-DevObject $part $m.$part
        Read-DevObject $part $m.$part
    }
    Copy-Item -LiteralPath $path -Destination $folder
    Test-Recovery
    Write-DevObject manifest $ManifestHash
    $folder=Join-Path ([IO.Path]::GetTempPath()) ('prmsg-read-'+[guid]::NewGuid().ToString('N'))
    $null=New-Item -ItemType Directory -Path $folder
}
Read-DevObject manifest $ManifestHash
$m=Get-Content (Join-Path $folder manifest) -Raw | ConvertFrom-Json
foreach($part in 'baseline','delta'){Read-DevObject $part $m.$part}
Test-Recovery
"Verified restore: $folder"
