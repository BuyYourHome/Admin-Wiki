'use strict'
// Synthetic, fixed-root storage only. No network client or scheduler.
const fs=require('node:fs'),path=require('node:path'),os=require('node:os')
const assert=require('node:assert/strict')
const {sha}=require('../authority.cjs')
const {baseline,vault,witness,relay,restore,recoverDecision,verifyLocal}=require('./recovery.cjs')
const encode=v=>Buffer.from(JSON.stringify(v))
const temp=()=>fs.realpathSync(os.tmpdir())
const key=/^(G1|pending|change|decision|G2|hour-\d+|night-\d+|week-\d+)$/
function directory(){
  return fs.mkdtempSync(path.join(temp(),'prmsg-sim-'))
}
function check(dir){
  assert.equal(path.dirname(dir),temp())
  assert.match(path.basename(dir),/^prmsg-sim-[A-Za-z0-9]{6}$/)
  assert.equal(fs.realpathSync(dir),dir)
}
function put(dir,name,b){
  const fd=fs.openSync(path.join(dir,name),'wx')
  try{fs.writeFileSync(fd,b);fs.fsyncSync(fd)}finally{fs.closeSync(fd)}
}
function get(dir,name){
  const file=path.join(dir,name),s=fs.lstatSync(file)
  assert(s.isFile()&&s.nlink===1&&fs.realpathSync(file)===file)
  return fs.readFileSync(file)
}
// The simulated independent anchor stores only the ordered names and hashes.
// A pending upload prevents fallback even if the storage provider loses its copy.
function channel({objects,anchor},fault=()=>{}){
  check(objects);check(anchor)
  function inventory(){
    const names=fs.readdirSync(anchor).sort(),items=new Map()
    let parent=null
    for(const [i,n] of names.entries()){
      assert.equal(n,String(i+1).padStart(8,'0'),'Missing anchor')
      const raw=get(anchor,n),entry=JSON.parse(raw)
      assert.equal(entry.parent,parent)
      assert(key.test(entry.name)&&!items.has(entry.name))
      items.set(entry.name,entry.hash)
      parent=sha(raw)
    }
    for(const n of fs.readdirSync(objects))assert(items.has(n),'Untracked remote object')
    return {items,parent}
  }
  function read(name){
    fault(name,'get')
    const hash=inventory().items.get(name)
    assert(hash,'Unknown object')
    const b=get(objects,name)
    assert.equal(sha(b),hash,'Remote digest mismatch')
    return b
  }
  function publish(name,b){
    assert(key.test(name))
    const {items,parent}=inventory()
    assert(!items.has(name),'Already reserved')
    const record=encode({name,hash:sha(b),parent})
    const seq=String(items.size+1).padStart(8,'0')
    put(anchor,seq,record)
    assert(get(anchor,seq).equals(record))
    fault(name,'before')
    const mode=fault(name,'transfer')
    if(mode==='interrupt'){
      put(objects,name,b.subarray(0,Math.floor(b.length/2)))
      throw Error('Interrupted upload')
    }
    const data=Buffer.from(b)
    if(mode==='corrupt')data[0]^=1
    put(objects,name,data)
    fault(name,'reply')
    assert(read(name).equals(b),'Readback mismatch')
  }
  return {publish,read,names:()=>[...inventory().items.keys()]}
}
function location(){return {objects:directory(),anchor:directory()}}
function setup(local,pin){
  const store=vault(),proof=witness()
  baseline(local,store,pin,proof)
  return {store,proof,cloud:location(),disk:location(),offline:location()}
}
const namesFor=g=>g===1?['G1']:['G1','pending','change','decision','G2']
function pack(store,proof,g){
  const paths=[]
  for(const n of namesFor(g))paths.push(['w',n,get(proof,n).toString('base64')])
  for(let i=1;i<=g;i++){
    const dir=path.join(store,'G'+i)
    assert.equal(fs.realpathSync(dir),dir)
    for(const n of fs.readdirSync(dir).sort())paths.push(['G'+i,n,get(dir,n).toString('base64')])
  }
  return encode({g,paths})
}
function unpack(data){
  const {g,paths}=JSON.parse(data)
  assert(g===1||g===2)
  const store=vault(),proof=witness()
  for(let i=1;i<=g;i++)fs.mkdirSync(path.join(store,'G'+i))
  for(const [group,name,b] of paths){
    assert(['G1','G2','w'].includes(group))
    assert(/^[a-zA-Z0-9-]+(\.[a-z]+)?$/.test(name))
    put(group==='w'?proof:path.join(store,group),name,Buffer.from(b,'base64'))
  }
  assert(pack(store,proof,g).equals(data))
  return {store,proof,g}
}
function latest(cloud){
  const names=cloud.names().filter(n=>!n.startsWith('night-'))
  assert.deepEqual(names,namesFor(2).slice(0,names.length),'Invalid generation order')
  assert(names.length>0,'Missing baseline')
  const copy=unpack(cloud.read('G1'))
  assert.equal(copy.g,1)
  for(const name of names.slice(1))put(copy.proof,name,cloud.read(name))
  return {...copy,names}
}
function recover(remote){
  const {store,proof,names}=latest(channel(remote))
  if(names.length===1)return {...restore(store,proof),dispatchAllowed:false}
  return recoverDecision(store,proof)
}
function mirror(plan,local,fault){
  verifyLocal(local,plan.store,plan.proof)
  assert.deepEqual(fs.readdirSync(plan.proof),['G1'],'Bootstrap requires an exact G1 source')
  const cloud=channel(plan.cloud,fault)
  assert.equal(cloud.names().length,0,'Already reserved or nonempty destination')
  const data=pack(plan.store,plan.proof,1)
  cloud.publish('G1',data)
  const copy=latest(cloud)
  assert.equal(copy.names.length,1)
  verifyLocal(local,copy.store,copy.proof)
}
async function accept(plan,local,attempt,fault){
  const cloud=channel(plan.cloud,fault)
  const remote=latest(cloud)
  assert.equal(remote.names.length,1,'Recovery required before further work')
  assert(pack(plan.store,plan.proof,1).equals(pack(remote.store,remote.proof,1)),'Baseline mismatch')
  const phases={pending:'pending',prepared:'change',decided:'decision',checkpoint:'G2'}
  return relay(local,plan.store,plan.proof,attempt,phase=>{
    const name=phases[phase]
    if(!name)return
    cloud.publish(name,get(plan.proof,name))
    // Read every dependency again before the primary commit and the final reply.
    if(name==='decision'||name==='G2'){
      const copy=latest(cloud)
      for(const n of copy.names)assert(get(copy.proof,n).equals(get(plan.proof,n)))
      assert(get(path.join(copy.store,'G1'),'complete.json').equals(get(path.join(plan.store,'G1'),'complete.json')))
      if(name==='G2'){
        const recovered=recoverDecision(copy.store,copy.proof)
        assert.equal(recovered.checkpoint,'MatchedReconstruction')
      }
    }
  })
}
// Each invocation represents one scheduler callback. Times are simulated UTC.
function tick(plan,local,ms,attached=false,fault){
  assert(Number.isSafeInteger(ms)&&ms>=0)
  const hour=Math.floor(ms/3600000),day=Math.floor(hour/24)
  // Source integrity is a global gate. Each destination opens only inside its job.
  verifyLocal(local,plan.store,plan.proof)
  const g=fs.readdirSync(plan.proof).includes('G2')?2:1
  const jobs=[['disk','hour-'+hour]]
  if(hour%24===0)jobs.push(['cloud','night-'+day])
  if(attached&&hour%168===0)jobs.push(['offline','week-'+Math.floor(day/7)])
  const done=[],failures=[]
  for(const [target,name] of jobs){
    try{
      const dest=channel(plan[target],target==='cloud'?fault:undefined)
      if(dest.names().includes(name)){dest.read(name);continue}
      if(target==='cloud'){
        const remote=latest(dest)
        assert.deepEqual(remote.names,namesFor(g),'Unreconciled remote state')
        for(const n of remote.names)assert(get(remote.proof,n).equals(get(plan.proof,n)))
      }
      const data=pack(plan.store,plan.proof,g)
      dest.publish(name,data)
      const copy=unpack(dest.read(name))
      verifyLocal(local,copy.store,copy.proof)
      done.push(name)
    }catch(error){
      failures.push(new Error(name+': '+error.message,{cause:error}))
    }
  }
  if(failures.length){
    const error=new AggregateError(failures,failures.map(e=>e.message).join(' | '))
    error.completed=done
    throw error
  }
  return done
}
function auditSnapshot(remote,name){
  assert(/^(hour|night|week)-\d+$/.test(name))
  const {store,proof}=unpack(channel(remote).read(name))
  return {...restore(store,proof),dispatchAllowed:false,historical:true,reconciliationRequired:true}
}
module.exports={setup,mirror,accept,tick,recover,auditSnapshot}
