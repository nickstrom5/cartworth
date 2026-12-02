// QA round of 22 Nov - 2 Dec 2026: what the live site and a fresh run of the Thanksgiving core list
// showed (22 Nov), and the backlog reports three offline investigators verified against the cached
// answers. One section per fix; the rows are the real ones, from ops/coverage/qa-2026-12-02.md.
//
// Convention: "DEFECT: …" failed before the fix; "control: …" held before and must keep holding.
// Nothing here touches the network.
import test from 'node:test';
import assert from 'node:assert/strict';
import { makeProduct } from '../src/normalize.js';
import { parseSize } from '../shared/units.js';
import { relevance, RELEVANT } from '../shared/match.js';
import { bestPerStore, standings, savingsClaim } from '../shared/compare.js';
import { importPublic } from './helpers/browser-modules.js';

const { savingsLine } = await importPublic('js/views/compare.js');

let seq = 0;
const row = (storeId, name, sizeText, price, extra = {}) => makeProduct({ storeId, id: String(++seq), name, sizeText, price, soldBy: 'each', ...extra });
const answer = (q, results) => {
  const best = bestPerStore(q, results, { prefs: { cardPrices: true } });
  const rows = standings(best.stores);
  const claim = rows.length > 1 ? savingsClaim(best.stores[rows[0].storeId], best.stores[rows[1].storeId]) : null;
  return { best, rows, claim };
};
// The plain shape savingsClaim accepts: { product, perBase, est, slug }.
const side = (storeId, perBase, o = {}) => ({ product: { storeId, priceBasis: o.basis || 'shelf' }, perBase, est: !!o.est, slug: !!o.slug });

// ---- A figure read from a listing's slug is "est.", not a rough estimate ----------------------------

test('DEFECT: two pie crusts priced from their slugs, 40% apart, are not "about the same"', () => {
  // app.cartworth.app, ZIP 60618, "pie crust", 22 Nov 2026: Woodman's 7.93¢/oz est. was "About the same
  // as ALDI (estimated price), so no saving is claimed", and ALDI's 13.3¢ row was badged "≈ same".
  const a = answer('pie crust', {
    woodmans: [row('woodmans', 'Food Club 9 Inch Regular Pie Crusts', '2 each', 1.19, { url: 'https://shopwoodmans.com/store/woodmans-food-markets/products/34114300-food-club-frozen-pie-shells-15-oz' })],
    aldi: [row('aldi', 'Bake House Creations Pie Crusts - 2 Count', '2 ct', 1.88, { url: 'https://www.aldi.us/store/aldi/products/31794298-bake-house-creations-pie-crust-14-1-oz' })],
    traderjoes: [row('traderjoes', 'Pie Crusts', '22 oz', 4.49)],
    marianos: [row('marianos', 'Kroger Pie Crusts', '14.1 oz', 2.45, { priceBasis: 'online' })],
    jewelosco: [row('jewelosco', 'Pillsbury Refrigerated Pie Crusts', '14.1 oz', 4.13, { priceBasis: 'online' })],
  });
  assert.equal(a.best.dim, 'weight');
  assert.deepEqual(a.rows.slice(0, 2).map((r) => [r.storeId, r.est, r.verdict]), [['woodmans', true, 'best'], ['aldi', true, 'dearer']]);
  assert.equal(a.claim.kind, 'ahead');
  assert.equal(a.claim.text, 'Less than the next-best store, {store} (estimated price)');
  // No spread is drawn around a slug figure either.
  assert.equal(a.rows[0].low, a.rows[0].perBase);
  assert.equal(a.rows[0].high, a.rows[0].perBase);
});

