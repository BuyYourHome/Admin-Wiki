'use strict'
// Build only the isolated, simulated lifecycle variant. Never edit the OA34 inputs.
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')
const assert = require('node:assert/strict')
const {createHash} = require('node:crypto')

function prepare() {
  const bytes = fs.readFileSync(path.join(__dirname, '../authority.cjs'))
  assert.equal(createHash('sha256').update(bytes).digest('hex'),
    '37fa5a00fa6ade1286992d0de2a30927cc0990b0da41765571c17edab837baa3')
  let code = bytes.toString()
  function replace(original, replacement) {
    assert.equal(code.split(original).length, 2, original)
    code = code.replace(original, () => replacement)
  }
  // Both reservation and authorization call eligible inside BEGIN IMMEDIATE.
  // An accepted return has no work lifecycle and must not block later returns.
  replace('function eligible(m) {', `function eligible(m) {
    if(one(\`SELECT 1 FROM messages m0
        WHERE m0.dest=? AND m0.state IN ('Accepted','Processing')
        AND NOT EXISTS (SELECT 1 FROM outcomes WHERE reply=m0.id)\`,m.dest)) return false`)
  replace('    audit()\n  } catch(e) { db.close(); throw e }',
    "    db.exec('BEGIN'); audit(); db.exec('COMMIT')\n  } catch(e) { db.close(); throw e }")
  // Separate this protocol from ordinary lifecycle fixtures, including on restart.
  replace("const marker = path.join(dir,'fixture.id')", "const marker = path.join(dir,'individual-v1.id')")
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'individual-code-'))
  const target = path.join(root, 'lifecycle')
  fs.mkdirSync(target)
  for (const file of ['schema.sql','policy.json','lifecycle/registry.json','lifecycle/lifecycle.sql']) {
    fs.copyFileSync(path.join(__dirname, '../..', file), path.join(root, file), fs.constants.COPYFILE_EXCL)
  }
  const entry = path.join(target, 'authority.cjs')
  fs.writeFileSync(entry, code, {flag:'wx'})
  return require(entry)
}
module.exports = {prepare}
