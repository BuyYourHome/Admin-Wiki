'use strict'
const assert=require('node:assert/strict')
const {peer}=require('../demo.cjs')
const {binding,dispatch,collect,recipient}=require('../worker.cjs')
const {baseline,start,restore}=require('./state-chain.cjs')

async function drill(archive,io,observe){
  const a=start(archive,io,observe)
  const sender=peer('dev-sender'),worker=peer(),collector=peer()
  let time=Date.now()
  const rpc=q=>a.request(worker,q,++time)
  function send(id,dest){
    const q={op:'Send',id,dest,body:'Synthetic'}
    assert.equal(a.request(sender,q,++time).code,'Queued')
    assert.equal(a.request(sender,q,++time).code,'Existing')
  }
  const reserve=()=>rpc({op:'ReserveNext'})
  const authorize=v=>rpc({op:'AuthorizeAttempt',res:v.res,...binding(v),verification:'FAKE_ONLY'})
  for(const i of [0,1])send('dev-held-'+i,'dev-held-'+i)
  assert.equal(reserve().code,'Idle')
  send('dev-lost','dev-b')
  const first=reserve()
  assert.equal(rpc({op:'ReleaseReservation',res:first.res}).code,'Released')
  const expired=reserve()
  time=expired.expires
  assert.equal(authorize(expired).code,'Expired')
  const active=reserve()
  assert.equal(authorize(active).code,'Granted')
  assert.equal(authorize(active).code,'NotReserved')
  send('dev-success','dev-a')
  const sent=await dispatch(a.workspace,rpc,(id,key)=>recipient(a.workspace,id,key))
  const accepted=await collect(a.workspace,sent.id,q=>a.request(collector,q,++time))
  assert.equal(accepted.code,'Accepted')
  const head=a.head()
  const again=await collect(a.workspace,sent.id,q=>a.request(collector,q,++time))
  assert.equal(again.code,'Delivered')
  assert.equal(again.digest,accepted.digest)
  assert.equal(reserve().code,'Idle')
  assert.deepEqual(rpc({op:'OpenAttempts'}).ids,['lt-'+active.res])
  assert.equal(a.head(),head)
  return {head,snapshot:a.snapshot(),receipt:accepted.digest,attempt:sent.id}
}
async function main([mode,run,seq,digest]){
  if(mode==='restore')return restore({run,seq:Number(seq),digest})
  assert.equal(mode,'synthetic-test')
  return drill(baseline(),undefined,(event,pin,op,code)=>console.log(JSON.stringify({event,pin,op,code})))
}
if(require.main===module)main(process.argv.slice(2)).then(r=>console.log(JSON.stringify(r)))
module.exports={drill}
