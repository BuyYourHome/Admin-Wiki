'use strict'
// In-chat development reader. Uses only list_threads and read_thread.
// No enrollment, dispatch, shell, queue, persistent state or business authority.
const invoiceTarget = Object.freeze({
  thread:'01a03956-fa4f-77c1-9ab7-f709e5f1174e',
  project:'3750c6a8-356e-41b1-b3af-3bdcec5543c3',
  cwd:'C:\\Codex\\Wiki Files'
})

// A receipt continuation compares two observations made by this reader.
// Never accept a list of prior commands supplied in a prompt or saved JSON.
const observations = new WeakMap()
async function readInvoiceTurn(tools, expected = {}) {
  expected={...expected}
  const before=expected.before
  let prior
  if (expected.command != null || before != null) {
    prior=observations.get(before)
    observations.delete(before)
    if (!prior || !expected.command || expected.turn !== before.turn ||
        expected.mode !== before.mode || expected.automation !== prior.automation)
      throw Error('Missing matching command baseline')
  }
  const {result,commands}=await inspectCurrentTurn(tools,invoiceTarget,expected,prior)
  observations.set(result,{commands,automation:expected.automation,invocation:result.invocation})
  return result
}

// Also used by the development fixture with its own pinned room. The returned
// projection cannot be submitted to the PowerShell guard as host evidence.
async function inspectCurrentTurn(tools, target, expected, prior) {
  const requireFact = (value,label) => { if (!value) throw Error(label) }
  const id = value => typeof value === 'string' && value.trim().length > 0
  const decode = response => {
    requireFact(response?.isError === false && response.content?.length === 1 &&
      response.content[0].type === 'text' && typeof response.content[0].text === 'string',
      'Incomplete Desktop response')
    try { return JSON.parse(response.content[0].text) }
    catch { throw Error('Unreadable Desktop response') }
  }
  const room = row => row?.id === target.thread && row.kind === 'codex' &&
    row.hostId === 'local' && row.cwd === target.cwd &&
    (row.archived == null || row.archived === false)
  const verifyProject = async () => {
    const listing = decode(await tools.mcp__codex_app__list_threads({
      hostId:'local',source:'codex',mode:'history',archived:false,limit:50
    }))
    requireFact(Array.isArray(listing?.threads),'Missing local inventory')
    const matches = listing.threads.filter(row=>row?.id === target.thread)
    requireFact(matches.length === 1 && room(matches[0]) && matches[0].projectId === target.project &&
      matches[0].status === 'active','Wrong or inactive local room')
  }
  const read = async (itemLimit, itemCursor, includeOutputs=false) => {
    const q = {threadId:target.thread,hostId:'local',includeTurns:true,turnLimit:1,
      itemLimit,includeOutputs,maxOutputCharsPerItem:includeOutputs ? 20000 : 0}
    if (itemCursor != null) q.itemCursor=itemCursor
    return decode(await tools.mcp__codex_app__read_thread(q))
  }
  const active = doc => {
    requireFact(doc?.schemaVersion === 1 && room(doc.thread) && doc.thread.status?.type === 'active' &&
      (doc.thread.projectId == null || doc.thread.projectId === target.project) &&
      doc.page?.order === 'newest_first' && Array.isArray(doc.turns) && doc.turns.length === 1,
      'Incomplete active room')
    const t = doc.turns[0]
    requireFact(id(t?.id) && /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/.test(t.id) &&
      t.id !== '00000000-0000-0000-0000-000000000000' &&
      t.status === 'inProgress' && t.completedAt == null && t.error == null &&
      Array.isArray(t.items) && t.items.length,'Missing current turn')
    return t
  }
  await verifyProject()
  let page = active(await read(100)), cursor
  const turn = page.id, latest=page.items.at(-1)?.id, seen = new Set(), cursors = new Set()
  const recent=page.items
  requireFact(expected.turn == null || expected.turn === turn,'Turn changed')
  let first, previous
  const commands=[]
  function items(p,c) {
    if (c == null) {
      const t=active(p)
      requireFact(t.id === turn,'Turn changed')
      return t
    }
    requireFact(p?.threadId === target.thread && p.turnId === turn &&
      Array.isArray(p.items) && p.items.length,'Wrong turn page')
    return p
  }
  for (;;) {
    requireFact(page.items.length <= 100,'Unexpected page size')
    for (const entry of page.items) {
      requireFact(id(entry?.id) && !seen.has(entry.id) &&
        (id(entry.type) || (entry.type == null && entry.name === 'automation_run' && entry.namespace === 'agent')),
        'Missing or repeated turn item')
      seen.add(entry.id)
      if (entry.type === 'userMessage' || entry.name === 'automation_run' || entry.type === 'automation_run') {
        requireFact(!first,'Ambiguous origin')
        first=entry
      }
    }
    for (let i=page.items.length-1; i>=0; --i) {
      const entry=page.items[i]
      if (typeof entry.type !== 'string' || entry.type.toLowerCase() !== 'commandexecution') continue
      requireFact(entry.type === 'commandExecution','Unexpected command type')
      previous ??= entry
      commands.push(entry.id)
    }
    if (page.nextItemCursor == null) break
    cursor=page.nextItemCursor
    requireFact(id(cursor) && !cursors.has(cursor),'Unexpected item cursor')
    cursors.add(cursor)
    page=items(await read(100,cursor),cursor)
  }
  requireFact(first && first === page.items[0] && first.automation_id == null &&
    first.current_time_iso == null && first.due_utc == null,'Missing initiating event')
  commands.reverse()
  const priorOK = previous?.status === 'completed' && previous.exitCode === 0 && previous.cwd === target.cwd
  if (expected.command != null) {
    requireFact(id(expected.turn) && id(expected.command) && priorOK && previous.id === expected.command &&
      prior && commands.length === prior.commands.length+1 &&
      prior.commands.every((value,i)=>value === commands[i]),
      'Missing successful command in this turn')
  }
  const isHeartbeat = entry => entry?.name === 'automation_run' && entry.namespace === 'agent' &&
    entry.type !== 'userMessage' && entry.type !== 'agentMessage'
  let invocation
  const mode = first.type === 'userMessage' ? 'Direct' : 'Scheduled'
  requireFact(expected.mode === mode,'Unexpected origin')
  if (mode === 'Direct') {
    requireFact(first.name == null && first.namespace == null && first.output == null &&
      Array.isArray(first.content) && first.content.length && first.content.every(x=>x?.type === 'text') &&
      expected.automation == null,'Mixed direct turn')
  } else {
    requireFact(isHeartbeat(first) && id(expected.automation) &&
      expected.automation.toLowerCase() !== '9634fdf9-5f18-4e79-9156-a5f2f5531b97',
      'Missing distinct schedule binding')
    // Re-read only the initiating item with output. If a page spans other
    // items, obtain the exact cursor using an output-free partial page first.
    if (page.items.length > 1) {
      const tail = items(await read(page.items.length-1,cursor),cursor)
      requireFact(tail.items.length === page.items.length-1 &&
        tail.items.every((x,i)=>x.id === page.items[i+1].id) && id(tail.nextItemCursor) &&
        !cursors.has(tail.nextItemCursor),'Changed initiating page')
      cursor=tail.nextItemCursor
    }
    const verifyOne = one => {
      requireFact(one.items.length === 1 && one.nextItemCursor == null &&
        one.items[0]?.id === first.id && isHeartbeat(one.items[0]),'Changed initiating item')
      return one.items[0]
    }
    verifyOne(items(await read(1,cursor),cursor))
    const event=verifyOne(items(await read(1,cursor,true),cursor))
    invocation=readInvocation(event,expected.automation)
    requireFact(!prior || prior.invocation === invocation,'Changed heartbeat invocation')
  }
  await verifyProject()
  const finish=active(await read(100))
  const anchor=finish.items.findIndex(x=>x.id === latest)
  const offset=recent.length-1-anchor
  requireFact(finish.id === turn && anchor >= 0 && offset >= 0 &&
    finish.items.slice(0,anchor+1).every((item,i)=>{
      const was=recent[offset+i]
      return item?.id === was.id && item.type === was.type &&
        (was.type !== 'commandExecution' || (item.status === was.status &&
          item.exitCode === was.exitCode && item.cwd === was.cwd))
    }),'Turn changed')
  requireFact(finish.items.slice(anchor+1).every(x=>id(x?.id) && id(x.type) &&
    !seen.has(x.id) && !['commandexecution','usermessage','automation_run'].includes(x.type.toLowerCase()) &&
    x.name !== 'automation_run'),'Competing activity')
  return {result:Object.freeze({mode,turn,invocation,prior_verified:expected.command != null,
    review_only:true,approved:false}),commands}
}

