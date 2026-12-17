'use strict'
const test=require('node:test')
const assert=require('node:assert/strict')
const fs=require('node:fs')
const os=require('node:os')
const path=require('node:path')
const {randomBytes}=require('node:crypto')
const {authority}=require('./protocol.cjs')
const {dispatch,collect,recipient,binding}=require('../worker.cjs')

function setup(t){
  const run=randomBytes(16).toString('hex'), sid='SIMULATED'
  const host=authority(run,sid)
  t.after(()=>host.close())
  let seq=0
  const send=role=>q=>host.handle(role,sid,{run,seq:seq++,q}).reply
  return {run,host,sender:send('sender'),collector:send('collector')}
}

for(const [name,change] of [
  ['unapproved transport',x=>x.sid='wrong'],
  ['caller-supplied identity',x=>x.frame.q.principal='SIMULATED'],
  ['stale run',x=>x.frame.run='0'.repeat(32)],
  ['out-of-order request',x=>x.frame.seq=1],
  ['wrong channel',x=>x.role='collector'],
  ['unexpected operation',x=>x.frame.q.op='Send']
]) test(name+' fails closed before reservation',t=>{
  const {run,host,sender}=setup(t)
  const before=host.audit()
  const x={role:'sender',sid:'SIMULATED',frame:{run,seq:0,q:{op:'ReserveNext'}}}
  change(x)
  assert.throws(()=>host.handle(x.role,x.sid,x.frame))
  assert.throws(()=>sender({op:'ReserveNext'}))
  assert.deepEqual(host.audit(),before)
})

test('lost grant remains uncertain, duplicate frame grants nothing',t=>{
  const {run,host,sender}=setup(t)
  const v=sender({op:'ReserveNext'})
  const q={op:'AuthorizeAttempt',res:v.res,...binding(v),verification:'FAKE_ONLY'}
  sender(q)
  const before=host.audit()
  assert.equal(before.attempts.length,1)
  assert.equal(before.attempts[0].status,'Uncertain')
  assert.throws(()=>host.handle('sender','SIMULATED',{seq:1,run,q}))
  assert.deepEqual(host.audit(),before)
})

test('separate workspace, one receipt and no second write on readback',async t=>{
  const {host,sender,collector}=setup(t)
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'dev-link-'))
  const {id}=await dispatch(dir,sender,(key,notice)=>recipient(dir,key,notice))
  assert.deepEqual(fs.readdirSync(dir).sort(),['ack','fake','req'].map(ext=>id+'.'+ext))
  const r=await collect(dir,id,collector)
  const before=host.audit()
  const x=collector({op:'GetAttempt',attempt:id})
  assert.equal(x.digest,r.digest)
  assert.deepEqual(collector({op:'OpenAttempts'}).ids,[])
  assert.equal(host.finish().digest,r.digest)
  assert.deepEqual(host.audit(),before)
  assert.throws(()=>sender({op:'ReserveNext'}))
})
