'use strict'
const fs=require('node:fs')
const path=require('node:path')
const assert=require('node:assert/strict')
const {randomUUID}=require('node:crypto')
const {sha}=require('./authority.cjs')

function workspace(root,id) {
  assert.match(id,/^lt-[a-f0-9-]{36}$/)
  const file=ext=>path.join(root,id+'.'+ext)
  return {
    read:ext=>fs.readFileSync(file(ext)),
    put(ext,data) {
      const fd=fs.openSync(file(ext),'wx')
      try { fs.writeFileSync(fd,data); fs.fsyncSync(fd) } finally { fs.closeSync(fd) }
    }
  }
}
function binding({msg,dest,dispatch,hash,machine}) {
  return {msg,dest,dispatch,hash,machine}
}
// Test-only adapter. CreateNew makes a second invocation observable.
function fake(root,grant,reservation) {
  const request=Buffer.from(grant.request,'base64')
  const m=JSON.parse(request)
  assert.equal(grant.attempt,'lt-'+reservation.res)
  assert.equal(m.attempt,grant.attempt)
  assert.deepEqual(binding({...m,msg:m.id}),binding(reservation))
  const files=workspace(root,m.attempt)
  files.put('req',request)
  const reference=randomUUID()
  files.put('fake',reference)
  return reference
}
function recipient(root,id,challenge) {
  const files=workspace(root,id)
  const request=files.read('req')
  assert.equal(JSON.parse(request).attempt,id)
  files.put('ack',Buffer.concat([Buffer.from('Accepted|'+challenge+'|'),request]))
}
async function collect(root,id,rpc) {
  const state=await rpc({op:'GetAttempt',attempt:id})
  assert(['Uncertain','Submitted','Delivered'].includes(state.code))
  const files=workspace(root,id)
  const req=files.read('req'), ack=files.read('ack'), local=JSON.parse(req)
  assert.equal(local.attempt,id)
  assert(ack.length===74+req.length && ack.subarray(74).equals(req),'Local request changed')
  assert(/^Accepted\|[0-9a-f]{64}\|$/.test(ack.subarray(0,74).toString()))
  assert.deepEqual(binding({...local,msg:local.id}),binding(state))
  if(state.reference!==null) assert.equal(files.read('fake').toString(),state.reference)
  const result=state.code==='Delivered'?state:await rpc({
    op:'RelayAcceptance',...binding(state),attempt:id,declared:local.dest,
    reference:state.reference,original:sha(req),ack:ack.toString('base64'),ackDigest:sha(ack)
  })
  const r=result.receipt
  assert(['Accepted','AlreadyAccepted','Delivered'].includes(result.code))
  assert(r.attempt_id===id && r.ack_sha256===sha(ack) && r.payload_hash===local.hash)
  assert(r.task_id===local.dest && r.message_id===local.id && r.dispatch_id===local.dispatch)
  assert(r.machine===local.machine && r.submission_report===state.reference)
  if(result.code==='Delivered') assert.equal(sha(JSON.stringify(r)),result.digest)
  return {id,code:result.code,reference:r.submission_report,digest:sha(JSON.stringify(r))}
}
async function dispatch(root,rpc,deliver) {
  const v=await rpc({op:'ReserveNext'})
  if(v.code==='Idle') return {code:'Idle'}
  assert.equal(v.code,'Reserved')
  const g=await rpc({op:'AuthorizeAttempt',res:v.res,...binding(v),verification:'FAKE_ONLY'})
  assert.equal(g.code,'Granted')
  const reference=fake(root,g,v)
  await deliver(g.attempt,g.challenge)
  const report=await rpc({op:'ReportSubmission',attempt:g.attempt,...binding(v),reference,token:g.token})
  assert.equal(report.code,'Submitted')

  return {id:g.attempt,code:'Submitted'}
}
module.exports={dispatch,recipient,collect,binding,fake,workspace}

// One role per child. No host, shell command, external paths or CLI in the protocol.
if(require.main===module) {
  const ask=q=>new Promise((resolve,reject)=>{
    process.once('message',answer=>answer.error?reject(Error('Authority unavailable')):resolve(answer))
    process.send({q})
  })
  process.once('message',async ({role,dir,id,challenge})=>{
    try {
      let result
      if(role==='worker') result=await dispatch(dir,ask,(attempt,notice)=>ask({op:'FakeRecipient',attempt,notice}))
      else if(role==='recipient') {recipient(dir,id,challenge);result={code:'Acknowledged'}}
      else if(role==='collector') result=await collect(dir,id,ask)
      else throw Error('Invalid role')
      process.send({result})
    } catch { process.send({error:true}) }
    finally { process.disconnect() }
  })
}
