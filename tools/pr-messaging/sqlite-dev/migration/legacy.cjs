'use strict'
// Offline staging only. No caller-specified data paths, live tables or dispatch API.
const {DatabaseSync}=require('node:sqlite')
const fs=require('node:fs'), os=require('node:os'), path=require('node:path')
const {execFileSync}=require('node:child_process')
const assert=require('node:assert/strict')
const {project}=require('./legacy-project.cjs')
const sql=fs.readFileSync(path.join(__dirname,'legacy.sql'),'utf8')
function root(){
  const dir=fs.realpathSync(os.tmpdir())
  if(process.platform==='win32'){
    assert.match(dir,/^[a-z]:\\/i)
    const drive=path.parse(dir).root
    const kind=execFileSync('pwsh',['-NoProfile','-NonInteractive','-Command',
      "[IO.DriveInfo]::new('"+drive+"').DriveType.ToString()"],{encoding:'utf8'})
    assert.equal(kind.trim(),'Fixed','Fixed local temporary drive required')
  }
  return dir
}
function schema(db){
  return db.prepare('SELECT type,name,sql FROM sqlite_schema ORDER BY type,name').all()
}
const keyOrder={inventory:'revision',artifacts:'slot',legacy:'slot',evidence:'slot,ordinal',veto:'host,task,message,attempt,reason'}
function audit(db,expected){
  const blank=new DatabaseSync(':memory:')
  try{blank.exec(sql);assert.deepEqual(schema(db),schema(blank),'Schema mismatch')}finally{blank.close()}
  assert.equal(db.prepare('PRAGMA integrity_check').get().integrity_check,'ok')
  assert.equal(db.prepare('PRAGMA foreign_key_check').all().length,0)
  for(const [name,order] of Object.entries(keyOrder)){
    // Exact, order-independent multiset including unparsed original bytes.
    const wanted=new Set(expected[name].map(row=>JSON.stringify(row)))
    assert.equal(wanted.size,expected[name].length)
    for(const row of db.prepare('SELECT * FROM '+name+' ORDER BY '+order).iterate()){
      const values=Object.values(row).map(v=>v instanceof Uint8Array?Buffer.from(v):v)
      assert(wanted.delete(JSON.stringify(values)),'Unexpected evidence in '+name)
    }
    assert.equal(wanted.size,0,'Missing evidence in '+name)
  }
  return db.prepare('SELECT kind,disposition,count(*) n FROM artifacts GROUP BY kind,disposition ORDER BY 1,2').all()
}
function readback(dir,expected){
  assert.equal(path.dirname(dir),root())
  assert.match(path.basename(dir),/^prmsg-legacy-[A-Za-z0-9]{6}$/)
  assert.equal(fs.realpathSync(dir),dir)
  assert.deepEqual(fs.readdirSync(dir),['legacy.db'],'Missing or interrupted store')
  const file=path.join(dir,'legacy.db'),s=fs.lstatSync(file)
  assert(s.isFile()&&s.nlink===1,'Unsafe staging file')
  assert(s.size>0,'Empty or interrupted staging database')
  const db=new DatabaseSync(file,{readOnly:true})
  try{
    db.exec('PRAGMA trusted_schema=OFF; BEGIN')
    const summary=audit(db,expected)
    assert.equal(db.prepare('SELECT total_changes() n').get().n,0)
    return {dir,summary,readbackWrites:0}
  }finally{db.close()}
}
function importSnapshot(input,pin){
  const tables=project(input,pin)
  const dir=fs.mkdtempSync(path.join(root(),'prmsg-legacy-'))
  const file=path.join(dir,'legacy.db')
  fs.closeSync(fs.openSync(file,'wx'))
  const db=new DatabaseSync(file)
  try{
    db.exec('PRAGMA foreign_keys=ON; PRAGMA trusted_schema=OFF; PRAGMA synchronous=FULL; BEGIN IMMEDIATE;'+sql)
    for(const [table,rows] of Object.entries(tables)){
      if(!rows.length)continue
      const stmt=db.prepare('INSERT INTO '+table+' VALUES('+rows[0].map(()=>'?').join(',')+')')
      for(const row of rows)stmt.run(...row)
    }
    audit(db,tables)
    db.exec('COMMIT')
  }finally{db.close()}
  return readback(dir,tables)
}
function reconcile(dir,input,pin){return readback(dir,project(input,pin))}
module.exports={importSnapshot,reconcile}
