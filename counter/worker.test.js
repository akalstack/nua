// node --test counter/*.test.js
import assert from 'node:assert/strict'
import { test } from 'node:test'
import worker, { counted } from './worker.js'

const HOME = 'https://selancar-downloads.akalstack.com'
const APP = 'Selancar/0.1.0 Sparkle/2.9.0'
const DMG = '/Selancar-0.1.0-arm64.dmg'
const ask = (path, headers = {}, method = 'GET') => new Request(HOME + path, { method, headers })

test('a download is its kind and its version, and nothing else', () => {
  const request = ask(DMG, { 'CF-Connecting-IP': '192.0.2.7', 'User-Agent': 'Mozilla/5.0 (Macintosh)', Cookie: 'a=1', 'CF-IPCountry': 'ID' })
  assert.deepEqual(counted(request, 200), { indexes: ['download'], blobs: ['download', '0.1.0'] })
})

test('an update check carries the version that asks', () => {
  assert.deepEqual(counted(ask('/appcast.xml', { 'User-Agent': APP }), 200)?.blobs, ['check', '0.1.0'])
  assert.deepEqual(counted(ask('/appcast.xml', { 'User-Agent': APP }), 304)?.blobs, ['check', '0.1.0'])
  assert.equal(counted(ask('/appcast.xml', { 'User-Agent': 'curl/8.7.1' }), 200), null)
})

test('what somebody makes up never gets into the numbers as text', () => {
  const made = counted(ask('/appcast.xml', { 'User-Agent': 'Selancar/192.0.2.7-person@example.com Sparkle/2' }), 200)
  assert.deepEqual(made.blobs, ['check', 'unknown'])
  assert.equal(counted(ask('/Selancar-person@example.com-arm64.dmg'), 200), null)
})

test('it counts the same under the new name, also for who comes from the old one', () => {
  assert.deepEqual(counted(ask('/Nua-0.2.0-arm64.dmg'), 200).blobs, ['download', '0.2.0'])
  assert.deepEqual(counted(ask('/Nua-0.2.0-arm64.dmg', { 'User-Agent': APP }), 200).blobs, ['update', '0.2.0'])
  assert.deepEqual(counted(ask('/appcast.xml', { 'User-Agent': 'Nua/0.2.0 Sparkle/2.9.0' }), 200).blobs, ['check', '0.2.0'])
})

test('an update that the app loads is no new download', () => {
  assert.deepEqual(counted(ask('/Selancar-0.1.1-arm64.dmg', { 'User-Agent': APP }), 200).blobs, ['update', '0.1.1'])
})

test('pieces of a download count once', () => {
  const count = ranges => ranges.filter(Range => counted(ask(DMG, { Range }), 206)).length
  assert.equal(count(['bytes=0-41943039', 'bytes=41943040-83886079', 'bytes=83886080-']), 1)
  assert.equal(count(['bytes=0-']), 1)
  assert.equal(count(['bytes=5000000-']), 0, 'goes on after a break')
  assert.equal(count(['bytes=0-0', 'bytes=0-1']), 0, 'only asks whether pieces work')
})

test('looking, failing, our own checks and other files do not count', () => {
  assert.equal(counted(ask(DMG, {}, 'HEAD'), 200), null)
  assert.equal(counted(ask(DMG), 404), null)
  assert.equal(counted(ask(DMG + '?check'), 200), null)
  assert.equal(counted(ask('/gallery/gallery.json'), 200), null)
})

/** The Worker with a server that answers `answer`. */
async function served(request, answer, env) {
  const before = globalThis.fetch, asked = []
  globalThis.fetch = async request => (asked.push(request), answer)
  let passes = false
  try {
    const response = await worker.fetch(request, env, { passThroughOnException: () => (passes = true) })
    return { response, asked, passes }
  } finally { globalThis.fetch = before }
}

test('the file comes as the server sent it, and one entry is written', async () => {
  const written = [], answer = new Response('file', { status: 206, headers: { 'Content-Range': 'bytes 0-3/4' } })
  const request = ask(DMG, { Range: 'bytes=0-' })
  const { response, asked, passes } = await served(request, answer, { COUNTS: { writeDataPoint: what => written.push(what) } })
  assert.equal(response, answer)
  assert.equal(asked[0], request, 'the server hears the same question, with its range')
  assert.equal(written.length, 1)
  assert.ok(passes)
})

test('the file comes also when counting fails', async () => {
  const answer = new Response('file')
  const broken = { COUNTS: { writeDataPoint() { throw new Error('no room') } } }
  assert.equal((await served(ask(DMG), answer, broken)).response, answer)
  assert.equal((await served(ask(DMG), answer, {})).response, answer, 'not set up')
})
