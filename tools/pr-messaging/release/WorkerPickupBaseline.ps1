# Called in the guarded OFFICEASSIST build before journal recovery. The worker
# owns worker.lock. A future release must preserve this evidence before use.
function Assert-PrWorkerPickupBaseline($Config,$Journal) {
    $state = $Config.state_directory
    $base = Split-Path -Parent $state
    $directory = Join-Path $base 'notification-baseline'
    $original = Join-Path $base 'releases\0.4.16.rollback\original.xml'
    $copy = Join-Path $directory 'journal.json'
    $last = Join-Path $state 'last-cli-result.json'
    foreach ($file in $original,$copy,$last) { Assert-LtUnder $file $base }
    if ((Get-FileHash -LiteralPath $last).Hash -cne 'A493944376205884CD3BCC7B254C123ACCF31A4896DFCCF35CEBFDCD98600D2E') {
        throw 'PreviousResultChanged'
    }
    $bytes = [IO.File]::ReadAllBytes($copy)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $hash = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','') }
    finally { $sha.Dispose() }
    if ($hash -cne '616E6C408C89BBDC8678475CB8B14BD729F41E436BF72D5A7C01346D315323D3') {
        throw 'OriginalJournalChanged'
    }
    $baseline = [Text.UTF8Encoding]::new($false,$true).GetString($bytes).TrimStart([char]0xfeff) | ConvertFrom-Json
    Assert-PrNotifiedJournalPrefix $Config $Journal $baseline
    $extra = @{}
    for ($i=$baseline.entries.Count; $i -lt $Journal.entries.Count; $i++) {
        $row = $Journal.entries[$i]
        $extra.Add([IO.Path]::GetFileName((Get-LtSubmissionMarkerPath $state $row.message_id $row.attempt_id)),$true)
    }
    $folder = Join-Path $state 'submissions'
    Assert-LtUnder $folder $base
    $pins = @(foreach ($file in Get-ChildItem -LiteralPath $folder -Force -ErrorAction Stop | Sort-Object Name) {
        if ($file.PSIsContainer -or $file.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'InvalidMarkerPath' }
        if (!$extra.ContainsKey($file.Name)) { $file.Name+':'+(Get-FileHash -LiteralPath $file.FullName).Hash }
    })
    $snapshot = [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($original))+[char]10+($pins -join [char]10)
    if ($pins.Count -ne 36 -or (Get-LtSha256 $snapshot) -ine 'C7B8AE9DC4F809502C3FD9B6CCB2B935AEA3430E7C508706192AFAE997837BA3') {
        throw 'OriginalMarkerSnapshotChanged'
    }
}
