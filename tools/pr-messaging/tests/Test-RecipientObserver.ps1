# Synthetic offline callbacks only. No Desktop, filesystem, queue or CLI operations.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\release\DesktopProject.ps1')
. (Join-Path $PSScriptRoot '..\release\RecipientObserver.ps1')
. (Join-Path $PSScriptRoot '..\release\RecipientReadiness.ps1')
$targetPin = [pscustomobject]@{
    machine=$env:COMPUTERNAME; task_id='11111111-1111-4111-8111-111111111111'
    project_room='Fixture'; project_id='22222222-2222-4222-8222-222222222222'; workspace='C:\Fixture'
}
function Test-ObservationCase([string]$Scenario,[string]$Expected='ObservationUnavailable') {
    $mock = @{
        calls=[Collections.Generic.List[string]]::new(); ids=@{}; opens=0; reads=0; checks=0
        previous=10000; methodsOk=$true
    }
    $verifyFixture = {
        param($id,$remainingMs,$session)
        if ($id -cne $targetPin.task_id -or $session -cne 'fixture-session' -or $remainingMs -le 0 -or
            ($mock.checks % 2 -eq 1 -and $remainingMs -gt $mock.previous)) { $mock.methodsOk=$false }
        $mock.previous=$remainingMs
        $mock.calls.Add('metadata')
        $mock.checks++
        $metadata = [pscustomobject]@{
            session_id=$session; machine=$targetPin.machine; task_id=$id; project_room=$targetPin.project_room
            project_id=$targetPin.project_id; workspace=$targetPin.workspace
            archived=$false; active_turns=0; total_turns=3; completed_turns=2
            latest_turn_id='33333333-3333-4333-8333-333333333333'
            history_sha256='a'*64; history_complete=$true
        }
        switch ($Scenario) {
            'lostSession' { if ($mock.checks -eq 2) { $metadata.session_id='other' } }
            'otherMachine' { $metadata.machine='OTHER' }
            'otherRoom' { $metadata.project_room='OTHER' }
            'otherProject' { $metadata.project_id='OTHER' }
            'archived' { $metadata.archived=$true }
            'archiveUnknown' { $metadata.PSObject.Properties.Remove('archived') }
            'busy' { $metadata.active_turns=1 }
            'incompleteHistory' { $metadata.history_complete=$false }
            'changedHistory' { if ($mock.checks -eq 2) { $metadata.history_sha256='b'*64 } }
            'changedOutside' { if ($mock.checks -gt 2) { $metadata.completed_turns=3 } }
            'expired' { Start-Sleep -Milliseconds 25 }
        }
        $metadata
    }
    $exchangeFixture = {
        param($req,$remainingMs,$session)
        if ($session -cne 'fixture-session' -or $remainingMs -le 0 -or $remainingMs -gt $mock.previous -or
            $mock.ids.ContainsKey($req.id) -or $req.params.threadId -cne $targetPin.task_id -or
            $req.Count -ne 3 -or $req.params.Count -ne 2) { $mock.methodsOk=$false }
        $mock.previous=$remainingMs
        $mock.ids[$req.id]=$true
        $mock.calls.Add($req.method)
        $answer = [pscustomobject]@{session_id=$session; id=$req.id; result=$null}
        if ($req.method -ceq 'thread/read') {
            if ($req.params.includeTurns -isnot [bool] -or $req.params.includeTurns) { $mock.methodsOk=$false }
            $mock.reads++
            $roomThread = [pscustomobject]@{id=$targetPin.task_id; cwd=$targetPin.workspace; status=[pscustomobject]@{type='idle'}}
            switch ($Scenario) {
                'needsOpen' { if (!$mock.opens) { $roomThread.status.type='notLoaded' } }
                'pendingUnloaded' { $roomThread.status.type='notLoaded' }
                'badId' { $answer.id='wrong' }
                'badThread' { $roomThread.id='wrong' }
                'otherPath' { $roomThread.cwd='C:\Other' }
                'rpcArchived' { $roomThread | Add-Member archived $true }
                'rpcProject' { $roomThread | Add-Member projectId 'other' }
                'active' { $roomThread.status.type='active' }
                'activeAfter' { if ($mock.reads -eq 2) { $roomThread.status.type='active' } }
                'runtimeChanged' { if ($mock.reads -eq 2) { $roomThread.status.type='notLoaded' } }
                'unknown' { $roomThread.status.type='unknown' }
                'missing' { return }
                'serverRequest' { $answer | Add-Member method 'fixture' }
                'failedSession' { $answer.session_id='other' }
            }
            $answer.result=[pscustomobject]@{thread=$roomThread}
        } elseif ($req.method -ceq 'thread/queue/list') {
            if ($req.params.limit -ne 1) { $mock.methodsOk=$false }
            $answer.result=[pscustomobject]@{data=@(); nextCursor=$null}
            switch ($Scenario) {
                'pending' { $answer.result.data=@('private-content') }
                'pendingUnloaded' { $answer.result.data=@('private-content') }
                'cursor' { $answer.result.nextCursor='private-content' }
                'missingCursor' { $answer.result.PSObject.Properties.Remove('nextCursor') }
                'missingData' { $answer.result.PSObject.Properties.Remove('data') }
                'badData' { $answer.result.data='private-content' }
                'rpcError' { $answer | Add-Member error 'private-content' }
                'denied' { throw 'private-content' }
                'duplicate' { $answer }
            }
        } else { $mock.methodsOk=$false; throw 'Unexpected protocol call' }
        $answer
    }
    $observeFixture = {
        param($d)
        $deadline = if ($Scenario -eq 'expired') { 10 } else { 5000 }
        Get-PrRecipientObservation -Destination $d -SessionId 'fixture-session' -VerifyRoom $verifyFixture -Exchange $exchangeFixture -TimeoutMilliseconds $deadline
    }
    $outcome = Invoke-PrRecipientReadiness -Destination $targetPin -Observe $observeFixture -Opened @{} -Open {
        param($d)
        if ($d.task_id -cne $targetPin.task_id) { $mock.methodsOk=$false }
        $mock.opens++
        $true
    } -RemainingMilliseconds { 300000 } -ReserveMilliseconds 200000
    $expectedOpens = if ($Scenario -eq 'needsOpen') { 1 } else { 0 }
    $expectedStatus = if ($Expected -ceq 'VerifiedIdle') { 'Ready' } else { 'Deferred' }
    if ($outcome -is [array] -or !$mock.methodsOk -or $outcome.reason -cne $Expected -or
        $outcome.status -cne $expectedStatus -or $mock.opens -ne $expectedOpens -or
        ($outcome | ConvertTo-Json -Compress) -match 'private-content') {
        throw "$Scenario failed with $($outcome.reason), $($mock.opens) opens, methods $($mock.calls -join ',')"
    }
    if ($Expected -ceq 'VerifiedIdle') {
        $sequence = 'metadata,thread/read,thread/queue/list,thread/read,metadata'
        if (($mock.calls -join ',') -cne ((@($sequence) * (2 + $expectedOpens)) -join ',')) { throw 'Sequence' }
    }
    if ($Scenario -in 'active','badId','otherPath','badThread','failedSession','expired' -and
        $mock.calls.Contains('thread/queue/list')) { throw 'Unexpected queue read' }
    $script:cases++
}
$cases=0
Test-ObservationCase 'idle' 'VerifiedIdle'
Test-ObservationCase 'needsOpen' 'VerifiedIdle'
Test-ObservationCase 'changedOutside' 'HistoryChanged'
foreach ($caseName in 'pending','pendingUnloaded','cursor') { Test-ObservationCase $caseName 'PendingOrUnknown' }
foreach ($caseName in 'busy','active','activeAfter') { Test-ObservationCase $caseName 'Busy' }
foreach ($caseName in 'lostSession','otherMachine','otherRoom','otherProject','archived','archiveUnknown','incompleteHistory',
    'changedHistory','expired','badId','badThread','otherPath','rpcArchived','rpcProject','runtimeChanged',
    'unknown','missing','serverRequest','failedSession','missingCursor','missingData','badData','rpcError','denied','duplicate') {
    Test-ObservationCase $caseName
}
"PASS $cases offline observer and readiness cases"
