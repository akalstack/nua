// node --test website-old/*.test.js
import assert from 'node:assert/strict'
import { test } from 'node:test'
import worker from './worker.js'

const to = path => worker.fetch(new Request('https://selancar.akalstack.com' + path)).headers.get('Location')

test('each page leads to the same page of the new address', () => {
  assert.equal(to('/'), 'https://nua.akalstack.com/')
  assert.equal(to('/privacy?from=app'), 'https://nua.akalstack.com/privacy?from=app')
  assert.equal(to('/a2ui/v1/catalog.json'), 'https://nua.akalstack.com/a2ui/v1/catalog.json')
})

test('nobody is led anywhere else', () => {
  for (const path of ['//evil.test/x', '/\\evil.test', '/@evil.test']) assert.equal(new URL(to(path)).host, 'nua.akalstack.com')
})
