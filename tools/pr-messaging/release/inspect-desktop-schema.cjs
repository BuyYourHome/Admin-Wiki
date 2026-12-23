'use strict'
// Offline only. Compare the exported client request shapes to DesktopProxy.ps1.
// This cannot establish response fields, a live endpoint, or permission to use it.
const fs = require('node:fs')
const path = require('node:path')
const id = '1'.repeat(32)
const threadId = '11111111-2222-4333-8444-555555555555'
const turns = { threadId, sortDirection: 'asc', itemsView: 'notLoaded', limit: 100 }
const samples = {
  initialize: [{ clientInfo: { name: 'byh_dispatcher', version: '0.4.17' }, capabilities: { experimentalApi: true } }],
  initialized: [{}],
  'server/diagnostics': [{}],
  'thread/list': [{ archived: false, includedThreadIds: [threadId], projectId: '22222222-2222-4333-8444-555555555555', limit: 2 }],
  'thread/read': [{ threadId, includeTurns: false }],
  'thread/turns/list': [{ ...turns, cursor: null }, { ...turns, cursor: 'next' }],
  'thread/queue/list': [{ threadId, limit: 1 }]
}
const record = value => value && typeof value === 'object' && !Array.isArray(value)
const ok = 'RequestShapeSupported'
const unknown = 'Unknown'
const incompatible = 'Incompatible'
const missing = 'Missing'

// Follow only local pointers. A missing definition or unfamiliar constraint
// is unknown. Never load a schema-selected file, URL or regular expression.
function resolve(root, node) {
  const seen = new Set()
  while (record(node) && Object.hasOwn(node, '$ref')) {
    if (seen.has(node) || !node.$ref.startsWith('#/') ||
        Object.keys(node).some(k => !['$ref','title','description'].includes(k))) throw Error()
    seen.add(node)
    node = node.$ref.slice(2).split('/').reduce((obj, token) => {
      const key = token.replaceAll('~1','/').replaceAll('~0','~')
      if (!record(obj) || !Object.hasOwn(obj, key)) throw Error()
      return obj[key]
    }, root)
  }
  if (!record(node)) throw Error()
  return node
}

// Deliberately limited to the subset emitted for these Codex request types.
const known = new Set(['$schema','title','description','default','deprecated','properties','required',
  'additionalProperties','type','const','enum','format','minimum','maximum','minLength','maxLength',
  'items','minItems','maxItems','anyOf','oneOf','allOf'])
function check(root, schema, value, field, depth = 0) {
  if (depth > 16) return [unknown, field]
  const node = resolve(root, schema)
  if (Object.keys(node).some(k => !known.has(k))) return [unknown, field]
  const alternatives = ['anyOf','oneOf','allOf'].filter(k => Object.hasOwn(node,k))
  if (alternatives.length) {
    const key = alternatives[0]
    if (alternatives.length > 1 || !Array.isArray(node[key]) || !node[key].length ||
        Object.keys(node).some(k => ![key,'description','title','default'].includes(k))) return [unknown, field]
    const choices = node[key].map(n => check(root, n, value, field, depth + 1))
    if (choices.some(([s]) => s === unknown)) return [unknown, field]
    const passing = choices.filter(([s]) => s === ok).length
    if (key === 'allOf') return choices.find(([s]) => s !== ok) || [ok]
    if (key === 'oneOf' && passing > 1) return [incompatible, field]
    return passing ? [ok] : choices.find(([,f]) => f !== field) || choices[0]
  }
  if (node.format && !['uint32','uint64','int32','int64','uuid'].includes(node.format)) return [unknown, field]
  if (('enum' in node && !Array.isArray(node.enum)) ||
      ('required' in node && !Array.isArray(node.required)) ||
      ('properties' in node && !record(node.properties))) return [unknown,field]
  const type = value === null ? 'null' : Array.isArray(value) ? 'array' : Number.isInteger(value) ? 'integer' : typeof value
  if (!node.type && !node.enum && !Object.hasOwn(node,'const')) return [unknown, field]
  if ((node.type && ![node.type].flat().includes(type)) ||
      (node.enum && !node.enum.includes(value)) || (Object.hasOwn(node,'const') && node.const !== value)) return [incompatible,field]
  if (type === 'object') {
    if ((node.required || []).some(k => !Object.hasOwn(value,k))) return [incompatible,field]
    for (const [k,v] of Object.entries(value)) {
      if (!Object.hasOwn(node.properties || {},k)) {
        // initialized has no parameters in the standard notification schema.
        if (field === 'initialized' && k === 'params' &&
            (!('additionalProperties' in node) || node.additionalProperties === true)) continue
        return [missing, field + '.' + k]
      }
      const result = check(root, node.properties[k], v, field + '.' + k, depth + 1)
      if (result[0] !== ok) return result
    }
  } else if (type === 'array') {
    if (value.length < node.minItems || value.length > node.maxItems) return [incompatible,field]
    for (const item of value) {
      const result = check(root, node.items, item, field + '[]', depth + 1)
      if (result[0] !== ok) return result
    }
  } else if ((type === 'integer' && (value < node.minimum || value > node.maximum)) ||
      (type === 'string' && (value.length < node.minLength || value.length > node.maxLength ||
        (node.format === 'uuid' && !/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/.test(value))))) return [incompatible,field]
  return [ok]
}

