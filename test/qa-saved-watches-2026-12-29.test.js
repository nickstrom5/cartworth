// QA round of 29 Dec 2026, the last check of the winter lists' fixes: what a saved watch finds.
//
// A product's Watch button saves the product's name and its measure, and keeps both for good. So a change to how a product is
// measured, or a name the matcher refuses, leaves a watch with nothing. The rows are the real ones (ops/coverage/qa-2026-12-29.md).
//
// Convention: "DEFECT: …" failed before the fix; "control: …" held before and must keep holding.
// Nothing here touches the network: the stores answer from rows put into this file's own cache.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const SCRATCH = process.env.BASKET_DATA_DIR || '/tmp/cartworth-qa-watches';
process.env.BASKET_DATA_DIR ||= SCRATCH;
fs.mkdirSync(SCRATCH, { recursive: true });
const DB_FILE = path.join(SCRATCH, `qa-saved-watches.${process.pid}.db`);
process.env.BASKET_DB = DB_FILE;
process.on('exit', () => {
  for (const f of [DB_FILE, `${DB_FILE}-wal`, `${DB_FILE}-shm`]) fs.rmSync(f, { force: true });
});
globalThis.fetch = async (input) => {
  throw new TypeError(`network is disabled in this suite: ${String(input?.url ?? input)}`);
};

const { cacheSet } = await import('../src/db.js');
const { cacheKey, sourceFor } = await import('../src/search.js');
const { contextFrom, cutText } = await import('../src/context.js');
const { checkWatch, normalizeSpec } = await import('../src/watch.js');
const { makeProduct } = await import('../src/normalize.js');
const { relevance, RELEVANT } = await import('../shared/match.js');
const { bestForWatch, bestPerStore, searchTextFor, watchShown } = await import('../shared/compare.js');

let seq = 0;
const row = (storeId, brand, name, sizeText, price, category) => makeProduct({ storeId, id: String(++seq), brand, name, sizeText, price, category, soldBy: 'each', available: true, priceBasis: 'shelf' });
const perStore = (rows) => {
  const by = {};
  for (const r of rows) (by[r.storeId] ||= []).push(r);
  return by;
};
const watch = (query, dim, rows, opts = {}) => bestForWatch(query, perStore(rows), { dim, prefs: { cardPrices: true }, ...opts });
const score = (q, name, category = '', brand = '') => relevance(q, { name, category, brand });
const yes = (q, name, category, brand) => assert.ok(score(q, name, category, brand) >= RELEVANT, `"${name}" should answer "${q}" (${score(q, name, category, brand).toFixed(2)})`);
const no = (q, name, category, brand) => assert.ok(score(q, name, category, brand) < RELEVANT, `"${name}" should not answer "${q}" (${score(q, name, category, brand).toFixed(2)})`);

const TJ = 'Trader Joe’s';
const chunky = () => row('traderjoes', TJ, 'Organic Thick & Chunky Salsa', '16 Oz', 3.49, 'Salsa & Hot Sauce');
const tray = () => row('marianos', 'Kroger', 'Kroger® Medium Shrimp Small Tray with Cocktail Sauce', '11 oz', 5.99, 'Prepared Shrimp');

// ---- a watch saved in fluid ounces -----------------------------------------------------------------

test('control: a salsa or shrimp tray watched in fluid ounces is still found, at the same price per ounce', () => {
  for (const [p, perOunce] of [
    [chunky(), 0.2181],
    [row('traderjoes', TJ, 'Salsa Autentica', '12 Oz', 2.49, 'Salsa & Hot Sauce'), 0.2075],
    [row('traderjoes', TJ, 'Cocktail Shrimp with Cocktail Sauce', '14 Oz', 13.99, 'Appetizers'), 0.9993],
    [tray(), 0.5445],
  ]) {
    assert.equal(p.dim, 'weight', p.name);
    assert.deepEqual(bestPerStore(p.name, perStore([p]), { dim: 'volume' }).stores, {}, p.name); // what the watch would have found
    const w = watch(p.name, 'volume', [p]);
    assert.equal(w.dim, 'weight', p.name);
    assert.equal(w.stores[p.storeId].unit.perBase.toFixed(4), perOunce.toFixed(4), p.name);
  }
});

