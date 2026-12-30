// Runs a product search across stores. Each store is independent: one slow or broken site never
// blocks the others. Results are cached briefly so repeat searches are instant.
import { createHash } from 'node:crypto';
import * as instacart from './adapters/instacart.js';
import * as wholefoods from './adapters/wholefoods.js';
import * as traderjoes from './adapters/traderjoes.js';
import * as kroger from './adapters/kroger.js';
import * as flipp from './adapters/flipp.js';
import { cached, peek, peekStale, MIN } from './cache.js';
import { STORE_BY_ID, storeForMerchant } from '../shared/stores.js';
import { normalize, relevance } from '../shared/match.js';
import { storeZip, snapRadius } from './context.js';
import { outsideRadius, sourceHosts } from './directory.js';
import { withStallTimeout, mapLimit } from './http.js';
import { dedupeDeals } from './deals.js';
import { recordProducts, historyStats } from './history.js';

const STORE_TIMEOUT = 35000;
// Bump when adapter parsing changes so cached results from older parsing are ignored.
// v6: Whole Foods multi-buys are divided by their multiple and multipack sizes keep their pack
// count; Instacart drops a product-name size clause that contradicts the stated size; a price of
// 0 is dropped everywhere. Every one of those changes a PRICE, so serving a v5 entry would show
// the old wrong number for up to three days.
// v7: a canonical (chain-wide) storefront's location is withheld (instacart.js publicLocation), so
// a v6 entry still carries Walmart's Antioch, CA address and its 1,801-mile distance — which the
// radius check below would then read as "too far" and throw Walmart's real chain-wide prices away.
// v8: "M oz, N ct" is the package unless the name counts containers (shared/units.js), and a row
// whose own Instacart unit line contradicts its size is a sizeConflict (normalize.js
// unitLineConflict). Both change a headline price, so v7 entries must not be served.
// v9: Whole Foods sale dates are calendar days (shared/deals.js wallClock); a v8 entry dropped a
// sale price at 7 pm Central on the sale's last day and showed the regular price instead; and
// eggnog and buttermilk are liquids (shared/units.js), compared per gallon, not per pound; and the
// Christmas- and St. Patrick's-run matcher fixes (Ocean Spray, candy canes, holiday decor, flavoured
// waters, corned beef hash, baby vegetables) change which listing wins.
// v10: a size found only at the END of an Instacart slug is the stated size repeating itself, not
// confirmation (normalize.js slugConfirms); a v9 entry priced a half gallon as 2 gal, $1.50/gal.
// v11: juice-flavoured drinks (SunnyD citrus punch) are not juice, and "from concentrate" juice is.
// v12: "<thing> a la <style>" is a prepared dish (Chicken a la King is not chicken).
// v13: a "Dried/Frozen Bananas" category no longer makes a snack the shopper's bananas; -ade drinks
// are not juice.
// v14: supplements named after a food (apple pectin tablets) are not the food.
// v15: a dose on a grocery ("Milk with Vitamin D 400 IU") is not a supplement; "a la carte" is not a dish.
// v16: ketchup, paste and canned tomatoes are not "tomatoes"; spaghetti squash is not "spaghetti".
// v17: the holiday matrix: query-specific descriptors (Beef Ribeye Steak, Red Wine, Hot Dog Buns),
// compound look-alikes (baking soda, cooking wine, creme eggs, celery salt), canned vegetables/meats.
// v18: a named cut is not answered by another (drumsticks for wings); "X for strawberries" is an
// accessory; cottage cheese and Salisbury steak are look-alikes; champagne is sparkling wine.
// v19: a per-lb slug over a stated fixed weight is a size conflict ($0.09/lb carrots); a canned aisle
// is not the fresh vegetable or cut.
// v20 (the state x holiday audit): case sizes on single pieces are flagged; pepper jack and jalapenos
// have their own weights; non-food aisles, produce mixes and juice aisles do not answer produce
// searches; beef-only steak and brisket; "bone-in" no longer hides a trap.
// v21 (the winter lists, 29 Dec 2026): a "6 x 7.4 oz" line over a box of six is the box (its crackers read $2.45/lb, not
// $14.68), and salsa, sour cream and shrimp trays are weighed: one saved answer that still measured them in fluid ounces
// would hide every other store from an older watch (bestForWatch in shared/compare.js).
const CACHE_VERSION = 21;
const health = {}; // storeId -> { ok, at, ms, error } — PROCESS-WIDE and served publicly

