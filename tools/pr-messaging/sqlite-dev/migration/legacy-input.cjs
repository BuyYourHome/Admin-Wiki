'use strict'
const assert=require('node:assert/strict')
const {spawnSync}=require('node:child_process')
const path=require('node:path')
const sha=b=>require('node:crypto').createHash('sha256').update(b).digest('hex')
const json=JSON.stringify
const kinds=['record','spool','journal','marker','cli','holds','fragment']
const fold=s=>s.toLowerCase()
const key=s=>typeof s==='string'&&/^[a-z0-9][a-z0-9._-]{0,127}$/i.test(s)

// JSON.parse alone would silently take the last duplicate property. Check keys
// in each object (including escaped and case variants) before using any fields.
function parse(bytes){
  const text=new TextDecoder('utf-8',{fatal:true}).decode(bytes)
  const stack=[]
  for(const match of text.matchAll(/"(?:[^"\\]|\\.)*"|[{}\[\]]/g)){
    const t=match[0]
    if(t==='{'||t==='['){
      assert(stack.length<25,'Depth')
      stack.push(new Set())
    }else if(t==='}'||t===']')stack.pop()
    else if(/^\s*:/.test(text.slice(match.index+t.length))){
      const names=stack.at(-1),name=fold(JSON.parse(t))
      assert(!names.has(name),'Duplicate key')
      names.add(name)
    }
  }
  const value=JSON.parse(text,(_,v,context)=>{
    if(typeof v==='number'){
      assert(Number.isSafeInteger(v)&&context.source===String(v),'Noncanonical number')
    }
    return v
  })
  assert(value&&typeof value==='object'&&!Array.isArray(value))
  return value
}
function manifest(revision,policy,files){
  const entries=files.map(f=>[f.slot,f.kind,f.host,sha(f.bytes)])
  entries.sort(([a],[b])=>a<b?-1:a>b?1:0)
  return {revision,policy,entries}
}
function read(input,expected){
  // The expected SHA-256 is supplied separately by the trusted test driver.
  const files=input.files.map(f=>({slot:f.slot,kind:f.kind,host:f.host,bytes:Buffer.from(f.bytes)}))
  const policy=JSON.parse(json(input.policy))
  const m=manifest(input.revision,policy,files)
  assert.equal(sha(json(m)),expected,'Inventory drift')
  assert(/^dev-[a-z0-9-]+$/.test(m.revision)&&key(m.revision))
  assert(policy.holds.length===2 && new Set(policy.holds.map(h=>fold(h.task_id))).size===2)
  const hosts=new Set()
  for(const h of policy.hosts){
    assert(key(h.machine)&&key(h.owner)&&key(h.generation)&&key(h.sid)&&!hosts.has(fold(h.machine)))
    hosts.add(fold(h.machine))
  }
  assert(hosts.size>0)
  const slots=new Set()
  for(const f of files){
    assert(key(f.slot)&&!slots.has(fold(f.slot))&&kinds.includes(f.kind)&&policy.hosts.some(h=>h.machine===f.host),'Invalid source')
    slots.add(fold(f.slot))
    f.reasons=new Set()
    if(f.kind==='fragment'){f.reasons.add('unpublished-fragment');continue}
    try{f.value=parse(f.bytes)}catch{f.reasons.add('invalid-json-or-precision');continue}
    if(['record','spool'].includes(f.kind)){
      const r=f.value
      assert(r.payload?.synthetic_test===true&&r.authorization?.business_action_authorized===false,'Synthetic data only')
    }
  }
  files.sort((a,b)=>a.slot<b.slot?-1:a.slot>b.slot?1:0)
  return {files,policy,revision:m.revision}
}
function verify(files){
  const records=files.filter(f=>f.value&&['record','spool'].includes(f.kind))
  if(!records.length)return
  const child=spawnSync('pwsh',['-NoProfile','-NonInteractive','-File',path.join(__dirname,'Verify-Legacy.ps1')],{
    input:json(records.map(f=>f.bytes.toString('base64'))),encoding:'utf8',maxBuffer:32*1024*1024,timeout:180000})
  assert.equal(child.status,0,'Offline canonical verification failed')
  const report=JSON.parse(child.stdout)
  assert(Array.isArray(report)&&report.length===records.length)
  records.forEach((f,i)=>{f.check=report[i]})
}
module.exports={sha,json,key,fold,manifest,read,verify}
