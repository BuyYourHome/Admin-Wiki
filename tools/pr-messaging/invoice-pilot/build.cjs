'use strict'
// Offline review media. The only output is an exclusive new directory.
const fs=require('node:fs'), path=require('node:path'), {execFileSync}=require('node:child_process')
const sha=b=>require('node:crypto').createHash('sha256').update(b).digest('hex')
const base='9a70cca0fbe46718a99b995d8f913fafafd05882'
const root=path.resolve(__dirname,'../../..')
const blob=name=>execFileSync('git',['show',base+':'+name],{cwd:root})
const src=name=>blob('tools/pr-messaging/'+name)
const lt=name=>src('low-token/'+name+'.ps1')
const text=b=>b.toString('utf8').replace(/^\uFEFF/,'').replace(/\r\n/g,'\n')
const ps=s=>Buffer.from('\uFEFF'+s)
function once(s,a,b){
  if(s.split(a).length!==2) throw Error('Unexpected source layout '+a)
  return s.replace(a,()=>b)
}
const version=s=>s.replaceAll('0.4.15','0.4.16-rc1')
const phase6=process.argv[2]==='--phase6'
if(process.argv.length!==(phase6?3:2)) throw Error('Unexpected build arguments')
let c=text(lt('Common'))
c=once(c,'function Assert-LtJournalDestination($Journal,$Attempt,$Task){',
 'function Assert-LtJournalDestination($Journal,$Attempt,$Task,$Excluded){')
c=once(c,'if($other.destination_task_id -ieq $Task -and',
 'if($other.attempt_id -cne $Excluded -and $other.destination_task_id -ieq $Task -and')
c=once(c,"if(Test-LtHeld $rows $Id $Attempt $Task $null){throw 'PersistentDestinationHold'}",
 'Assert-PilotConfig $Config $Id\n    if($rows.Count -ne 2 -or $Task -cne $rows[0].task_id){throw "PilotDestination"}')
c=once(c,'Assert-LtJournalDestination $journal $Attempt $Task',
 '$peer=& $Config.manager_path -Action Get -MessageId $Id -QueuePath $Config.queue_path|ConvertFrom-Json\n        $excluded=Get-PilotExclusion $Config $rows $journal $records $peer $Attempt\n        Assert-LtJournalDestination $journal $Attempt $Task $excluded')
c+='\n'+text(fs.readFileSync(path.join(__dirname,'Pilot.ps1')))
let m=version(text(lt('Manager.Extensions')))
m=once(m,"if(Test-LtHeld $rows $MessageId $AttemptId $Target.destination.task_id $Target.destination.project_room){throw 'PersistentDestinationHold'}",
 'Assert-PilotConfig $config $MessageId')
m=once(m,'Assert-LtJournalDestination $journal $AttemptId $Target.destination.task_id',
 'Assert-LtJournalDestination $journal $AttemptId $Target.destination.task_id $excluded')
m=once(m,'Assert-LtHoldEvidence $config $rows $journal $records',
 '$excluded=Get-PilotExclusion $config $rows $journal $records $Target $AttemptId')
let w=version(text(lt('Invoke-LowTokenWorker')))
w=once(w,'$cfg=Read-LtJson $ConfigPath',"$cfg=Read-LtJson $ConfigPath\n    if($Mode -cne 'Live'){throw 'PilotManualScopeRequired'}\n    Assert-PilotConfig $cfg $MessageId")
w=once(w,'Assert-LtHoldEvidence $cfg $holds $journal $records',
 '$peers=@($records|Where-Object message_id -IEQ $MessageId)\n        if($peers.Count -ne 1){throw "PilotTargetCount"}\n        $excluded=Get-PilotExclusion $cfg $holds $journal $records $peers[0] $null')
w=once(w,'if(Test-LtHeld $holds $entry.message_id $entry.attempt_id $entry.destination_task_id $null){continue}',
 'if($entry.message_id -cne $MessageId){continue}')
w=once(w,'if(Test-LtHeld $holds $r.message_id $a.attempt_id $r.destination.task_id $r.destination.project_room){continue}',
 'if($r.message_id -cne $MessageId){continue}')
w=once(w,"if($je.phase -ne 'closed'){[void]","if($je.phase -ne 'closed' -and $je.attempt_id -cne $excluded){[void]")
w=once(w,"if(Test-LtHeld $holds $r.message_id $null $r.destination.task_id $r.destination.project_room){$reason='PersistentDestinationHold'}",
 'Assert-PilotPeer $cfg $r')
w=once(w,"if(Test-LtHeld $fresh $r.message_id $entry.attempt_id $r.destination.task_id $r.destination.project_room){throw 'PersistentDestinationHold'}",
 'Assert-LtAdapterHolds $cfg (Split-Path -Parent $ConfigPath) $r.message_id $entry.attempt_id $r.destination.task_id')
