'use strict'
// Development-only, closed inventory. No queue reader, dispatch writer or promotion path.
const fs=require('node:fs'), os=require('node:os'), path=require('node:path')
const {DatabaseSync}=require('node:sqlite')
const assert=require('node:assert/strict')
const {fixture,sha,registryMatches}=require('./fixture.cjs')
const json=JSON.stringify
const schema=fs.readFileSync(path.join(__dirname,'stage.sql'),'utf8')
const pin='9bd2bb47fbe8ecc59b2c3fe3c663d8ce2158c7cc40486712732058db28bdf9c8'
function reference(){
  const ref=fixture()
  assert.equal(sha(json(ref)),pin,'Fixture revision mismatch')
  return ref
}
function inspect(r){
  const {message_type,parent_message_id,source,destination,authorization,references,payload}=r
  assert(payload.synthetic_test===true && authorization.business_action_authorized===false)
  const hash=sha(json({message_type:message_type??'',parent_message_id:parent_message_id??'',
    source,destination,authorization,references,payload}))
  const problems=[]
  if(hash!==r.payload_hash)problems.push('hash')
  if(!r.dispatch_id)problems.push('dispatch')
  if(!message_type)problems.push('type')
  if(!authorization.authorized_by||!authorization.instruction)problems.push('authorization')
  if(!registryMatches(destination))problems.push('route')
  assert(r.authoritative===true && r.attempt_count===r.attempts.length && r.max_attempts>0)
  assert.equal(Boolean(r.receipt),['Accepted','Processing','Completed','Blocked','Needs Wes','Rejected as Wrong Room'].includes(r.state))
  let binding='None'
  if(r.receipt){
    const fields=['message_id','dispatch_id','payload_hash']
    const same=actor=>['machine','task_id','project_room'].every(k=>actor?.[k]===destination[k])
    const direct=fields.some(k=>Object.hasOwn(r.receipt,k))
    const bound=direct?fields.every(k=>r.receipt[k]===r[k]):
      r.events.filter(e=>e.event==='Accepted'&&same(e.actor)).length===1
    binding=bound&&same(r.receipt)&&r.dispatch_id&&hash===r.payload_hash&&
      Number.isFinite(Date.parse(r.receipt.accepted_at_utc))?(direct?'Direct':'Legacy event'):'Unverified'
    if(binding==='Unverified')problems.push('receipt')
  }
  if(r.result)assert(r.result.state===r.state&&r.result.machine===destination.machine&&
    Date.parse(r.result.completed_at_utc)>=Date.parse(r.receipt.accepted_at_utc))
  return {binding,problems}
}
function project(input){
  const ref=reference()
  // Parse only inert JSON data once. A caller cannot change a row between checks.
  input=JSON.parse(json(input))
  const expected=new Map(ref.rows.map(x=>[JSON.parse(x.raw).message_id,x]))
  assert.equal(input.rows.length,expected.size,'Incomplete inventory')
  assert.deepEqual(input.holds,ref.holds,'Hold register mismatch')
  const records=[],history=[],holds=[]
  for(const row of input.rows){
    const r=JSON.parse(row.raw),id=r.message_id
    assert(expected.has(id),'Unknown or repeat identity')
    assert.deepEqual(row,expected.get(id),'Source drift')
    expected.delete(id)
    const {binding,problems}=inspect(r)
    const hold=ref.holds.find(h=>h.message_id===id)
    const disposition=hold?'PERMANENT':problems.length?'QUARANTINE':r.result?'HISTORY':'REVIEW'
    assert.equal(row.review==='parent',Boolean(r.result))
    if(hold){
      for(const k of ['message_id','dispatch_id','payload_hash'])assert.equal(hold[k],r[k])
      for(const k of ['task_id','machine','project_room'])assert.equal(hold[k],r.destination[k])
      assert(!r.receipt&&!r.result&&!problems.length)
      if(hold.disposition==='unknown')assert(!r.attempt_count&&!hold.marker&&hold.phase==='planned')
      else assert(hold.disposition==='submitted'&&hold.marker&&hold.phase==='submitted'&&
        r.attempts.some(t=>t.attempt_id===hold.attempt_id&&t.outcome==='Pending'))
      holds.push([hold.task_id,id,hold.attempt_id,json(hold)])
    }
    records.push([id,r.dispatch_id,r.parent_message_id,Buffer.from(row.raw),sha(row.raw),r.payload_hash,
      r.destination.machine,r.destination.task_id,r.state,r.attempt_count,r.max_attempts,
      row.review,binding,json(problems),disposition])
    r.attempts.forEach((a,i)=>history.push([id,i,a.attempt_id,a.outcome,json(a)]))
  }
  assert.equal(holds.length,2)
  return {records,history,holds,seal:[[1,pin]]}
}
function temp(){
  const root=path.resolve(os.tmpdir())
  if(process.platform==='win32')assert.match(root,/^[a-z]:\\/i,'Local development temp required')
  return fs.realpathSync(root)
}
function location(dir,create){
  assert.equal(path.dirname(dir),temp())
  assert.match(path.basename(dir),/^prmsg-stage-[a-zA-Z0-9]{6}$/)
  assert.equal(fs.realpathSync(dir),dir)
  const file=path.join(dir,'history.db')
  if(create){
    assert.deepEqual(fs.readdirSync(dir),[])
    fs.closeSync(fs.openSync(file,'wx'))
  }else{
    assert.deepEqual(fs.readdirSync(dir),['history.db'],'Unexpected or interrupted staging files')
    const s=fs.lstatSync(file)
    assert(s.isFile()&&s.nlink===1&&s.size>0,'Invalid staging file')
  }
  return file
}
function schemaRows(db){
  return db.prepare('SELECT type,name,sql FROM sqlite_schema ORDER BY type,name').all()
}
function audit(db){
  const blank=new DatabaseSync(':memory:')
  try{blank.exec(schema);assert.deepEqual(schemaRows(db),schemaRows(blank),'Schema drift')}finally{blank.close()}
  assert.equal(db.prepare('PRAGMA integrity_check').get().integrity_check,'ok')
  assert.equal(db.prepare('PRAGMA foreign_key_check').all().length,0)
  const expected=project(reference())
  for(const [table,rows] of Object.entries(expected)){
    const actual=db.prepare('SELECT * FROM '+table).all().map(r=>Object.values(r).map(v=>
      v instanceof Uint8Array?Buffer.from(v):v))
    const sorted=list=>list.sort((a,b)=>Buffer.compare(Buffer.from(json(a.slice(0,2))),Buffer.from(json(b.slice(0,2)))))
    assert.deepEqual(sorted(actual),sorted(rows),'Evidence mismatch in '+table)
  }
  const summary=db.prepare("SELECT review='parent' AS context, disposition,count(*) AS n FROM records GROUP BY 1,2 ORDER BY 1,2").all()
  return {summary,records:expected.records.length,attempts:expected.history.length,holds:expected.holds.length}
}
function reopen(dir,input=reference()){
  project(input)
  const db=new DatabaseSync(location(dir,false),{readOnly:true})
  try{
    db.exec('PRAGMA trusted_schema=OFF; BEGIN')
    const result=audit(db)
    assert.equal(db.prepare('SELECT total_changes() n').get().n,0)
    return {...result,writes:0}
  }finally{db.close()}
}
function stage(input=reference()){
  const tables=project(input)
  const dir=fs.mkdtempSync(path.join(temp(),'prmsg-stage-'))
  const db=new DatabaseSync(location(dir,true))
  try{
    db.exec('PRAGMA foreign_keys=ON; PRAGMA trusted_schema=OFF; PRAGMA synchronous=FULL; BEGIN IMMEDIATE;'+schema)
    for(const [table,rows] of Object.entries(tables)){
      const insert=db.prepare('INSERT INTO '+table+' VALUES('+rows[0].map(()=>'?').join(',')+')')
      for(const values of rows)insert.run(...values)
    }
    audit(db)
    db.exec('COMMIT')
  }finally{db.close()}
  return {dir,...reopen(dir)}
}
module.exports={stage,reopen,inspect}
if(require.main===module)console.log(json(stage()))