test('control: a watch with a store left in its own measure keeps to that measure', () => {
  const jar = row('samsclub', 'Best Foods', 'Best Foods Real Mayonnaise', '64 fl oz', 12.43, 'Mayonnaise');
  const cheaper = row('groceryoutlet', 'SimplyGO', 'Simplygo Regular Mayonnaise', '30 oz', 2.99, 'Mayonnaise');
  assert.equal(jar.dim, 'volume');
  assert.equal(cheaper.dim, 'weight');
  assert.deepEqual(Object.keys(watch('mayonnaise', 'volume', [jar, cheaper]).stores), ['samsclub']);
  assert.deepEqual(Object.keys(watch('mayonnaise', 'volume', [cheaper]).stores), ['groceryoutlet']);
});

test('control: a watch is never moved to a count, nor away from a weight or a count', () => {
  // Trying every measure made an ice cream watch follow a $212.99 machine, sold by the piece.
  const machine = row('costco', 'Ninja', 'Ninja Creami XL, 11-in-1 Ice Cream Maker with 3 XL Tubs', '1 each', 212.99, 'Other Kitchen Appliances');
  assert.equal(machine.dim, 'count');
  assert.deepEqual(watch('ice cream', 'volume', [machine]).stores, {});
  const milk = row('jewel', 'Lucerne', 'Lucerne Whole Milk', '1 gal', 3.49, 'Plain Milk');
  assert.deepEqual(watch('milk', 'weight', [milk]).stores, {});
  assert.deepEqual(watch('milk', 'count', [milk]).stores, {});
  assert.deepEqual(watch('salsa', 'count', [chunky()]).stores, {});
  assert.equal(watch('milk', null, [milk]).dim, 'volume');
});

test('control: the words a watch must include or exclude hold in the second measure too', () => {
  assert.deepEqual(watch('salsa', 'volume', [chunky()], { exclude: ['organic'] }).stores, {});
  assert.deepEqual(watch('salsa', 'volume', [chunky()], { include: ['mild'] }).stores, {});
  assert.ok(watch('salsa', 'volume', [chunky()], { include: ['organic'] }).stores.traderjoes);
});

// Shown, not saved: turning a quart watch into pounds kept its target of $10, and said it had been hit (found in review).
test('control: a watch answered in the other measure is shown per ounce, with its target', () => {
  const shown = (displayUnit, target, dim) => watchShown({ displayUnit, target, result: dim && { dim } });
  assert.deepEqual(shown('gal', 45, 'weight'), { unit: 'oz', target: 45 / 128 });
  assert.deepEqual(shown('qt', 10, 'weight'), { unit: 'oz', target: 10 / 32 });
  assert.deepEqual(shown('floz', 0.3, 'weight'), { unit: 'oz', target: 0.3 });
  assert.deepEqual(shown('lb', 5, 'volume'), { unit: 'floz', target: 5 / 16 });
  // In its own measure, or with nothing found today, it is what the shopper saved.
  assert.deepEqual(shown('gal', 45, 'volume'), { unit: 'gal', target: 45 });
  assert.deepEqual(shown('gal', 45, null), { unit: 'gal', target: 45 });
  // No unit yet: the first of the measure, as before. And no price per ounce says anything about a price per dozen.
  assert.deepEqual(shown(null, null, 'weight'), { unit: 'oz', target: null });
  assert.deepEqual(shown(null, 2, null), { unit: null, target: 2 });
  assert.deepEqual(shown('dozen', 3, 'weight'), { unit: 'oz', target: null });
});

