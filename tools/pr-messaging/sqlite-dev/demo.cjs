'use strict'
const {fork}=require('node:child_process')
const {randomUUID}=require('node:crypto')
const fs=require('node:fs')
const path=require('node:path')
const assert=require('node:assert/strict')
const {create,reopen}=require('./authority.cjs')
const policy=require('./policy.json')

function peer(task=policy.worker) {
  const {principal,machine,owner,generation}=policy
  return {principal,machine,owner,generation,task,session:randomUUID()}
}

function launch(db,role,options={}) {
  const transport=peer()
  return new Promise((resolve,reject)=>{
    const child=fork(path.join(__dirname,'worker.cjs'),[],{
      execArgv:[],windowsHide:true,stdio:['ignore','ignore','inherit','ipc'],timeout:30000
    })
    let grant,answer,problem
    child.on('error',reject)
    child.on('exit',code=>{
      if(code!==0 || problem || !answer) reject(problem||Error('Child stopped without confirmation'))
      else resolve(answer)
    })
    child.on('message',async ({q,result,error})=>{
      try {
        if(error) throw Error('Child failed')
        if(result){answer=result;return}
        const allowed={worker:['ReserveNext','AuthorizeAttempt','ReportSubmission','FakeRecipient'],
          collector:['GetAttempt','RelayAcceptance'],recipient:[]}
        assert(allowed[role].includes(q.op))
        if(q.op==='FakeRecipient') {
          assert(grant && grant.attempt===q.attempt && grant.challenge===q.notice)
          grant=null
          child.send(await launch(db,'recipient',{id:q.attempt,challenge:q.notice}))
          return
        }
        const reply=db.request(transport,q)
        if(reply.code==='Granted'){
          const copy=reopen(db.dir)
          try {
            const entry=copy.audit().attempts.find(t=>t.id===reply.attempt)
            assert(entry && entry.status==='Uncertain' && entry.report===null)
          } finally {copy.close()}
          grant=reply
        }
        child.send(reply)
      } catch(e) {problem=e;if(child.connected)child.send({error:true})}
    })
    child.send({role,dir:db.dir,...options})
  })
}
async function demo() {
  let db=create()
  try {
    const send=(id,dest,now)=>db.request(peer('dev-sender'),{op:'Send',id,dest,body:'Synthetic status only'},now)
    send('dev-held-a','dev-held-0',1)
    send('dev-held-b','dev-held-1',2)
    assert.equal((await launch(db,'worker')).code,'Idle')
    send('dev-older','dev-a',3)
    send('dev-newer','dev-a',4)
    const receipts=[]
    for(const expected of ['dev-newer','dev-older']){
      const pair=await Promise.all([launch(db,'worker'),launch(db,'worker')])
      assert.equal(pair.filter(x=>x.code==='Idle').length,1)
      const {id}=pair.find(x=>x.code==='Submitted')
      assert.equal(db.audit().attempts.find(t=>t.id===id).msg,expected)
      const dir=db.dir
      db.close()
      db=reopen(dir)
      const first=await launch(db,'collector',{id})
      const before=db.audit()
      const again=await launch(db,'collector',{id})
      assert.equal(first.digest,again.digest)
      assert.deepEqual(db.audit(),before)
      receipts.push(first)
    }
    const final=db.audit()
    assert.equal(final.attempts.length,2)
    assert.equal(final.receipts.length,2)
    assert.equal(final.messages.filter(m=>m.state==='Queued').length,2)
    assert.equal(fs.readdirSync(db.dir).filter(x=>x.endsWith('.fake')).length,2)
    assert.equal((await launch(db,'worker')).code,'Idle')
    return {version:policy.version,mode:policy.mode,receipts,held:2,businessResults:0}
  } finally {db.close()}
}
module.exports={peer,demo}
if(require.main===module) demo().then(console.log).catch(e=>{console.error(e);process.exitCode=1})
