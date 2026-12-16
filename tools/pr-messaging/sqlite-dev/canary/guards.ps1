$uuid='[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}'
function Assert-CanaryFields($Value,[string]$Fields){
 if($Value -isnot [Collections.IDictionary]){throw 'Expected object'}
 $names=$Fields.Split(' ')
 if($Value.Count -ne $names.Count){throw 'Field count'}
 foreach($name in $names){
  if($name -cnotin $Value.Keys){throw 'Field missing'}
  $v=$Value[$name]
  switch -CaseSensitive ($name){
   {$_ -cin 'seq','expires','accepted_at'} {if($v -isnot [long] -and $v -isnot [int]){throw 'Expected integer'};break}
   {$_ -cin 'receipt','reply'} {if($v -isnot [Collections.IDictionary]){throw 'Nested object'};break}
   'ids' {if($v -isnot [array] -or $v.Count){throw 'Outstanding attempt'};break}
   'recipient_turn' {if($null -ne $v){throw 'Unexpected turn'};break}
   'recovered_without_report' {if($v -isnot [bool] -or $v){throw 'Missing report'};break}
   default {if($v -isnot [string] -or !$v.Length){throw 'Expected nonempty string'}}
  }
 }
}
function Assert-CanaryReply($Reply,[string]$Expected,[string]$Operation){
 $shape=@{
  Reserved='res msg dispatch hash dest machine expires'
  Granted='attempt token challenge request'
  Submitted=''
  Delivered='attempt msg reference hash dispatch dest machine receipt digest'
  Accepted='receipt'
  Open='ids'
 }
 if($Expected -ceq 'Submitted'){
  if($Operation -ceq 'GetAttempt'){$shape.Submitted='attempt msg reference hash dispatch dest machine'}
  elseif($Operation -cne 'ReportSubmission'){throw 'Unexpected submission operation'}
 }
 Assert-CanaryFields $Reply ("code "+$shape[$Expected]).Trim()
 if($Reply.code -cne $Expected){throw 'Unexpected status'}
 if($Expected -in 'Accepted','Delivered'){
  Assert-CanaryFields $Reply.receipt 'attempt_id message_id dispatch_id payload_hash task_id machine declared_pr_id authenticated_principal reported_by via recipient_turn prior_status submission_report recovered_without_report ack_sha256 accepted_at'
  if($Reply.receipt.prior_status -cne 'Submitted' -or $Reply.receipt.via -cne 'workspace-collector' -or $Reply.receipt.reported_by -cne 'dev-worker'){throw 'Receipt source'}
 }
}
function Invoke-CanaryQueue([string]$Path,[string]$Thread,[string]$Notice,[datetimeoffset]$Deadline){
 $info=[Diagnostics.ProcessStartInfo]::new()
 $info.FileName=$Path
 $info.UseShellExecute=$false
 $info.CreateNoWindow=$true
 $info.RedirectStandardOutput=$true
 $info.RedirectStandardError=$true
 foreach($arg in 'queue','--thread',$Thread,'--message',$Notice){$info.ArgumentList.Add($arg)}
 if(($Deadline-[datetimeoffset]::UtcNow).TotalSeconds -lt 100){throw 'Too late'}
 $process=[Diagnostics.Process]::Start($info)
 try{
  $stdout=$process.StandardOutput.ReadToEndAsync()
  $stderr=$process.StandardError.ReadToEndAsync()
  if(!$process.WaitForExit(10000)){
   if(!$process.HasExited){$process.Kill()}
   throw 'CLI timeout. Uncertain. No replay.'
  }
  if($process.ExitCode -ne 0 -or !$stdout.Wait(1000) -or !$stderr.Wait(1000) -or $stderr.Result.Length){throw 'CLI uncertain. No replay.'}
  if($stdout.Result -cnotmatch ("\AQueued message ("+$uuid+") for thread "+[regex]::Escape($Thread)+"\.\r?\n?\z")){throw 'Unrecognized confirmation. No replay.'}
  return $Matches[1]
 }finally{$process.Dispose()}
}
