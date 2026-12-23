# Phase 6W confirmed the central result. Preserve the original local submission
# and report its first four file fingerprints without closing the private journal.
function Assert-CompletedPilotFiles([string]$Base){
    $ErrorActionPreference='Stop'
    if($Base -cnotmatch '^[A-Za-z]:\\'){throw 'Local evidence root required'}
    Assert-ProfileTrust $Base
    $prod="$Base\production"
    $pilot="$Base\pilot-1e70318f"
    $state="$pilot\state"
    $attempt='lt-cdab66b6081b4884a3d69a3598b00b6d'
    $id='test-em-invoice-1e70318f5f2645c481c8f7688759a4b9'
    $reference='01a29674-7d01-7b30-b051-38b93d908701'
    $decision=@{
        id=$id
        payload='905de7a342fd6ff2519427770491c19d7218134a0eaeba3f78f515735fe7e8c9'
        path='C:\Program Files\WindowsApps\OpenAI.Codex_26.1215.5372.0_x64__2p2nqsd0c76g0\app\resources\codex.exe'
    }
    $paths=[ordered]@{
        journal="$state\journal.json"
        marker=(Get-LtSubmissionMarkerPath $state $id $attempt)
        cli="$state\cli-$attempt.json"
        health="$state\health.json"
    }
    $hashes=[ordered]@{}
    foreach($key in $paths.Keys){
        Assert-ProfileTrust $paths[$key]
        $hashes[$key]=(Get-FileHash -LiteralPath $paths[$key]).Hash
    }
    $pins=@{
        "$prod\journal.json"='3DC529495B27595C8328BA3011A465504F90F079E77E083464EC8EA6C7F69B5A'
        "$pilot\low-token\holds.json"='62D75169B867BFD6D5C61B9E8F209FDE972D7B5A6C47EA692F75D2E9CBAF3FEA'
        "$state\last-cli-result.json"='A493944376205884CD3BCC7B254C123ACCF31A4896DFCCF35CEBFDCD98600D2E'
    }
    foreach($path in $pins.Keys){
        Assert-ProfileTrust $path
        if((Get-FileHash -LiteralPath $path).Hash -cne $pins[$path]){throw "Phase 6V baseline drift $path"}
    }

    # The 36 original markers are covered by the separate production snapshot.
    # Only the one successful pilot may have added a marker and per-attempt result.
    Assert-ProfileTrust "$prod\submissions"
    $markers=@(Get-ChildItem -LiteralPath "$state\submissions" -Force)
    $results=@(Get-ChildItem -LiteralPath $state -Filter 'cli-*.json' -Force)
    if($results.Count -ne 1 -or $results[0].FullName -cne $paths.cli -or $markers.Count -ne 37 -or
       $paths.marker -cnotin $markers.FullName){throw 'Phase 6V submission inventory drift'}
    foreach($marker in $markers){
        if($marker.PSIsContainer -or $marker.Attributes -band 1024){throw 'Unexpected Phase 6V marker'}
        if($marker.FullName -ceq $paths.marker){continue}
        $original=Join-Path "$prod\submissions" $marker.Name
        Assert-PlainPath $original
        if((Get-FileHash -LiteralPath $marker.FullName).Hash -cne (Get-FileHash -LiteralPath $original).Hash){
            throw 'Phase 6V copied marker drift'
        }
    }

    $originalJournal=Read-LtJson "$prod\journal.json"
    $journal=Read-LtJson $paths.journal
    $held=@(foreach($e in $originalJournal.entries){if($e.phase -cne 'closed'){$e}})
    $copies=@(foreach($e in $journal.entries){if($e.phase -cne 'closed' -and $e.attempt_id -cne $attempt){$e}})
    if($held.Count -ne 2 -or $copies.Count -ne 2 -or (Get-LtVersion $copies) -cne (Get-LtVersion $held) -or
       $journal.entries.Count -ne ($originalJournal.entries.Count+1)){throw 'Phase 6V held journal drift'}
    $matchesById=@(foreach($e in $journal.entries){
        if($e.message_id -ieq $id -or $e.attempt_id -ieq $attempt -or
           ($e.PSObject.Properties['dispatch_id'] -and $e.dispatch_id -ieq $id)){$e}
    })
    if($matchesById.Count -ne 1){throw 'Missing or duplicate Phase 6V entry'}
    $entry=$matchesById[0]
    $ev=$entry.submission_evidence
    if($entry.message_id -cne $id -or $entry.dispatch_id -cne $id -or $entry.attempt_id -cne $attempt -or
       $ev.queue_message_id -cne $reference -or $ev.queue_acknowledged -isnot [bool] -or !$ev.queue_acknowledged -or
       $ev.submission_marker_present -isnot [bool] -or !$ev.submission_marker_present -or
       $ev.timed_out -isnot [bool] -or $ev.timed_out -or $ev.exit_code -ne 0){throw 'Phase 6V submission drift'}
    Assert-SubmissionFiles @{state_directory=$state} $entry $decision
    $health=Read-LtJson $paths.health
    if($health.status -cne 'TickComplete' -or $health.claim_attempts -ne 1 -or $health.claims -ne 1 -or
       $health.adapter_attempts -ne 1 -or $health.submissions -ne 1 -or $health.model_requests -ne 0){
        throw 'Phase 6V worker evidence drift'
    }
    foreach($key in $paths.Keys){
        if((Get-FileHash -LiteralPath $paths[$key]).Hash -cne $hashes[$key]){throw "Phase 6V evidence changed $key"}
    }
    [pscustomobject]$hashes
}
