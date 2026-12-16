'use strict'
const test=require('node:test'), assert=require('node:assert/strict')
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto')
const {prepare,render,verify,sha}=require('./prepare.cjs')
const {binding,collect,recipient}=require('../worker.cjs')
const pin=sha(fs.readFileSync(path.join(__dirname,'SHA256SUMS')))
const random=n=>crypto.randomBytes(n).toString('hex')
const fresh=(simulation=true)=>prepare(crypto.randomUUID(),random(8),pin,simulation)
function setup(t){
  const f=fresh()
  const sid='SIMULATED',run=random(16)
  const h=require(path.join(f.dir,'cross-machine/protocol.cjs')).authority(run,sid)
  t.after(()=>h.close())
  let seq=0
  const frames=[]
  const rpc=q=>{const reply=h.handle(seq<3?'sender':'collector',sid,{run,seq:seq++,q}).reply;frames.push({op:q.op,reply});return reply}
  const r=rpc({op:'ReserveNext'})
  assert.equal(r.dest,f.thread)
  assert.equal(r.hash,f.hash)
  const g=rpc({op:'AuthorizeAttempt',...binding(r),res:r.res,verification:'SIMULATED_CHECK'})
  const a=h.audit().attempts
  assert.equal(a.length,1)
  assert.equal(a[0].id,g.attempt)
  assert.equal(a[0].status,'Uncertain')
  const report={op:'ReportSubmission',...binding(r),attempt:g.attempt,token:g.token,reference:crypto.randomUUID()}
  return {f,h,rpc,g,report,frames}
}
test('reject path injection and untrusted inventory before binding',()=>{
  assert.throws(()=>prepare('bad',random(8),pin))
  assert.throws(()=>prepare(crypto.randomUUID(),'../outside',pin))
  assert.throws(()=>prepare(crypto.randomUUID(),random(8),random(32)))
})
test('render one bounded client with one pinned destination',()=>{
  const f=fresh(false),run=random(16),now=new Date().toISOString()
  const files=verify(f.dir,'cross-machine/SHA256SUMS',f.manifest)
  assert.equal(files.size,7)
  assert.throws(()=>require(path.join(f.dir,'cross-machine/protocol.cjs')).authority(run,'SIMULATED'))
  assert.throws(()=>render(f.dir,f.client,run,new Date(0).toISOString()))
  assert.throws(()=>render(f.dir,random(32),run,now))
  const digest=render(f.dir,f.client,run,now)
  const client=fs.readFileSync(path.join(f.dir,'Client.ps1'),'utf8')
  assert.equal(sha(client),digest)
  for(const s of [f.message,f.thread,f.hash,f.slot,run]) assert(client.includes(s))
  assert.equal(client.match(/'queue','--thread'/g).length,1)
  assert(!client.split('$notice="')[1].split('\n')[0].includes('$grant'))
  assert.throws(()=>render(f.dir,f.client,run,now),/EEXIST/)
  fs.appendFileSync(path.join(f.dir,'policy.json'),' ')
  assert.throws(()=>verify(f.dir,'cross-machine/SHA256SUMS',f.manifest))
})
for(const kind of ['missing','wrong']) test(kind+' grant token leaves attempt uncertain',t=>{
  const {rpc,report,h}=setup(t)
  if(kind==='wrong') report.token=random(32)
  else delete report.token
  assert.throws(()=>rpc(report))
  assert.equal(h.audit().attempts[0].status,'Uncertain')
  assert.equal(h.audit().receipts.length,0)
  assert.throws(()=>rpc({op:'ReserveNext'}))
})
for(const ok of [true,false]) test(ok?'verified workspace acknowledgment':'wrong acknowledgment holds submission',async t=>{
  const {rpc,report,h,g,f,frames}=setup(t)
  const file=ext=>path.join(f.dir,g.attempt+'.'+ext)
  fs.writeFileSync(file('req'),Buffer.from(g.request,'base64'),{flag:'wx'})
  fs.writeFileSync(file('fake'),report.reference,{flag:'wx'})
  rpc(report)
  recipient(f.dir,g.attempt,ok?g.challenge:random(32))
  if(!ok){
    await assert.rejects(collect(f.dir,g.attempt,rpc))
    assert.equal(h.audit().receipts.length,0)
    assert.equal(h.audit().attempts[0].status,'Submitted')
    return
  }
  const result=await collect(f.dir,g.attempt,rpc)
  assert.equal(rpc({op:'GetAttempt',attempt:g.attempt}).digest,result.digest)
  assert.deepEqual(rpc({op:'OpenAttempts'}).ids,[])
  assert.equal(h.finish().held,2)
  assert.equal(h.audit().receipts.length,1)
  const cmd=[
    "$ErrorActionPreference='Stop';. ./guards.ps1",
    "$frames=[Console]::In.ReadToEnd()|ConvertFrom-Json -AsHashtable -NoEnumerate",
    "foreach($f in $frames){Assert-CanaryReply $f.reply $f.reply.code $f.op}",
    "function Reject($r,$op){try{Assert-CanaryReply $r Submitted $op}catch{return};throw 'Wrong shape allowed'}",
    "Reject $frames[2].reply GetAttempt;Reject $frames[3].reply ReportSubmission"
  ].join('\n')
  require('node:child_process').execFileSync('pwsh',['-NoProfile','-Command',cmd],{cwd:__dirname,input:JSON.stringify(frames)})
  assert.equal(h.audit().receipts[0].authenticated_principal,'SIMULATED')
})
test('PowerShell parser accepts one parameter block and a guarded host',()=>{
  const f=fresh(false)
  render(f.dir,f.client,random(16),new Date().toISOString())
  const parse="foreach($file in 'Client.ps1','cross-machine/Invoke-Development.ps1'){"+
    "$s=Get-Content -LiteralPath $file -Raw;[void][scriptblock]::Create($s);"+
    "if(([regex]::Matches($s,'(?m)^param\\(')).Count -ne 1){throw 'parameter count'}}"
  require('node:child_process').execFileSync('pwsh',['-NoProfile','-Command',"$ErrorActionPreference='Stop';"+parse],{cwd:f.dir})
  const host=fs.readFileSync(path.join(f.dir,'cross-machine/Invoke-Development.ps1'),'utf8')
  assert(host.includes("'started.once'),'CreateNew'"))
  assert(host.indexOf('started.once')<host.indexOf('$authority=Start-FixtureRole'))
})
test('strict PowerShell grant and request types before notification',()=>{
  const cmd=[
    "$ErrorActionPreference='Stop';. ./guards.ps1",
    "$g=@{code='Granted';token='t';attempt='a';challenge='c';request='r'}",
    "Assert-CanaryReply $g Granted",
    "Assert-CanaryReply @{code='Submitted'} Submitted ReportSubmission",
    "Assert-CanaryReply @{code='Open';ids=@()} Open",
    "function Reject($action){try{& $action}catch{return};throw 'Unexpected allow'}",
    "Reject {Assert-CanaryFields @{id=$true} id}",
    "$g.token=@();Reject {Assert-CanaryReply $g Granted}",
    "$g.token='t';$g.extra='x';Reject {Assert-CanaryReply $g Granted}",
    "Reject {Assert-CanaryReply @{code='Open';ids=$null} Open}",
    "if(('-'*36) -match $uuid){throw 'bad UUID'}"
  ].join('\n')
  require('node:child_process').execFileSync('pwsh',['-NoProfile','-Command',cmd],{cwd:__dirname})
})
test('invalid queue reference cannot become a submission',t=>{
  const {h,report,rpc}=setup(t)
  assert.throws(()=>rpc({...report,reference:'-'.repeat(36)}))
  assert.equal(h.audit().attempts[0].status,'Uncertain')
})
