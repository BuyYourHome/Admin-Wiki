'use strict'
const {fixture,registryMatches}=require('./fixture.cjs')
const {manifest,json,sha}=require('./legacy-input.cjs')
const at='2001-01-01T00:10:00.000Z'
const utf8=x=>Buffer.from(json(x))
function add(input,slot,kind,host,value){
  input.files.push({slot,kind,host,bytes:Buffer.isBuffer(value)?value:utf8(value)})
}
function digest(input){return sha(json(manifest(input.revision,input.policy,input.files)))}
function rehash(r,mode='plain'){
  const {message_type,parent_message_id,source,destination,authorization,references,payload}=r
  let value=json({message_type:message_type??'',parent_message_id:parent_message_id??'',source,destination,authorization,references,payload})
  if(mode.includes('legacy'))value=value.replaceAll('.123Z','.1230000Z').replace('"references":[]','"references":null')
  if(mode.includes('html'))value=value.replace(/[&<>']/g,ch=>'\\u'+ch.charCodeAt(0).toString(16).padStart(4,'0'))
  r.payload_hash=sha(value)
  return r
}
function build(large=false){
  const {rows,holds}=fixture(),records=rows.map(x=>JSON.parse(x.raw))
  const hosts=['h1','h2','h3'].map(machine=>({machine,owner:'owner-'+machine,generation:'fixture-g1',sid:'dev-'+machine}))
  const routes=[]
  for(const r of records){
    const d=r.destination
    if(!registryMatches(d))continue
    if(!routes.some(t=>t.task_id===d.task_id))routes.push({machine:d.machine,task_id:d.task_id,room:d.project_room,
      types:['request','question','status','result','improvement','decision']})
  }
  const input={revision:'dev-legacy-1',policy:{hosts,routes,holds},files:[]}
  for(const r of records)add(input,r.message_id,'record','h3',r)
  const registers={schema_version:1,...hosts[0],holds}
  add(input,'register','holds','h1',registers)
  const journals=hosts.map(h=>({schema_version:2,...h,entries:[]}))
  const makeEntry=(r,attempt_id,phase)=>({message_id:r.message_id,attempt_id,phase,
    destination_task_id:r.destination.task_id,payload_hash:r.payload_hash,dispatch_id:r.dispatch_id,
    outcome:null,submission_started_at_utc:null,submission_completed_at_utc:null,submission_evidence:null})
  for(const h of holds){
    const r=records.find(x=>x.message_id===h.message_id)
    const entry=makeEntry(r,h.attempt_id,h.phase)
    journals[0].entries.push(entry)
    if(h.marker){
      const queue_message_id='00000000-0000-4000-8000-000000000123'
      Object.assign(entry,{outcome:'QueuedAwaitingReceipt',submission_started_at_utc:at,submission_completed_at_utc:at,
        submission_evidence:{queue_message_id,queue_acknowledged:true,submission_marker_present:true,exit_code:0,timed_out:false}})
      const ids={message_id:h.message_id,attempt_id:h.attempt_id}
      add(input,'marker','marker','h1',{...ids,executable:'fixture.exe',arguments:['queue','--thread',h.task_id,'--message',
        'Synthetic only. MessageId '+h.message_id+'; payload_hash '+h.payload_hash+'.']})
      add(input,'last','cli','h1',{...ids,queue_message_id,thread_id:h.task_id,submitted:true,accepted:false,exit_code:0,timed_out:false})
    }
  }
  const unresolved=records.find(r=>r.message_id==='fixture-m121')
  journals[1].entries.push(makeEntry(unresolved,unresolved.attempts[0].attempt_id,'unresolved'))
  // Stand-in for historical local rows with no evidence of a central claim.
  if(large)for(let i=0;i<10352;i++){
    const entry=makeEntry(records[0],'closed-'+i,'closed')
    entry.outcome='NotClaimed'
    journals[0].entries.push(entry)
  }
  journals.forEach(j=>add(input,'journal-'+j.machine,'journal',j.machine,j))
  function fresh(id){
    const r=structuredClone(records[0])
    return Object.assign(r,{message_id:id,dispatch_id:id,state:'Queued',receipt:null,result:null,events:[],
      payload:{synthetic_test:true,body:id+" & <legacy> 'résumé'",when:'2001-01-01T00:00:00.123Z'}})
  }
  for(const method of ['plain','html','legacy','legacy-html']){
    const r=rehash(fresh('example-'+method),method)
    add(input,r.message_id,'record','h3',method==='html'?Buffer.concat([Buffer.from([239,187,191]),utf8(r)]):r)
  }
  const spool=rehash(fresh('pending-host'))
  spool.authoritative=false;spool.state='Pending Host'
  add(input,'pending','spool','h1',spool)
  const copy=structuredClone(records[0])
  Object.assign(copy,{state:'Pending Host',authoritative:false,receipt:null,events:[]})
  add(input,'spooled-copy','spool','h1',copy)
  const original=rehash(fresh('shared-one'))
  add(input,'first','record','h3',original)
  add(input,'second','record','h3',{...rehash(fresh('shared-two')),dispatch_id:original.dispatch_id})
  add(input,'third','spool','h2',{...spool,message_id:original.message_id,dispatch_id:"conflicting-spool"})
  for(const mode of ['valid','bad']){
    const c=rehash(fresh('retired-'+mode))
    c.max_attempts=c.attempt_count=1;c.state='Delivery Ambiguous'
    c.attempts=[{attempt_id:'spent-'+mode,outcome:'DeliveryAmbiguous',started_at_utc:at,completed_at_utc:at}]
    c.administrative_closure={schema_version:1,disposition:'ExhaustedAmbiguousUndelivered',message_id:c.message_id,
      payload_hash:c.payload_hash,authorized_by:'Wes',actor_task_id:'fictional',closed_at_utc:at,
      delivery_claimed:mode==='bad',business_completion_claimed:false,authorization_reference:'simulation only',
      actor_project_room:'PR Messaging Dispatcher',transport_owner_task_id:'fictional',actor_machine:'h1',
      transport_owner:'low-token-test',transport_generation:'fixture-g1'}
    add(input,'closure-'+mode,'record','h3',c)
  }
  add(input,'broken','record','h3',Buffer.from('{"a":1,"\\u0061":2}'))
  add(input,'fragment','fragment','h3',Buffer.alloc(0))
  return input
}
module.exports={build,digest,add,rehash}