test('control: a first check answered by weight gives a fluid-ounce watch no unit to keep', async () => {
  const check = async (zip, rows) => {
    const ctx = contextFrom(new URL(`http://x/api/search?zip=${zip}&miles=25&stores=traderjoes`));
    cacheSet(cacheKey('traderjoes', sourceFor('traderjoes', ctx), zip, searchTextFor('Kikkoman Soy Sauce')), { items: rows, savedAt: Date.now() }, 900_000);
    return checkWatch({ query: 'Kikkoman Soy Sauce', dim: 'volume' }, ctx);
  };
  const byWeight = await check('60614', [row('traderjoes', 'Kikkoman', 'Kikkoman Soy Sauce', '4 lb', 10.19, 'Soy Sauces')]);
  assert.equal(byWeight.result.dim, 'weight');
  assert.equal(byWeight.suggestedUnit, null); // pounds, kept, would price the bottle below per pound
  const byVolume = await check('60615', [row('traderjoes', 'Kikkoman', 'Kikkoman Soy Sauce, All‑Purpose', '10 fl oz', 4.99, 'Soy Sauces')]);
  assert.equal(byVolume.result.dim, 'volume');
  assert.equal(byVolume.suggestedUnit, 'floz');
});

test('control: the watch check itself finds a salsa saved in fluid ounces', async () => {
  const p = chunky();
  const ctx = contextFrom(new URL('http://x/api/search?zip=60614&miles=25&stores=traderjoes'));
  cacheSet(cacheKey('traderjoes', sourceFor('traderjoes', ctx), '60614', searchTextFor(p.name)), { items: [p], savedAt: Date.now() }, 900_000);
  const r = await checkWatch({ query: p.name, dim: 'volume' }, ctx);
  assert.equal(r.error, null);
  assert.equal(r.result.dim, 'weight');
  assert.equal(r.result.stores.traderjoes.price, 3.49);
  assert.equal(r.points.length, 1);
  assert.equal(r.points[0].unit.toFixed(4), '0.2181');
});

// ---- a product under its own name --------------------------------------------------------------------

test('DEFECT: a product answers to its own full name, which is what its Watch button saves', () => {
  yes('Smoked Turkey Breast', 'Smoked Turkey Breast', 'Deli Turkey');
  yes('Peas and Carrots', 'Peas and Carrots', 'Frozen Mixed Vegetables');
  // The brand is often part of the name, and as often not.
  yes('Fresh Thyme Peas and Carrots', 'Peas and Carrots', 'Frozen Mixed Vegetables', 'Fresh Thyme');
});

test('DEFECT: a name longer than the 100 characters a watch keeps is still its own', () => {
  const chowder = 'Member’s Mark Shrimp & Corn Chowder Generous Amounts Of Tender Shrimp And Corn With Sweet Red Peppers And Diced Potatoes In A Creamy Tomato Broth With Sauteed Onions And Garlic Seasoned With A Cajun Spice Blend';
  const { query } = normalizeSpec({ query: chowder });
  assert.equal(query, cutText(chowder, 100));
  assert.ok(query.length > 98 && query.length <= 100, String(query.length));
  yes(query, chowder, 'Prepared Soups', 'Member’S Mark');
  // A shorter beginning of a name is a search like any other.
  assert.equal(score('Member’s Mark Shrimp & Corn Chowder Generous Amounts Of Tender', chowder, 'Prepared Soups', 'Member’S Mark') < 1, true);
});

test('control: the rules for a food still hold for one- and two-word names, other foods and other aisles', () => {
  no('turkey breast', 'Smoked Turkey Breast', 'Deli Turkey');
  no('sweet potatoes', 'Sweet Potatoes', 'Canned Yams');
  no('pumpkin spice latte', 'Pumpkin Spice Latte', 'Candles', 'Yankee Candle');
  yes('pumpkin spice latte candle', 'Pumpkin Spice Latte Candle', 'Candles', 'Yankee Candle');
});

test('control: the words left out of a search win over a product’s own name', () => {
  const p = { name: 'Smoked Turkey Breast', category: 'Deli Turkey' };
  assert.equal(relevance('Smoked Turkey Breast', p, { exclude: ['smoked'] }), 0);
  assert.equal(relevance('Smoked Turkey Breast', p, { include: ['organic'] }), 0);
  // ...and a store's own order still counts.
  assert.ok(relevance('Smoked Turkey Breast', { ...p, rank: 9, total: 10 }) < relevance('Smoked Turkey Breast', { ...p, rank: 0, total: 10 }));
});

// ---- jars, and white chocolate, asked for by name ------------------------------------------------------

