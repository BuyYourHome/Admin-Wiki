'use strict'
// Stand-in for a local room. No database, host calls or grants.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict')
const sha=b=>require('node:crypto').createHash('sha256').update(b).digest('hex')
const [root,thread,notice]=process.argv.slice(2)
const file=n=>path.join(root,n)
function put(n,b){
  const pending=file(n+'.pending')
  fs.writeFileSync(pending,b,{flag:'wx',flush:true})
  const moved=require('node:child_process').spawnSync('pwsh.exe',
    ['-NoProfile','-NonInteractive','-Command',"[IO.File]::Move($env:STAGED,$env:FINAL,$false)"],
    {env:{...process.env,STAGED:pending,FINAL:file(n)},encoding:'utf8'})
  assert.equal(moved.status,0,moved.stderr)
}
function wait(n){
  const end=Date.now()+8000
  while(!fs.existsSync(file(n))){
    assert(Date.now()<end,n)
    Atomics.wait(new Int32Array(new SharedArrayBuffer(4)),0,0,40)
  }
  return fs.readFileSync(file(n),'utf8')
}
if(thread==='init'){
  put('send','Synthetic test only. Return the SHA-256 of the UTF-8 text OA34. No business action.')
}else{
  const raw=fs.readFileSync(file('canary-request.json')),m=JSON.parse(raw)
  assert.equal(m.dest,thread)
  for(const value of [m.id,m.hash,thread,m.attempt,sha(raw),root,m.body])assert(notice.includes(value))
  const prefix=notice.match(/Accepted\|[a-f0-9]{64}\|/)[0]
  put('canary-ack.bin',Buffer.concat([Buffer.from(prefix),raw]))
  if(m.id.startsWith('result-')){
    const result=wait('result')
    const [attempt,digest,id,hash,body]=result.split('|')
    assert.match(digest,/^[a-f0-9]{64}$/)
    assert.deepEqual([attempt,id,hash,body],[m.attempt,m.id,m.hash,sha('OA34')])
    put('seen',sha(result))
  }else{
    const link=wait('accepted')
    assert(link.startsWith(m.attempt+'|'))
    const fault=process.env.BAD_ROOM
    if(fault==='early'){
      put('completed',link+'|'+sha('OA34'))
      put('processing',link)
      process.exit(0)
    }
    put('processing',link)
    const started=wait('started')
    assert(started.startsWith(link+'|'))
    assert.match(started.slice(link.length+1),/^[a-f0-9]{64}$/)
    if(fault==='drift')fs.appendFileSync(file('canary-request.json'),'drift')
    put('completed',started+'|'+sha(fault==='wrong'?'wrong':'OA34'))
  }
}