/**
 * Strip anything visitor-identifying out of an error before it reaches the SHARED health object.
 *
 * `health` is process-wide and is served to everybody by /api/state and /api/health, so whatever
 * lands in it is public. Adapter errors quote their input, and the input includes the ZIP: one
 * visitor's bad ZIP appeared verbatim in every other visitor's response. Nothing here needs the
 * ZIP to be useful, so it never goes in.
 */
function publicError(message) {
  return String(message || '')
    .replace(/\b\d{5}(?:-\d{4})?\b/g, 'that ZIP')
    // Quoted echoes of whatever the visitor typed, e.g. "QAZIP" is not a 5-digit US ZIP code.
    .replace(/["\u201c\u2018'][^"\u201d\u2019']{0,64}["\u201d\u2019']/g, 'that value')
    .slice(0, 160);
}


export function sourceFor(storeId, settings) {
  const store = STORE_BY_ID[storeId];
  if (!store) return null;
  // kroger.available: keys present, and (for the server's own keys) today's API budget not spent.
  if (store.alt?.type === 'kroger' && kroger.available(settings)) return { type: 'kroger', chain: store.alt.chain };
  return store.price || null;
}

/**
 * How many results a store is asked for, snapped UP to a few rungs. The answer depends on it, so it
 * is part of the cache key: without it one visitor's resultsPerStore=8&fresh=1 cut the cached answer
 * to 8 items for everybody for 20 minutes (the security review). Rungs, not every value from 8 to 60,
 * so it cannot multiply the lookups one query costs by more than four.
 */
const RESULT_RUNGS = [12, 24, 36, 60];
export function resultLimit(settings) {
  const n = Number(settings?.resultsPerStore) || 36;
  return RESULT_RUNGS.find((r) => r >= n) ?? RESULT_RUNGS[RESULT_RUNGS.length - 1];
}

export function cacheKey(storeId, src, zip, query, limit = 36) {
  // normalize() keeps only a-z, 0-9 and a little punctuation, so a query written in another script
  // ("牛奶", "молоко", an emoji) came out empty and shared ONE key per store and ZIP, and a mixed one
  // ("牛奶 2%", "豆腐 2%") shared the key of its Latin part ("2%"): the first such search's results
  // were served for all of them. A query with any letter or digit outside ASCII once accents are
  // stripped, or with nothing normalize() keeps, is keyed on a hash of its own text. A hash never
  // throws (encodeURIComponent did, on a lone surrogate) and keeps the key short. Latin queries,
  // accented or not ("café" is "cafe"), keep their old keys, so the cache survives this change.
  const n = normalize(query);
  const text = String(query ?? '').toLowerCase().trim();
  const foreign = /[\p{L}\p{N}]/u.test(text.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[a-z0-9]/g, ''));
  const q = foreign || !/[a-z0-9]/.test(n) ? `raw:${createHash('sha256').update(text.toWellFormed()).digest('base64url').slice(0, 22)}` : n;
  return `search:v${CACHE_VERSION}:${storeId}:${src.type}:${zip}:${q}${limit === 36 ? '' : `:n${limit}`}`;
}

async function runAdapter(storeId, src, query, zip, settings) {
  const limit = resultLimit(settings);
  switch (src.type) {
    case 'instacart':
      return instacart.search({ ...src, storeId }, query, zip, { limit });
    case 'wholefoods':
      return wholefoods.search(query, zip, { limit });
    case 'traderjoes':
      return traderjoes.search(query, zip, { limit });
    case 'kroger':
      return kroger.search(settings, storeId, query, zip, { limit, chain: src.chain });
    default:
      throw new Error(`Unknown source ${src.type}`);
  }
}


