'use strict'
// WVE development witness. No queue, delivery or SharePoint write operation.
const fs=require('node:fs'),os=require('node:os'),path=require('node:path')
const assert=require('node:assert/strict')
const {DatabaseSync}=require('node:sqlite')
const {spawnSync}=require('node:child_process')
const {sha}=require('../authority.cjs')
const {transfer}=require('./sharepoint-change.cjs')
const {decode,restore}=require('./state-chain.cjs')
const {drill}=require('./state-drill.cjs')
const root=()=>fs.realpathSync(os.tmpdir())
function allocate(){
  return path.basename(fs.mkdtempSync(path.join(root(),'prmsg-witness-ledger-')))
}
function validate(pin){
  assert.match(pin.run,/^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$/)
  assert(Number.isSafeInteger(pin.seq)&&pin.seq>=0&&pin.seq<10000)
  assert.equal(pin.stage,'state-'+String(pin.seq).padStart(4,'0'))
  assert.match(pin.digest,/^[a-f0-9]{64}$/)
}
function open(slot,init,write){
  assert.match(slot,/^prmsg-witness-ledger-[a-zA-Z0-9]{6}$/)
  const dir=path.join(root(),slot),file=path.join(dir,'ledger.db')
  assert.equal(fs.realpathSync(dir),dir)
  if(init)fs.writeFileSync(file,'',{flag:'wx'})
  const st=fs.lstatSync(file)
  assert(st.isFile()&&st.nlink===1&&fs.realpathSync(file)===file)
  const db=new DatabaseSync(file,{readOnly:!write})
  try{
    db.exec('PRAGMA trusted_schema=OFF; PRAGMA synchronous=FULL; PRAGMA busy_timeout=3000')
    if(init)db.exec('CREATE TABLE log(n INTEGER PRIMARY KEY, body TEXT NOT NULL, digest TEXT NOT NULL UNIQUE) STRICT')
    assert.equal(db.prepare('PRAGMA integrity_check').get().integrity_check,'ok')
    return db
  }catch(e){db.close();throw e}
}
function history(db){
  let last=null,n=0,parent=null
  for(const row of db.prepare('SELECT * FROM log ORDER BY n').iterate()){
    assert.equal(row.n,n+1)
    const entry=JSON.parse(row.body)
    assert.equal(row.digest,sha(row.body))
    assert.equal(entry.previous,parent)
    assert.equal(entry.event,n%2?'verified':'intent')
    validate(entry.pin)
    assert.equal(entry.pin.seq,Math.floor(n/2))
    if(last)assert.equal(entry.pin.run,last.pin.run)
    if(n%2)assert.deepEqual(entry.pin,last.pin)
    last=entry
    parent=row.digest
    n++
  }
  return {last,n,parent}
}
function record(slot,event,pin,io=transfer){
  validate(pin)
  assert(['intent','verified'].includes(event))
  const db=open(slot,event==='intent'&&pin.seq===0,true)
  try{
    db.exec('BEGIN IMMEDIATE')
    const {last,n,parent}=history(db)
    assert.equal(event,n%2?'verified':'intent','Outstanding or missing intent')
    assert.equal(pin.seq,Math.floor(n/2),'Stale or skipped sequence')
    if(last)assert.equal(last.pin.run,pin.run,'Different run')
    const previousData=event==='intent'?last?.pin.digest??null:last.previousData
    if(event==='verified'){
      assert.deepEqual(pin,last.pin)
      const obj=decode(pin,io(pin))
      assert.equal(obj.parent,previousData,'Broken backup link')
    }
    const body=JSON.stringify({event,pin,previous:parent,previousData})
    db.prepare('INSERT INTO log VALUES(?,?,?)').run(n+1,body,sha(body))
    assert.equal(history(db).parent,sha(body))
    db.exec('COMMIT')
    return {records:n+1,seal:sha(body)}
  }finally{db.close()}
}
function head(slot,run,seal){
  const db=open(slot,false,false)
  try{
    const {last,n,parent}=history(db)
    assert(last&&last.pin.run===run,'Wrong or empty ledger')
    assert.equal(last.event,'verified','Unresolved intent: do not fall back')
    assert.equal(parent,seal,'Ledger differs from independent seal')
    return {pin:last.pin,records:n,seal:parent}
  }finally{db.close()}
}
function recover(slot,run,seal,io=transfer){
  const before=head(slot,run,seal)
  const state=restore(before.pin,io)
  assert.deepEqual(head(slot,run,seal),before,'Checkpoint advanced during recovery')
  return {...state,records:before.records,seal}
}
function observe(slot,event,pin){
  if(event==='published')return
  const child=spawnSync(process.execPath,[__filename,'record',slot,event,JSON.stringify(pin)],
    {encoding:'utf8',timeout:150000,windowsHide:true})
  if(child.status!==0)throw Error('Witness unresolved: '+child.stderr.slice(-700))
  const result=JSON.parse(child.stdout)
  assert.equal(result.records,pin.seq*2+(event==='intent'?1:2))
  console.log(JSON.stringify({slot,event,pin,...result}))
}
async function main([mode,slot,run,seal]){
  if(mode==='record')return record(slot,run,JSON.parse(seal))
  if(mode==='restore')return recover(slot,run,seal)
  assert.equal(mode,'synthetic-test')
  const id=allocate()
  console.log(JSON.stringify({slot:id}))
  return drill(require('./state-chain.cjs').baseline(),undefined,(e,p)=>observe(id,e,p))
}
if(require.main===module)main(process.argv.slice(2)).then(r=>console.log(JSON.stringify(r)))
module.exports={allocate,record,head,recover}
