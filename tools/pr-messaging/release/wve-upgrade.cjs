'use strict'

// WVE only. Supplied data, no scheduler, files, subprocesses or machine calls.
// These pins describe the observed 0.4.7 source, including its faults. They
// never grant authority to run it or to resume a service after rollback.
const { createHash } = require('node:crypto')
const sha = text => createHash('sha256').update(text, 'utf8').digest('hex').toUpperCase()
const successor = '0.4.17-review'
const WVE_047 = Object.freeze({
  machine: 'WES-VIDEOEDITOR',
  release: '0.4.7',
  sid_sha256: '841A4B5DF166431B562986887C8BAB44568AC0B278E53D67A8A06435D108713C',
  dispatcher: '01a05d0c-8031-7d92-9474-ab2330008ddb',
  elevated: false,
  owner: 'low-token-wes-videoeditor',
  generation: '0.4.0',
  task: 'BYH PR Messaging Worker - WES-VIDEOEDITOR',
  enabled: true,
  instances: 0,
  execution_seconds: 55,
  interval_seconds: 60,
  overlap: 'IgnoreNew',
  trigger_override: false,
  xml_sha256: 'B25E718090D47BD9928533487C48802E763624128B8D4206EB462427F2BED825',
  descriptor_sha256: 'F394D2E4E2339143044D91324E71985F63FC34EF50ED9F8D58EEBE332A56BABF',
  // Inventory and marker lists follow build.cjs inventory(), including LF.
  inventory_sha256: 'E8C2DC4342FFB3057C92E5710B654BC14359476716EF1A6428D5EFA8773B93D2',
  config_sha256: '81823100880909907F70F1801D1CA3FE5BB31FB15A5D34383A09631461966103',
  manager_pin_sha256: 'EB131C0E98AC6D169F9A5A38E4F55D4EA4CD4DE41519CEC625D7721083BEB4D1',
  cli_pin_sha256: '3B8F6E33CAA75F232558A3CF76FF9B87BB5EF6DBCF4996372F24E55C78B1B916',
  cli_present: false,
  journal_sha256: 'A24B565CF6EF10ED9F4DF8717E873C43B3F59856FD9DA94FED00F935B1DA9FCB',
  markers: 1,
  markers_sha256: 'CEBDB2D0AE6275FF6B8D189D1239D04BBF18AA6DB8B9D142B90A426848DEF53E',
  previous_sha256: '3E5EB9A17D01B25C33D831055F16B35D92DF876DAE5FE1BC4D7AB87AAFCC6F6A',
  destination: 'Quickbooks',
  destination_task_id: '01a05967-9a05-7081-a62e-616b2d8e61fd',
  destination_count: 1,
  cli_package: 'OpenAI.Codex_26.1215.8310.0_x64__2p2nqsd0c76g0',
  cli_sha256: '682A6CDCB52E465A186EC5F075D12A38D1CF49A9B220BB2303303E922FDC5F4E',
  cli_signer: 'E52BBC27A101A27D2DE3FCF62E8D18A31DEF4D28',
  cli_signature_valid: true
})

const WVE_DISABLED = Object.freeze({
  candidate_enabled: false,
  rollback_enabled: false,
  candidate_xml_sha256: '902F55DF352AD77F0EA7D0AA1FCFF4CC7662E3F6E89798ED211EC7026C62683E',
  rollback_xml_sha256: 'D73924358B03394D3B87689E6867FF78E4B8E33374E886442C29D985979D48F6'
})

// Exact Schedule.Service task.Xml *string* hashed as UTF-8. The enabled
// original omits Settings.Enabled entirely. Never return it as a target.
// Both outputs are private in-memory review data. Do not log either XML.
function planWveTask(xml, release) {
  if (release !== successor) throw Error('Unsupported WVE candidate')
  const inputDigest = typeof xml === 'string' ? sha(xml) : null
  if (inputDigest !== WVE_047.xml_sha256 && inputDigest !== WVE_DISABLED.rollback_xml_sha256)
    throw Error('Unknown or changed WVE task XML')
  const oldLimit = '<ExecutionTimeLimit>PT55S</ExecutionTimeLimit>'
  const disable = '<Enabled>false</Enabled>\r\n    '
  const oldPath = '\\releases\\0.4.7\\low-token\\'
  const newPath = '\\releases\\' + successor + '\\low-token\\'
  const newLimit = '<ExecutionTimeLimit>PT6M30S</ExecutionTimeLimit>'
  const rollback = inputDigest === WVE_DISABLED.rollback_xml_sha256
    ? xml : xml.replace(oldLimit, disable + oldLimit)
  const candidate = rollback.replaceAll(oldPath, newPath).replace(oldLimit, newLimit)
  if (sha(rollback) !== WVE_DISABLED.rollback_xml_sha256 ||
      sha(candidate) !== WVE_DISABLED.candidate_xml_sha256 ||
      candidate.replaceAll(newPath, oldPath).replace(newLimit, oldLimit) !== rollback ||
      !rollback.includes(disable + oldLimit) || !candidate.includes(disable + newLimit))
    throw Error('Unexpected disabled transition')
  return Object.freeze({
    ...WVE_DISABLED, candidate_xml: candidate, rollback_xml: rollback,
    enabled: false, approved: false, authority: 'None'
  })
}

