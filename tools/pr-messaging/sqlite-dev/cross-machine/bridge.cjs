'use strict'
// Standard streams carry private protocol frames. Launch only through the wrapper.
const assert=require('node:assert/strict')
const {createInterface}=require('node:readline')
const path=require('node:path')
const fs=require('node:fs')
const {fork}=require('node:child_process')
const {authority,plan}=require('./protocol.cjs')
const {dispatch,collect}=require('../worker.cjs')
const {sha}=require('../authority.cjs')
const emit=value=>process.stdout.write(JSON.stringify(value)+'\n')
const [mode,run]=process.argv.slice(2)
const input=createInterface({input:process.stdin,crlfDelay:Infinity})
const frames=input[Symbol.asyncIterator]()
async function read(){
  const row=await frames.next()
  assert(!row.done && row.value.length<=16384)
  return JSON.parse(row.value)
}
function child(dir,id,challenge) {
  return new Promise((resolve,reject)=>{
    const proc=fork(path.resolve(__dirname,'../worker.cjs'),[],{
      execArgv:[],windowsHide:true,stdio:['ignore','ignore','ignore','ipc'],timeout:15000
    })
    let ok=false
    proc.on('error',reject)
    proc.on('message',m=>{ok=m.result?.code==='Acknowledged'})
    proc.on('exit',code=>code===0&&ok?resolve():reject(Error('Recipient failed')))
    proc.send({role:'recipient',dir,id,challenge})
  })
}
async function main(){
  assert.match(run,/^[0-9a-f]{32}$/)
  if(mode==='host'||mode==='offline'){
    const sid=mode==='offline'?'SIMULATED':'S-1-5-21-1521029673-3171984744-1536701252-1011'
    const host=authority(run,sid)
    try{
      emit({ready:true,dir:host.dir})
      for(const [role] of plan) {
        const {observed,wire}=await read()
        emit(host.handle(role,observed,JSON.parse(wire)))
      }
      emit({summary:host.finish()})
    } finally {host.close()}
    return
  }
  assert(['sender','collector'].includes(mode))
  const dir=path.join(fs.realpathSync(require('node:os').tmpdir()),'prmsg-client-'+run)
  let seq=mode==='sender'?0:3
  async function rpc(q){
    const [role,op,code]=plan[seq]
    assert(role===mode && op===q.op)
    emit({run,seq,q})
    const response=await read()
    assert(response.seq===seq++ && response.run===run && response.reply.code===code)
    if(op==='ReserveNext') assert(response.reply.msg==='dev-link-'+run && response.reply.dest==='dev-a')
    if(op==='AuthorizeAttempt'){
      const m=JSON.parse(Buffer.from(response.reply.request,'base64'))
      assert(m.body==='Synthetic status only' && m.machine==='TEST-CLIENT')
    }
    return response.reply
  }
  if(mode==='sender'){
    fs.mkdirSync(dir)
    const r=await dispatch(dir,rpc,(id,notice)=>child(dir,id,notice))
    emit({summary:r})
  }else{
    assert.equal(fs.realpathSync(dir),dir)
    const files=fs.readdirSync(dir)
    assert.equal(files.length,3)
    const id=files.find(x=>x.endsWith('.fake')).slice(0,-5)
    const result=await collect(dir,id,rpc)
    const stored=await rpc({op:'GetAttempt',attempt:id})
    assert(stored.digest===result.digest && stored.digest===sha(JSON.stringify(stored.receipt)))
    assert.deepEqual((await rpc({op:'OpenAttempts'})).ids,[])
    emit({summary:result})
  }
}
main().catch(()=>{process.stderr.write('Stopped. Preserve fixture and reconcile without replay.\n');process.exitCode=1})
  .finally(()=>{input.close();process.stdin.destroy()})
