'use strict'
// Synthetic schema files only. Never contact a Desktop instance or start Codex.
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const { inspect } = require('../release/inspect-desktop-schema.cjs')
const root = fs.mkdtempSync(path.join(require('node:os').tmpdir(),'pr-schema-'))
const bundle = path.join(root,'codex_app_server_protocol.schemas.json')
const requestFile = path.join(root,'ClientRequest.json')
const notificationFile = path.join(root,'ClientNotification.json')
const text = { type:'string' }
const bool = { type:'boolean' }
const count = { type:['integer','null'], format:'uint32', minimum:0 }
const object = properties => ({ type:'object', properties, required:Object.keys(properties) })
const ref = key => ({ $ref:'#/definitions/v2/' + key })
const v2 = {
  RequestId:{ anyOf:[text, {type:'integer'}] },
  Capabilities:object({ experimentalApi:bool }),
  Initialize:object({ clientInfo:object({name:text,version:text}),
    capabilities:{anyOf:[ref('Capabilities'),{type:'null'}]} }),
  List:object({ archived:bool, includedThreadIds:{type:['array','null'],items:text}, projectId:text, limit:count }),
  Read:object({ threadId:text, includeTurns:bool }),
  Turns:object({ threadId:text, sortDirection:{enum:['asc','desc']}, itemsView:{anyOf:[{enum:['notLoaded','summary']},{type:'null'}]},
    cursor:{type:['string','null']}, limit:count }),
  Pending:object({ threadId:text, limit:count })
}
const methods = {
  initialize:ref('Initialize'), 'server/diagnostics':object({}), 'thread/list':ref('List'),
  'thread/read':ref('Read'), 'thread/turns/list':ref('Turns'), 'thread/queue/list':ref('Pending')
}
const ClientRequest = { title:'ClientRequest', oneOf:Object.entries(methods).map(([method,params]) =>
  object({id:ref('RequestId'), method:{type:'string',enum:[method]}, params})) }
const ClientNotification = { title:'ClientNotification', oneOf:[object({method:{const:'initialized'}})] }
const write = (file, schema) => fs.writeFileSync(file,JSON.stringify(schema))
const version = () => JSON.parse(JSON.stringify({definitions:{ClientRequest,ClientNotification,v2}}))
function test(change, method, expected) {
  const fixture = version()
  change(fixture.definitions.v2,fixture.definitions.ClientRequest.oneOf,fixture.definitions.ClientNotification)
  write(bundle,fixture)
  const report = inspect(bundle)
  assert.equal(report.methods.find(m=>m.method === method).status,expected)
  assert.equal(report.status,expected)
  assert.equal(report.approved,false)
}
try {
  assert.equal(inspect(root).status,'Unknown')
  write(requestFile,{...ClientRequest, definitions:{v2}})
  assert.equal(inspect(requestFile).status,'Unknown')
  write(notificationFile,ClientNotification)
  let report = inspect(root)
  assert.equal(report.status,'RequestShapeSupported')
  assert.equal(report.methods.length,7)
  for (const key of ['approved','response_verified','same_session_verified','readiness_verified']) assert.equal(report[key],false)
  assert.equal(report.authority,'None')
  write(bundle,version())
  assert.equal(inspect(root).status,'RequestShapeSupported')
  test((v,rows)=>{rows.pop(); rows[1].description='thread/queue/list'}, 'thread/queue/list','Missing')
  test(v=>{delete v.List.properties.projectId; v.List.required=[]},'thread/list','Missing')
  test(v=>{v.Read.properties.includeTurns={const:true}},'thread/read','Incompatible')
  test(v=>{v.List.properties.includedThreadIds.items=bool},'thread/list','Incompatible')
  test(v=>{v.Turns.properties.cursor={type:'null'}},'thread/turns/list','Incompatible')
  test(v=>{v.Turns.properties.itemsView.enum=['full']; delete v.Turns.properties.itemsView.anyOf},'thread/turns/list','Incompatible')
  test(v=>{v.Turns.properties.limit.maximum=50},'thread/turns/list','Incompatible')
  test(v=>{v.Pending.required.push('unrecognized')},'thread/queue/list','Incompatible')
  test(v=>{delete v.Capabilities},'initialize','Unknown')
  test(v=>{v.Read=ref('Read')},'thread/read','Unknown')
  test(v=>{v.Pending={ $ref:'file:///never-read' }},'thread/queue/list','Unknown')
  test((v,rows)=>{rows.push(rows[1])},'server/diagnostics','Unknown')
  test((v,rows,n)=>{n.oneOf[0].additionalProperties=false},'initialized','Missing')
  fs.writeFileSync(bundle,'invalid JSON')
  assert.equal(inspect(root).status,'Unknown')
  console.log('PASS offline Desktop request shapes, partial exports, required fields, ambiguous and missing methods. No activation.')
} finally {
  for (const file of [requestFile,notificationFile,bundle]) if (fs.existsSync(file)) fs.unlinkSync(file)
  fs.rmdirSync(root)
}
