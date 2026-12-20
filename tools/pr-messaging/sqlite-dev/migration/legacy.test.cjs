'use strict'
const test=require('node:test'),assert=require('node:assert/strict')
const fs=require('node:fs'),path=require('node:path')
const {spawnSync}=require('node:child_process')
const {DatabaseSync}=require('node:sqlite')
const {build,digest,add}=require('./legacy-fixture.cjs')
const {importSnapshot,reconcile}=require('./legacy.cjs')
const {read,sha}=require('./legacy-input.cjs')
const {project}=require('./legacy-project.cjs')
const expected='bbc3c017b8aa629f4e602154341e32893edb61c9e833d51baf567d66d1260b30'
const full=build(true)
const file=dir=>path.join(dir,'legacy.db')
const run=(code,...args)=>spawnSync(process.execPath,['-e',code,...args],{cwd:__dirname,encoding:'utf8'})
const find=(input,slot)=>input.files.find(f=>f.slot===slot)
function edit(input,slot,change){
  const f=find(input,slot),v=JSON.parse(f.bytes)
  change(v)
  f.bytes=Buffer.from(JSON.stringify(v))
}
// Small alternate inventory to exercise the importer with a different cardinality.
function small(){
  const input=build()
  const keep=['register','journal-h1','journal-h2','journal-h3','fixture-m3','fixture-m26','last','marker']
  input.files=input.files.filter(f=>keep.includes(f.slot))
  edit(input,'journal-h2',v=>v.entries=[])
  return input
}
let dir
test('large inventory, exact raw bytes, budgets, complete history and hold evidence',()=>{
  assert.equal(digest(full),expected)
  dir=importSnapshot(full,expected).dir
  const db=new DatabaseSync(file(dir),{readOnly:true})
  try{
    const n=sql=>db.prepare('SELECT count(*) n FROM '+sql).get().n
    assert.equal(n('artifacts'),full.files.length)
    for(const f of full.files){
      const r=db.prepare('SELECT * FROM artifacts WHERE slot=?').get(f.slot)
      assert.deepEqual(Buffer.from(r.raw),f.bytes)
      assert.equal(r.sha256,sha(f.bytes))
    }
    assert.equal(n("evidence WHERE slot='journal-h1'"),10354)
    assert.equal(n("evidence WHERE slot LIKE 'fixture-%'"),50)
    assert.equal(n("legacy WHERE slot LIKE 'fixture-%' AND parent IS NOT NULL"),36)
    assert.equal(n("legacy WHERE slot LIKE 'fixture-%' AND dispatch IS NULL"),3)
    assert.equal(n("legacy WHERE receipt='legacy-event'"),8)
    assert.equal(n("legacy WHERE receipt='unverified'"),2)
    assert.equal(n("legacy WHERE slot LIKE 'fixture-%' AND receipt='direct'"),69)
    assert.equal(n("legacy WHERE slot LIKE 'fixture-%' AND used>1"),14)
    assert.deepEqual(db.prepare("SELECT method FROM legacy WHERE slot LIKE 'example-%' ORDER BY method").all().map(r=>r.method),
      ['default_hash','html_hash','legacy_datetime_default_hash','legacy_datetime_html_hash'])
    assert.equal(n("veto WHERE reason LIKE 'permanent-%'"),2)
    assert.equal(n("veto WHERE reason='permanent-unknown' AND attempt='journal-only'"),1)
    assert.equal(n("evidence WHERE slot='fixture-m26'"),0)
    assert.equal(n("evidence WHERE slot='fixture-m3' AND phase='Pending'"),1)
    assert.equal(n("artifacts WHERE disposition='HELD'"),2)
    assert.equal(n("legacy WHERE slot IN ('fixture-m3','fixture-m26') AND receipt='absent' AND result IS NULL"),2)
    assert.equal(n("artifacts WHERE disposition='QUARANTINE' AND slot IN ('first','second','third','broken','fragment','closure-bad','fixture-m121','journal-h2')"),8)
    assert.equal(n("artifacts WHERE slot='closure-valid' AND disposition='RETIRED'"),1)
    assert.equal(n("artifacts WHERE slot='pending' AND disposition='SPOOL'"),1)
    assert.equal(n("artifacts WHERE slot='spooled-copy' AND disposition='DUPLICATE'"),1)
    assert.equal(n("sqlite_schema WHERE type='table'"),5)
    assert.equal(n("sqlite_schema WHERE type IN ('trigger','view') OR name IN ('messages','reservations','attempts','candidate')"),0)
  }finally{db.close()}
})
test('restart with reversed inventory is read-only, no duplicate rows',()=>{
  const before=sha(fs.readFileSync(file(dir)))
  const child=run("const f=require('./legacy-fixture.cjs').build(true);f.files.reverse();console.log(require('./legacy.cjs').reconcile(process.argv[1],f,process.argv[2]).readbackWrites)",dir,expected)
  assert.equal(child.status,0,child.stderr)
  assert.equal(child.stdout.trim(),'0')
  assert.equal(sha(fs.readFileSync(file(dir))),before)
})
test('reject inventory drift before writing, including metadata and source substitution',()=>{
  const input=small(),pin=digest(input)
  assert.throws(()=>importSnapshot(input,expected),/drift/)
  for(const change of [
    f=>f.files.pop(),f=>f.files.push(f.files[0]),f=>f.policy.holds.pop(),
    f=>f.revision='dev-older',f=>f.policy.hosts[0].sid='other',f=>f.policy.routes.pop(),
    f=>find(f,'marker').bytes=Buffer.from('changed'),f=>f.files[0].host='h2'
  ]){
    const f=small();change(f)
    assert.throws(()=>reconcile(dir,f,pin),/drift/)
  }
})
test('reject duplicate keys, malformed bytes, unsafe numbers and unsupported precision without discarding bytes',()=>{
  const f=small()
  for(const [i,v] of ['{"a":1,"A":2}','{"x":{"a":0,"\\u0061":1}}','{"n":9007199254740993}','{"n":1.00}',Buffer.from([255]),''].entries())
    add(f,'bad'+i,'record','h3',Buffer.from(v))
  const {files}=read(f,digest(f))
  assert.equal(files.filter(x=>x.reasons.has('invalid-json-or-precision')).length,6)
})
test('synthetic gate and duplicate source slots',()=>{
  const f=small()
  edit(f,'fixture-m3',r=>r.payload.synthetic_test=false)
  assert.throws(()=>read(f,digest(f)),/Synthetic/)
  const g=small()
  g.files.push({...g.files[0],slot:g.files[0].slot.toUpperCase()})
  assert.throws(()=>read(g,digest(g)),/Invalid source/)
})
test('alternate inventory and interrupted publication fail closed, then clean rebuild',()=>{
  const p=run([
    "const fs=require('node:fs'),sqlite=require('node:sqlite')",
    "const real=fs.mkdtempSync",
    "fs.mkdtempSync=(...args)=>{const d=real(...args);fs.writeSync(1,d);return d}",
    "const run=sqlite.StatementSync.prototype.run",
    "let n=0;sqlite.StatementSync.prototype.run=function(...v){const result=run.apply(this,v);if(++n===57)process.exit(36);return result}",
    "const f=require('./legacy-fixture.cjs').build(true)",
    "require('./legacy.cjs').importSnapshot(f,process.argv[1])"
  ].join(';'),expected)
  assert.equal(p.status,36,p.stderr)
  assert.throws(()=>reconcile(p.stdout,full,expected),/Schema mismatch|interrupted/)
  const db=new DatabaseSync(file(p.stdout))
  try{assert.equal(db.prepare('SELECT count(*) n FROM sqlite_schema').get().n,0)}finally{db.close()}
  const f=small()
  assert.throws(()=>reconcile(p.stdout,f,digest(f)),/Schema mismatch|interrupted/)
  const fresh=importSnapshot(full,expected)
  assert.notEqual(fresh.dir,p.stdout)
  assert.equal(fresh.readbackWrites,0)
  assert.equal(reconcile(fresh.dir,full,expected).readbackWrites,0)
  assert.equal(sha(fs.readFileSync(file(fresh.dir))),sha(fs.readFileSync(file(dir))))
})
for(const id of ['journal-only','JOURNAL-ONLY']){
  test('held journal collision with central attempt '+id,()=>{
    const f=small(),r=JSON.parse(find(build(),'example-plain').bytes)
    r.attempts=[{attempt_id:id,outcome:'NotDelivered'}]
    r.attempt_count=1
    add(f,'another','record','h3',r)
    assert.throws(()=>project(f,digest(f)),/Held identity conflict/)
  })
}
for(const field of ['submission_started_at_utc','submission_completed_at_utc']){
  test('closed nonclaim preserves and quarantines '+field,()=>{
    checkNonclaim(field)
  })
}
function checkNonclaim(field){
  const f=small(),r=JSON.parse(find(build(),'example-plain').bytes)
  add(f,'ordinary','record','h3',r)
  const slot='journal-'+r.destination.machine
  edit(f,slot,j=>j.entries.push({message_id:r.message_id,dispatch_id:r.dispatch_id,payload_hash:r.payload_hash,
    destination_task_id:r.destination.task_id,attempt_id:'closed-'+field,phase:'closed',outcome:'NotClaimed',
    submission_started_at_utc:null,submission_completed_at_utc:null,submission_evidence:null,
    [field]:'2001-01-01T00:10:00.000Z'}))
  const {artifacts,evidence,veto}=project(f,digest(f))
  for(const name of [slot,'ordinary']){
    const row=artifacts.find(a=>a[0]===name)
    assert.equal(row[5],'QUARANTINE')
    assert.deepEqual(JSON.parse(row[6]),['contradicted-nonclaim'])
    assert.deepEqual(row[3],find(f,name).bytes)
  }
  assert.equal(evidence.filter(x=>x[2]===r.message_id).length,1)
  assert(veto.some(x=>x[2]===r.message_id&&x[4]==='quarantine'))
}
for(const [name,change,reason] of [
  ['missing register',f=>f.files=f.files.filter(x=>x.kind!=='holds'),/register/],
  ['changed binding',f=>edit(f,'register',v=>v.holds[0].task_id='other'),/drift/],
  ['wrong generation',f=>edit(f,'journal-h1',v=>v.generation='stale'),/journal/],
  ['missing marker',f=>f.files=f.files.filter(x=>x.kind!=='marker'),/identity conflict/],
  ['marker target',f=>edit(f,'marker',v=>v.arguments[2]='different'),/identity conflict/],
  ['second marker binding',f=>edit(f,'marker',v=>v.arguments[4]+=' MessageId other; payload_hash '+'a'.repeat(64)+'.'),/identity conflict/],
  ['marker prefix',f=>edit(f,'marker',v=>v.arguments[4]='conflicting notice '+v.arguments[4]),/identity conflict/],
  ['missing journal field',f=>edit(f,'journal-h1',v=>delete v.entries[1].submission_evidence),/identity conflict/],
  ['contradictory result',f=>edit(f,'last',v=>v.submitted=false),/identity conflict/],
  ['planned submission conflict',f=>edit(f,'journal-h1',v=>v.entries[1].submission_started_at_utc='unexpected'),/identity conflict/]
]){
  test('independently reject '+name+' even for a re-hashed input',()=>{
    const f=small();change(f)
    assert.throws(()=>importSnapshot(f,digest(f)),reason)
  })
}
test('multiple historical identities never overwrite each other',()=>{
  const f=small(),other=build()
  const r=JSON.parse(find(other,'example-plain').bytes)
  r.attempts=[{attempt_id:'repeat',outcome:'NotDelivered'}];r.attempt_count=1
  add(f,'a','record','h3',r)
  add(f,'b','record','h3',{...r,message_id:'other',dispatch_id:'other'})
  add(f,'c','record','h3',{...r,message_id:'OTHER',dispatch_id:'third'})
  const {artifacts,evidence}=project(f,digest(f))
  assert.equal(artifacts.filter(row=>row[6].includes('attempt-id-collision')).length,3)
  assert.equal(evidence.filter(row=>row[3]==='repeat').length,3)
})
test('missing hold, altered original, broken history, wrong schema and stale seal block reopen',()=>{
  const f=small(),pin=digest(f),{dir}=importSnapshot(f,pin)
  const bytes=fs.readFileSync(file(dir))
  for(const sql of ["DELETE FROM veto","DELETE FROM evidence WHERE slot='journal-h1'",
      "UPDATE artifacts SET raw=x'00'","UPDATE legacy SET used=0",
      "UPDATE inventory SET digest='old'","CREATE TABLE messages(id)"]){
    const db=new DatabaseSync(file(dir))
    try{db.exec(sql)}finally{db.close()}
    assert.throws(()=>reconcile(dir,f,pin),/mismatch|evidence/)
    fs.writeFileSync(file(dir),bytes)
  }
})

test('missing parents, cycles and misdirected returns stay quarantined',()=>{
  const f=small()
  for(const [id,parent] of [['child','missing'],['cycle1','cycle2'],['cycle2','cycle1'],['return','fixture-m3']]){
    const r=JSON.parse(find(build(),'example-plain').bytes)
    Object.assign(r,{message_id:id,dispatch_id:id,parent_message_id:parent,message_type:id==='return'?'result':'request'})
    add(f,id,'record','h3',require('./legacy-fixture.cjs').rehash(r))
  }
  const {artifacts}=project(f,digest(f))
  for(const [slot,code] of [['child','parent'],['cycle1','parent-cycle'],['cycle2','parent-cycle'],['return','result-link']]){
    const row=artifacts.find(a=>a[0]===slot)
    assert.equal(row[5],'QUARANTINE')
    assert(JSON.parse(row[6]).includes(code))
  }
})
test('unrelated last result cannot clear the journal-only unknown',()=>{
  const f=small()
  edit(f,'last',v=>v.message_id='different')
  const {artifacts,veto}=project(f,digest(f))
  assert.equal(artifacts.find(r=>r[0]==='last')[5],'QUARANTINE')
  assert.equal(veto.filter(r=>r[4].startsWith('permanent')).length,2)
})
