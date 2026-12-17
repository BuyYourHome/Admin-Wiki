function Get-RemainingInstances([string]$PipeName){
 [IO.Directory]::GetFiles('\\.\pipe\', $PipeName)
}
function Confirm-Closure([string]$PipeName){
 if($PipeName -cnotmatch '\ABYH-Dev-SQLite-[0-9a-f]{32}\z'){throw 'Unexpected pipe name'}
 if(@(Get-RemainingInstances $PipeName).Count){throw 'Endpoint still published'}
 Write-Host "Verified absent $PipeName"
}
