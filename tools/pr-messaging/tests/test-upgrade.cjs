'use strict'
const assert = require('node:assert/strict')
const { createHash } = require('node:crypto')
const { compareUpgrade, OFFICEASSIST_0416: base } = require('../release/upgrade.cjs')

// Synthetic inventory, not a reviewed payload. No machine or queue reads.
const sha = s => createHash('sha256').update(s).digest('hex')
const review = Object.freeze({
  machine: 'OFFICEASSIST', release: '0.4.16', candidate: '0.4.17-review',
  candidate_sha256: sha(sha('fixture') + '  fixture.in\n')
})
const local = Object.freeze({
  ...base, ...review, candidate_enabled: false, candidate_holds_sha256: base.holds_sha256,
  rollback_release: '0.4.16', rollback_enabled: false, rollback_xml_sha256: base.xml_sha256,
  rollback_descriptor_sha256: base.descriptor_sha256, rollback_holds_sha256: base.holds_sha256
})
const match = {
  status: 'Compared', blockers: [], freshReviewRequired: false, approved: false, authority: 'None'
}
assert.deepEqual(compareUpgrade(review, local), match)
assert.deepEqual(compareUpgrade(review, {
  ...local, xml_sha256: local.xml_sha256.toLowerCase(), candidate_sha256: review.candidate_sha256.toUpperCase()
}), match)
function blocked(reference, observed, reason) {
  const result = compareUpgrade(reference, observed)
  assert.equal(result.status, 'Blocked', reason)
  assert.equal(result.approved, false)
  assert.equal(result.authority, 'None')
  assert.equal(result.freshReviewRequired, true)
  assert.ok(result.blockers.includes(reason), JSON.stringify(result))
}
blocked(undefined, local, 'Unknown/review')
blocked(review, null, 'Unknown/observed')
for (const [label, data] of Object.entries({review, observed: local})) {
  const reject = (evidence, expected) => label === 'review'
    ? blocked(evidence, local, expected) : blocked(review, evidence, expected)
  for (const [field, value] of Object.entries(data)) {
    const missing = { ...data }
    delete missing[field]
    reject(missing, 'Unknown/' + label + '/' + field)
    reject({ ...data, [field]: null }, 'Unknown/' + label + '/' + field)
    if (field.endsWith('_sha256')) assert.match(value, /^[a-f0-9]{64}$/i, field)
    const changed = field.endsWith('_sha256') ? sha('different') :
      typeof value === 'boolean' ? !value : typeof value === 'number' ? value + 1 : 'different'
    if (field !== 'candidate_sha256' || label === 'observed')
      reject({ ...data, [field]: changed }, 'Drift/' + label + '/' + field)
  }
  reject({ ...data, approved: true }, 'UnexpectedFields/' + label)
}
for (const machine of ['WES-VIDEOEDITOR', 'WS']) {
  blocked({ ...review, machine }, { ...local, machine }, 'Drift/review/machine')
}
for (const candidate_sha256 of ['0'.repeat(64), base.payload_sha256, 'f', [], 42]) {
  blocked({ ...review, candidate_sha256 }, { ...local, candidate_sha256 }, 'Invalid/review/candidate_sha256')
}
blocked(review, { ...local, rollback_enabled: 'false' }, 'Drift/observed/rollback_enabled')
blocked(review, { ...local, rollback_release: '0.4.15' }, 'Drift/observed/rollback_release')
blocked(review, Object.create(local), 'Unknown/observed/machine')
console.log('PASS offline upgrade comparison, unknown evidence, drift, disabled rollback and holds. No authority.')