// Recognize a deliberately small subset of the observed XML. Do not parse
// instructions as fields. Unsupported shapes require review, never fallback.
function readInvocation(event,automation) {
  const bad = () => { throw Error('Unverified heartbeat metadata') }
  let xml = event?.output?.text
  if (typeof xml !== 'string' || !xml || xml.length > 20000 || event.truncated ||
      event.outputTruncated || event.output.truncated || event.output.textTruncated ||
      event.automation_id != null || event.current_time_iso != null || event.due_utc != null ||
      /[<][!?]|[\x00-\x08\x0b\x0c\x0e-\x1f]/.test(xml)) bad()
  xml=xml.trim()
  if (xml.startsWith('<automation_run>') && xml.endsWith('</automation_run>'))
    xml=xml.slice(16,-17).trim()
  const fields = new Map()
  while (xml) {
    const element = /^<([a-zA-Z_][a-zA-Z0-9_.-]*)>([^<]*)<\/\1>/.exec(xml)
    if (!element || element[1] === 'automation_run' || fields.has(element[1]) ||
        /&(?!(?:amp|quot|apos|lt|gt);)|\]\]>/.test(element[2])) bad()
    fields.set(element[1],element[2])
    xml=xml.slice(element[0].length).trimStart()
  }
  const stamp=fields.get('current_time_iso')
  if (fields.get('automation_id') !== automation || !/^[a-zA-Z0-9][a-zA-Z0-9._-]{0,127}$/.test(automation) ||
      !/^\d{4}-\d\d-\d\dT(?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d(?:\.\d{1,7})?(?:Z|[+-](?:(?:0\d|1[0-3]):[0-5]\d|14:00))$/.test(stamp) ||
      !Number.isFinite(Date.parse(stamp)) ||
      new Date(stamp.slice(0,10)+'T00:00:00Z').toISOString().slice(0,10) !== stamp.slice(0,10)) bad()
  return stamp
}

if (typeof module !== 'undefined') module.exports={readInvoiceTurn}
