'use strict'
// Single writer. Each candidate is an isolated SQLite file, never the current generation.
const fs=require('node:fs'),path=require('node:path'),os=require('node:os')
const assert=require('node:assert/strict')
const {randomUUID}=require('node:crypto')
const {gzipSync,gunzipSync}=require('node:zlib')
const {sha,create,reopen}=require('../authority.cjs')
const {rows,checkRequest,checkAck}=require('./recovery-checks.cjs')
const {inspect}=require('./recovery.cjs')
const {build,digest}=require('./legacy-fixture.cjs')
const {importSnapshot}=require('./legacy.cjs')
const {transfer}=require('./sharepoint-change.cjs')
const policy=require('../policy.json')
const legacyPin='bbc3c017b8aa629f4e602154341e32893edb61c9e833d51baf567d66d1260b30'
const dbName='synthetic.db'
const json=v=>Buffer.from(JSON.stringify(v))
const tmp=()=>fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()),'prmsg-dev-'))
const stage=n=>'state-'+String(n).padStart(4,'0')
const sum=files=>sha(json([...files].map(([k,v])=>[k,sha(v)]).sort()))
function baseline(){
  const input=build(true)
  assert.equal(digest(input),legacyPin)
  const dir=importSnapshot(input,legacyPin).dir
  return fs.readFileSync(path.join(dir,'legacy.db'))
}
function read(dir,name){
  const file=path.join(dir,name),s=fs.lstatSync(file)
  assert(s.isFile()&&s.nlink===1&&fs.realpathSync(file)===file)
  return fs.readFileSync(file)
}
function candidate(files){
  const dir=tmp()
  for(const name of ['fixture.id',dbName])
    fs.writeFileSync(path.join(dir,name),files.get(name),{flag:'wx',flush:true})
  return dir
}
function evidence(dir,files){
  const state=rows(path.join(dir,dbName))
  for(const a of state.attempts){
    const req=files.get(a.id+'.req')
    if(a.report!==null){
      checkRequest(req,a,state.messages.find(m=>m.id===a.msg))
      assert.equal(files.get(a.id+'.fake').toString(),a.report)
    }
    if(a.status==='Delivered'){
      checkRequest(req,a,state.messages.find(m=>m.id===a.msg))
      const ack=files.get(a.id+'.ack')
      checkAck(ack,req,a)
      assert.equal(sha(ack),JSON.parse(state.receipts.find(r=>r.attempt===a.id).body).ack_sha256)
    }
  }
}
function decode(pin,data){
  assert.equal(sha(data),pin.digest,'Wrong or damaged generation')
  const obj=JSON.parse(gunzipSync(data,{maxOutputLength:64*1024*1024}))
  assert(obj.schema==='dev-states-1'&&obj.run===pin.run&&obj.seq===pin.seq)
  assert(obj.seq===0?obj.parent===null:/^[a-f0-9]{64}$/.test(obj.parent))
  return obj
}
function start(archive,io=transfer,observe=()=>{}){
  const run=randomUUID(),workspace=tmp()
  let current,blocked=true
  function publish(files,op,code){
    const seq=current?current.pin.seq+1:0
    assert(seq<=9999)
    const changes=[]
    for(const [k,b] of files)if(!current?.files.get(k)?.equals(b))changes.push([k,b.toString('base64')])
    const data=gzipSync(json({schema:'dev-states-1',run,seq,parent:current?.pin.digest??null,
      op,code,changes,snapshot:sum(files)}))
    const pin=Object.freeze({run,seq,stage:stage(seq),digest:sha(data)})
    observe('intent',pin,op,code)
    const returned=io(pin,data)
    assert(returned.equals(data),'Readback mismatch')
    assert.equal(decode(pin,returned).snapshot,sum(files))
    observe('verified',pin,op,code)
    current={pin,files}
    observe('published',pin,op,code)
    blocked=false
  }
  const db=create()
  db.close()
  assert.deepEqual(archive.subarray(0,16),Buffer.from('SQLite format 3\0'))
  publish(new Map([['fixture.id',read(db.dir,'fixture.id')],[dbName,read(db.dir,dbName)],
    ['legacy.db',Buffer.from(archive)],['policy.json',json(policy)]]),'Initialize','Ready')
  function request(peer,q,now=Date.now()){
    assert(!blocked,'Reconciliation required')
    blocked=true
    const files=new Map(current.files),dir=candidate(files),db=reopen(dir)
    let answer
    try{answer=db.request(peer,q,now);db.audit()}finally{db.close()}
    assert.deepEqual(fs.readdirSync(dir).sort(),['fixture.id',dbName])
    const bytes=read(dir,dbName)
    if(bytes.equals(files.get(dbName))){
      assert(!['Queued','Granted','Reserved','Released','Expired','Accepted'].includes(answer.code))
      assert(!(q.op==='ReportSubmission'&&answer.code==='Submitted'))
      blocked=false
      return answer
    }
    files.set(dbName,bytes)
    if(answer.code==='Submitted'||answer.code==='Accepted'){
      assert.match(q.attempt,/^lt-[a-f0-9-]{36}$/)
      for(const ext of answer.code==='Submitted'?['req','fake']:['req','ack']){
        const name=q.attempt+'.'+ext,b=read(workspace,name)
        if(files.has(name))assert(files.get(name).equals(b))
        files.set(name,b)
      }
    }
    evidence(dir,files)
    publish(files,q.op,answer.code)
    return answer
  }
  return {request,workspace,head:()=>current.pin,snapshot:()=>sum(current.files)}
}
function restore({run,seq,digest},io=transfer){
  assert.match(run,/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/)
  assert(Number.isSafeInteger(seq)&&seq>=0&&seq<=9999)
  const chain=[]
  for(let n=seq;n>=0;n--){
    assert.match(digest,/^[a-f0-9]{64}$/)
    const pin={run,seq:n,stage:stage(n),digest}
    const obj=decode(pin,io(pin))
    chain.push(obj)
    digest=obj.parent
  }
  const files=new Map()
  for(const obj of chain.reverse()){
    const names=new Set()
    for(const [name,b64] of obj.changes){
      assert(!names.has(name)&&(!files.has(name)||name===dbName))
      names.add(name)
      files.set(name,Buffer.from(b64,'base64'))
    }
    assert(names.has(dbName))
    assert.equal(sum(files),obj.snapshot)
  }
  assert(files.get('policy.json').equals(json(policy)))
  const snapshot=sum(files)
  files.delete('policy.json')
  const {state,history,persisted}=inspect(files,legacyPin)
  const holds=history.find(x=>x.disposition==='HELD').n
  assert.equal(holds,2)
  return {run,seq,snapshot,holds,dispatchAllowed:false,
    messages:state.messages,attempts:state.attempts,receipts:state.receipts.map(r=>sha(json(r))),
    reservations:persisted.reservations.map(x=>x.status),
    submissions:state.events.filter(x=>x.op==='ReportSubmission').length,
    operations:chain.map(x=>x.op+'/'+x.code)}
}
module.exports={baseline,start,restore,decode}
