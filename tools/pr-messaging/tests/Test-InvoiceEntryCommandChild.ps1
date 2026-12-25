# Only run by the disposable pickup fixture. No queue paths or live bindings.
param([ValidateSet('Scheduled','Direct')][string]$Mode)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\..\release\InvoiceEntryOwner.ps1"
if ($env:CODEX_TOOL_CALL_ID -cne 'fixture-command' -or
    ![Console]::IsInputRedirected -or ![Console]::IsOutputRedirected) { throw 'Fixture only' }
if ($null -ne (Read-IeDesktopTurn)) { throw 'Implicit stream binding' }
$script:pipe=New-IeCommandChannel ([Console]::OpenStandardInput()) ([Console]::OpenStandardOutput())
function Get-IeHostChannel { $script:pipe }
function Get-IeScheduleBinding { [pscustomobject]@{automation_id='offline-ie';timing='InvocationWindow'} }
# No business manager is ever called in this child. Model the boundary after
# a confirmed receipt as well as the boundary before acceptance.
$script:receipts=0
$script:starts=0
$script:item=[pscustomobject]@{
    message_id='fixture';dispatch_id='fixture';payload_hash='test'
    receipt=[pscustomobject]@{test='synthetic'};state='Queued';events=@()
}
function Test-PrPickupParent { $true }
function Test-LtAcceptedNotification { $true }
function Test-IeWorkBoundary { } # Real guard transitions run in the parent fixture.
function Invoke-IeManager($Action,$Arguments) {
    switch -CaseSensitive ($Action) {
        'AcceptPickup' {
            if (++$script:receipts -ne 1 -or $script:item.state -cne 'Queued') { throw 'Duplicate receipt' }
            $script:item.state='Accepted'
            return [pscustomobject]@{
                state='Accepted';business_action_performed=$false;receipt=$script:item.receipt
                version=Get-LtVersion $script:item
            }
        }
        'Get' { return $script:item.PSObject.Copy() }
        'StartProcessing' {
            if (++$script:starts -ne 1 -or $script:item.state -cne 'Accepted') { throw 'Unexpected processing' }
            $script:item.state='Processing'
            $script:item.events=@([pscustomobject]@{event='ProcessingStarted'})
            return $script:item
        }
        default { throw 'Unexpected manager call' }
    }
}
$stage=0
try {
    $origin=Get-IeTurnOrigin
    if ($origin.mode -cne $Mode -or ($Mode -ceq 'Scheduled' -and $origin.invoked.Millisecond -ne 8)) {
        throw 'Incorrect origin'
    }
    $stage=1
    Assert-IeCurrentOrigin $origin
    $stage=2
    $selection=[pscustomobject]@{
        kind='Queued';binding=@{MessageId='fixture';DispatchId='fixture';ExpectedHash='test'}
    }
    # Test the individual manager transitions and the intervening live
    # boundary. The parent integration enforces separate command identities.
    $received=Start-IeReviewedItem $selection $origin
    if ($received.state -cne 'Accepted' -or $script:starts) { throw 'Receipt must stop before processing' }
    $selection.kind='Accepted'
    $selection | Add-Member -NotePropertyName record -NotePropertyValue $received
    $result=Start-IeReviewedItem $selection $origin
    $stage=3
    Assert-IeCurrentOrigin $origin
    if ($result.state -cne 'Processing' -or $script:receipts -ne 1 -or $script:starts -ne 1) {
        throw 'Missing transition'
    }
    exit 0
} catch {
    if ($_.Exception.Message -notlike 'Unverified Invoice Entry turn*' -or
        !$script:pipe.closed -or $null -ne (Read-IeDesktopTurn)) { throw }
    # Distinct fixture exit codes attest the exact boundary that stopped.
    if ($stage -eq 0 -and !$script:receipts -and !$script:starts) { exit 10 }
    if ($stage -eq 1 -and !$script:receipts -and !$script:starts) { exit 11 }
    if ($stage -eq 2 -and !$script:receipts -and !$script:starts) { exit 12 }
    if ($stage -eq 2 -and $script:receipts -eq 1 -and !$script:starts -and $script:item.state -ceq 'Accepted') { exit 13 }
    if ($stage -eq 3 -and $script:receipts -eq 1 -and $script:starts -eq 1) { exit 14 }
    throw 'Unexpected transition'
} finally { Close-IeCommandChannel $script:pipe }
