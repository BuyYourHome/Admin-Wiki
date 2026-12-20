'use strict'
const test=require('node:test'), assert=require('node:assert/strict')
const {DatabaseSync}=require('node:sqlite')
const fs=require('node:fs'),path=require('node:path')
const {spawnSync}=require('node:child_process')
const {stage,reopen,inspect}=require('./stage.cjs')
const {fixture,sha}=require('./fixture.cjs')
const file=dir=>path.join(dir,'history.db')
const withDb=(dir,fn)=>{
  const db=new DatabaseSync(file(dir))
  try{return fn(db)}finally{db.close()}
}
function node(code,args=[]){
  return spawnSync(process.execPath,['-e',code,...args],{cwd:__dirname,encoding:'utf8'})
}
const input=fixture(),result=stage(input)
test('closed set and expected partitions',()=>{
  assert.deepEqual(result.summary.map(row=>Object.values(row)),[
    [0,'PERMANENT',2],[0,'QUARANTINE',27],[0,'REVIEW',86],[1,'HISTORY',16],[1,'QUARANTINE',10]])
  withDb(result.dir,db=>{
    const n=sql=>db.prepare(sql).get().n
    const open=" FROM records WHERE review!='parent'"
    for(const [col,expected] of Object.entries({state:{Queued:56,Accepted:27,Processing:26,'Delivery Attempted':2,'Delivery Ambiguous':4},machine:{h1:99,h2:13,h3:3}})){
      assert.deepEqual(Object.fromEntries(db.prepare('SELECT '+col+' k,count(*) n'+open+' GROUP BY 1').all().map(x=>[x.k,x.n])),expected)
    }
    assert.equal(n('SELECT count(*) n'+open+' AND dispatch IS NULL'),1)
    assert.equal(n('SELECT count(*) n'+open+' AND dispatch<>id'),24)
    assert.equal(n('SELECT count(*) n'+open+" AND receipt_check='Direct'"),53)
    assert.equal(n("SELECT count(*) n FROM records WHERE receipt_check='Legacy event'"),8)
    assert.equal(n("SELECT count(*) n FROM records WHERE receipt_check='Unverified' AND disposition='QUARANTINE'"),2)
    assert.equal(n('SELECT sum(used) n'+open),41)
    assert.equal(n('SELECT count(*) n FROM history'),50)
    assert.equal(n('SELECT count(*) n FROM records WHERE parent IS NOT NULL'),36)
    assert.equal(n("SELECT count(*) n FROM records WHERE reasons LIKE '%hash%' AND disposition='QUARANTINE'"),1)
    assert.equal(n("SELECT count(*) n FROM records WHERE disposition='PERMANENT' AND used=0"),1)
    assert.equal(n("SELECT count(*) n FROM holds JOIN history USING(id,attempt) WHERE outcome='Pending'"),1)
    assert.equal(n("SELECT count(*) n FROM records WHERE disposition='PERMANENT' AND receipt_check!='None'"),0)
    assert.deepEqual(db.prepare("SELECT name FROM sqlite_schema WHERE type='table' ORDER BY name").all().map(r=>r.name),['history','holds','records','seal'])
    assert.throws(()=>db.exec("UPDATE records SET disposition='RELEASED'"),/CHECK/)
  })
})
test('canonical PowerShell hash and receipt decisions for all synthetic rows',()=>{
  const command=[
    "$ErrorActionPreference='Stop'","[Console]::InputEncoding=[Text.UTF8Encoding]::new($false)",". '..\\..\\low-token\\Common.ps1'",
    '$rows=[Console]::In.ReadToEnd()|ConvertFrom-Json -DateKind String',
    'foreach($row in $rows){$r=$row.raw|ConvertFrom-Json -DateKind String',
    '$ok=Test-PrMessageHashValid $r',
    '$receipt=Test-LtReceipt $r',
    '"$ok $receipt"}'
  ].join(';')
  const p=spawnSync('pwsh',['-NoProfile','-NonInteractive','-Command',command],{cwd:__dirname,encoding:'utf8',input:JSON.stringify(input.rows)})
  assert.equal(p.status,0,p.stderr)
  const lines=p.stdout.trim().split(/\r?\n/)
  assert.equal(lines.length,141)
  for(const [i,line] of lines.entries()){
    const r=JSON.parse(input.rows[i].raw),v=inspect(r)
    assert.equal(line.toLowerCase(),String(!v.problems.includes('hash'))+' '+String(['Direct','Legacy event'].includes(v.binding)),r.message_id)
  }
})
test('fresh process, identical snapshot in reverse order, no update or duplicate',()=>{
  const before=sha(fs.readFileSync(file(result.dir)))
  for(let i=0;i<2;i++){
    const p=node("const f=require('./fixture.cjs').fixture();f.rows.reverse();console.log(require('./stage.cjs').reopen(process.argv[1],f).writes)",[result.dir])
    assert.equal(p.status,0,p.stderr)
    assert.equal(p.stdout.trim(),'0')
    assert.equal(sha(fs.readFileSync(file(result.dir))),before)
  }
})
test('abrupt exit mid-transaction leaves no usable partial snapshot',()=>{
  // Instrument only the child test process. No fault switch in the importer.
  const p=node([
    "const fs=require('node:fs'),sqlite=require('node:sqlite')",
    "const real=fs.mkdtempSync",
    "fs.mkdtempSync=(...args)=>{const d=real(...args);fs.writeSync(1,d);return d}",
    "const run=sqlite.StatementSync.prototype.run",
    "let n=0;sqlite.StatementSync.prototype.run=function(...v){const r=run.apply(this,v);if(++n===57)process.exit(36);return r}",
    "require('./stage.cjs').stage()"
  ].join(';'))
  assert.equal(p.status,36,p.stderr)
  assert.throws(()=>reopen(p.stdout))
  withDb(p.stdout,db=>assert.equal(db.prepare("SELECT count(*) n FROM sqlite_schema WHERE type='table'").get().n,0))
  assert.equal(stage().records,141)
})
for(const [label,change] of [
  ['missing record',f=>f.rows.pop()],['repeated identity',f=>f.rows[1]=f.rows[0]],
  ['changed interpretation',f=>f.rows[0].review='parent'],
  ['changed source bytes',f=>f.rows[0].raw+=' '],
  ['missing hold',f=>f.holds.pop()],['changed hold identity',f=>f.holds[0].attempt_id='another'],
  ['lost uncertainty',f=>f.holds[1].disposition='closed'],
  ['wrong generation',f=>f.holds[1].generation='another']
]){
  test('reject '+label+' on first import and reimport',()=>{
    const f=fixture();change(f)
    assert.throws(()=>stage(f));assert.throws(()=>reopen(result.dir,f))
  })
}
for(const [label,sql] of [
  ['missing hold','DELETE FROM holds'],['changed hold',"UPDATE holds SET evidence='{}'"],
  ['removed attempt','DELETE FROM history WHERE ordinal=1'],
  ['missing record',"DELETE FROM records WHERE id='fixture-m1'"],
  ['blanked evidence',"UPDATE records SET raw=X'00' WHERE id='fixture-m1'"],
  ['detached parent','UPDATE records SET parent=NULL'],
  ['changed review',"UPDATE records SET disposition='REVIEW' WHERE disposition='QUARANTINE'"],
  ['changed seal',"UPDATE seal SET digest='old'"],
  ['unexpected dispatch table','CREATE TABLE messages(id TEXT)']
]){
  test('reject on restart: '+label,()=>{
    const {dir}=stage()
    withDb(dir,db=>db.exec(sql))
    assert.throws(()=>reopen(dir))
  })
}
test('local path boundary and missing database',()=>{
  assert.throws(()=>reopen(__dirname))
  const {dir}=stage()
  fs.renameSync(file(dir),file(dir)+'.missing')
  assert.throws(()=>reopen(dir))
  assert(!fs.existsSync(file(dir)))
})
test('payload and receipt tampering checked independently of inventory seal',()=>{
  const r=JSON.parse(input.rows[0].raw)
  r.receipt.task_id='other'
  assert.equal(inspect(r).binding,'Unverified')
  r.payload.body+='changed'
  assert(inspect(r).problems.includes('hash'))
})
