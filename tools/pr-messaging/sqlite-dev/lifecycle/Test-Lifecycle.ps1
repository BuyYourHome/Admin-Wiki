# Run in a fresh PowerShell process using a trusted checkout.
Set-Location (Split-Path -Parent $PSScriptRoot)
$ErrorActionPreference='Stop'
foreach($line in Get-Content SHA256SUMS){$hash,$file=$line -split '  ',2;if((Get-FileHash -LiteralPath $file).Hash -ne $hash){throw "Mismatch $file"}}
$root=Join-Path $env:TEMP ('life-tests-'+[guid]::NewGuid().ToString('N'))
$dir=Join-Path $root 'lifecycle'
$null=New-Item -ItemType Directory -Path $dir
Copy-Item -LiteralPath schema.sql,policy.json -Destination $root
Copy-Item -LiteralPath worker.cjs,demo.cjs,policy.json,regression.test.cjs,lifecycle/authority.cjs,lifecycle/registry.json,lifecycle/lifecycle.sql -Destination $dir
node --test --test-reporter=spec "$dir/regression.test.cjs" lifecycle/lifecycle.test.cjs
exit $LASTEXITCODE
