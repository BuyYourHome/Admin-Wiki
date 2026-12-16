'use strict'
const assert=require('node:assert/strict')
const {sha,json,key,fold,read,verify}=require('./legacy-input.cjs')
const text=v=>typeof v==='string'?v:null
const number=v=>Number.isSafeInteger(v)?v:null
const pair=(m,a)=>json([m,a])
const terminal=['Completed','Blocked','Rejected as Wrong Room','Needs Wes']
function index(rows,get){
  const map=new Map()
  for(const f of rows){
    const k=get(f)
    if(!map.has(k))map.set(k,[])
    map.get(k).push(f)
  }
  return map
}
function issue(rows,code){for(const x of rows)x.reasons.add(code)}
function inspect(f,policy){
  const r=f.value,c=f.check,spool=f.kind==='spool'
  const bad=reason=>f.reasons.add(reason)
  const uuid=v=>typeof v==='string'&&/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(v)
  if(!key(r.message_id)||r.message_id.length<3||!key(r.dispatch_id)||r.dispatch_id.length<3||
     !uuid(r.destination?.task_id)||!uuid(r.source?.task_id)||!key(r.source?.machine)||
     !key(r.destination?.machine)||!r.source?.project_room)bad('identity')
  if(!r.authorization.authorized_by||!r.authorization.instruction)bad('authorization')
  if(policy.routes.filter(t=>t.task_id===r.destination?.task_id&&t.machine===r.destination?.machine&&
    t.room===r.destination?.project_room&&t.types.includes(r.message_type)).length!==1)bad('route')
  if(!c.method)bad('payload-hash')
  if(r.authoritative!==!spool||!(spool?['Pending Host']:['Queued','Delivery Attempted','Delivery Ambiguous','Accepted','Processing',...terminal]).includes(r.state))bad('state')
  if(!Array.isArray(r.attempts)||number(r.attempt_count)!==r.attempts?.length||
      !Number.isSafeInteger(r.max_attempts)||r.max_attempts<1||r.attempt_count>r.max_attempts)bad('attempt-budget')
  if(!Object.hasOwn(r,'receipt')||!Object.hasOwn(r,'result'))bad('missing-lifecycle')
  if((r.receipt!=null&&!c.receipt)||Boolean(r.receipt)!==['Accepted','Processing',...terminal].includes(r.state))bad('receipt')
  if((r.result!=null&&!c.terminal)||Boolean(r.result)!==terminal.includes(r.state))bad('result')
  if(r.administrative_closure!=null&&!c.closure)bad('closure')
  if(spool&&(r.attempt_count||r.receipt||r.result||r.administrative_closure))bad('spool-lifecycle')
  if(!spool&&text(r.state)?.startsWith('Delivery')&&!r.attempt_count)bad('missing-attempt')
  f.status=spool?'SPOOL':c.closure?'RETIRED':c.terminal?'HISTORY':'REVIEW'
}
function project(input,expected){
  const {files,policy,revision}=read(input,expected)
  verify(files)
  const legacy=[],evidence=[],veto=new Map()
  const ban=(r,attempt,reason)=>{
    const row=[text(r.destination?.machine)||'unknown',text(r.destination?.task_id)||'unknown',text(r.message_id)||'unknown',attempt||'',reason]
    veto.set(json(row),row)
  }
  const docs=files.filter(f=>f.check)
  const central=docs.filter(f=>f.kind==='record')
  const byId=index(central,f=>fold(text(f.value.message_id)||''))
  const matches=id=>byId.get(fold(text(id)||''))||[]
  const unique=id=>{
    const hits=matches(id)
    return hits.length===1&&hits[0].value.message_id===id?hits[0]:null
  }
  const attempts=[],journals=[],signals=[]
  for(const f of docs){
    inspect(f,policy)
    const r=f.value,c=f.check
    legacy.push([f.slot,text(r.message_id),text(r.dispatch_id),text(r.parent_message_id),text(r.destination?.task_id),
      text(r.destination?.machine),text(r.state),text(r.payload_hash),c.method||null,
      r.receipt?(c.receipt?(r.receipt.message_id?'direct':'legacy-event'):'unverified'):'absent',
      text(r.result?.state),text(r.administrative_closure?.disposition),number(r.max_attempts),number(r.attempt_count)])
    if(r.parent_message_id!=null&&(!unique(r.parent_message_id)||r.parent_message_id===r.message_id))f.reasons.add('parent')
    if(!Array.isArray(r.attempts))continue
    for(const [i,a] of r.attempts.entries()){
      evidence.push([f.slot,i,text(r.message_id),text(a?.attempt_id),text(a?.outcome)||'unknown',json(a)])
      if(!key(a?.attempt_id)||!['Delivered','Pending','DeliveryAmbiguous','Failed','NotDelivered'].includes(a?.outcome))f.reasons.add('attempt')
      if(f.kind==='record'&&key(a?.attempt_id)){
        attempts.push({f,id:a.attempt_id,mid:r.message_id})
        if(!c.closure&&!c.receipt&&a.outcome!=='NotDelivered')ban(r,a.attempt_id,'unconfirmed')
      }
    }
  }
  // A parent reference is not a completion receipt. Flag cycles and invalid return routes.
  for(const f of docs){
    const r=f.value,seen=new Set([r.message_id])
    let parent=r.parent_message_id
    while(parent){
      const p=unique(parent)
      if(!p){f.reasons.add('parent');break}
      if(seen.has(parent)){f.reasons.add('parent-cycle');break}
      seen.add(parent)
      parent=p.value.parent_message_id
    }
    if(r.message_type==='result'){
      const p=unique(r.parent_message_id)
      if(!p?.check.terminal||p.value.source?.task_id!==r.destination?.task_id||
         p.value.source?.machine!==r.destination?.machine||p.value.destination?.task_id!==r.source?.task_id||
         p.value.destination?.machine!==r.source?.machine)f.reasons.add('result-link')
    }
  }
  for(const list of index(attempts,a=>fold(a.id)).values()){
    if(list.length>1)issue(list.map(x=>x.f),'attempt-id-collision')
  }
  for(const field of ['message_id','dispatch_id']){
    for(const list of index(docs.filter(f=>key(f.value[field])),f=>fold(f.value[field])).values()){
      if(list.length<2)continue
      const identities=new Set(list.map(({value:r})=>json([r.message_id,r.dispatch_id,r.payload_hash,r.max_attempts])))
      if(identities.size>1){issue(list,field+'-conflict');continue}
      const live=list.filter(f=>f.kind==='record')
      if(live.length>1)issue(list,'multiple-central-copies')
      else for(const f of list.filter(f=>f.kind==='spool').slice(live.length?0:1))f.status='DUPLICATE'
    }
  }
  const registers=files.filter(f=>f.kind==='holds')
  assert.equal(registers.length,1,'Required register missing or repeated')
  const register=registers[0],reg=register.value
  assert(reg&&reg.schema_version===1)
  assert.deepEqual(reg.holds,policy.holds,'Hold register drift')
  const hostOf=f=>policy.hosts.find(h=>h.machine===f.host)
  const sameHost=(f,v)=>['machine','sid','owner','generation'].every(k=>v[k]===hostOf(f)[k])
  assert(sameHost(register,reg),'Register ownership')
  for(const h of policy.hosts){
    const local=files.filter(f=>f.kind==='journal'&&f.host===h.machine)
    assert.equal(local.length,1,'Journal missing or repeated')
    const f=local[0],j=f.value
    assert(j?.schema_version===2&&sameHost(f,j)&&Array.isArray(j.entries),'Untrusted journal')
    for(const [i,e] of j.entries.entries()){
      evidence.push([f.slot,i,text(e?.message_id),text(e?.attempt_id),text(e?.phase)||'unknown',json(e)])
      assert(key(e?.message_id)&&key(e.attempt_id),'Unbound journal evidence')
      journals.push({f,e})
    }
  }
  for(const f of files.filter(f=>['marker','cli'].includes(f.kind))){
    const e=f.value
    if(!key(e?.message_id)||!key(e.attempt_id)){
      issue([f,...matches(e?.message_id)],'signal-identity')
      continue
    }
    signals.push({f,e})
    evidence.push([f.slot,0,e.message_id,e.attempt_id,f.kind,json(e)])
  }
  const exact=o=>pair(o.e.message_id,o.e.attempt_id)
  const logs=index(journals,exact),proof=index(signals,exact)
  const history=index(attempts,x=>pair(x.mid,x.id))
  // Fold for collision detection only. A journal can join central history
  // only on the exact original pair, including case.
  const centralIds=index(attempts,x=>fold(x.id))
  for(const {f,e} of journals){
    const owners=centralIds.get(fold(e.attempt_id))
    if(owners&&owners.some(x=>x.mid!==e.message_id||x.id!==e.attempt_id)){
      issue([f,...matches(e.message_id),...owners.map(x=>x.f)],'attempt-id-collision')
    }
  }
  for(const list of index(journals,x=>fold(x.e.attempt_id)).values()){
    if(list.length>1)for(const {f,e} of list)issue([f,...matches(e.message_id)],'journal-id-collision')
  }
  for(const {f,e} of signals){
    const k=pair(e.message_id,e.attempt_id),doc=unique(e.message_id)
    if(!doc||logs.get(k)?.length!==1||logs.get(k)[0].f.host!==f.host||
        proof.get(k).filter(x=>x.f.kind===f.kind).length!==1){
      f.reasons.add('unmatched-signal')
      if(doc)doc.reasons.add('unmatched-signal')
    }
  }
  for(const {f,e} of journals){
    const k=pair(e.message_id,e.attempt_id),doc=unique(e.message_id),r=doc?.value
    const attached=proof.get(k)||[]
    const bad=code=>issue([f,...matches(e.message_id),...attached.map(x=>x.f)],code)
    if(!r||logs.get(k).length!==1||r.dispatch_id!==e.dispatch_id||!key(e.dispatch_id)||
        r.payload_hash!==e.payload_hash||r.destination?.task_id!==e.destination_task_id||
        r.destination?.machine!==f.host)bad('journal-binding')
    if(!['outcome','submission_started_at_utc','submission_completed_at_utc','submission_evidence'].every(field=>Object.hasOwn(e,field)))bad('incomplete-journal')
    const early=['planned','claimed'].includes(e.phase)
    if(!['planned','claimed','submission_started','submitted','awaiting_completion','closed','unresolved'].includes(e.phase))bad('journal-phase')
    if(e.phase!=='planned'&&!(e.phase==='closed'&&e.outcome==='NotClaimed')&&history.get(k)?.length!==1)bad('central-attempt')
    const submissionTrace=attached.length>0||e.submission_evidence!==null||
      e.submission_started_at_utc!==null||e.submission_completed_at_utc!==null
    if(e.phase==='closed'&&e.outcome==='NotClaimed'&&(history.has(k)||submissionTrace))bad('contradicted-nonclaim')
    if(e.phase==='submitted'&&(e.submission_evidence?.queue_acknowledged!==true||!key(e.submission_evidence.queue_message_id)||
        e.submission_evidence.submission_marker_present!==true||e.submission_evidence.timed_out!==false||
        e.submission_evidence.exit_code!==0||!e.submission_started_at_utc||!e.submission_completed_at_utc))bad('submitted-evidence')
    if(early&&submissionTrace)bad('early-submission-evidence')
    if(!early&&e.phase!=='closed'&&!attached.some(x=>x.f.kind==='marker'))bad('missing-marker')
    for(const a of attached){
      if(a.f.kind==='marker'){
        const args=a.e.arguments
        if(!Array.isArray(args)||args.length!==5||args[0]!=='queue'||args[1]!=='--thread'||args[2]!==e.destination_task_id||
           args[3]!=='--message'||args[4]!=='Synthetic only. MessageId '+e.message_id+'; payload_hash '+e.payload_hash+'.')bad('marker-binding')
      }else if(a.e.thread_id!==e.destination_task_id||a.e.submitted!==true||a.e.timed_out!==false||a.e.exit_code!==0||a.e.accepted!==false||
        a.e.queue_message_id!==e.submission_evidence?.queue_message_id||!key(a.e.queue_message_id))bad('cli-conflict')
    }
    if(r&&e.phase==='closed'&&e.outcome==='NotDelivered'&&(attached.length||e.submission_evidence?.queue_acknowledged))bad('contradicted-nondelivery')
    if(e.phase!=='closed'&&r)ban(r,e.attempt_id,'open-journal')
  }
  assert.deepEqual(new Set(policy.holds.map(h=>h.disposition)),new Set(['unknown','submitted']))
  for(const [i,h] of policy.holds.entries()){
    const doc=unique(h.message_id),r=doc?.value,k=pair(h.message_id,h.attempt_id)
    const entries=logs.get(k)||[],e=entries[0]?.e
    assert(r&&!doc.reasons.size&&entries.length===1&&!r.receipt&&!r.result&&!r.administrative_closure,'Held identity conflict')
    assert(h.machine===register.host&&h.machine===entries[0].f.host&&h.machine===r.destination.machine&&
      h.owner===reg.owner&&h.generation===reg.generation&&h.task_id===r.destination.task_id&&
      h.payload_hash===r.payload_hash&&h.dispatch_id===r.dispatch_id&&h.project_room===r.destination.project_room,'Hold binding')
    if(h.disposition==='unknown')assert(h.phase===e.phase&&e.phase==='planned'&&e.outcome===null&&r.attempt_count===0&&!proof.has(k)&&!h.marker,'Unknown claim drift')
    else assert(h.phase===e.phase&&h.marker===true&&e.phase==='submitted'&&e.outcome==='QueuedAwaitingReceipt'&&proof.get(k)?.some(x=>x.f.kind==='marker')&&
      r.attempts.some(t=>t.attempt_id===h.attempt_id&&t.outcome==='Pending'),'Submitted hold drift')
    evidence.push([register.slot,i,h.message_id,h.attempt_id,h.disposition,json(h)])
    doc.status='HELD'
    ban(r,h.attempt_id,'permanent-'+h.disposition)
  }
  for(const f of central){
    const r=f.value
    if(f.reasons.size&&key(r.message_id)&&key(r.destination?.machine)&&key(r.destination?.task_id))ban(r,'','quarantine')
  }
  const artifacts=files.map(f=>[f.slot,f.kind,f.host,f.bytes,sha(f.bytes),
    f.reasons.size?'QUARANTINE':f.status||'EVIDENCE',json([...f.reasons].sort())])
  return {inventory:[[revision,expected,json(policy)]],artifacts,legacy,evidence,veto:[...veto.values()]}
}
module.exports={project}
