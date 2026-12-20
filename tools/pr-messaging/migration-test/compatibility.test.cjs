'use strict'
const test=require('node:test'),assert=require('node:assert/strict')
const fs=require('node:fs'),os=require('node:os'),path=require('node:path')
const {execFileSync}=require('node:child_process')
const {connect,insertSnapshot,audit,candidates,hash,read}=require('./shadow.cjs')
const json=JSON.stringify
const fixture=JSON.parse(execFileSync('pwsh',['-NoProfile','-NonInteractive','-File',path.join(__dirname,'Fixture.ps1')],{encoding:'utf8'}))
const conflict=fixture.rows.find(r=>r.kind==='spool' && read(r).message_id==='fixture-queued')
const rows=fixture.rows.filter(r=>r!==conflict)
const central=rows.filter(r=>r.kind==='records')
const find=name=>read(central.find(r=>read(r).message_id==='fixture-'+name))
const holds=['unknown','submitted'].map(name=>{
  const r=find(name)
  return {id:r.message_id,attempt:r.attempts[0]?.attempt_id??'demo-unknown-journal-only',
    digest:r.payload_hash,task:r.destination.task_id,machine:r.destination.machine,
    generation:'fixture-generation',disposition:name}
}).sort((a,b)=>a.task<b.task?-1:1)
function manifest(input){
  return {sources:Object.fromEntries(input.map(r=>[r.kind+'/'+read(r).message_id,r.digest+'|'+r.method])),
    holds:hash(json(holds))}
}
const expected=manifest(rows)
const fresh=()=>fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()),'oa34-shadow-'))
const count=(db,t)=>db.prepare('SELECT count(*) n FROM '+t).get().n
function snapshot(db){
  return json(['source','message','history','evidence','permanent','spool','seal'].map(t=>db.prepare('SELECT * FROM '+t+' ORDER BY rowid').all()))
}
function populate(db){insertSnapshot(db,rows,holds,expected)}
function inDb(fn){
  const db=connect(fresh(),true)
  try{fn(db)}finally{db.close()}
}
test('legacy fixture covers every lifecycle and three correlated historical attempts',()=>{
  assert.equal(central.length,18)
  assert.equal(rows.length,20)
  assert.equal(find('unknown').attempt_count,0)
  assert.deepEqual(find('multi').attempts.map(a=>a.outcome),['NotDelivered','NotDelivered','Pending'])
  assert.equal(find('correction').parent_message_id,find('Complete').message_id)
  assert.equal(find('accepted').result,null)
  assert.equal(find('processing').status_updates.length,1)
  assert.deepEqual(['Complete','Block','NeedsWes','Reject'].map(n=>find(n).result.state),
    ['Completed','Blocked','Needs Wes','Rejected as Wrong Room'])
  for(const row of rows){
    const r=read(row)
    assert.notEqual(r.message_id,r.dispatch_id)
    assert(r.payload.note.includes('\u2603') && r.payload.note.includes('\\u0027') && r.payload.note.length>512)
    assert(row.method.endsWith('hash'))
    assert.equal(r.authorization.payment,false)
    assert.equal(r.references.length,2)
  }
})
test('committed restart and second import have zero writes, matching identities and decisions',()=>{
  const dir=fresh()
  const db=connect(dir,true)
  let before
  try{
    populate(db)
    before=snapshot(db)
    assert.equal(count(db,'history'),15)
    const spool=db.prepare('SELECT * FROM spool ORDER BY id').all()
    assert.deepEqual(spool.map(s=>s.disposition),['Duplicate','Pending Host'])
    assert.equal(db.prepare("SELECT count(*) n FROM evidence WHERE kind='receipt'").get().n,6)
    assert.equal(db.prepare("SELECT count(*) n FROM evidence WHERE kind='result'").get().n,4)
  }finally{db.close()}
  const child=execFileSync(process.execPath,['-e',[
    "const {connect,candidates}=require('./shadow.cjs')",
    "const db=connect(process.argv[1])",
    "console.log(JSON.stringify(candidates(db,JSON.parse(require('node:fs').readFileSync(0)))))",
    "db.close()"
  ].join('\n'),dir],{cwd:__dirname,input:json(expected)})
  assert.deepEqual(JSON.parse(child),['fixture-queued','fixture-correction'])
  const reopened=connect(dir)
  try{
    audit(reopened,expected)
    insertSnapshot(reopened,[...rows].reverse(),holds,expected)
    assert.equal(reopened.prepare('SELECT total_changes() n').get().n,0)
    assert.equal(snapshot(reopened),before)
    const byId=new Map(central.map(r=>[read(r).message_id,r]))
    const legacy=fixture.ordered.filter(id=>byId.get(id).reason==='Eligible')
    const allowed=legacy.filter(id=>!holds.some(h=>h.task===read(byId.get(id)).destination.task_id))
    assert.deepEqual(allowed,['fixture-queued','fixture-correction'])
    assert.deepEqual(candidates(reopened,expected),allowed)
    assert.deepEqual(legacy.filter(id=>!allowed.includes(id)).sort(),['fixture-neighborA','fixture-unknown'])
    console.log('manager eligible',legacy,'after permanent holds',allowed)
  }finally{reopened.close()}
})
test('conflicting canonical spool input aborts entire import',()=>inDb(db=>{
  const input=rows.concat(conflict)
  assert.throws(()=>insertSnapshot(db,input,holds,manifest(input)),/Spool conflict/)
  assert.equal(count(db,'source'),0)
  assert.equal(count(db,'seal'),0)
}))
test('invalid immutable content and mismatched receipt cannot enter the snapshot',()=>inDb(db=>{
  for(const field of ['authorization','receipt']){
    const input=structuredClone(rows),row=input.find(r=>read(r).state==='Accepted')
    const r=read(row)
    if(field==='authorization') r.authorization.payment=true
    else r.receipt.task_id='wrong-task'
    row.raw=Buffer.from(json(r)).toString('base64')
    row.digest=hash(Buffer.from(row.raw,'base64'))
    assert.throws(()=>insertSnapshot(db,input,holds,expected),/Unverified source|Receipt destination/)
    assert.equal(count(db,'source'),0)
  }
}))
test('conflicting dispatch identity is rejected even if present in the supplied inventory',()=>inDb(db=>{
  const input=structuredClone(rows),row=input.find(r=>read(r).message_id==='fixture-queued')
  const r=read(row)
  r.dispatch_id=find('accepted').dispatch_id
  row.raw=Buffer.from(json(r)).toString('base64')
  row.digest=hash(Buffer.from(row.raw,'base64'))
  assert.throws(()=>insertSnapshot(db,input,holds,manifest(input)),/UNIQUE constraint failed/)
  assert.equal(count(db,'message'),0)
}))
test('fresh snapshot rejects incomplete or changed permanent register',()=>inDb(db=>{
  for(const bad of [holds.slice(1),holds.map(h=>({...h,generation:'other'}))]){
    assert.throws(()=>insertSnapshot(db,rows,bad,expected),/Hold register/)
    assert.equal(count(db,'history'),0)
  }
}))
for(const sql of [
 'DELETE FROM permanent',
 "UPDATE permanent SET body='{}'",
 "DELETE FROM history WHERE id='fixture-multi'",
 "UPDATE message SET used=0 WHERE id='fixture-submitted'",
 "UPDATE evidence SET body='{}' WHERE kind='receipt'",
 "UPDATE evidence SET body='{}' WHERE kind='result'",
 "UPDATE evidence SET body='{}' WHERE kind='authorization'",
 "UPDATE source SET raw=x'00' WHERE id='fixture-queued'",
 "DELETE FROM seal"
]) test('block evaluation and refuse silent repair after '+sql,()=>inDb(db=>{
  populate(db)
  db.exec(sql)
  const damaged=snapshot(db)
  assert.throws(()=>candidates(db,expected))
  assert.throws(()=>populate(db))
  assert.equal(snapshot(db),damaged)
}))
test('process exits during import before commit, then recovery sees zero partial rows',()=>{
  const dir=fresh()
  connect(dir,true).close()
  const program=[
    "const {connect,insertSnapshot}=require('./shadow.cjs')",
    "const db=connect(process.argv[1])",
    "const {rows,holds,expected}=JSON.parse(require('node:fs').readFileSync(0))",
    "db.function('interrupt',()=>process.exit(73))",
    "db.exec('CREATE TEMP TRIGGER stop_test AFTER INSERT ON permanent BEGIN SELECT interrupt(); END')",
    "insertSnapshot(db,rows,holds,expected)"
  ].join('\n')
  const result=require('node:child_process').spawnSync(process.execPath,['-e',program,dir],
    {cwd:__dirname,input:json({rows,holds,expected})})
  assert.equal(result.status,73,result.stderr?.toString())
  const db=connect(dir)
  try{
    for(const t of ['source','message','history','evidence','permanent','spool','seal']) assert.equal(count(db,t),0)
    assert.throws(()=>candidates(db,expected))
    populate(db)
    audit(db,expected)
  }finally{db.close()}
})
test('an incomplete repeated input cannot pass as a complete snapshot',()=>inDb(db=>{
  populate(db)
  assert.throws(()=>insertSnapshot(db,rows.slice(1),holds,expected),/Incomplete/)
  audit(db,expected)
}))
test('changed attempt budget on a duplicate spool cannot override central state',()=>inDb(db=>{
  const input=structuredClone(rows)
  const row=input.find(r=>r.kind==='spool' && read(r).message_id==='fixture-accepted')
  const record=read(row)
  record.max_attempts++
  row.raw=Buffer.from(json(record)).toString('base64')
  row.digest=hash(Buffer.from(row.raw,'base64'))
  assert.throws(()=>insertSnapshot(db,input,holds,manifest(input)),/Spool conflict/)
  assert.equal(count(db,'source'),0)
}))
test('published development schema rejects a second historical attempt on the same message',()=>{
  const db=new (require('node:sqlite').DatabaseSync)(':memory:')
  try{
    db.exec(fs.readFileSync(path.join(__dirname,'../sqlite-dev/schema.sql'),'utf8'))
    const r=find('multi')
    db.prepare('INSERT INTO messages(id,dispatch,src,dest,machine,payload,hash,created,state) VALUES(?,?,?,?,?,?,?,?,?)')
      .run(r.message_id,r.dispatch_id,r.source.task_id,r.destination.task_id,r.destination.machine,json(r.payload),r.payload_hash,0,r.state)
    function add(i){
      const a=r.attempts[i],res='demo-res-'+i
      db.prepare("INSERT INTO reservations(id,msg,status) VALUES(?,?,'Consumed')").run(res,r.message_id)
      db.prepare('INSERT INTO attempts(id,res,msg,dispatch,dest,status,delivery_digest,request_nonce) VALUES(?,?,?,?,?,?,?,?)')
        .run(a.attempt_id,res,r.message_id,r.dispatch_id,r.destination.task_id,a.outcome,'demo',res)
    }
    // Preserve the exact published schema, including its destination veto.
    add(0)
    assert.throws(()=>add(1),/UNIQUE constraint failed: attempts\.(dispatch|msg|dest)/)
    for(const field of ['msg','dispatch']){
      const indexes=db.prepare("SELECT name FROM pragma_index_list('attempts') WHERE [unique]=1").all()
      assert(indexes.some(x=>db.prepare('SELECT name FROM pragma_index_info(?)').all(x.name).map(y=>y.name).join(',')===field))
    }
    assert.equal(count(db,'attempts'),1)
  }finally{db.close()}
})
