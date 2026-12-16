'use strict'
const assert=require('node:assert/strict')
const {DatabaseSync}=require('node:sqlite')
const {sha}=require('../authority.cjs')
const policy=require('../policy.json')
const tables=['messages','reservations','attempts','receipts','permanent','config','events','accepted']
function rows(file){
  const db=new DatabaseSync(file,{readOnly:true})
  try{
    db.exec('PRAGMA trusted_schema=OFF; BEGIN')
    return readRows(db)
  }finally{db.close()}
}
function readRows(db){
  const schema=db.prepare('SELECT type,name,sql FROM sqlite_schema ORDER BY type,name').all()
  assert.deepEqual(schema.filter(r=>r.type==='table').map(r=>r.name),[...tables].sort())
  const result={schema}
  for(const name of tables){
    const query=db.prepare('SELECT * FROM '+name+' ORDER BY 1')
    query.setReadBigInts(true)
    result[name]=query.all()
  }
  return result
}
function checkRequest(data,a,m){
  const canonical=Buffer.from(JSON.stringify({id:m.id,dispatch:m.dispatch,dest:m.dest,machine:m.machine,
    hash:m.hash,attempt:a.id,body:JSON.parse(m.payload).body,nonce:a.request_nonce}))
  assert(data?.equals(canonical),'Request bytes differ from committed payload or nonce')
}
function checkAck(data,request,a){
  const proof=data.subarray(9,73).toString()
  assert(/^[a-f0-9]{64}$/.test(proof)&&sha(proof)===a.delivery_digest,'Invalid delivery proof')
  assert(data.equals(Buffer.concat([Buffer.from('Accepted|'+proof+'|'),request])),'Invalid acknowledgment bytes')
}
function acceptanceOnly(before,after){
  // Build the only permitted row changes from G1 plus the validated receipt.
  assert.equal(before.receipts.length,0)
  assert.equal(before.accepted.length,0)
  assert.equal(after.receipts.length,1)
  const {body}=after.receipts[0],r=JSON.parse(body)
  const a=before.attempts.find(x=>x.id===r.attempt_id)
  assert(a&&a.status==='Submitted'&&a.report!==null)
  const m=before.messages.find(x=>x.id===a.msg)
  assert.equal(m.state,'AttemptAuthorized')
  assert(Number.isSafeInteger(r.accepted_at))
  const expected={attempt_id:a.id,message_id:m.id,dispatch_id:m.dispatch,payload_hash:m.hash,task_id:m.dest,
    machine:m.machine,declared_pr_id:m.dest,authenticated_principal:policy.principal,reported_by:policy.worker,
    via:'workspace-collector',recipient_turn:null,prior_status:'Submitted',submission_report:a.report,
    recovered_without_report:false,ack_sha256:r.ack_sha256,accepted_at:r.accepted_at}
  assert.equal(body,JSON.stringify(expected))
  a.status='Delivered'
  m.state='Accepted'
  const row=fields=>Object.assign(Object.create(null),fields)
  before.receipts.push(row({msg:m.id,attempt:a.id,body}))
  before.accepted.push(row({attempt:a.id,digest:sha(body)}))
  before.events.push(row({seq:before.events.at(-1).seq+1n,op:'RelayAcceptance',actor:policy.worker,
    principal:policy.principal,attempt:a.id,report:a.report,code:'Accepted'}))
  assert.deepEqual(after,before,'Unexpected persisted change')
}
module.exports={readRows,rows,checkRequest,checkAck,acceptanceOnly}
