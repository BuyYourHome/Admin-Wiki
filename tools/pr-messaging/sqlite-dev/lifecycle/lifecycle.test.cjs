'use strict'
const test=require('node:test'),assert=require('node:assert/strict')
const path=require('node:path')
const {DatabaseSync}=require('node:sqlite')
const {create,reopen}=require('./authority.cjs')
const {peer}=require('../demo.cjs')
const {dispatch,collect,recipient,binding}=require('../worker.cjs')
function setup(t,src='dev-sender'){
  let db=create()
  const dir=db.dir,source=peer(src),worker=peer(),collector=peer(),room=peer('dev-a')
  const request=(actor,q)=>db.request(actor,q)
  const rpc=q=>request(worker,q)
  const work=()=>request(room,{op:'Work'}).items
  const send=(id='dev-request',dest='dev-a')=>{
    const r=request(source,{op:'Send',id,dest,body:'Synthetic'})
    assert.equal(r.code,'Queued')
    return {msg:id,dispatch:id,hash:r.hash,machine:source.machine}
  }
  const drive=()=>dispatch(dir,rpc,(id,key)=>recipient(dir,id,key))
  const accept=id=>collect(dir,id,q=>request(collector,q))
  const deliver=async()=>{
    const sent=await drive()
    assert.equal(sent.code,'Submitted')
    assert.equal((await accept(sent.id)).code,'Accepted')
    return sent.id
  }
  const restart=()=>{db.close(); db=reopen(dir)}
  const sql=statement=>{
    const raw=new DatabaseSync(path.join(dir,'synthetic.db'))
    try{raw.exec(statement)}finally{raw.close()}
  }
  t.after(()=>db.close())
  return {dir,source,worker,room,request,work,send,drive,accept,deliver,restart,sql,rpc,
    audit:()=>JSON.parse(JSON.stringify(db.audit()))}
}
function proof({msg,dispatch,hash,machine,attempt,receiptHash}){
  return {msg,dispatch,hash,machine,attempt,receiptHash}
}
const finish=(w,op='Completed')=>({op,...proof(w),summary:'Fixture outcome',evidence:'synthetic-check-1',
  blocker:op==='Failed'?'Synthetic failure':''})
