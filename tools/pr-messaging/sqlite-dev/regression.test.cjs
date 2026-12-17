'use strict'
const test=require('node:test')
const assert=require('node:assert/strict')
const fs=require('node:fs')
const path=require('node:path')
const {DatabaseSync}=require('node:sqlite')
const {randomUUID}=require('node:crypto')
const {create,reopen,sha}=require('./authority.cjs')
const {demo,peer}=require('./demo.cjs')
const {binding,recipient,fake,workspace,collect,dispatch}=require('./worker.cjs')

function setup(t) {
  let db=create()
  const {dir}=db, sender=peer('dev-sender'), worker=peer(), collector=peer()
  t.after(()=>db.close())
  const call=(q,p=worker,time=100)=>db.request(p,q,time)
  const send=(id='dev-first',dest='dev-a',body='Synthetic',time=1)=>call({op:'Send',id,dest,body},sender,time)
  const reserve=()=>call({op:'ReserveNext'})
  const auth=v=>({op:'AuthorizeAttempt',...binding(v),res:v.res,verification:'FAKE_ONLY'})
  function grant(){
    const v=reserve(),g=call(auth(v))
    assert.equal(g.code,'Granted')
    const reference=randomUUID()
    const report={op:'ReportSubmission',...binding(v),attempt:g.attempt,token:g.token,reference}
    return {v,g,report}
  }
  function corrupt(sql){
    const other=new DatabaseSync(path.join(dir,'synthetic.db'))
    try{other.exec(sql)}finally{other.close()}
  }
  return {dir,worker,sender,collector,call,send,reserve,auth,grant,corrupt,
    audit:()=>db.audit(),restart(){db.close();db=reopen(dir)}}
}

