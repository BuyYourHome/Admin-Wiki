'use strict'
// Offline crash fixture. Only the driver owns writer access. No live restore target.
const fs=require('node:fs'),os=require('node:os'),path=require('node:path')
const assert=require('node:assert/strict')
const {DatabaseSync}=require('node:sqlite')
const {execFileSync}=require('node:child_process')
const {sha,reopen}=require('../authority.cjs')
const {reconcile}=require('./legacy.cjs')
const {rows,checkRequest,checkAck,acceptanceOnly}=require('./recovery-checks.cjs')
const {change,apply}=require('./recovery-delta.cjs')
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
  const persisted=rows(path.join(authority,'synthetic.db'))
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
        checkRequest(files.get(req),persisted.attempts.find(x=>x.id===a.id),persisted.messages.find(x=>x.id===a.msg))
      }
      if(a.report!==null){
        expected.add(fake)
        assert(files.has(req)&&files.get(fake)?.equals(Buffer.from(a.report)),'Missing submission evidence')
      }
      if(a.status==='Delivered'){
        expected.add(ack)
        assert.equal(sha(files.get(ack)),state.receipts.find(r=>r.attempt_id===a.id).ack_sha256)
        checkAck(files.get(ack),files.get(req),persisted.attempts.find(x=>x.id===a.id))
      }
    }
    assert.deepEqual(new Set(files.keys()),expected,'Unexpected evidence')
    assert.equal(digest(capture({authority,legacy})),digest(files))
    return {state,history:history.summary,persisted}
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
// Separate append-only fixture directory supplied by the trusted driver.
function latest(witness){
  checkDir(witness,'prmsg-witness-')
  const names=fs.readdirSync(witness).sort()
  if(names.length===1&&names[0]==='G1'){
    const head=JSON.parse(read(witness,'G1'))
    assert.equal(head.generation,1)
    return head
  }
  assert.deepEqual(names,['G1','G2','change','decision','pending'],'Pending or incomplete checkpoint')
  const first=JSON.parse(read(witness,'G1')),pending=read(witness,'pending')
  const {head,parent,intent}=JSON.parse(read(witness,'G2'))
  assert.equal(head.generation,2)
  assert.equal(first.generation,1)
  assert.equal(head.pin,first.pin)
  assert.equal(parent,first.digest)
  assert.equal(intent,sha(pending))
  assert.equal(JSON.parse(pending).parent,parent)
  assert.equal(JSON.parse(read(witness,'G2')).decision,sha(read(witness,'decision')))
  decision(witness,first)
  return head
}
function decision(witness,first){
  const pending=read(witness,'pending'),data=read(witness,'change')
  const intent=JSON.parse(pending),delta=JSON.parse(data)
  const seal=read(witness,'decision')
  assert(seal.equals(bytes({version:1,parent:first.digest,intent:sha(pending),change:sha(data)})),'Invalid decision')
  assert.equal(intent.parent,first.digest)
  assert.equal(delta.version,1)
  assert.equal(delta.parent,first.digest)
  assert.equal(delta.attempt,intent.attempt)
  assert.match(delta.attempt,/^lt-[a-f0-9-]{36}$/)
  assert.equal(sha(Buffer.from(delta.ack,'base64')),intent.ack)
  return delta
}
function current(store,witness){
  const head=latest(witness),files=chain(store,head)
  if(head.generation===2){
    const intent=JSON.parse(read(witness,'pending'))
    assert.equal(sha(read(path.join(store,'G1'),'complete.json')),intent.parent)
    assert.equal(sha(files.get(intent.attempt+'.ack')),intent.ack)
  }
  return {head,files}
}
function restore(store,witness){
  const {head,files}=current(store,witness)
  const {state,history}=inspect(files,head.pin)
  if(head.generation===2){
    const d=decision(witness,JSON.parse(read(witness,'G1')))
    assert.equal(json(state.receipts[0]),d.body)
    const event=state.events.at(-1)
    assert.deepEqual({...event,seq:String(event.seq)},d.event)
  }
  return {generation:head.generation,snapshot:digest(files),state,history}
}
function verifyLocal(local,store,witness){
  const {files}=current(store,witness)
  assert.equal(digest(capture(local)),digest(files),'Local rollback or drift')
}
function manifestBytes(generation,parent,pin,snapshot,changed){
  return bytes({generation,parent,pin,snapshot,changed})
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
    acceptanceOnly(inspect(before,pin).persisted,restored.persisted)
  }
  assert.equal(digest(capture(local)),snapshot,'Source changed during backup')
  const manifest=manifestBytes(generation,prior?.digest??null,pin,snapshot,changed)
  write(stage,'complete.json',manifest)
  interrupt('publication')
  fs.renameSync(stage,path.join(store,'G'+generation))
  interrupt('published')
  const head={generation,pin,digest:sha(manifest)}
  chain(store,head)
  return head
}
function baseline(local,store,pin,witness,interrupt){
  checkDir(witness,'prmsg-witness-')
  assert.deepEqual(fs.readdirSync(witness),[])
  const head=save(local,store,pin,null,interrupt)
  write(witness,'G1',bytes(head))
  current(store,witness)
  return head
}
// Recover into a new isolated directory. Never advance the witness or the
// original store. Only G1 and the independently retained decision are inputs.
function recoverDecision(base,witness){
  checkDir(witness,'prmsg-witness-')
  const names=fs.readdirSync(witness).sort()
  const head=names.includes('G2')?latest(witness):null
  if(!head)assert.deepEqual(names,['G1','change','decision','pending'],'No complete decision')
  const first=JSON.parse(read(witness,'G1'))
  assert.equal(first.generation,1)
  const delta=decision(witness,first),files=chain(base,first)
  const dir=fresh('prmsg-dev-'),ack=Buffer.from(delta.ack,'base64')
  const file=path.join(dir,'synthetic.db')
  write(dir,'synthetic.db',files.get('synthetic.db'))
  apply(file,delta,files.get(delta.attempt+'.req'),ack)
  files.set('synthetic.db',read(dir,'synthetic.db'))
  files.set(delta.attempt+'.ack',ack)
  // G2 has exactly these two changed files, in the same order as save().
  // Reproduce the sealed manifest even when the G2 vault itself was lost.
  const changed=inventory(new Map([['synthetic.db',files.get('synthetic.db')],[delta.attempt+'.ack',ack]]))
  const snapshot=digest(files)
  const reconstructedDigest=sha(manifestBytes(2,first.digest,first.pin,snapshot,changed))
  if(head)assert.equal(head.digest,reconstructedDigest,'G2 checkpoint mismatch: reconciliation required')
  const {state,history}=inspect(files,first.pin)
  assert.equal(json(state.receipts[0]),delta.body)
  return {generation:2,decision:sha(read(witness,'decision')),state,history,snapshot,
    reconstructedDigest,checkpoint:head?'MatchedReconstruction':'Absent',
    archiveVerified:false,reconciliationRequired:true,dispatchAllowed:false}
}
// Only this wrapper can return an acceptance to the fixture caller.
async function relay(local,store,witness,attempt,interrupt=()=>{}){
  const {head,files}=current(store,witness)
  assert.equal(head.generation,1,'Already checkpointed')
  const source=capture(local),ack=source.get(attempt+'.ack')
  assert(ack,'Missing acknowledgment')
  source.delete(attempt+'.ack')
  assert.equal(digest(source),digest(files),'Local rollback or drift')
  const intent=bytes({parent:head.digest,attempt,ack:sha(ack)})
  write(witness,'pending',intent)
  assert(read(witness,'pending').equals(intent))
  interrupt('pending')
  // Prepare on a disposable clone. There is no externally visible acceptance yet.
  const scratch=fresh('prmsg-dev-')
  for(const [name,data] of source)if(name!=='legacy.db')write(scratch,name,data)
  write(scratch,attempt+'.ack',ack)
  const db=reopen(scratch),peer=require('../demo.cjs').peer()
  let result
  try{
    result=await require('../worker.cjs').collect(scratch,attempt,q=>db.request(peer,q))
    assert.equal(result.code,'Accepted')
  }finally{db.close()}
  const file=path.join(local.authority,'synthetic.db'),prepared=path.join(scratch,'synthetic.db')
  acceptanceOnly(rows(file),rows(prepared))
  const data=bytes(change(prepared,attempt,ack,head.digest))
  write(witness,'change',data)
  assert(read(witness,'change').equals(data))
  interrupt('prepared')
  assert.equal(digest(capture(local)),digest(new Map([...files,[attempt+'.ack',ack]])))
  const seal=bytes({version:1,parent:head.digest,intent:sha(intent),change:sha(data)})
  write(witness,'decision',seal)
  const delta=decision(witness,head)
  assert.equal(sha(delta.body),result.digest)
  interrupt('decided')
  apply(file,delta,files.get(attempt+'.req'),ack)
  interrupt('commit')
  const next=save(local,store,head.pin,head,interrupt)
  assert.equal(sha(chain(store,next).get(attempt+'.ack')),sha(ack))
  write(witness,'G2',bytes({head:next,parent:head.digest,intent:sha(intent),decision:sha(seal)}))
  current(store,witness)
  interrupt('checkpoint')
  return result
}
module.exports={vault:()=>fresh('prmsg-vault-'),witness:()=>fresh('prmsg-witness-'),baseline,relay,recoverDecision,restore,verifyLocal,inspect}
