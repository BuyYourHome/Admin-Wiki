# On-demand destination review. No polling, dispatch or automatic recovery.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ProjectRoom,
    [ValidatePattern('^[0-9a-f]{16}$')][string]$Reference,
    [string[]]$BlockingMessageId = @(),
    [string]$QueuePath = '\\WES-VIDEOEDITOR\BYH-PRMessaging$'
)

$ErrorActionPreference = 'Stop'
if (!$env:CODEX_THREAD_ID -or !$env:COMPUTERNAME) { throw 'Run in the owning Project Room.' }
Import-Module (Join-Path $PSScriptRoot 'ProjectRoomDeferrals.psm1') -Scope Local
if (!(Test-Path -LiteralPath (Join-Path $QueuePath 'records') -PathType Container)) {
    throw 'Records unavailable. Work status unknown.'
}
$filter = @{
    DestinationProjectRoom=$ProjectRoom
    DestinationTaskId=$env:CODEX_THREAD_ID
    DestinationMachine=$env:COMPUTERNAME
}
$json = (& "$PSScriptRoot\Manage-ProjectRoomMessage.ps1" -Action List -QueuePath $QueuePath @filter -ErrorVariable listErrors | Out-String).Trim()
if ($listErrors.Count -or !$json.StartsWith('[')) { throw 'Incomplete snapshot. Work status unknown.' }
$records = $json | ConvertFrom-Json
if ($null -eq $records) { $records = @() }
if ($Reference) {
    Find-PrWorkReference -Records $records -Reference $Reference | ConvertTo-Json
    return
}
Get-PrWorkPlan -Records $records -ProjectRoom $ProjectRoom -TaskId $env:CODEX_THREAD_ID -Machine $env:COMPUTERNAME -BlockingMessageId $BlockingMessageId |
    ConvertTo-Json -Depth 5
