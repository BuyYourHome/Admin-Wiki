'use strict'
const test = require('node:test')
const assert = require('node:assert/strict')
const {prepare} = require('./prepare.cjs')
const {individual} = require('./worker.cjs')
const {peer} = require('../../demo.cjs')
const {recipient, workspace} = require('../../worker.cjs')
const authority = prepare()

function fixture(t) {
  let db = authority.create(), worker = individual(db), time = Date.now()
  const source = peer('dev-sender'), sent = [], identities = new Map()
  const {dir} = db
  t.after(() => db.close())
  function send(id, dest='dev-a') {
    const q = db.request(source,{op:'Send',id,dest,body:id},++time)
    assert.equal(q.code,'Queued')
    identities.set(id,{msg:id,dispatch:id,hash:q.hash,machine:source.machine})
  }
  function tick(callback) {
    return worker.tick((attempt,key) => {
      const request = JSON.parse(workspace(dir,attempt).read('req'))
      assert(!sent.includes(request.id), 'duplicate notification')
      sent.push(request.id)
      const ack = () => recipient(dir,attempt,key)
      if (callback) return callback(ack)
      ack()
    })
  }
  function start(dest,expected) {
    const actor = peer(dest)
    const items = db.request(actor,{op:'Work'}).items
    assert.equal(items.length,1)
    const [{state,body,...proof}] = items
    assert.equal(state,'Accepted')
    assert.equal(body,expected)
    assert.equal(db.request(actor,{op:'Processing',...proof}).code,'Processing')
    return (op='Completed') => {
      const result=db.request(actor,{op,...proof,summary:'result '+expected,
        evidence:'simulated',blocker:op==='Failed'?'test failure':''})
      assert.equal(result.code,op)
      return result.id
    }
  }
  function check(id,state='Completed') {
    const r=db.request(source,{op:'GetResult',...identities.get(id)})
    assert.equal(r.code,'Result')
    assert.equal(r.payload.parent_message_id,id)
    assert.equal(r.payload.body,'result '+id)
    assert.equal(r.payload.state,state)
  }
  function restart() {
    db.close()
    db=authority.reopen(dir)
    worker=individual(db)
  }
  const run = options => worker.run({...options, notify:(id,key)=>recipient(dir,id,key)})
  return {send,tick,start,check,restart,sent,run,audit:()=>db.audit()}
}

test('one running worker takes two later arrivals and returns both results',async t=>{
  const f=fixture(t), stop=new AbortController()
  let passes=0
  await f.run({signal:stop.signal,intervalMs:5,observe({sent,accepted}){
    assert(++passes<=12,'worker did not drain')
    if(passes===1){
      assert.equal(sent.code,'Idle')
      f.send('dev-one')
    }
    for(const item of accepted){
      const {msg}=f.audit().attempts.find(x=>x.id===item.id)
      if(msg==='dev-one'||msg==='dev-two'){
        const finish=f.start('dev-a',msg)
        if(msg==='dev-one')f.send('dev-two')
        finish()
      }
    }
    if(f.audit().receipts.length===4)stop.abort()
  }})
  f.check('dev-one')
  f.check('dev-two')
  assert.equal(f.audit().attempts.length,4)
})

test('new arrivals, idle recovery, newest first and independent progress',async t=>{
  const f=fixture(t)
  assert.equal((await f.tick()).sent.code,'Idle')
  f.send('dev-held','dev-held-0')
  f.send('dev-first')
  await f.tick()
  f.send('dev-older')
  assert.equal((await f.tick()).sent.code,'Idle') // Accepted
  const finish=f.start('dev-a','dev-first')
  f.restart()
  f.send('dev-side','dev-b')
  f.send('dev-newer')
  await f.tick()
  assert.deepEqual(f.sent,['dev-first','dev-side'])
  assert.equal((await f.tick()).sent.code,'Idle')
  const side=f.start('dev-b','dev-side')()
  await f.tick()
  assert.equal(f.sent.at(-1),side)
  assert.equal((await f.tick()).sent.code,'Idle')
  f.check('dev-side')
  finish()
  for(let i=0;i<3;i++)await f.tick()
  assert(f.sent.includes('dev-newer'))
  assert(!f.sent.includes('dev-older'))
  f.check('dev-first')
  f.start('dev-a','dev-newer')('Failed')
  for(let i=0;i<3;i++)await f.tick()
  f.check('dev-newer','Failed')
  f.start('dev-a','dev-older')()
  await f.tick()
  await f.tick()
  f.check('dev-older')
  assert.equal(f.audit().receipts.length,8)
  assert.deepEqual(f.audit().messages.filter(m=>m.state==='Queued').map(m=>m.id),['dev-held'])
})

test('submitted attempt survives restart and delayed acknowledgment without replay',async t=>{
  const f=fixture(t)
  f.send('dev-first')
  let late
  const {sent}=await f.tick(ack=>{late=ack})
  f.restart()
  f.send('dev-second')
  f.send('dev-other','dev-b')
  assert.deepEqual((await f.tick()).waiting,[sent.id])
  assert.deepEqual(f.sent,['dev-first','dev-other'])
  late()
  const next=await f.tick()
  assert.equal(next.accepted.length,2)
  assert.equal(next.sent.code,'Idle')
  assert.equal(f.audit().receipts.length,2)
})

test('interruption before report preserves uncertainty until matching evidence arrives',async t=>{
  const f=fixture(t)
  f.send('dev-first')
  let late
  await assert.rejects(f.tick(ack=>{late=ack;throw Error('interruption')}),/interruption/)
  f.restart()
  f.send('dev-next')
  assert.equal((await f.tick()).sent.code,'Idle')
  assert.equal(f.audit().attempts[0].status,'Uncertain')
  late()
  assert.equal((await f.tick()).accepted.length,1)
  assert.equal(f.audit().receipts[0].recovered_without_report,true)
  assert.deepEqual(f.sent,['dev-first'])
})