test('control: cocktail onions, sushi ginger and preserved cabbage are found in their jars', () => {
  yes('cocktail onions', 'Mezzetta Cocktail Onions', 'Pickled Vegetables', 'Mezzetta');
  yes('cocktail onions', 'Sacla’ Italia Cocktail Onions', 'Pickled Onion', 'Sacla');
  yes('sour cocktail onions', 'Rouses Premium Sour Cocktail Onions', 'Pickled Onion', 'Rouses');
  yes('sushi ginger', 'The Ginger People Sushi Ginger', 'Pickled Ginger', 'The Ginger People');
  yes('gari ginger', 'Wel-Pac Sushi Ginger, Gari', 'Pickled Ginger', 'Wel-Pac');
  yes('preserved cabbage', 'Fan Sao Guang Kohlrabi Preserved Cabbage', 'Pickled Vegetables', 'Fan Sao Guang');
});

test('DEFECT: a jar is not the fresh vegetable', () => {
  no('onions', 'Mezzetta Cocktail Onions', 'Pickled Vegetables', 'Mezzetta');
  no('ginger', 'The Ginger People Sushi Ginger', 'Pickled Ginger', 'The Ginger People');
  no('cabbage', 'Fan Sao Guang Kohlrabi Preserved Cabbage', 'Pickled Vegetables', 'Fan Sao Guang');
});

test('control: a tomato and shrimp cocktail is the drink, and white chocolate is sold to bake with', () => {
  yes('tomato and shrimp cocktail', 'Camaronazo Tomato & Shrimp Cocktail, Original', 'Vegetable Juice', 'Camaronazo');
  no('shrimp cocktail', 'Camaronazo Tomato & Shrimp Cocktail, Original', 'Vegetable Juice', 'Camaronazo');
  yes('white chocolate', 'Ghirardelli Premium White Chocolate Baking Bar', 'Baking Bars', 'Ghirardelli');
  yes('white chocolate', 'Baker’s White Chocolate Premium Baking Bar', 'Baking Bars', 'Baker’s');
  no('chocolate', 'Ghirardelli Premium White Chocolate Baking Bar', 'Baking Bars', 'Ghirardelli');
});

// ---- the word "constructor" ----------------------------------------------------------------------------

test('DEFECT: a product or a search with the word "constructor" does not stop the comparison', () => {
  // The matcher looks words up in its tables, and every object has a "constructor" of its own.
  for (const q of ['constructor', 'constructor set', 'milk constructor', 'toy constructor set']) assert.equal(typeof score(q, 'Lucerne Whole Milk', 'Plain Milk'), 'number', q);
  const milk = row('jewel', 'Lucerne', 'Lucerne Whole Milk', '1 gal', 3.49, 'Plain Milk');
  const toy = row('jewel', '', 'Wooden Constructor Set', '1 each', 49.99, 'Building Toys'); // made up: no captured product has the word
  assert.equal(watch('milk', null, [toy, milk]).stores.jewel.item.price, 3.49);
});

test('DEFECT: an answer saved by the version before does not decide what a watch measures', async () => {
  // Trader Joe's cannot be reached (this file has no network). Its answer of 30 hours ago still said "16 fl oz", and one such
  // store was enough to hide Whole Foods' cheaper jar, which is weighed.
  const ctx = contextFrom(new URL('http://x/api/search?zip=60615&miles=25&stores=traderjoes,wholefoods'));
  const key = (id) => cacheKey(id, sourceFor(id, ctx), '60615', searchTextFor('salsa'));
  const old = { ...chunky(), dim: 'volume', size: '16 fl oz', unit: { volume: { perBase: 3.49 / 16, est: false } } };
  cacheSet(key('traderjoes').replace(/^search:v\d+/, 'search:v20'), { items: [old], savedAt: Date.now() - 30 * 3600e3 }, -30 * 3600e3);
  cacheSet(key('wholefoods'), { items: [row('wholefoods', '365', 'Organic Thick & Chunky Mild Salsa', '16 oz', 3.29, 'Salsa')], savedAt: Date.now() }, 900_000);
  const r = await checkWatch({ query: 'salsa', dim: 'volume' }, ctx);
  assert.deepEqual(Object.keys(r.result.stores), ['wholefoods']);
  assert.ok(r.result.errors.traderjoes);
});
