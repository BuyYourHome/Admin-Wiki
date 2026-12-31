'use strict'
// Synthetic schema files only. Never contact a Desktop instance or start Codex.
const assert = require('node:assert/strict')
const fs = require('node:fs')
const path = require('node:path')
const {spawnSync} = require('node:child_process')
const {build} = require('../release/build-desktop-check.cjs')
const { inspect, inspectContract } = require('../release/inspect-desktop-schema.cjs')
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
function contract(change, status) {
  const schema = version()
  const page = items => ({type:'object',required:['data'],properties:{
    data:{type:'array',items},nextCursor:{type:['string','null']}
  }})
  const type = label => object({type:{enum:[label]}})
  const fields = schema.definitions.v2
  schema.definitions.InitializeResponse = object({platformFamily:text,platformOs:text,codexHome:text})
  Object.assign(fields,{
    ServerDiagnosticsResponse:object({process:object({id:count})}),
    Thread:object({id:text,cwd:text,projectId:{type:['string','null']},sessionId:text,
      status:{allOf:[{oneOf:[type('idle'),type('notLoaded'),type('active')]}]}}),
    ThreadListResponse:page(ref('Thread')),
    ThreadReadResponse:object({thread:ref('Thread')}),
    ThreadTurnsListResponse:page(object({id:text,completedAt:count,status:{enum:['completed','interrupted','failed']},
      itemsView:{oneOf:[{enum:['full']},{enum:['notLoaded']}]}, items:{type:'array'}})),
    ThreadQueueListResponse:page(object({}))
  })
  change(fields,schema.definitions)
  write(bundle,schema)
  const report = inspectContract(root)
  assert.equal(report.status,status)
  assert.equal(report.responses.length,6)
  for (const key of ['approved','response_verified','same_session_verified','readiness_verified']) assert.equal(report[key],false)
  assert.equal(report.authority,'None')
  return report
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
  assert.equal(inspectContract(root).status,'Unknown')
  const full = contract(()=>{},'ShapesDeclared')
  const script = build()
  assert.deepEqual(script,build())
  const code = script.toString('ascii')
  assert.doesNotMatch(code,/@@[A-Z]+@@|Start-PrDesktopProxy|Start-ScheduledTask|Register-ScheduledTask|Invoke-LowTokenWorker/)
  assert.match(code,/if \(\$WveComparison -or \$initial\.host_check -ceq 'HostMatchedConnectionUntested'\) \{\s*\$stage = 'isolated offline export'\s*\$schema = Read-OfflineContract \$path/)
  const embedded = code.split("$program = @'\r\n")[1].split("\r\n'@")[0]
  const child = spawnSync(process.execPath,['-','--contract',bundle],{input:embedded,encoding:'utf8',windowsHide:true})
  assert.equal(child.status,0)
  assert.deepEqual(JSON.parse(child.stdout),JSON.parse(JSON.stringify(full)))
  assert.deepEqual(full.responses.find(r=>r.name==='ThreadQueueListResponse').optional,['nextCursor'])
  assert.deepEqual(full.responses.find(r=>r.name==='ThreadReadResponse').nullable,['thread.projectId'])
  const studioId = 'local-179b46f1e14235c8cabe83ed20bc4ece'
  const uuid = {type:'string',format:'uuid'}
  const studioCheck = () => {
    const result = inspectContract(root,{studio:true})
    assert.equal(result.project_id,studioId)
    assert.equal(result.authority,'None')
    for (const key of ['approved','response_verified','same_session_verified','readiness_verified']) assert.equal(result[key],false)
    return result
  }
  assert.equal(studioCheck().status,'ShapesDeclared')
  contract(v=>{
    v.List.properties.projectId = v.Thread.properties.projectId = uuid
  },'ShapesDeclared')
  const restricted = studioCheck()
  assert.equal(restricted.status,'Incompatible')
  assert.equal(restricted.methods.find(m=>m.method==='thread/list').field,'thread/list.params.projectId')
  assert.deepEqual(restricted.responses.filter(r=>r.status==='Incompatible').map(r=>r.field),
    ['ThreadListResponse.data[].projectId','ThreadReadResponse.thread.projectId'])
  const studioCli = () => spawnSync(process.execPath,['-','--contract','--studio',bundle],
    {input:embedded,encoding:'utf8',windowsHide:true})
  assert.equal(studioCli().status,1)
  contract(v=>{
    v.List.properties.projectId = v.Thread.properties.projectId = {const:studioId}
    v.List.properties.includedThreadIds.items = v.Thread.properties.id = v.Thread.properties.sessionId = uuid
    v.ThreadTurnsListResponse.properties.data.items.properties.id = uuid
  },'Incompatible')
  assert.equal(studioCheck().status,'ShapesDeclared')
  const studioChild = studioCli()
  assert.equal(studioChild.status,0)
  assert.equal(JSON.parse(studioChild.stdout).project_id,studioId)
  contract(v=>{v.Thread.properties.projectId = uuid},'ShapesDeclared')
  assert.equal(studioCheck().request_status,'RequestShapeSupported')
  assert.equal(studioCheck().status,'Incompatible')
  contract(v=>{delete v.ThreadQueueListResponse},'Missing')
  contract(v=>{delete v.ThreadQueueListResponse.properties.nextCursor},'Missing')
  contract(v=>{v.ThreadQueueListResponse.properties.nextCursor=text},'Incompatible')
  contract(v=>{v.ThreadQueueListResponse.properties.data=bool},'Incompatible')
  contract(v=>{v.ThreadListResponse.properties.data.items=ref('Unavailable')},'Unknown')
  contract(v=>{v.ThreadReadResponse.properties.thread=ref('ThreadReadResponse')},'Missing')
  contract(v=>{v.ThreadTurnsListResponse.properties.data.items.properties.itemsView={enum:['full']}},'Incompatible')
  contract(v=>{v.Thread.properties.status.allOf[0].oneOf.shift()},'Incompatible')
  contract(v=>{v.Thread.properties.sessionId={pattern:'do-not-run'}},'Unknown')
  contract(v=>{v.ServerDiagnosticsResponse.properties.process.properties.id=text},'Incompatible')
  contract((v,d)=>{delete d.InitializeResponse.properties.codexHome},'Missing')
  contract(v=>{v.Thread.properties.status={$ref:'https://invalid/remote-ref'}},'Unknown')
  contract(v=>{delete v.Pending.properties.limit},'Missing')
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
  assert.equal(inspectContract(root).status,'Unknown')
  console.log('PASS offline Desktop requests and responses for UUID and WESSTUDIO projects, partial exports, missing and ambiguous methods. No activation.')
} finally {
  for (const file of [requestFile,notificationFile,bundle]) if (fs.existsSync(file)) fs.unlinkSync(file)
  fs.rmdirSync(root)
}
