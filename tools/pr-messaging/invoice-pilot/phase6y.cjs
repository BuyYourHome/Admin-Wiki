'use strict'
// Generate guarded OFFICEASSIST review files or an isolated WVE test tree.
// No Phase 6Y publication or live launcher is emitted by either build.
const phaseT=require('./phase6t.cjs')
const previous='test-em-invoice-1e70318f5f2645c481c8f7688759a4b9'
const previousHash='905de7a342fd6ff2519427770491c19d7218134a0eaeba3f78f515735fe7e8c9'
const id='test-em-invoice-867cd6f047c34273a54e294bf9d9da38'
const hash='32cc14780a238c4ebbd2c304091e512adcadc78459382f918a8d49612874a349'
function bind(text){
  return text.replaceAll(previous,id).replaceAll(previousHash,hash)
    .replaceAll('pilot-1e70318f','pilot-867cd6f0')
    .replaceAll('Phase6T','Phase6Y').replaceAll('PHASE6T','PHASE6Y').replaceAll('Phase 6T','Phase 6Y')
}
exports.prepare=function(read,write,once,sha,fixture){
  // Capture the existing readback implementation in memory. Never write an
  // intermediate launcher, binder, or authorizing payload to the OA tree.
  const files=new Map()
  phaseT.prepare(read,(name,text)=>files.set(name,text),once,sha,true)
  const draft=bind(files.get('pilot-status.json'))
  const proposal=JSON.parse(draft)
  if(proposal.authorization.authorized_by!=='Pending'||proposal.payload.pilot_id!==id)throw Error('Wrong draft')
  proposal.authorization.authorized_by='Wes' // validate prospective bytes in memory only
  if(sha(JSON.stringify(proposal))!==hash)throw Error('Draft drift')
  write('pilot-status.json',draft)
  const reader=files.get('Phase6X-Readback.ps1')
  if(sha(reader)!=='55fa3b832f8a14d52d9680bd7aa082c01d6f2bc0dd6c2719d2a804e800749a4e')throw Error('Readback drift')
  write('Phase6X-Readback.ps1',reader)
  let policy=bind(files.get('Phase6T.ps1'))
  if(!fixture){
    const cut=policy.indexOf('function New-PilotTree(')
    if(cut<0||!policy.slice(cut).includes('function New-PrivateState('))throw Error('Policy layout drift')
    policy=policy.slice(0,cut)
  }
  write('Phase6Y.ps1',policy)
  // Use the existing local 6J checks and submission binding. Central checks
  // stay on WVE. Include the 6V local evidence check unchanged in both trees.
  const checks=files.get('Phase6TChecks.ps1')
  const a=checks.indexOf('function Assert-PriorClosure(')
  const b=checks.indexOf('function Assert-SubmissionFiles(')
  if(a<0||b<=a)throw Error('Checks layout drift')
  write('Phase6YChecks.ps1',checks.slice(0,a)+checks.slice(b)+'\n'+read('Phase6YChecks.ps1'))
  const launcher=fixture ? bind(files.get('Invoke-Phase6T.ps1')) : read('Invoke-Phase6Y.ps1')
  if(!fixture&&(/Execute|New-PilotTree|New-PrivateState|Invoke-LowTokenWorker|BYH-PRMessaging\$/i.test(launcher+policy)||
      !launcher.includes(id)||!launcher.includes(hash)))throw Error('Invalid review launcher')
  write('Invoke-Phase6Y.ps1',launcher)
}
exports.template=function(name,text,once,entry,fixture){
  const s=bind(phaseT.template(name,text,once,entry,fixture))
  const active=fixture?s.replace('phase6j-[a-f0-9]{32}\\.tmp$',''):s
  if(/1e70318f|5de7a039|phase6[JT]/i.test(active)||s.includes(previousHash))throw Error('Old binding '+name)
  if(entry.includes(name)&&!s.includes("throw 'UnboundPhase6Y'"))throw Error('Missing guard '+name)
  if((name.endsWith('/Common.ps1')||name===entry[3])&&!s.includes(id))throw Error('Missing id '+name)
  if(name.endsWith('/Common.ps1')&&(!s.includes(hash)||!s.includes('UNBOUND_PHASE6Y')))throw Error('Policy drift')
  if(name===entry[1]&&s.split('pilot-867cd6f0').length!==3)throw Error('Wrong private paths')
  return s
}
