'use strict'
// Offline single-writer fixture. The authority validates the original ack once
// on a private copy. Only the sealed decision can advance the durable G1 copy.
const assert=require('node:assert/strict')
const {DatabaseSync}=require('node:sqlite')
const {sha}=require('../authority.cjs')
const {readRows,rows,checkAck,checkRequest,acceptanceOnly}=require('./recovery-checks.cjs')

function change(file,attempt,ack,parent){
  const state=rows(file)
  assert.equal(state.receipts.length,1)
  const receipt=state.receipts[0]
  assert.equal(receipt.attempt,attempt)
  const event=state.events.at(-1)
  return {version:1,parent,attempt,ack:ack.toString('base64'),body:receipt.body,
    event:{...event,seq:String(event.seq)}}
}
function validate(file,delta,req,ack){
  const state=rows(file)
  const a=state.attempts.find(x=>x.id===delta.attempt)
  assert(a&&a.status==='Submitted'&&a.report!==null,'Expected exact submitted attempt')
  const m=state.messages.find(x=>x.id===a.msg)
  checkRequest(req,a,m)
  checkAck(ack,req,a)
  const r=JSON.parse(delta.body)
  assert.equal(r.ack_sha256,sha(ack))
  assert.equal(r.attempt_id,a.id)
  assert.equal(delta.ack,ack.toString('base64'))
  return state
}
function apply(file,delta,req,ack){
  const before=validate(file,delta,req,ack)
  const r=JSON.parse(delta.body),e=delta.event
  const db=new DatabaseSync(file)
  try{
    db.exec('PRAGMA trusted_schema=OFF; PRAGMA foreign_keys=ON; PRAGMA synchronous=FULL; BEGIN IMMEDIATE')
    const one=(sql,...args)=>assert.equal(db.prepare(sql).run(...args).changes,1)
    one("UPDATE attempts SET status='Delivered' WHERE id=? AND msg=? AND status='Submitted'",delta.attempt,r.message_id)
    one("UPDATE messages SET state='Accepted' WHERE id=? AND state='AttemptAuthorized'",r.message_id)
    one('INSERT INTO receipts VALUES(?,?,?)',r.message_id,delta.attempt,delta.body)
    one('INSERT INTO accepted VALUES(?,?)',delta.attempt,sha(delta.body))
    one('INSERT INTO events VALUES(?,?,?,?,?,?,?)',BigInt(e.seq),e.op,e.actor,e.principal,e.attempt,e.report,e.code)
    acceptanceOnly(before,readRows(db))
    db.exec('COMMIT')
  }finally{db.close()}
}
module.exports={change,apply}