test('separate worker, recipient and collector processes across two competing rounds',async()=>{
  assert.equal((await demo()).receipts.length,2)
})
test('send is idempotent and conflicting content or route cannot overwrite it',t=>{
  const f=setup(t)
  assert.equal(f.send().code,'Queued')
  const before=f.audit()
  assert.equal(f.send().code,'Existing')
  assert.equal(f.send('dev-first','dev-b').code,'Conflict')
  assert.equal(f.send('dev-first','dev-a','different').code,'Conflict')
  assert.deepEqual(f.audit(),before)
})
test('reject unregistered actor, bad principal, route and policy injection before writing',t=>{
  const f=setup(t),before=f.audit(),q={op:'Send',id:'dev-x',dest:'dev-a',body:'x'}
  for(const [p,x] of [[peer('dev-fake'),q],[{...f.sender,principal:'x'},q],[f.sender,{...q,dest:'dev-x'}],
    [f.sender,{...q,registry:{}}],[f.sender,{...q,principal:'SIMULATED'}],[f.sender,{...q,permissions:['Accept']}]]){
    assert.equal(f.call(x,p).code,'Denied')
  }
  assert.deepEqual(f.audit(),before)
})
test('both permanent holds and reserved message IDs remain ineligible after restart',t=>{
  const f=setup(t)
  for(const i of [0,1]){
    f.send('dev-held-'+i,'dev-held-'+i)
    f.send('dev-protected-'+i)
  }
  f.restart()
  assert.equal(f.reserve().code,'Idle')
  assert.equal(f.audit().attempts.length,0)
})
test('release and expiry consume no attempts and stale reservations cannot authorize',t=>{
  const f=setup(t);f.send()
  const v=f.reserve()
  assert.equal(f.call({op:'ReleaseReservation',res:v.res}).code,'Released')
  assert.equal(f.call(f.auth(v)).code,'NotReserved')
  const next=f.reserve()
  assert.equal(f.call(f.auth(next),f.worker,next.expires).code,'Expired')
  assert.equal(f.audit().attempts.length,0)
  assert.equal(f.reserve().code,'Reserved')
})
test('fresh actor, machine, verification and hash checks precede authorization',t=>{
  const f=setup(t);f.send()
  const q=f.auth(f.reserve()),before=f.audit()
  for(const patch of [{session:'other'},{machine:'other'},{owner:'other'},{generation:'other'},{task:'dev-sender'}])
    assert.equal(f.call(q,{...f.worker,...patch}).code,'Denied')
  for(const key of ['dest','machine','msg','hash','dispatch','verification'])
    assert.equal(f.call({...q,[key]:'other'}).code,'Denied')
  assert.deepEqual(f.audit(),before)
})
for(const sql of ["DELETE FROM permanent","UPDATE permanent SET body='{}'","UPDATE config SET hash='old'",
  "UPDATE messages SET payload='changed'","UPDATE messages SET hash='wrong'"]){
  test('fail closed after reservation on '+sql,t=>{
    const f=setup(t);f.send()
    const q=f.auth(f.reserve())
    f.corrupt(sql)
    assert.throws(()=>f.call(q))
    const other=new DatabaseSync(path.join(f.dir,'synthetic.db'),{readOnly:true})
    assert.equal(other.prepare('SELECT count(*) n FROM attempts').get().n,0)
    other.close()
  })
}
test('OA 27 lost grant and OA 28 exact diagnostic reference isolation',t=>{
  const f=setup(t);f.send()
  const {v,g}=f.grant()
  f.send('dev-next','dev-a','same',3)
  f.send('dev-other','dev-b','other',2)
  f.restart()
  assert.equal(f.call(f.auth(v)).code,'NotReserved')
  const x=f.grant()
  assert.equal(x.v.dest,'dev-b')
  assert.equal(f.call(x.report).code,'Submitted')
  f.restart()
  const h=f.call({op:'GetAttempt',attempt:g.attempt})
  assert.equal(h.reference,null)
  assert.equal(h.code,'Uncertain')
  for(const k of ['token','challenge','request']) assert(!Object.hasOwn(h,k))
  assert.equal(f.reserve().code,'Idle')
  assert.equal(f.audit().events.filter(e=>e.attempt===g.attempt&&e.report!==null).length,0)
})
test('report requires original grant token, exact identity and session',t=>{
  const f=setup(t);f.send()
  const {report}=f.grant(),before=f.audit()
  const missing={...report};delete missing.token
  for(const bad of [missing,{...report,token:'bad'},{...report,msg:'other'}])assert.equal(f.call(bad).code,'Denied')
  assert.equal(f.call(report,peer()).code,'Denied')
  assert.deepEqual(f.audit(),before)
  assert.equal(f.call(report).code,'Submitted')
  assert.equal(f.call(report).code,'Denied')
  assert(!JSON.stringify(f.audit()).includes(report.token))
})
test('OA 19 interrupted report can reconcile only with exact acknowledgment',async t=>{
  const f=setup(t);f.send()
  const {v,g}=f.grant()
  fake(f.dir,g,v)
  f.restart()
  assert.equal(f.reserve().code,'Idle')
  await assert.rejects(collect(f.dir,g.attempt,q=>f.call(q,f.collector)))
  recipient(f.dir,g.attempt,g.challenge)
  await collect(f.dir,g.attempt,q=>f.call(q,f.collector))
  assert.equal(f.audit().receipts[0].recovered_without_report,true)
  assert.equal(f.audit().attempts[0].report,null)
})
test('OA 26 submitted restart and OA 29 lost confirmation recover by lookup alone',async t=>{
  const f=setup(t);f.send()
  const {id}=await dispatch(f.dir,f.call,(id,challenge)=>recipient(f.dir,id,challenge))
  f.restart()
  assert.equal(f.reserve().code,'Idle')
  let relay
  await assert.rejects(collect(f.dir,id,q=>{
    const r=f.call(q,f.collector)
    if(q.op==='RelayAcceptance'){relay=q;assert.equal(r.code,'Accepted');throw Error('lost confirmation')}
    return r
  }),/lost confirmation/)
  const before=f.audit()
  f.restart()
  const r=await collect(f.dir,id,q=>{assert.equal(q.op,'GetAttempt');return f.call(q,f.collector)})
  assert.equal(r.digest,sha(JSON.stringify(before.receipts[0])))
  assert.equal(f.call(relay,f.collector).code,'AlreadyAccepted')
  assert.deepEqual(f.audit(),before)
  f.send('dev-next')
  assert.equal(f.reserve().msg,'dev-next')
  assert.equal(f.audit().messages.find(m=>m.id==='dev-first').state,'Accepted')
})
test('malformed, misdirected or sender-session relay creates no receipt',async t=>{
  const f=setup(t);f.send()
  const {id}=await dispatch(f.dir,f.call,(id,c)=>recipient(f.dir,id,c))
  const before=f.audit()
  await assert.rejects(collect(f.dir,id,q=>{
    if(q.op==='GetAttempt')return f.call(q)
    for(const k of ['declared','dest','machine','msg','hash','dispatch','ack','ackDigest','original','reference'])
      assert.equal(f.call({...q,[k]:'wrong'},f.collector).code,'Denied')
    return f.call(q,f.worker)
  }))
  assert.deepEqual(f.audit(),before)
})
test('escaped 512-byte payload fits and 513 bytes is denied',async t=>{
  const f=setup(t)
  assert.equal(f.send('dev-large','dev-a','\0'.repeat(513)).code,'Denied')
  assert.equal(f.send('dev-size','dev-a','\0'.repeat(512)).code,'Queued')
  const {id}=await dispatch(f.dir,f.call,(id,c)=>recipient(f.dir,id,c))
  assert.equal((await collect(f.dir,id,q=>f.call(q,f.collector))).code,'Accepted')
  assert.throws(()=>workspace(f.dir,id).put('fake','duplicate'),/EEXIST/)
})
test('corrupted acceptance cannot release its destination',async t=>{
  const f=setup(t);f.send()
  const {id}=await dispatch(f.dir,f.call,(id,c)=>recipient(f.dir,id,c))
  await collect(f.dir,id,q=>f.call(q,f.collector))
  f.send('dev-next')
  f.corrupt("UPDATE receipts SET body='{}'")
  assert.throws(f.reserve)
  assert.throws(()=>reopen(f.dir))
})
test('missing fixture guard blocks mutations without recreating state',t=>{
  const f=setup(t)
  fs.unlinkSync(path.join(f.dir,'fixture.id'))
  assert.throws(()=>f.send())
  assert.throws(()=>reopen(f.dir))
})