function assess(root, method, variants) {
  const notification = method === 'initialized'
  const name = notification ? 'ClientNotification' : 'ClientRequest'
  const union = resolve(root, root.title === name ? root : (root.definitions || root.$defs)?.[name])
  if (!Array.isArray(union.oneOf) || !union.oneOf.length ||
      Object.keys(union).some(k => !['$schema','title','description','oneOf','definitions','$defs'].includes(k))) return [unknown]
  const matches = []
  for (const raw of union.oneOf) {
    const branch = resolve(root,raw)
    const selector = resolve(root,branch.properties?.method)
    const label = selector.const ?? (selector.enum?.length === 1 ? selector.enum[0] : null)
    if (typeof label !== 'string' || !Array.isArray(branch.required) || !branch.required.includes('method')) return [unknown]
    if (label === method) matches.push(branch)
  }
  if (!matches.length) return [missing,method]
  if (matches.length !== 1) return [unknown]
  for (const params of variants) {
    const sample = notification ? { method, params } : { id, method, params }
    const result = check(root, matches[0], sample, method)
    if (result[0] !== ok) return result
  }
  return [ok]
}

function load(input) {
  const full = path.resolve(input)
  if (/^[\\/]{2}/.test(full)) throw Error()
  let current = path.parse(full).root
  for (const part of full.slice(current.length).split(path.sep)) {
    current = path.join(current,part)
    if (fs.lstatSync(current).isSymbolicLink()) throw Error()
  }
  const read = file => {
    const stat = fs.lstatSync(file)
    if (!stat.isFile() || stat.size > 32 * 1024 * 1024) throw Error()
    return JSON.parse(new TextDecoder('utf-8', {fatal:true}).decode(fs.readFileSync(file)))
  }
  if (!fs.lstatSync(full).isDirectory()) return [read(full)]
  const bundle = path.join(full,'codex_app_server_protocol.schemas.json')
  if (fs.existsSync(bundle)) return [read(bundle)]
  return ['ClientRequest.json','ClientNotification.json'].map(n => {
    const file = path.join(full,n)
    return fs.existsSync(file) ? read(file) : null
  })
}

function inspect(input) {
  let request, notification
  try { [request,notification = request] = load(input) } catch { /* Unknown input */ }
  const methods = Object.entries(samples).map(([method, variants]) => {
    try {
      const [status,field] = assess(method === 'initialized' ? notification : request, method, variants)
      return {method,status,field}
    } catch { return {method,status:unknown} }
  })
  const status = [missing,incompatible,unknown].find(s => methods.some(m => m.status === s)) || ok
  return { scope:'OfflineClientRequestsOnly', status, methods, approved:false, response_verified:false,
    same_session_verified:false, readiness_verified:false, authority:'None' }
}

if (require.main === module) {
  const report = inspect(process.argv.length === 3 ? process.argv[2] : undefined)
  console.log(JSON.stringify(report))
  if (report.status !== ok) process.exitCode = 1
}
module.exports = { inspect }