test('DEFECT: a slug figure against a stated price is said in words, from 1%, and never as a number', () => {
  // Same basis: as two stated prices would be 'exact', without the figure.
  const c = savingsClaim(side('walmart', 1.36 / 16, { est: true, slug: true }), side('traderjoes', 3.27 / 16));
  assert.equal(c.kind, 'ahead');
  assert.equal(c.text, 'Less than the next-best store, {store} (shelf price)');
  assert.equal(c.pct, undefined);
  // Under 1% the two are the same price.
  assert.equal(savingsClaim(side('walmart', 0.1, { est: true, slug: true }), side('aldi', 0.1004, { est: true, slug: true })).kind, 'close');
  // Across bases only the basis's own spread counts: ALDI's $2.13/lb against Fry's $2.99 online (29%)
  // is ahead, against $2.45 online (13%, inside the online markup) it is not.
  assert.equal(savingsClaim(side('aldi', 2.13 / 16, { est: true, slug: true }), side('frys', 2.99 / 16, { basis: 'online' })).kind, 'ahead');
  assert.equal(savingsClaim(side('aldi', 2.13 / 16, { est: true, slug: true }), side('frys', 2.45 / 16, { basis: 'online' })).kind, 'close');
  // Walmart's chain-wide dozen of rolls (8.75¢) against Kroger's online 14¢: ahead; against 12¢: close.
  assert.equal(savingsClaim(side('walmart', 0.0875, { est: true, slug: true, basis: 'national' }), side('kroger', 0.14, { est: true, slug: true, basis: 'online' })).kind, 'ahead');
  assert.equal(savingsClaim(side('walmart', 0.0875, { est: true, slug: true, basis: 'national' }), side('kroger', 0.12, { est: true, slug: true, basis: 'online' })).kind, 'close');
});

test('control: a typical-weight estimate keeps its 30% either way', () => {
  // ALDI's 3 lb bag of onions at 80¢/lb against Trader Joe's onion priced each (est. $1.10/lb), 28% apart.
  assert.equal(savingsClaim(side('aldi', 0.8 / 16), side('traderjoes', 1.1 / 16, { est: true })).kind, 'close');
  assert.equal(savingsClaim(side('aldi', 0.8 / 16, { est: true }), side('traderjoes', 1.1 / 16, { est: true })).kind, 'close');
  assert.equal(savingsClaim(side('aldi', 0.5 / 16), side('traderjoes', 1.1 / 16, { est: true })).kind, 'ahead');
  // And two stated shelf prices still get the figure.
  assert.equal(savingsClaim(side('aldi', 0.25), side('jewelosco', 0.3)).kind, 'exact');
});

test('DEFECT: the website says the same through its own row shape', () => {
  // A Compare-view row: product fields plus cmp, cmpEst and cmpSlug for the chosen dimension.
  const view = (storeId, cmp, o = {}) => ({ storeId, cmp, cmpEst: !!o.est, cmpSlug: !!o.slug, priceBasis: o.basis || 'shelf', name: 'Pie Crusts', unit: { count: { perBase: 1, est: false }, weight: { perBase: cmp, est: !!o.est, ...(o.slug ? { slug: true } : {}) } } });
  const w = view('woodmans', 0.0793, { est: true, slug: true });
  const al = view('aldi', 0.133, { est: true, slug: true });
  const s = savingsLine(w, al, 'oz');
  assert.match(s, /^Less than the next-best store, .* \(estimated price\)$/);
  assert.deepEqual(standings({ woodmans: w, aldi: al }).map((r) => r.verdict), ['best', 'dearer']);
  // A typical-weight estimate through the same shape is still close.
  assert.match(savingsLine(view('aldi', 0.05), view('traderjoes', 0.06875, { est: true }), 'lb'), /^About the same as /);
});

// ---- A package price alone on both shelves (flagLoneBargains) ---------------------------------------

const each = (storeId, name, sizeText, price, extra = {}) => makeProduct({ storeId, id: String(++seq), name, sizeText, soldBy: 'each', price, url: `https://x/products/${seq}-x`, ...extra });
const byLb = (storeId, name, price, extra = {}) => makeProduct({ storeId, id: String(++seq), name, sizeText: 'per lb', soldBy: 'lb', price, url: `https://x/products/${seq}-per-lb`, ...extra });
const winner = (q, results) => { const a = answer(q, results); return { best: a.best, top: a.best.stores[a.rows[0].storeId].item }; };

