. "$PSScriptRoot\RoomValidation.ps1"
# Pure review of one WVE -> WESSTUDIO validation. Load low-token\Common.ps1 first.
# No scheduling, owner change, file access or transport. The caller must supply the
# complete inventory and a separately approved ID and immutable payload digest.
function Get-StudioValidationScope {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Config,
        [Parameter(Mandatory)]$Client,
        [Parameter(Mandatory)]$Manifests,
        [Parameter(Mandatory)]$Records,
        [Parameter(Mandatory)][AllowEmptyCollection()]$JournalEntries,
        [Parameter(Mandatory)][string]$MessageId,
        [Parameter(Mandatory)][string]$PayloadHash
    )

    $jean = '019e8e54-f8c3-7233-88dd-e1dffd79c9a6'
    $dispatcher = '01a06337-1b59-7dc2-9586-6660eb7b5da7'
    $sender = '01a05d0c-8031-7d92-9474-ab2330008ddb'
    if ($Config.release -cne '0.4.13' -or $Config.adapter_kind -cne 'CodexQueue' -or
        $Config.owner -cne 'low-token-wesstudio' -or $Records -isnot [array] -or
        $Config.generation -cne '0.4.0' -or $Config.destinations -isnot [array] -or
        $Config.destinations.Count -ne 4 -or $JournalEntries -isnot [array]) {
        throw 'Expected the selected four-pin WESSTUDIO baseline and complete journal'
    }
    $existing = @{
        'Bathroom Fixtures'='01a0432b-d780-7b01-aed3-e0af40daa663'
        'Codex Environment'='019f84d0-78d4-7013-8c07-42c01f961be1'
        'Create PR'='019fdc5e-a1da-7e10-b388-a3be3830ac89'
        'Smart House'='01a14585-ffe6-7850-8db1-efcdd58e7071'
    }
    foreach ($room in $existing.Keys) {
        $pin = [pscustomobject]@{ project_room=$room; task_id=$existing[$room]; machine='WESSTUDIO' }
        if (!(Test-LtPinnedDestination $Config $pin)) { throw "Unexpected original pin for $room" }
    }
    # This is Jean's first worker enrollment. WESSTUDIO verified zero historical
    # rows for this exact task, including closed rows. Keep that local baseline.
    if (@($JournalEntries | Where-Object destination_task_id -EQ $jean).Count) {
        throw 'Unexpected Jean journal history'
    }

    $source = [pscustomobject]@{ project_room='PR Messaging Dispatcher'; task_id=$sender; machine='WES-VIDEOEDITOR' }
    $destination = [pscustomobject]@{ project_room='Jean Wright'; task_id=$jean; machine='WESSTUDIO' }
    $scope = Get-PrValidationScope -Source $source -Destination $destination -DispatcherTaskId $dispatcher `
        -Client $Client -Manifests $Manifests -Records $Records -JournalEntries $JournalEntries -MessageId $MessageId -PayloadHash $PayloadHash

    # The shared check cannot grant an enrollment. Keep the installer's explicit room allowlist.
    $enrollment = New-LtValidationEnrollmentConfig $Config $Client $Manifests $scope.Candidate 'WESSTUDIO' $dispatcher 'Jean Wright' $jean $MessageId $PayloadHash
    if ($enrollment.already_enrolled) { throw 'Jean already enrolled' }
    # Match the installer's append-only order without modifying the supplied config.
    $addition = @($enrollment.config.destinations | Where-Object task_id -CEQ $jean)
    if ($addition.Count -ne 1) { throw 'Expected one proposed Jean pin' }
    $original = $enrollment.config.destinations
    $enrollment.config.destinations = @(foreach ($pin in $Config.destinations) {
        $original | Where-Object task_id -CEQ $pin.task_id
    }) + $addition
    $scope | Add-Member -NotePropertyName Enrollment -NotePropertyValue $enrollment
    $scope
}