for(const op of ['Completed','Failed']){
  test(op+' survives restart and one normal reverse delivery without a result loop',async t=>{
    const f=setup(t),id=f.send(),get=()=>f.request(f.source,{op:'GetResult',...id})
    const outbox=()=>f.request(peer(f.source.task),{op:'Outbox'}).items
    assert.deepEqual(outbox(),[{...id,status:'Waiting'}])
    const attempt=await f.deliver()
    f.restart()
    const [w]=f.work()
    assert.equal(w.attempt,attempt)
    assert.equal(w.state,'Accepted')
    assert.equal(get().code,'Waiting')
    const p={op:'Processing',...proof(w)}
    assert.equal(f.request(f.room,p).code,'Processing')
    f.restart()
    assert.equal(f.work()[0].state,'Processing')
    assert.equal(f.request(f.room,p).code,'AlreadyProcessing')
    const q=finish(w,op),result=f.request(f.room,q)
    assert.equal(result.code,op)
    f.restart()
    const before=f.audit()
    assert.equal(f.request(f.room,q).code,'ExistingResult')
    assert.equal(f.request(f.room,{...q,summary:'Other'}).code,'Conflict')
    assert.equal(f.request(f.room,finish(w,op==='Completed'?'Failed':'Completed')).code,'Conflict')
    assert.deepEqual(f.audit(),before)
    assert.equal(get().code,'Waiting')
    assert.deepEqual(f.work(),[])
    const sent=await f.drive()
    f.restart()
    assert.deepEqual(outbox(),[{...id,status:'Waiting'}])
    assert.equal(get().code,'Waiting')
    assert.equal((await f.drive()).code,'Idle')
    assert.equal((await f.accept(sent.id)).code,'Accepted')
    f.restart()
    const r=get()
    assert.deepEqual(outbox(),[{...id,status:'ResultReady'}])
    assert.equal(f.request(f.room,{op:'Outbox'}).code,'Denied')
    assert.equal(r.code,'Result')
    assert.equal(r.id,result.id)
    assert.equal(r.payload.parent_message_id,id.msg)
    assert.equal(r.payload.parent_dispatch_id,id.dispatch)
    assert.equal(r.payload.parent_hash,id.hash)
    assert.equal(r.payload.state,op)
    assert.equal(r.payload.blocker,q.blocker)
    assert.equal(r.payload.business_action_authorized,false)
    assert.equal(r.payload.business_action_performed,false)
    assert.equal(r.payload.external_action_performed,false)
    assert.equal(r.destination,f.source.task)
    assert.equal(r.source,f.room.task)
    assert.equal(f.request(f.room,{op:'GetResult',...id}).code,'Denied')
    assert.equal(f.request(f.source,{op:'Processing',msg:r.id,dispatch:r.dispatch,hash:r.hash,
      machine:r.machine,attempt:sent.id,receiptHash:r.receiptHash}).code,'Denied')
    assert.deepEqual(get(),r)
    assert.equal((await f.drive()).code,'Idle')
    const a=f.audit()
    assert.equal(a.messages.length,2)
    assert.equal(a.attempts.length,2)
    assert.equal(a.receipts.length,2)
    assert.equal(a.events.filter(x=>x.code===op).length,1)
    assert.equal(a.events.filter(x=>x.code==='Processing').length,1)
  })
}
test('invalid identity, hash, receipt, transition or authority cannot mutate evidence',async t=>{
  const f=setup(t),id=f.send()
  const sent=await f.drive()
  assert.deepEqual(f.work(),[])
  assert.equal(f.request(f.room,{op:'Processing',...id,attempt:sent.id,receiptHash:'missing'}).code,'Denied')
  await f.accept(sent.id)
  const [w]=f.work(),before=f.audit(),p={op:'Processing',...proof(w)}
  for(const k of Object.keys(proof(w)))assert.equal(f.request(f.room,{...p,[k]:'wrong'}).code,'Denied')
  for(const actor of [f.worker,f.source,peer('dev-b'),{...f.room,principal:'other'},{...f.room,machine:'other'}])
    assert.equal(f.request(actor,p).code,'Denied')
  assert.equal(f.request(f.room,finish(w)).code,'Denied')
  assert.equal(f.request(f.room,{...p,dest:'dev-a'}).code,'Denied')
  assert.deepEqual(f.audit(),before)
  f.request(f.room,p)
  assert.equal(f.request(f.room,{...finish(w),business_action_authorized:true}).code,'Denied')
  assert.equal(f.request(f.room,{...finish(w,'Failed'),blocker:''}).code,'Denied')
  assert.equal(f.request(f.room,{...finish(w),evidence:''}).code,'Denied')
  assert.equal(f.work()[0].state,'Processing')
})
test('terminal transaction rollback preserves original receipt and no orphan return',async t=>{
  const f=setup(t)
  f.send();await f.deliver()
  const [w]=f.work()
  f.request(f.room,{op:'Processing',...proof(w)})
  const before=f.audit()
  f.sql("CREATE TRIGGER stop_finish BEFORE INSERT ON events WHEN NEW.code='Completed' BEGIN SELECT RAISE(ABORT,'interrupted'); END")
  assert.throws(()=>f.request(f.room,finish(w)),/interrupted/)
  f.restart()
  assert.deepEqual(f.audit(),before)
  assert.equal(f.work()[0].state,'Processing')
  assert.equal((await f.drive()).code,'Idle')
})
test('sender without result registration cannot receive or silently lose a final result',async t=>{
  const f=setup(t,'dev-send-only')
  f.send();await f.deliver()
  const [w]=f.work()
  f.request(f.room,{op:'Processing',...proof(w)})
  const before=f.audit()
  assert.equal(f.request(f.room,finish(w)).code,'ReturnRouteBlocked')
  f.restart()
  assert.deepEqual(f.audit(),before)
})
test('unfinished work survives a newer receipt and neither permanent hold is claimed',async t=>{
  const f=setup(t)
  for(const i of [0,1])f.send('dev-held-'+i,'dev-held-'+i)
  f.send();await f.deliver()
  const [w]=f.work()
  f.request(f.room,{op:'Processing',...proof(w)})
  f.send('dev-second');await f.deliver()
  f.restart()
  assert.deepEqual(f.work().map(x=>x.state),['Processing','Accepted'])
  assert.equal((await f.drive()).code,'Idle')
  assert.equal(f.audit().messages.filter(x=>x.state==='Queued').length,2)
})
test('uncertain result blocks another result until exact acceptance',async t=>{
  const f=setup(t)
  for(const id of ['dev-one','dev-two']){f.send(id);await f.deliver()}
  for(const w of f.work()){
    f.request(f.room,{op:'Processing',...proof(w)})
    f.request(f.room,finish(w))
  }
  const v=f.rpc({op:'ReserveNext'})
  const q={op:'AuthorizeAttempt',res:v.res,...binding(v),verification:'FAKE_ONLY'}
  assert.equal(f.rpc(q).code,'Granted')
  f.restart()
  assert.equal(f.rpc(q).code,'NotReserved')
  assert.equal((await f.drive()).code,'Idle')
  assert.equal(f.audit().attempts.filter(x=>x.status==='Uncertain').length,1)
})
for(const stmt of ["DELETE FROM events WHERE op='Processing'","UPDATE outcomes SET summary='substitution'","UPDATE processing SET receipt_hash='bad'",
  "UPDATE messages SET state='Failed' WHERE state='Completed'","DELETE FROM outcomes"]){
  test('corrupt linkage blocks fresh reservation and restart: '+stmt,async t=>{
    const f=setup(t)
    f.send();await f.deliver()
    const [w]=f.work()
    f.request(f.room,{op:'Processing',...proof(w)})
    f.request(f.room,finish(w))
    f.sql(stmt)
    assert.throws(()=>f.rpc({op:'ReserveNext'}))
    assert.throws(()=>reopen(f.dir))
  })
}
