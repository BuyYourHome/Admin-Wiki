'use strict'
const test=require('node:test'),assert=require('node:assert/strict')
const {baseline,start,restore}=require('./state-chain.cjs')
const {drill}=require('./state-drill.cjs')
const {peer}=require('../demo.cjs')
const {binding}=require('../worker.cjs')
let archive
test.before(()=>{archive=baseline()})
function storage(){
  const data=new Map()
  function io({seq},b){
    if(b){
      assert(!data.has(seq),'Duplicate publication')
      data.set(seq,Buffer.from(b))
    }
    assert(data.has(seq),'Missing generation')
    return Buffer.from(data.get(seq))
  }
  return {data,io}
}
test('exact chain and repeat restoration after loss of local state',async()=>{
  const {data,io}=storage()
  const result=await drill(archive,io)
  const r=restore(result.head,io)
  assert.equal(r.snapshot,result.snapshot)
  assert.equal(r.seq,14)
  assert.deepEqual(r.receipts,[result.receipt])
  assert.equal(r.attempts.find(a=>a.status==='Delivered').id,result.attempt)
  assert.equal(r.attempts.filter(a=>a.status==='Uncertain').length,1)
  assert.equal(r.attempts.length,2)
  assert.equal(r.submissions,1)
  assert.equal(r.dispatchAllowed,false)
  assert.deepEqual(r.reservations.sort(),['Consumed','Consumed','Expired','Released'])
  const again=restore(result.head,io)
  assert.deepEqual({...again,reservations:again.reservations.sort()},r)
  assert.equal(data.size,15)
  for(const seq of [0,9,13,14]){
    const original=data.get(seq)
    data.delete(seq)
    assert.throws(()=>restore(result.head,io),/Missing generation/)
    data.set(seq,original.subarray(1))
    assert.throws(()=>restore(result.head,io),/damaged/)
    data.set(seq,original)
  }
  data.set(14,data.get(13))
  assert.throws(()=>restore(result.head,io),/damaged/)
})
for(const seq of [0,1,4,5,7,9,13,14]){
  test('no response on lost publication reply at '+seq,async()=>{
    const {io,data}=storage()
    let pin
    await assert.rejects(drill(archive,(p,b)=>{
      const result=io(p,b)
      if(p.seq===seq){pin=p;throw Error('Reply lost')}
      return result
    }),/Reply lost/)
    assert.equal(data.size,seq+1)
    const r=restore(pin,io)
    assert.equal(r.seq,seq)
    assert.equal(r.submissions,seq>=13?1:0)
    assert.equal(r.receipts.length,seq===14?1:0)
    assert.equal(r.attempts.length,seq>=13?2:seq>=9?1:0)
    if(seq>=9)assert.equal(r.attempts.find(x=>x.msg==='dev-lost').status,'Uncertain')
    assert.equal(data.size,seq+1)
  })
}
test('poll expires the old reservation and protects the new one in the same generation',()=>{
  const {io}=storage(),a=start(archive,io),w=peer()
  const rpc=(q,t)=>a.request(w,q,t)
  const id='dev-expire'
  a.request(peer('dev-sender'),{op:'Send',dest:'dev-a',body:'Synthetic',id},1)
  const v=rpc({op:'ReserveNext'},2)
  const old=a.head()
  const next=rpc({op:'ReserveNext'},v.expires)
  assert.equal(next.code,'Reserved')
  assert.equal(a.head().seq,old.seq+1)
  assert.deepEqual(restore(a.head(),io).reservations.sort(),['Expired','Reserved'])
  assert.equal(rpc({op:'AuthorizeAttempt',res:v.res,...binding(v),verification:'FAKE_ONLY'},v.expires).code,'NotReserved')
})
for(const fault of ['offline','corrupt','lost','published']){
  test('no grant or second request after '+fault,()=>{
    const {io}=storage(),w=peer()
    let pin,grants=0
    const a=start(archive,(p,b)=>{
      if(p.seq!==3)return io(p,b)
      pin=p
      if(fault==='offline')throw Error('Offline')
      const r=io(p,b)
      if(fault==='lost')throw Error('Lost')
      return fault==='corrupt'?r.subarray(1):r
    },(event,p)=>{if(fault==='published'&&p.seq===3&&event==='published')throw Error('Stopped')})
    a.request(peer('dev-sender'),{op:'Send',id:'dev-msg',dest:'dev-a',body:'Synthetic'})
    const v=a.request(w,{op:'ReserveNext'})
    const q={op:'AuthorizeAttempt',res:v.res,...binding(v),verification:'FAKE_ONLY'}
    assert.throws(()=>{if(a.request(w,q).code==='Granted')grants++},/Offline|Lost|Readback mismatch|Stopped/)
    assert.throws(()=>a.request(w,q),/Reconciliation required/)
    assert.equal(grants,0)
    if(fault==='offline')assert.throws(()=>restore(pin,io),/Missing generation/)
    else {
      const r=restore(pin,io)
      assert.equal(r.attempts[0].status,'Uncertain')
      assert.equal(r.submissions,0)
    }
  })
}