/** Search one store. Returns { storeId, status, items, location, ms, cached, error }. */
export async function searchStore(storeId, query, settings, { fresh = false } = {}) {
  const src = sourceFor(storeId, settings);
  if (!src) return { storeId, status: 'unsupported', items: [], message: STORE_BY_ID[storeId]?.note || 'No price source' };
  const zip = storeZip(settings, storeId);
  if (!zip) return { storeId, status: 'error', items: [], error: 'Set your ZIP code first' };
  const key = cacheKey(storeId, src, zip, query, resultLimit(settings));
  const wasCached = !fresh && peek(key) !== undefined;
  const t0 = Date.now();
  let staleErr = null;
  let shedStale = null;
  // A lookup that would reach the retailer is asked for first (src/guard.js admitCold): shed when
  // the store's queue is long or this visitor is out of new lookups. Then the last saved answer is
  // served, marked stale, or the store says it is busy. No request goes out either way.
  // Kroger's terms allow keeping its content only as long as its cache headers say, so a Kroger
  // answer is never served past its TTL: no saved-price fallback for it, here or on error below.
  const maxStaleMs = src.type === 'kroger' ? 0 : 3 * 24 * 60 * MIN;
  if (!wasCached && settings.admitCold && !settings.admitCold(sourceHosts(src))) {
    const saved = maxStaleMs ? peekStale(key, maxStaleMs) : undefined;
    if (saved === undefined) {
      return { storeId, status: 'busy', items: [], source: src.type, message: `Cartworth is busy, so ${STORE_BY_ID[storeId].name} was not asked just now. Try again in a minute.` };
    }
    shedStale = 'Saved prices: Cartworth is busy, so this store was not asked again just now.';
  }
  try {
    // STORE_TIMEOUT is how long the store's site may go without answering anything, not how long
    // this search may take: at one request in flight per host, a store near the back of a trip
    // plan's queue waits its turn. See withStallTimeout in src/http.js.
    const r = shedStale
      ? peekStale(key, maxStaleMs)
      : await withStallTimeout(
        cached(key, (v) => (v?.cacheTtlMs != null ? Math.min(20 * MIN, v.cacheTtlMs) : 20 * MIN), async () => ({ ...(await runAdapter(storeId, src, query, zip, settings)), savedAt: Date.now() }), { fresh, staleOnError: maxStaleMs > 0, maxStaleMs, onStale: (e) => (staleErr = e) }),
        STORE_TIMEOUT,
        sourceHosts(src),
        { label: STORE_BY_ID[storeId].name },
      );
    const ms = Date.now() - t0;
    health[storeId] = staleErr
      ? { ok: false, at: Date.now(), ms, error: publicError(staleErr.message), source: src.type }
      : { ok: true, at: Date.now(), ms: wasCached ? health[storeId]?.ms ?? ms : ms, error: null, source: src.type };
    const stale = shedStale || (staleErr ? friendlyError(staleErr) : null);
    // Saved prices say when they were fetched, so "stale" never hides how old a price is. Answers
    // saved before the stamp existed have none; the client then shows "stale" alone.
    const base = { storeId, ms, cached: wasCached || !!shedStale, source: src.type, stale, savedAt: stale ? r.savedAt ?? null : null };
    // Chain-wide prices (priceBasis 'national') come from a storefront somewhere else in the
    // country. They carry no location the shopper could visit, and the radius does not apply to
    // them: the directory decided the chain belongs in this search, and the badge says what the
    // price is. Belt and braces for any adapter or cache entry that still carries one.
    const national = !!r.location?.canonical || (r.items.length > 0 && r.items.every((p) => p.priceBasis === 'national'));
    const location = national && r.location ? { ...r.location, name: null, address: null, distance: null, id: null, canonical: true } : r.location;
    // Handoff H1: the radius the shopper chose is the radius prices come from. The directory
    // applies it when it lists stores, but a search re-resolves each store on its own, so
    // /api/search?zip=53211&miles=10 priced Costco's Menomonee Falls warehouse 13.2 mi away. Same
    // definition as discovery (directory.js outsideRadius), on the same snapped radius.
    const radius = snapRadius(settings.maxMiles);
    if (!national && outsideRadius(location?.distance, radius)) {
      return { ...base, status: 'tooFar', items: [], location, message: `The nearest ${STORE_BY_ID[storeId].name} is ${location.distance} mi away, outside your ${radius}-mile radius` };
    }
    // 'blocked': the store refuses automated lookups (see traderjoes.js); not an error to retry.
    return { ...base, status: r.blocked ? 'blocked' : r.items.length ? 'ok' : 'empty', items: r.items, location, message: r.message || null };
  } catch (err) {
    // Refused before it left (http.js requestScope): the store is fine, Cartworth is busy.
    if (err.busy) return { storeId, status: 'busy', items: [], source: src.type, message: `Cartworth is busy, so ${STORE_BY_ID[storeId].name} was not asked just now. Try again in a minute.` };
    health[storeId] = { ok: false, at: Date.now(), ms: Date.now() - t0, error: publicError(err.message), source: src.type };
    return { storeId, status: 'error', items: [], error: friendlyError(err), ms: Date.now() - t0, source: src.type };
  }
}

