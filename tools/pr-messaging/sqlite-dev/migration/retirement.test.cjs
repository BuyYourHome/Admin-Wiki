'use strict'
// Closed synthetic rehearsal only. No production reader, worker or delivery adapter.
const test = require('node:test')
const assert = require('node:assert/strict')
const { DatabaseSync } = require('node:sqlite')
const { fixture, sha } = require('./fixture.cjs')
const { inspect } = require('./stage.cjs')
const fs = require('node:fs'), os = require('node:os'), path = require('node:path')
const inventory = fixture()
const pin = '9bd2bb47fbe8ecc59b2c3fe3c663d8ce2158c7cc40486712732058db28bdf9c8'
assert.equal(sha(JSON.stringify(inventory)), pin)
const records = inventory.rows.map(x => JSON.parse(x.raw))
const held = inventory.holds.find(h => h.message_id === 'fixture-m26')
const target = records.find(r => r.message_id === held.message_id)
assert.equal(held.disposition, 'unknown')
assert.equal(held.phase, 'planned')
assert.equal(held.marker, false)
assert.equal(target.state, 'Queued')
assert.equal(target.attempt_count, 0)
assert.deepEqual(target.attempts, [])
assert.equal(target.receipt, null)
assert.equal(target.result, null)
assert.deepEqual(inspect(target).problems, [])
const evidence = { inventory, journal: { ...held, started: null, completed: null,
  submission: null, error: 'ManagerTimeoutUncertain', operation: 'ConditionalClaim' } }
const original = JSON.stringify(evidence)
const decision = JSON.stringify({ action: 'quarantine-only', approval: 'simulation-only',
  evidenceDigest: sha(original), hold: held, outcome: 'unknown' })

function open(file) {
  const db = new DatabaseSync(file)
  db.exec('PRAGMA synchronous=FULL; PRAGMA trusted_schema=OFF')
  return db
}
function setup(t) {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'prmsg-retire-'))
  const file = path.join(dir, 'simulation.db')
  const ctx = { db: open(file), restart() { this.db.close(); this.db = open(file) } }
  t.after(() => {
    ctx.db.close()
    fs.unlinkSync(file)
    fs.rmdirSync(dir)
  })
  ctx.db.exec(`
    CREATE TABLE evidence (id INTEGER PRIMARY KEY CHECK(id=1), body TEXT NOT NULL) STRICT;
    CREATE TABLE decisions (id INTEGER PRIMARY KEY CHECK(id=1), body TEXT NOT NULL) STRICT;
    CREATE TABLE reservations (id TEXT PRIMARY KEY, task TEXT UNIQUE NOT NULL) STRICT;
    CREATE TRIGGER immutable BEFORE UPDATE ON decisions BEGIN SELECT RAISE(ABORT,'immutable'); END;
    CREATE TRIGGER retained BEFORE DELETE ON decisions BEGIN SELECT RAISE(ABORT,'retained'); END;
  `)
  ctx.db.prepare('INSERT INTO evidence VALUES(1,?)').run(original)
  return ctx
}
function transaction(db, fn) {
  db.exec('BEGIN IMMEDIATE')
  try {
    const snapshot = db.prepare('SELECT body FROM evidence').all()
    assert.ok(snapshot.length === 1 && snapshot[0].body === original, 'Evidence changed')
    const row = db.prepare('SELECT body FROM decisions').get()
    if (row) assert.ok(row.body === decision, 'Decision changed')
    const result = fn(Boolean(row))
    db.exec('COMMIT')
    return result
  } catch (error) {
    db.exec('ROLLBACK')
    throw error
  }
}
function retire(db, proposal, interrupt = false) {
  return transaction(db, exists => {
    assert.ok(proposal === decision, 'Wrong simulation authority or binding')
    if (exists) return 'Already quarantined'
    db.prepare('INSERT INTO decisions VALUES(1,?)').run(proposal)
    if (interrupt) throw Error('Interrupted')
    return 'Quarantined'
  })
}
function reserve(db, id) {
  return transaction(db, retired => {
    const r = records.find(x => x.message_id === id)
    if (!r) return 'Unknown'
    const d = r.destination
    for (const h of inventory.holds) {
      if (r.message_id === h.message_id || r.dispatch_id === h.dispatch_id ||
          r.payload_hash === h.payload_hash || r.parent_message_id === h.message_id ||
          r.attempts.some(a => a.attempt_id === h.attempt_id)) return 'Held record'
      if (d.task_id === h.task_id || d.project_room === h.project_room) {
        if (!retired || h !== held) return 'Held destination'
      }
    }
    // Only the two reviewed synthetic controls may enter the reservation table.
    if (!['fixture-m20','fixture-m27'].includes(id) || r.state !== 'Queued' || r.message_type !== 'request' ||
        r.dispatch_id !== id || r.parent_message_id || r.attempt_count || r.attempts.length ||
        r.receipt || r.result || inspect(r).problems.length) return 'Review'
    assert.deepEqual(d, target.destination)
    if (db.prepare('SELECT 1 FROM reservations WHERE id=?').get(id)) return 'Duplicate'
    return db.prepare('INSERT INTO reservations VALUES(?,?) ON CONFLICT DO NOTHING')
      .run(id, d.task_id).changes ? 'Reserved' : 'Busy'
  })
}

