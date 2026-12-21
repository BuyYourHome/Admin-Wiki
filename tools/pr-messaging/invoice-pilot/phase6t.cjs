'use strict'
// Build the proposed one-use status from the reviewed 6J sources and 6O timing.
// Only the private templates change. The installed media stays byte-identical.
const old='test-em-invoice-5de7a0392ad4439d8b1944d7a061c7bd'
const oldHash='e45dc0cad9a0da6f81ebcc569fd7892422f26ca93f9d71003e104e85a4ef420a'
const id='test-em-invoice-1e70318f5f2645c481c8f7688759a4b9'
const hash='905de7a342fd6ff2519427770491c19d7218134a0eaeba3f78f515735fe7e8c9'
function rename(s){
  return s.replaceAll('Phase6J','Phase6T').replaceAll('PHASE6J','PHASE6T')
    .replaceAll('pilot-5de7a039','pilot-1e70318f')
}
exports.prepare=function(read,write,once,sha){
  // The review copy has no authorization. Bind the prospective hash separately.
  const draft=JSON.parse(once(read('pilot-status.json'),old,id))
  if(draft.authorization.authorized_by!=='Wes'||sha(JSON.stringify(draft))!==hash)throw Error('Payload drift')
  draft.authorization.authorized_by='Pending'
  write('pilot-status.json',JSON.stringify(draft,null,2)+'\n')
  let policy=rename(once(once(read('Phase6J.ps1'),old,id),oldHash,hash))
  policy=once(policy,'    $cfg.state_directory=',"    $cfg.max_tick_seconds=300\n    $cfg.state_directory=")
  policy=once(policy,'    Assert-LtManagerBundle $bound $pkg',
    "    if($bound.max_tick_seconds -ne 300){throw 'Private tick budget drift'}\n    Assert-LtManagerBundle $bound $pkg")
  write('Phase6T.ps1',policy)
  write('Phase6TChecks.ps1',read('Phase6TChecks.ps1'))
  let launcher=rename(read('Invoke-Phase6J.ps1'))
  launcher=once(launcher,"[ValidateSet('Verify','Preflight','Execute')]","[ValidateSet('Verify','Preflight','Execute',IgnoreCase=$false)]")
  launcher=once(launcher,"if($Approval -cne", "if($Operation -cne 'Execute' -or $Approval -cne")
  launcher=once(launcher,'function Assert-Ready {',
    '. "$PSScriptRoot\\Phase6TChecks.ps1"\nfunction Assert-Ready {\n    Assert-PriorPilotFiles $base')
  launcher=once(launcher,'        Assert-QueuedStatus (Read-LtJson $recordPath) $decision',
    '        Assert-PriorClosure $queue\n        Assert-QueuedStatus (Read-LtJson $recordPath) $decision')
  launcher=once(launcher,'status,claims,submissions,error,failure_phase',
    'status,claim_attempts,claims,adapter_attempts,submissions,elapsed_ms,error,failure_phase')
  launcher=once(launcher,'$health.claims -ne 1',
    '$health.claim_attempts -ne 1 -or $health.claims -ne 1 -or $health.adapter_attempts -ne 1 -or $health.health_write_error')
  launcher=once(launcher,'        $attempt=$entry[0].attempt_id',
    '        $attempt=$entry[0].attempt_id\n        Assert-SubmissionFiles $cfg $entry[0] $decision')
  launcher=once(launcher,'        Assert-FinalStatus $r $decision $attempt',
    '        Assert-FinalStatus $r $decision $attempt\n        Assert-PriorClosure $queue')
  write('Invoke-Phase6T.ps1',launcher)
}
exports.template=function(name,s,once,entry){
  s=rename(s)
  if(name.endsWith('/Common.ps1')){
    s=once(once(s,old,id),oldHash,hash)
    s=once(s,'-or !$p.approval',"-or $p.approval -cne 'Phase6T-single-synthetic-status'")
  }
  if(name===entry[3]){
    s=once(s,old,id)
    s=once(s,"{$_ -cin 'ConditionalClaim','ReconcileAttempt'} {","'ConditionalClaim' {")
  }
  if(name===entry[0]){
    s=once(s,'# Fixture only. Never shrink','# Phase 6T. Never shrink')
    // Never let a nonzero adapter exit prompt automatic central reconciliation.
    const a=s.indexOf('        if(!$answer.timed_out -and $null -ne $answer.exit_code')
    const b=s.indexOf('        # Any exit after submission began',a)
    if(a<0||b<a||!s.slice(a,b).includes('Recover-Entry $entry $claim.record'))throw Error('Exit handling drift')
    s=once(s,s.slice(a,b),'')
    s=once(s,'        $answer=Invoke-LtProcess $cfg.powershell_path $argv $pilotSeconds.adapter',
      "        $argv+=@('-AdapterDeadline',[string]([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()+60000))\n"+
      '        $answer=Invoke-LtProcess $cfg.powershell_path $argv $pilotSeconds.adapter')
  }
  if(name===entry[1]){
    s=once(s,'    [string]$ExpectedWorkerConfigHash',
      '    [Parameter(Mandatory=$true)][long]$AdapterDeadline,\n    [string]$ExpectedWorkerConfigHash')
    s=once(s,'    New-LtCanarySubmissionMarker $marker ',
      "    $remaining=$AdapterDeadline-[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()\n"+
      "    if($TimeoutSeconds -ne 10 -or $remaining -gt 60000 -or $remaining -lt 15000){throw 'AdapterDeadline'}\n"+
      '    New-LtCanarySubmissionMarker $marker ')
  }
  if(s.includes(old)||s.includes(oldHash)||s.includes('FixtureOnly'))throw Error('Stale template '+name)
  return s
}
