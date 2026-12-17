'use strict'
// Stand-in for a local room. No database, host calls or grants.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict')
const sha=b=>require('node:crypto').createHash('sha256').update(b).digest('hex')
const [root,thread,notice]=process.argv.slice(2)
const file=n=>path.join(root,n)
const put=(n,b)=>fs.writeFileSync(file(n),b,{flag:'wx'})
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
    put('processing',link)
    assert.equal(wait('started'),link)
    put('completed',link+'|'+sha(process.env.BAD_ROOM?'wrong':'OA34'))
  }
}
