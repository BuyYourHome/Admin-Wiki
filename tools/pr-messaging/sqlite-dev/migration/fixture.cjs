'use strict'
// Anonymous structural test vectors. No source paths, real identities or business data.
const {createHash}=require('node:crypto')
const assert=require('node:assert/strict')
const sha=bytes=>createHash('sha256').update(bytes).digest('hex')
const shape=require('./synthetic.json')
const at=n=>new Date(Date.UTC(2001,0,1,0,0,n)).toISOString()
const uuid=k=>'00000000-0000-4000-8000-'+k.slice(1).padStart(12,'0')
function fixture(){
  const holds=[], rows=[]
  for(const [key,dispatchKey,parentKey,machine,target,origin,from,state,type,budget,outcomes,ids,
    binding,valid,route,missing,hold,review,room] of shape){
    const label=k=>k===null?null:'fixture-'+k
    const id=label(key),dispatch=label(dispatchKey),parent=label(parentKey)
    const task=uuid(target),sender=uuid(from)
    const [used,max]=budget.split('/').map(Number)
    const destination={machine,task_id:task,project_room:room}
    const immutable={
      message_type:type??'',parent_message_id:parent??'',
      source:{machine:origin,task_id:sender,project_room:'fixture-'+sender},destination,
      authorization:missing?{business_action_authorized:false}:
        {authorized_by:'fixture',instruction:'Offline simulation',business_action_authorized:false},
      references:[],payload:{synthetic_test:true,body:'Synthetic résumé & <check> '+id}
    }
    const digest=valid?sha(JSON.stringify(immutable)):'0'.repeat(64)
    const identity={message_id:id,dispatch_id:dispatch,payload_hash:digest}
    const receipt=binding==='None'?null:{...destination,accepted_at_utc:at(10),
      ...(binding==='Direct'?identity:{})}
    const attempts=ids.map((attempt_id,i)=>({attempt_id,outcome:outcomes[i],
      started_at_utc:at(2*i+1),completed_at_utc:outcomes[i]==='Pending'?null:at(2*i+2)}))
    const record={...identity,...immutable,message_type:type,parent_message_id:parent,
      authoritative:true,created_at_utc:at(0),state,max_attempts:max,attempt_count:used,attempts,
      receipt,events:receipt?[{event:'Accepted',actor:destination,at_utc:at(10)}]:[],
      status_updates:[],result:review==='parent'?{state,machine,completed_at_utc:at(11)}:null}
    rows.push({raw:JSON.stringify(record),review})
    if(hold)holds.push({...identity,...destination,generation:'fixture-g1',owner:'owner-'+machine,
      attempt_id:ids[0]??'journal-only',disposition:hold,marker:hold==='submitted',
      phase:hold==='submitted'?'submitted':'planned'})
  }
  assert.equal(rows.length,141)
  return {rows,holds}
}
// The fixture generator is the independent source of the expected inventory.
// A caller cannot supply an alternative registry or expected manifest.
const registry={r1:['h1','t1'],r2:['h1','t3'],r3:['h2','t5'],r4:['h2','t8'],
  r5:null,r6:['h1','t2'],r8:null,r9:['h3','t11']}
for(const endpoint of Object.values(registry))if(endpoint)endpoint[1]=uuid(endpoint[1])
function registryMatches(destination){
  const endpoint=registry[destination.project_room]
  return !!endpoint && endpoint[0]===destination.machine && endpoint[1]===destination.task_id
}
module.exports={fixture,sha,registryMatches}
