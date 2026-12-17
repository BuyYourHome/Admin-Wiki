'use strict'
const assert=require('node:assert/strict'),test=require('node:test')
const fs=require('node:fs'),path=require('node:path'),{randomUUID,randomBytes}=require('node:crypto')
const {spawnSync}=require('node:child_process')
const {prepare,render}=require('./prepare.cjs')
const {sha}=require('../../canary/prepare.cjs')
const read=name=>fs.readFileSync(path.join(__dirname,name),'utf8')
const pin=sha(read('SHA256SUMS'))
const inputs=()=>[randomUUID(),randomUUID(),randomBytes(8).toString('hex'),randomBytes(8).toString('hex'),pin]
const run=randomBytes(16).toString('hex')
test('refuse alias, same workspace, same room or inventory drift',()=>{
  const [a,b,c,d]=inputs()
  for(const args of [[a,a,c,d,pin],[a,b,c,c,pin],['live',b,c,d,pin],[a,b,c,d,'bad']])assert.throws(()=>prepare(...args,true))
})
test('render once and parse Windows launchers without running either',()=>{
  const f=prepare(...inputs())
  const start=new Date().toISOString()
  assert.throws(()=>render(f.dir,'bad',run,start))
  render(f.dir,f.client,run,start)
  assert.throws(()=>render(f.dir,f.client,run,start))
  const client=fs.readFileSync(path.join(f.dir,'Client.ps1'),'utf8')
  assert(!client.includes('Start-Simulation'))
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
for(const bad of [false,true])test(bad?'incorrect room result blocks return':'two local workspaces, two fake notifications, source confirms result',()=>{
  const {dir,p,template}=prepare(...inputs(),true)
  for(const folder of [p.left,p.right])fs.mkdirSync(folder)
  fs.writeFileSync(path.join(dir,'room.cjs'),read('room.cjs'))
  assert.equal(spawnSync(process.execPath,['room.cjs',p.left,'init'],{cwd:dir}).status,0)
  const script=read('simulate.ps1')+'\n'+template.replace('@RUN@',run)
    .replace('$writer.WriteLineAsync($wire)','$writer.WriteLineAsync((@{wire=$wire;observed="SIMULATED"}|ConvertTo-Json -Compress))')+read('finish.ps1')
  assert(!script.includes('codex.exe')&&!script.includes('NamedPipe'))
  fs.writeFileSync(path.join(dir,'trial.ps1'),script)
  const x=spawnSync('pwsh.exe',['-NoProfile','-File','trial.ps1'],{cwd:dir,timeout:25000,
    env:{...process.env,TEST_NODE:process.execPath,BAD_ROOM:bad?'1':''},encoding:'utf8'})
  console.log(x.stdout)
  if(bad){
    assert.equal(x.status,1)
    assert.match(x.stderr,/Invalid completed/)
    assert(!x.stdout.includes('Completed Completed'))
    assert.deepEqual(fs.readdirSync(p.left),['send'])
  }else{
    assert.equal(x.status,0,x.stderr)
    assert.match(x.stdout,/PASS two roles/)
  }
})
