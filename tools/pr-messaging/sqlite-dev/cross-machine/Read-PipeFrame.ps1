# One outstanding request or reply per turn. Never buffer an unbounded line.
function Read-PipeFrame {
 param(
  [Parameter(Mandatory)][IO.Stream]$Stream,
  [Parameter(Mandatory)][Threading.CancellationToken]$Cancellation
 )
 $limit=16384
 $buffer=[byte[]]::new($limit+1)
 $used=0
 while($used -le $limit){
  $Cancellation.ThrowIfCancellationRequested()
  $window=[Memory[byte]]::new($buffer,$used,$buffer.Length-$used)
  $count=$Stream.ReadAsync($window,$Cancellation).AsTask().GetAwaiter().GetResult()
  if($count -eq 0){throw 'EOF before frame delimiter'}
  $end=[Array]::IndexOf($buffer,[byte]10,$used,$count)
  $used+=$count
  if($end -ge 0){
   if($end -ne $used-1){throw 'Unexpected pipelined input'}
   if($end -eq 0 -or [Array]::IndexOf($buffer,[byte]13,0,$end) -ge 0){throw 'Invalid frame'}
   return [Text.UTF8Encoding]::new($false,$true).GetString($buffer,0,$end)
  }
 }
 throw 'Oversized frame'
}
