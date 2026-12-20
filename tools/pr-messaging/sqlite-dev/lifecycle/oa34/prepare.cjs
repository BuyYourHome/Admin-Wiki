'use strict'
const fs=require('node:fs'),path=require('node:path'),os=require('node:os')
const assert=require('node:assert/strict')
const {randomUUID}=require('node:crypto')
const {verify,sha}=require('../../canary/prepare.cjs')
const base=path.resolve(__dirname,'../..')
const read=name=>fs.readFileSync(path.join(__dirname,name),'utf8')
function patch(s,a,b){
  assert.equal(s.split(a).length,2,a)
  return s.replace(a,()=>b)
}
function part(s,a,b){
  const i=s.indexOf(a),j=s.indexOf(b,i+1)
  assert(i>=0&&j>i,a)
  return s.slice(i,j)
}
function prepare(source,target,left,right,pin,setupFile,approvedDigest,offline=false){
  for(const id of [source,target])assert.match(id,/^(?!0{8}-0{4}-0{4}-0{4}-0{12}$)[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/)
  for(const slot of [left,right])assert.match(slot,/^[a-f0-9]{16}$/)
  assert(source!==target&&left!==right)
  const bytes=fs.readFileSync(setupFile)
  assert.equal(sha(bytes),approvedDigest,'Unapproved setup')
  const setup=JSON.parse(bytes)
  assert.equal(JSON.stringify(setup),bytes.toString('utf8'),'Require compact unambiguous setup JSON')
  const workspace=slot=>'C:\\Users\\OfficeAssistLogin\\OA-Canary-'+slot
  const ids=new Set([source,target])
  function room(role,thread,slot){
    const {project,turn}=setup[role]
    for(const value of [project,turn]){
      assert.match(value,/^(?!0{8}-0{4}-0{4}-0{4}-0{12}$)[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/)
      assert(!ids.has(value))
      ids.add(value)
    }
    return {project,thread,turn,workspace:workspace(slot)}
  }
  assert.deepEqual(setup,{machine:'OFFICEASSIST',test:'OA34',
    source:room('source',source,left),recipient:room('recipient',target,right)})
  const own=verify(__dirname,'SHA256SUMS',pin)
  const files=verify(path.join(base,'canary'),'SHA256SUMS','1ea63b4ec4f4eb048ce33067b946ca8638d2b2b6b650eb384b6a59967556e04e')
  const src=verify(base,'cross-machine/SHA256SUMS','85a3fa5272b432e3d42922d8742b426ace1e32168c668dbdc52cccbd0f2161bb')
  const p=JSON.parse(src.get('policy.json'))
  p.version='oa34-dev'
  p.source=source
  p.target=target
  p.machine='OFFICEASSIST'
  p.mode=offline?'SIMULATED_CHECK':'OA_STATIC_VERIFIED'
  p.principal=offline?'SIMULATED':'WES-VIDEOEDITOR\\PRMsg-OfficeAssist'
  p.routes={[source]:[target,...p.holds.map(h=>h.task_id)]}
  p.task='Synthetic test only. Return the SHA-256 of the UTF-8 text OA34. No business action.'
  p.answer=sha('OA34')
  function binding(msg,src,dest,payload){
    return {msg,dispatch:msg,dest,machine:p.machine,hash:sha(JSON.stringify([msg,msg,src,dest,p.machine,JSON.stringify(payload)]))}
  }
  p.setup=setup
  p.setupDigest=approvedDigest
  const id='dev-oa34-'+sha(approvedDigest+randomUUID())
  p.first=binding(id,source,target,{synthetic_test:true,business_action_authorized:false,body:p.task})
  p.result={type:'result',parent_message_id:id,parent_dispatch_id:id,parent_hash:p.first.hash,
    state:'Completed',body:p.answer,evidence:'synthetic-utf8-sha256',blocker:'',
    synthetic_test:true,business_action_authorized:false,business_action_performed:false,external_action_performed:false}
  p.second=binding('result-'+sha(JSON.stringify([id,id,p.first.hash])),target,source,p.result)
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'oa34-'))
  const root=slot=>offline?path.join(dir,slot):workspace(slot)
  p.left=root(left)
  p.right=root(right)
  const policy=JSON.stringify(p),registry=JSON.stringify({version:1,resultRecipients:[source],additionalRoutes:{}})
  const sql=read('../lifecycle.sql')
  let core=read('../authority.cjs')
  assert.equal(sha(core),'37fa5a00fa6ade1286992d0de2a30927cc0990b0da41765571c17edab837baa3')
  assert.equal(sha(sql),'6d025cb9ac100974fb4c89c22eb54d687a79bbbf6f2509b65b9fbb1994e7ec49')
  for(const [a,b] of [['../policy.json','policy.json'],['../schema.sql','schema.sql'],
    ['5ea17f761bfe80a7d15bed38b0426b86c45fb26e19bd02eef73d46e1ee23d89c',sha(policy)],
    ['d850607e5ce5e24aa20953c3df04a082bdb550f3f3a96f6817a0da2525b3a3de',sha(registry)]])core=patch(core,a,b)
  let host=src.get('cross-machine/Invoke-Development.ps1')
  host=patch(host,"[ValidateSet('Offline','HostWVE','ClientOA')]","[ValidateSet('HostWVE')]")
  host=patch(host,'$authority=Start-FixtureRole $hostRole',
    "if($Mode -ne 'HostWVE'){throw 'Host only'}\n  [IO.File]::Open((Join-Path $root 'started.once'),'CreateNew','Write','None').Dispose()\n  $authority=Start-FixtureRole $hostRole")
  host=patch(host,"foreach($role in 'sender','collector'){","foreach($role in 'sender'){")
  host=patch(host,"$count=if($role -eq 'sender'){3}else{4}",'$count=17')
  host=patch(host,'$summary|ConvertTo-Json -Compress',"if($summary.run -cne $RunId -or $summary.sid -cne $oaSid){throw 'Audit mismatch'}")
  host=patch(host,'$pipe=$null',own.get('closure.ps1')+'\n$pipe=$null')
  host=patch(host,"if($null -ne $pipe){$pipe.Dispose();Write-Host 'Test pipe disposed'}",
    'if($null -ne $pipe){$pipe.Dispose()}')
  host=patch(host,'$deadline.Dispose()',"$deadline.Dispose()\n Confirm-Closure $name")
  host+="\n$summary.closureVerified=$true\n$summary|ConvertTo-Json -Depth 8 -Compress\n"
  let bridge=patch(files.get('host.cjs'),'for(const [role] of plan){','let summary\n    for(const [role] of plan){')
  bridge=patch(bridge,'emit(host.handle(role,observed,JSON.parse(wire)))',
    'const frame=host.handle(role,observed,JSON.parse(wire))\n      if(frame.seq===plan.length-1)summary=host.finish()\n      emit(frame)')
  bridge=patch(bridge,'emit({summary:host.finish()})','emit({summary})')
  const output={'authority.cjs':core,'schema.sql':src.get('schema.sql'),'policy.json':policy,
    'registry.json':registry,'lifecycle.sql':sql,'cross-machine/protocol.cjs':own.get('protocol.cjs'),
    'cross-machine/bridge.cjs':offline?patch(bridge,'S-1-5-21-1521029673-3171984744-1536701252-1011','SIMULATED'):bridge}
  if(!offline){
    output['cross-machine/Invoke-Development.ps1']=host
    output['cross-machine/Read-PipeFrame.ps1']=src.get('cross-machine/Read-PipeFrame.ps1')
  }
  const save=(file,value)=>fs.writeFileSync(path.join(dir,file),value,{flag:'wx'})
  fs.mkdirSync(path.join(dir,'cross-machine'))
  const manifest=Object.entries(output).map(([name,value])=>{
    save(name,value)
    return sha(value).toUpperCase()+'  '+name+'\n'
  }).join('')
  save('cross-machine/SHA256SUMS',manifest)
  const t=files.get('client.ps1.in')
  let pre=patch(part(t,'param(', "$root='C:"),'param([switch]$ApprovedOneShot)',
    'param([switch]$ApprovedOneShot,[Parameter(Mandatory)][string]$ObservedSetup)\n'+
    "if(![IO.Path]::IsPathFullyQualified($ObservedSetup) -or $ObservedSetup -cnotmatch '^C:\\\\'){throw 'Absolute local observation required'}")
  // Keep the OA31 dependency inventory between both runtime checks.
  pre=patch(pre,part(pre,'$node=(Get-Command node.exe',"$dest='C:"),
    own.get('runtime.ps1')+'\nConfirm-OA34Runtime\n')
  pre=patch(pre,part(pre,'Confirm-OA31Registration',"$path='C:"),'Confirm-OA34Runtime\n')
  pre=pre.slice(0,pre.indexOf("$path='C:"))+own.get('cli.ps1')+
    '\n$cfg=Check-Pin\n. (Initialize-OA34Verifier)\n'
  const connect=part(t,' $pipe=[IO.Pipes.NamedPipeClientStream]'," $res=Invoke-CanaryRpc")
  const rpc=part(t,'$chan=@','$proof=$null')
  let guards=patch(files.get('guards.ps1'),"'receipt','reply'","'receipt','reply','payload'")
  guards=patch(guards,"  Open='ids'","  Open='ids'\n  Queued='msg hash'\n  Processing=''\n  Completed='id'\n  Result='id dispatch hash source destination machine payload receiptHash'")
  let leg=part(t,' $res=Invoke-CanaryRpc',' $open=Invoke-CanaryRpc')
  guards=patch(guards,"Processing=''","Processing='nonce'")
  for(const marker of [' $grant=Invoke-CanaryRpc',' $cli=[Diagnostics.Stopwatch]']){
    leg=patch(leg,marker,' Confirm-Evidence\n'+marker)
  }
  leg=patch(leg,"'Synthetic workspace test only. Acknowledge once. No business action.'",'$body')
  leg=patch(leg,part(leg,' $notice=', ' $proof.file.Position'),' $notice=New-Notice\n')
  leg=patch(leg,'Count -ne 2','Count -ne $inventory')
  leg=patch(leg,'"WES-VIDEOEDITOR\\PRMsg-OfficeAssist"','$policy.principal')
  leg=patch(leg,"verification='OA_STATIC_VERIFIED'",'verification=$policy.mode')
  const parts={PRE:offline?'':pre,CONNECT:offline?'Start-Simulation':connect,
    GUARDS:offline?guards.slice(0,guards.indexOf('function Invoke-CanaryQueue')):'. .\\cross-machine\\Read-PipeFrame.ps1\n'+guards,
    POLICY:Buffer.from(policy).toString('base64'),RPC:rpc,LEG:leg}
  let template=own.get('client.in')
  for(const [k,v] of Object.entries(parts))template=patch(template,'@'+k+'@',v)
  if(!offline){
    assert.equal(template.split('Assert-LtCurrentCli (Check-Pin) $proof').length,4)
    template=template.replaceAll('Assert-LtCurrentCli (Check-Pin) $proof','Confirm-OA34Cli $proof')
    template=patch(template,'Assert-LtCurrentCli (Check-Pin) $check','Confirm-OA34Cli $check')
  }
  if(!offline)save('client.bound.in',template)
  return {dir,manifest:sha(manifest),client:sha(template),p,...(offline?{template}:{})}
}
function render(dir,pin,run,start){
  const epoch=Date.parse(start)
  assert.match(run,/^[a-f0-9]{32}$/)
  assert.equal(new Date(epoch).toISOString(),start)
  assert(epoch<=Date.now()&&Date.now()-epoch<60000)
  const t=fs.readFileSync(path.join(dir,'client.bound.in'),'utf8')
  assert.equal(sha(t),pin)
  const script=t.replace('@RUN@',run).replace('@START@',new Date(epoch+60000).toISOString())
    .replace('@END@',new Date(epoch+295000).toISOString())
  assert(!/@[A-Z]+@/.test(script))
  fs.writeFileSync(path.join(dir,'Client.ps1'),script,{flag:'wx'})
  return sha(script)
}
if(require.main===module){
  const [mode,...args]=process.argv.slice(2)
  assert(mode==='prepare'&&args.length===7||mode==='render'&&args.length===4)
  console.log(JSON.stringify(mode==='prepare'?prepare(...args):render(...args)))
}
module.exports={prepare,render}
