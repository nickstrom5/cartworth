// Flipp: weekly circulars (ads) for every merchant near a ZIP, plus item search and item details.
// Flyer item lists lack the price qualifiers ("2/", "/lb", "BOGO", "for U"), so we fetch each item's
// details once (they never change for a given flyer item) and keep them in SQLite.
import { request, mapLimit, unscoped, hostBacklog, sleep } from '../http.js';

// Every host this adapter reads gets the owner's rule from src/http.js (DEFAULT_HOST_POLICY: one
// request in flight, 700 ms apart, stop on 429). The looser per-host limits that used to be set
// here were removed at the owner's decision (Sept 2026); long queues are handled by
// withStallTimeout, not by asking faster.
import { cached, HOUR } from '../cache.js';
import { db } from '../db.js';
import { storeForMerchant } from '../../shared/stores.js';
import { parseDeal, categorize, freeOffer, wallClock } from '../../shared/deals.js';

const API = 'https://backflipp.wishabi.com/flipp';
const https = (u) => (u ? String(u).replace(/^http:\/\//, 'https://') : null);

/** One flyer from Flipp's /flyers list. */
export function flyerRow(f) {
  return {
    id: f.id,
    merchant: String(f.merchant || '').trim(),
    storeId: storeForMerchant(f.merchant),
    name: f.name,
    validFrom: wallClock(f.valid_from),
    validTo: wallClock(f.valid_to),
    thumbnail: https(f.thumbnail_url),
    categories: f.categories || [],
    merchantLogo: https(f.merchant_logo),
  };
}

/** One item from a Flipp flyer. */
export function flyerItemRow(i) {
  return {
    id: i.id,
    flyerId: i.flyer_id,
    name: String(i.name).trim(),
    brand: i.brand || '',
    price: i.price,
    discount: i.discount,
    image: https(i.cutout_image_url),
    validFrom: wallClock(i.valid_from),
    validTo: wallClock(i.valid_to),
  };
}

export async function flyers(zip, { fresh = false, onStale } = {}) {
  return cached(`flipp:v2:flyers:${zip}`, 3 * HOUR, async () => {
    const d = (await request(`${API}/flyers?locale=en-us&postal_code=${zip}`, { timeout: 16000, retries: 0, okOnly: true })).json();
    return (d.flyers || []).map(flyerRow);
  }, { fresh, onStale });
}

export async function flyerItems(flyerId, { fresh = false, onStale } = {}) {
  return cached(`flipp:v2:flyer:${flyerId}`, 6 * HOUR, async () => {
    const d = (await request(`${API}/flyers/${flyerId}?locale=en-us`, { timeout: 20000, okOnly: true })).json();
    return (d.items || [])
      .filter((i) => i.name && String(i.name).trim().length > 1)
      .map(flyerItemRow);
  }, { fresh, onStale, maxStaleMs: 10 * 24 * HOUR });
}

// ---------- item details (persistent) ----------
const getDetail = db.prepare('SELECT json FROM flipp_details WHERE id = ?');
const putDetail = db.prepare('INSERT OR REPLACE INTO flipp_details (id, json, fetched_at) VALUES (?, ?, ?)');

export function storedDetail(id) {
  const row = getDetail.get(id);
  return row ? JSON.parse(row.json) : null;
}

export async function itemDetail(id) {
  const have = storedDetail(id);
  if (have) return have;
  const d = (await request(`${API}/items/${id}?locale=en-us`, { timeout: 15000, okOnly: true })).json();
  const it = d.item || {};
  const detail = {
    description: it.description || null,
    pre: it.pre_price_text || null,
    priceText: it.price_text || null,
    post: it.post_price_text || null,
    story: it.sale_story || null,
    original: it.original_price != null && it.original_price !== '' ? +it.original_price : null,
    current: it.current_price != null && it.current_price !== '' ? +it.current_price : null,
    disclaimer: it.disclaimer_text || null,
    dollarsOff: it.dollars_off != null ? +it.dollars_off : null,
    percentOff: it.percent_off != null ? +it.percent_off : null,
    category: it.category || null,
  };
  putDetail.run(id, JSON.stringify(detail), Date.now());
  return detail;
}

const BACKGROUND_BACKLOG = 3;
const BACKGROUND_WAIT_MS = 60_000;

// Background enrichment progress per flyer
const enrich = new Map(); // flyerId -> { total, done, running, error }

export function enrichmentState(flyerId) {
  return enrich.get(flyerId) || null;
}

export function enrichFlyer(flyerId, items) {
  const st = enrich.get(flyerId);
  if (st?.running) return st;
  const todo = items.filter((i) => !storedDetail(i.id));
  const state = { total: items.length, done: items.length - todo.length, running: todo.length > 0, error: null, paused: false };
  enrich.set(flyerId, state);
  if (!todo.length) return state;
  // Shared background work: not charged to the visitor who opened the Sales tab, and it steps aside
  // when Flipp's queue is long (visitors' searches ask Flipp too). Paused, it picks up where it left
  // off the next time anyone loads this flyer; details already fetched are stored.
  // At most BACKGROUND_BACKLOG requests of it queue on Flipp at once. It used to stop at 20, which
  // is src/guard.js MAX_BACKLOG: four flyers held Flipp's queue at 19-20 for minutes, so every other
  // visitor's ad lookup either waited behind ~19 requests (~14 s) or was shed as "busy".
  unscoped(() => mapLimit(todo, 2, async (i) => {
    // Wait for the queue to drain to the background share before each item; only a queue that stays
    // long for BACKGROUND_WAIT_MS pauses the flyer (it resumes the next time anyone loads it).
    const until = Date.now() + BACKGROUND_WAIT_MS;
    while (!state.paused && hostBacklog(new URL(API).host) >= BACKGROUND_BACKLOG) {
      if (Date.now() > until) state.paused = true;
      else await sleep(500);
    }
    if (state.paused) return;
    try {
      await itemDetail(i.id);
    } catch (err) {
      state.error = err.message;
    }
    state.done += 1;
  }).finally(() => {
    state.running = false;
  }));
  return state;
}

export async function searchItems(query, zip) {
  return cached(`flipp:v2:search:${zip}:${query.toLowerCase()}`, HOUR, async () => {
    const d = (await request(`${API}/items/search?locale=en-us&postal_code=${zip}&q=${encodeURIComponent(query)}`, { timeout: 15000, okOnly: true })).json();
    return (d.items || [])
      .filter((i) => i.name && i.merchant_name)
      .map((i) => ({
        id: i.flyer_item_id || i.id,
        flyerId: i.flyer_id,
        merchant: String(i.merchant_name).trim(),
        name: String(i.name).trim(),
        brand: '',
        price: i.current_price,
        image: https(i.clean_image_url || i.clipping_image_url),
        validFrom: wallClock(i.valid_from),
        validTo: wallClock(i.valid_to),
        detail: {
          pre: i.pre_price_text || null,
          post: i.post_price_text || null,
          story: i.sale_story || null,
          original: i.original_price != null ? +i.original_price : null,
          current: i.current_price != null ? +i.current_price : null,
          description: null,
          // Search results often leave out the multiplier: Fresh Thyme's "10 for $10.00" Chobani
          // (item 1045842565) comes back as price 10 with no pre_price_text. Without it, nothing
          // here says whether the number is for one item or several, so the item's own detail
          // still has to be read before the price is shown as one item's.
          partial: !i.pre_price_text,
        },
        externalCategory: [i._L1, i._L2].filter(Boolean).join(' / '),
      }));
  });
}

// ---------- normalization into a "deal" ----------

const num = (v) => (v == null || v === '' || Number.isNaN(+v) ? null : +v);

export function toDeal(raw, storeId, merchant, now = Date.now()) {
  const det = (raw.detail?.partial && storedDetail(raw.id)) || raw.detail || storedDetail(raw.id) || null;
  const enriched = !!det && !det.partial;
  let price = num(det?.current) ?? num(raw.price);
  const pre = (det?.pre || '').trim();
  const post = (det?.post || '').trim();
  const story = (det?.story || '').trim();
  const disclaimer = det?.disclaimer || '';

  // Coupon sections list "$X OFF (n)" — the number is the discount, not a price.
  // Woodman's prefixes these names with "(1)"/"(2)" = how many you must buy.
  const couponPrefix = String(raw.name).match(/^\((\d)\)\s*/);
  const offMatch = story.match(/^\s*(?:\$\s*(\d+(?:\.\d+)?)|(\d+)\s*¢)\s*off\b/i);
  const offStory = !!offMatch;
  const isCouponOff = offStory || (det && det.dollarsOff != null && det.current != null && Math.abs(det.dollarsOff - det.current) < 0.001);
  if (isCouponOff || (couponPrefix && !det)) {
    // Read the amount from the captured group only. Stripping non-digits from the whole story
    // concatenated the trailing buy-count onto the discount: "$1 OFF (3)" became $13 off, and
    // "75¢ OFF (1)" became $7.51 off.
    const off = det?.dollarsOff ?? (offMatch ? (offMatch[1] != null ? parseFloat(offMatch[1]) : parseFloat(offMatch[2]) / 100) : null);
    const need = couponPrefix ? +couponPrefix[1] : +(story.match(/\((\d)\)/)?.[1] || 1);
    const to = raw.validTo ? Date.parse(raw.validTo) : null;
    const from = raw.validFrom ? Date.parse(raw.validFrom) : null;
    const offText = off == null ? 'Digital coupon' : off < 1 ? `${Math.round(off * 100)}¢ off` : `$${off % 1 ? off.toFixed(2) : off} off`;
    return {
      id: `flipp-${raw.id}`, source: 'flipp', flippId: raw.id, flyerId: raw.flyerId, storeId, merchant,
      name: String(raw.name).replace(/^\(\d\)\s*/, ''), brand: raw.brand || '', description: det?.description || null, image: raw.image,
      price: null, qty: need, each: null, perLb: false,
      priceText: off == null ? 'Digital coupon' : need > 1 ? `${offText} when you buy ${need}` : offText,
      regular: null, pctOff: det?.percentOff ? Math.round(det.percentOff) : null, story: null,
      deal: off != null ? { kind: 'save', save: off, qty: need > 1 ? need : undefined, text: story } : null,
      // A coupon section lists a discount, not a price, so there is nothing to compare it against.
      // It only counts as free when the ad itself says so.
      free: freeOffer(null, story),
      needsCoupon: true, needsCard: false, limit: null, mustBuy: need > 1 ? need : null, disclaimer: disclaimer || null,
      validFrom: raw.validFrom || null, validTo: raw.validTo || null,
      endsInDays: to ? Math.max(0, Math.ceil((to - now) / 86400000)) : null,
      week: from && from > now ? 'next' : 'current',
      category: categorize(raw.name, det?.description || '', raw.externalCategory || ''),
      enriched, coupon: true,
    };
  }

  let perLb = /\blb|pound/i.test(post) || /\blb\b/i.test(det?.priceText || '');
  let qty = 1;
  const multi = pre.match(/^(\d+)\s*\/?\s*(?:for)?\s*$/i) || pre.match(/^(\d+)\s*(?:\/|for)/i);
  if (multi && +multi[1] > 1) qty = +multi[1];
  // The detail's own price text carries the condition too: Mariano's prints "lb With Card" and
  // "lb WITH DIGITAL COUPON" there and nowhere else, so its 58¢/lb Jennie-O turkey read as a plain
  // price (QA, 13 Nov 2026).
  const terms = `${pre} ${post} ${det?.priceText || ''} ${story}`;
  const needsCoupon = /for u|digital|coupon|clip/i.test(`${terms} ${disclaimer}`);
  const needsCard = /with card|card price|w\/ card/i.test(terms);
  const each = price != null ? Math.round((price / qty) * 100) / 100 : null;

  // "SALE PRICE WITHOUT COUPON $10.99 EA." / "REG. $4.99"
  let regular = num(det?.original);
  if (!regular) {
    const m = disclaimer.match(/(?:without coupon|reg(?:ular)?\.?(?: price)?)\s*\$?\s*(\d+(?:\.\d{2})?)/i);
    if (m) regular = +m[1];
  }
  // On a multi-buy, Flipp's original_price is sometimes one unit's regular price and sometimes the
  // whole bundle's: "10 for $10.00" Chobani has original 18.90, ten cups at $1.89. A "regular price"
  // above what the whole bundle costs on sale is read as the bundle's, so it is divided down to one
  // unit; compared with $1.00 each it was 95% off, where the ad's "save up to $8.90" is 47%.
  if (regular && qty > 1 && price != null && regular > price) regular = Math.round((regular / qty) * 100) / 100;
  // A per-pound price with a saving per package: Rouses' "Chicken Leg Quarters" at $0.58/lb, "SAVE
  // $2.19 PER PACK" (a 10 lb pack), came with original_price 2.77, the two simply added, and showed
  // as 79% off from "Reg. $2.77"; the pack is really $7.99 down to $5.80, 27%. Its shrimp, $4.99/lb
  // and "SAVE $10.03 PER BAG", read 67% for 33% (QA, 9 Nov 2026). Without the package's weight the
  // regular price per pound is unknown, so no regular price and no percentage; the story still says
  // what is saved.
  const perPack = perLb && story.match(/save\s*\$\s*(\d+(?:\.\d{1,2})?)\s*(?:per|a|\/)\s*(?:pack|pkg|package|bag|case|box|tray|bucket|each|ea)\b/i);
  if (perPack && regular != null && price != null && Math.abs(regular - price - +perPack[1]) <= 0.02) regular = null;
  let pctOff = null;
  if (regular && each && regular > each) pctOff = Math.round((1 - each / regular) * 100);
  else if (perPack) pctOff = null;
  else if (det?.percentOff) pctOff = Math.round(det.percentOff);
  else if (raw.discount && raw.discount > 0 && raw.discount < 95) pctOff = Math.round(raw.discount);

  const dealText = `${pre} ${story} ${disclaimer}`.trim();
  // A bare "10 for" is read against the price it is given, which for that form is the TOTAL
  // (see parseDeal); given one unit's $1.00 it made the deal ten for $1.00.
  const deal = parseDeal(dealText, qty > 1 && !story && !disclaimer ? price : each);
  if (deal?.kind === 'bogo' || deal?.kind === 'bxgy') pctOff = pctOff ?? deal.pct;
  // Only the ad text is consulted, never the product name: "gluten free", "fragrance free" and
  // Walmart's "Free Assembly" clothing line all live in names and none of them is a freebie.
  const free = freeOffer(deal, dealText);

  let priceText;
  if (price != null) {
    const money = `$${price.toFixed(2)}`;
    priceText = qty > 1 ? `${qty} for ${money}` : money;
    if (perLb) priceText += '/lb';
    else if (/ea/i.test(post) && qty === 1) priceText += ' ea';
  } else if (story) {
    priceText = titleish(story);
  } else {
    priceText = '';
  }

  const validFrom = raw.validFrom || null;
  const validTo = raw.validTo || null;
  const from = validFrom ? Date.parse(validFrom) : null;
  const to = validTo ? Date.parse(validTo) : null;
  const week = from && from > now ? 'next' : 'current';
  const description = det?.description || null;
  return {
    id: `flipp-${raw.id}`,
    source: 'flipp',
    free,
    flippId: raw.id,
    flyerId: raw.flyerId,
    storeId,
    merchant,
    name: raw.name,
    brand: raw.brand || '',
    description,
    image: raw.image,
    price,
    qty,
    each,
    perLb,
    priceText,
    regular,
    pctOff: pctOff && pctOff > 0 && pctOff < 100 ? pctOff : null,
    story: story || null,
    deal,
    needsCoupon,
    needsCard,
    limit: deal?.limit || null,
    // A spend threshold is often in the post-price text: Food City's "$0.96" "*PER LB with an
    // additional $50 purchase." (Atlanta, 3 Nov).
    minSpend: deal?.minSpend || parseDeal(post)?.minSpend || null,
    mustBuy: deal?.mustBuy || null,
    disclaimer: disclaimer || null,
    validFrom,
    validTo,
    endsInDays: to ? Math.max(0, Math.ceil((to - now) / 86400000)) : null,
    week,
    category: categorize(raw.name, description || '', raw.externalCategory || ''),
    enriched,
  };
}

function titleish(s) {
  return s.length > 3 && s === s.toUpperCase() ? s[0] + s.slice(1).toLowerCase() : s;
}