let a=version(text(lt('Invoke-CodexQueueAdapter')))
a=once(a,"$ErrorActionPreference='Stop'","$ErrorActionPreference='Stop'\nif(!$LiveConfigPath -or $CanaryConfigPath){throw 'PilotConfigRequired'}")
if(phase6){
  const status=JSON.parse(text(fs.readFileSync(path.join(__dirname,'pilot-status.json'))))
  const policy=text(fs.readFileSync(path.join(__dirname,'Phase6.ps1')))
  if(!policy.includes("'"+sha(JSON.stringify(status))+"'") || !policy.includes("'"+status.payload.pilot_id+"'"))
    throw Error('Proposed status drift')
  c=once(c,'$now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()',
    'Assert-Phase6Binding $Config\n    Assert-Phase6Disabled\n    $now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()')
  c=once(c,'if($Record.dispatch_id -cne $p.id', 'if((Get-LtPayloadHash $Record) -cne $p.payload -or $Record.dispatch_id -cne $p.id')
  c+='\n'+policy
  m=once(m,'Assert-LtCurrentCli $pin $CliProof','Assert-Phase6Cli $pin $CliProof')
  a=once(a,'    New-LtCanarySubmissionMarker $marker ', '    . "$PSScriptRoot\\CliReview.ps1"\n    $proof=Open-LtVerifiedCli $cfg\n    try{\n    Assert-Phase6Cli $cfg $proof\n    Assert-PilotConfig $cfg $MessageId\n    New-LtCanarySubmissionMarker $marker ')
  a=once(a,'    $result=Invoke-ReviewedQueueSubmission\n    if($cfg.hold_register_sha256)', '    $result=Invoke-ReviewedQueueSubmission\n    }finally{$proof.file.Dispose()}\n    if($cfg.hold_register_sha256)')
  a=once(a,a.split('\n').find(line=>line.includes('$argv[4]=$message.Replace(')),
    '    $argv[4]=$message+" Synthetic status only. Do not process other records or perform business actions."')
}
const files={
 'low-token/Common.ps1':ps(c),'low-token/Invoke-LowTokenWorker.ps1':ps(w),
 'low-token/Invoke-CodexQueueAdapter.ps1':ps(a),'low-token/CliReview.ps1':lt('installer/CliReview'),
 'manager-bundle/low-token/Manager.Extensions.ps1':ps(m),
 'manager-bundle/Manage-ProjectRoomMessage.ps1':src('Manage-ProjectRoomMessage.ps1'),
 'Message-Integrity.ps1':src('Message-Integrity.ps1')
}
for(const n of ['Process','Canary.Guards','Invoke-ManagerCommand'])files['low-token/'+n+'.ps1']=lt(n)
if(phase6){
  const key='manager-bundle/Manage-ProjectRoomMessage.ps1'
  const start='$ErrorActionPreference = "Stop"'
  files[key]=ps(once(text(files[key]),start,start+'\n'+text(fs.readFileSync(path.join(__dirname,'ManagerScope.ps1')))))
}
// Review media must never run even when copied over a configured installation.
for(const n of ['low-token/Invoke-LowTokenWorker.ps1','low-token/Invoke-ManagerCommand.ps1',
  'low-token/Invoke-CodexQueueAdapter.ps1','manager-bundle/Manage-ProjectRoomMessage.ps1']){
  const start=n.startsWith('manager-bundle/')?'$ErrorActionPreference = "Stop"':"$ErrorActionPreference='Stop'"
  files[n]=ps(once(text(files[n]),start,"throw 'UnboundReviewMedia'\n"+start))
}
for(const n of ['Message-Integrity.ps1','low-token/Common.ps1','low-token/Canary.Guards.ps1','low-token/CliReview.ps1'])
  files['manager-bundle/'+n.replace('CliReview','installer/CliReview')]=files[n]
const names=['doc-scan','email-monitor','invoice-entry']
const manifests=names.map(n=>[n+'.json',blob('config/pr-messaging-manifests/'+n+'.json')])
const digest=sha(manifests.map(([n,b])=>n+':'+sha(b).toUpperCase()).join('\n'))
for(const [n,b] of manifests)files['manifests/'+digest+'/'+n]=b
const out=path.join(root,'invoice-'+require('node:crypto').randomUUID()+'.tmp')
fs.mkdirSync(out)
for(const [n,b] of Object.entries(files)){
  fs.mkdirSync(path.dirname(path.join(out,n)),{recursive:true})
  fs.writeFileSync(path.join(out,n),b,{flag:'wx'})
}
const index=Object.keys(files).sort().map(k=>sha(files[k])+'  '+k).join('\n')+'\n'
fs.writeFileSync(path.join(out,'SHA256SUMS'),index,{flag:'wx'})
console.log(JSON.stringify({out,base,digest,inventory:sha(index),files:Object.keys(files).length}))
