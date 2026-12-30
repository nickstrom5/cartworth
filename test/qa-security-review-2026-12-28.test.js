// QA, 28 Dec 2026: what the review of the security, SEO and speed fixes found in the fixes themselves.
// The server is started for real with BASKET_OFFLINE=1 (src/http.js refuses every outbound request
// before it is sent) and a throwaway data folder, so nothing here reaches a retailer or Flipp.
//
// Convention: "DEFECT: …" failed on the code under review; "control: …" holds on main and must keep
// holding.
import test, { before, after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const DATA_DIR = fs.mkdtempSync(path.join(os.tmpdir(), 'cartworth-qa-review-'));
process.env.BASKET_DATA_DIR = DATA_DIR;
const { cutText, queryFrom } = await import('../src/context.js');
const { cacheKey } = await import('../src/search.js');
const { cached, peek, pruneMem } = await import('../src/cache.js');

const PORT = 47100 + Math.floor(Math.random() * 800);
const BASE = `http://127.0.0.1:${PORT}`;
let proc;

before(async () => {
  proc = spawn(process.execPath, ['--disable-warning=ExperimentalWarning', path.join(ROOT, 'server.js')], {
    env: { ...process.env, PORT: String(PORT), HOST: '127.0.0.1', BASKET_OFFLINE: '1', BASKET_DATA_DIR: fs.mkdtempSync(path.join(os.tmpdir(), 'cartworth-qa-review-srv-')), KROGER_CLIENT_ID: '', KROGER_CLIENT_SECRET: '' },
    stdio: ['ignore', 'pipe', 'pipe'],
  });
  await new Promise((resolve, reject) => {
    const t = setTimeout(() => reject(new Error('server did not start')), 15000);
    proc.stdout.on('data', (d) => /running at/.test(String(d)) && (clearTimeout(t), resolve()));
    proc.on('exit', (c) => reject(new Error(`server exited ${c}`)));
  });
});
after(() => proc?.kill());

// 99 CJK characters and an astral emoji: 101 UTF-16 units, so the 100-unit cut lands inside the emoji.
const LONG = `${'牛'.repeat(99)}🥛`;
const wellFormed = (s) => s.isWellFormed();

test('DEFECT: a query cut at 100 units never ends in half an emoji', () => {
  assert.equal(LONG.length, 101);
  const q = queryFrom(new URL(`http://x/api/search?q=${encodeURIComponent(LONG)}`));
  assert.ok(wellFormed(q), 'no lone surrogate');
  assert.ok(q.length <= 100);
  assert.equal(q, '牛'.repeat(99));
  // A lone surrogate the client sent is replaced, not passed on.
  assert.ok(wellFormed(cutText('milk\uD800', 100)));
  assert.equal(cutText('milk', 100), 'milk');
  assert.equal(cutText(`ab${'🥛'.repeat(3)}`, 5), 'ab🥛');
});

test('DEFECT: one such search does not take the server down', async () => {
  const r = await fetch(`${BASE}/api/search?q=${encodeURIComponent(LONG)}&zip=60614&stores=jewel,walmart`);
  assert.equal(r.status, 200);
  const body = await r.text();
  assert.match(body, /event: done/, 'the stream ends normally');
  const health = await fetch(`${BASE}/api/health`);
  assert.equal(health.status, 200, 'the server is still up');
});

test('control: the weekly-ads message still reaches the Sales tab when the ad service fails', async () => {
  // Offline, Flipp "fails": the visitor must read src/deals.js's own text, not "Something went wrong".
  const r = await fetch(`${BASE}/api/deals?zip=60614&stores=jewel`);
  assert.equal(r.status, 503);
  const { error } = await r.json();
  assert.match(error, /weekly ads/i);
});

test('control: a fault that is ours still answers without its internal text', async () => {
  const r = await fetch(`${BASE}/api/deals/item/-5`);
  assert.equal(r.status, 400);
  assert.deepEqual(await r.json(), { error: 'Bad item id' });
});

test('DEFECT: a query in another script, alone or mixed with Latin, gets a key of its own', () => {
  const key = (q) => cacheKey('jewel', { type: 'instacart' }, '60618', q);
  const keys = ['牛奶', '鸡蛋', 'молоко', '🥛', '🍞', '牛奶 2%', '豆腐 2%', '2%', 'milk 牛奶', 'milk'].map(key);
  assert.equal(new Set(keys).size, keys.length, keys.join('\n'));
  // A lone surrogate does not throw.
  assert.doesNotThrow(() => key('牛奶\uD800'));
});

// Raised whenever a price is read differently (the notes beside it in src/search.js).
const V = /^const CACHE_VERSION = (\d+);/m.exec(fs.readFileSync(path.join(ROOT, 'src/search.js'), 'utf8'))[1];

test('control: Latin queries keep plain keys, accented or not', () => {
  const key = (q) => cacheKey('jewel', { type: 'instacart' }, '60618', q);
  assert.equal(key('milk'), `search:v${V}:jewel:instacart:60618:milk`);
  assert.equal(key('Whole Milk'), `search:v${V}:jewel:instacart:60618:whole milk`);
  assert.equal(key('café'), key('cafe'));
  assert.equal(key('jalapeño peppers'), key('jalapeno peppers'));
  assert.equal(cacheKey('jewel', { type: 'instacart' }, '60618', 'milk', 60), `search:v${V}:jewel:instacart:60618:milk:n60`);
});

test('DEFECT: in-memory copies are dropped on the same schedule as the disk copies', async () => {
  const MIN = 60_000;
  const DAY = 24 * 60 * MIN;
  const search = 'search:v20:jewel:instacart:60618:qa-prune';
  const adSearch = 'flipp:v2:search:60618:qa-prune';
  const other = 'dir:v1:60618:qa-prune';
  await cached(search, 20 * MIN, async () => ({ n: 1 }), { persist: false });
  await cached(adSearch, 60 * MIN, async () => ({ n: 2 }), { persist: false });
  await cached(other, 3 * DAY, async () => ({ n: 3 }), { persist: false });
  const now = Date.now();
  pruneMem({ now: now + 3 * DAY });
  assert.ok(peek(search), 'a search answer is kept up to 4 days after it expired');
  pruneMem({ now: now + 5 * DAY });
  assert.equal(peek(search), undefined, 'and dropped after');
  assert.ok(peek(adSearch), 'a weekly-ad search is kept up to 8 days');
  pruneMem({ now: now + 9 * DAY });
  assert.equal(peek(adSearch), undefined);
  assert.ok(peek(other), 'anything else is kept 31 days after it expired');
  pruneMem({ now: now + 3 * DAY + 32 * DAY });
  assert.equal(peek(other), undefined);
});
