'use strict'
// Build review bytes from the immutable installed release, never the pilot
// (its single-message exclusions have no place in a shared worker).
const fs = require('node:fs'), path = require('node:path')
const { execFileSync } = require('node:child_process')
const sha = b => require('node:crypto').createHash('sha256').update(b).digest('hex')
const base = '9a70cca0fbe46718a99b995d8f913fafafd05882'
const name = '0.4.16'
const lf = b => b.toString('utf8').replace(/^\uFEFF/, '').replaceAll('\r\n', '\n')
const local = file => lf(fs.readFileSync(path.join(__dirname, file)))
const blob = file => execFileSync('git', ['--no-replace-objects','cat-file','blob',base+':'+file],
  {cwd:__dirname, env:{...process.env,GIT_NO_LAZY_FETCH:'1'}})
const list = files => Object.keys(files).sort().map(n=>sha(files[n])+'  '+n+'\n').join('')
const baseline = '445fe9136033710cca9e2f4e6b7d6b315fdb27742b1a15ab12678c7759f61ce1'
function once(s,from,to) {
  if(!from || s.split(from).length !== 2) throw Error('Source anchor drift '+from)
  return s.replace(from,()=>to)
}
function previous() {
  const files = {}
  const root = 'tools/pr-messaging/'
  for(const n of ['Message-Integrity.ps1','low-token/Common.ps1','low-token/Canary.Guards.ps1',
    'low-token/installer/CliReview.ps1','low-token/Manager.Extensions.ps1','Manage-ProjectRoomMessage.ps1']) {
    files['manager-bundle/'+n] = blob(root+n)
    if(!/Manager\.Extensions|Manage-ProjectRoomMessage/.test(n))
      files[n.replace('installer/','')] = files['manager-bundle/'+n]
  }
  for(const n of ['Invoke-CodexQueueAdapter.ps1','Invoke-LowTokenWorker.ps1',
    'Invoke-ManagerCommand.ps1','Invoke-LowTokenWorkerHidden.vbs','Process.ps1'])
    files['low-token/'+n] = blob(root+'low-token/'+n)
  const manifests = ['doc-scan','email-monitor','invoice-entry'].map(n=>
    [n+'.json',blob('config/pr-messaging-manifests/'+n+'.json')])
  const set = sha(manifests.map(([n,b])=>n+':'+sha(b).toUpperCase()).join('\n'))
  for(const [n,b] of manifests) files['manifests/'+set+'/'+n] = b
  if(Object.keys(files).length!==18 || sha(list(files))!==baseline) throw Error('Unverified baseline')
  return files
}
function worker(s) {
  const replace = (a,b) => {s=once(s,a,b)}
  replace('function Save-Journal {',local('Phase7B-Budget.ps1')+'\nfunction Save-Journal {')
  replace('claims=0;submissions=0;', 'claims=0;adapter_attempts=0;submissions=0;')
  replace('){180}else{55}','){360}else{55}')
  replace("    if ($left -le 0) { throw 'TickBudgetExhausted' }",
    "    if ($left -le 0 -and $Action -cne 'ConditionalClaim') { throw 'TickBudgetExhausted' }")
  replace("if($watch.Elapsed.TotalSeconds -gt $cfg.max_tick_seconds-20){throw 'TickBudgetExhausted'}",
    "if(!(Test-LtTickBudget Plan)){$health.status='DeferredBeforePlan';return}")
  replace('        $health.claim_attempts++\n','')
  replace('    try{$p=Invoke-LtProcess $cfg.powershell_path $argv',[
    "    if($Action -ceq 'ConditionalClaim'){",
    "        if($managerBound -ne 120){throw 'ClaimBoundDrift'}",
    "        if(!(Test-LtTickBudget Claim)){return [pscustomobject]@{deferred=$true}}",
    "        $health.claim_attempts++",
    "    }",
    '    try{$p=Invoke-LtProcess $cfg.powershell_path $argv'].join('\n'))
  replace('        if(!$claim.claimed)',[
    "        if($claim.PSObject.Properties['deferred'] -and $claim.deferred){",
    "            $entry.phase='closed';$entry.outcome='NotClaimed'",
    "            $entry|Add-Member claim_denial 'InsufficientTime'",
    "            Save-Journal",
    "            $health.status='DeferredBeforeClaim';return",
    "        }",
    '        if(!$claim.claimed)'].join('\n'))
  // If already short, leave the journal at claimed. If time is lost inside
  // Save-Journal, preserve the start evidence for conservative reconciliation.
  const beforeStart="        $entry.phase='submission_started';$entry.submission_started_at_utc="
  replace(beforeStart,[
    "        if(!(Test-LtTickBudget Adapter)){",
    "            $health.attention+=@{message_id=$r.message_id;reason='InsufficientTimeAfterClaim'}",
    "            $health.status='ReconciliationRequired';return",
    "        }",beforeStart].join('\n'))
  const start = s.indexOf('        $health.submissions++')
  const end = s.indexOf("        if($Mode -ceq 'Canary'){Write-LtJson",start)
  if(start<0 || end<=start) throw Error('Missing adapter')
  replace(s.slice(start,end),[
    "        if(!(Test-LtTickBudget Adapter)){",
    "            $health.attention+=@{message_id=$r.message_id;reason='InsufficientTimeAfterClaim'}",
    "            $health.status='ReconciliationRequired';return",
    "        }",
    '        $health.adapter_attempts++',
    '        $answer=Invoke-LtProcess $cfg.powershell_path $argv 60',''].join('\n'))
  replace("        $entry.phase='submitted';",[
    '        if($productionMarker -and !(Test-Path -LiteralPath $productionMarker -PathType Leaf)){$ack=$false}',
    '        if($ack){$health.submissions++}',
    "        $entry.phase='submitted';"].join('\n'))
  replace("$health.status=if($Mode -eq 'Shadow')",
    "$health.status=if($health.adapter_attempts -gt $health.submissions){'ReconciliationRequired'}elseif($Mode -eq 'Shadow')")
  return s
}
function adapter(s) {
  // Keep both hold checks. Validate the registration again under a retained
  // read handle and keep that handle through exclusive marker and CLI use.
  const marker = '    New-LtCanarySubmissionMarker $marker '
  s = once(s,marker,[
    '    . "$PSScriptRoot\\CliReview.ps1"',
    '    $proof=Open-LtVerifiedCli $cfg',
    '    try{',
    '        Assert-LtCurrentCli $cfg $proof',
    "        if((Get-FileHash -LiteralPath $LiveConfigPath).Hash -ine $digest){throw 'WorkerConfigChanged'}",
    '    '+marker].join('\n'))
  return once(s,'    $result=Invoke-ReviewedQueueSubmission\n    if($cfg.hold_register_sha256)',
    '        $result=Invoke-ReviewedQueueSubmission\n    }finally{$proof.file.Dispose()}\n    if($cfg.hold_register_sha256)')
}
function guarded(files) {
  const out={}
  for(const [file,bytes] of Object.entries(files)) {
    const key='media/'+file
    let s=lf(bytes)
    if(file.endsWith('.vbs')){
      out[key]=Buffer.from(once(s,'Option Explicit','Option Explicit\nWScript.Quit 87'))
      continue
    }
    const isWorker=file.endsWith('/Invoke-LowTokenWorker.ps1')
    const isAdapter=file.endsWith('/Invoke-CodexQueueAdapter.ps1')
    const isPolicy=file.endsWith('/Manager.Extensions.ps1')
    const isManager=file.endsWith('/Manage-ProjectRoomMessage.ps1')
    const main=isWorker || isAdapter || isManager || file.endsWith('/Invoke-ManagerCommand.ps1')
    if(!main && !isPolicy) {out[key]=bytes; continue}
    if(isWorker || isAdapter || isPolicy){
      if(!s.includes('0.4.15')) throw Error('Missing release anchor')
      s=s.replaceAll('0.4.15',name)
    }
    if(isWorker) s=worker(s)
    if(isAdapter) s=adapter(s)
    if(main){
      const anchor=isManager?'$ErrorActionPreference = "Stop"':"$ErrorActionPreference='Stop'"
      s=once(s,anchor,"throw 'UnboundPhase7B'\n"+anchor)
    }
    out[key]=Buffer.from('\uFEFF'+s)
  }
  return out
}
function create(dir,files) {
  fs.mkdirSync(dir)
  for(const [n,b] of Object.entries(files)){
    const file=path.join(dir,n)
    fs.mkdirSync(path.dirname(file),{recursive:true})
    fs.writeFileSync(file,b,{flag:'wx'})
  }
}
if(require.main===module){
  if(process.argv.length!==3) throw Error('Specify a fresh output directory')
  const root=path.resolve(process.argv[2])
  const prior=previous()
  const files=guarded(prior)
  files['Baseline.sha256']=list(prior)
  files['Transition.ps1']=local('Phase7B-Transition.ps1')
  files['Review.json']=JSON.stringify({
    status:'ReviewOnly', approved:false, source:'0.4.15', target:name, revision:base,
    baseline, transition:sha(files['Transition.ps1']), tick_seconds:360, claim_seconds:120,
    adapter_seconds:60, cli_seconds:10, manifest_set:Object.keys(prior).find(n=>n.startsWith('manifests/')).split('/')[1],
    cli:{package:'OpenAI.Codex_26.1215.5372.0_x64__2p2nqsd0c76g0',
      sha256:'EEC68E349BE489DAE916A63C8D63DED1E5ED4467D8938672F48FD8FCD3F47E57',
      signer:'1D47A8C0157255558C70884B5C748AE544424FAC',bytes:405880112,version:'codex-cli 0.179.0-alpha.5.1'}
  },null,2)+'\n'
  files['PACKAGE.sha256']=list(files)
  create(root,files)
  console.log(JSON.stringify({root,count:Object.keys(files).length,inventory:sha(files['PACKAGE.sha256'])}))
}
module.exports={previous,create,worker,adapter,list}
