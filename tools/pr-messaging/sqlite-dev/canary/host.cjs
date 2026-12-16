'use strict'
const assert=require('node:assert/strict')
const {createInterface}=require('node:readline')
const {authority,plan}=require('./protocol.cjs')
const emit=value=>process.stdout.write(JSON.stringify(value)+'\n')
const input=createInterface({input:process.stdin,crlfDelay:Infinity})
async function main(){
  const [mode,run]=process.argv.slice(2)
  assert.equal(mode,'host')
  const host=authority(run,'S-1-5-21-1521029673-3171984744-1536701252-1011')
  try {
    emit({ready:true,dir:host.dir})
    const frames=input[Symbol.asyncIterator]()
    for(const [role] of plan){
      const row=await frames.next()
      assert(!row.done && row.value.length<=16384)
      const {observed,wire}=JSON.parse(row.value)
      emit(host.handle(role,observed,JSON.parse(wire)))
    }
    emit({summary:host.finish()})
  } finally {host.close()}
}
main().catch(()=>{process.stderr.write('Stop. Preserve evidence without replay.\n');process.exitCode=1})
  .finally(()=>{input.close();process.stdin.destroy()})
