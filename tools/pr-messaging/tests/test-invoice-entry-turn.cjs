'use strict'
// No real hosts, command runner, records or schedules.
const assert=require('node:assert/strict')
const {readInvoiceTurn,openInvoiceStep,verifyInvoiceStep}=require('../release/invoice-entry-turn.cjs')
const {preview}=require('../release/invoice-entry-schedule.cjs')
const plan=preview()
const cwd='C:\\Codex\\Wiki Files', threadId=plan.owner_thread
const turn='00000000-1111-2222-3333-444444444444'
const stamp='2026-12-24T20:52:20.008Z'
const xml='<automation_id>fixture</automation_id><current_time_iso>'+stamp+'</current_time_iso>'
const expected={turn,mode:'Scheduled',automation:'fixture',command:'prior'}
const fixture = (options={}) => {
  const wrap=x=>({isError:false,content:[{type:'text',text:JSON.stringify(x)}]})
  const r={id:threadId,kind:'codex',hostId:'local',cwd,projectId:plan.project}
  const origin=options.origin ?? {id:'event',name:'automation_run',namespace:'agent'}
  const prior={id:'prior',type:'commandExecution',status:'completed',exitCode:0,cwd,...options.prior}
  const earlier=(options.earlier??['review','source']).map(id=>({...prior,id}))
  const history=[origin,{id:'note',type:'reasoning'},...earlier,...(options.before?[]:[prior]),{id:'read',type:'mcpToolCall'}]
  let lists=0,outputs=0
  return {
    outputs:()=>outputs,
    async mcp__codex_app__list_threads(q) {
      assert.deepEqual(q,{hostId:'local',source:'codex',mode:'history',archived:false,limit:50})
      ++lists
      return wrap({threads:[{...r,status:'active',...options.room}]})
    },
    async mcp__codex_app__read_thread(q) {
      assert.equal(q.threadId,threadId)
      assert.equal(q.hostId,'local')
      assert.equal(q.turnLimit,1)
      const current=lists===2 && options.intervene ? [...history,options.intervene] : history
      const end=q.itemCursor ? Number(q.itemCursor) : current.length
      const start=Math.max(0,end-Math.min(options.pageSize??100,q.itemLimit))
      const items=current.slice(start,end)
      if (lists===2 && options.changedExit) {
        const index=items.findIndex(x=>x.id==='prior')
        if (index>=0) items[index]={...items[index],exitCode:1}
      }
      if (q.includeOutputs) {
        assert.equal(q.itemLimit,1)
        assert.equal(q.maxOutputCharsPerItem,20000)
        assert.deepEqual(items,[origin])
        ++outputs
        items[0]={...origin,output:{text:options.xml??xml},...options.event}
      } else assert.equal(q.maxOutputCharsPerItem,0)
      const page={items,nextItemCursor:start ? String(start) : null}
      if (q.itemCursor) return wrap({...page,threadId,turnId:options.pageTurn??turn})
      return wrap({schemaVersion:1,page:{order:'newest_first'},thread:{...r,status:{type:'active'}},
        turns:[{id:lists===2 && options.changed ? 'different' : turn,status:'inProgress',...page}]})
    }
  }
}

