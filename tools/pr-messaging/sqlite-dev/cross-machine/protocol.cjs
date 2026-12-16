'use strict'
const assert = require('node:assert/strict')
const {randomUUID} = require('node:crypto')
const {create,reopen,sha} = require('../authority.cjs')
const p = require('../policy.json')

// The bridge assigns a channel from its own connection count, never the JSON body.
const plan = [
  ['sender','ReserveNext','Reserved'],
  ['sender','AuthorizeAttempt','Granted'],
  ['sender','ReportSubmission','Submitted'],
  ['collector','GetAttempt','Submitted'],
  ['collector','RelayAcceptance','Accepted'],
  ['collector','GetAttempt','Delivered'],
  ['collector','OpenAttempts','Open']
]
function authority(run,transportSid) {
  assert.match(run,/^[a-f0-9]{32}$/)
  assert.equal(p.mode,'FAKE_ONLY')
  const db=create(), msg='dev-link-'+run
  const makePeer=task=>({task,session:randomUUID(),principal:p.principal,
    machine:p.machine,owner:p.owner,generation:p.generation})
  const peers={sender:makePeer(p.worker),collector:makePeer(p.worker)}
  const sender=makePeer('dev-sender')
  let index=0, key, digest, stopped=false
  try {
    for(const [id,dest] of [[msg,'dev-a'],['dev-held-a','dev-held-0'],['dev-held-b','dev-held-1']]){
      assert.equal(db.request(sender,{op:'Send',id,dest,body:'Synthetic status only'}).code,'Queued')
    }
  } catch(e) {db.close(); throw e}
  function handle(channel,observedSid,envelope) {
    assert(!stopped)
    try {
      assert.equal(observedSid,transportSid)
      assert.deepEqual(Object.keys(envelope).sort(),['q','run','seq'])
      const {q,seq}=envelope
      assert.equal(run,envelope.run)
      assert.equal(seq,index)
      const [role,op,code]=plan[index]
      assert.equal(channel,role)
      assert.equal(q.op,op)
      if(index>=2 && index<=5) assert.equal(q.attempt,key)
      const before=index>=5?db.audit():null
      const reply=db.request(peers[role],q)
      assert.equal(reply.code,code)
      if(index===0) assert(reply.msg===msg && reply.dest==='dev-a')
      if(index===1) {
        key=reply.attempt
        const copy=reopen(db.dir)
        try {
          const rows=copy.audit().attempts
          assert(rows.length===1 && rows[0].id===key && rows[0].msg===msg &&
            rows[0].status==='Uncertain' && rows[0].report===null)
        } finally {copy.close()}
      }
      if(index===4) digest=sha(JSON.stringify(reply.receipt))
      if(index===5) assert.equal(reply.digest,digest)
      if(index===6) assert.deepEqual(reply.ids,[])
      if(before) assert.deepEqual(db.audit(),before)
      index++
      return {seq,run,reply}
    } catch(e) {stopped=true;throw e}
  }
  function finish() {
    assert(!stopped && index===plan.length)
    const {messages,attempts,receipts,events}=db.audit()
    assert.equal(attempts.length,1)
    assert.equal(receipts.length,1)
    assert(attempts[0].id===key && attempts[0].status==='Delivered')
    assert(receipts[0].submission_report===attempts[0].report)
    assert.equal(sha(JSON.stringify(receipts[0])),digest)
    assert.equal(messages.filter(m=>m.state==='Queued' && m.dest.startsWith('dev-held-')).length,2)
    assert(messages.some(m=>m.id===msg && m.state==='Accepted'))
    for(const code of ['Granted','Submitted','Accepted']) assert.equal(events.filter(e=>e.code===code).length,1)
    stopped=true
    return {run,transportSid,attempt:key,reference:attempts[0].report,digest,held:2,businessResults:0}
  }
  return {dir:db.dir,handle,finish,audit:db.audit,close:db.close}
}
module.exports={authority,plan}
