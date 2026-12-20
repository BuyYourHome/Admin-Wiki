'use strict'
const test=require('node:test'),assert=require('node:assert/strict')
const {buildRun,verify}=require('./sharepoint-fixture.cjs')
let data
test.before(async()=>{data=await buildRun()})
test('G2 reconstructed twice with same receipt, holds and attempts',()=>{
  const r=verify(data)
  assert.deepEqual(verify(data),r)
  assert.equal(r.dispatchAllowed,false)
})
test('untrusted or missing completion manifest blocks restore',()=>{
  assert.throws(()=>verify({...data,pin:'0'.repeat(64)}),/Untrusted/)
  assert.throws(()=>verify({...data,manifest:undefined}),/data/)
})
test('different run cannot be substituted',()=>{
  assert.throws(()=>verify({...data,run:'another'}),assert.AssertionError)
})
for(const k of ['baseline','delta']){
  test('missing '+k+' blocks recovery',()=>{
    assert.throws(()=>verify({...data,blobs:{...data.blobs,[k]:undefined}}),/data/)
  })
  test('truncated '+k+' blocks recovery',()=>{
    assert.throws(()=>verify({...data,blobs:{...data.blobs,[k]:data.blobs[k].subarray(1)}}),/Wrong/)
  })
}
