# Frozen synthetic data only. Every callback is mocked, including Open.
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
foreach ($name in 'DesktopProject','RecipientReadiness','RecipientObserver','DesktopMetadata','DispatchReadiness') {
    . (Join-Path $PSScriptRoot "..\release\$name.ps1")
}
function Get-PrConflictReason { 'Eligible' }
$fixturePin = [pscustomobject]@{
    machine=$env:COMPUTERNAME; task_id='11111111-1111-4111-8111-111111111111'
    project_room='Fixture'; project_id='22222222-2222-4222-8222-222222222222'; workspace='C:\Fixture'
}
$sampleRecord = [pscustomobject]@{destination=$fixturePin}
$sampleSession = 'desktop-fixture'
function Test-MetadataCase([string]$Case) {
    $mockState=@{seen=@{}; opens=0; lists=0; pages=0; valid=$true; previousMs=5000; tree='thread-tree-a'; stamp=1720000000L}
    $wireFixture = {
        param($req,$remaining,$sessionKey)
        $argsIn=$req.params
        if ($remaining -le 0 -or $remaining -gt 5000 -or $sessionKey -cne $sampleSession -or
            $mockState.seen.ContainsKey($req.id)) { $mockState.valid=$false }
        $mockState.seen[$req.id]=$true
        $runtimeState = if ($Case -eq 'unloaded' -and !$mockState.opens) { 'notLoaded' } else { 'idle' }
        $replyFixture = [pscustomobject]@{id=$req.id; session_id=$sessionKey; result=$null}
        switch -CaseSensitive ($req.method) {
            'thread/list' {
                $mockState.lists++
                if ($argsIn.Count -ne 4 -or $argsIn.archived -isnot [bool] -or $argsIn.archived -or
                    $argsIn.includedThreadIds -isnot [array] -or $argsIn.includedThreadIds.Count -ne 1 -or
                    $argsIn.includedThreadIds[0] -cne $fixturePin.task_id -or $argsIn.projectId -cne $fixturePin.project_id -or
                    $argsIn.limit -ne 2) { $mockState.valid=$false }
                $mockRow = [pscustomobject]@{
                    id=$fixturePin.task_id; cwd=$fixturePin.workspace; projectId=$fixturePin.project_id
                    sessionId=$mockState.tree; status=[pscustomobject]@{type=$runtimeState}
                }
                $replyFixture.result=[pscustomobject]@{data=@($mockRow); nextCursor=$null}
                switch ($Case) {
                    'wrongRoom' { $mockRow.id='wrong' }
                    'missingProject' { $mockRow.PSObject.Properties.Remove('projectId') }
                    'wrongProject' { $mockRow.projectId='wrong' }
                    'wrongCwd' { $mockRow.cwd='C:\Elsewhere' }
                    'missingTree' { $mockRow.sessionId=$null }
                    'archived' { $mockRow | Add-Member archived $true }
                    'active' { $mockRow.status.type='active' }
                    'unknown' { $mockRow.status.type='unknown' }
                    'listCursor' { $replyFixture.result.nextCursor='next' }
                    'missing' { $replyFixture.result.data=@() }
                    'ambiguous' { $replyFixture.result.data=@($mockRow,$mockRow) }
                    'wrongReplyId' { $replyFixture.id='wrong' }
                    'wrongSession' { $replyFixture.session_id='wrong' }
                    'missingEnvelope' { return }
                    'duplicateReply' { $replyFixture }
                    'error' { $replyFixture | Add-Member error 'sensitive' }
                    'request' { $replyFixture | Add-Member method 'other' }
                    'late' { Start-Sleep -Milliseconds 30 }
                    'denied' { throw 'sensitive' }
                    'treeDrift' { if ($mockState.lists -eq 2) { $mockRow.sessionId='thread-tree-b' } }
                    'stateDrift' { $mockRow.status.type='notLoaded' }
                }
            }
            'thread/turns/list' {
                $mockState.pages++
                if ($argsIn.Count -ne 5 -or $argsIn.threadId -cne $fixturePin.task_id -or
                    $argsIn.sortDirection -cne 'asc' -or $argsIn.itemsView -cne 'notLoaded' -or $argsIn.limit -ne 100 -or
                    ($null -ne $argsIn.cursor -and $argsIn.cursor -cne 'next')) { $mockState.valid=$false }
                $firstPage=$null -eq $argsIn.cursor
                $one = [pscustomobject]@{id='33333333-3333-4333-8333-333333333333';status='completed'
                    items=@(); itemsView='notLoaded'; completedAt=$mockState.stamp}
                $two = [pscustomobject]@{id='44444444-4444-4444-8444-444444444444';status='failed'
                    items=@(); itemsView='notLoaded'; completedAt=$null}
                $three = [pscustomobject]@{id='55555555-5555-4555-8555-555555555555';status='interrupted'
                    items=@(); itemsView='notLoaded'}
                $replyFixture.result=if ($firstPage) { [pscustomobject]@{data=@($one,$two); nextCursor='next'} }
                    else { [pscustomobject]@{data=@($three); nextCursor=$null} }
                switch ($Case) {
                    'empty' { $replyFixture.result=[pscustomobject]@{data=@(); nextCursor=$null} }
                    'wrongPageSession' { if (!$firstPage) { $replyFixture.session_id='other' } }
                    'missingNextCursor' { $replyFixture.result.PSObject.Properties.Remove('nextCursor') }
                    'repeatedCursor' { $replyFixture.result.nextCursor='next' }
                    'blankCursor' { $replyFixture.result.nextCursor='' }
                    'emptyPage' { $replyFixture.result.data=@() }
                    'emptySecondPage' { if (!$firstPage) { $replyFixture.result.data=@() } }
                    'wrongData' { $replyFixture.result.data='other' }
                    'oversizePage' { $replyFixture.result.data=@($one)*101 }
                    'partial' { if (!$firstPage) { throw 'sensitive' } }
                    'duplicate' { $three.id=$one.id }
                    'invalidId' { $one.id='wrong' }
                    'unknownStatus' { $one.status='unknown' }
                    'inProgress' { $three.status='inProgress' }
                    'invalidTime' { $one.completedAt='1720000000' }
                    'unexpectedItems' { $three.items=@('sensitive') }
                    'missingItems' { $one.PSObject.Properties.Remove('items') }
                    'loadedView' { $two.itemsView='loaded' }
                }
            }
            'thread/read' {
                if ($argsIn.includeTurns -or $argsIn.threadId -cne $fixturePin.task_id) { $mockState.valid=$false }
                $replyFixture.result=[pscustomobject]@{thread=[pscustomobject]@{id=$fixturePin.task_id;cwd=$fixturePin.workspace;status=[pscustomobject]@{type=$runtimeState}}}
            }
            'thread/queue/list' {
                if ($argsIn.limit -ne 1 -or $argsIn.threadId -cne $fixturePin.task_id) { $mockState.valid=$false }
                $replyFixture.result=[pscustomobject]@{data=@();nextCursor=$null}
            }
            default { $mockState.valid=$false; throw 'unexpected method' }
        }
        $replyFixture
    }
    if ($Case -in 'idle','unloaded','treeDrift','stateDrift') {
        $context = New-PrDesktopContext -SessionId $sampleSession -Pins @($fixturePin) -Exchange $wireFixture -Open {
            param($target)
            if ($target.task_id -cne $fixturePin.task_id) { $mockState.valid=$false }
            $mockState.opens++
            $true
        }
        $tickFixture=@{opened=@{};deferred=@{}}
        $verdict = Get-PrDispatchReadiness Eligible $sampleRecord @{} $tickFixture $context {355000}
        if ($Case -in 'treeDrift','stateDrift') {
            if ($verdict -ceq 'Eligible' -or $tickFixture.proofs.Count -or $mockState.opens) { throw "$Case drift passed" }
        } else {
            if ($verdict -cne 'Eligible' -or $mockState.opens -ne [int]($Case -eq 'unloaded')) { throw "$Case failed $verdict" }
            $expected = $tickFixture.proofs[$fixturePin.task_id]
            $verdict = Get-PrDispatchReadiness Eligible $sampleRecord $null @{} $context {50000} -BeforeSubmission -ExpectedProof $expected
            if ($verdict -cne 'Eligible') { throw "$Case adapter failed $verdict" }
            if ($Case -eq 'idle') { $mockState.tree='different' } else { $mockState.stamp++ }
            $verdict = Get-PrDispatchReadiness Eligible $sampleRecord $null @{} $context {50000} -BeforeSubmission -ExpectedProof $expected
            if ($verdict -cne 'ReadinessProofChanged') { throw "$Case stale proof accepted" }
        }
    } else {
        $limitMs = if ($Case -eq 'late') { 12 } else { 5000 }
        $unexpected=$false
        try {
            $summary = Get-PrDesktopMetadata -Destination $fixturePin -SessionId $sampleSession -Exchange $wireFixture -TimeoutMilliseconds $limitMs
        } catch {
            $expectedError = if ($Case -ceq 'active') { 'RecipientBusy' } else { 'DesktopMetadataUnavailable' }
            if ($_.Exception.Message -cne $expectedError) { throw }
            $unexpected=$true
        }
        if ($Case -in 'empty','history') {
            if ($unexpected -or $summary.history_sha256 -cnotmatch '^[0-9a-f]{64}\z' -or !$summary.history_complete -or
                $summary.session_id -cne $sampleSession -or $summary.active_turns -or $summary.archived -or
                ($summary | ConvertTo-Json -Compress) -match 'sensitive|thread-tree|completedAt|itemsView') { throw "$Case invalid summary" }
            if ($Case -eq 'empty') {
                if ($summary.total_turns -or $summary.completed_turns -or $null -ne $summary.latest_turn_id) { throw 'Empty' }
            } elseif ($summary.total_turns -ne 3 -or $summary.completed_turns -ne 1 -or
                $summary.latest_turn_id -cne '55555555-5555-4555-8555-555555555555' -or $mockState.pages -ne 2) { throw 'History' }
        } elseif (!$unexpected) { throw "$Case was accepted" }
    }
    if (!$mockState.valid) { throw "$Case request contract" }
    $script:passed++
}
$passed=0
foreach ($scenario in 'history','empty','idle','unloaded','treeDrift','stateDrift','wrongRoom','missingProject','wrongProject',
    'wrongCwd','missingTree','archived','active','unknown','listCursor','missing','ambiguous','wrongReplyId','wrongSession',
    'missingEnvelope','duplicateReply','error','request','late','denied','wrongPageSession','missingNextCursor','repeatedCursor',
    'blankCursor','emptyPage','emptySecondPage','wrongData','oversizePage','partial','duplicate','invalidId','unknownStatus',
    'inProgress','invalidTime','unexpectedItems','missingItems','loadedView') { Test-MetadataCase $scenario }
if ($null -ne (Get-PrBoundDesktop)) { throw 'Review build must remain unbound' }
"PASS $passed offline Desktop metadata cases"
