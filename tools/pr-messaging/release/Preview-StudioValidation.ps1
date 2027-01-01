# Offline review only. No manager invocation, reservation, manifest write or worker action.
[CmdletBinding()]
param([switch]$IncludeDraft,[switch]$ActivationDraft)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\..\low-token\Common.ps1"

$path = "$PSScriptRoot\..\..\..\config\pr-messaging-manifests\jean-wright.json"
$utf8 = [Text.UTF8Encoding]::new($false,$true)
$source = $utf8.GetString([IO.File]::ReadAllBytes($path)).Replace("`r`n","`n")
$base = Get-LtSha256 $source
if ($base -cne '49f938ece08904307d9d08e2c3751a0a0b2e254e614b476fd28bb6d3a4d0d19a') {
    throw 'Expected the reviewed pending Jean manifest'
}

# This describes the proposed message after separate authorization. The ID
# is also in the payload because the manager excludes routing IDs from its hash.
# The original preview is retained for historical comparison only.
$id = if ($ActivationDraft) { 'test-wve-jean-0e69d17fcb2a45f18ddfe4425c6388d4' }
    else { 'test-wve-jean-a6df0e5ef0a74e9c91047a0271519698' }
$manifest = $source | ConvertFrom-Json
$proposal = [pscustomobject][ordered]@{
    message_id = $id
    dispatch_id = $id
    message_type = 'status'
    parent_message_id = $null
    max_attempts = 1
    source = [pscustomobject][ordered]@{
        project_room='PR Messaging Dispatcher'; task_id='01a05d0c-8031-7d92-9474-ab2330008ddb'; machine='WES-VIDEOEDITOR'
    }
    destination = [pscustomobject][ordered]@{
        project_room=$manifest.project_room; task_id=$manifest.task_id; machine=$manifest.execution_machine
    }
    authorization = [pscustomobject][ordered]@{
        authorized_by='Wes'
        instruction=(
            'Unattended synthetic status only. Jean Wright on WESSTUDIO must Get this exact authoritative record ' +
            'and verify both IDs, hash, registered destination and one Pending attempt by the WESSTUDIO Dispatcher ' +
            '01a06337-1b59-7dc2-9586-6660eb7b5da7. Stop on any mismatch or previous receipt or result. ' +
            'As the exact recipient, Accept, StartProcessing and Complete once. Include message_id, payload_hash ' +
            'and Boolean business_action_performed=false at the top level of ResultJson. ' +
            'No other pickup, business work, return request, notification or retry.'
        )
        business_action_authorized=$false
    }
    references = @()
    payload = [pscustomobject][ordered]@{
        synthetic_test=$true; business_action_authorized=$false; business_action_performed=$false; validation_message_id=$id
    }
}
$hash = Get-LtPayloadHash $proposal

# Change only readiness fields. Preserve the exact formatting of the rest of the file.
$fields = @(
    '    "status": "validation_ready",'
    '    "machine_registration_verified_at_utc": "2026-12-28T02:05:31.6318629Z",'
    '    "host_access_verified_at_utc": "2026-12-28T02:17:34.2513056Z",'
    ('    "validation_message_id": "' + $id + '",')
    ('    "validation_payload_hash": "' + $hash + '",')
    '    "transport_kind": "deterministic_windows_worker",'
    '    "dispatcher_worker_task_name": "BYH PR Messaging Worker - WESSTUDIO",'
)
$start = $source.IndexOf('    "status": "pending",',[StringComparison]::Ordinal)
$end = $source.IndexOf('    "lifecycle_completed_at_utc": null,',[StringComparison]::Ordinal)
if ($start -lt 0 -or $end -le $start) { throw 'Unexpected readiness layout' }
$candidate = $source.Substring(0,$start) + ($fields -join "`n") + "`n" + $source.Substring($end)
$candidate = $candidate.Replace('"cross_machine_source": null','"cross_machine_source": "WES-VIDEOEDITOR"')
$preview = [pscustomobject][ordered]@{
    scope='OfflineDraft'; approved=$false; reserved=$false
    validation_message_id=$id; validation_payload_hash=$hash
    pending_lf=$base
    candidate_lf=Get-LtSha256 $candidate
    candidate_crlf=Get-LtSha256 ($candidate.Replace("`n","`r`n"))
}
if ($IncludeDraft) {
    $preview | Add-Member -NotePropertyName proposed_message -NotePropertyValue $proposal
    $preview | Add-Member -NotePropertyName proposed_manifest_lf -NotePropertyValue $candidate
}
$preview
