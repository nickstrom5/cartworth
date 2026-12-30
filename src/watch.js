// Price-book check: given one watched item (a query plus optional include/exclude words and a
// unit dimension), find the best matching product at each of the visitor's stores.
//
// The watchlist itself is not stored here any more. A watchlist is a list of things one person
// buys, so it lives in that person's browser along with its history points; this module is a pure
// function of the request. There is no scheduler either: a server timer would be refreshing
// somebody's private list on a server that is not supposed to know it has one.
import { searchStore, withHistory, sourceFor, searchAds } from './search.js';
import { adBeatsBest, adTerms, bestForWatch, byWatchPrice, searchTextFor, suggestUnit } from '../shared/compare.js';
import { STORE_BY_ID } from '../shared/stores.js';
import { cutText } from './context.js';

function bad(message) {
  return Object.assign(new Error(message), { status: 400 });
}

function words(v) {
  if (Array.isArray(v)) return v.map((x) => cutText(String(x).trim(), 40)).filter(Boolean).slice(0, 12);
  if (typeof v === 'string') return words(v.split(','));
  return [];
}

/** Validate the watch spec the browser sent. */
export function normalizeSpec(body = {}) {
  const query = cutText(String(body.query ?? '').trim().replace(/\s+/g, ' '), 100);
  if (!query) throw bad('Enter something to watch');
  const dim = ['weight', 'volume', 'count'].includes(body.dim) ? body.dim : null;
  return { query, dim, include: words(body.include), exclude: words(body.exclude) };
}

/**
 * Check one watched item. Returns the same `result` shape the old server-side watch row stored,
 * plus a suggested display unit, and one `point` per store for the browser to append to its own
 * history. Nothing is written to the server except the impersonal product price history that
 * every search already records.
 */
export async function checkWatch(spec, ctx, { fresh = false } = {}) {
  const { query, dim, include, exclude } = normalizeSpec(spec);
  const stores = ctx.stores.filter((s) => sourceFor(s, ctx));
  if (!stores.length) throw bad('None of your stores can be priced — turn on a store that publishes prices');

  const q = searchTextFor(query);
  // This week's ads are read alongside: an ad price below every listing is kept as `ad` (adBeatsBest).
  // Never at the watch's expense: not while the server is shedding lookups (src/guard.js admitCold),
  // and given up after AD_WAIT_MS, the watch's own prices stand without it.
  const adsP = ctx.admitCold && !ctx.admitCold(['backflipp.wishabi.com'])
    ? Promise.resolve([])
    : Promise.race([
      searchAds(q, ctx).catch(() => []),
      new Promise((resolve) => setTimeout(resolve, AD_WAIT_MS, []).unref?.()),
    ]);
  const results = await Promise.all(stores.map((s) => searchStore(s, q, ctx, { fresh })));
  const byStore = {};
  const errors = {};
  const savedAt = {};
  for (const r of results) {
    if (r.status === 'error') errors[r.storeId] = r.error;
    else if (r.status === 'busy') errors[r.storeId] = r.message;
    byStore[r.storeId] = withHistory(r.items || [], { record: !r.stale });
    if (r.stale) savedAt[r.storeId] = r.savedAt ?? 0;
  }

  const best = bestForWatch(query, byStore, { dim, include, exclude, prefs: ctx });
  const now = Date.now();
  const storesOut = {};
  const points = [];
  let overall = null;
  for (const [storeId, b] of Object.entries(best.stores)) {
    const p = b.item;
    const price = p.memberPrice != null && b.unit.member ? p.memberPrice : p.price;
    storesOut[storeId] = {
      key: p.key, name: p.name, brand: p.brand, size: p.size, price,
      regularPrice: p.regularPrice, onSale: p.onSale, promo: p.promo, unitPerBase: b.unit.perBase, est: b.unit.est, member: b.unit.member,
      memberLabel: p.memberLabel, url: p.url, image: p.image, soldBy: p.soldBy, priceBasis: p.priceBasis, hist: p.hist || null,
      ...(storeId in savedAt ? { savedAt: savedAt[storeId] } : {}),
    };
    // A saved copy is not a new reading: a point stamped now would put a days-old price on today's
    // date in the watch's history, and a drop it never saw could alert.
    if (!(storeId in savedAt)) points.push({ storeId, pkey: p.key, name: p.name, price, unit: b.unit.perBase, onSale: !!p.onSale, t: now });
  }
  // The best store: cheapest, and at a tie the shelf price, exact before estimated (byWatchPrice).
  const first = Object.entries(storesOut).sort(byWatchPrice)[0];
  if (first) overall = { storeId: first[0], unitPerBase: first[1].unitPerBase };

  let suggestedUnit = null;
  // Not on a day a volume watch is answered by weight (bestForWatch): the unit is kept for good, and pounds would be wrong
  // when its fluid ounces are back.
  if (best.dim && best.dim === (dim || best.dim)) {
    const items = Object.values(byStore).flat();
    suggestedUnit = suggestUnit(best.dim, items.filter((p) => p.dim === best.dim), query);
  }

  return {
    result: {
      dim: best.dim,
      stores: storesOut,
      errors,
      best: overall ? { ...overall, storeName: STORE_BY_ID[overall.storeId]?.name } : null,
      ad: adNote(adBeatsBest(await adsP, overall && { perBase: overall.unitPerBase, dim: best.dim })),
      checkedAt: now,
    },
    points,
    suggestedUnit,
    checkedAt: now,
    error: Object.keys(best.stores).length ? null : 'No matching products found',
  };
}

/** How long a watch check waits for this week's ads before going on without them. */
const AD_WAIT_MS = 8000;

/** What a watch keeps of an ad that beats its best listing: enough to say it, nothing to rank. */
function adNote(a) {
  if (!a) return null;
  const d = a.deal;
  return { name: d.name, storeId: d.storeId, storeName: STORE_BY_ID[d.storeId]?.name || d.merchant, unitPerBase: a.perBase, terms: adTerms(d), validTo: d.validTo || null };
}
