'use strict'
// WVE offline build. Produce bare release files from the original Git objects.
// No reviewed ZIP is patched, no configuration is included and no entry point runs.
const fs = require('node:fs')
const path = require('node:path')
const { hostname } = require('node:os')
const sha = bytes => require('node:crypto').createHash('sha256').update(bytes).digest('hex')
const lf = bytes => bytes.toString('utf8').replace(/^\uFEFF/, '').replaceAll('\r\n', '\n')
const expected = '94cbf5d1aabf53b22989873326937d2646c4ff7713d087534c650a910b00a082'
const target = process.argv[2]
if (require.main !== module || hostname().toUpperCase() !== 'WES-VIDEOEDITOR' ||
    process.argv.length !== 3 || !/^C:\\[^\\]/i.test(target) ||
    /[\/:*?"<>|\x00-\x1f]|[. ](?:\\|$)/.test(target.substring(2)) ||
    target !== path.resolve(target) || fs.existsSync(target)) {
  throw Error('Use a fresh absolute local output folder on WVE')
}
for (let p = path.dirname(target); ; p = path.dirname(p)) {
  if (!fs.lstatSync(p).isDirectory() || fs.realpathSync.native(p).toLowerCase() !== p.toLowerCase() ||
      fs.existsSync(path.join(p, '.git'))) throw Error('Require unlinked existing parents outside Git')
  if (p === path.dirname(p)) break
}
for (const [file, pin] of [
  ['build-phase7b.cjs', 'a40965eb79f45a96fc21f75eed873720d70cbe95c98cf8d5a5f5809bf86ddae0'],
  ['Phase7B-Budget.ps1', '40fe1398cf85fcfb24f6be4b4ed27230f8e11d851d21b099a707df5f78a5bd47']
]) {
  if (sha(lf(fs.readFileSync(path.join(__dirname, file)))) !== pin) throw Error('Build dependency drift ' + file)
}
const { previous, create, worker, adapter, list } = require('./build-phase7b.cjs')
const files = previous() // 9a70cca0 and the exact 18-file predecessor inventory
const transforms = {
  'low-token/Invoke-LowTokenWorker.ps1': worker,
  'low-token/Invoke-CodexQueueAdapter.ps1': adapter,
  'manager-bundle/low-token/Manager.Extensions.ps1': text => text
}
for (const [name, transform] of Object.entries(transforms)) {
  const input = lf(files[name])
  if (!input.includes('0.4.15')) throw Error('Missing release anchor ' + name)
  files[name] = Buffer.from('\uFEFF' + transform(input.replaceAll('0.4.15', '0.4.16')))
}
// Match the reviewed entry point encodings.
for (const name of ['low-token/Invoke-ManagerCommand.ps1', 'manager-bundle/Manage-ProjectRoomMessage.ps1']) {
  files[name] = Buffer.from('\uFEFF' + lf(files[name]))
}
const launcher = 'low-token/Invoke-LowTokenWorkerHidden.vbs'
files[launcher] = Buffer.from(lf(files[launcher]))
const inventory = sha(list(files))
if (inventory !== expected || Object.keys(files).length !== 18) throw Error('Unexpected production payload ' + inventory)
create(target, files)
for (const [name, data] of Object.entries(files)) {
  if (!fs.readFileSync(path.join(target, name)).equals(data)) throw Error('Publication drift ' + name)
}
console.log(JSON.stringify({root: target, count: 18, inventory}))
