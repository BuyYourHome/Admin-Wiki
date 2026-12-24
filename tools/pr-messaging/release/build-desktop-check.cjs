'use strict'
// Render one readable Windows PowerShell 5.1 file outside the checkout.
// Reuse the existing host and signed Store checks without loading an installer,
// scheduler adapter, worker or the main dispatcher inspection entry point.
const fs = require('node:fs')
const path = require('node:path')
const {createHash} = require('node:crypto')
function source(name) {
  const file = path.join(__dirname,name)
  if (fs.realpathSync.native(file) !== file || !fs.lstatSync(file).isFile()) throw Error('Input path')
  const value = fs.readFileSync(file,'utf8').replaceAll('\r\n','\n').trimEnd()
  if (/[^\x09\x0a\x20-\x7e]/.test(value)) throw Error('Expected ASCII source for PowerShell 5.1')
  return value
}
function section(text,start,stop) {
  const parts = text.split('\nfunction ' + start)
  if (parts.length !== 2 || parts[1].split('\nfunction ' + stop).length !== 2) throw Error('Source boundary')
  return 'function ' + start + parts[1].split('\nfunction ' + stop)[0].trimEnd()
}
function build() {
  const cli = source('Inspect-Dispatcher.ps1')
  const schema = source('inspect-desktop-schema.cjs')
  if (/^'@/m.test(schema)) throw Error('PowerShell literal')
  let script = source('Inspect-Desktop.ps1.in')
  for (const [key,body] of Object.entries({
    LOCAL:section(cli,'Test-LocalPath','Get-LocalDigest'),
    STORE:section(cli,'Get-LtFileIdentity','Read-OfficeEvidence'),
    HOST:source('DesktopHost.ps1'), SCHEMA:schema
  })) {
    const parts = script.split('@@' + key + '@@')
    if (parts.length !== 2) throw Error('Template boundary')
    script = parts.join(body)
  }
  return Buffer.from(script.replaceAll('\n','\r\n') + '\r\n','ascii')
}
if (require.main === module) {
  const dir = process.argv[2]
  if (process.argv.length !== 3 || !dir || !path.isAbsolute(dir) || /^[\\/]{2}/.test(dir)) throw Error('Local output directory required')
  const target = fs.realpathSync.native(dir)
  const repo = path.resolve(__dirname,'../../..')
  const same = process.platform === 'win32' ? target.toLowerCase() === dir.toLowerCase() : target === dir
  if (!same || !path.relative(repo,target).startsWith('..' + path.sep)) throw Error('Use a directory outside Git on the same drive')
  const file = path.join(target,'Inspect-Desktop.ps1')
  const script = build()
  fs.writeFileSync(file,script,{flag:'wx'})
  if (!fs.readFileSync(file).equals(script)) throw Error('Changed output')
  console.log(JSON.stringify({file,bytes:script.length,sha256:createHash('sha256').update(script).digest('hex')}))
}
module.exports = {build}
