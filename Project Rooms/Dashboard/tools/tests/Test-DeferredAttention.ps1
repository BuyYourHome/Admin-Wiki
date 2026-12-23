# Exercise the Dashboard's regular attention endpoint with an isolated local fixture.
$ErrorActionPreference = 'Stop'
$tools = Split-Path -Parent $PSScriptRoot
$repo = (Resolve-Path -LiteralPath (Join-Path $tools '..\..\..')).Path
$manager = Join-Path $repo 'tools\pr-messaging\Manage-ProjectRoomMessage.ps1'
Import-Module (Join-Path $repo 'tools\pr-messaging\ProjectRoomDeferrals.psm1') -Force
$tempRoot = (Resolve-Path -LiteralPath ([IO.Path]::GetTempPath())).Path.TrimEnd('\')
$fixture = Join-Path $tempRoot "byh-attention-test-$([guid]::NewGuid().ToString('N'))"
$originalThread = $env:CODEX_THREAD_ID
function Read-Attention {
    & (Join-Path $tools 'Get-TransactionAttention.ps1') -RepositoryRoot $repo -QueuePath $fixture | ConvertFrom-Json
}
try {
    $env:CODEX_THREAD_ID = [guid]::NewGuid().ToString()
    $room = 'Fixture Outside Transaction List'
    $rejected = $false
    try { Read-Attention | Out-Null } catch { $rejected = $_.Exception.Message -eq 'Project Room attention records are unavailable.' }
    if (!$rejected) { throw 'Missing snapshot must not look empty.' }
    & $manager -Action Initialize -QueuePath $fixture | Out-Null
    $empty = Read-Attention
    if ($empty.deferrals.status -cne 'available' -or $empty.deferrals.total -ne 0) { throw 'Empty snapshot' }
    $send = @{
        Action='Send'; QueuePath=$fixture; SpoolPath=(Join-Path $fixture 'spool')
        MessageId='private-id-test'; DispatchId='private-dispatch'; MessageType='request'
        SourceProjectRoom='Offline Fixture'; SourceTaskId='fixture-origin'
        DestinationProjectRoom=$room; DestinationTaskId=$env:CODEX_THREAD_ID; DestinationMachine=$env:COMPUTERNAME
        AuthorizationJson='{"authorized_by":"fixture","instruction":"offline only"}'
        ReferencesJson='[{"outlook_link":"private-link"}]'; PayloadJson='{"memo":"private-memo"}'
    }
    $source = & $manager @send | ConvertFrom-Json
    $owner = @{QueuePath=$fixture; ActorProjectRoom=$room; ActorTaskId=$env:CODEX_THREAD_ID; MessageId=$source.message_id}
    & $manager @owner -Action Accept | Out-Null
    $work = @{QueuePath=$fixture; ProjectRoom=$room; MessageId=$source.message_id; ExpectedHash=$source.payload_hash}
    $mark = Set-PrWorkDeferral @work -Reason Dependency
    $file = Join-Path $fixture 'records\private-id-test.json'
    $before = (Get-FileHash -LiteralPath $file).Hash
    $page = Read-Attention
    if ($page.counts.total -ne 0 -or $page.deferrals.status -cne 'available' -or $page.deferrals.total -ne 1 -or
        $page.deferrals.items[0].room -cne $room -or $page.deferrals.items[0].reason -ne 'Waiting for related work') {
        throw 'Missing cross-room deferral or incorrect decision count'
    }
    if (($page | ConvertTo-Json -Depth 10) -match 'private-|[a-f0-9]{32}|resume_token|payload_hash') { throw 'Private evidence leaked' }
    if ($before -cne (Get-FileHash -LiteralPath $file).Hash) { throw 'Dashboard changed record' }
    Set-PrWorkDeferral @work -ResolvedToken $mark.resume_token -EvidenceReviewed | Out-Null
    if ((Read-Attention).deferrals.total -ne 0) { throw 'Resolved deferral still shown' }
    & $manager @owner -Action Complete -ResultJson '{"synthetic_test":true}' | Out-Null
    if ((Read-Attention).deferrals.total -ne 0) { throw 'Completed record shown' }
    'PASS missing and empty snapshots, cross-room reminder, separate decision count, privacy, read-only view and resolution'
} finally {
    $env:CODEX_THREAD_ID = $originalThread
    if (Test-Path -LiteralPath $fixture) {
        $scratch = Get-Item -LiteralPath $fixture -Force
        if ($scratch.Parent.FullName -eq $tempRoot -and $scratch.Name -cmatch '^byh-attention-test-[0-9a-f]{32}$' -and
            !($scratch.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            Remove-Item -LiteralPath $scratch.FullName -Recurse -Force
        }
    }
}