// Detroit 48202, "celery": Kroger's "Celery Sticks", stated 1 lb, at 29c beside its own $2.89-$3.99.
const detroit = (sticks = {}) => ({
  kroger: [
    each('kroger', 'Celery Sticks', '1 lb', 0.29, { category: 'Celery', ...sticks }),
    each('kroger', 'Kroger Celery Hearts', '16 oz', 3.99, { category: 'Celery' }),
    each('kroger', 'Organic Celery', '16 oz', 2.99, { category: 'Celery' }),
    each('kroger', 'Private Selection Long Celery Sticks', '16 oz', 3.39, { category: 'Celery' }),
    each('kroger', 'Fresh Cut In Store Diced Celery', '10 oz', 3.99, { category: 'Celery' }),
    each('kroger', 'DANDY Celery Stick 4in 8oz', '8 oz', 2.89, { category: 'Celery' }),
  ],
  aldi: [each('aldi', 'Celery, each', '1 lb container', 0.95, { category: 'Celery' })],
  meijer: [each('meijer', 'Celery Hearts', '16 oz', 2.49, { category: 'Celery' })],
  walmart: [each('walmart', 'Marketside Celery Sticks', '16 oz', 2.97, { category: 'Celery' })],
  costco: [each('costco', 'Organic Celery Sticks, 2.5 lbs', '2.5 lb', 7.45, { category: 'Celery' })],
});

test('DEFECT: a pound of celery sticks at 29c, alone on its own shelf and among the stores, is not the best price', () => {
  const results = detroit();
  const { best, top } = winner('celery', results);
  assert.equal(results.kroger[0].implausible?.lone, true);
  assert.equal(results.kroger[0].implausible.unconfirmed, true);
  assert.equal(results.kroger[0].implausible.direction, 'low');
  assert.equal(top.storeId, 'aldi');
  assert.equal(best.stores.kroger.item.name, 'Organic Celery', "Kroger's answer is its next row");
});

test('control: the same row with a regular price, a sale flag or a card price is a markdown and stands', () => {
  for (const extra of [{ regularPrice: 2.99 }, { onSale: true }]) {
    const results = detroit(extra);
    assert.equal(winner('celery', results).top.storeId, 'kroger', JSON.stringify(extra));
    assert.equal(results.kroger[0].implausible, undefined);
  }
  assert.equal(winner('celery', detroit({ price: 2.49, memberPrice: 0.29 })).top.storeId, 'kroger');
});

test('control: a cheap pack that another store comes near stands (10 lb of potatoes at $1.99)', () => {
  const r = { category: 'Russet Potatoes' };
  const results = {
    albertsons: [
      each('albertsons', "Farmer's Promise Russet Potatoes 10lb", '10 lb', 1.99, r),
      each('albertsons', 'Signature Farms Potatoes, Russet', '5 lb', 3.99, r),
      each('albertsons', 'O Organics Russet Potatoes', '3 lb', 4.99, r),
      each('albertsons', 'Russet Potatoes Bag', '5 lb', 4.49, r),
      each('albertsons', 'Green Giant Russet Potatoes', '5 lb', 4.99, r),
    ],
    safeway: [each('safeway', 'Russet Potato Bag', '10 lb', 2.49, r)],
    walmart: [each('walmart', 'Russet Potatoes', '5 lb', 2.47, r)],
    aldi: [each('aldi', 'Baking Potatoes', '5 lb', 1.99, r)],
  };
  assert.equal(winner('russet potatoes', results).top.storeId, 'albertsons');
  assert.equal(results.albertsons[0].implausible, undefined);
});

test('control: a price per pound stands on itself (a 49c/lb bird beside $1.99 birds)', () => {
  const t = { category: 'Whole Turkey' };
  const results = {
    giant: [byLb('giant', 'Shady Brook Farms Young Turkey Frozen', 0.49, t), byLb('giant', 'Butterball Whole Turkey', 1.99, t), byLb('giant', "Nature's Promise Young Turkey Fresh", 2.49, t), byLb('giant', 'Butterball Fresh Whole Turkey', 2.29, t), byLb('giant', 'Plainville Farms Young Turkey', 2.99, t)],
    safeway: [byLb('safeway', 'Signature Farms Whole Turkey', 0.99, t)],
    walmart: [byLb('walmart', 'Butterball Frozen Whole Turkey', 0.97, t)],
    costco: [byLb('costco', 'Fresh Tom Turkey', 1.23, t)],
  };
  assert.equal(winner('whole turkey', results).top.storeId, 'giant');
  assert.equal(results.giant[0].implausible, undefined);
});

