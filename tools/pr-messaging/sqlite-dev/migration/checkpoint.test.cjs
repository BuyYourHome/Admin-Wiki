'use strict'
const test=require('node:test'),assert=require('node:assert/strict')
const {randomUUID}=require('node:crypto')
const {gzipSync}=require('node:zlib')
const {sha}=require('../authority.cjs')
const {allocate,record,head,recover}=require('./checkpoint.cjs')
const {baseline}=require('./state-chain.cjs')
const {drill}=require('./state-drill.cjs')
const slot=allocate(),objects=new Map(),pins=[],seals=[]
function io(pin,data){
  if(data){
    assert(!objects.has(pin.seq))
    objects.set(pin.seq,data)
  }
  assert(objects.has(pin.seq),'Missing backup')
  return objects.get(pin.seq)
}
let expected,run,seal
test.before(async()=>{
  expected=await drill(baseline(),io,(event,pin)=>{
    if(event==='published')return
    const result=record(slot,event,pin,io)
    if(event==='verified'){pins.push(pin);seals.push(result.seal)}
  })
  run=expected.head.run
  seal=seals.at(-1)
})
test('independent ledger verified all 15 generations and restores exact state',()=>{
  const r=recover(slot,run,seal,io)
  assert.equal(r.records,30)
  assert.equal(r.snapshot,expected.snapshot)
  assert.deepEqual(r.receipts,[expected.receipt])
  assert.equal(r.attempts.length,2)
  assert.equal(r.holds,2)
  assert.equal(r.dispatchAllowed,false)
})
test('entire backup replaced with valid older prefix cannot roll back witness',()=>{
  assert.throws(()=>recover(slot,run,seal,p=>{assert.equal(p.seq,14);throw Error('Missing latest')}),/Missing latest/)
  assert.throws(()=>recover(slot,run,seal,()=>objects.get(13)),/damaged/)
  assert.throws(()=>head(slot,run,seals[13]),/independent seal/)
})
test('missing intermediate backup and corruption both stop recovery',()=>{
  assert.throws(()=>recover(slot,run,seal,p=>p.seq===8?Buffer.alloc(0):io(p)),/damaged/)
  assert.throws(()=>recover(slot,run,seal,p=>p.seq===3?io(p).subarray(1):io(p)),/damaged/)
})
test('missing ledger, run swap and previous ledger rejected',()=>{
  assert.throws(()=>head(allocate(),run,seal))
  assert.throws(()=>head(slot,randomUUID(),seal),/Wrong/)
  const old=allocate()
  record(old,'intent',pins[0])
  record(old,'verified',pins[0],io)
  assert.throws(()=>head(old,run,seal),/independent seal/)
})
test('repeat, skip and cross-run extension refused',()=>{
  assert.throws(()=>record(slot,'verified',pins[14]),/intent/)
  assert.throws(()=>record(slot,'intent',pins[13]),/sequence/)
  assert.throws(()=>record(slot,'intent',{...pins[14],seq:16,stage:'state-0016'}),/sequence/)
  assert.throws(()=>record(slot,'intent',{...pins[14],run:randomUUID(),seq:15,stage:'state-0015'}),/Different/)
  assert.equal(head(slot,run,seal).records,30)
})
test('an intent without verification blocks fallback after restart',()=>{
  const d=allocate()
  record(d,'intent',pins[0])
  record(d,'verified',pins[0],io)
  record(d,'intent',pins[1])
  assert.throws(()=>record(d,'verified',pins[1],()=>{throw Error('offline')}),/offline/)
  assert.throws(()=>head(d,run,seals[0]),/Unresolved/)
  assert.throws(()=>record(d,'intent',pins[1]),/intent/)
  assert.throws(()=>record(d,'verified',pins[1],()=>objects.get(0)),/damaged/)
  assert.equal(record(d,'verified',pins[1],io).seal,seals[1])
})
test('an object with a matching digest but the wrong parent cannot advance',()=>{
  const d=allocate()
  record(d,'intent',pins[0])
  record(d,'verified',pins[0],io)
  const b=gzipSync(JSON.stringify({schema:'dev-states-1',run,seq:1,parent:'0'.repeat(64)}))
  const p={...pins[1],digest:sha(b)}
  record(d,'intent',p)
  assert.throws(()=>record(d,'verified',p,()=>b),/Broken backup link/)
  assert.throws(()=>head(d,run,seals[0]),/Unresolved/)
})
