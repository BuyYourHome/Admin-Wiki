# Offline fixtures only. Read the adapter's notice literal without invoking it.
$ErrorActionPreference='Stop'
$tools=Split-Path -Parent $PSScriptRoot
. "$tools\low-token\Common.ps1"
. "$tools\release\RoomValidation.ps1"
. "$tools\release\RoomValidationAck.ps1"

function New-ValidationAckFixture {
    $id='test-offline-status'
    $task='22222222-2222-4222-8222-222222222222'
    $queue='33333333-3333-4333-8333-333333333333'
    $attempt='lt-'+('a'*32)
    $hash='b'*64
    $path='C:\fixture\codex.exe'
    $stamp='2026-12-27T21:00:00.1234567Z'
    $line=Get-Content -LiteralPath "$tools\low-token\Invoke-CodexQueueAdapter.ps1" | Where-Object { $_ -cmatch '^\$message="' }
    $notice=$line.Substring(10,$line.Length-11).Replace('$MessageId',$id).Replace('$PayloadHash',$hash)
    $saved=[pscustomobject]@{
        started_at_utc=$stamp; completed_at_utc=$stamp
        message_id=$id; thread_id=$task; attempt_id=$attempt; queue_message_id=$queue
        submitted=$true; accepted=$false; timed_out=$false; exit_code=0; stderr=''
        stdout="Queued message $queue for thread $task."+[Environment]::NewLine; reason='QueuedAwaitingReceipt'
    }
    @{
        Response=[pscustomobject]@{timed_out=$false;exit_code=0;stdout=($saved | ConvertTo-Json);stderr=''}
        Record=[pscustomobject]@{
            message_id=$id; payload_hash=$hash; destination=[pscustomobject]@{task_id=$task}
            attempts=@([pscustomobject]@{attempt_id=$attempt;outcome='Pending'})
        }
        AttemptId=$attempt
        Marker=[pscustomobject]@{
            message_id=$id; attempt_id=$attempt; executable=$path; created_at_utc=$stamp
            arguments=@('queue','--thread',$task,'--message',$notice)
        }
        Result=($saved | ConvertTo-Json | ConvertFrom-Json)
        Config=[pscustomobject]@{cli_path=$path}
    }
}

$fixture=New-ValidationAckFixture
$output=@(Assert-PrValidationAck @fixture)
if ($output.Count -ne 1 -or $output[0] -cne $fixture.Result.queue_message_id) { throw 'Expected one exact queue UUID' }
$cases=[ordered]@{
    lost_response={ $f.Response=$null }
    array_response={ $f.Response.stdout='['+$f.Response.stdout+']' }
    timeout={ $f.Response.timed_out=$true }
    adapter_exit={ $f.Response.exit_code='0' }
    different_saved_result={ $f.Response.stdout=$f.Response.stdout.Replace('33333333','44444444') }
    cli_timeout={ $f.Result.timed_out=$true }
    cli_exit={ $f.Result.exit_code=1 }
    accepted={ $f.Result.accepted=$true }
    submitted={ $f.Result.submitted='true' }
    wrong_cli_thread={ $f.Result.stdout=$f.Result.stdout.Replace('22222222','55555555') }
    wrong_claim={ $f.Record.attempts[0].attempt_id='lt-'+('c'*32) }
    bad_queue={ $f.Result.queue_message_id='unknown'; $f.Result.stdout=$f.Result.stdout.Replace('33333333-3333-4333-8333-333333333333','unknown') }
    missing_result={ $f.Result=$null }
    missing_marker={ $f.Marker=$null }
    stale_marker={ $f.Marker.attempt_id='lt-'+('d'*32) }
    wrong_executable={ $f.Marker.executable='C:\other\codex.exe' }
    wrong_target={ $f.Marker.arguments[2]=$f.Result.queue_message_id }
    changed_notice={ $f.Marker.arguments[4]+=' repeat' }
    extra_argument={ $f.Marker.arguments+='--extra' }
    reversed_time={ $f.Marker.created_at_utc='2026-12-28T00:00:00Z' }
}
foreach ($key in $cases.Keys) {
    $f=New-ValidationAckFixture
    & $cases[$key]
    if ($key -in 'cli_timeout','cli_exit','accepted','submitted','wrong_cli_thread','bad_queue') {
        $f.Response.stdout=$f.Result | ConvertTo-Json
    }
    try { $null=Assert-PrValidationAck @f } catch { continue }
    throw "Expected rejection of $key"
}
$boundCases=[ordered]@{
    stale_proof={ $f.Marker.recipient_proof='a'*64 }
    legacy_route={ $f.Marker.arguments=$f.Marker.arguments[0..4] }
    changed_endpoint={ $f.Marker.arguments[6]='other' }
    wrong_thread={ $f.Result.thread_id=$f.Result.queue_message_id }
    wrong_queue={ $f.Result.queue_message_id=$f.Result.thread_id }
    changed_reply={ $f.Response.stdout+='other' }
}
foreach ($key in @('ok')+@($boundCases.Keys)) {
    $f=New-ValidationAckFixture
    $f.RecipientProof='d'*64
    $f.Marker | Add-Member recipient_proof $f.RecipientProof
    $f.Marker.arguments+=@('--remote','unix://')
    $f.Response.stdout=$f.Result.stdout
    if ($key -ne 'ok') { & $boundCases[$key] }
    try { $accepted=Assert-PrValidationAck @f } catch {
        if ($key -eq 'ok') { throw }
        continue
    }
    if ($key -ne 'ok' -or $accepted -cne $f.Result.queue_message_id) { throw "Unexpected Desktop acknowledgment for $key" }
}
"PASS legacy and observed Desktop acknowledgments and $($cases.Count+$boundCases.Count) rejected cases. No submission."
