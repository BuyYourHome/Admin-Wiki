# Offline only. Input is a batch of base64 synthetic JSON, never paths or commands.
$ErrorActionPreference='Stop'
$WarningPreference='Stop'
if($PSVersionTable.PSVersion -lt [version]'7.5'){throw 'PowerShell 7.5+ required'}
[Console]::InputEncoding=[Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
. "$PSScriptRoot\..\..\low-token\Common.ps1"
$decoder=[Text.UTF8Encoding]::new($false,$true)
$items=[Console]::In.ReadToEnd()|ConvertFrom-Json -NoEnumerate
$answers=foreach($item in $items){
    $raw=$decoder.GetString([Convert]::FromBase64String($item)).TrimStart([char]65279)
    $r=$raw|ConvertFrom-Json -DateKind String -NoEnumerate
    if($r.payload.synthetic_test -isnot [bool] -or !$r.payload.synthetic_test -or
       $r.authorization.business_action_authorized -isnot [bool] -or $r.authorization.business_action_authorized){
        throw 'Synthetic data required'
    }
    try{
        $e=Get-PrMessageHashEvidence $r
        $method=@($e.PSObject.Properties|Where-Object {$_.Name -clike '*_hash' -and $_.Value -ceq $r.payload_hash})[0].Name
        $receipt=$e.valid -and (Test-LtReceipt $r -IntegrityAlreadyValid)
        $terminal=$receipt -and (Test-PrMessageTerminal $r -IntegrityAlreadyValid)
        $closure=$null -ne $r.administrative_closure -and (Test-PrAdministrativeClosure $r)
        [ordered]@{method=$method;receipt=$receipt;terminal=$terminal;closure=$closure}
    }catch{
        [ordered]@{error='UnsupportedLegacyEvidence'}
    }
}
ConvertTo-Json -InputObject @($answers) -Compress
