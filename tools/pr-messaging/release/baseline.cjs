'use strict'
// Frozen OFFICEASSIST 0.4.16 payload selected in Phase 7M. The .in files are
// the distinct text outputs of Phase 7K, whose historical Git base (9a70cca0)
// is not an ancestor of main. No historical checkout, pilot code or Git calls
// are needed to reproduce these bytes. Apply successor changes to a fresh map.
const fs = require('node:fs')
const path = require('node:path')
const { createHash } = require('node:crypto')
const sha = bytes => createHash('sha256').update(bytes).digest('hex')
const inventory = '94cbf5d1aabf53b22989873326937d2646c4ff7713d087534c650a910b00a082'

// Each source occurs once. The manager and worker share four files.
const frozen = {
  'Message-Integrity.ps1': '87abed83e97f7a601fd9b83efa33663ba7f37dd5f7331faffae86380dee21ff9',
  'Common.ps1': 'fe433ab4289a45acb02845d2e142f2cb8af0718a343bad3a6487dbd0f358d7af',
  'CliReview.ps1': '89db208516573dcfb31096245a1caf02cc5996fe4bc573747c2a472c59550c60',
  'Manager.Extensions.ps1': '87f65dfb1de1df0462734c384b0a4b51c85eed598a1e7da201ee7db6646fc881',
  'Manage-ProjectRoomMessage.ps1': 'cb59f35744c04dd0ee71d288b9ed5db45b153baabbea309d270cfacfd3503afd',
  'Invoke-CodexQueueAdapter.ps1': '4cf1d64e778cbf2fdf8e9b2d633f29086544b5383c2acde645d6ba9db235dc31',
  'Invoke-LowTokenWorker.ps1': '9ee3a82ab31f56f837ba4de07821c7dac2a2a31451fe5d07c6fdf29ceeb46b6d',
  'Invoke-ManagerCommand.ps1': '20dd0136d5bb4b7681d45ac4c83478b8a9926576f3e8b36a9ff871d2e562dd5f',
  'Process.ps1': '7b5070eecd935b147affcfc55eb46291865afa5b3cb5c36fa22ea35a6c21ad17'
}
const shared = {
  'Canary.Guards.ps1': 'c16337a95b6ef871dc589d3442b5e969dd25c6e40ea5a587953ffb0f53a4aeb0',
  'Invoke-LowTokenWorkerHidden.vbs': 'f14c76d755e0763709b81ec88f107d7719862f9413801f6ff00ea01fed92b986'
}
const manifests = {
  'doc-scan.json': '26133b4b6e2c01d0819faad748dc5ebda3db41881d1b970d8c90e6abd16edaac',
  'email-monitor.json': 'b1b6548949ce37c8c361357ef13d1c98dcceed3849a5ba906469f6f1602307ef',
  'invoice-entry.json': 'cb4fd14d841992060faf96f8cf60ec8518d24f63d09d4f5492c62653ed6ed984'
}

function read(relative, expected) {
  const absolute = path.resolve(__dirname, relative)
  if (!fs.lstatSync(absolute).isFile() || fs.realpathSync.native(absolute) !== absolute)
    throw Error('Unexpected baseline path ' + relative)
  // Reverse Git checkout CRLF conversion only. Preserve exact BOM and final LF.
  const bytes = Buffer.from(fs.readFileSync(absolute, 'utf8').replaceAll('\r\n', '\n'))
  if (sha(bytes) !== expected) throw Error('0.4.16 input drift ' + relative)
  return bytes
}

function loadBaseline() {
  const directory = path.join(__dirname, 'baseline')
  const expected = Object.keys(frozen).map(n => n + '.in').sort()
  if (!fs.lstatSync(directory).isDirectory() ||
      JSON.stringify(fs.readdirSync(directory).sort()) !== JSON.stringify(expected))
    throw Error('Unexpected 0.4.16 source inventory')

  const sources = {}
  for (const [n, pin] of Object.entries(frozen)) sources[n] = read('baseline/' + n + '.in', pin)
  for (const [n, pin] of Object.entries(shared)) sources[n] = read('../low-token/' + n, pin)

  const files = {}
  for (const n of ['Message-Integrity.ps1', 'low-token/Common.ps1', 'low-token/Canary.Guards.ps1',
    'low-token/installer/CliReview.ps1', 'low-token/Manager.Extensions.ps1', 'Manage-ProjectRoomMessage.ps1']) {
    const bytes = sources[path.posix.basename(n)]
    files['manager-bundle/' + n] = bytes
    if (n !== 'low-token/Manager.Extensions.ps1' && n !== 'Manage-ProjectRoomMessage.ps1')
      files[n.replace('installer/', '')] = Buffer.from(bytes)
  }
  for (const n of ['Invoke-CodexQueueAdapter.ps1', 'Invoke-LowTokenWorker.ps1',
    'Invoke-ManagerCommand.ps1', 'Invoke-LowTokenWorkerHidden.vbs', 'Process.ps1'])
    files['low-token/' + n] = sources[n]

  const set = sha(Object.keys(manifests).sort().map(n => n + ':' + manifests[n].toUpperCase()).join('\n'))
  for (const [n, pin] of Object.entries(manifests))
    files['manifests/' + set + '/' + n] = read('../../../config/pr-messaging-manifests/' + n, pin)

  const names = Object.keys(files).sort()
  const list = names.map(n => sha(files[n]) + '  ' + n + '\n').join('')
  if (names.length !== 18 || sha(list) !== inventory) throw Error('Unverified 0.4.16 payload')
  return files
}

module.exports = { loadBaseline }
