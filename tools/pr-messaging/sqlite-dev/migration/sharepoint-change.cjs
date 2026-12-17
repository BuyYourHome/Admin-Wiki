'use strict'
// Synthetic single-writer G1 -> G2. No live DB, delivery or scheduler inputs.
const fs=require('node:fs'),path=require('node:path'),os=require('node:os')
const assert=require('node:assert/strict')
const {spawnSync}=require('node:child_process')
const {gzipSync,gunzipSync}=require('node:zlib')
const {randomUUID}=require('node:crypto')
const {sha,reopen}=require('../authority.cjs')
const {relay}=require('./recovery.cjs')
const {recover}=require('./backup-sim.cjs')
const {prepare}=require('./sharepoint-fixture.cjs')
const stages=['baseline','decision','checkpoint']
const fields=[['G1'],['pending','change','decision'],['G2']]
const temp=()=>fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()),'prmsg-sim-'))
const json=x=>Buffer.from(JSON.stringify(x))
function transfer({run,stage,digest},input){
  const args=['-NoProfile','-NonInteractive','-File',path.join(__dirname,'Transfer-DevChange.ps1'),
    '-RunId',run,'-Stage',stage,'-Digest',digest]
  if(input)args.push('-Publish')
  const p=spawnSync('pwsh',args,{input:input?.toString('base64')??'',encoding:'utf8',
    maxBuffer:24*1024*1024,timeout:120000,windowsHide:true})
  if(p.status!==0)throw Error('Transfer unresolved at '+stage+' exit='+p.status+'; inspect only')
  return Buffer.from(p.stdout,'base64')
}
function unpack(pin,bytes){
  assert.equal(sha(bytes),pin.digest,'Object mismatch')
  const obj=JSON.parse(gunzipSync(bytes,{maxOutputLength:64*1024*1024}))
  assert.equal(obj.run,pin.run)
  assert.equal(obj.stage,pin.stage)
  assert.equal(obj.format,'synthetic-J2')
  assert.deepEqual(Object.keys(obj.files),fields[stages.indexOf(pin.stage)])
  return obj
}
function inspect(pin,io=transfer){
  const {run,stage,digest}=pin
  assert.match(run,/^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/)
  assert(['decision','checkpoint'].includes(stage),'No sealed decision')
  const files={},remote={objects:temp(),anchor:temp()}
  let hash=digest
  for(let i=stages.indexOf(stage);i>=0;i--){
    assert.match(hash,/^[a-f0-9]{64}$/)
    const ref={run,stage:stages[i],digest:hash}
    const obj=unpack(ref,io(ref))
    Object.assign(files,obj.files)
    hash=obj.parent
  }
  assert.equal(hash,null)
  let parent=null,n=0
  for(const name of fields.slice(0,stages.indexOf(stage)+1).flat()){
    const bytes=Buffer.from(files[name],'base64')
    const record=json({name,hash:sha(bytes),parent})
    fs.writeFileSync(path.join(remote.objects,name),bytes,{flag:'wx'})
    fs.writeFileSync(path.join(remote.anchor,String(++n).padStart(8,'0')),record,{flag:'wx'})
    parent=sha(record)
  }
  const r=recover(remote)
  assert.equal(r.checkpoint,stage==='decision'?'Absent':'MatchedReconstruction')
  assert.equal(r.dispatchAllowed,false)
  assert.equal(r.state.receipts.length,1)
  assert.equal(r.state.attempts.length,2)
  assert.equal(r.state.events.filter(e=>e.op==='ReportSubmission').length,1)
  assert.deepEqual(r.state.attempts.map(a=>a.status).sort(),['Delivered','Uncertain'])
  assert.equal(r.history.find(h=>h.disposition==='HELD').n,2)
  return r
}
function audit(local){
  const db=reopen(local.authority)
  try{return db.audit()}finally{db.close()}
}
async function preserve({plan,local,attempt},io=transfer,observe=()=>{}){
  const run=randomUUID()
  let parent=null,prior,final
  function publish(stage){
    const files={}
    for(const key of fields[stages.indexOf(stage)]){
      const dir=key==='G1'?plan.cloud.objects:plan.proof
      files[key]=fs.readFileSync(path.join(dir,key)).toString('base64')
    }
    const bytes=gzipSync(json({format:'synthetic-J2',stage,run,parent,files}))
    const pin={run,stage,digest:sha(bytes)}
    observe('reserved',pin)
    assert(io(pin,bytes).equals(bytes),'Readback mismatch')
    parent=pin.digest
    observe('verified',pin)
    return pin
  }
  publish('baseline')
  const result=await relay(local,plan.store,plan.proof,attempt,point=>{
    if(point==='decided'){
      const pin=publish('decision')
      prior=inspect(pin,io)
      assert.equal(prior.state.receipts[0].attempt_id,attempt)
      assert.equal(audit(local).receipts.length,0)
      observe('beforeCommit',pin)
    }
    if(point==='commit')observe('afterCommit')
    if(point==='checkpoint'){
      final=publish('checkpoint')
      const restored=inspect(final,io)
      assert.deepEqual(restored.state,audit(local))
      assert.deepEqual(restored.state,prior.state)
      assert.equal(restored.snapshot,prior.snapshot)
      observe('beforeSuccess',final)
    }
  })
  assert(final&&result.code==='Accepted')
  return {code:result.code,pin:final,snapshot:prior.snapshot,attempt,receipt:result.digest}
}
async function main([action,run,stage,digest]){
  if(action==='inspect'){
    const r=inspect({run,stage,digest})
    return {snapshot:r.snapshot,checkpoint:r.checkpoint,receipt:sha(json(r.state.receipts[0])),
      attempts:r.state.attempts.map(a=>a.status),holds:2,dispatchAllowed:false}
  }
  assert.equal(action,'synthetic-test')
  const input=await prepare()
  return preserve(input,transfer,(event,pin)=>console.log(JSON.stringify({event,pin,
    primaryReceipts:audit(input.local).receipts.length})))
}
if(require.main===module)main(process.argv.slice(2)).then(x=>console.log(JSON.stringify(x)))
module.exports={inspect,preserve,audit,transfer}
