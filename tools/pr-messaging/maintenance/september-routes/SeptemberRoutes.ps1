# Offline extension. No I/O. Requires the canonical Message-Integrity functions.
function Get-PrSeptemberPair([string]$Id) {
    switch -CaseSensitive ($Id) {
        'prmsg-email-monitor-route-vendor-invoice-20260909-josh-time-card-sep4-001' {
            $before = '4D6FFF313BB424AC1EC2A6C930A1D3A380CEFB211E8D7AC4D39914C2CA6C9010'
            $payload = '8ed39b62d3a5aeae07b4fd313f6f3f454b96d7c29c9cdeb1edb5313a8d982f1c'
            $after = 'C421128C3187E013F8AE1DACE1CD96E44E4C213447C37EA51A85281A73F1E39A'
            $corrected = '9085134fef8b97baa66911fe014c2780ed8f94fae8ca62fee73063c01ff568a6'
        }
        'prmsg-email-monitor-route-vendor-invoice-20260909-josh-time-card-sep8-001' {
            $before = '97CBCCD73023C37185FB6D526D53ABE21D5B2E92B0F9D2465827EC7141E2C2A6'
            $payload = 'efe44e31c234c3ae005e2b04d6b3e2672b07266584e70985778e42d15ca45297'
            $after = '7CC1D2E3A84DBBC7219C4E85C5E359F616A2AB20DC268934007C6C20E53D0539'
            $corrected = '5edcbbd23832b68ddfb8e6652acddf8ee81cadbc236c9a3802ad9362bfe0c763'
        }
        'prmsg-email-monitor-route-vendor-invoice-20260909-wes-tim-approval-001' {
            $before = '1A1776843F1511935C552C88567324345989A9F6CB972A9263B86DE2789B4DF5'
            $payload = 'fb978d06ac98d644bea188d0b5abd66e8ac19b99ea25da079f3091720bd51fcf'
            $after = '229A75A710CCE53BC09A25627AD3CBD2B82FEF986B60106C4E74B9033C1BBB21'
            $corrected = 'f84ac34c817fa7a884b99c8b867a07150a375bf9f3577ca4e58a2c92b19ab6ca'
        }
        default { return }
    }
    [pscustomobject]@{
        Id=$Id; Dispatch=$Id.Substring(6); Before=$before; Payload=$payload
        Child=$Id.Replace('-001','-task-correction-001'); ChildFile=$after; ChildPayload=$corrected
    }
}

function Test-PrSeptemberIdentity([string]$Id,[string]$Dispatch) {
    foreach ($value in $Id,$Dispatch) {
        if ($value -imatch '^(?:prmsg-)?(email-monitor-route-vendor-invoice-20260909-[a-z0-9-]+)$') {
            if (Get-PrSeptemberPair ('prmsg-' + $Matches[1].ToLowerInvariant())) { return $true }
        }
    }
    return $false
}

function Test-PrSeptemberOriginal($r,$pair) {
    return ($null -ne $pair -and $r.message_id -ceq $pair.Id -and $r.dispatch_id -ceq $pair.Dispatch -and
        $r.authoritative -eq $true -and $r.payload_hash -ceq $pair.Payload -and
        $r.source.task_id -ceq '01a03956-fe55-7f62-9c0a-17c18f763320' -and
        $r.destination.task_id -ceq '019fbf4f-c629-7dd1-a3f6-0de33de0ed8f' -and
        $r.destination.machine -ceq 'OFFICEASSIST' -and $r.destination.project_room -ceq 'Invoice Entry' -and
        $r.state -ceq 'Queued' -and $null -ne $r.attempt_count -and $r.attempt_count -eq 0 -and
        $r.attempts -is [array] -and !$r.attempts.Count -and !$r.receipt -and !$r.result -and
        (Test-PrMessageHashValid $r))
}

function Test-PrSeptemberClosure($r) {
    $pair = Get-PrSeptemberPair $r.message_id
    $c = $r.administrative_closure
    return ((Test-PrSeptemberOriginal $r $pair) -and $c.disposition -ceq 'SeptemberRouteSuperseded' -and
        $c.before_sha256 -ceq $pair.Before -and $c.original_state -ceq 'Queued' -and
        $c.superseded_by -ceq $pair.Child -and $c.successor_payload_hash -ceq $pair.ChildPayload -and
        $c.successor_sha256 -ceq $pair.ChildFile -and $c.actor_machine -ceq 'OFFICEASSIST' -and
        $c.actor_project_room -ceq 'PR Messaging Dispatcher' -and
        $c.actor_task_id -ceq '01a09d84-a309-7591-a790-e770fcb53dee' -and
        $c.authorization_reference -cmatch '^[a-f0-9]{64}$' -and
        $r.events.Count -eq 2 -and $r.events[-1].event -ceq 'SeptemberRouteSuperseded' -and
        $r.events[-1].detail -ceq $pair.Child)
}

