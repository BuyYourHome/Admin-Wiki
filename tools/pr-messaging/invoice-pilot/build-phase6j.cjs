// Build a new review tree. No installed file is an input or an output.
const fs=require('node:fs'), path=require('node:path'), crypto=require('node:crypto')
const {execFileSync}=require('node:child_process')
const sha=x=>crypto.createHash('sha256').update(x).digest('hex')
const out=path.resolve(process.argv[2])
const option=process.argv[3]
const readbackFixture=option==='--phase6x-fixture'||option==='--phase6y-fixture'
const phaseY=option==='--phase6y'||option==='--phase6y-fixture'
const phaseT=phaseY ? require('./phase6y.cjs') :
  readbackFixture||option==='--phase6t' ? require('./phase6t.cjs') : null
const phaseO=phaseT||process.argv[3]==='--phase6o-fixture'
const profile=phaseO||process.argv[3]==='--phase6n-fixture'
if(process.argv[3]&&!profile)throw Error('Unknown build option')
if(fs.existsSync(out)||out.toLowerCase().startsWith(path.resolve(__dirname,'../../..').toLowerCase())) throw Error('Use fresh external output')
const b=JSON.parse(execFileSync(process.execPath,[path.join(__dirname,'build-phase6e.cjs'),out]))
if(b.inventory!=='714050f9cda51ef1af837a96867701b5add766f83897f523788bcd96681e2dc6')throw Error('Inventory drift')
const read=n=>fs.readFileSync(path.join(__dirname,n),'utf8').replaceAll('\r\n','\n')
const write=(n,v)=>fs.writeFileSync(path.join(out,n),v,{flag:'wx'})
const once=(s,a,b)=>{if(s.split(a).length!==2)throw Error('Unexpected layout '+a);return s.replace(a,()=>b)}
const installer=read('Install-Phase6G.ps1')
if(sha(installer)!=='98c0335fd87dbb449a5bdf3ab86e2b4379ac049920554717ba5b8c00cb8a0628')throw Error('Preflight source drift')
write('BaselineChecks.ps1',installer.slice(installer.indexOf('function Assert-ProfileTrust'),installer.indexOf('function Invoke-ReleaseChange')))
if(phaseT)phaseT.prepare(read,write,once,sha,readbackFixture)
else for(const n of ['Phase6J.ps1','Invoke-Phase6J.ps1','pilot-status.json'])write(n,read(n))
const exec=path.join(out,'templates')
fs.cpSync(path.join(out,'media'),exec,{recursive:true,force:false,errorOnExist:true})
const names=fs.readFileSync(path.join(exec,'SHA256SUMS'),'utf8').trim().split('\n').map(l=>l.split('  ')[1])
const entry=['low-token/Invoke-LowTokenWorker.ps1','low-token/Invoke-CodexQueueAdapter.ps1','low-token/Invoke-ManagerCommand.ps1','manager-bundle/Manage-ProjectRoomMessage.ps1']
for(const n of names){
  const file=path.join(exec,n)
  let s=fs.readFileSync(file,'utf8')
  if(entry.includes(n)){
    if(profile&&(!phaseT||readbackFixture))s=once(s,"throw 'UnboundReviewMedia'", "throw 'UnboundReviewMedia'\nif($env:BYH_PHASE6N_FIXTURE -cne 'local-only' -or $env:LOCALAPPDATA -cne $env:TEMP -or $env:TEMP -notmatch 'phase6j-[a-f0-9]{32}\\.tmp$'){throw 'FixtureOnly'}")
    s=once(s,"throw 'UnboundReviewMedia'", "throw 'UnboundPhase6J'")
  }
  if(n===entry[0]){
    if(profile){
      s=once(s,'claims=0;submissions=0','claims=0;adapter_attempts=0;submissions=0')
      s=once(s,'$health.submissions++','$health.adapter_attempts++')
      s=once(s,"$entry.phase='submitted'; $entry.outcome=if($ack)", "if($ack){$health.submissions++}\n        $entry.phase='submitted'; $entry.outcome=if($ack)")
    }
    s=s.replaceAll("'-ExecutionPolicy','Bypass'","'-ExecutionPolicy','RemoteSigned'")
    s=once(s,"if($Mode -cne 'Live')", "if($ConfigPath -cne (Join-Path $PSScriptRoot 'config.json')){throw 'WrongPilotPath'}\n    if($Mode -cne 'Live')")
    s=once(s,'$claim=Invoke-Manager', "if($r.attempt_count -ne 0){throw 'PriorAttempt'}\n        $claim=Invoke-Manager")
    s=once(s,"$diagnosticRoot=Join-Path $env:LOCALAPPDATA 'BuyYourHome\\PRMessaging\\low-token'", "$diagnosticRoot=$PSScriptRoot")
  }
  if(n===entry[1]){
    s=once(s,'low-token\\releases\\0.4.16-rc1\\low-token','low-token\\pilot-5de7a039\\low-token')
    s=once(s,'low-token\\production','low-token\\pilot-5de7a039\\state')
    s=once(s,'Synthetic status only. Do not process other records or perform business actions.',
      'Synthetic status only. Read and verify just this record. As Invoice Entry, record Accept, StartProcessing and Complete with result data pilot_id equal to $MessageId and business_action_performed false. No email, invoice work, backlog, reply notification or other records.')
  }
  if(n.endsWith('/Common.ps1'))s=once(s,'UNBOUND_REVIEW_ONLY','UNBOUND_PHASE6J')
  if(profile&&(n.endsWith('/Common.ps1')||n===entry[1])){
    // Keep all matches, including duplicates differing only in case.
    for(const [from,to] of [
      ['$Journal.entries|Where-Object attempt_id -IEQ $h.attempt_id','foreach($item in $Journal.entries){if($item.attempt_id -ieq $h.attempt_id){$item}}'],
      ['$Journal.entries|Where-Object attempt_id -CEQ $h.attempt_id','foreach($item in $Journal.entries){if($item.attempt_id -ceq $h.attempt_id){$item}}'],
      ['$journal.entries|Where-Object attempt_id -CEQ $AttemptId','foreach($item in $journal.entries){if($item.attempt_id -ceq $AttemptId){$item}}']
    ])if(s.includes(from))s=once(s,from,to)
    if(n.endsWith('/Common.ps1')){
      // Get-PilotExclusion always revalidates both holds against these same
      // objects. Retain both independent reads across the adapter boundary.
      s=once(s,'        Assert-LtHoldEvidence $Config $rows $journal $records','        # Evidence verified by Get-PilotExclusion below.')
      if(!s.includes('    Assert-LtHoldEvidence $Config $Holds $Journal $Records'))throw Error('Missing hold validation')
    }
  }
  if(n.endsWith('/Manager.Extensions.ps1'))s=once(s,"if($same.Count -and ($same.Count -ne 1", "if(!$same.Count){throw 'PilotPlanRequired'}\n        if($same.Count -and ($same.Count -ne 1")
  if(phaseO)s=require('./phase6o.cjs')(n,s,once,read)
  if(phaseT)s=phaseT.template(n,s,once,entry,readbackFixture)
  if(s!==fs.readFileSync(file,'utf8'))fs.writeFileSync(file,s)
}
const index=names.map(n=>sha(fs.readFileSync(path.join(exec,n)))+'  '+n+'\n').join('')
fs.writeFileSync(path.join(exec,'SHA256SUMS'),index)
const list=fs.readdirSync(out,{recursive:true}).filter(n=>fs.statSync(path.join(out,n)).isFile()).sort()
const manifest=list.map(n=>sha(fs.readFileSync(path.join(out,n)))+'  '+n.replaceAll('\\','/')+'\n').join('')
write('PACKAGE.sha256',manifest)
console.log(JSON.stringify({files:list.length+1,manifest:sha(manifest),templates:sha(index)}))
