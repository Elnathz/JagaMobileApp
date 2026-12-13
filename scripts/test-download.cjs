const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

async function check(response, fails = false) {
  const elements = { download: { hidden: true }, 'download-status': { textContent: 'APK belum tersedia' } };
  const context = {
    document: { getElementById: id => elements[id] },
    fetch: () => fails ? Promise.reject(new Error('offline')) : Promise.resolve(response),
  };
  vm.runInNewContext(fs.readFileSync('web/download.js', 'utf8'), context);
  await new Promise(resolve => setImmediate(resolve));
  return elements;
}

(async () => {
  assert.equal((await check({ ok: true })).download.hidden, false);
  assert.equal((await check({ ok: false })).download.hidden, true);
  const offline = await check(null, true);
  assert.equal(offline.download.hidden, true);
  assert.match(offline['download-status'].textContent, /belum dapat diperiksa/);
  console.log('PASS: download availability and offline fallback');
})().catch(error => { console.error(error); process.exitCode = 1; });