test('control: too short a shelf, too few stores, or a row inside the bounds is not judged', () => {
  const short = detroit();
  short.kroger = short.kroger.slice(0, 4); // the sticks and three others
  assert.equal(winner('celery', short).top.storeId, 'kroger');
  const few = detroit();
  delete few.walmart; delete few.costco; // two other stores
  assert.equal(winner('celery', few).top.storeId, 'kroger');
  const own = detroit({ price: 1.19 }); // 0.40 of Kroger's next ($2.99)
  winner('celery', own);
  assert.equal(own.kroger[0].implausible, undefined);
  const near = detroit({ price: 0.69 }); // 0.23 of its own shelf, but 0.73 of ALDI's 95c
  assert.equal(winner('celery', near).top.storeId, 'kroger');
  assert.equal(near.kroger[0].implausible, undefined);
});

// ---- Kroger's "Tender & Juicy" bird is frozen --------------------------------------------------------

const krogerBird = (category) => ({ name: 'Kroger® Tender & Juicy Premium Young Turkey (20-24 lbs) - Limit 5 at sale retail', brand: 'Kroger', category, soldBy: 'lb' });

test("DEFECT: Kroger's Tender & Juicy bird does not answer a fresh turkey, whatever the aisle", () => {
  // Fred Meyer filed it under plain Whole Turkey; at $0.99/lb it was the best fresh turkey in Seattle,
  // Boise and Portland. Dillons, King Soopers, QFC and Ralphs file the same listing as frozen.
  for (const q of ['fresh turkey', 'fresh whole turkey', 'fresh young turkey']) {
    assert.ok(relevance(q, krogerBird('Whole Turkey')) < RELEVANT, q);
    assert.ok(relevance(q, krogerBird('Frozen Whole Turkey')) < RELEVANT, q);
  }
});

test('control: it still answers turkey and whole turkey, and fresh birds and other makers still answer fresh turkey', () => {
  for (const q of ['turkey', 'whole turkey']) assert.ok(relevance(q, krogerBird('Whole Turkey')) >= RELEVANT, q);
  assert.ok(relevance('frozen turkey', krogerBird('Frozen Whole Turkey')) >= RELEVANT);
  for (const p of [
    { name: 'Kroger® Fresh Young Turkey (10-14 lb)', brand: 'Kroger', category: 'Whole Turkey' },
    { name: 'Jennie-O Whole Fresh Turkey (16-20 lb)', brand: 'Jennie-O', category: 'Whole Turkey' },
    { name: 'Butterball Premium Tender and Juicy Young Turkey', brand: 'Butterball', category: 'Whole Turkey' },
    { name: 'JENNIE-O Tender & Juicy Young Turkey', brand: 'JENNIE-O', category: 'Whole Turkey' },
  ]) assert.ok(relevance('fresh turkey', p) >= RELEVANT, p.name);
});

// ---- A club's case of pound boxes of butter, by Instacart's pack line --------------------------------

const club = (storeId, name, sizeText, packText, price, category, url) => makeProduct({ storeId, id: String(++seq), name, sizeText, packText, price, soldBy: 'each', category, url });
const perLb = (p) => (p.unit.weight ? Math.round(p.unit.weight.perBase * 1600) / 100 : null);

test("DEFECT: Sam's Club's Member's Mark butter, one box stated, four by the pack line, is four pounds", () => {
  // Cheyenne 82001: King Soopers' $3.79/lb led butter where Sam's is $3.09/lb.
  const unsalted = club('samsclub', "Member's Mark Unsalted Sweet Cream Butter", '16 oz', '4 x 16 oz', 12.37, 'Unsalted Butter', 'https://www.instacart.com/products/20558479-daily-chef-sweet-cream-butter?retailerSlug=sams-club');
  assert.equal(unsalted.base, 64);
  assert.equal(unsalted.sizeConflict, null);
  assert.equal(perLb(unsalted), 3.09);
  const salted = club('samsclub', "Member's Mark Salted Sweet Cream Butter", '16 oz', '4 x 16 oz', 11.88, 'Salted Butter', 'https://www.instacart.com/products/20207069-member-s-mark-salted-sweet-cream-butter-1-lb?retailerSlug=sams-club');
  assert.equal(salted.base, 64);
  assert.equal(perLb(salted), 2.97);
  const lol = club('bjs', 'Land O Lakes Salted Butter', '16 oz', '3 x 16 oz', 15.29, 'Salted Butter', 'https://www.instacart.com/products/1-land-o-lakes-salted-butter-16-oz?retailerSlug=bjs');
  assert.equal(lol.base, 48);
  assert.equal(perLb(lol), 5.1);
});

