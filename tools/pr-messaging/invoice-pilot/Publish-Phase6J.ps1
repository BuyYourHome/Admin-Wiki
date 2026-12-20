function Publish-SingleStatus($s,$d,$manager,$q){
    if((Get-LtPayloadHash $s) -cne $d.payload -or $s.payload.pilot_id -cne $d.id){throw 'Status draft drift'}
    if([IO.Directory]::GetFileSystemEntries("$q\records",$d.id+'.json').Length){throw 'Already exists'}
    # Offline spooling must fail. The parent is an existing file.
    $send=@{QueuePath=$q;SpoolPath="$manager\offline-forbidden";MessageId=$d.id;DispatchId=$d.id;MessageType='status'
        SourceMachine=$s.source.machine;SourceProjectRoom=$s.source.project_room;SourceTaskId=$s.source.task_id
        DestinationMachine=$s.destination.machine;DestinationProjectRoom=$s.destination.project_room;DestinationTaskId=$s.destination.task_id
        AuthorizationJson=($s.authorization|ConvertTo-Json -Compress);PayloadJson=($s.payload|ConvertTo-Json -Compress);MaxAttempts=1}
    $peer=& $manager -Action Send @send | ConvertFrom-Json
    Assert-QueuedStatus $peer $d
    $peer
}
