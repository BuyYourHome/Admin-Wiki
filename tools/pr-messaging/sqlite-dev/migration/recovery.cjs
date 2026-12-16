'use strict'
// Offline crash fixture. Only the driver owns writer access. No live restore target.
const fs=require('node:fs'),os=require('node:os'),path=require('node:path')
const assert=require('node:assert/strict')
const {DatabaseSync}=require('node:sqlite')
const {execFileSync}=require('node:child_process')
const {sha,reopen}=require('../authority.cjs')
const {reconcile}=require('./legacy.cjs')
const json=JSON.stringify
const bytes=v=>Buffer.from(json(v))
const root=()=>fs.realpathSync(os.tmpdir())
function fresh(prefix){
  const base=root()
  if(process.platform==='win32'){
    assert.match(base,/^[a-z]:\\/i)
    assert.equal(execFileSync('pwsh',['-NoProfile','-NonInteractive','-Command',
      "[IO.DriveInfo]::new('"+path.parse(base).root+"').DriveType.ToString()"],{encoding:'utf8'}).trim(),'Fixed')
  }
  return fs.mkdtempSync(path.join(base,prefix))
}
function checkDir(dir,prefix){
  assert.equal(path.dirname(dir),root())
  assert.match(path.basename(dir),new RegExp('^'+prefix+'[a-zA-Z0-9]{6}$'))
  assert.equal(fs.realpathSync(dir),dir)
}
function write(dir,name,data){
  const fd=fs.openSync(path.join(dir,name),'wx')
  try{fs.writeFileSync(fd,data);fs.fsyncSync(fd)}finally{fs.closeSync(fd)}
}
function read(dir,name){
  const p=path.join(dir,name),st=fs.lstatSync(p)
  assert(st.isFile()&&st.nlink===1&&fs.realpathSync(p)===p,'Unsafe file')
  return fs.readFileSync(p)
}
const allowed=n=>/^(fixture\.id|synthetic\.db|legacy\.db|lt-[a-f0-9-]{36}\.(req|fake|ack))$/.test(n)
function capture({authority,legacy}){
  checkDir(authority,'prmsg-dev-')
  checkDir(legacy,'prmsg-legacy-')
  assert.deepEqual(fs.readdirSync(legacy),['legacy.db'])
  const files=new Map()
  for(const name of fs.readdirSync(authority).sort()){
    assert(allowed(name)&&name!=='legacy.db','Unexpected file or SQLite sidecar')
    files.set(name,read(authority,name))
  }
  files.set('legacy.db',read(legacy,'legacy.db'))
  return files
}
const inventory=files=>Array.from(files,([name,b])=>[name,sha(b)]).sort(([a],[b])=>a<b?-1:a>b?1:0)
function digest(files){return sha(bytes(inventory(files)))}
function inspect(files,pin){
  const legacy=fresh('prmsg-legacy-'),authority=fresh('prmsg-dev-')
  for(const [name,data] of files){
    assert(allowed(name))
    write(name==='legacy.db'?legacy:authority,name,data)
  }
  // Regenerate the audit input solely from the preserved archive blobs.
  const old=new DatabaseSync(path.join(legacy,'legacy.db'),{readOnly:true})
  let input
  try{
    old.exec('PRAGMA trusted_schema=OFF')
    const row=old.prepare('SELECT * FROM inventory').get()
    assert.equal(row.digest,pin)
    input={revision:row.revision,policy:JSON.parse(row.policy),
      files:old.prepare('SELECT slot,kind,host,raw AS bytes FROM artifacts').all()}
  }finally{old.close()}
  const history=reconcile(legacy,input,pin)
  const db=reopen(authority)
  try{
    const state=db.audit()
    const expected=new Set(['fixture.id','legacy.db','synthetic.db'])
    for(const a of state.attempts){
      const req=a.id+'.req',fake=a.id+'.fake',ack=a.id+'.ack'
      if(files.has(req)){
        expected.add(req)
        const request=JSON.parse(files.get(req))
        assert.equal(request.attempt,a.id)
        assert.equal(request.id,a.msg)
        const view=db.request(require('../demo.cjs').peer(),{op:'GetAttempt',attempt:a.id})
        assert.equal(request.hash,view.hash)
        assert.equal(request.dest,view.dest)
        assert.equal(request.dispatch,view.dispatch)
        assert.equal(request.machine,view.machine)
      }
      if(a.report!==null){
        expected.add(fake)
        assert(files.has(req)&&files.get(fake)?.equals(Buffer.from(a.report)),'Missing submission evidence')
      }
      if(a.status==='Delivered'){
        expected.add(ack)
        assert.equal(sha(files.get(ack)),state.receipts.find(r=>r.attempt_id===a.id).ack_sha256)
        assert(files.get(ack).subarray(74).equals(files.get(req)))
      }
    }
    assert.deepEqual(new Set(files.keys()),expected,'Unexpected evidence')
    assert.equal(digest(capture({authority,legacy})),digest(files))
    return {state,history:history.summary}
  }finally{db.close()}
}
// The caller supplies an independent latest head, never a pointer inside the backup.
function chain(store,head){
  checkDir(store,'prmsg-vault-')
  assert(head&&/^[a-f0-9]{64}$/.test(head.digest),'Missing independent checkpoint')
  assert(Number.isSafeInteger(head.generation)&&head.generation>0)
  assert(fs.readdirSync(store).every(name=>/^partial-[a-z0-9]{6}$/i.test(name)||
    (/^G[1-9][0-9]*$/.test(name)&&Number(name.slice(1))<=head.generation)),
    'Uncheckpointed generation or unexpected entry')
  const files=new Map()
  let parent=null
  for(let i=1;i<=head.generation;i++){
    const dir=path.join(store,'G'+i)
    assert.equal(fs.realpathSync(dir),dir)
    const raw=read(dir,'complete.json'),m=JSON.parse(raw)
    assert.equal(m.generation,i)
    assert.equal(m.parent,parent,'Broken chain')
    assert.equal(m.pin,head.pin)
    const names=['complete.json']
    for(const [name,hash] of m.changed){
      assert(allowed(name))
      const b=read(dir,name)
      assert.equal(sha(b),hash,'Damaged backup data')
      files.set(name,b)
      names.push(name)
    }
    assert.deepEqual(fs.readdirSync(dir).sort(),names.sort())
    assert.equal(digest(files),m.snapshot,'Incomplete snapshot')
    parent=sha(raw)
  }
  assert.equal(parent,head.digest,'Checkpoint mismatch')
  return files
}
function restore(store,head){
  const files=chain(store,head)
  return {generation:head.generation,snapshot:digest(files),...inspect(files,head.pin)}
}
function verifyLocal(local,store,head){
  const files=chain(store,head)
  assert.equal(digest(capture(local)),digest(files),'Local rollback or drift')
}
// This proof supports exactly one post-backup change, a Submitted -> Accepted relay.
function acceptanceOnly(before,after){
  const a=before.state,b=after.state
  assert.equal(a.receipts.length,0)
  assert.equal(b.receipts.length,1)
  const r=b.receipts[0],event=b.events.at(-1)
  assert.equal(event.op,'RelayAcceptance')
  assert.equal(event.code,'Accepted')
  assert.equal(event.attempt,r.attempt_id)
  assert.equal(r.prior_status,'Submitted')
  assert.equal(r.recovered_without_report,false)
  const attempt=a.attempts.find(v=>v.id===r.attempt_id)
  assert.equal(attempt.status,'Submitted')
  assert.equal(attempt.report,r.submission_report)
  attempt.status='Delivered'
  a.messages.find(v=>v.id===attempt.msg).state='Accepted'
  a.events.push(event)
  a.receipts.push(r)
  assert.deepEqual(a,b,'Unexpected state change')
}
function save(local,store,pin,prior=null,interrupt=()=>{}){
  checkDir(store,'prmsg-vault-')
  const generation=prior?prior.generation+1:1
  const before=prior?chain(store,prior):new Map()
  if(prior)assert.equal(prior.pin,pin)
  const files=capture(local),snapshot=digest(files)
  const stage=fs.mkdtempSync(path.join(store,'partial-'))
  const changed=[]
  // Full G1, then exact replacement bytes of changed files only. No re-execution.
  for(const [name,b] of files){
    if(before.get(name)?.equals(b))continue
    write(stage,name,b)
    changed.push([name,sha(b)])
    if(name==='synthetic.db')interrupt('database')
  }
  const rebuilt=new Map(before)
  for(const [name,hash] of changed){
    const b=read(stage,name)
    assert.equal(sha(b),hash)
    rebuilt.set(name,b)
  }
  assert.equal(digest(rebuilt),snapshot,'Incomplete change set')
  const restored=inspect(rebuilt,pin)
  if(prior){
    assert.equal(generation,2)
    assert.deepEqual(changed.map(x=>x[0]).sort(),[restored.state.receipts[0].attempt_id+'.ack','synthetic.db'])
    acceptanceOnly(inspect(before,pin),restored)
  }
  assert.equal(digest(capture(local)),snapshot,'Source changed during backup')
  const manifest=bytes({generation,parent:prior?.digest??null,pin,snapshot,changed})
  write(stage,'complete.json',manifest)
  interrupt('publication')
  fs.renameSync(stage,path.join(store,'G'+generation))
  interrupt('published')
  const head={generation,pin,digest:sha(manifest)}
  chain(store,head)
  return head
}
module.exports={vault:()=>fresh('prmsg-vault-'),save,restore,verifyLocal}
