# Candidate manager functions only. No top-level activity.
function Assert-PrSeptemberPath([string]$Path) {
    if ([IO.File]::GetAttributes($Path) -band [IO.FileAttributes]::ReparsePoint) { throw 'SeptemberLinkedPath' }
}

function Write-PrSeptemberNew([string]$Path,[byte[]]$Bytes) {
    $stream=[IO.File]::Open($Path,'CreateNew','Write','None')
    try { $stream.Write($Bytes); $stream.Flush($true) } finally { $stream.Dispose() }
    Assert-PrSeptemberPath $Path
    if ((Get-FileHash -LiteralPath $Path).Hash -cne (Get-PrEvidenceHash $Bytes)) { throw 'SeptemberWriteMismatch' }
}

function Get-PrSeptemberChildren($Directory,$Pair) {
    # The queue lock covers the full scan. Never emit unrelated record data.
    foreach ($file in Get-ChildItem -LiteralPath $Directory -Filter '*.json' -Force -ErrorAction Stop) {
        Assert-PrSeptemberPath $file.FullName
        if ($file.PSIsContainer) { throw 'SeptemberUnexpectedDirectory' }
        $item=Get-Content -LiteralPath $file.FullName -Raw -Encoding utf8 | ConvertFrom-Json -DateKind String -ErrorAction Stop
        if (!$item.message_id -or $file.Name -cne ($item.message_id+'.json')) { throw 'SeptemberRecordIdentity' }
        if ($item.message_id -cne $Pair.Id -and
            ($item.message_id -in @($Pair.Id,$Pair.Dispatch) -or $item.dispatch_id -in @($Pair.Id,$Pair.Dispatch))) {
            throw 'SeptemberDuplicateDispatch'
        }
        if ($item.parent_message_id -in @($Pair.Id,$Pair.Dispatch)) { $item.message_id }
    }
}

function Get-PrSeptemberAcl($Path) {
    (Get-Acl -LiteralPath $Path -ErrorAction Stop).GetSecurityDescriptorSddlForm([Security.AccessControl.AccessControlSections]::Access)
}

function Assert-PrSeptemberReadback($Directory,$Pair,$Decision,$Expected,$Acl,$Backup) {
    $path=Join-Path $Directory ($Pair.Id+'.json')
    $child=Join-Path $Directory ($Pair.Child+'.json')
    foreach ($p in $path,$child,$Backup) { Assert-PrSeptemberPath $p }
    $bytes=[IO.File]::ReadAllBytes($path)
    $after=Read-PrSeptemberImage $bytes $Expected
    if ((Get-PrSeptemberAcl $path) -cne $Acl -or (Get-FileHash -LiteralPath $Backup).Hash -cne $Pair.Before -or
        (Get-FileHash -LiteralPath $child).Hash -cne $Pair.ChildFile -or
        $after.administrative_closure.authorization_reference -cne $Decision -or
        !(Test-PrAdministrativeClosure $after) -or (Test-LtDestinationOutstanding $after) -or
        (Test-LtRecord $after) -cne 'AdministrativelyRetired' -or
        (Get-PrPickupReason $after @{} @() @() @{}) -cne 'Protected') { throw 'SeptemberPostCheckUncertain' }
}

# Internal transaction. The manager holds both local evidence locks and the queue
# lock. The fixed backup filename is also the consumed-start guard. Never retry.
function Publish-PrSeptemberPair($Directory,$BackupDirectory,$Pair,$Decision) {
    Assert-PrSeptemberAuthority $Pair $Decision $Directory $BackupDirectory
    foreach ($path in $Directory,$BackupDirectory) { Assert-PrSeptemberPath $path }
    $path=Join-Path $Directory ($Pair.Id+'.json')
    $child=Join-Path $Directory ($Pair.Child+'.json')
    $backup=Join-Path $BackupDirectory ($Pair.Id+'.before')
    foreach ($file in $path,$child) { Assert-PrSeptemberPath $file }
    if (Test-Path -LiteralPath $backup) { throw 'SeptemberPriorStart' }
    $original=[IO.File]::ReadAllBytes($path)
    $successor=[IO.File]::ReadAllBytes($child)
    $acl=Get-PrSeptemberAcl $path
    $proof=Get-PrSeptemberLocalProof $Pair
    $proof.Children=@(Get-PrSeptemberChildren $Directory $Pair)
    $proof.BackupHash=Get-PrEvidenceHash $original
    # Validate both input images and the projection before consuming the guard.
    $json=New-PrSeptemberProjection $Pair.Id $original $successor $Decision $proof
    $bytes=[Text.Encoding]::UTF8.GetBytes($json)
    $expected=Get-PrEvidenceHash $bytes
    Write-PrSeptemberNew $backup $original
    $tmp=$path+'.'+[guid]::NewGuid().ToString('N')+'.tmp'
    Write-PrSeptemberNew $tmp $bytes
    $fresh=Get-PrSeptemberLocalProof $Pair
    $fresh.Children=@(Get-PrSeptemberChildren $Directory $Pair)
    $fresh.BackupHash=(Get-FileHash -LiteralPath $backup).Hash
    Assert-PrSeptemberEvidence $Pair $fresh
    foreach ($file in $path,$child,$tmp,$backup) { Assert-PrSeptemberPath $file }
    if ($proof.Digest -cne $fresh.Digest -or (Get-PrSeptemberAcl $path) -cne $acl -or
        (Get-PrSeptemberAcl $tmp) -cne $acl -or (Get-FileHash -LiteralPath $path).Hash -cne $Pair.Before -or
        (Get-FileHash -LiteralPath $child).Hash -cne $Pair.ChildFile -or
        (Get-FileHash -LiteralPath $tmp).Hash -cne $expected) { throw 'SeptemberPublicationConflict' }
    # Single same-directory rename. Never fall back to delete/copy or repair.
    try {
        [IO.File]::Move($tmp,$path,$true)
        Assert-PrSeptemberReadback $Directory $Pair $Decision $expected $acl $backup
        $post=Get-PrSeptemberLocalProof $Pair
        $post.Children=@(Get-PrSeptemberChildren $Directory $Pair)
        $post.BackupHash=(Get-FileHash -LiteralPath $backup).Hash
        Assert-PrSeptemberEvidence $Pair $post
        if ($post.Digest -cne $proof.Digest) { throw 'SeptemberLocalDrift' }
    } catch { throw "SeptemberPublicationUncertain: $($_.Exception.Message). Preserve evidence. No retry." }
    [ordered]@{message_id=$Pair.Id;superseded_by=$Pair.Child;before=$Pair.Before;after=$expected
        successor=$Pair.ChildFile;delivery_claimed=$false;business_completion_claimed=$false;postcheck='PASS'}
}
