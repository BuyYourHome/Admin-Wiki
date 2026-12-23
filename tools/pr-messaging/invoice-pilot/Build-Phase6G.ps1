param([Parameter(Mandatory)][string]$OutputDirectory)
$ErrorActionPreference='Stop'
if(![IO.Path]::IsPathRooted($OutputDirectory)){throw 'Use an absolute output path'}
$out=[IO.Path]::GetFullPath($OutputDirectory)
$repo=[IO.Path]::GetFullPath("$PSScriptRoot\..\..\..")
if($out.StartsWith($repo,[StringComparison]::OrdinalIgnoreCase)){throw 'Keep packages outside Git'}
New-Item -ItemType Directory -Path $out | Out-Null
$package=Join-Path $out 'package'
$result=node "$PSScriptRoot\build-phase6e.cjs" $package | ConvertFrom-Json
if($LASTEXITCODE -or !$result.out){throw 'Payload build failed'}
foreach($name in 'Install-Phase6G.ps1','Verify-Phase6G.ps1'){
    $destination=if($name -eq 'Install-Phase6G.ps1'){$package}else{$out}
    $source=[IO.File]::ReadAllText("$PSScriptRoot\$name").Replace("`r`n","`n")
    [IO.File]::WriteAllText("$destination\$name",$source,[Text.UTF8Encoding]::new($false))
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip=Join-Path $out 'OA-Phase6G.zip'
[IO.Compression.ZipFile]::CreateFromDirectory($package,$zip)
$installer=(Get-FileHash -LiteralPath "$package\Install-Phase6G.ps1").Hash
$digest=(Get-FileHash -LiteralPath $zip).Hash
& "$out\Verify-Phase6G.ps1" -Zip $zip -ExpectedZipHash $digest -ExpectedInstallerHash $installer
Get-Item -LiteralPath $zip,"$out\Verify-Phase6G.ps1","$package\Install-Phase6G.ps1" | ForEach-Object {
    "$($_.Name) $($_.Length) $((Get-FileHash -LiteralPath $_.FullName).Hash)"
}
