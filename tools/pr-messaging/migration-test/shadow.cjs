'use strict'
// Test-only snapshot. No operational database, sender, grant or submission path.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict')
const {DatabaseSync}=require('node:sqlite')
const hash=b=>require('node:crypto').createHash('sha256').update(b).digest('hex')
const json=JSON.stringify
const terminal=['Completed','Blocked','Needs Wes','Rejected as Wrong Room']
const read=row=>JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(Buffer.from(row.raw,'base64')))
const schema=fs.readFileSync(path.join(__dirname,'shadow.sql'),'utf8')
function connect(dir,create=false){
  assert.match(path.basename(dir),/^oa34-shadow-[A-Za-z0-9]{6}$/)
  assert.equal(fs.realpathSync(dir),dir)
  const file=path.join(dir,'shadow.db')
  if(create) fs.closeSync(fs.openSync(file,'wx'))
  else assert(fs.lstatSync(file).isFile() && fs.statSync(file).size>0)
  const db=new DatabaseSync(file)
  db.exec('PRAGMA foreign_keys=ON; PRAGMA synchronous=FULL;')
  if(create) db.exec(schema)
  return db
}
// The independent fixture oracle retains exact SHA-256, hash verification method,
// source location, and both hold bindings outside the target.
function validate(row){
  const bytes=Buffer.from(row.raw,'base64')
  assert.equal(hash(bytes),row.digest,'Source bytes changed')
  const r=read(row)
  assert(r.payload.synthetic_test===true && r.authorization.business_action_authorized===false)
  assert(['default_hash','html_hash','legacy_datetime_default_hash','legacy_datetime_html_hash'].includes(row.method))
  assert.equal(r.destination.machine,'DEV-OA34')
  assert.equal(r.authoritative,row.kind==='records')
  assert(['Queued','Pending Host','Delivery Attempted','Delivery Ambiguous','Accepted','Processing',...terminal].includes(r.state))
  assert(!r.administrative_closure,'Unsupported closure')
  assert.equal(r.attempt_count,r.attempts.length)
  assert(r.attempt_count<=r.max_attempts && r.max_attempts>0)
  assert.equal(!!r.receipt,['Accepted','Processing',...terminal].includes(r.state),'Receipt state')
  assert.equal(!!r.result,terminal.includes(r.state),'Result state')
  if(r.receipt){
    for(const k of ['message_id','dispatch_id','payload_hash']) assert.equal(r.receipt[k],r[k],'Receipt identity')
    for(const k of ['task_id','machine','project_room']) assert.equal(r.receipt[k],r.destination[k],'Receipt destination')
  }
  if(r.result){
    assert.equal(r.result.state,r.state)
    assert.equal(r.result.machine,r.destination.machine)
  }
  return r
}
function insertSnapshot(db,rows,holds,expected){
  db.exec('BEGIN IMMEDIATE')
  try{
    const put=(sql,...args)=>db.prepare(sql).run(...args)
    const priorSeal=db.prepare('SELECT digest FROM seal').get()
    if(priorSeal) audit(db,expected)
    else {
      for(const table of ['source','message','history','permanent','spool','evidence'])
        assert.equal(db.prepare('SELECT count(*) n FROM '+table).get().n,0,'Unsealed partial snapshot')
      put('INSERT INTO seal VALUES(?)',hash(json(expected)))
    }
    const keys=rows.map(row=>row.kind+'/'+read(row).message_id)
    assert.deepEqual(keys.sort(),Object.keys(expected.sources).sort(),'Incomplete or repeated input')
    for(const row of [...rows].sort((a,b)=>a.kind.localeCompare(b.kind))){
      const r=validate(row),id=r.message_id
      assert.equal(expected.sources[row.kind+'/'+id],row.digest+'|'+row.method,'Unverified source')
      const old=db.prepare('SELECT * FROM source WHERE kind=? AND id=?').get(row.kind,id)
      if(old){
        assert.equal(old.digest,row.digest)
        assert.equal(Buffer.from(old.raw).toString('base64'),row.raw)
        continue
      }
      put('INSERT INTO source VALUES(?,?,?,?,?)',row.kind,id,Buffer.from(row.raw,'base64'),row.digest,row.method)
      if(row.kind==='spool'){
        assert.equal(r.state,'Pending Host')
        const same=db.prepare('SELECT * FROM message WHERE id=? OR dispatch=?').all(id,r.dispatch_id)
        if(same.length){
          assert(same.length===1 && same[0].id===id && same[0].dispatch===r.dispatch_id &&
            same[0].digest===r.payload_hash && same[0].budget===r.max_attempts,'Spool conflict')
        }
        put('INSERT INTO spool VALUES(?,?)',id,same.length?'Duplicate':'Pending Host')
        continue
      }
      put('INSERT INTO message VALUES(?,?,?,?,?,?,?,?,?)',id,r.dispatch_id,r.payload_hash,r.destination.task_id,
        r.created_at_utc,r.state,r.max_attempts,r.attempt_count,r.parent_message_id)
      for(const [i,a] of r.attempts.entries()){
        put('INSERT INTO history VALUES(?,?,?,?,?)',a.attempt_id,id,i,a.outcome,json(a))
      }
      for(const k of ['authorization','payload','source','destination','references','events','status_updates','receipt','result']){
        if(r[k]!==null) put('INSERT INTO evidence VALUES(?,?,?)',id,k,json(r[k]))
      }
    }
    assert.equal(hash(json(holds)),expected.holds,'Hold register mismatch')
    for(const h of holds){
      const prior=db.prepare('SELECT body FROM permanent WHERE task=?').get(h.task)
      if(prior) assert.equal(prior.body,json(h))
      else put('INSERT INTO permanent VALUES(?,?,?)',h.task,h.id,json(h))
    }
    audit(db,expected)
    db.exec('COMMIT')
  }catch(e){db.exec('ROLLBACK');throw e}
}
function audit(db,expected){
  const all=(sql,...args)=>db.prepare(sql).all(...args)
  assert.equal(all('PRAGMA integrity_check')[0].integrity_check,'ok')
  assert.equal(all('PRAGMA foreign_key_check').length,0)
  assert.deepEqual(all('SELECT digest FROM seal').map(x=>x.digest),[hash(json(expected))])
  const sources=all('SELECT * FROM source')
  assert.equal(sources.length,Object.keys(expected.sources).length)
  let central=0,spools=0
  for(const s of sources){
    assert.equal(expected.sources[s.kind+'/'+s.id],s.digest+'|'+s.method)
    const r=validate({...s,raw:Buffer.from(s.raw).toString('base64')})
    assert.equal(r.message_id,s.id)
    if(s.kind==='spool'){
      spools++
      const same=all('SELECT * FROM message WHERE id=? OR dispatch=?',s.id,r.dispatch_id)
      if(same.length) assert(same.length===1 && same[0].id===s.id && same[0].dispatch===r.dispatch_id &&
        same[0].digest===r.payload_hash && same[0].budget===r.max_attempts)
      assert.equal(all('SELECT disposition FROM spool WHERE id=?',s.id)[0].disposition,same.length?'Duplicate':'Pending Host')
      continue
    }
    central++
    const m=all('SELECT * FROM message WHERE id=?',s.id)[0]
    assert.deepEqual(Object.values(m),[s.id,r.dispatch_id,r.payload_hash,r.destination.task_id,
      r.created_at_utc,r.state,r.max_attempts,r.attempt_count,r.parent_message_id])
    if(m.parent) assert.equal(all('SELECT id FROM message WHERE id=?',m.parent).length,1)
    const attempts=all('SELECT * FROM history WHERE id=? ORDER BY ordinal',s.id)
    assert.deepEqual(attempts.map(a=>[a.attempt,a.ordinal,a.outcome,a.body]),
      r.attempts.map((a,i)=>[a.attempt_id,i,a.outcome,json(a)]))
    const entries=all('SELECT kind,body FROM evidence WHERE id=?',s.id)
    assert.equal(entries.length,7+Number(!!r.receipt)+Number(!!r.result))
    for(const e of entries) assert.equal(e.body,json(r[e.kind]))
  }
  assert.equal(all('SELECT * FROM message').length,central)
  assert.equal(all('SELECT * FROM spool').length,spools)
  const holds=all('SELECT * FROM permanent ORDER BY task')
  assert.equal(hash(json(holds.map(x=>JSON.parse(x.body)))),expected.holds,'Missing or changed hold')
  for(const row of holds){
    const h=JSON.parse(row.body),m=all('SELECT * FROM message WHERE id=?',row.id)[0]
    assert(h.id===row.id && m.task===row.task && row.task===h.task && h.digest===m.digest)
    assert.equal(h.machine,'DEV-OA34')
    assert.equal(h.generation,'fixture-generation')
    if(h.disposition==='unknown') assert.equal(m.used,0)
    else {
      assert.equal(h.disposition,'submitted')
      assert.equal(all('SELECT outcome FROM history WHERE attempt=? AND id=?',h.attempt,h.id)[0].outcome,'Pending')
    }
  }
}
function candidates(db,expected){
  audit(db,expected)
  // No execution. Fixture retry windows are either fresh or exhausted.
  return db.prepare("SELECT id FROM candidate ORDER BY created DESC,id DESC").all().map(x=>x.id)
}
module.exports={connect,insertSnapshot,audit,candidates,hash,read}
