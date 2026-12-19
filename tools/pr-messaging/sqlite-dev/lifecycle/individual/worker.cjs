'use strict'
const assert = require('node:assert/strict')
const {setTimeout: delay} = require('node:timers/promises')
const {peer} = require('../../demo.cjs')
const {dispatch, collect, workspace} = require('../../worker.cjs')

// One simulated notification at most per tick. A collector can restart independently.
function individual(db) {
  const sender = peer(), collector = peer()
  const rpc = q => db.request(sender, q)
  const read = q => db.request(collector, q)
  async function tick(notify) {
    assert.equal(typeof notify, 'function')
    const open = read({op:'OpenAttempts'})
    assert.equal(open.code, 'Open')
    const accepted = [], waiting = []
    for (const id of open.ids) {
      try {
        workspace(db.dir,id).read('ack')
      } catch (error) {
        if (error.code !== 'ENOENT') throw error
        // A missing acknowledgment is never evidence of non-delivery.
        waiting.push(id)
        continue
      }
      accepted.push(await collect(db.dir, id, read))
    }
    const sent = await dispatch(db.dir, rpc, notify)
    return {accepted, waiting, sent}
  }
  async function run({notify, signal, intervalMs=1000, observe=()=>{}}) {
    assert(signal instanceof AbortSignal)
    assert(Number.isSafeInteger(intervalMs) && intervalMs > 0 && intervalMs <= 60000)
    while (!signal.aborted) {
      // Finish an in-flight submission report even if a stop has been requested.
      const result = await tick(notify)
      await observe(result)
      if (signal.aborted) break
      try {
        await delay(intervalMs, undefined, {signal})
      } catch (error) {
        if (!signal.aborted || error.name !== 'AbortError') throw error
      }
    }
  }
  return {tick, run}
}
module.exports = {individual}