test('one unrelated request, no replay, second destination remains blocked after reopen', t => {
  const ctx = setup(t)
  assert.equal(reserve(ctx.db, 'fixture-m20'), 'Held destination')
  assert.equal(retire(ctx.db, decision), 'Quarantined')
  ctx.restart()
  const db = ctx.db
  assert.equal(retire(db, decision), 'Already quarantined')
  assert.equal(reserve(db, 'fixture-m26'), 'Held record')
  assert.equal(reserve(db, 'fixture-m3'), 'Held record')
  assert.equal(reserve(db, 'fixture-m123'), 'Held destination')
  assert.equal(reserve(db, 'fixture-m29'), 'Review')
  assert.equal(reserve(db, 'fixture-m20'), 'Reserved')
  assert.equal(reserve(db, 'fixture-m27'), 'Busy')
  ctx.restart()
  assert.equal(reserve(ctx.db, 'fixture-m20'), 'Duplicate')
  assert.equal(ctx.db.prepare('SELECT count(*) n FROM reservations').get().n, 1)
  assert.ok(ctx.db.prepare('SELECT body FROM evidence').get().body === original)
  assert.throws(() => ctx.db.exec('DELETE FROM decisions'), /retained/)
  assert.throws(() => ctx.db.exec("UPDATE decisions SET body='x'"), /immutable/)
})
test('either reviewed request can go first, all other fixture records remain excluded', t => {
  const { db } = setup(t)
  retire(db, decision)
  for (const r of records) {
    if (!['fixture-m20','fixture-m27'].includes(r.message_id))
      assert.notEqual(reserve(db, r.message_id), 'Reserved')
  }
  assert.equal(reserve(db, 'fixture-m27'), 'Reserved')
  assert.equal(reserve(db, 'fixture-m20'), 'Busy')
})
test('wrong approval, different hold and interrupted write leave both destinations blocked', t => {
  const { db } = setup(t)
  for (const proposal of ['', decision.replace('simulation-only','other'),
    JSON.stringify({ ...JSON.parse(decision), hold: inventory.holds[0] })])
    assert.throws(() => retire(db, proposal), /Wrong simulation/)
  assert.throws(() => retire(db, decision, true), /Interrupted/)
  assert.equal(reserve(db, 'fixture-m20'), 'Held destination')
  assert.equal(reserve(db, 'fixture-m123'), 'Held destination')
})
for (const [label, change] of Object.entries({
  marker: e => { e.journal.marker = true },
  submission: e => { e.journal.submission = 'pending' },
  identity: e => { e.journal.task_id = 'other' },
  generation: e => { e.journal.generation = 'other' },
  register: e => { e.inventory.holds.pop() },
  claim: e => { e.inventory.rows.find(x => JSON.parse(x.raw).message_id === held.message_id).raw =
    JSON.stringify({ ...target, attempt_count: 1 }) }
})) test(label + ' drift blocks decision and later reservation', t => {
  const { db } = setup(t)
  const changed = JSON.parse(original)
  change(changed)
  const update = db.prepare('UPDATE evidence SET body=?')
  update.run(JSON.stringify(changed))
  assert.throws(() => retire(db, decision), /Evidence changed/)
  update.run(original)
  retire(db, decision)
  update.run(JSON.stringify(changed))
  assert.throws(() => reserve(db, 'fixture-m20'), /Evidence changed/)
  assert.equal(db.prepare('SELECT count(*) n FROM reservations').get().n, 0)
})
