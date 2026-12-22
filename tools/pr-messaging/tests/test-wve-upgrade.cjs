'use strict'
const assert = require('node:assert/strict')
const { createHash } = require('node:crypto')
const { WVE_047, WVE_DISABLED, planWveTask, compareWveUpgrade } = require('../release/wve-upgrade.cjs')
const sha = text => createHash('sha256').update(text).digest('hex')

// Fixtures for comparison only. No host calls, stored scheduler XML or SID.
const review = Object.freeze({
  machine: 'WES-VIDEOEDITOR', release: '0.4.7', candidate: '0.4.17-review',
  candidate_sha256: sha('fixture inventory'), candidate_manager_bundle_sha256: sha('fixture manager')
})
const observed = Object.freeze({ ...review, ...WVE_047, ...WVE_DISABLED })
const result = compareWveUpgrade(review, observed)
assert.equal(result.status, 'Compared')
assert.deepEqual(result.blockers, [])
assert.equal(result.authority, 'None')
assert.equal(result.approved, false)
assert.ok(result.operational_blockers.includes('SourceMustBeDisabledAndRechecked'))
const { candidate, rollback } = result.plan
assert.equal(observed.enabled, true)
assert.equal(candidate.enabled, false)
assert.equal(rollback.enabled, false)
assert.equal(rollback.service_restored, false)
assert.equal(result.plan.preserve_holds, true)
assert.equal(result.plan.preserve_journal, true)
assert.equal(result.plan.preserve_markers, true)
assert.equal(candidate.manager, 'manager-bundle/Manage-ProjectRoomMessage.ps1')
assert.equal(candidate.execution_seconds, 390)
assert.equal(rollback.execution_seconds, 55)
assert.equal(candidate.descriptor_sha256, rollback.descriptor_sha256)
assert.equal(new Set([candidate.xml_sha256, rollback.xml_sha256, observed.xml_sha256]).size, 3)
assert.equal(rollback.release, '0.4.7')
assert.equal(candidate.release, '0.4.17-review')

function blocked(ref, local, reason) {
  const r = compareWveUpgrade(ref, local)
  assert.equal(r.status, 'Blocked', reason)
  assert.equal(r.authority, 'None')
  assert.equal(r.approved, false)
  assert.equal(r.freshReviewRequired, true)
  assert.equal(r.plan, null)
  assert.ok(r.blockers.includes(reason), JSON.stringify(r.blockers))
}
for (const target of ['candidate', 'rollback']) {
  const flag = target + '_enabled'
  const pin = target + '_xml_sha256'
  blocked(review, { ...observed, [flag]: observed.enabled }, 'Drift/observed/' + flag)
  blocked(review, { ...observed, [flag]: 'false' }, 'Drift/observed/' + flag)
  blocked(review, { ...observed, [pin]: observed.xml_sha256 }, 'Drift/observed/' + pin)
}
for (const key of Object.keys(observed)) {
  const missing = { ...observed }
  delete missing[key]
  blocked(review, missing, 'Unknown/observed/' + key)
  if (key.endsWith('_sha256')) {
    assert.match(observed[key], /^[a-f0-9]{64}$/i)
    blocked(review, { ...observed, [key]: sha('wrong') }, 'Drift/observed/' + key)
  }
}
blocked(undefined, observed, 'Unknown/review')
blocked(review, undefined, 'Unknown/observed')
blocked({ ...review, machine: 'OFFICEASSIST' }, observed, 'Drift/review/machine')
blocked(review, { ...observed, instances: 1 }, 'Drift/observed/instances')
const paused = { ...observed, enabled: false, xml_sha256: rollback.xml_sha256 }
const pausedReview = compareWveUpgrade(review, paused)
assert.equal(pausedReview.status, 'Compared')
assert.deepEqual(pausedReview.plan, result.plan)
assert.equal(pausedReview.approved, false)
assert.deepEqual(pausedReview.operational_blockers, result.operational_blockers.slice(1))
blocked(review, { ...observed, enabled: false }, 'Drift/observed/xml_sha256')
blocked(review, { ...paused, enabled: true }, 'Drift/observed/xml_sha256')
blocked(review, { ...paused, instances: 1 }, 'Drift/observed/instances')
blocked(review, { ...paused, xml_sha256: candidate.xml_sha256 }, 'Drift/observed/xml_sha256')
blocked(review, { ...observed, release: '0.4.16' }, 'Drift/observed/release')
blocked(review, { ...observed, approved: true }, 'UnexpectedFields/observed')
blocked({ ...review, candidate_manager_bundle_sha256: observed.manager_pin_sha256 },
  observed, 'Invalid/review/predecessorOrSharedDigest')
assert.throws(() => planWveTask('<Task/>', review.candidate), /changed WVE task/)
assert.throws(() => planWveTask('<Task/>', '0.4.7'), /Unsupported WVE candidate/)
console.log('PASS WVE offline comparison. Enabled source cannot be reused as upgrade or rollback.')