test("control: sticks, other aisles, supermarkets and long lines stay in conflict; no line, no pack", () => {
  const conflicted = [
    club('samsclub', "Member's Mark Salted Butter Sticks", '4 oz', '4 x 4 oz', 11.64, 'Salted Butter', 'https://www.instacart.com/products/19543779-member-s-mark-salted-butter-sticks?retailerSlug=sams-club'),
    club('samsclub', "Member's Mark Western Style Butter Sticks", '4 oz', '16 x 4 oz', 11.64, 'Salted Butter', 'https://www.instacart.com/products/19535067-member-s-mark-western-butter-sticks?retailerSlug=sams-club'),
    club('fredmeyer', 'Kroger Salted Butter Sticks', '16 oz', '8 x 16 oz', 3.89, 'Salted Butter', 'https://www.instacart.com/products/1-kroger-salted-butter-sticks?retailerSlug=fred-meyer'),
    club('samsclub', "Member's Mark Creamy Peanut Butter Spread", '80 oz', '2 x 80 oz', 14.98, 'Peanut Butter', 'https://www.instacart.com/products/1-member-s-mark-creamy-peanut-butter?retailerSlug=sams-club'),
    club('samsclub', "Member's Mark Salted Sweet Cream Butter", '16 oz', '8 x 16 oz', 11.88, 'Salted Butter', 'https://www.instacart.com/products/1-member-s-mark-salted-butter?retailerSlug=sams-club'),
  ];
  for (const p of conflicted) {
    assert.ok(p.sizeConflict, `${p.storeId} ${p.name} ${p.sizeText}: conflict expected`);
    assert.equal(p.unit.weight, undefined, p.name);
  }
  const lone = club('samsclub', "Member's Mark Salted Sweet Cream Butter Sticks", '16 oz', null, 12.37, 'Salted Butter', 'https://www.instacart.com/products/18017584-member-s-mark-salted-sweet-cream-butter-sticks-each?retailerSlug=sams-club');
  assert.equal(lone.base, 16);
  assert.equal(perLb(lone), 12.37);
});

// ---- "1 per lb" is a price per pound -----------------------------------------------------------------

test('DEFECT: "1 per lb" and "1 per pound" are a price per pound', () => {
  for (const t of ['1 per lb', '1 per pound', 'per lb', 'priced per lb']) assert.equal(parseSize(t)?.perWeight, true, t);
  // Providence 02908: Stop & Shop's loose celery sticks at $1.19 had no size, and Stop & Shop was
  // shown at $3.59/lb on a bag; it is #2 at $1.19/lb behind ALDI's 95c.
  const sticks = makeProduct({ storeId: 'stopandshop', id: String(++seq), name: 'Store Brand Loose Celery Sticks', sizeText: '1 per lb', price: 1.19, soldBy: 'each', category: 'Celery' });
  assert.equal(sticks.unit.weight?.perBase, 1.19 / 16);
  assert.ok(!sticks.unit.weight.est);
  // A weight range in a bird's name under "1 per lb" is the bird's, not a second size.
  const bird = makeProduct({ storeId: 'stopandshop', id: String(++seq), name: "Nature's Promise 10-16 Lb Young Turkey", sizeText: '1 per lb', price: 2.99, soldBy: 'each', category: 'Whole Turkey' });
  assert.equal(bird.sizeConflict, null);
  assert.equal(bird.unit.weight?.perBase, 2.99 / 16);
});

test('control: a pound, a piece and a pack are not prices per pound', () => {
  assert.equal(parseSize('1 lb').base, 16);
  assert.ok(!parseSize('1 lb').perWeight);
  assert.equal(parseSize('1 each').dim, 'count');
  assert.equal(parseSize('1 ct').dim, 'count');
  assert.ok(!parseSize('2 per pack')?.perWeight);
});
