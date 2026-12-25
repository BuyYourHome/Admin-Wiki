'use strict'
// Offline proposal checks. No scheduler, shared queue, Desktop or business records.
const assert = require('node:assert/strict')
const {preview,comparePlan,readPrompt} = require('../release/invoice-entry-schedule.cjs')
const candidate = preview()
assert.equal(candidate.approved,false)
assert.equal(candidate.registered,false)
assert.equal(candidate.authority,'None')
assert.equal(candidate.live_turn_source,'Unverified')
assert.equal(candidate.pickup_enabled,false)
assert.equal(candidate.timing,'InvocationWindow')
assert.equal(candidate.admission_minutes,5)
assert.equal(candidate.closing_admission_minutes,1)
assert.doesNotMatch(readPrompt(),/original UTC due time|OriginalDue/i)
assert.equal(candidate.daily_starts,62)
assert.equal(candidate.owner_thread,'01a03956-fa4f-77c1-9ab7-f709e5f1174e')
assert.equal(candidate.source_thread,'01a03956-fe55-7f62-9c0a-17c18f763320')
assert.equal(candidate.time_zone,'America/New_York')
assert.equal(candidate.recurrence,'daily')
assert.equal(candidate.interval_minutes,15)
assert.equal(candidate.local_times[0],'07:45')
assert.equal(candidate.local_times.at(-1),'23:00')
assert.equal(readPrompt().includes('Never duplicate'),true)
assert.equal(readPrompt().includes('End quietly'),true)

// Independently construct a complete local calendar year using the known
// UTC offsets at the first scheduled minute on either side of both US changes.
const dates = []
for (let d=Date.UTC(2027,0,1); d<Date.UTC(2028,0,1); d+=86400000) {
  const date = new Date(d).toISOString().slice(0,10)
  const offset = date >= '2027-03-14' && date < '2027-11-07' ? 4 : 5
  const starts_utc = []
  for (let h=7; h<=23; h++) {
    for (const m of [0,15,30,45]) {
      if ((h===7 && m!==45) || (h===23 && m!==0)) continue
      starts_utc.push(new Date(d+((h+offset)*60+m)*60000).toISOString().replace('.000Z','Z'))
    }
  }
  dates.push({date,starts_utc})
}
const plan = {...candidate,prompt:readPrompt(),schedules:1,allow_overlap:false,catch_up:false,days:dates}
assert.deepEqual(comparePlan(plan),{status:'SuppliedDatesMatch',days:365,authority:'None',approved:false})
const sample = {...plan,days:[dates[0]]}
for (const bad of [{machine:'WES-VIDEOEDITOR'}, {owner_thread:plan.source_thread},{kind:'cron'},
  {schedules:2},{allow_overlap:true},{allow_overlap:null},{catch_up:true},{catch_up:undefined},
  {days:[]},{days:[dates[0],dates[0]]},{time_zone:'EST'},{project:''},{prompt:'wrong'},
  {recurrence:'weekdays'},{interval_minutes:30},{timing:'OriginalDue'},{admission_minutes:6},
  {closing_admission_minutes:5}]) {
  assert.throws(()=>comparePlan({...sample,...bad}))
}
const day = dates[0]
for (const starts_utc of [
  day.starts_utc.slice(1),day.starts_utc.slice(0,-1),
  [...day.starts_utc,'2027-01-02T04:15:00Z'],
  ['2027-01-01T12:30:00Z',...day.starts_utc.slice(1)],
  [day.starts_utc[1],...day.starts_utc.slice(1)],
  day.starts_utc.map(s=>s.slice(0,-1)),day.starts_utc.map(s=>s.replace(':00Z',':01Z'))
]) assert.throws(()=>comparePlan({...sample,days:[{date:day.date,starts_utc}]}))
const summer = dates.find(x=>x.date==='2027-07-04')
assert.throws(()=>comparePlan({...sample,days:[{date:summer.date,starts_utc:summer.starts_utc.map(s=>
  new Date(Date.parse(s)+3600000).toISOString().replace('.000Z','Z'))}]}))
const compare = require('node:child_process').spawnSync(process.execPath,[
  require.resolve('../release/invoice-entry-schedule.cjs'),'--compare'
],{input:JSON.stringify({...sample,prompt:readPrompt().replaceAll('\n','\r\n')}),encoding:'utf8',windowsHide:true})
assert.equal(compare.status,0)
assert.equal(JSON.parse(compare.stdout).approved,false)
console.log('PASS 365 Eastern dates, 22,630 starts including weekends and both clock changes.')
console.log('PASS rejected wrong room, altered prompt, catch-up, overlap, duplicates and wrong times. Offline only.')
