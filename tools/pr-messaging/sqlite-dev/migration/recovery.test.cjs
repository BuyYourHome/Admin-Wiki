'use strict'
const test=require('node:test'),assert=require('node:assert/strict')
const fs=require('node:fs'),path=require('node:path')
const {spawnSync}=require('node:child_process')
const {create,reopen}=require('../authority.cjs')
const {peer}=require('../demo.cjs')
const {dispatch,recipient,binding}=require('../worker.cjs')
const {importSnapshot}=require('./legacy.cjs')
const {build}=require('./legacy-fixture.cjs')
const {vault,witness,baseline,relay,recoverDecision,restore,verifyLocal}=require('./recovery.cjs')
const pin='bbc3c017b8aa629f4e602154341e32893edb61c9e833d51baf567d66d1260b30'
const store=vault(),checkpoint=witness()
let local,original,final
function crash(target,proof,source,point){
  const child=spawnSync(process.execPath,['-e',
    "const [local,store,pin,proof,id,point]=process.argv.slice(1),r=require('./recovery.cjs'),hit=phase=>{if(phase===point)process.exit(43)};if(id)r.relay(JSON.parse(local),store,proof,id,hit).then(()=>console.log('Accepted'));else r.baseline(JSON.parse(local),store,pin,proof,hit)",
    JSON.stringify(source),target,pin,proof,original?.id&&point!=='baseline'?original.id:'',point==='baseline'?'database':point],{cwd:__dirname,encoding:'utf8',timeout:180000})
  assert.equal(child.status,43,child.stderr)
  assert.equal(child.stdout,'')
}
function restart(head,target=store,recovery=false){
  // No host path, fixture generator, submission call or receipt helper in this child.
  const child=spawnSync(process.execPath,['-e',
    "const r=require('./recovery.cjs');process.stdout.write(JSON.stringify(r[process.argv[3]](process.argv[1],JSON.parse(process.argv[2]))))",
    target,JSON.stringify(head),recovery?'recoverDecision':'restore'],{cwd:__dirname,encoding:'utf8',timeout:180000})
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
  crash(store,checkpoint,local,'baseline')
  const [partial]=fs.readdirSync(store)
  assert.match(partial,/^partial-/)
  assert(fs.existsSync(path.join(store,partial,'synthetic.db')))
  assert(!fs.existsSync(path.join(store,partial,'legacy.db')))
  assert(!fs.existsSync(path.join(store,'G1')))
  const g1=baseline(local,store,pin,checkpoint)
  assert.equal(g1.generation,1)
  verifyLocal(local,store,checkpoint)
  const clean=restart(checkpoint)
  assert.equal(clean.generation,1)
  assert.deepEqual(clean.state,original.state)
  assert.equal(clean.history.find(x=>x.disposition==='HELD').n,2)
})
function fork(){
  const target=vault(),proof=witness(),db=create(),authority=db.dir
  db.close()
  fs.cpSync(path.join(store,'G1'),path.join(target,'G1'),{recursive:true})
  fs.copyFileSync(path.join(checkpoint,'G1'),path.join(proof,'G1'))
  for(const name of fs.readdirSync(local.authority))fs.copyFileSync(path.join(local.authority,name),path.join(authority,name))
  return {target,proof,source:{...local,authority}}
}
test('G1 rejects altered request body or nonce before sealing',()=>{
  for(const field of ['body','nonce']){
    const {source}=fork(),file=path.join(source.authority,original.id+'.req')
    const request=JSON.parse(fs.readFileSync(file))
    request[field]='changed'
    fs.writeFileSync(file,JSON.stringify(request))
    const target=vault(),proof=witness()
    assert.throws(()=>baseline(source,target,pin,proof),/Request bytes/)
    assert.deepEqual(fs.readdirSync(proof),[])
    assert(!fs.existsSync(path.join(target,'G1')))
  }
})
for(const point of ['pending','prepared','decided','commit','database','publication','published','checkpoint']){
  test('interruption at '+point+' never returns a premature acceptance',()=>{
    const {target,proof,source}=fork()
    recipient(source.authority,original.id,original.challenge)
    crash(target,proof,source,point)
    const db=reopen(source.authority)
    let observed
    try{observed=JSON.parse(JSON.stringify(db.audit()))}finally{db.close()}
    assert.equal(observed.receipts.length,['pending','prepared','decided'].includes(point)?0:1)
    if(['pending','prepared'].includes(point)){
      assert.throws(()=>recoverDecision(store,proof),/No complete decision/)
    }else if(['decided','commit'].includes(point)){
      // The child receives only a clean G1 vault and the independent evidence.
      const a=restart(proof,store,true)
      assert.equal(a.checkpoint,'Absent')
      assert.equal(a.archiveVerified,false)
      assert.equal(a.reconciliationRequired,true)
      assert.equal(a.dispatchAllowed,false)
      assert.equal(a.history.find(x=>x.disposition==='HELD').n,2)
      assert.equal(a.state.receipts.length,1)
      assert.equal(a.state.receipts[0].attempt_id,original.id)
      assert.equal(a.state.attempts.length,2)
      assert.equal(a.state.attempts[0].status,'Uncertain')
      assert.equal(a.state.events.filter(x=>x.op==='ReportSubmission').length,1)
      assert.equal(a.state.events.filter(x=>x.op==='RelayAcceptance').length,1)
      const delta=JSON.parse(fs.readFileSync(path.join(proof,'change')))
      assert.equal(JSON.stringify(a.state.receipts[0]),delta.body)
      if(point==='commit'){
        assert.deepEqual(a.state,observed)
        assert.deepEqual(restart(proof,store,true),a)
      }
    }
    assert.equal(fs.existsSync(path.join(target,'G2')),['published','checkpoint'].includes(point))
    if(point==='checkpoint'){
      const restored=restart(proof,target)
      assert.equal(restored.generation,2)
      assert.equal(restored.state.receipts.length,1)
      assert.equal(restored.state.receipts[0].attempt_id,original.id)
    }else{
      assert.throws(()=>restore(target,proof),/Pending or incomplete/)
      assert.throws(()=>verifyLocal(source,target,proof),/Pending or incomplete/)
      assert.throws(()=>restore(store,proof),/Pending or incomplete/)
      if(point==='published')assert.throws(()=>restore(target,checkpoint),/Uncheckpointed/)
    }
  })
}
test('restore G1 plus independently checkpointed G2 twice after host loss without replay',async()=>{
  const oldProof=fork().proof
  recipient(local.authority,original.id,original.challenge)
  const result=await relay(local,store,checkpoint,original.id)
  assert.equal(result.code,'Accepted')
  await assert.rejects(relay(local,store,checkpoint,original.id),/Already checkpointed/)
  const db=reopen(local.authority)
  try{final=JSON.parse(JSON.stringify(db.audit()))}finally{db.close()}
  verifyLocal(local,store,checkpoint)
  const older=vault()
  fs.cpSync(path.join(store,'G1'),path.join(older,'G1'),{recursive:true})
  // Substitute the complete old backup, including its matching local seal.
  assert.throws(()=>restore(older,checkpoint),/ENOENT/)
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
  const recovered=restart(checkpoint,older,true)
  assert.deepEqual(recovered.state,final)
  assert.equal(recovered.checkpoint,'MatchedReconstruction')
  assert.equal(recovered.reconstructedDigest,JSON.parse(fs.readFileSync(path.join(checkpoint,'G2'))).head.digest)
  assert.equal(recovered.archiveVerified,false)
  assert.equal(recovered.reconciliationRequired,true)
  assert.equal(recovered.dispatchAllowed,false)
  verifyLocal(stale,older,oldProof)
  assert.throws(()=>verifyLocal(stale,store,checkpoint),/rollback/)
  local=null
  original=null
  const a=restart(checkpoint),b=restart(checkpoint)
  assert.equal(a.generation,2)
  assert.equal(a.snapshot,recovered.snapshot)
  assert.deepEqual(a,b)
  assert.deepEqual(a.state,final)
  assert.equal(a.state.attempts.length,2)
  assert.equal(a.state.receipts.length,1)
  assert.equal(a.state.events.filter(x=>x.op==='ReportSubmission').length,1)
  assert.equal(a.state.events.filter(x=>x.op==='RelayAcceptance').length,1)
  assert.equal(a.state.attempts[0].status,'Uncertain')
})
test('decision-only reconstruction rejects conflicting or malformed G2 digests with only G1 available',()=>{
  const base=vault(),wrong=witness()
  fs.cpSync(path.join(store,'G1'),path.join(base,'G1'),{recursive:true})
  fs.cpSync(checkpoint,wrong,{recursive:true})
  const p=path.join(wrong,'G2'),entry=JSON.parse(fs.readFileSync(p))
  for(const bad of [entry.parent,'0'.repeat(64),undefined]){
    entry.head.digest=bad
    fs.writeFileSync(p,JSON.stringify(entry))
    assert.throws(()=>recoverDecision(base,wrong),/G2 checkpoint mismatch: reconciliation required/)
    assert.equal(fs.readFileSync(p,'utf8'),JSON.stringify(entry))
    assert.deepEqual(fs.readdirSync(base),['G1'])
  }
})
test('missing witness, broken chain, damaged archive, missing acknowledgment or altered DB block recovery',()=>{
  assert.throws(()=>restore(store,witness()),/Pending or incomplete/)
  const broken=vault()
  for(const g of ['G1','G2'])fs.cpSync(path.join(store,g),path.join(broken,g),{recursive:true})
  fs.appendFileSync(path.join(broken,'G1','complete.json'),' ')
  assert.throws(()=>restore(broken,checkpoint),/Broken chain/)
  const wrong=witness()
  fs.cpSync(checkpoint,wrong,{recursive:true})
  const p=path.join(wrong,'G2'),entry=JSON.parse(fs.readFileSync(p))
  entry.head.digest=entry.parent
  fs.writeFileSync(p,JSON.stringify(entry))
  assert.throws(()=>restore(store,wrong),/Checkpoint mismatch/)
  for(const [generation,name] of [['G1','legacy.db'],['G2','synthetic.db'],['G2',final.receipts[0].attempt_id+'.ack']]){
    const copy=vault()
    for(const g of ['G1','G2'])fs.cpSync(path.join(store,g),path.join(copy,g),{recursive:true})
    const target=path.join(copy,generation,name)
    if(name.endsWith('.ack'))fs.renameSync(target,target+'.lost')
    else fs.appendFileSync(target,'damage')
    assert.throws(()=>restore(copy,checkpoint),/Damaged backup data|ENOENT/)
  }
})
test('complete G2 comparison rejects unrelated row changes and invalid delivery proof',()=>{
  const {rows,acceptanceOnly,checkAck}=require('./recovery-checks.cjs')
  const before=()=>rows(path.join(store,'G1','synthetic.db'))
  const after=()=>rows(path.join(store,'G2','synthetic.db'))
  acceptanceOnly(before(),after())
  for(const field of ['delivery_digest','request_nonce','proof','verification']){
    const g=after()
    g.attempts.find(a=>a.status==='Uncertain')[field]='f'.repeat(64)
    assert.throws(()=>acceptanceOnly(before(),g),/Unexpected persisted change/)
  }
  const g=after()
  g.reservations[0].expires++
  assert.throws(()=>acceptanceOnly(before(),g),/Unexpected persisted change/)
  const a=g.attempts.find(a=>a.status==='Delivered')
  const req=fs.readFileSync(path.join(store,'G1',a.id+'.req'))
  const ack=fs.readFileSync(path.join(store,'G2',a.id+'.ack'))
  checkAck(ack,req,a)
  ack[9]=ack[9]===97?98:97
  assert.throws(()=>checkAck(ack,req,a),/Invalid delivery proof/)
})
test('absent, truncated or substituted decision evidence blocks reconstruction',()=>{
  for(const name of ['pending','change','decision']){
    const proof=witness()
    for(const file of ['G1','pending','change','decision']){
      if(name!==file)fs.copyFileSync(path.join(checkpoint,file),path.join(proof,file))
    }
    assert.throws(()=>recoverDecision(store,proof),/No complete decision/)
    fs.writeFileSync(path.join(proof,name),'{}')
    assert.throws(()=>recoverDecision(store,proof),/Invalid decision/)
  }
})