function Read-PrSeptemberImage([byte[]]$Bytes,[string]$Expected) {
    if ($PSVersionTable.PSVersion -lt [version]'7.5') { throw 'RequiresDateKindString' }
    if ([Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)) -cne $Expected) {
        throw 'SeptemberImageDrift'
    }
    [Text.UTF8Encoding]::new($false,$true).GetString($Bytes).TrimStart([char]0xfeff) | ConvertFrom-Json -DateKind String
}

# Precondition contract for a future lock holder. Missing evidence must never
# be interpreted as zero attempts, a disabled task or a unique correction.
function Assert-PrSeptemberEvidence($Pair,$Evidence) {
    if ($Evidence.OriginalId -cne $Pair.Id -or $Evidence.TaskDisabled -isnot [bool] -or
        !$Evidence.TaskDisabled -or $Evidence.RunningInstances -isnot [int] -or $Evidence.RunningInstances -ne 0 -or
        $Evidence.JournalMatches -isnot [int] -or $Evidence.JournalMatches -ne 0 -or
        $Evidence.MarkerMatches -isnot [int] -or $Evidence.MarkerMatches -ne 0 -or
        $Evidence.Children -isnot [array] -or $Evidence.Children.Count -ne 1 -or
        $Evidence.Children[0] -cne $Pair.Child -or $Evidence.BackupHash -cne $Pair.Before) {
        throw 'SeptemberEvidenceConflict'
    }
}

# The caller supplies a separately verified decision digest. It is provenance, not authority.
function New-PrSeptemberProjection([string]$Id,[byte[]]$Original,[byte[]]$Successor,[string]$DecisionDigest,$Evidence) {
    $pair = Get-PrSeptemberPair $Id
    if (!$pair -or $DecisionDigest -cnotmatch '^[a-f0-9]{64}$') { throw 'SeptemberScopeOrDecision' }
    Assert-PrSeptemberEvidence $pair $Evidence
    $r = Read-PrSeptemberImage $Original $pair.Before
    $next = Read-PrSeptemberImage $Successor $pair.ChildFile
    if (!(Test-PrSeptemberOriginal $r $pair) -or $r.administrative_closure -or $r.events.Count -ne 1) {
        throw 'SeptemberOriginalMismatch'
    }
    # Legacy receipt dispatch_id is absent. Require the exact pinned record, parent,
    # destination receipt, terminal result and entire source payload together.
    if ($next.message_id -cne $pair.Child -or $next.dispatch_id -cne $pair.Child -or
        $next.parent_message_id -cne $Id -or !$next.authoritative -or $next.administrative_closure -or
        $next.payload_hash -cne $pair.ChildPayload -or $next.source.task_id -cne $r.source.task_id -or
        $next.destination.task_id -cne '01a03956-fa4f-77c1-9ab7-f709e5f1174e' -or
        $next.destination.machine -cne 'OFFICEASSIST' -or $next.destination.project_room -cne 'Invoice Entry' -or
        $next.state -cne 'Completed' -or $next.attempt_count -ne 1 -or $next.attempts.Count -ne 1 -or
        !(Test-PrMessageTerminal $next) -or !$r.payload.outlook_message_id -or
        ($r.payload | ConvertTo-Json -Depth 30 -Compress) -cne ($next.payload | ConvertTo-Json -Depth 30 -Compress)) {
        throw 'SeptemberCorrectionMismatch'
    }
    $utc = [datetime]::UtcNow.ToString('o')
    $actor = '01a09d84-a309-7591-a790-e770fcb53dee'
    $closure = [ordered]@{
        schema_version=1; disposition='SeptemberRouteSuperseded'; message_id=$Id; payload_hash=$pair.Payload
        original_state='Queued'; before_sha256=$pair.Before; superseded_by=$pair.Child
        successor_payload_hash=$pair.ChildPayload; successor_sha256=$pair.ChildFile
        actor_machine='OFFICEASSIST'; actor_project_room='PR Messaging Dispatcher'; actor_task_id=$actor
        authorized_by='Wes'; authorization_reference=$DecisionDigest; closed_at_utc=$utc
        delivery_claimed=$false; business_completion_claimed=$false
    }
    $r | Add-Member -NotePropertyName administrative_closure -NotePropertyValue $closure -Force
    $r.events += [ordered]@{at_utc=$utc;event='SeptemberRouteSuperseded';detail=$pair.Child
        actor=[ordered]@{project_room='PR Messaging Dispatcher';task_id=$actor;machine='OFFICEASSIST'}}
    $r.updated_at_utc=$utc
    $json=$r | ConvertTo-Json -Depth 40 -Compress
    $check=$json | ConvertFrom-Json -DateKind String
    if (!(Test-PrAdministrativeClosure $check)) { throw 'SeptemberProjectionInvalid' }
    return $json
}
