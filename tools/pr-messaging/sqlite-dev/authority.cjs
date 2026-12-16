'use strict'
// Local synthetic authority. No listener, runtime selection, or production paths.
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')
const assert = require('node:assert/strict')
const {DatabaseSync} = require('node:sqlite')
const {randomUUID, randomBytes, createHash} = require('node:crypto')
const sha = data => createHash('sha256').update(data).digest('hex')
const encode = JSON.stringify
const pin = '5ea17f761bfe80a7d15bed38b0426b86c45fb26e19bd02eef73d46e1ee23d89c'
const policy = () => {
  const p = JSON.parse(fs.readFileSync(path.join(__dirname,'policy.json')))
  assert.equal(sha(encode(p)),pin,'Development policy drift')
  return p
}
const nonce = () => randomBytes(32).toString('hex')
const hash = m => sha(encode([m.id,m.dispatch,m.src,m.dest,m.machine,m.payload]))
const binding = ['dispatch','dest','machine','hash']
const matches = (a,b,fields=binding) => fields.every(k => a[k] === b[k])
const status = (code,fields={}) => ({code,...fields})
const snapshot = (m,id,key) => Buffer.from(encode({
  id:m.id, dispatch:m.dispatch, dest:m.dest, machine:m.machine, hash:m.hash,
  attempt:id, body:JSON.parse(m.payload).body, nonce:key
}))
const root = () => fs.realpathSync(os.tmpdir())
function create() {
  const dir = fs.mkdtempSync(path.join(root(),'prmsg-dev-'))
  return open(dir,true)
}
function open(dir,fresh=false) {
  const p = policy()
  assert.equal(path.dirname(dir),root())
  assert.match(path.basename(dir),/^prmsg-dev-[a-zA-Z0-9]{6}$/)
  assert.equal(fs.realpathSync(dir),dir)
  const file = path.join(dir,'synthetic.db')
  const marker = path.join(dir,'fixture.id')
  if(fresh) {
    fs.writeFileSync(marker,pin,{flag:'wx'})
    assert(!fs.existsSync(file))
  } else {
    assert.equal(fs.readFileSync(marker,'utf8'),pin)
    const st = fs.lstatSync(file)
    assert(st.isFile() && st.nlink===1 && st.size>0)
  }
  const db = new DatabaseSync(file)
  const one = (sql,...args) => db.prepare(sql).get(...args)
  const all = (sql,...args) => db.prepare(sql).all(...args)
  const run = (sql,...args) => db.prepare(sql).run(...args)
  const message = id => one('SELECT * FROM messages WHERE id=?',id)
  const attempt = id => one('SELECT * FROM attempts WHERE id=?',id)
  const receipt = id => one('SELECT body FROM receipts WHERE attempt=?',id)?.body
  function check() {
    assert.equal(fs.readFileSync(marker,'utf8'),pin)
    policy()
    assert.equal(one('SELECT hash FROM config WHERE id=1')?.hash,pin)
    assert.equal(one('SELECT count(*) n FROM permanent').n,p.holds.length)
    for(const h of p.holds) assert.equal(one('SELECT body FROM permanent WHERE id=?',h.task_id)?.body,encode(h))
  }
  function valid(m) {
    assert(m && m.id===m.dispatch && hash(m)===m.hash && m.machine===p.machine)
    assert(p.routes[m.src]?.includes(m.dest) && m.result===null)
    const body = JSON.parse(m.payload)
    assert(body.synthetic_test===true && body.business_action_authorized===false)
  }
  function verifyAttempt(a) {
    const m=message(a.msg), v=one('SELECT * FROM reservations WHERE id=?',a.res)
    valid(m)
    assert(v && v.status==='Consumed' && v.rev===p.revision && a.id==='lt-'+v.id)
    assert(matches(a,m) && matches(a,p,['owner','generation','machine']) && a.verification===p.mode)
    assert(matches(a,v,[...binding,'msg','owner','generation','session']))
    const body=receipt(a.id)
    if(a.status==='Delivered') {
      const r=JSON.parse(body)
      assert(m.state==='Accepted' && r.attempt_id===a.id && r.message_id===m.id && r.dispatch_id===m.dispatch)
      assert(r.task_id===a.dest && r.machine===a.machine && r.payload_hash===a.hash && r.submission_report===a.report)
      assert(r.authenticated_principal===p.principal && r.declared_pr_id===m.dest && r.reported_by===p.worker)
      assert(/^[a-f0-9]{64}$/.test(r.ack_sha256))
      assert.equal(one("SELECT digest FROM accepted WHERE attempt=?",a.id)?.digest,sha(body))
    } else {
      assert(!body && m.state==='AttemptAuthorized')
      assert(a.status==='Uncertain' ? a.report===null : a.status==='Submitted' && typeof a.report==='string')
    }
    return m
  }
  function audit() {
    check()
    assert.equal(one('PRAGMA integrity_check').integrity_check,'ok')
    assert.equal(all('PRAGMA foreign_key_check').length,0)
    for(const m of all('SELECT * FROM messages')) {
      valid(m)
      const a=one('SELECT * FROM attempts WHERE msg=?',m.id)
      if(a) verifyAttempt(a)
      else assert(m.state==='Queued')
    }
    assert.equal(one('SELECT count(*) n FROM receipts').n,one("SELECT count(*) n FROM attempts WHERE status='Delivered'").n)
    return {messages:all('SELECT id,dest,state FROM messages'),attempts:all('SELECT id,msg,status,report FROM attempts'),
      receipts:all('SELECT body FROM receipts').map(x=>JSON.parse(x.body)),events:all('SELECT * FROM events ORDER BY seq')}
  }
  try {
    db.exec('PRAGMA foreign_keys=ON; PRAGMA synchronous=FULL; PRAGMA busy_timeout=1000;')
    if(fresh) {
      db.exec('BEGIN IMMEDIATE')
      db.exec(fs.readFileSync(path.join(__dirname,'schema.sql'),'utf8'))
      run('INSERT INTO config VALUES(1,?)',pin)
      for(const h of p.holds) run('INSERT INTO permanent VALUES(?,?)',h.task_id,encode(h))
      db.exec('COMMIT')
    }
    audit()
  } catch(e) { db.close(); throw e }

  function eligible(m) {
    valid(m)
    if(m.state!=='Queued' || p.holds.some(h=>h.task_id===m.dest || h.message_id===m.id)) return false
    if(one('SELECT id FROM attempts WHERE msg=? OR dispatch=?',m.id,m.dispatch)) return false
    for(const a of all('SELECT * FROM attempts WHERE dest=?',m.dest)) {
      verifyAttempt(a)
      if(a.status!=='Delivered') return false
    }
    // A missing attempt must not make a prior decision look like fresh intake.
    assert(!one("SELECT id FROM reservations WHERE dest=? AND status='Consumed' AND NOT EXISTS (SELECT 1 FROM attempts WHERE res=reservations.id)",m.dest))
    assert(!one("SELECT id FROM messages WHERE dest=? AND state!='Queued' AND NOT EXISTS (SELECT 1 FROM attempts WHERE msg=messages.id)",m.dest))
    return !one('SELECT msg FROM receipts WHERE msg=?',m.id)
  }
  function act(peer,q,now) {
    const deny=status('Denied')
    if(peer.principal!==p.principal || !peer.session || !Number.isSafeInteger(now)) return deny
    if(q.op==='Send') {
      if(!Object.hasOwn(p.routes,peer.task) || !p.routes[peer.task].includes(q.dest) ||
        typeof q.id!=='string' || !/^dev-[a-z0-9-]{1,80}$/.test(q.id) ||
        typeof q.body!=='string' || Buffer.byteLength(q.body)>512) return deny
      const m={id:q.id,dispatch:q.id,src:peer.task,dest:q.dest,machine:p.machine,
        payload:encode({synthetic_test:true,business_action_authorized:false,body:q.body})}
      const probe=snapshot({...m,hash:hash(m)},'lt-'+'0'.repeat(36),'0'.repeat(64))
      if(4*Math.ceil((74+probe.length)/3)>8192) return deny
      const old=message(m.id)
      if(old) { valid(old); return status(old.hash===hash(m)?'Existing':'Conflict') }
      run("INSERT INTO messages VALUES(?,?,?,?,?,?,?,?,'Queued',NULL)",m.id,m.dispatch,m.src,m.dest,m.machine,m.payload,hash(m),now)
      return status('Queued',{msg:m.id,hash:hash(m)})
    }
    if(peer.task!==p.worker || !matches(peer,p,['owner','generation','machine'])) return deny
    if(q.op==='ReserveNext') {
      run("UPDATE reservations SET status='Expired' WHERE status='Reserved' AND expires<=?",now)
      for(const m of all("SELECT * FROM messages WHERE state='Queued' ORDER BY created DESC,id DESC")) {
        if(!eligible(m) || one("SELECT id FROM reservations WHERE dest=? AND status='Reserved'",m.dest)) continue
        const res=randomUUID(), expires=now+60000
        run("INSERT INTO reservations VALUES(?,?,?,?,?,?,?,?,?,?,?,'Reserved')",res,m.id,m.dest,m.dispatch,m.hash,m.machine,peer.session,p.owner,p.generation,p.revision,expires)
        return status('Reserved',{res,msg:m.id,dest:m.dest,dispatch:m.dispatch,hash:m.hash,machine:m.machine,expires})
      }
      return status('Idle')
    }
    if(['AuthorizeAttempt','ReleaseReservation'].includes(q.op)) {
      const v=one('SELECT * FROM reservations WHERE id=?',q.res)
      if(!v || v.status!=='Reserved') return status('NotReserved')
      if(!matches(v,peer,['session','owner','generation','machine']) || v.rev!==p.revision) return deny
      if(now>=v.expires || q.op==='ReleaseReservation') {
        const state=now>=v.expires?'Expired':'Released'
        run('UPDATE reservations SET status=? WHERE id=?',state,v.id)
        return status(state)
      }
      const m=message(v.msg)
      if(!eligible(m) || !matches(q,m) || !matches(v,m) || q.msg!==m.id || q.verification!==p.mode) return deny
      const token=nonce(),challenge=nonce(),key=nonce(),id='lt-'+v.id
      run("INSERT INTO attempts VALUES(?,?,?,?,?,?,?,?,?,?,?,?,'Uncertain',NULL,?,?)",id,v.id,m.id,m.dispatch,m.dest,m.hash,m.machine,p.owner,p.generation,peer.session,sha(token),p.mode,sha(challenge),key)
      run("UPDATE reservations SET status='Consumed' WHERE id=?",v.id)
      run("UPDATE messages SET state='AttemptAuthorized' WHERE id=?",m.id)
      return status('Granted',{attempt:id,token,challenge,request:snapshot(m,id,key).toString('base64')})
    }
    if(q.op==='OpenAttempts') return status('Open',{ids:all("SELECT id FROM attempts WHERE status!='Delivered'").map(x=>x.id)})
    const a=attempt(q.attempt)
    if(!a) return status('Unknown')
    const m=verifyAttempt(a)
    if(q.op==='GetAttempt') {
      const body=receipt(a.id)
      return status(a.status,{attempt:a.id,msg:a.msg,reference:a.report,hash:a.hash,dispatch:a.dispatch,
        dest:a.dest,machine:a.machine,...(body?{receipt:JSON.parse(body),digest:sha(body)}:{})})
    }
    if(q.msg!==a.msg || !matches(q,a)) return deny
    if(q.op==='ReportSubmission') {
      if(a.status!=='Uncertain' || a.session!==peer.session || typeof q.token!=='string' || sha(q.token)!==a.proof ||
        typeof q.reference!=='string' || !/^[0-9a-f-]{36}$/.test(q.reference) ||
        one('SELECT id FROM attempts WHERE report=?',q.reference)) return deny
      run("UPDATE attempts SET status='Submitted',report=? WHERE id=?",q.reference,a.id)
      return status('Submitted')
    }
    if(q.op!=='RelayAcceptance' || peer.session===a.session || q.declared!==m.dest ||
      q.reference!==a.report || typeof q.ack!=='string' || q.ack.length>8192) return deny
    const proof=Buffer.from(q.ack,'base64').subarray(9,73).toString()
    if(!/^[a-f0-9]{64}$/.test(proof) || sha(proof)!==a.delivery_digest) return deny
    const req=snapshot(m,a.id,a.request_nonce)
    const ack=Buffer.concat([Buffer.from('Accepted|'+proof+'|'),req])
    if(q.original!==sha(req) || q.ack!==ack.toString('base64') || q.ackDigest!==sha(ack)) return deny
    if(a.status==='Delivered') {
      const prior=JSON.parse(receipt(a.id))
      assert.equal(prior.ack_sha256,q.ackDigest)
      return status('AlreadyAccepted',{receipt:prior})
    }
    const record={attempt_id:a.id,message_id:m.id,dispatch_id:m.dispatch,payload_hash:m.hash,task_id:m.dest,
      machine:m.machine,declared_pr_id:q.declared,authenticated_principal:peer.principal,reported_by:peer.task,
      via:'workspace-collector',recipient_turn:null,prior_status:a.status,submission_report:a.report,
      recovered_without_report:a.report===null,ack_sha256:q.ackDigest,accepted_at:now}
    run('INSERT INTO receipts VALUES(?,?,?)',m.id,a.id,encode(record))
    run('INSERT INTO accepted VALUES(?,?)',a.id,sha(encode(record)))
    run("UPDATE attempts SET status='Delivered' WHERE id=?",a.id)
    run("UPDATE messages SET state='Accepted' WHERE id=?",m.id)
    return status('Accepted',{receipt:record})
  }

  const fields = {
    Send:'id dest body', ReserveNext:'', OpenAttempts:'', GetAttempt:'attempt',
    ReleaseReservation:'res', AuthorizeAttempt:'res msg dest dispatch hash machine verification',
    ReportSubmission:'attempt msg dest dispatch hash machine token reference',
    RelayAcceptance:'attempt msg dest dispatch hash machine declared reference original ack ackDigest'
  }
  function request(peer,q,now=Date.now()) {
    if(!peer || !q || typeof q.op!=='string' || typeof peer.session!=='string' || !Object.hasOwn(fields,q.op)) return status('Denied')
    const allowed=fields[q.op].split(' ').filter(Boolean)
    if(allowed.some(k=>!Object.hasOwn(q,k) || (typeof q[k]!=='string' && !(k==='reference' && q.op==='RelayAcceptance' && q[k]===null)))) return status('Denied')
    if(Object.keys(q).some(k=>k!=='op' && !allowed.includes(k))) return status('Denied')
    db.exec('BEGIN IMMEDIATE')
    try {
      check()
      const reply=act(peer,q,now)
      if(q.op!=='GetAttempt' && ['Queued','Reserved','Released','Granted','Submitted','Accepted'].includes(reply.code)) {
        const id=reply.attempt??q.attempt??null
        const report=id?attempt(id).report:null
        run('INSERT INTO events(op,actor,principal,attempt,report,code) VALUES(?,?,?,?,?,?)',
          q.op,peer.task,peer.principal,id,report,reply.code)
      }
      db.exec('COMMIT')
      return reply
    } catch(e) { db.exec('ROLLBACK'); throw e }
  }
  return {dir,request,audit,close:()=>db.close()}
}
module.exports={create,reopen:dir=>open(dir),sha}
