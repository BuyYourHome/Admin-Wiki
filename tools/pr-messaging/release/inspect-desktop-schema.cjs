'use strict'
// Offline comparison only. A declaration cannot prove what a running server
// actually returns, its identity, or permission to connect to it.
const fs = require('node:fs')
const path = require('node:path')
const id = '1'.repeat(32)
const threadId = '11111111-2222-4333-8444-555555555555'
const studioProjectId = 'local-179b46f1e14235c8cabe83ed20bc4ece'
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

function requests([request, notification = request], studio = false) {
  const methods = Object.entries(samples).map(([method, variants]) => {
    try {
      if (studio && method === 'thread/list') variants = variants.map(v => ({...v,projectId:studioProjectId}))
      const [status,field] = assess(method === 'initialized' ? notification : request, method, variants)
      return {method,status,field}
    } catch { return {method,status:unknown} }
  })
  const status = [missing,incompatible,unknown].find(s => methods.some(m => m.status === s)) || ok
  return { scope:'OfflineClientRequestsOnly', status, methods, approved:false, response_verified:false,
    same_session_verified:false, readiness_verified:false, authority:'None' }
}

function inspect(input) {
  try { return requests(load(input)) } catch { return requests([]) }
}

// Only project the fields used by DesktopBinding, DesktopMetadata and
// RecipientObserver. The queue probe uses the length and cursor, never a body.
const room = {
  id:[threadId], cwd:['C:\\Workspace'], projectId:[threadId],
  status:[{type:'idle'}, {type:'notLoaded'}]
}
const page = { nextCursor:[null,'next'] }
const responses = {
  InitializeResponse: { platformFamily:['windows'], platformOs:['windows'], codexHome:['C:\\Profile'] },
  ServerDiagnosticsResponse: { 'process.id':[123] },
  ThreadListResponse: { ...page, ...prefix('data[].',{...room,sessionId:[threadId]}) },
  ThreadReadResponse: prefix('thread.',room),
  ThreadTurnsListResponse: { ...page, ...prefix('data[].',{
    id:[threadId], status:['completed','failed','interrupted'], completedAt:[123],
    itemsView:['notLoaded'], items:[[]]
  }) },
  ThreadQueueListResponse: { ...page, data:[[]] }
}
function prefix(key, fields) {
  return Object.fromEntries(Object.entries(fields).map(([name,value]) => [key + name,value]))
}
const containerKeys = new Set(['$schema','title','description','type','properties','required',
  'additionalProperties','items','minItems','maxItems','default'])
function response(root, name, fields, studio) {
  const definitions = root.definitions || root.$defs
  const parent = name === 'InitializeResponse' ? definitions : definitions?.v2
  if (!record(parent)) return {name,status:unknown}
  if (!Object.hasOwn(parent,name)) return {name,status:missing}
  const optional = new Set()
  const nullable = new Set()
  for (const [path, values] of Object.entries(fields)) {
    const field = name + '.' + path
    try {
      let node = resolve(root,parent[name])
      let current = ''
      for (const part of path.split('.')) {
        const many = part.endsWith('[]')
        const key = many ? part.slice(0,-2) : part
        current += (current ? '.' : '') + part
        if (Object.keys(node).some(k=>!containerKeys.has(k)) || !record(node.properties) ||
            (node.required !== undefined && !Array.isArray(node.required))) return {name,status:unknown,field}
        if (node.type !== 'object') return {name,status:incompatible,field}
        if (!Object.hasOwn(node.properties,key)) return {name,status:missing,field}
        if (!node.required?.includes(key)) optional.add(current)
        node = resolve(root,node.properties[key])
        if (many) {
          if (Object.keys(node).some(k=>!containerKeys.has(k))) return {name,status:unknown,field}
          if (node.type !== 'array' || node.maxItems === 0) return {name,status:incompatible,field}
          node = resolve(root,node.items)
        }
      }
      const probes = studio && path.endsWith('.projectId') ? [studioProjectId] : values
      for (const sample of probes) {
        const [status] = check(root,node,sample,field)
        if (status !== ok) return {name,status,field}
      }
      if (check(root,node,null,field)[0] === ok) nullable.add(path)
    } catch { return {name,status:unknown,field} }
  }
  return {name,status:'FieldsDeclared',optional:[...optional],nullable:[...nullable]}
}

// --contract --studio <bundle> probes the exact WESSTUDIO project string.
// Thread, session and turn IDs retain their original UUID samples.
function inspectContract(input, {studio = false} = {}) {
  let schemas = []
  try { schemas = load(input) } catch { /* Unknown input */ }
  const report = requests(schemas,studio)
  if (studio) report.project_id = studioProjectId
  // Only the combined protocol bundle provides the response namespace.
  const replies = Object.entries(responses).map(([name,fields]) =>
    schemas.length === 1 ? response(schemas[0],name,fields,studio) : {name,status:unknown})
  const status = [missing,incompatible,unknown].find(s =>
    report.status === s || replies.some(r=>r.status === s)) || 'ShapesDeclared'
  return {...report,scope:'OfflineDesktopSchema',status,request_status:report.status,responses:replies}
}

function main() {
  const contract = process.argv[2] === '--contract'
  const studio = contract && process.argv[3] === '--studio'
  const pathIndex = studio ? 4 : 3
  const report = contract ? inspectContract(process.argv.length === pathIndex+1 ? process.argv[pathIndex] : undefined,{studio})
    : inspect(process.argv.length === 3 ? process.argv[2] : undefined)
  console.log(JSON.stringify(report))
  if (report.status !== (contract ? 'ShapesDeclared' : ok)) process.exitCode = 1
}
if (require.main === module) main()
module.exports = { inspect, inspectContract }
