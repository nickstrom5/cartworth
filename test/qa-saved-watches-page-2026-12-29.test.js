// QA round of 29 Dec 2026: the watch card and its form on a day a fluid-ounce watch is answered by weight.
//
// Salsa, sour cream and shrimp trays were measured in fluid ounces until this round, so watches saved before it are answered by
// weight now (bestForWatch in shared/compare.js). The page is the real one in headless Chrome (test/helpers/browser.js), /api is
// answered here. The first version of the fix turned a quart watch into a pound watch and left its target at $10: "at your
// target" for sour cream at $6.65 a pound.
import test, { before, after } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { SKIP, startAppServer, launchBrowser, openApp, seedStorage } from './helpers/browser.js';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const fx = JSON.parse(fs.readFileSync(path.join(ROOT, 'test/fixtures/app-behaviour.json'), 'utf8'));
const KEY = 'cartworth:v1:watches';
const NAME = 'Tofutti Sour Cream, Milk Free, Imitation'; // Jewel-Osco, 12 oz, $4.99

const store = (size, price, ounces) => ({ key: 'jewel:1', name: NAME, size, price, unitPerBase: price / ounces, priceBasis: 'online' });
const result = (dim, s) => ({ dim, stores: { jewel: s }, errors: {}, best: { storeId: 'jewel', storeName: 'Jewel-Osco', unitPerBase: s.unitPerBase } });
const watch = (extra) => ({
  id: 'w-sour', query: NAME, label: 'sour cream', include: [], exclude: [], dim: 'volume', displayUnit: 'qt', target: 10, points: [],
  createdAt: Date.now() - 9 * 86400e3, lastChecked: Date.now(), lastError: null, result: result('weight', store('12 oz', 4.99, 12)), ...extra,
});

let srv;
let browser;
let page;
let answer;
before(async () => {
  if (SKIP) return;
  srv = await startAppServer({
    api: {
      'GET /api/state': { version: 2, app: 'cartworth', stateless: true, catalog: { storeCount: 119, coreStoreIds: [], stores: [] }, defaults: {}, limits: {}, counts: { products: 0, observations: 0 }, health: {} },
      'GET /api/directory': fx.directory,
      'GET /api/locations': {},
      'GET /api/deals': { deals: [], flyers: [] },
      'POST /api/watch/check': () => answer,
    },
  });
  browser = await launchBrowser();
  page = browser.page;
});
after(async () => {
  await browser?.close();
  await srv?.close();
});

const open = async (w) => {
  await page.viewport(1280, 900);
  await openApp(page, srv.origin, { storage: { ...seedStorage({ zip: fx.zip, stores: fx.stores }), [KEY]: JSON.stringify([w]) }, hash: '#/watch' });
  await page.waitFor(`/best right now/i.test(document.body.innerText)`, { what: 'the watch card' });
};
const card = () => page.eval(`document.querySelector('.watch-grid .wcard').innerText.replace(/\\s+/g, ' ')`);
const saved = () => page.eval(`(() => { const w = JSON.parse(localStorage.getItem('${KEY}'))[0]; return { dim: w.dim, unit: w.displayUnit, target: w.target }; })()`);
const press = (label) => page.eval(`document.querySelector('.wcard button[aria-label="${label}"]').click()`);
const form = () => page.eval(`(() => { const f = document.querySelector('.wcard form'); return { target: f.querySelector('input[inputmode="decimal"]').value, unit: f.querySelector('select').value, units: [...f.querySelectorAll('option')].map((o) => o.value) }; })()`);
const save = async () => {
  await page.eval(`document.querySelector('.wcard form button[type="submit"]').click()`);
  await page.waitFor(`!document.querySelector('.wcard form')`, { what: 'the form to close' });
};
const set = (selector, value, event) =>
  page.eval(`(() => { const e = document.querySelector('.wcard form ${selector}'); e.value = ${JSON.stringify(value)}; e.dispatchEvent(new Event('${event}', { bubbles: true })); })()`);

test('DEFECT: a watch in quarts, answered by weight, is shown per ounce with its target converted', { skip: SKIP }, async () => {
  await open(watch());
  const text = await card();
  assert.match(text, /41\.6¢ ?\/oz/, text);
  assert.match(text, /target 31\.3¢/, text);
  assert.doesNotMatch(text, /at\/below target|\/qt/, text);
});

test('DEFECT: opening its form and pressing Save changes neither the unit nor the target', { skip: SKIP }, async () => {
  await open(watch());
  await press('Edit');
  assert.deepEqual(await form(), { target: '0.3125', unit: 'oz', units: ['oz', 'lb', 'kg'] });
  await save();
  assert.deepEqual(await saved(), { dim: 'volume', unit: 'qt', target: 10 });
  assert.doesNotMatch(await card(), /at\/below target/);
});

