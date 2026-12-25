# Loaded only by the new action. No approval is embedded in the review build.
function Assert-PrSeptemberAuthority($Pair,$Decision,$Directory,$BackupDirectory) {
    # Deployment must bind each separately approved decision to its exact pair.
    # No caller-controlled path, decision hash or fixture flag can enable this build.
    $approved=@{}
    if (!$Pair -or !$approved.ContainsKey($Pair.Id) -or $Decision -cnotmatch '^[a-f0-9]{64}$' -or
        $approved[$Pair.Id] -cne $Decision) { throw 'SeptemberDeploymentUnapproved' }
    if ($Directory -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$\records' -or
        $BackupDirectory -cne 'C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging\SeptemberRetirement' -or
        $PSScriptRoot -cne 'C:\Codex\Wiki Files\tools\pr-messaging' -or
        $PSVersionTable.PSVersion -lt [version]'7.5' -or ![Environment]::Is64BitProcess -or
        $ActorProjectRoom -cne 'PR Messaging Dispatcher' -or $ActorTaskId -cne '01a09d84-a309-7591-a790-e770fcb53dee' -or
        $env:CODEX_THREAD_ID -cne $ActorTaskId -or $ExpectedHash -cne $Pair.Payload -or
        $ExpectedRecordVersion -cne $Pair.Before -or $MessageId -cne $Pair.Id) { throw 'SeptemberAuthorityMismatch' }
}

function Get-PrSeptemberLocalProof($Pair) {
    # Throws on identity, task, release, holds, journal, last CLI result, marker
    # snapshot or client drift. The outer read locks span all three checks.
    $e=Get-PrRecipientEvidence -DispatcherReview
    if (!$e.Digest -or $e.BlockingMessageIds -contains $Pair.Id -or $e.BlockingMessageIds -contains $Pair.Dispatch) {
        throw 'SeptemberLocalBlock'
    }
    $state='C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging\low-token\production'
    $journal=Get-Content -LiteralPath "$state\journal.json" -Raw -Encoding utf8 -ErrorAction Stop
    $markers=@(Get-ChildItem -LiteralPath "$state\submissions" -Force -ErrorAction Stop)
    if ($markers.Count -ne 36) { throw 'SeptemberMarkerInventory' }
    $hits=0
    foreach ($f in $markers) {
        Assert-PrSeptemberPath $f.FullName
        if ($f.PSIsContainer) { throw 'SeptemberMarkerDirectory' }
        if ($f.Name -like "*$($Pair.Dispatch)*" -or
            (Get-Content -LiteralPath $f.FullName -Raw -Encoding utf8 -ErrorAction Stop) -like "*$($Pair.Dispatch)*") { $hits++ }
    }
    return @{Digest=$e.Digest;OriginalId=$Pair.Id;TaskDisabled=$true;RunningInstances=0
        JournalMatches=[int]($journal -like "*$($Pair.Dispatch)*");MarkerMatches=$hits}
}

function Invoke-PrSeptemberRetirement {
    $pair=Get-PrSeptemberPair $MessageId
    $directory='\\WES-VIDEOEDITOR\BYH-PRMessaging$\records'
    $backup='C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging\SeptemberRetirement'
    Assert-PrSeptemberAuthority $pair $AuthorizationReference $directory $backup
    if ($QueuePath -cne '\\WES-VIDEOEDITOR\BYH-PRMessaging$' -or $Mode -cne 'Live') { throw 'SeptemberQueueMismatch' }
    $null=Get-PrSeptemberLocalProof $pair
    Assert-PrEvidencePath $backup @{}
    Assert-PrSeptemberPath $QueuePath
    Assert-PrSeptemberPath $directory
    Assert-PrSeptemberPath (Join-Path $QueuePath '.queue.lock')
    $locks=Open-PrEvidenceLock 'C:\Users\OfficeAssistLogin\AppData\Local\BuyYourHome\PRMessaging\low-token' @{}
    try {
        Invoke-WithQueueLock {
            Publish-PrSeptemberPair $directory $backup $pair $AuthorizationReference
        }
    } finally { $locks.Dispose() }
}