function friendlyError(err) {
  const m = err.message || String(err);
  if (err.code === 'TIMEOUT') return m;
  if (/ENOTFOUND|ECONNREFUSED|ECONNRESET|NETWORK|fetch failed/i.test(m)) return 'Could not reach the store site (network)';
  if (/429/.test(m)) return 'The store site is rate-limiting us — wait a minute and retry';
  return m.length > 180 ? m.slice(0, 177) + '…' : m;
}

export function getHealth() {
  return health;
}

/**
 * Attach price-history stats, then record the new observations. A saved copy served because the
 * store did not answer (`stale`) is not a new observation: recording it would stamp a price seen up
 * to three days ago with today's date. Callers pass `record: !result.stale`.
 */
export function withHistory(items, { record = true } = {}) {
  const stats = historyStats(items);
  if (record) recordProducts(items);
  return items.map((p) => (stats[p.key] ? { ...p, hist: stats[p.key] } : p));
}

/** Weekly-ad items matching a query, for enabled stores. */
export async function searchAds(query, settings) {
  // Flipp's search wants every word: "whole turkey" found none of Mariano's ad turkeys, which say
  // "Jennie-O Turkey" (58¢/lb), 13 Nov 2026. The head noun alone is searched too and the hits merged;
  // the matcher below still decides what answers the shopper's words.
  const words = String(query).trim().split(/\s+/);
  const extra = words.length > 1 ? [words[words.length - 1]] : [];
  const lists = await Promise.all([query, ...extra].map((q, i) => (i ? flipp.searchItems(q, settings.zip).catch(() => []) : flipp.searchItems(q, settings.zip))));
  const seen = new Set();
  const raw = lists.flat().filter((r) => !seen.has(r.id) && seen.add(r.id));
  const enabled = new Set(settings.stores);
  const now = Date.now();
  // Read the fine print of the likeliest few before answering. A search hit gives "$0.58" and no
  // unit; the item's detail says "lb With Card", which is what lets a 58¢/lb turkey be set against
  // the stores' listed prices (adBeatsBest in shared/compare.js) and shown with its condition. The
  // detail's description can also make the match ("Frozen, Grade A" is a whole bird), so a hit at one
  // of the shopper's stores that names the head noun is a candidate even before it scores. A detail
  // is fetched once and kept (flipp_details), so a repeat search costs nothing.
  const head = normalize(words[words.length - 1]).replace(/s$/, '');
  const need = raw
    .filter((r) => enabled.has(storeForMerchant(r.merchant)) && !flipp.storedDetail(r.id) && normalize(r.name).includes(head)
      && !(r.validTo && Date.parse(r.validTo) < now) && !(r.validFrom && Date.parse(r.validFrom) > now))
    .map((r) => ({ r, s: relevance(query, { name: r.name }) }))
    .sort((a, b) => b.s - a.s)
    .slice(0, AD_DETAILS);
  if (need.length) await mapLimit(need, 2, ({ r }) => flipp.itemDetail(r.id).catch(() => null));
  return adsFromHits(query, raw, enabled, now);
}
/** How many of a search's ad matches have their fine print read before the strip is sent. */
const AD_DETAILS = 6;

/** Flyer search hits to the "In this week's ads" strip: the user's stores, live this week, relevant
 *  to the query, one per printed deal. A circular can print the same deal on two pages (ALDI's
 *  "CHEF'S CUPBOARD Assorted Stuffing", $0.79, twice in flyer 8221120, 13 Nov 2026): the Deals tab
 *  kept one (dedupeDeals) and the strip showed both. Next week's circular is left out, as
 *  on the iPhone (PriceSearch.ads): it is not "this week's". */
export function adsFromHits(query, raw, enabled, now) {
  const out = [];
  for (const r of raw) {
    const storeId = storeForMerchant(r.merchant);
    if (!storeId || !enabled.has(storeId)) continue;
    const d = flipp.toDeal(r, storeId, r.merchant, now);
    if (d.validTo && Date.parse(d.validTo) < now) continue;
    if (d.validFrom && Date.parse(d.validFrom) > now) continue;
    d.score = relevance(query, { name: `${d.name} ${d.description || ''}` });
    if (d.score < 0.4) continue;
    out.push(d);
  }
  return dedupeDeals(out).sort((a, b) => b.score - a.score);
}

// Recent searches used to be kept in a `searches` table here. They are a record of what one person
// looked for, so they now live only in that person's browser (public/js/store.js) and the server
// never sees a history of them.
