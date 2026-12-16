'use strict'
const test=require('node:test'),assert=require('node:assert/strict')
const path=require('node:path'),fs=require('node:fs')
const {spawnSync}=require('node:child_process')
const {build,digest}=require('./legacy-fixture.cjs')
const {importSnapshot}=require('./legacy.cjs')
const {create,reopen}=require('../authority.cjs')
const {peer}=require('../demo.cjs')
const {dispatch,recipient,binding}=require('../worker.cjs')
const {setup,mirror,accept,tick,recover,auditSnapshot}=require('./backup-sim.cjs')
const {vault,witness}=require('./recovery.cjs')
let plan,local,attempt,challenge,pin
const H=3600000
function audit(source){
  const db=reopen(source.authority)
  try{return JSON.parse(JSON.stringify(db.audit()))}finally{db.close()}
}
function fork(){
  const db=create(),authority=db.dir
  db.close()
  const source={authority,legacy:local.legacy}
  for(const name of fs.readdirSync(local.authority))fs.copyFileSync(path.join(local.authority,name),path.join(authority,name))
  const copy={...plan,store:vault(),proof:witness(),cloud:{}}
  for(const k of ['store','proof'])fs.cpSync(plan[k],copy[k],{recursive:true})
  for(const k of ['objects','anchor']){
    copy.cloud[k]=fs.mkdtempSync(path.join(path.dirname(plan.cloud[k]),'prmsg-sim-'))
    fs.cpSync(plan.cloud[k],copy.cloud[k],{recursive:true})
  }
  recipient(authority,attempt,challenge)
  return {copy,source}
}
function lost(remote){
  const child=spawnSync(process.execPath,['-e',
    "process.stdout.write(JSON.stringify(require('./backup-sim.cjs').recover(JSON.parse(process.argv[1]))))",
    JSON.stringify(remote)],{cwd:__dirname,encoding:'utf8',timeout:180000})
  assert.equal(child.status,0,child.stderr)
  const r=JSON.parse(child.stdout)
  assert.equal(r.dispatchAllowed,false)
  assert.equal(r.state.attempts.length,2)
  assert.equal(r.state.attempts.filter(a=>a.status==='Uncertain').length,1)
  assert.equal(r.state.events.filter(e=>e.op==='ReportSubmission').length,1)
  assert.equal(r.state.receipts.length,1)
  assert.equal(r.state.receipts[0].attempt_id,attempt)
  assert.equal(r.history.find(x=>x.disposition==='HELD').n,2)
  return r
}
test('full sealed G1 is uploaded once and can be read without the source',async()=>{
  const input=build(true)
  pin=digest(input)
  assert.equal(pin,'bbc3c017b8aa629f4e602154341e32893edb61c9e833d51baf567d66d1260b30')
  const db=create(),worker=peer(),sender=peer('dev-sender')
  local={authority:db.dir,legacy:importSnapshot(input,pin).dir}
  const send=(id,dest)=>assert.equal(db.request(sender,{op:'Send',id,dest,body:'Synthetic'}).code,'Queued')
  const rpc=q=>db.request(worker,q)
  try{
    for(const i of [0,1])send('dev-held-'+i,'dev-held-'+i)
    send('dev-uncertain','dev-b')
    const v=rpc({op:'ReserveNext'})
    assert.equal(rpc({op:'AuthorizeAttempt',res:v.res,...binding(v),verification:'FAKE_ONLY'}).code,'Granted')
    send('dev-test','dev-a')
    await dispatch(db.dir,rpc,(id,key)=>{attempt=id;challenge=key})
    assert.equal(rpc({op:'ReserveNext'}).code,'Idle')
  }finally{db.close()}
  plan=setup(local,pin)
  mirror(plan,local)
  assert.throws(()=>mirror(plan,local),/Already reserved/)
  assert.deepEqual(JSON.parse(JSON.stringify(recover(plan.cloud).state)),audit(local))
})
test('clock triggers local hourly, nightly full and attached weekly copies only once',()=>{
  assert.deepEqual(tick(plan,local,0,true),['hour-0','night-0','week-0'])
  assert.deepEqual(tick(plan,local,5000,true),[])
  assert.deepEqual(tick(plan,local,H),['hour-1'])
  assert.deepEqual(tick(plan,local,168*H,false),['hour-168','night-7'])
  assert.deepEqual(fs.readdirSync(plan.offline.objects),['week-0'])
  assert.deepEqual(fs.readdirSync(plan.disk.objects).sort(),['hour-0','hour-1','hour-168'])
})
function blank(){
  const dir=()=>fs.mkdtempSync(path.join(path.dirname(plan.cloud.objects),'prmsg-sim-'))
  return {anchor:dir(),objects:dir()}
}
function partial(fn,completed,pattern){
  assert.throws(fn,e=>{
    assert(e instanceof AggregateError)
    assert.equal(e.errors.length,1)
    assert.match(e.message,pattern)
    assert.deepEqual(e.completed,completed)
    return true
  })
}
test('unreachable cloud directory cannot suppress hourly or weekly evidence',()=>{
  const p={...plan,disk:blank(),offline:blank(),cloud:blank()}
  fs.renameSync(p.cloud.objects,p.cloud.objects+'-unavailable')
  assert.deepEqual(tick(p,local,H),['hour-1'])
  partial(()=>tick(p,local,168*H,true),['hour-168','week-1'],/night-7: .*ENOENT/)
  for(const [dest,name] of [[p.disk,'hour-168'],[p.offline,'week-1']]){
    const result=auditSnapshot(dest,name)
    assert.deepEqual(JSON.parse(JSON.stringify(result.state)),audit(local))
    assert.equal(result.historical,true)
    assert.equal(result.reconciliationRequired,true)
    assert.equal(result.dispatchAllowed,false)
  }
})
test('interrupted nightly upload still permits independent weekly copy without replay',()=>{
  const p={...plan,disk:blank(),offline:blank(),cloud:blank()}
  mirror(p,local)
  partial(()=>tick(p,local,0,true,(_,step)=>step==='transfer'?'interrupt':undefined),
    ['hour-0','week-0'],/night-0: Interrupted upload/)
  assert.throws(()=>auditSnapshot(p.cloud,'night-0'),/digest mismatch/)
  const before=fs.readFileSync(path.join(p.offline.objects,'week-0'))
  partial(()=>tick(p,local,0,true),[],/night-0: Remote digest mismatch/)
  assert(fs.readFileSync(path.join(p.offline.objects,'week-0')).equals(before))
  assert.equal(auditSnapshot(p.offline,'week-0').dispatchAllowed,false)
})
test('existing nightly slot does not make weekly backup depend on cloud readback',()=>{
  const p={...plan,offline:blank()}
  partial(()=>tick(p,local,0,true,()=>{throw Error('Offline')}),['week-0'],/night-0: Offline/)
  assert.deepEqual(fs.readdirSync(p.offline.objects),['week-0'])
})
for(const [label,file,phase,mode,error] of [
  ['storage unavailable','G1','get',null,/Offline/],
  ['interrupted change','change','transfer','interrupt',/Interrupted/],
  ['corrupt decision','decision','transfer','corrupt',/digest mismatch/],
  ['lost decision response','decision','reply',null,/Offline/],
  ['lost checkpoint response','G2','reply',null,/Offline/]
]){
  test(label+' withholds success and preserves the original attempt',async()=>{
    const {copy,source}=fork()
    let hits=0
    await assert.rejects(accept(copy,source,attempt,(name,step)=>{
      if(name===file&&step===phase){hits++;if(mode)return mode;throw Error('Offline')}
    }),error)
    assert.equal(hits,1)
    const current=audit(source)
    assert.equal(current.attempts.length,2)
    assert.equal(current.receipts.length,file==='G2'?1:0)
    assert.equal(current.events.filter(e=>e.op==='ReportSubmission').length,1)
    if(phase==='reply'){
      const recovered=lost(copy.cloud)
      assert.equal(recovered.checkpoint,file==='G2'?'MatchedReconstruction':'Absent')
      if(file==='G2')assert.deepEqual(recovered.state,current)
    }else if(mode)assert.throws(()=>recover(copy.cloud),/digest mismatch/)
    else assert.deepEqual(current,audit(local))
  })
}
test('confirmed remote acceptance, automatic snapshot and restart survive source loss without replay',async()=>{
  const {copy,source}=fork()
  const order=[]
  const r=await accept(copy,source,attempt,(name,phase)=>{
    if(phase==='reply')order.push([name,audit(source).receipts.length])
  })
  assert.equal(r.code,'Accepted')
  assert.deepEqual(order,[['pending',0],['change',0],['decision',0],['G2',1]])
  const final=audit(source)
  const fresh=blank()
  let operations=0
  assert.throws(()=>mirror({...copy,cloud:fresh},source,()=>{operations++}),/exact G1 source/)
  assert.equal(operations,0)
  assert.deepEqual(fs.readdirSync(fresh.anchor),[])
  assert.deepEqual(fs.readdirSync(fresh.objects),[])
  assert.throws(()=>recover(fresh),/Missing baseline/)
  const remote=lost(copy.cloud)
  assert.deepEqual(remote.state,final)
  assert.equal(remote.checkpoint,'MatchedReconstruction')
  assert.deepEqual(lost(copy.cloud),remote)
  assert.deepEqual(tick(copy,source,192*H),['hour-192','night-8'])
  const snapshot=auditSnapshot(copy.cloud,'night-8')
  assert.equal(snapshot.snapshot,remote.snapshot)
  assert.equal(snapshot.dispatchAllowed,false)
  assert.throws(()=>tick(copy,source,216*H,false,(n,step)=>n==='night-9'&&step==='transfer'?'interrupt':undefined),/Interrupted/)
  assert.throws(()=>auditSnapshot(copy.cloud,'night-9'),/digest mismatch/)
  assert.equal(auditSnapshot(copy.cloud,'night-8').snapshot,remote.snapshot)
  fs.renameSync(path.join(copy.cloud.objects,'G2'),path.join(copy.store,'lost-G2'))
  assert.throws(()=>recover(copy.cloud),/ENOENT/)
  assert.deepEqual(audit(source),final)
})