test('DEFECT: a unit and target chosen there are saved, and stay true when fluid ounces are back', { skip: SKIP }, async () => {
  await open(watch());
  await press('Edit');
  await set('select', 'lb', 'change');
  await set('input[inputmode="decimal"]', '7', 'input');
  await save();
  assert.deepEqual(await saved(), { dim: 'volume', unit: 'lb', target: 7 });
  assert.match(await card(), /at\/below target \$7\.00/);
  // The next check finds it by the fluid ounce: $7 a pound is 43.8 cents an ounce.
  answer = { result: result('volume', store('12 fl oz', 5.99, 12)), points: [], checkedAt: Date.now(), error: null, suggestedUnit: 'floz' };
  await press('Re-check now');
  const text = await page.waitFor(`(() => { const t = document.querySelector('.watch-grid .wcard').innerText.replace(/\\s+/g, ' '); return /fl oz/.test(t) && t; })()`, { what: 'the new price' });
  assert.match(text, /49\.9¢ ?\/fl oz/, text);
  assert.match(text, /target 43\.8¢/, text);
  assert.deepEqual(await saved(), { dim: 'volume', unit: 'lb', target: 7 });
});

test('DEFECT: a check that ends while the form is open does not change the units it offers', { skip: SKIP }, async () => {
  await open(watch({ displayUnit: 'gal', target: 45, result: result('volume', store('12 fl oz', 4.99, 12)) }));
  await press('Edit');
  answer = { result: result('weight', store('12 oz', 4.99, 12)), points: [], checkedAt: Date.now(), error: null, suggestedUnit: null };
  await press('Re-check now');
  await page.waitFor(`/41\\.6¢ ?\\/oz/.test(document.querySelector('.wcard').innerText)`, { what: 'the price by weight' });
  assert.deepEqual(await form(), { target: '45', unit: 'gal', units: ['floz', 'qt', 'gal', 'l'] });
  await set('input[inputmode="decimal"]', '40', 'input');
  await save();
  assert.deepEqual(await saved(), { dim: 'volume', unit: 'gal', target: 40 });
  assert.match(await card(), /target 31\.3¢/);
});

test('DEFECT: a new name saves no unit when none was saved yet', { skip: SKIP }, async () => {
  await open(watch({ displayUnit: null, target: null }));
  assert.match(await card(), /41\.6¢ ?\/oz/);
  await press('Edit');
  assert.deepEqual(await form(), { target: '', unit: 'oz', units: ['oz', 'lb', 'kg'] });
  await set('input', 'the vegan one', 'input');
  await save();
  assert.match(await card(), /the vegan one/i);
  assert.deepEqual(await saved(), { dim: 'volume', unit: null, target: null });
});

test('DEFECT: a new name typed while the first check runs leaves the unit that check sets', { skip: SKIP }, async () => {
  let done;
  answer = new Promise((r) => { done = r; });
  await openApp(page, srv.origin, { storage: { ...seedStorage({ zip: fx.zip, stores: fx.stores }), [KEY]: JSON.stringify([watch({ displayUnit: null, target: null, result: null, lastChecked: null })]) }, hash: '#/watch' });
  await page.waitFor(`document.querySelector('.wcard button[aria-label="Edit"]')`, { what: 'the unchecked card' });
  await press('Edit');
  await page.waitFor(`document.querySelector('.wcard form')`, { what: 'the form' });
  done({ result: result('volume', store('12 fl oz', 4.99, 12)), points: [], checkedAt: Date.now(), error: null, suggestedUnit: 'qt' });
  await page.waitFor(`/13\\.31/.test(document.querySelector('.wcard').innerText)`, { what: 'the first price' });
  await set('input', 'the vegan one', 'input');
  await save();
  assert.deepEqual(await saved(), { dim: 'volume', unit: 'qt', target: null });
});

test('control: a watch in its own measure looks and saves as before', { skip: SKIP }, async () => {
  await open(watch({ result: result('volume', store('12 fl oz', 4.99, 12)) }));
  const text = await card();
  assert.match(text, /\$13\.31 ?\/qt/, text);
  assert.match(text, /target \$10\.00 · \$3\.31 above/, text);
  await press('Edit');
  assert.deepEqual(await form(), { target: '10', unit: 'qt', units: ['floz', 'qt', 'gal', 'l'] });
  await set('input[inputmode="decimal"]', '14', 'input');
  await save();
  assert.deepEqual(await saved(), { dim: 'volume', unit: 'qt', target: 14 });
  assert.match(await card(), /at\/below target \$14\.00/);
});