// Both JSON summaries name machine, release, candidate, candidate_sha256
// (sorted payload inventory) and candidate_manager_bundle_sha256 (the six-file
// Get-LtManagerBundleHash). Observed must also independently supply all source
// and disabled target evidence. No defaulting a missing observation to a pin.
function compareWveUpgrade(review, observed) {
  const blockers = []
  const scope = { machine: WVE_047.machine, release: WVE_047.release, candidate: successor }
  const validDigest = value => typeof value === 'string' && /^[0-9a-f]{64}$/i.test(value) &&
    !/^0+$/.test(value)
  const check = (label, input, pins) => {
    if (!input || typeof input !== 'object' || Array.isArray(input)) {
      blockers.push('Unknown/' + label)
      return
    }
    for (const [key, expected] of Object.entries(pins)) {
      const value = Object.getOwnPropertyDescriptor(input, key)?.value
      const field = label + '/' + key
      if (value == null || value === '') blockers.push('Unknown/' + field)
      else if (key.endsWith('_sha256')) {
        if (!validDigest(value)) blockers.push('Invalid/' + field)
        else if (expected && value.toUpperCase() !== expected) blockers.push('Drift/' + field)
      } else if (key === 'cli_signer') {
        if (typeof value !== 'string' || value.toUpperCase() !== expected) blockers.push('Drift/' + field)
      } else if (value !== expected) blockers.push('Drift/' + field)
    }
    if (Object.keys(input).some(key => !Object.hasOwn(pins, key)))
      blockers.push('UnexpectedFields/' + label)
  }
  const digests = { candidate_sha256: null, candidate_manager_bundle_sha256: null }
  check('review', review, { ...scope, ...digests })
  for (const name of Object.keys(digests)) {
    const value = Object.getOwnPropertyDescriptor(review ?? {}, name)?.value
    if (validDigest(value)) digests[name] = value.toUpperCase()
  }
  if (digests.candidate_sha256 === WVE_047.inventory_sha256 ||
      digests.candidate_manager_bundle_sha256 === WVE_047.manager_pin_sha256 ||
      (digests.candidate_sha256 && digests.candidate_sha256 === digests.candidate_manager_bundle_sha256))
    blockers.push('Invalid/review/predecessorOrSharedDigest')
  // The only acceptable pause changes Settings.Enabled alone. Verify the COM
  // flag against that exact XML and continue to require zero running instances.
  const paused = Object.getOwnPropertyDescriptor(observed ?? {}, 'enabled')?.value === false
  const source = paused
    ? { ...WVE_047, enabled: false, xml_sha256: WVE_DISABLED.rollback_xml_sha256 }
    : WVE_047
  check('observed', observed, { ...source, ...WVE_DISABLED, ...scope, ...digests })

  // No operational action follows a comparison. The inactive rollback can
  // recover the task definition only. Its manager and CLI cannot be trusted.
  const target = (release, xml_sha256, execution_seconds) => ({
    release, enabled: false, xml_sha256, execution_seconds, descriptor_sha256: WVE_047.descriptor_sha256
  })
  return {
    status: blockers.length ? 'Blocked' : 'Compared', blockers,
    freshReviewRequired: blockers.length > 0, approved: false, authority: 'None',
    operational_blockers: [...(paused && !blockers.length ? [] : ['SourceMustBeDisabledAndRechecked']), 'PredecessorCliMissing',
      'PredecessorManagerMismatch', 'CandidateUnbound', 'SeparateOwnerApprovalRequired'],
    plan: blockers.length ? null : {
      machine: WVE_047.machine, task: WVE_047.task, owner: WVE_047.owner,
      generation: WVE_047.generation, destination_task_id: WVE_047.destination_task_id,
      preserve_holds: true, preserve_journal: true, preserve_markers: true,
      candidate: { ...target(successor, WVE_DISABLED.candidate_xml_sha256, 390), ...digests,
        manager: 'manager-bundle/Manage-ProjectRoomMessage.ps1' },
      rollback: { ...target(WVE_047.release, WVE_DISABLED.rollback_xml_sha256, 55),
        service_restored: false }
    }
  }
}

module.exports = { WVE_047, WVE_DISABLED, planWveTask, compareWveUpgrade }
