'use strict'
const test=require('node:test'),assert=require('node:assert/strict')
const fs=require('node:fs'),path=require('node:path')
const {spawnSync}=require('node:child_process')
const {create,reopen}=require('../authority.cjs')
const {peer}=require('../demo.cjs')
const {dispatch,collect,recipient,binding}=require('../worker.cjs')
const {importSnapshot}=require('./legacy.cjs')
const {build}=require('./legacy-fixture.cjs')
const {vault,save,restore,verifyLocal}=require('./recovery.cjs')
const pin='bbc3c017b8aa629f4e602154341e32893edb61c9e833d51baf567d66d1260b30'
const store=vault()
let g1,g2,local,original,final
function crash(target,prior,point){
  const child=spawnSync(process.execPath,['-e',
    "const [local,store,pin,head,point]=process.argv.slice(1);require('./recovery.cjs').save(JSON.parse(local),store,pin,JSON.parse(head),phase=>{if(phase===point)process.exit(43)})",
    JSON.stringify(local),target,pin,JSON.stringify(prior),point],{cwd:__dirname,encoding:'utf8',timeout:180000})
  assert.equal(child.status,43,child.stderr)
}
function restart(head){
  // No host path, fixture generator, submission call or receipt helper in this child.
  const child=spawnSync(process.execPath,['-e',
    "const {restore}=require('./recovery.cjs');process.stdout.write(JSON.stringify(restore(process.argv[1],JSON.parse(process.argv[2]))))",
    store,JSON.stringify(head)],{cwd:__dirname,encoding:'utf8',timeout:180000})
  assert.equal(child.status,0,child.stderr)
  return JSON.parse(child.stdout)
}
test('G1 freezes full Phase 1 history, both holds, pending, uncertain and submitted work',async()=>{
  const legacy=importSnapshot(build(true),pin).dir
  const db=create(),sender=peer('dev-sender'),worker=peer()
  local={authority:db.dir,legacy}
  const rpc=q=>db.request(worker,q)
  const send=(id,dest)=>assert.equal(db.request(sender,{op:'Send',id,dest,body:'Synthetic only'}).code,'Queued')
  try{
    for(const i of [0,1])send('dev-held-'+i,'dev-held-'+i)
    send('dev-uncertain','dev-b')
    const v=rpc({op:'ReserveNext'})
    assert.equal(rpc({op:'AuthorizeAttempt',res:v.res,...binding(v),verification:'FAKE_ONLY'}).code,'Granted')
    send('dev-submitted','dev-a')
    await dispatch(db.dir,rpc,(id,challenge)=>{original={id,challenge}})
    send('dev-waiting','dev-b')
    assert.equal(rpc({op:'ReserveNext'}).code,'Idle')
    original.state=JSON.parse(JSON.stringify(db.audit()))
    assert.deepEqual(original.state.attempts.map(a=>a.status),['Uncertain','Submitted'])
  }finally{db.close()}
  crash(store,null,'database')
  const [partial]=fs.readdirSync(store)
  assert.match(partial,/^partial-/)
  assert(fs.existsSync(path.join(store,partial,'synthetic.db')))
  assert(!fs.existsSync(path.join(store,partial,'legacy.db')))
  assert(!fs.existsSync(path.join(store,'G1')))
  g1=save(local,store,pin)
  assert.equal(g1.generation,1)
  verifyLocal(local,store,g1)
  const clean=restart(g1)
  assert.equal(clean.generation,1)
  assert.deepEqual(clean.state,original.state)
  assert.equal(clean.history.find(x=>x.disposition==='HELD').n,2)
})
test('interrupt after DB capture and before publication leaves G1 independently restorable',async()=>{
  const db=reopen(local.authority),collector=peer()
  try{
    recipient(db.dir,original.id,original.challenge)
    const result=await collect(db.dir,original.id,q=>db.request(collector,q))
    assert.equal(result.code,'Accepted')
    final=JSON.parse(JSON.stringify(db.audit()))
  }finally{db.close()}
  for(const point of ['database','publication']){
    crash(store,g1,point)
    assert.equal(fs.existsSync(path.join(store,'G2')),false)
    assert.throws(()=>restore(store,{...g1,generation:2}),/ENOENT/)
  }
  assert.deepEqual(restart(g1).state,original.state)
})
test('published G2 without checkpoint confirmation cannot silently fall back to G1',()=>{
  const orphan=vault()
  fs.cpSync(path.join(store,'G1'),path.join(orphan,'G1'),{recursive:true})
  crash(orphan,g1,'published')
  assert(fs.existsSync(path.join(orphan,'G2','complete.json')))
  assert.throws(()=>restore(orphan,g1),/Uncheckpointed generation/)
})
test('restore G1 plus independently checkpointed G2 twice after host loss without replay',()=>{
  g2=save(local,store,pin,g1)
  assert.equal(g2.generation,2)
  verifyLocal(local,store,g2)
  const older=vault()
  fs.cpSync(path.join(store,'G1'),path.join(older,'G1'),{recursive:true})
  // Substitute the complete old backup, including its matching local seal.
  assert.throws(()=>restore(older,g2),/ENOENT/)
  const stale={legacy:local.legacy,authority:createOldCopy()}
  function createOldCopy(){
    const db=create(),dir=db.dir
    db.close()
    for(const name of fs.readdirSync(path.join(older,'G1'))){
      if(!['legacy.db','complete.json'].includes(name))
        fs.copyFileSync(path.join(older,'G1',name),path.join(dir,name))
    }
    return dir
  }
  verifyLocal(stale,older,g1)
  assert.throws(()=>verifyLocal(stale,store,g2),/rollback/)
  local=null
  original=null
  const a=restart(g2),b=restart(g2)
  assert.equal(a.generation,2)
  assert.deepEqual(a,b)
  assert.deepEqual(a.state,final)
  assert.equal(a.state.attempts.length,2)
  assert.equal(a.state.receipts.length,1)
  assert.equal(a.state.events.filter(x=>x.op==='ReportSubmission').length,1)
  assert.equal(a.state.events.filter(x=>x.op==='RelayAcceptance').length,1)
  assert.equal(a.state.attempts[0].status,'Uncertain')
})
test('missing witness, broken chain, damaged archive, missing acknowledgment or altered DB block recovery',()=>{
  assert.throws(()=>restore(store,null),/Missing independent checkpoint/)
  assert.throws(()=>restore(store,g1),/Uncheckpointed generation/)
  const broken=vault()
  for(const g of ['G1','G2'])fs.cpSync(path.join(store,g),path.join(broken,g),{recursive:true})
  fs.appendFileSync(path.join(broken,'G1','complete.json'),' ')
  assert.throws(()=>restore(broken,g2),/Broken chain/)
  assert.throws(()=>restore(store,{...g2,digest:g1.digest}),/Checkpoint mismatch/)
  for(const [generation,name] of [['G1','legacy.db'],['G2','synthetic.db'],['G2',final.receipts[0].attempt_id+'.ack']]){
    const copy=vault()
    for(const g of ['G1','G2'])fs.cpSync(path.join(store,g),path.join(copy,g),{recursive:true})
    const target=path.join(copy,generation,name)
    if(name.endsWith('.ack'))fs.renameSync(target,target+'.lost')
    else fs.appendFileSync(target,'damage')
    assert.throws(()=>restore(copy,g2),/Damaged backup data|ENOENT/)
  }
})
