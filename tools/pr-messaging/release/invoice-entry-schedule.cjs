'use strict'
// Review only. No scheduler API, shell, queue access, credentials or live configuration.
const fs = require('node:fs')
const path = require('node:path')
const { createHash } = require('node:crypto')
const host = 'OFFICEASSIST'
const owner = '01a03956-fa4f-77c1-9ab7-f709e5f1174e'
const source = '01a03956-fe55-7f62-9c0a-17c18f763320'
const project = '3750c6a8-356e-41b1-b3af-3bdcec5543c3'
const zone = 'America/New_York'
const first = 7 * 60 + 45
const last = 23 * 60
const interval = 15
const two = n => String(n).padStart(2,'0')
const label = n => two(Math.floor(n/60)) + ':' + two(n%60)
const starts = Array.from({length:1 + (last-first)/interval}, (_,i) => label(first + i*interval))
const local = new Intl.DateTimeFormat('en-US',{
  timeZone:zone, hourCycle:'h23', year:'numeric',month:'2-digit',day:'2-digit',
  hour:'2-digit',minute:'2-digit',second:'2-digit'
})

function text(file) {
  const fileName = path.resolve(__dirname,file)
  if (!fs.lstatSync(fileName).isFile() || fs.realpathSync.native(fileName) !== fileName)
    throw Error('Unexpected source path')
  return fs.readFileSync(fileName,'utf8').replaceAll('\r\n','\n')
}
function verifyRoute() {
  for (const [slug,name,id] of [['invoice-entry','Invoice Entry',owner],['email-monitor','Email Monitor',source]]) {
    const m = JSON.parse(text('../../../config/pr-messaging-manifests/'+slug+'.json'))
    if (m.task_id !== id || m.project_room !== name || m.execution_machine !== host ||
        m.dispatchable !== true || m.messaging_readiness?.status !== 'ready' ||
        !['request','decision','result'].every(t=>m.accepted_message_types.includes(t)))
      throw Error('Room binding changed: ' + name)
  }
  const timing = JSON.parse(text('../../../Project Rooms/Email Monitor/config/email-monitor-health.json'))
  if (timing.assigned_machine !== host || timing.time_zone !== zone || timing.active_window_start !== label(first) ||
      timing.active_window_end !== label(last) || timing.expected_interval_minutes !== interval)
    throw Error('Email Monitor timing reference changed. Review independently.')
}
function readPrompt() {
  const blocks = [...text('invoice-entry-schedule.md').matchAll(/^```text\n([\s\S]*?)\n```$/gm)]
  if (blocks.length !== 1) throw Error('Expected one prompt')
  const prompt = blocks[0][1]
  for (const key of [host,owner,source,'recipient-operations.md','ReviewPickup','AcceptPickup','StartProcessing',
    'Capital One','Doc Scan','Get-PrWorkPlan','InvoiceEntryOwner.ps1','Invoke-IeOwner','ReceiptVerified','-AcceptedMessageId',
    'automation_run','output.text','automation_id','current_time_iso','InvocationWindow','first five minutes','before 11:01 PM Eastern',
    'before queue access','SkipSlot','InFlight','Isolate']) {
    if (!prompt.includes(key)) throw Error('Incomplete prompt: '+key)
  }
  return prompt
}
const sha = value => createHash('sha256').update(value).digest('hex')
function preview() {
  verifyRoute()
  return {
    review_only:true, approved:false, registered:false, authority:'None',
    live_turn_source:'Unverified', pickup_enabled:false,
    timing:'InvocationWindow', admission_minutes:5, closing_admission_minutes:1,
    machine:host, project, owner_thread:owner, source_thread:source, kind:'heartbeat',
    time_zone:zone, recurrence:'daily', interval_minutes:interval, daily_starts:starts.length,
    local_times:[...starts], prompt_sha256:sha(readPrompt())
  }
}

// Compare a whole Eastern day of proposed starts, including boundary minutes.
// The review representation is independent of the scheduler's storage format.
// Reject offset-free inputs so fixed UTC schedules cannot masquerade as local.
function compareDay(date, instants) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || !Array.isArray(instants) || instants.length !== starts.length)
    throw Error('Wrong date or number of starts')
  for (const [i,instant] of instants.entries()) {
    if (typeof instant !== 'string' || !/^\d{4}-\d\d-\d\dT\d\d:\d\d:00Z$/.test(instant)) throw Error('Expected UTC minute')
    const stamp = new Date(instant)
    if (stamp.toISOString() !== instant.slice(0,-1)+'.000Z') throw Error('Invalid timestamp')
    const t = Object.fromEntries(local.formatToParts(stamp).map(({type,value})=>[type,value]))
    if (t.year+'-'+t.month+'-'+t.day !== date || t.hour+':'+t.minute !== starts[i])
      throw Error('Wrong local start at position '+(i+1))
  }
}

// This compares supplied evidence only. It cannot prove access, safe execution
// or scheduler behavior. Never convert a comparison into activation authority.
function comparePlan(plan) {
  const expected = preview()
  for (const key of ['machine','project','owner_thread','source_thread','kind','time_zone','recurrence','interval_minutes',
    'timing','admission_minutes','closing_admission_minutes'])
    if (plan[key] !== expected[key]) throw Error('Unexpected '+key)
  if (typeof plan.prompt !== 'string' || sha(plan.prompt.replaceAll('\r\n','\n')) !== expected.prompt_sha256)
    throw Error('Unexpected prompt')
  if (plan.schedules !== 1 || plan.allow_overlap !== false || plan.catch_up !== false)
    throw Error('Missing exclusivity or skip policy')
  if (!Array.isArray(plan.days) || !plan.days.length) throw Error('Missing proposed dates')
  const dates = new Set()
  for (const {date,starts_utc} of plan.days) {
    if (dates.has(date)) throw Error('Duplicate date')
    compareDay(date,starts_utc)
    dates.add(date)
  }
  return {status:'SuppliedDatesMatch', days:dates.size, approved:false, authority:'None'}
}
if (require.main === module) {
  if (process.argv.length === 2) console.log(JSON.stringify(preview()))
  else if (process.argv.length === 3 && process.argv[2] === '--compare') {
    if (process.stdin.isTTY) throw Error('Supply the review JSON on stdin')
    const plan = JSON.parse(fs.readFileSync(0,'utf8').replace(/^\uFEFF/,''))
    console.log(JSON.stringify(comparePlan(plan)))
  } else throw Error('Expected no arguments or --compare')
}
module.exports = {preview,readPrompt,comparePlan,compareDay}