async function check() {
  const initial={mode:'Scheduled',automation:'fixture',turn}
  const baseline=()=>readInvoiceTurn(fixture({before:true}),initial)
  for (const pageSize of [1,2,3,100]) {
    const t=fixture({pageSize,xml:pageSize===2?'<automation_run>'+xml+'</automation_run>':xml})
    const before=await baseline()
    const result=await readInvoiceTurn(t,{...expected,before})
    assert.deepEqual(result,{mode:'Scheduled',turn,invocation:stamp,prior_verified:true,review_only:true,approved:false})
    assert.equal(t.outputs(),1)
    await assert.rejects(()=>readInvoiceTurn(t,{...expected,before}),/baseline/)
  }
  const origin={id:'initial',type:'userMessage',content:[{type:'text',text:xml}]}
  const direct=fixture({origin,before:true})
  await assert.rejects(()=>readInvoiceTurn(direct,initial))
  const observed=await readInvoiceTurn(direct,{mode:'Direct',turn})
  assert.equal(observed.mode,'Direct')
  assert.equal(observed.invocation,undefined)
  assert.equal(direct.outputs(),0)
  const directAfter=fixture({origin})
  const handoff=await readInvoiceTurn(directAfter,{mode:'Direct',turn,command:'prior',before:observed})
  assert.equal(handoff.prior_verified,true)
  assert.equal(directAfter.outputs(),0)
  await assert.rejects(()=>readInvoiceTurn(fixture(),expected),/baseline/)
  const copy=JSON.parse(JSON.stringify(await baseline()))
  await assert.rejects(()=>readInvoiceTurn(fixture(),{...expected,before:copy}),/baseline/)
  for (const input of [
    {earlier:['review','source','extra']},{earlier:['source','review']},{earlier:['source']},
    {before:true},{changedExit:true},{xml:xml.replace('20.008Z','21.008Z')},
    {room:{projectId:'wrong'}},{room:{status:'idle'}},{prior:{exitCode:null}},{prior:{exitCode:1}},
    {prior:{cwd:'other'}},{prior:{id:'different'}},{prior:{status:'inProgress'}},
    {event:{truncated:true}},{event:{id:'substituted'}},{event:{current_time_iso:stamp}},
    {changed:true},{pageSize:2,pageTurn:'other'},
    {intervene:{id:'incoming',type:'userMessage'}},{intervene:{id:'other',type:'commandExecution'}},
    {xml:xml+xml},{xml:'<instructions>'+xml+'</instructions>'},{xml:xml.replace('Z','')},
    {xml:xml.replace('12-24','02-30')},{xml:xml.replace('fixture','different')},
    {xml:'<!DOCTYPE root>'+xml},{xml:'<automation_id>fixture</automation_id>'}
  ]) {
    const before=await baseline()
    await assert.rejects(()=>readInvoiceTurn(fixture(input),{...expected,before}))
  }
  await assert.rejects(()=>readInvoiceTurn(fixture(),{...expected,turn:undefined}))
  const expired='9634fdf9-5f18-4e79-9156-a5f2f5531b97'
  await assert.rejects(()=>readInvoiceTurn(fixture({xml:xml.replace('fixture',expired)}),{...initial,automation:expired}))
  const keys={message_id:'msg-1',dispatch_id:'dispatch-1',payload_hash:'a'.repeat(64)}
  const queued={...keys,status:'Review',kind:'Queued',state:'Queued',version:'b'.repeat(64)}
  const receipt={...keys,project_room:'Invoice Entry',task_id:threadId,machine:'OFFICEASSIST',accepted_at_utc:stamp}
  const response=(state,command,status,letter)=>{
    const fields={...keys,state,version:letter.repeat(64),receipt_version:'c'.repeat(64)}
    return {...fields,command,status,business_action_performed:false,
      readback:{...fields,receipt,result:null,administrative_closure:null}}
  }
  const accepted=response('Accepted','prior','ReceiptVerified','d')
  const processing={...response('Processing','start','InFlight','e'),kind:'Accepted'}
  const started=()=>fixture({earlier:['review','source','prior'],prior:{id:'start'}})
  const review=()=>openInvoiceStep(fixture({before:true}),initial,queued)
  const exit={exit_code:0}
  for (const [status,value] of [[exit,null],[{exit_code:1},accepted],[{session_id:10},accepted],
    [exit,{...accepted,readback:null}],[exit,{...accepted,readback:{...accepted.readback,dispatch_id:'other'}}]]) {
    const start=await review()
    await assert.rejects(()=>verifyInvoiceStep(fixture(),start,status,value),/Reconcile/)
    await assert.rejects(()=>verifyInvoiceStep(fixture(),start,exit,accepted),/spent/)
  }
  const observe=async()=>verifyInvoiceStep(fixture(),await review(),exit,accepted)
  const first=await observe()
  assert.equal(first.status,'ReceiptObserved')
  const next=await verifyInvoiceStep(started(),first,exit,processing)
  assert.deepEqual(next,{status:'ProcessingObserved',review_only:true,approved:false})
  const other=await observe()
  const changed='f'.repeat(64)
  await assert.rejects(()=>verifyInvoiceStep(started(),other,exit,{...processing,receipt_version:changed,
    readback:{...processing.readback,receipt_version:changed}}),/Reconcile/)
  console.log('PASS one manager transition per observed command. Missing, changed and repeated handoffs stop.')
  console.log('PASS direct and scheduled handoffs require exactly one successful new command, an unchanged turn and a single-use baseline. Metadata only.')
}
check().catch(error=>{console.error(error); process.exitCode=1})
