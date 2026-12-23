'use strict'

// This comparison runs in a separate local process. Never emit raw arguments,
// decoded host data or exception details from the private pipe.
const { createHash } = require('node:crypto')
const { planWveTask, compareWveUpgrade } = require('./wve-upgrade.cjs')
const { compareUpgrade, OFFICEASSIST_0416 } = require('./upgrade.cjs')
const { reviewConfiguration } = require('./profile.cjs')
const sha = bytes => createHash('sha256').update(bytes).digest('hex').toUpperCase()

function planOfficeTask(xml, release) {
  if (release !== '0.4.17-review' || sha(xml) !== OFFICEASSIST_0416.xml_sha256)
    throw Error('Unexpected OfficeAssist task')
  const from = '\\releases\\0.4.16\\low-token\\'
  const to = '\\releases\\' + release + '\\low-token\\'
  const candidate = xml.replaceAll(from, to)
  if (candidate.replaceAll(to, from) !== xml || !xml.includes('<Enabled>false</Enabled>') ||
      !xml.includes('<ExecutionTimeLimit>PT6M30S</ExecutionTimeLimit>') ||
      sha(candidate) !== '72579F11AD5A415573E0C73D3B39D4AC2840CBB236C3E8221C8837A64B8DD84D')
    throw Error('Unexpected disabled OfficeAssist transition')
  return { candidate_xml: candidate, rollback_xml: xml }
}

function inspect(input) {
  const { observed, xml_base64, config_base64 } = input
  const review = require('./review.json')[observed.machine]
  const xml = Buffer.from(xml_base64, 'base64')
  const config = Buffer.from(config_base64, 'base64')
  if (sha(xml) !== observed.xml_sha256 || sha(config) !== observed.config_sha256)
    throw Error('EvidenceMismatch')
  const candidate = reviewConfiguration(observed.machine, config)
  const office = candidate.machine === OFFICEASSIST_0416.machine
  const plan = (office ? planOfficeTask : planWveTask)(xml.toString('utf8'), candidate.candidate)
  const observedPlan = {
    ...observed,
    candidate: candidate.candidate,
    candidate_sha256: candidate.candidate_sha256,
    candidate_enabled: !plan.candidate_xml.includes('<Enabled>false</Enabled>'),
    rollback_enabled: !plan.rollback_xml.includes('<Enabled>false</Enabled>'),
    rollback_xml_sha256: sha(plan.rollback_xml)
  }
  const result = office ? compareUpgrade(review, {
    ...observedPlan, candidate_holds_sha256: candidate.hold_register_sha256,
    rollback_release: observed.release, rollback_descriptor_sha256: observed.descriptor_sha256,
    rollback_holds_sha256: observed.holds_sha256
  }) : compareWveUpgrade(review, {
    ...observedPlan, candidate_manager_bundle_sha256: candidate.manager_bundle_sha256,
    candidate_xml_sha256: sha(plan.candidate_xml)
  })
  return {
    machine: candidate.machine, status: result.status, blockers: result.blockers,
    operational_blockers: office ? ['CandidateUnbound','BothHoldsPreserved','SeparateOwnerApprovalRequired'] : result.operational_blockers,
    approved: false, authority: 'None', service_restored: false,
    ...(result.status !== 'Compared' ? {} : {
      source: candidate.predecessor, source_enabled: observed.enabled,
      configuration_sha256: candidate.config_sha256, candidate_sha256: candidate.candidate_sha256,
      local_queue_preview: candidate.local_queue_preview,
      candidate_manager_bundle_sha256: candidate.manager_bundle_sha256,
      release: candidate.candidate, execution_seconds: candidate.task_seconds,
      enabled: observedPlan.candidate_enabled, xml_sha256: sha(plan.candidate_xml),
      rollback_xml_sha256: observedPlan.rollback_xml_sha256, rollback_enabled: observedPlan.rollback_enabled,
      worker_seconds: candidate.worker_seconds, rooms: candidate.destinations,
      desktop_binding: candidate.desktop_binding
    })
  }
}

if (require.main === module) {
  try {
    const raw = require('node:fs').readFileSync(0, 'utf8')
    if (raw.length > 65536) throw Error('Oversize')
    const result = inspect(JSON.parse(raw))
    console.log(JSON.stringify(result))
    if (result.status !== 'Compared') process.exitCode = 1
  } catch {
    console.log(JSON.stringify({ status: 'Blocked', approved: false, blockers: ['UnverifiedInput'] }))
    process.exitCode = 1
  }
}
module.exports = { inspect, planOfficeTask }
