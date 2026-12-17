'use strict'
// Offline builder only. One approved fixture per recipient. Never starts a host or CLI.
const fs=require('node:fs'), path=require('node:path'), os=require('node:os')
const assert=require('node:assert/strict'), crypto=require('node:crypto')
const sha=data=>crypto.createHash('sha256').update(data).digest('hex')
const version='0.1.0-dev.3'
const base=path.dirname(__dirname)
const guid=/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/
function verify(dir,manifest,pin){
  const bytes=fs.readFileSync(path.join(dir,manifest))
  assert.equal(sha(bytes),pin,'Inventory drift')
  const entries=new Map()
  for(const line of bytes.toString().trim().split(/\r?\n/)){
    const [,digest,name]=/^([A-F0-9]{64})  ((?:cross-machine\/)?[\w.-]+)$/.exec(line)
    const file=path.join(dir,name)
    assert(fs.lstatSync(file).isFile() && !entries.has(name))
    const body=fs.readFileSync(file)
    assert.equal(sha(body),digest.toLowerCase(),name)
    entries.set(name,body.toString())
  }
  return entries
}
function patch(text,from,to){
  assert.equal(text.split(from).length,2,from)
  return text.replace(from,()=>to)
}
function prepare(thread,slot,pin,simulation=false){
  assert.equal(typeof thread,'string')
  assert(guid.test(thread) && typeof slot==='string' && /^[0-9a-f]{16}$/.test(slot))
  const files=verify(__dirname,'SHA256SUMS',pin)
  const src=verify(base,'cross-machine/SHA256SUMS','85a3fa5272b432e3d42922d8742b426ace1e32168c668dbdc52cccbd0f2161bb')
  const p=JSON.parse(src.get('policy.json'))
  p.version=version
  p.machine='OFFICEASSIST'
  p.mode=simulation?'SIMULATED_CHECK':'OA_STATIC_VERIFIED'
  p.principal=simulation?'SIMULATED':'WES-VIDEOEDITOR\\PRMsg-OfficeAssist'
  p.destination=thread
  p.message='dev-canary-'+crypto.randomUUID()
  p.body='Synthetic workspace test only. Acknowledge once. No business action.'
  p.routes['dev-sender']=[thread,...p.holds.map(h=>h.task_id)]
  const payload=JSON.stringify({synthetic_test:true,business_action_authorized:false,body:p.body})
  const hash=sha(JSON.stringify([p.message,p.message,'dev-sender',thread,p.machine,payload]))
  const policy=JSON.stringify(p)
  let core=patch(src.get('authority.cjs'),sha(JSON.stringify(JSON.parse(src.get('policy.json')))),sha(policy))
  core=patch(core,'/^[0-9a-f-]{36}$/','/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/')
  const sid=simulation?'SIMULATED':'S-1-5-21-1521029673-3171984744-1536701252-1011'
  let protocol=src.get('cross-machine/protocol.cjs')
  for(const [a,b] of [
    ["assert.equal(p.mode,'FAKE_ONLY')","assert.equal(p.mode,'"+p.mode+"');assert.equal(transportSid,'"+sid+"')"],
    ["'dev-link-'+run","p.message"],["[msg,'dev-a']","[msg,p.destination]"],
    ["body:'Synthetic status only'","body:p.body"],
    ["reply.dest==='dev-a'","reply.dest===p.destination && reply.hash==='"+hash+"'"]
  ]) protocol=patch(protocol,a,b)
  const host=patch(src.get('cross-machine/Invoke-Development.ps1'),
    '$authority=Start-FixtureRole $hostRole',
    "if($Mode -ne 'HostWVE'){throw 'Host only'}\n  "+
    "$once=[IO.File]::Open((Join-Path $root 'started.once'),'CreateNew','Write','None')\n  "+
    "$once.Dispose()\n  $authority=Start-FixtureRole $hostRole")
  const output={
    'authority.cjs':core,'policy.json':policy,'schema.sql':src.get('schema.sql'),
    'cross-machine/protocol.cjs':protocol,'cross-machine/bridge.cjs':files.get('host.cjs'),
    'cross-machine/Invoke-Development.ps1':host,
    'cross-machine/Read-PipeFrame.ps1':src.get('cross-machine/Read-PipeFrame.ps1')
  }
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'oa-canary-'))
  fs.mkdirSync(path.join(dir,'cross-machine'))
  const save=(name,value)=>fs.writeFileSync(path.join(dir,name),value,{flag:'wx'})
  const manifest=Object.entries(output).map(([name,value])=>{
    save(name,value)
    return sha(value).toUpperCase()+'  '+name+'\n'
  }).join('')
  save('cross-machine/SHA256SUMS',manifest)
  const template=files.get('client.ps1.in').replace('@GUARDS@',()=>files.get('guards.ps1')).replace('@THREAD@',thread).replace('@SLOT@',slot)
    .replace('@MESSAGE@',p.message).replace('@HASH@',hash)
  if(!simulation) save('client.bound.in',template)
  return {version,dir,thread,slot,message:p.message,hash,manifest:sha(manifest),client:simulation?null:sha(template)}
}
function render(dir,pin,run,start){
  assert(typeof run==='string' && /^[a-f0-9]{32}$/.test(run))
  const epoch=Date.parse(start)
  assert.equal(new Date(epoch).toISOString(),start)
  assert(epoch<=Date.now() && Date.now()-epoch<170000)
  const template=fs.readFileSync(path.join(dir,'client.bound.in'),'utf8')
  assert.equal(sha(template),pin)
  const script=template.replace('@RUN@',run).replace('@START@',new Date(epoch+170000).toISOString())
    .replace('@END@',new Date(epoch+295000).toISOString())
  assert(!/@[A-Z]+@/.test(script))
  fs.writeFileSync(path.join(dir,'Client.ps1'),script,{flag:'wx'})
  return sha(script)
}
if(require.main===module){
  const [mode,...args]=process.argv.slice(2)
  assert((mode==='prepare' && args.length===3)||(mode==='render' && args.length===4))
  console.log(JSON.stringify(mode==='prepare'?prepare(...args):render(...args)))
}
module.exports={prepare,render,verify,sha}
