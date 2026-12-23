// Emit one standalone read-only diagnostic. Never ship the worker fixture.
const fs=require('node:fs'), path=require('node:path'), crypto=require('node:crypto')
const [fixture,directory]=process.argv.slice(2)
const dest=path.resolve(directory)
if(fs.existsSync(dest)||dest.toLowerCase().startsWith(path.resolve(__dirname,'../../..').toLowerCase()))throw Error('Fresh external destination required')
const read=(file,digest)=>{
  const s=fs.readFileSync(file,'utf8').replaceAll('\r\n','\n')
  if(crypto.createHash('sha256').update(s).digest('hex')!==digest)throw Error('Source drift: '+file)
  return s
}
const common=read(path.join(fixture,'templates/low-token/Common.ps1'),'a1a3aebe02bc9121474332279c4ff8b45f361cd810a58cba2445e825d8aae2f1')
const base=read(path.join(__dirname,'Measure-Phase6N.ps1'),'e3ebdac356689f054c497869affa99c29e9f9501efb6422a0c5af6d1cc8a0386')
const section=(s,a,b)=>{
  const start=s.indexOf(a),end=s.indexOf(b,start+1)
  if(start<0||end<=start)throw Error('Missing section '+a)
  return s.slice(start,end)
}
const hold=section(common,'function Assert-LtHoldEvidence','function Assert-LtJournalDestination')
  .replace('Assert-LtHoldEvidence','Assert-RevisedHoldEvidence')
const prefix=base.slice(0,base.indexOf('function Measure-Holds'))
const body=fs.readFileSync(path.join(__dirname,'Profile-Phase6P.ps1.in'),'utf8').replaceAll('\r\n','\n')
const script=prefix+hold+body
if(!script.startsWith('# Read-only')||!script.includes('Confirm-Quiet')||
   /Invoke-LtProcess|New-LtCanarySubmissionMarker|Invoke-ReviewedQueueSubmission|Start-Process|Write-LtJson|&\s*\$|Set-Content|Invoke-Expression/i.test(script.replace('try{& $action}catch','try{}catch')))throw Error('Unexpected diagnostic path')
fs.mkdirSync(dest)
fs.writeFileSync(path.join(dest,'Measure-Phase6P.ps1'),script,{flag:'wx'})
