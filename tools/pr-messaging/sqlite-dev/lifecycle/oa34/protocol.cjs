'use strict'
const assert=require('node:assert/strict')
const {randomUUID,randomBytes}=require('node:crypto')
const {DatabaseSync}=require('node:sqlite')
const path=require('node:path')
const {create,reopen,sha}=require('../authority.cjs')
const p=require('../policy.json')
const leg=[['sender','ReserveNext','Reserved'],['sender','AuthorizeAttempt','Granted'],
  ['sender','ReportSubmission','Submitted'],['collector','GetAttempt','Submitted'],
  ['collector','RelayAcceptance','Accepted'],['collector','GetAttempt','Delivered']]
const plan=[['source','Send','Queued'],...leg,['room','Processing','Processing'],
  ['room','Completed','Completed'],...leg,['source','GetResult','Result'],['collector','OpenAttempts','Open']]
function authority(run,sid){
  assert.match(run,/^[a-f0-9]{32}$/)
  assert.equal(sid,p.mode==='SIMULATED_CHECK'?'SIMULATED':'S-1-5-21-1521029673-3171984744-1536701252-1011')
  const db=create(),peers={}
  const file=path.join(db.dir,'synthetic.db')
  function confirmSource(write){
    const conn=new DatabaseSync(file,{readOnly:!write})
    try{
      if(write){
        conn.exec('PRAGMA synchronous=FULL; BEGIN IMMEDIATE; CREATE TABLE source_seen(run TEXT PRIMARY KEY, source TEXT, attempt TEXT, digest TEXT, principal TEXT)')
        conn.prepare('INSERT INTO source_seen VALUES(?,?,?,?,?)').run(run,p.source,legs[1].id,seen,p.principal)
        conn.exec('COMMIT')
      }else{
        const rows=conn.prepare('SELECT * FROM source_seen').all()
        assert.equal(rows.length,1)
        assert.deepEqual({...rows[0]},{run,source:p.source,attempt:legs[1].id,digest:seen,principal:p.principal})
      }
    }finally{conn.close()}
  }
  for(const [role,task] of Object.entries({sender:p.worker,collector:p.worker,source:p.source,room:p.target}))
    peers[role]={task,principal:p.principal,owner:p.owner,generation:p.generation,machine:p.machine,session:randomUUID()}
  for(const h of p.holds)assert.equal(db.request(peers.source,{op:'Send',id:h.task_id,dest:h.task_id,body:'Held'}).code,'Queued')
  let i=0,stopped=false,seen,nonce
  const legs=[p.first,p.second].map(binding=>({binding}))
  function handle(role,observed,envelope){
    assert(!stopped)
    try{
      assert.equal(observed,sid)
      assert.deepEqual(Object.keys(envelope).sort(),['q','run','seq'])
      assert.equal(envelope.run,run)
      assert.equal(envelope.seq,i)
      const [channel,op,code]=plan[i],q=envelope.q
      assert.equal(channel,role)
      assert.equal(q.op,op)
      const l=legs[i<9?0:1],b=l.binding
      const identity={msg:p.first.msg,dispatch:p.first.msg,hash:p.first.hash,machine:p.machine}
      if(op==='Send')assert.deepEqual(q,{op,id:p.first.msg,dest:p.target,body:p.task})
      if(op==='AuthorizeAttempt')assert.deepEqual(q,{op,...b,res:l.res,verification:p.mode})
      if(['GetAttempt','ReportSubmission','RelayAcceptance'].includes(op))assert.equal(q.attempt,l.id)
      if(op==='ReportSubmission')assert.match(q.reference,/^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/)
      if(op==='RelayAcceptance')assert.equal(q.reference,l.reference)
      if(role==='room')assert.deepEqual(q,{op,...identity,attempt:l.id,receiptHash:l.digest,
        ...(op==='Completed'?{summary:p.answer,blocker:'',evidence:'synthetic-utf8-sha256',nonce}:{})})
      if(op==='GetResult')assert.deepEqual(q,{op,...identity})
      if(op==='OpenAttempts')assert.deepEqual(q,{op,seen})
      const request={...q}
      if(op==='Completed')delete request.nonce
      const reply=db.request(peers[role],op==='OpenAttempts'?{op}:request)
      assert.equal(reply.code,code)
      if(code==='Processing'){
        nonce=randomBytes(32).toString('hex')
        reply.nonce=nonce
      }
      if(code==='Queued')assert.equal(reply.hash,b.hash)
      if(code==='Reserved'){
        for(const k of Object.keys(b))assert.equal(reply[k],b[k])
        l.res=reply.res
      }
      if(code==='Granted'){
        l.id=reply.attempt
        const check=reopen(db.dir)
        try{
          const a=check.audit().attempts.find(x=>x.id===l.id)
          assert(a&&a.msg===b.msg&&a.status==='Uncertain'&&a.report===null)
        }finally{check.close()}
      }
      if(op==='ReportSubmission')l.reference=q.reference
      if(op==='GetAttempt')assert.equal(reply.reference,l.reference)
      if(code==='Accepted')l.digest=sha(JSON.stringify(reply.receipt))
      if(code==='Delivered')assert.equal(reply.digest,l.digest)
      if(code==='Completed')assert.equal(reply.id,p.second.msg)
      if(code==='Result'){
        assert.equal(reply.receiptHash,l.digest)
        assert.equal(reply.hash,b.hash)
        assert.deepEqual(reply.payload,p.result)
        seen=sha([l.id,l.digest,b.msg,b.hash,p.answer].join('|'))
      }
      if(code==='Open'){
        assert.deepEqual(reply.ids,[])
        confirmSource(true)
        confirmSource(false)
      }
      return {seq:i++,run,reply}
    }catch(e){stopped=true;throw e}
  }
  function finish(){
    assert(!stopped&&i===plan.length)
    stopped=true
    const db2=reopen(db.dir)
    try{
      const a=db2.audit()
      confirmSource(false)
      assert.equal(a.messages.length,4)
      for(const h of p.holds)assert(a.messages.some(m=>m.dest===h.task_id&&m.state==='Queued'))
      assert.equal(a.attempts.length,2)
      assert.equal(a.receipts.length,2)
      for(const l of legs){
        assert(a.attempts.some(x=>x.id===l.id&&x.status==='Delivered'&&x.report===l.reference))
        assert.equal(sha(JSON.stringify(a.receipts.find(x=>x.attempt_id===l.id))),l.digest)
      }
      for(const code of ['Granted','Submitted','Accepted','Processing','Completed'])
        assert.equal(a.events.filter(x=>x.code===code).length,['Processing','Completed'].includes(code)?1:2)
      return {run,sid,legs,seen,held:2,businessActions:0}
    }finally{db2.close()}
  }
  return {dir:db.dir,handle,finish,close:()=>db.close()}
}
module.exports={authority,plan}
