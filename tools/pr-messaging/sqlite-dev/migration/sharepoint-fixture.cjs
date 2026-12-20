'use strict'
// Only synthetic input. No tenant credentials or network access here.
const fs=require('node:fs'), path=require('node:path'), os=require('node:os')
const assert=require('node:assert/strict')
const {gzipSync,gunzipSync}=require('node:zlib')
const {createHash,randomUUID}=require('node:crypto')
const {build,digest}=require('./legacy-fixture.cjs')
const {importSnapshot}=require('./legacy.cjs')
const {create,reopen}=require('../authority.cjs')
const {peer}=require('../demo.cjs')
const {dispatch,recipient,binding}=require('../worker.cjs')
const {setup,mirror,accept,recover}=require('./backup-sim.cjs')

const sha=b=>createHash('sha256').update(b).digest('hex')
const tmp=prefix=>fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()),prefix))
const keys=['G1','pending','change','decision','G2']
const parts=['baseline','delta']
const encode=v=>Buffer.from(JSON.stringify(v))

async function prepare(){
  let attempt,challenge
  const input=build(true)
  const pin=digest(input)
  assert.equal(pin,'bbc3c017b8aa629f4e602154341e32893edb61c9e833d51baf567d66d1260b30')
  const db=create(),worker=peer(),sender=peer('dev-sender')
  const local={authority:db.dir,legacy:importSnapshot(input,pin).dir}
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
  const plan=setup(local,pin)
  mirror(plan,local)
  recipient(local.authority,attempt,challenge)
  return {plan,local,attempt}
}
async function buildRun(){
  const {plan,local,attempt}=await prepare()
  assert.equal((await accept(plan,local,attempt)).code,'Accepted')
  const db2=reopen(local.authority)
  let state
  try{state=db2.audit()}finally{db2.close()}
  const restored=recover(plan.cloud)
  assert.deepEqual(restored.state,state)
  const blobs={}
  for(const [i,p] of parts.entries()){
    const rows=(i===0?keys.slice(0,1):keys.slice(1)).map(k=>
      [k,fs.readFileSync(path.join(plan.cloud.objects,k)).toString('base64')])
    blobs[p]=gzipSync(encode(rows))
  }
  const run=randomUUID()
  const manifest=encode({schema:1,synthetic:true,run,generation:2,
    snapshot:restored.snapshot,state:sha(encode(state)),
    baseline:sha(blobs.baseline),delta:sha(blobs.delta)})
  return {manifest,blobs,run,pin:sha(manifest)}
}

function verify({manifest,blobs,run,pin}){
  assert.equal(sha(manifest),pin,'Untrusted manifest')
  const m=JSON.parse(manifest)
  assert(m.run===run&&m.generation===2&&m.synthetic===true&&m.schema===1)
  const remote={objects:tmp('prmsg-sim-'),anchor:tmp('prmsg-sim-')}
  let parent=null,index=0
  for(const [i,p] of parts.entries()){
    assert.equal(sha(blobs[p]),m[p],'Wrong '+p)
    const rows=JSON.parse(gunzipSync(blobs[p],{maxOutputLength:64*1024*1024}))
    assert.deepEqual(rows.map(x=>x[0]),i===0?keys.slice(0,1):keys.slice(1))
    for(const [name,value] of rows){
      const b=Buffer.from(value,'base64')
      const entry=encode({name,hash:sha(b),parent})
      fs.writeFileSync(path.join(remote.objects,name),b,{flag:'wx'})
      fs.writeFileSync(path.join(remote.anchor,String(++index).padStart(8,'0')),entry,{flag:'wx'})
      parent=sha(entry)
    }
  }
  const r=recover(remote)
  assert.equal(r.checkpoint,'MatchedReconstruction')
  assert.equal(r.snapshot,m.snapshot)
  assert.equal(sha(encode(r.state)),m.state)
  assert.equal(r.dispatchAllowed,false)
  assert.equal(r.state.receipts.length,1)
  assert.equal(r.state.attempts.length,2)
  for(const status of ['Uncertain','Delivered'])assert.equal(r.state.attempts.filter(x=>x.status===status).length,1)
  assert.equal(r.history.find(x=>x.disposition==='HELD').n,2)
  return {generation:r.generation,checkpoint:r.checkpoint,snapshot:r.snapshot,
    attempts:r.state.attempts.map(x=>x.status),receipts:r.state.receipts.length,holds:2,dispatchAllowed:false}
}

async function main([mode,dir,run,pin]){
  if(mode==='build'){
    const data=await buildRun(),folder=tmp('prmsg-export-')
    for(const [key,b] of Object.entries({...data.blobs,manifest:data.manifest}))
      fs.writeFileSync(path.join(folder,key),b,{flag:'wx'})
    return {folder,run:data.run,pin:data.pin}
  }
  assert.equal(mode,'restore')
  assert.equal(path.dirname(dir),fs.realpathSync(os.tmpdir()))
  assert.match(path.basename(dir),/^prmsg-read-[a-f0-9]{32}$/)
  assert.equal(fs.realpathSync(dir),dir)
  const read=k=>fs.readFileSync(path.join(dir,k))
  return verify({manifest:read('manifest'),run,pin,blobs:{baseline:read('baseline'),delta:read('delta')}})
}
if(require.main===module)main(process.argv.slice(2)).then(r=>console.log(JSON.stringify(r)))
module.exports={buildRun,verify,prepare}
