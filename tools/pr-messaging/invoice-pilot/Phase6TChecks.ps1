# Local-only checks for Preflight. Central checks are separate.
function Assert-PriorPilotFiles($Base){
    $state="$Base\pilot-5de7a039\state"
    $pins=@{
        'journal.json'='A125120BB0174DDD5B18683F5C8ECD3B1C45AF5314303677082F35ADA04E4193'
        'last-cli-result.json'='A493944376205884CD3BCC7B254C123ACCF31A4896DFCCF35CEBFDCD98600D2E'
        'health.json'='1719D1508BA7BF4DA9184539E5E521CDDCD7D080281786DB4134C140391F78CD'
    }
    foreach($name in $pins.Keys){
        Assert-ProfileTrust "$state\$name"
        if((Get-FileHash -LiteralPath "$state\$name").Hash -cne $pins[$name]){throw "Prior evidence drift $name"}
    }
    Assert-ProfileTrust "$state\submissions"
    $markers=@(Get-ChildItem -LiteralPath "$state\submissions" -Force)
    if($markers.Count -ne 36 -or [IO.Directory]::GetFileSystemEntries($state,'cli-lt-aecb31636abb42288bb1a38d3861b5e1.json').Length){
        throw 'Prior submission evidence changed'
    }
    foreach($marker in $markers){
        if($marker.PSIsContainer -or $marker.Attributes -band 1024 -or $marker.Name -like '*lt-aecb31636abb42288bb1a38d3861b5e1*'){
            throw 'Unexpected prior marker'
        }
        $original=Join-Path "$Base\production\submissions" $marker.Name
        Assert-PlainPath $original
        if((Get-FileHash -LiteralPath $marker.FullName).Hash -cne (Get-FileHash -LiteralPath $original).Hash){
            throw 'Prior marker drift'
        }
    }
}
function Assert-PriorClosure($Queue){
    $id='test-em-invoice-5de7a0392ad4439d8b1944d7a061c7bd'
    $path="$Queue\records\$id.json"
    $pin='05A5865FA826FCDEF7F250815C00156A56317D94912979C89444A8B0943CA27F'
    if((Get-FileHash -LiteralPath $path).Hash -cne $pin){throw 'Prior closure drift'}
    $r=Read-LtJson $path
    if($r.message_id -cne $id -or $r.attempt_count -ne 1 -or $r.receipt -or $r.result -or
        $r.attempts[0].attempt_id -cne 'lt-aecb31636abb42288bb1a38d3861b5e1' -or
        !(Test-PrAdministrativeClosure $r) -or (Test-LtDestinationOutstanding $r) -or
        (Get-FileHash -LiteralPath $path).Hash -cne $pin){throw 'Prior synthetic remains outstanding or changed'}
}
function Assert-SubmissionFiles($Config,$Entry,$Decision){
    $dir=$Config.state_directory
    $attempt=$Entry.attempt_id
    $marker=Get-LtSubmissionMarkerPath $dir $Decision.id $attempt
    $result="$dir\cli-$attempt.json"
    foreach($path in $marker,$result){Assert-PlainPath $path}
    $m=Read-LtJson $marker
    $r=Read-LtJson $result
    $thread='01a03956-fa4f-77c1-9ab7-f709e5f1174e'
    Assert-LtUuid $r.queue_message_id
    if($Entry.phase -cne 'submitted' -or $Entry.outcome -cne 'QueuedAwaitingReceipt' -or
       $Entry.payload_hash -cne $Decision.payload -or $Entry.destination_task_id -cne $thread -or
       $m.message_id -cne $Decision.id -or $m.attempt_id -cne $attempt -or $m.executable -cne $Decision.path -or
       $m.arguments.Count -ne 5 -or ($m.arguments[0..3] -join ' ') -cne "queue --thread $thread --message" -or
       !$m.arguments[4].Contains($Decision.id) -or !$m.arguments[4].Contains($Decision.payload) -or
       $r.message_id -cne $Decision.id -or $r.thread_id -cne $thread -or $r.attempt_id -cne $attempt -or
       $r.queue_message_id -cne $Entry.submission_evidence.queue_message_id -or $r.exit_code -ne 0 -or
       $r.submitted -isnot [bool] -or !$r.submitted -or $r.timed_out -isnot [bool] -or $r.timed_out){
        throw 'Missing or conflicting submission evidence'
    }
}
