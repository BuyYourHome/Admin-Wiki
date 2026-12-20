'use strict'
// Entirely local. No socket, CLI, real identities or user-supplied paths.
const assert=require('node:assert/strict')
const fs=require('node:fs'),os=require('node:os'),path=require('node:path')
const {randomUUID}=require('node:crypto')
const {spawnSync}=require('node:child_process')
const {sha,create,reopen}=require('./authority.cjs')
const {peer}=require('../demo.cjs')
const {dispatch,collect,recipient,workspace}=require('../worker.cjs')
const task='Synthetic test only. Return the SHA-256 of the UTF-8 text OA34. No business action.'
const answer=sha('OA34')
function files(dir){
  assert.equal(path.dirname(dir),fs.realpathSync(os.tmpdir()))
  assert.match(path.basename(dir),/^room34-[a-zA-Z0-9]{6}$/)
  assert.equal(fs.realpathSync(dir),dir)
  return {
    put:(name,obj)=>fs.writeFileSync(path.join(dir,name),JSON.stringify(obj),{flag:'wx',flush:true}),
    get:name=>JSON.parse(fs.readFileSync(path.join(dir,name),'utf8'))
  }
}
// Only the room role writes intent, acknowledgment and result evidence.
function room({dir,step,id,challenge}){
  const {put,get}=files(dir)
  if(step==='send')return put('send',{op:'Send',id,dest:'dev-a',body:task})
  const request=()=>JSON.parse(workspace(dir,id).read('req'))
  if(step==='request'||step==='return'){
    const r=request()
    assert.equal(r.attempt,id)
    assert.equal(r.dest,step==='request'?'dev-a':'dev-sender')
    assert.equal(r.body,step==='request'?task:answer)
    if(step==='return'){
      const link=get('link')
      assert.equal(link.parent,get('send').id)
      assert.equal(link.result,r.id)
      assert.equal(link.hash,r.hash)
    }
    recipient(dir,id,challenge)
    return
  }
  if(step==='result'){
    const {payload:p,id:result,hash}=get('result')
    assert.equal(p.parent_message_id,get('send').id)
    assert.equal(result,request().id)
    assert.equal(hash,request().hash)
    assert.equal(p.body,answer)
    assert.equal(p.state,'Completed')
    return put('seen',{result,hash,parent:p.parent_message_id})
  }
  const {state,body,...proof}=get(step+'-work')
  assert.equal(body,task)
  assert.equal(proof.attempt,id)
  assert.equal(proof.hash,request().hash)
  if(step==='start'){
    assert.equal(state,'Accepted')
    return put('start',{op:'Processing',...proof})
  }
  assert.equal(step,'finish')
  assert.equal(state,'Processing')
  put('finish',{op:'Completed',...proof,summary:sha('OA34'),evidence:'synthetic-utf8-sha256',blocker:''})
}
function child(input){
  const p=spawnSync(process.execPath,[__filename,'room'],{input:JSON.stringify(input),
    encoding:'utf8',timeout:15000,windowsHide:true})
  assert.equal(p.status,0,p.stderr)
}
async function run(){
  const dir=()=>fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()),'room34-'))
  const source=dir(),target=dir(),s=files(source),d=files(target)
  const sender=peer('dev-sender'),dest=peer('dev-a')
  const id='dev-oa34-'+randomUUID()
  let db=create()
  const restart=()=>{const folder=db.dir;db.close();db=reopen(folder)}
  const call=(actor,q)=>db.request(actor,q)
  const parent={msg:id,dispatch:id,machine:sender.machine}
  async function leg(folder,step,expected,destination){
    const worker=peer(),collector=peer()
    const sent=await dispatch(folder,q=>{
      const reply=call(worker,q)
      if(reply.code==='Reserved'){
        assert.equal(reply.msg,expected)
        assert.equal(reply.dest,destination)
      }
      if(reply.code==='Granted'){
        const copy=reopen(db.dir)
        try{
          const a=copy.audit().attempts.find(x=>x.id===reply.attempt)
          assert(a&&a.status==='Uncertain'&&a.msg===expected&&a.report===null)
        }finally{copy.close()}
      }
      return reply
    },(attempt,challenge)=>child({dir:folder,step,id:attempt,challenge}))
    assert.equal(sent.code,'Submitted')
    restart()
    const receipt=await collect(folder,sent.id,q=>call(collector,q))
    assert.equal(receipt.code,'Accepted')
    assert.equal(call(collector,{op:'GetAttempt',attempt:sent.id}).digest,receipt.digest)
    return sent.id
  }
  try{
    for(const i of [0,1])assert.equal(call(sender,{op:'Send',id:'dev-held-'+i,dest:'dev-held-'+i,body:'Held'}).code,'Queued')
    child({dir:source,step:'send',id})
    const send=s.get('send')
    assert.deepEqual(send,{op:'Send',id,dest:dest.task,body:task})
    const msg=call(sender,send)
    assert.equal(msg.code,'Queued')
    parent.hash=msg.hash
    const first=await leg(target,'request',id,dest.task)
    for(const step of ['start','finish']){
      const work=call(dest,{op:'Work'}).items
      assert.equal(work.length,1)
      assert.equal(work[0].msg,id)
      d.put(step+'-work',work[0])
      child({dir:target,step,id:first})
      const q=d.get(step)
      assert.equal(q.op,step==='start'?'Processing':'Completed')
      assert.equal(q.attempt,first)
      if(step==='finish')assert.equal(q.summary,answer)
      const reply=call(dest,q)
      assert.equal(reply.code,q.op)
      restart()
    }
    const messages=db.audit().messages
    const reply=messages.find(m=>m.dest===sender.task)
    assert.equal(reply.state,'Queued')
    assert.equal(call(sender,{op:'GetResult',...parent}).code,'Waiting')
    const hash=sha(JSON.stringify([reply.id,reply.id,dest.task,sender.task,sender.machine,
      JSON.stringify({type:'result',parent_message_id:id,parent_dispatch_id:id,parent_hash:msg.hash,
      state:'Completed',body:answer,evidence:'synthetic-utf8-sha256',blocker:'',synthetic_test:true,
      business_action_authorized:false,business_action_performed:false,external_action_performed:false})]))
    s.put('link',{parent:id,result:reply.id,hash})
    const second=await leg(source,'return',reply.id,sender.task)
    restart()
    const result=call(sender,{op:'GetResult',...parent})
    assert.equal(result.code,'Result')
    assert.equal(result.hash,hash)
    s.put('result',result)
    child({dir:source,step:'result',id:second})
    assert.deepEqual(s.get('seen'),{result:reply.id,hash,parent:id})
    assert.deepEqual(call(peer(),{op:'OpenAttempts'}).ids,[])
    assert.equal(call(peer(),{op:'ReserveNext'}).code,'Idle')
    const a=db.audit()
    assert.equal(a.messages.filter(m=>m.state==='Queued'&&m.dest.startsWith('dev-held-')).length,2)
    assert.equal(a.attempts.length,2)
    assert.equal(a.receipts.length,2)
    for(const code of ['Granted','Submitted','Accepted','Processing','Completed'])
      assert.equal(a.events.filter(e=>e.code===code).length,['Processing','Completed'].includes(code)?1:2)
    for(const [folder,key] of [[target,first],[source,second]]){
      const row=a.attempts.find(x=>x.id===key)
      assert.equal(row.report,workspace(folder,key).read('fake').toString())
      assert.equal(a.receipts.find(x=>x.attempt_id===key).ack_sha256,sha(workspace(folder,key).read('ack')))
    }
    return {mode:'local fake only',id,result:reply.id,first,second,attempts:a.attempts.length,
      receipts:a.receipts.length,sourceConfirmed:true,holds:2,businessActions:0}
  }finally{db.close()}
}
if(require.main===module){
  if(process.argv[2]==='room')room(JSON.parse(fs.readFileSync(0,'utf8')))
  else run().then(x=>console.log(JSON.stringify(x)))
}
module.exports={run}
