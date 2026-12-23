// Create review media only. No production path or installation action.
const fs = require('node:fs'), path = require('node:path')
const {execFileSync} = require('node:child_process')
const {createHash} = require('node:crypto')
const hash = data => createHash('sha256').update(data).digest('hex')
const build = JSON.parse(execFileSync(process.execPath,[path.join(__dirname,'build.cjs'),'--phase6']))
if (build.inventory !== '714050f9cda51ef1af837a96867701b5add766f83897f523788bcd96681e2dc6' ||
    build.base !== '9a70cca0fbe46718a99b995d8f913fafafd05882') throw Error('Review drift')
const out = path.resolve(process.argv[2])
fs.mkdirSync(out)
const media = path.join(out,'media')
fs.cpSync(build.out,media,{recursive:true,errorOnExist:true,force:false})
const files = fs.readFileSync(path.join(media,'SHA256SUMS'),'utf8').trim().split('\n').map(l=>l.split('  ')[1])
files.push('low-token/Invoke-LowTokenWorkerHidden.vbs')
const inventory = files.sort().map(name=>{
  const source = name.replace(/^manager-bundle\//,'').replace(/^low-token\/CliReview/,'low-token/installer/CliReview')
  const data = source.startsWith('manifests/') ? fs.readFileSync(path.join(media,name)) :
    execFileSync('git',['show',build.base+':tools/pr-messaging/'+source],{cwd:__dirname})
  return hash(data)+'  '+name+'\n'
}).join('')
fs.writeFileSync(path.join(out,'Baseline.sha256'),inventory,{flag:'wx'})
for (const name of ['Inspect-Phase6.ps1','Stage-Phase6E.ps1']) {
  const source = fs.readFileSync(path.join(__dirname,name),'utf8').replaceAll('\r\n','\n')
  fs.writeFileSync(path.join(out,name),source,{flag:'wx'})
}
console.log(JSON.stringify({out, baseline:hash(inventory), inventory:build.inventory}))
