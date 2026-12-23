'use strict'

// The same code runs on both hosts. Pin routing separately, and carry forward
// only the machine's own verified generation, recipient list and state path.
const { createHash } = require('node:crypto')
const { win32: path } = require('node:path')
const { WVE_047 } = require('./wve-upgrade.cjs')
const { OFFICEASSIST_0416 } = require('./upgrade.cjs')
const sha = value => createHash('sha256').update(value).digest('hex')
const upper = value => sha(value).toUpperCase()
function host(machine) {
  if (machine === WVE_047.machine) return WVE_047
  if (machine === OFFICEASSIST_0416.machine) return OFFICEASSIST_0416
  throw Error('Unreviewed machine')
}
function selectManifests(machine, files, read) {
  if (host(machine) === OFFICEASSIST_0416) return
  const bytes = Buffer.from(read('../../../config/pr-messaging-manifests/quickbooks.json'))
  if (sha(bytes) !== '8659550f6a5b0234ebe3cbf8ca06960f0ba0a31a42f17a93c1517809f69421a4')
    throw Error('Quickbooks manifest drift')
  const manifest = JSON.parse(bytes.toString())
  if (manifest.schema_version !== 2 || manifest.dispatchable !== true ||
      manifest.project_room !== WVE_047.destination || manifest.execution_machine !== machine ||
      manifest.task_id !== WVE_047.destination_task_id ||
      manifest.messaging_readiness?.dispatcher_task_id !== WVE_047.dispatcher ||
      manifest.messaging_readiness?.status !== 'ready') throw Error('Unexpected WVE manifest')
  for (const n of Object.keys(files)) if (n.startsWith('manifests/')) delete files[n]
  files['manifests/' + sha('quickbooks.json:' + upper(bytes)) + '/quickbooks.json'] = bytes
}

// Match Get-LtManagerBundleHash, Get-LtPackageHash and Get-LtManifestSnapshot.
// Runtime pins use ordered name:digest rows and omit the final newline.
function payloadPins(files) {
  const bundle = ['Manage-ProjectRoomMessage.ps1','Message-Integrity.ps1','low-token/Common.ps1',
    'low-token/Canary.Guards.ps1','low-token/Manager.Extensions.ps1','low-token/installer/CliReview.ps1']
  const low = ['Canary.Guards.ps1','CliReview.ps1','Common.ps1','Invoke-CodexQueueAdapter.ps1',
    'Invoke-LowTokenWorker.ps1','Invoke-LowTokenWorkerHidden.vbs','Invoke-ManagerCommand.ps1','Process.ps1']
  const manager = sha(bundle.map(n => n.replaceAll('/','\\') + ':' + upper(files['manager-bundle/' + n])).join('\n'))
  const rows = low.map(n => n + ':' + upper(files['low-token/' + n]))
  rows.push('Message-Integrity.ps1:' + upper(files['Message-Integrity.ps1']), 'manager-bundle:' + manager)
  const manifests = Object.keys(files).filter(n => n.startsWith('manifests/')).sort()
  const set = sha(manifests.map(n => path.basename(n) + ':' + upper(files[n])).join('\n'))
  if (!manifests.length || manifests.some(n => n !== 'manifests/' + set + '/' + path.basename(n)) ||
      Object.keys(files).length !== bundle.length + low.length + manifests.length + 1)
    throw Error('Unexpected manifest or payload inventory')
  return {
    manifest_set_sha256: set, package_sha256: sha(rows.join('\n')), manager_bundle_sha256: manager,
    manager_sha256: upper(files['manager-bundle/Manage-ProjectRoomMessage.ps1']),
    adapter_sha256: upper(files['low-token/Invoke-CodexQueueAdapter.ps1'])
  }
}

function localQueuePreview(machine, candidate) {
  const route = machine === 'OFFICEASSIST' ? '01a03956-fe55-7f62-9c0a-17c18f763320' :
    machine === 'WES-VIDEOEDITOR' ? '01a05967-9a05-7081-a62e-616b2d8e61fd' : null
  const room = machine === 'OFFICEASSIST' ? 'Email Monitor' : 'Quickbooks'
  if (!route || candidate.expected_machine !== machine || Object.hasOwn(candidate,'local_queue_task_id') ||
      candidate.destinations.filter(d => d.machine === machine && d.project_room === room && d.task_id === route).length !== 1)
    throw Error('Invalid local queue preview')
  return { room, approved:false, selected:false,
    config_sha256:sha(JSON.stringify({...candidate,local_queue_task_id:route})) }
}
function reviewConfiguration(machine, previous) {
  const source = host(machine)
  if (!Buffer.isBuffer(previous) || upper(previous) !== source.config_sha256)
    throw Error('Unverified predecessor configuration')
  const cfg = JSON.parse(previous.toString('utf8').replace(/^\uFEFF/, ''))
  if (cfg.expected_machine !== machine || cfg.dispatcher_task_id !== source.dispatcher ||
      cfg.release !== source.release || cfg.owner !== 'low-token-' + machine.toLowerCase() ||
      cfg.generation !== '0.4.0' || cfg.schema_version !== 1 ||
      (cfg.hold_register_sha256 ?? null) !== (source.holds_sha256?.toLowerCase() ?? null) ||
      cfg.state_directory !== path.join(path.dirname(cfg.client_path), 'low-token', 'production'))
    throw Error('Unexpected predecessor identity')
  const { files, summary } = require('./build.cjs').buildReview(machine)
  const manifests = Object.keys(files).filter(n => n.startsWith('manifests/')).map(n => JSON.parse(files[n].toString().replace(/^\uFEFF/, '')))
  if (cfg.destinations.length !== manifests.length || manifests.some(m =>
    cfg.destinations.filter(d => d.machine === machine && m.execution_machine === machine &&
      d.project_room === m.project_room && d.task_id === m.task_id).length !== 1))
    throw Error('Recipient pins differ')
  const root = path.join(path.dirname(cfg.state_directory), 'releases', summary.candidate)
  const candidate = {
    ...cfg, ...payloadPins(files), release: summary.candidate, max_tick_seconds: 360,
    manager_path: path.join(root,'manager-bundle','Manage-ProjectRoomMessage.ps1'),
    adapter_path: path.join(root,'low-token','Invoke-CodexQueueAdapter.ps1'),
    manifest_directory: path.join(root,'manifests',summary.manifest_set_sha256),
    cli_path: path.join('C:\\Program Files\\WindowsApps',source.cli_package,'app','resources','codex.exe'),
    cli_package_full_name: source.cli_package, cli_sha256: source.cli_sha256,
    cli_trust_model: 'RegisteredSignedOpenAICodexPackage'
  }
  // No machine paths, XML or configuration bytes go to the review log.
  return { ...summary, predecessor: cfg.release, config_sha256: sha(JSON.stringify(candidate)),
    local_queue_preview: localQueuePreview(machine, candidate),
    hold_register_sha256: candidate.hold_register_sha256 ?? null,
    task_seconds: 390, worker_seconds: candidate.max_tick_seconds, destinations: manifests.length }
}
module.exports = { payloadPins, selectManifests, reviewConfiguration, localQueuePreview }
