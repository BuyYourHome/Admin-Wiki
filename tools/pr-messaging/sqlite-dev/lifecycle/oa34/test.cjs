'use strict'
const assert=require('node:assert/strict'),test=require('node:test')
const fs=require('node:fs'),path=require('node:path'),{randomUUID,randomBytes}=require('node:crypto')
const {spawnSync}=require('node:child_process')
const {prepare,render}=require('./prepare.cjs')
const {sha}=require('../../canary/prepare.cjs')
const read=name=>fs.readFileSync(path.join(__dirname,name),'utf8')
const pin=sha(read('SHA256SUMS'))
function inputs(){
  const slot=()=>randomBytes(8).toString('hex')
  const room=s=>({project:randomUUID(),thread:randomUUID(),turn:randomUUID(),workspace:'C:\\Users\\OfficeAssistLogin\\OA-Canary-'+s})
  const left=slot(),right=slot(),source=room(left),recipient=room(right)
  const bytes=JSON.stringify({machine:'OFFICEASSIST',test:'OA34',source,recipient})
  const file=path.join(fs.mkdtempSync(path.join(require('node:os').tmpdir(),'mapping-')),'setup.json')
  fs.writeFileSync(file,bytes,{flag:'wx'})
  return [source.thread,recipient.thread,left,right,pin,file,sha(bytes)]
}
const run=randomBytes(16).toString('hex')
test('refuse alias, same workspace, same room or inventory drift',()=>{
  const [a,b,c,d,,file,digest]=inputs()
  for(const args of [[a,a,c,d,pin],[a,b,c,c,pin],['live',b,c,d,pin],[a,b,c,d,'bad'],
    [a,randomUUID(),c,d,pin],[a,b,d,c,pin],[b,a,c,d,pin]])assert.throws(()=>prepare(...args,file,digest,true))
  const setup=JSON.parse(fs.readFileSync(file))
  setup.source.project=randomUUID()
  fs.writeFileSync(file,JSON.stringify(setup))
  assert.throws(()=>prepare(a,b,c,d,pin,file,digest,true),/Unapproved setup/)
})
test('publish closed signals only and never overwrite an existing signal',()=>{
  const template=read('client.in')
  const functions=template.slice(template.indexOf('function Confirm-Root'),template.indexOf('function Confirm-Mapping'))
  const cmd=[functions,"$ErrorActionPreference='Stop';$cts=[Threading.CancellationTokenSource]::new()",
    "$dir=[IO.Directory]::CreateTempSubdirectory().FullName",
    "Publish-Signal $dir accepted first",
    "try{Publish-Signal $dir accepted second;throw 'Overwrite'}catch [IO.IOException]{}",
    "Confirm-Signal $dir accepted first;Confirm-Signal $dir accepted.pending second",
    "Write-Output 'Original preserved'"].join('\n')
  const x=spawnSync('pwsh.exe',['-NoProfile','-Command',cmd],{encoding:'utf8'})
  assert.equal(x.status,0,x.stderr)
  assert.match(x.stdout,/Original preserved/)
})
test('closure gate requires successful exact-name absence readback',()=>{
  const x=spawnSync('pwsh.exe',['-NoProfile','-Command',[
    "$ErrorActionPreference='Stop';. ./closure.ps1",
    "$name='BYH-Dev-SQLite-"+run+"'",
    "function Get-RemainingInstances($n){if($n -cne $name){throw 'Name'};if($mode -eq 1){return $n};if($mode -eq 2){throw 'Denied'}}",
    "foreach($mode in 0,1,2){$ok=$false;try{Confirm-Closure $name;$ok=$true}catch{if($_.Exception.Message -cne @('','Endpoint still published','Denied')[$mode]){throw}};if($ok -ne ($mode -eq 0)){throw 'Closure gate'}}",
    "Write-Output 'All three closure checks passed'"
  ].join('\n')],{cwd:__dirname,encoding:'utf8'})
  assert.equal(x.status,0,x.stderr)
  assert.match(x.stdout,/All three closure checks passed/)
})
test('OA34 replacement runtime accepts the exact tuple and rejects 20 changes',()=>{
  const x=spawnSync('pwsh.exe',['-NoProfile','-NonInteractive','-File','test-runtime.ps1'],{cwd:__dirname,encoding:'utf8'})
  assert.equal(x.status,0,x.stderr)
  assert.equal(x.stdout.trim(),'Approved=1 Rejected=20')
})
test('CLI static preflight verifies baseline and releases proof on success and drift',()=>{
  const x=spawnSync('pwsh.exe',['-NoProfile','-NonInteractive','-File','test-cli.ps1'],{cwd:__dirname,encoding:'utf8'})
  assert.equal(x.status,0,x.stderr)
  assert.match(x.stdout,/Static checks passed/)
})
test('render once and parse Windows launchers without running either',()=>{
  const f=prepare(...inputs())
  const start=new Date().toISOString()
  assert.throws(()=>render(f.dir,'bad',run,start))
  render(f.dir,f.client,run,start)
  assert.throws(()=>render(f.dir,f.client,run,start))
  const client=fs.readFileSync(path.join(f.dir,'Client.ps1'),'utf8')
  const host=fs.readFileSync(path.join(f.dir,'cross-machine/Invoke-Development.ps1'),'utf8')
  assert(host.indexOf('$pipe.Dispose()')<host.indexOf('Confirm-Closure $name')&&host.indexOf('Confirm-Closure $name')<host.indexOf('$summary.closureVerified'))
  assert(!client.includes('Start-Simulation'))
  assert(client.includes(read('runtime.ps1')))
  assert(!/26\.1213\.1200\.0|9055B6CDA7BB|C677D4EEC349|Confirm-OA31Registration/.test(client))
  const checks=[...client.matchAll(/^Confirm-OA34Runtime$/gm)].map(m=>m.index)
  assert.equal(checks.length,2)
  const inventory=client.indexOf('13 pinned files plus manifest verified')
  assert(checks[0]<inventory&&inventory<checks[1]&&checks[1]<client.indexOf('$cfg=Check-Pin'))
  const original=read('../../canary/client.ps1.in')
  assert(client.includes(original.slice(original.indexOf("$dest='C:"),original.lastIndexOf('Confirm-OA31Registration'))))
  assert(client.includes(read('cli.ps1')))
  assert.equal(client.split('Confirm-OA34Cli $proof').length,4)
  assert(client.includes('Confirm-OA34Cli $check'))
  assert(client.includes('Assert-LtCurrentCli (Check-Pin) $Proof'))
  assert(client.includes('Assert-LtOfficeCliPin (Check-Pin) -HeldFile $proof.file'))
  assert(client.includes('$ref=Invoke-CanaryQueue $cfg.cli_path'))
  for(const line of original.slice(original.indexOf("$path='C:"),original.indexOf("$root='C:")).split('\n')){
    if(/^\$(path|pin|pkg|sha|verifier)=|Test config drift|OA pin mismatch|Verifier changed/.test(line))
      assert(client.includes(line.trim()))
  }
  assert(client.includes('token=$grant.token')&&client.includes('Assert-LtOfficeCliPin'))
  const x=spawnSync('pwsh.exe',['-NoProfile','-Command',
    "foreach($f in 'Client.ps1','cross-machine/Invoke-Development.ps1'){$err=$null;$null=[Management.Automation.Language.Parser]::ParseFile((Resolve-Path $f),[ref]$null,[ref]$err);if($err){throw $err[0]}}"],{cwd:f.dir,encoding:'utf8'})
  assert.equal(x.status,0,x.stderr)
})
test('wrong transport, sequence, extra field or wrong token stops the run',()=>{
  const f=prepare(...inputs(),true),p=f.p
  const {authority}=require(path.join(f.dir,'cross-machine/protocol.cjs'))
  assert.throws(()=>authority(run,'other'))
  for(const fault of ['sid','seq','field','token']){
    const h=authority(run,'SIMULATED')
    const send={op:'Send',id:p.first.msg,dest:p.target,body:p.task}
    const call=(seq,q,role='sender',sid='SIMULATED')=>h.handle(role,sid,{seq,q,run}).reply
    try{
      if(fault==='token'){
        call(0,send,'source')
        const {res}=call(1,{op:'ReserveNext'})
        const {attempt}=call(2,{op:'AuthorizeAttempt',...p.first,res,verification:p.mode})
        assert.throws(()=>call(3,{op:'ReportSubmission',...p.first,attempt,token:'bad',reference:randomUUID()}))
        const check=require(path.join(f.dir,'authority.cjs')).reopen(h.dir)
        try{assert.deepEqual(check.audit().attempts.map(a=>a.status),['Uncertain'])}finally{check.close()}
      }else{
        if(fault==='field')send.extra=true
        assert.throws(()=>call(fault==='seq'?1:0,send,'source',fault==='sid'?'wrong':'SIMULATED'))
      }
      assert.throws(()=>call(0,send,'source'))
      assert.throws(()=>h.finish())
    }finally{h.close()}
  }
})
for(const bad of ['','wrong','early','drift','mapping','audit','beforeGrant','beforeQueue'])test(bad||'two local workspaces, two fake notifications, source confirms result',()=>{
  const args=inputs()
  const {dir,p,template}=prepare(...args,true)
  if(bad==='mapping')fs.appendFileSync(args[5],' ')
  if(bad==='audit'){
    const file=path.join(dir,'cross-machine/protocol.cjs')
    fs.writeFileSync(file,fs.readFileSync(file,'utf8').replace('assert.equal(a.messages.length,4)','assert.fail("audit fault")'))
  }
  for(const folder of [p.left,p.right])fs.mkdirSync(folder)
  fs.writeFileSync(path.join(dir,'room.cjs'),read('room.cjs'))
  assert.equal(spawnSync(process.execPath,['room.cjs',p.left,'init'],{cwd:dir}).status,0)
  const script=read('simulate.ps1')+'\n'+template.replace('@RUN@',run)
    .replace('$writer.WriteLineAsync($wire)','$writer.WriteLineAsync((@{wire=$wire;observed="SIMULATED"}|ConvertTo-Json -Compress))')+read('finish.ps1')
  assert(!script.includes('codex.exe')&&!script.includes('NamedPipe'))
  fs.writeFileSync(path.join(dir,'trial.ps1'),script)
  const x=spawnSync('pwsh.exe',['-NoProfile','-File','trial.ps1'],{cwd:dir,timeout:25000,
    env:{...process.env,TEST_NODE:process.execPath,TEST_SETUP:args[5],BAD_ROOM:bad},encoding:'utf8'})
  if(bad){
    assert.equal(x.status,1,x.stderr)
    assert.match(x.stderr,({wrong:/Invalid completed/,early:/Premature completion|Invalid completed/,
      drift:/Evidence drift/,mapping:/Setup drift/,audit:/Preserve evidence/,beforeGrant:/Evidence drift/,beforeQueue:/Evidence drift/})[bad])
    assert(!x.stdout.includes('AwaitingWveClosure'))
    assert.equal((x.stdout.match(/AuthorizeAttempt Granted/g)||[]).length,bad==='mapping'?0:['audit','beforeQueue'].includes(bad)?2:1)
    assert.equal((x.stdout.match(/CLI ms=/g)||[]).length,bad==='mapping'?0:bad==='audit'?2:1)
    if(bad==='mapping')assert(!x.stdout.includes('Send Queued'))
    if(bad==='audit')assert(!x.stdout.includes('OpenAttempts Open'))
    if(!['audit','beforeQueue','beforeGrant'].includes(bad)){
      assert(!x.stdout.includes('Completed Completed'))
      assert.deepEqual(fs.readdirSync(p.left),['send'])
    }
  }else{
    assert.equal(x.status,0,x.stderr)
    assert.match(x.stdout,/PASS two roles/)
  }
})
