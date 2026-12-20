'use strict'
const test=require('node:test'),assert=require('node:assert/strict')
const fs=require('node:fs'),path=require('node:path')
const {prepare}=require('./sharepoint-fixture.cjs')
const {preserve,inspect,audit}=require('./sharepoint-change.cjs')
const {vault,witness}=require('./recovery.cjs')
const {create}=require('../authority.cjs')
let base
test.before(async()=>{base=await prepare()})
function fork(){
  const db=create(),authority=db.dir
  db.close()
  for(const n of fs.readdirSync(base.local.authority))
    fs.copyFileSync(path.join(base.local.authority,n),path.join(authority,n))
  const plan={...base.plan,store:vault(),proof:witness()}
  for(const k of ['store','proof'])fs.cpSync(base.plan[k],plan[k],{recursive:true})
  return {plan,local:{...base.local,authority},attempt:base.attempt}
}
function storage(){
  const map=new Map(),writes=[]
  function io({stage},bytes){
    if(bytes){
      assert(!map.has(stage))
      map.set(stage,Buffer.from(bytes))
      writes.push(stage)
    }
    assert(map.has(stage),'Unavailable')
    return Buffer.from(map.get(stage))
  }
  return {map,writes,io}
}
for(const fault of ['decisionUnavailable','lostDecisionReply','beforeCommit','afterCommit','lostCheckpointReply','beforeSuccess','success']){
  test(fault,async()=>{
    const input=fork(),{map,writes,io}=storage(),pins={}
    const observe=(event,pin)=>{
      if(event==='reserved')pins[pin.stage]=pin
      if(event===fault)throw Error('Interrupted')
    }
    const run=preserve(input,(ref,bytes)=>{
      if(bytes&&ref.stage==='decision'&&fault==='decisionUnavailable')throw Error('Interrupted')
      const b=io(ref,bytes)
      if(bytes&&((ref.stage==='decision'&&fault==='lostDecisionReply')||
        (ref.stage==='checkpoint'&&fault==='lostCheckpointReply')))throw Error('Interrupted')
      return b
    },observe)
    if(fault==='success')assert.equal((await run).code,'Accepted')
    else await assert.rejects(run,/Interrupted/)
    const current=audit(input.local)
    assert.equal(current.receipts.length,['decisionUnavailable','lostDecisionReply','beforeCommit'].includes(fault)?0:1)
    assert.equal(current.attempts.length,2)
    assert.equal(current.events.filter(e=>e.op==='ReportSubmission').length,1)
    const pin=pins.checkpoint??pins.decision
    if(fault==='decisionUnavailable'){
      assert.throws(()=>inspect(pin,io),/Unavailable/)
      assert.throws(()=>inspect(pins.baseline,io),/No sealed/)
      return
    }
    const count=writes.length
    const r=inspect(pin,io)
    assert.equal(r.state.receipts[0].attempt_id,input.attempt)
    if(current.receipts.length)assert.deepEqual(r.state,current)
    if(fault==='lostCheckpointReply')assert.deepEqual(inspect(pin,io).state,r.state)
    assert.equal(writes.length,count)
    map.get('decision')[0]^=1
    assert.throws(()=>inspect(pin,io),/Object mismatch/)
    assert.deepEqual(audit(input.local),current)
  })
}
