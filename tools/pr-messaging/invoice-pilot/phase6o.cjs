// Transforms only the isolated Phase 6N fixture. No production release target.
module.exports=function phase6o(name,s,once,read){
  const replace=(from,to)=>{s=once(s,from,to)}
  if(name==='low-token/Invoke-LowTokenWorker.ps1'){
    replace('function Save-Journal {',read('Phase6O-Budget.ps1')+'\nfunction Save-Journal {')
    replace('){180}else{55}','){300}else{55}')
    replace("if($watch.Elapsed.TotalSeconds -gt $cfg.max_tick_seconds-20){throw 'TickBudgetExhausted'}",
      "if(!(Test-PilotBudget Plan)){$health.status='DeferredBeforePlan';return}")
    replace('        $health.claim_attempts++','')
    replace('    try{$p=Invoke-LtProcess $cfg.powershell_path $argv',`    if($Action -ceq 'ConditionalClaim'){
        if($managerBound -ne $pilotSeconds.claim){throw 'ClaimBoundDrift'}
        if(!(Test-PilotBudget Claim)){return [pscustomobject]@{deferred=$true}}
        $health.claim_attempts++
    }
    try{$p=Invoke-LtProcess $cfg.powershell_path $argv`)
    replace('        if(!$claim.claimed)',`        if($claim.PSObject.Properties['deferred'] -and $claim.deferred){
            $entry.phase='closed';$entry.outcome='NotClaimed'
            $entry|Add-Member claim_denial 'InsufficientTime'
            Save-Journal
            $health.status='DeferredBeforeClaim'
            return
        }
        if(!$claim.claimed)`)
    const start=s.indexOf('        $health.adapter_attempts++')
    const end=s.indexOf("        if($Mode -ceq 'Canary'){Write-LtJson",start)
    if(start<0||end<=start)throw Error('Missing adapter call')
    replace(s.slice(start,end),`        if(!(Test-PilotBudget Adapter)){
            $health.attention+=@{message_id=$r.message_id;reason='InsufficientTimeAfterClaim'}
            $health.status='ReconciliationRequired'
            return
        }
        $health.adapter_attempts++
        $answer=Invoke-LtProcess $cfg.powershell_path $argv $pilotSeconds.adapter
`)
    replace("$health.status=if($Mode -eq 'Shadow')","$health.status=if($health.adapter_attempts -gt $health.submissions){'ReconciliationRequired'}elseif($Mode -eq 'Shadow')")
  }
  if(name==='low-token/Common.ps1'){
    // Each hold pass calls Assert-PilotPeer after re-reading the records.
    // Defer its scheduler query to that point; keep scope and expiry checks.
    replace('    Assert-PilotConfig $Config $Id\n','    Assert-PilotScope $Config $Id\n')
    replace('function Assert-PilotConfig($Config,$Id){',`function Assert-PilotConfig($Config,$Id){
    Assert-Phase6Disabled
    Assert-PilotScope $Config $Id
}
function Assert-PilotScope($Config,$Id){`)
    replace('    Assert-Phase6Binding $Config\n    Assert-Phase6Disabled','    Assert-Phase6Binding $Config')
  }
  if(name==='low-token/Invoke-CodexQueueAdapter.ps1'){
    // The locked proof repeats the Store check and retains the file through submission.
    replace(String.raw`    if($env:COMPUTERNAME -ieq 'OFFICEASSIST'){
        & { . "$PSScriptRoot\CliReview.ps1"; Assert-LtOfficeCliPin $cfg }
    }`,'    # Store validation is performed by Open-LtVerifiedCli below.')
  }
  return s
}