for(const field of ['body','nonce']) test('recovery rejects changed request '+field,async t=>{
  const f=setup(t);f.send()
  const {id}=await dispatch(f.dir,f.call,(id,c)=>recipient(f.dir,id,c))
  await collect(f.dir,id,q=>f.call(q,f.collector))
  const before=f.audit(),file=path.join(f.dir,id+'.req'),m=JSON.parse(fs.readFileSync(file))
  m[field]=(m[field][0]==='a'?'b':'a')+m[field].slice(1)
  fs.writeFileSync(file,JSON.stringify(m))
  await assert.rejects(collect(f.dir,id,q=>f.call(q,f.collector)),/Local request changed/)
  assert.deepEqual(f.audit(),before)
})

test('lost submission report reply leaves one collectible acknowledgment',async t=>{
  const f=setup(t);f.send()
  let id
  await assert.rejects(dispatch(f.dir,q=>{
    const r=f.call(q)
    if(q.op==='ReportSubmission'){assert.equal(r.code,'Submitted');throw Error('reply lost')}
    return r
  },(a,c)=>{id=a;recipient(f.dir,id,c)}),/reply lost/)
  const before=f.audit()
  for(let i=0;i<3;i++)assert.equal(f.call({op:'GetAttempt',attempt:id}).code,'Submitted')
  assert.deepEqual(f.audit(),before)
  f.restart()
  assert.equal(f.reserve().code,'Idle')
  await collect(f.dir,id,q=>f.call(q,f.collector))
  const after=f.audit()
  assert.equal(after.events.filter(e=>e.code==='Submitted').length,1)
  assert.equal(after.receipts.length,1)
  assert.equal(after.receipts[0].recovered_without_report,false)
})
test('five restarts beyond expiry retain a single uncertain attempt',t=>{
  const f=setup(t);f.send()
  const {v,g}=f.grant()
  for(let i=1;i<=5;i++){
    f.restart()
    const now=v.expires+i*86400000
    assert.equal(f.call(f.auth(v),peer(),now).code,'NotReserved')
    assert.equal(f.call({op:'ReserveNext'},peer(),now).code,'Idle')
    assert.deepEqual(f.call({op:'OpenAttempts'}).ids,[g.attempt])
  }
  assert.equal(f.audit().attempts.length,1)
})

test('missing attempt cannot silently release a destination',t=>{
  const f=setup(t);f.send();f.grant()
  f.send('dev-other')
  f.corrupt('DELETE FROM attempts')
  assert.throws(f.reserve)
  assert.throws(()=>reopen(f.dir))
})

test('combined restart, lost replies and competing reservations with 15 deliveries',async t=>{
  const f=setup(t)
  f.send('dev-held-a','dev-held-0')
  f.send('dev-held-b','dev-held-1')
  f.send('dev-lost','dev-b')
  const lost=f.grant().g.attempt
  f.send('dev-blocked','dev-b','blocked',500)
  for(let j=1;j<=15;j++){
    f.send('dev-item-'+j,'dev-a','Synthetic '+j,j)
    const p=peer()
    const {id}=await dispatch(f.dir,q=>{
      const result=f.call(q,p)
      if(q.op==='ReserveNext')assert.equal(f.reserve().code,'Idle')
      return result
    },(id,c)=>recipient(f.dir,id,c))
    if(j===4)f.restart()
    if(j===9) {
      await assert.rejects(collect(f.dir,id,q=>{
        const r=f.call(q,f.collector)
        if(q.op==='RelayAcceptance')throw Error('interrupted')
        return r
      }),/interrupted/)
      f.restart()
    }
    const r=await collect(f.dir,id,q=>f.call(q,peer()))
    assert.equal(r.code,j===9?'Delivered':'Accepted')
    assert.deepEqual(f.call({op:'OpenAttempts'}).ids,[lost])
  }
  const v=f.audit()
  assert.equal(v.attempts.length,16)
  assert.equal(v.receipts.length,15)
  assert.equal(new Set(v.receipts.map(r=>r.ack_sha256)).size,15)
  assert.equal(new Set(v.receipts.map(r=>r.submission_report)).size,15)
  assert.equal(v.messages.filter(m=>m.state==='Queued').length,3)
  assert.equal(v.events.filter(e=>e.code==='Submitted').length,15)
  assert.equal(f.reserve().code,'Idle')
})
