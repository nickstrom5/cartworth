// Comparison helpers shared by the browser (Compare view) and server (watchlist, list optimizer).
import { relevance, RELEVANT } from './match.js';
import { DISPLAY_UNITS, defaultDisplayUnit, displayUnitsFor, parseSize, formatSize } from './units.js';

/** Score every item against the query (adds .score). */
export function scoreItems(query, items, { include = [], exclude = [] } = {}) {
  return items.map((p) => ({ ...p, score: relevance(query, p, { include, exclude }) }));
}

/** Price used for comparisons, honoring membership preferences. Returns per-base price in `dim`. */
export function unitFor(p, dim, prefs = {}) {
  const u = p.unit?.[dim];
  if (!u) return null;
  if (p.memberPrice != null && p.memberUnit != null && dim === p.dim && usesMember(p, prefs)) {
    return { perBase: p.memberUnit, est: u.est, member: true };
  }
  // A figure read from the slug is the shelf price over the slug's size; the member price the row
  // shows scales it the same way (Whole Foods' Prime price on "English Muffins 6 Count").
  if (u.slug && p.memberPrice != null && p.price > 0 && usesMember(p, prefs)) {
    return { perBase: u.perBase * (p.memberPrice / p.price), est: u.est, member: true, slug: true };
  }
  return { perBase: u.perBase, est: u.est, member: false, ...(u.slug ? { slug: true } : {}) };
}

export function usesMember(p, prefs = {}) {
  if (p.memberPrice == null) return false;
  if (/prime/i.test(p.memberLabel || '')) return !!prefs.prime;
  return prefs.cardPrices !== false;
}

export function priceFor(p, prefs = {}) {
  return usesMember(p, prefs) ? p.memberPrice : p.price;
}

/**
 * Which dimension (weight/volume/count) most relevant items can be compared in.
 *
 * The tally is of ITEMS, so one store with a long list can outvote every other store. C-Town's
 * Hartford store returned 19 turkey breasts stated only as "each" (all at $1.09); against 13 rows
 * by the pound from eight stores they made "turkey breast" a comparison by count, which priced two
 * stores and left ALDI's $1.99/lb, the real answer, out (the Thanksgiving core list, 18 Nov 2026).
 * The comparison exists to set stores side by side, so when another dimension gives at least twice
 * as many stores a unit price that is not an estimate, and at least DIM_MIN_STORES of them, that
 * dimension is the answer. Of 1,107 cached answers this moves that one: everywhere else the items'
 * dimension is also the stores', or within a store or two of it (dinner rolls and celery, which sell
 * both ways). Three stores, not two: a shopper with two stores enabled got "pumpkin pie" by volume
 * (a wine and a protein drink, one at each) over one store's dozen pies by weight; over every two-
 * and three-store subset of the cache the floor of three leaves none of those (the review of this
 * change, 19 Nov 2026).
 */
const DIM_STORES = 2;
const DIM_MIN_STORES = 3;
export function dominantDim(items) {
  const counts = { weight: 0, volume: 0, count: 0 };
  const stores = { weight: new Set(), volume: new Set(), count: new Set() };
  for (const p of items) {
    if (p.dim && p.unit?.[p.dim] && !p.unit[p.dim].est) counts[p.dim] += 2;
    for (const d of Object.keys(p.unit || {})) {
      // A figure read from the slug prices a row in the answer's dimension; it does not choose it
      // (otherDimFromSlug in src/normalize.js).
      if (p.unit[d].slug) continue;
      counts[d] += 1;
      if (!p.unit[d].est) stores[d]?.add(p.storeId);
    }
  }
  const best = Object.entries(counts).sort((a, b) => b[1] - a[1])[0];
  if (!best || !(best[1] > 0)) return null;
  const widest = Object.keys(stores).sort((a, b) => stores[b].size - stores[a].size)[0];
  return stores[widest].size >= DIM_MIN_STORES && stores[widest].size >= DIM_STORES * Math.max(1, stores[best[0]].size) ? widest : best[0];
}

export function suggestUnit(dim, items, query) {
  const sizes = items.filter((p) => p.dim === dim && p.base).map((p) => p.base);
  if (dim === 'weight' && items.some((p) => p.soldBy === 'lb')) return 'lb';
  return defaultDisplayUnit(dim, sizes, query);
}

/**
 * Best relevant item per store (lowest unit price in `dim`).
 * resultsByStore: { storeId: items[] } (items already scored or not)
 */
/**
 * How far a unit price may sit from its peers before we refuse to treat it as comparable.
 *
 * The two directions are not symmetric, and a four-ZIP Thanksgiving sweep showed why. Of 86 flags
 * the old symmetric 8x rule raised, 69 were correctly-priced listings; every one of the 10 flags
 * it raised in the LOW direction was a false positive — a $1.16/lb turkey drumstick on sale, pie
 * pumpkins at 99c/lb, packs of pre-cut foil sheets at 5c a sheet. It never once caught a wrong
 * price by being too cheap, while a real 49c/lb holiday bird was suppressed in all four ZIPs.
 *
 * What the guard does catch is a case priced as one unit: warehouse clubs state one unit's size
 * and charge for the case, which lands the item far ABOVE its peers. Those sat at 5.7x to 6.7x of
 * the median and slipped under an 8x cut, so the high side is tightened to 5x.
 *
 * The low side stays, because a wrong price that is too cheap wins the comparison and is the most
 * damaging thing this app can print. Round 1 moved it from 1/8 to 1/30 of the median, because a
 * plain 1/8 floor put the suppression line at $1.11-$1.29/lb against a turkey median near $9 —
 * inside the range a supermarket sells a Thanksgiving bird for. That was right about the birds and
 * wrong about everything else: "Sara Lee Hawaiian Rolls, 12 ct, 15 oz", read as twelve 15 oz bags,
 * sat at 1/18 and 1/10 of the dinner-rolls median and went straight to the BEST PRICE headline at
 * 53211. Ratio alone cannot separate that 1/10 (wrong) from Tony's 1/8.6 turkey drumsticks (right),
 * so round 2 adds a second signal on WHERE the size came from (UNCONFIRMED_LOW, flagImplausible).
 */
const IMPLAUSIBLE_HIGH = 5;
// The hard floor: below 1/30 of the median a price is badged "price looks wrong" whatever its
// provenance. It has to sit this far out because a real Thanksgiving doorbuster does: a 37c/lb bird
// in a "turkey" search whose median is $9.98/lb (deli breast, ground turkey, sticks) is at 1/27.
const IMPLAUSIBLE_LOW = 30;
// The reach of the second signal, re-measured in round 2 on the REPAIRED pool (the matcher and size
// fixes of round 1 plus the size-parse fixes of round 2), over the four-ZIP Thanksgiving capture
// (116 query groups, every item scoring as a match): the cheapest correct item in any group sits at
// 0.116 of its median (Tony's turkey drumsticks, $1.16/lb against $9.99), and every item between
// 1/8 and 1/3 is a correct price (butter bricks, store-brand cans, produce, ground turkey). What
// fell below 1/8 before round 2 were the mis-parsed ones: the "12 ct, 15 oz" rolls at 0.054 and
// 0.101, the Sam's buns, the oven bags at 0.005. Ratio alone cannot separate 0.101 (wrong) from
// 0.116 (right), and round 1's 1/30 let the rolls straight through to the headline.
const UNCONFIRMED_LOW = 8;
// A cheap price corroborates another when it is within this factor of it.
const CORROBORATES = 1.5;

function medianOf(values) {
  const v = values.filter((x) => Number.isFinite(x) && x > 0).sort((a, b) => a - b);
  if (!v.length) return null;
  return v.length % 2 ? v[(v.length - 1) / 2] : (v[v.length / 2 - 1] + v[v.length / 2]) / 2;
}

/**
 * The retailer stated this unit price's basis itself: a price per pound, or its own package size.
 * A figure in the other dimension read from the slug is one we worked out, whatever the stated size.
 */
function statedUnit(p, dim) {
  if (dim && p.unit?.[dim]?.slug) return false;
  return p.sizeSource === 'perLb' || p.sizeSource === 'stated';
}

const sameName = (a, b) => String(a.name || '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim() === String(b.name || '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();

/**
 * Mark results whose unit price cannot be right given the others for the same query.
 *
 * This does NOT hide anything: the item still appears in the list, carrying the flag so the UI can
 * say the price looks wrong. It only stops it being presented as the best price or as the truth.
 * Needs at least four comparable results, because with three you cannot tell an outlier from a
 * genuinely cheap store.
 *
 * Two signals on the cheap side, because the cheap side is the one that WINS:
 *   1. below 1/30 of the median, flagged, full stop;
 *   2. below 1/8, flagged unless something vouches for it. A wrong price that is far too cheap has
 *      always, in every case seen, come from a size WE worked out — a pack multiplication, a size
 *      read out of the name — never from a per-pound price or a package size the retailer stated
 *      itself. So a sub-1/8 price stands if the retailer stated its basis (sizeSource 'perLb' or
 *      'stated'), or if a DIFFERENT product whose basis the retailer stated sits within 1.5x of it
 *      (a real bargain is rarely alone; a parse error is always alone). The Tony's drumsticks at
 *      0.116 stand on their stated 3.43 lb; a 37c/lb doorbuster sold by the pound stands on its
 *      price per pound. The "12 ct, 15 oz" rolls — size from the name, same product at the only
 *      other store near them — are flagged at 0.054 and 0.101 even with the round-1 parse bug put
 *      back, which is the point: the guard no longer depends on the parser being right.
 * Measured on both captures (round 1's four-ZIP sweep and round 2's recording: 228 query groups,
 * 11,375 matched unit prices in weight and volume): with the round-2 parse the guard flags nothing,
 * and every one of the 13 prices below 1/5 of its median was checked by hand and is right (Tony's
 * drumsticks and wings at their stated weights, a 1 lb ground turkey at $1.99, 2 lb of celery, 1 lb
 * of cranberries): 0 false positives, 0 false negatives. With the round-1 size parse put back, it
 * flags all 3 wrong rows (the rolls, at 0.054, 0.055 and 0.101) and nothing that is right, where the
 * round-1 guard flagged none of them. A 37c/lb bird sold by the pound, or packaged with a stated
 * weight, stands on the retailer's own basis (DEFECT 10 and its control in the Thanksgiving tests).
 * Products carrying no sizeSource (built before it existed — a cached result) are treated as
 * unconfirmed, so the search cache must be versioned with this change (see the round-2 handoff).
 */
// A case size on a single piece: Save-A-Lot's "Avocado", stated "40 ct" at $1.09 ($0.03 each), Walmart's
// Mott's applesauce stated "288 oz" at $2.76 when its own URL says 24 oz, "Strawberries" stated 9 lb at
// $4.99, ALDI crackers stated "120 oz" at $3.99 (the state x holiday audit). The stated size is
// trusted down to 1/30 of the median, because real doorbusters get that cheap; but a real bulk buy is
// big AND only modestly cheaper (Costco's 50 lb rice, Sam's 72 oz chocolate chips: 2-3.5x; Kroger's 60-count eggs, 5x
// against an organic-heavy median). A package
// at least SIZE_OUTLIER times the typical size that is ALSO at least SIZE_OUTLIER_CHEAP times cheaper
// per unit is a case price divided by the case, or a size typed wrong: flagged, in every dimension.
const SIZE_OUTLIER = 4;
const SIZE_OUTLIER_CHEAP = 6;
// ...unless another store sells another product in as big a package at about the same price: one mistyped size does
// not repeat in two stores' feeds. Kroger's 5 L box of Franzia at $13.99 was flagged in Dallas, where most wines found
// are 750 ml bottles, and it was the city's best wine price; so is ALDI's at $11.98 in Los Angeles, beside El Super's 4 L
// Carlo Rossi (the Valentine's Day list, 29 Dec 2026). The same name or number at two stores is the same catalogue entry,
// and proves nothing. Poured things only: by weight this also cleared a 1 kg bag of animal crackers for "crackers".
// A pack we counted ourselves, of an ordinary can, is vouched for only by a stated price as low as its own, so that it
// never wins by this: ALDI's twelve cans of Summit at $3.25 were marked in Atlanta, where most sodas found are single
// cans at $2 and more, while a 12-pack listed at the price of one can still is.
const catalogueId = (p) => (/\/products\/(\d+)/.exec(p.url || '') || [])[1];
const sameEntry = (a, b) => sameName(a, b) || (!!catalogueId(a) && catalogueId(a) === catalogueId(b));
const packOfUsual = (p, medSize) => {
  const n = +(/^(\d+) × /.exec(p.size || '') || [])[1];
  return n > 1 && p.base / n <= CORROBORATES * medSize && new RegExp(`(?<![\\d.])${n}[\\s-]*(?:packs?|pk|cans|bottles)\\b`, 'i').test(p.name || '');
};
const bigElsewhere = (p, u, sized, dim, medSize) => dim === 'volume' && sized.some((o) => o.p.storeId !== p.storeId && !o.p.implausible && statedUnit(o.p) && !sameEntry(o.p, p)
  && o.u.perBase <= u.perBase * CORROBORATES && u.perBase <= o.u.perBase * CORROBORATES
  && ((statedUnit(p) && o.p.base >= SIZE_OUTLIER * medSize) || (o.u.perBase <= u.perBase && packOfUsual(p, medSize))));
function flagSizeOutliers(priced, dim) {
  const sized = priced.filter((x) => x.p.dim === dim && x.p.base > 0);
  if (sized.length < 4) return;
  const medSize = medianOf(sized.map((x) => x.p.base));
  const medPrice = medianOf(priced.map((x) => x.u.perBase));
  if (!medSize || !medPrice) return;
  for (const { p, u } of sized) {
    if (p.implausible) continue;
    if (p.base >= SIZE_OUTLIER * medSize && u.perBase * SIZE_OUTLIER_CHEAP <= medPrice && !bigElsewhere(p, u, sized, dim, medSize)) {
      p.implausible = { ratio: Math.round((u.perBase / medPrice) * 10) / 10, median: medPrice, direction: 'low', sizeOutlier: true };
    }
  }
}

/**
 * A price per pound that is a placeholder, not a price.
 *
 * Smith's listed "Butterball Fresh Premium Young Turkey" by the pound at $0.10 in Salt Lake City and
 * Albuquerque (its other fresh Butterball is $1.99/lb). In Salt Lake City the 1/30 floor caught it;
 * in Albuquerque the median was lower, so it stood, and it was the city's best whole turkey, "90%
 * less than the next-best store" (the Thanksgiving core list, 18 Nov 2026). A ratio cannot settle a
 * price the store itself states per pound, because real doorbusters are an eighth of an organic
 * median too. The price itself can: of 35,389 cached rows sold by the pound, three are at 10c or
 * less (these two birds and a 9c/lb bell pepper) and all three are wrong; the next, El Super's 25c
 * yellow onions, is real. Flagged whatever the dimension and however few rows there are, and kept
 * out of the median the others are judged by. The price is the one the comparison will use (a card
 * price counts), and a package of a pound or more at a dime is the same thing said as "1 lb".
 */
/**
 * A figure read from the URL slug (otherDimFromSlug in src/normalize.js), judged against the figures
 * the stores stated, in every dimension, count included.
 *
 * A misread slug is ten times out, not two: a dropped decimal point ("...-15-lb" for 1.5 lb), a
 * catalogue's case count, a size grade read as pieces. In the count dimension nothing else judges a
 * price at all (see flagImplausible), and a weight or volume answer's 1/8 floor lets a dropped decimal
 * through whenever the real price is above about 1.25 times the median: Meijer's organic brown sugar
 * under ".../dark-brown-sugar-15-lb", read as 15 lb, sat at 0.20 of five ordinary bags (the review of
 * this change, 20 Nov 2026). The yardstick is the cheapest stated figure, not the median: a pie crust
 * pool's median is pulled up by 6 oz graham shells at $5-8/lb, and Walmart's real $1.36 Rollback sat
 * at 0.15 of it. Measured over every cached answer, every slug figure that is a store's cheapest row
 * is at 0.38 of the cheapest stated figure or more (Walmart's crusts 0.38, Costco's 8-count 0.54,
 * Walmart's brown-and-serve dozen 0.62, ALDI's crusts 0.63), and a misread is about a tenth. So a slug
 * figure under SLUG_LOW of the cheapest stated one is flagged. Needs three stated rows to judge against.
 */
const SLUG_LOW = 4;
function flagSlugFigures(priced, dim) {
  const slugged = priced.filter((x) => x.p.unit?.[dim]?.slug && !x.p.implausible);
  if (!slugged.length) return;
  const stated = priced.filter((x) => !x.p.unit?.[dim]?.slug).map((x) => x.u.perBase);
  if (stated.length < 3) return;
  const cheapest = Math.min(...stated);
  const med = medianOf(stated);
  for (const { p, u } of slugged) {
    if (u.perBase * SLUG_LOW >= cheapest) continue;
    p.implausible = { ratio: Math.round((u.perBase / med) * 10) / 10, median: med, direction: 'low', unconfirmed: true };
  }
}

/**
 * A package price read as a price per pound.
 *
 * Key Food (Queens) lists "Urban Meadow Extra Sharp Cheddar Cheese" twice: 8 oz at $1.99, and "per lb" at $1.99.
 * The second is the package again, on a catalogue entry sold by the pound, and it halved the store's price per
 * pound (the New Year's list, 29 Dec 2026). A row sold by the pound for which the store gives no estimated weight
 * is flagged when the same store lists the same name at the same price in a package that states less than a
 * pound. Over the Thanksgiving cache this names six more rows (piloncillo 8 oz, oyster mushrooms 4 oz, turkey ham
 * 12 oz, spring rolls 50 g, celery sticks 14 oz), all packages.
 */
const PACKAGE_MAX_OZ = 15;
function flagPackagePerLb(items, dim, prefs = {}) {
  if (dim !== 'weight') return;
  for (const p of items) {
    if (p.soldBy !== 'lb' || p.implausible || p.estPkg || p.unit?.count?.est) continue;
    const price = priceFor(p, prefs);
    const pack = items.find((o) => o.storeId === p.storeId && o.soldBy !== 'lb' && !o.sizeConflict && o.dim === 'weight' && o.base > 0 && o.base < PACKAGE_MAX_OZ
      && Math.abs(priceFor(o, prefs) - price) < 0.005 && sameName(o, p));
    const u = pack && unitFor(pack, dim, prefs);
    if (u) p.implausible = { ratio: Math.round((price / 16 / u.perBase) * 10) / 10, median: u.perBase, direction: 'low', packagePrice: true };
  }
}

/**
 * A pack counted twice: the listing's line says "4 x 14.11 oz" where 14.11 oz is all four packets.
 *
 * Sprouts' "Momofuku Sweet & Spicy Noodles 4 Pack" (14.11 oz, $11.49) was priced as 56 oz, $3.26/lb, and was its
 * "noodles" in four metros; it is $13.03/lb (the Lunar New Year run, 29 Dec 2026). The store sells the "Single
 * Packet" too, at 3.53 oz: when one of the pack weighs N times a single of the same line (the same first word and one
 * more in common) at the same store, and the pack costs about what N of them do, the stated size was already all N.
 * (Without the price, Sam's 4 x 1 lb of butter was refused beside its own mis-stated "4 oz" at the same $11.88.)
 * Packs of three or more: two pounds at the price of two half pounds is an ordinary saving. The pack is flagged,
 * not re-priced. Over the Thanksgiving cache it names one more row, rightly: Horizon chocolate milk, 6 x 48 fl oz.
 */
const packNameWords = (p) => [...new Set(String(p.name || '').toLowerCase().split(/[^a-z0-9'&]+/)
  .filter((w) => /[a-z]{2}/.test(w) && !/^(?:packs?|packets?|single|count|ct|oz)$/.test(w)).map((w) => w.replace(/s$/, '')))];
const samePackLine = (a, b) => {
  const x = packNameWords(a), y = packNameWords(b);
  return x.length > 0 && x[0] === y[0] && x.filter((w) => y.includes(w)).length >= 2;
};
function flagPackTotals(priced, dim) {
  for (const { p, u } of priced) {
    const n = p.sizeSource === 'derived' && +(/^(\d+) × /.exec(p.size || '') || [])[1];
    if (p.implausible || !(n >= 3) || p.dim !== dim || !(p.base > 0)) continue;
    const single = p.base / n / n;
    const twin = priced.find((o) => o.p !== p && o.p.storeId === p.storeId && !/ × /.test(o.p.size || '')
      && Math.abs(o.p.base - single) <= 0.02 * single && samePackLine(o.p, p)
      && p.price >= 0.5 * n * o.p.price && p.price <= 1.1 * n * o.p.price);
    if (twin) p.implausible = { ratio: Math.round((u.perBase / twin.u.perBase) * 10) / 10, median: twin.u.perBase, direction: 'low', packTotal: true };
  }
}

export const PER_LB_PLACEHOLDER = 0.1;
const placeholderPerLb = (p, prefs = {}) => {
  const price = priceFor(p, prefs);
  if (!(price > 0) || price > PER_LB_PLACEHOLDER + 1e-9) return false;
  return p.soldBy === 'lb' || (p.dim === 'weight' && p.base >= 16);
};

export function flagImplausible(items, dim, prefs = {}) {
  const real = items.filter((p) => !placeholderPerLb(p, prefs));
  // The count dimension counts PACKAGES, so its median mixes a 50-sheet box of foil with a single
  // roll and a 2-pack of heavy duty. Distance from that median says nothing about whether a price
  // is right: it flagged six correct per-sheet foil prices as "price looks wrong" and a 500 ft
  // Kirkland roll, which is the cheapest foil in the sweep, as implausibly dear. Telling a shopper
  // a correct price looks wrong is the mirror image of showing a wrong one.
  const priced = real.map((p) => ({ p, u: unitFor(p, dim, prefs) })).filter((x) => x.u && Number.isFinite(x.u.perBase) && x.u.perBase > 0);
  if (real.length < items.length) {
    const typical = priced.length ? medianOf(priced.map((x) => x.u.perBase)) : 0;
    for (const p of items) {
      if (!placeholderPerLb(p, prefs)) continue;
      const u = unitFor(p, dim, prefs);
      p.implausible = { ratio: typical && u ? Math.round((u.perBase / typical) * 10) / 10 : 0, median: typical || 0, direction: 'low', placeholder: true };
    }
  }
  flagPackagePerLb(real, dim, prefs);
  flagSlugFigures(priced, dim);
  flagPackTotals(priced, dim);
  if (dim === 'count') {
    flagSizeOutliers(priced, dim);
    return items;
  }
  if (priced.length < 4) return items;
  const med = medianOf(priced.map((x) => x.u.perBase));
  if (!med) return items;
  for (const { p, u } of priced) {
    const ratio = u.perBase / med;
    const flag = (extra = {}) => {
      p.implausible = {
        ratio: Math.round(ratio * 10) / 10,
        median: med,
        // Which way it is wrong matters: too cheap wins the comparison and misleads, too dear
        // only looks silly.
        direction: ratio > 1 ? 'high' : 'low',
        ...extra,
      };
    };
    if (ratio >= IMPLAUSIBLE_HIGH || ratio <= 1 / IMPLAUSIBLE_LOW) flag();
    else if (ratio <= 1 / UNCONFIRMED_LOW && !statedUnit(p, dim)) {
      const vouched = priced.some((o) => o.p !== p && statedUnit(o.p, dim) && !sameName(o.p, p) && o.u.perBase <= u.perBase * CORROBORATES);
      if (!vouched) flag({ unconfirmed: true });
    }
  }
  flagSizeOutliers(priced, dim);
  flagLoneBargains(priced, dim, prefs);
  return items;
}

/**
 * A package price that is alone on BOTH shelves: far under everything else its own store sells for the
 * search, and far under every other store's cheapest.
 *
 * Kroger's "Celery Sticks", stated "1 lb", was 29c in Detroit and 39c in Indianapolis where the same
 * store's next celery is $2.99/lb and the next store's is 95c; Save-A-Lot's "White Onion", stated
 * "3 lb", was 43c in Columbus where its own 3 lb bags are $2.19-$3.62 (the Thanksgiving core list,
 * 22 Nov 2026). Both are a single piece's price on a catalogue weight. The ratio flags cannot see
 * them: the stores stated the sizes themselves, and at 0.16-0.31 of the median they are dearer than
 * a real doorbuster (0.12). What a real doorbuster has and these lack is company: a 10 lb bag of
 * potatoes at $1.99 is matched by the store down the road or carries a regular price, ALDI's 78c
 * stuffing sits beside ALDI's other stuffing. So a store's cheapest row is unconfirmed when ALL hold:
 *   - it is a package, not a price per pound (a 49c/lb bird stands on its price per pound);
 *   - the feed shows no markdown on it (no regular price above it, no sale flag, no card price);
 *   - the store has at least LONE_OWN_MIN other products priced for the search, and the row is at
 *     most LONE_OWN of the cheapest of them;
 *   - at least LONE_STORES_MIN other stores are priced, and the row is at most LONE_OTHERS of the
 *     cheapest of them.
 * Over 1,107 cached answers this flags four rows (the three above and Hy-Vee's "Fancy Pecans", 16 oz
 * at $3.99 in Minneapolis, where the same listing is $9.19 at Lunds & Byerlys) and no row carrying a markdown.
 * Weight and volume only, like the ratio flags: a count compares packages.
 */
const LONE_OWN = 0.3;
const LONE_OTHERS = 0.6;
const LONE_OWN_MIN = 4;
const LONE_STORES_MIN = 3;
const markedDown = (p, prefs = {}) => p.onSale === true || (p.regularPrice > 0 && p.regularPrice > priceFor(p, prefs) + 0.004) || usesMember(p, prefs);
function flagLoneBargains(priced, dim, prefs = {}) {
  if (dim === 'count') return;
  const byStore = new Map();
  for (const x of priced) {
    if (x.p.implausible || x.p.sizeConflict || !x.p.storeId) continue;
    if (!byStore.has(x.p.storeId)) byStore.set(x.p.storeId, []);
    byStore.get(x.p.storeId).push(x);
  }
  if (byStore.size < LONE_STORES_MIN + 1) return;
  const cheapest = new Map([...byStore].map(([id, rows]) => [id, rows.reduce((a, b) => (b.u.perBase < a.u.perBase ? b : a))]));
  const lone = [];
  for (const [id, c] of cheapest) {
    if (c.p.soldBy === 'lb' || c.p.sizeSource === 'perLb' || c.u.est || markedDown(c.p, prefs)) continue;
    const own = byStore.get(id).filter((x) => x !== c && !sameName(x.p, c.p)).map((x) => x.u.perBase);
    if (own.length < LONE_OWN_MIN || c.u.perBase > LONE_OWN * Math.min(...own)) continue;
    const others = [...cheapest].filter(([o]) => o !== id).map(([, x]) => x.u.perBase);
    if (c.u.perBase > LONE_OTHERS * Math.min(...others)) continue;
    lone.push({ c, typical: medianOf(own) });
  }
  for (const { c, typical } of lone) {
    c.p.implausible = { ratio: Math.round((c.u.perBase / typical) * 10) / 10, median: typical, direction: 'low', unconfirmed: true, lone: true };
  }
}

/**
 * The one population plausibility is judged against, on every screen and both platforms: the items
 * that score as real matches (RELEVANT), whatever the shopper's Show control says. The Show control
 * widens or narrows the LIST; it must not move the median, or the same price is "wrong" in one view
 * and fine in another — measured in round 1 at 12 items that lost their badge on "Everything".
 * Flags the objects passed in (callers hold them), and returns them.
 */
export function judgePlausibility(scoredItems, dim, prefs = {}) {
  if (!dim) return scoredItems;
  flagImplausible(scoredItems.filter((p) => (p.score ?? 0) >= RELEVANT), dim, prefs);
  return scoredItems;
}

/** May this row be a store's answer (its bar, the headline, the trip planner's pick)? */
export function headlineEligible(p, { answerFloor = RELEVANT } = {}) {
  if (!p || p.implausible || p.sizeConflict) return false;
  if (p.score != null && p.score < answerFloor) return false;
  return true;
}

export function bestPerStore(query, resultsByStore, { dim, include = [], exclude = [], prefs = {}, minScore = RELEVANT, inStockOnly = false } = {}) {
  const out = {};
  const scored = {};
  let all = [];
  let pool = [];
  for (const [storeId, items] of Object.entries(resultsByStore)) {
    const every = scoreItems(query, items || [], { include, exclude });
    // The plausibility pool is every real match (see judgePlausibility), NOT the caller's
    // minScore: a stricter answer threshold must not move the median the flags are judged by.
    pool = pool.concat(every.filter((p) => p.score >= RELEVANT));
    const s = every.filter((p) => p.score >= minScore && (!inStockOnly || p.available !== false));
    scored[storeId] = s;
    all = all.concat(s);
  }
  const d = dim || dominantDim(all);
  if (!d) return { dim: null, stores: {} };
  // Judge plausibility against the items the app has already decided ARE matches. Judging against
  // everything the store returned is judging against noise: the "pumpkin puree" pool carried
  // Costco sweet potatoes and baby-food pouches, and the medians that produced disagreed with the
  // iOS mirror on 49 items across 21 query groups — the phone and the website flagging different
  // prices in the same basket in the same ZIP.
  //
  // Still flags the ORIGINAL item objects, not the scored copies: callers (and the Compare view)
  // hold the originals, and scoreItems spreads them, so a flag set here travels where it is needed.
  const poolKeys = new Set(pool.map((p) => p.key));
  const originals = Object.values(resultsByStore).flat().filter((p) => p && poolKeys.has(p.key));
  flagImplausible(originals, d, prefs);
  const flagged = new Map(originals.filter((p) => p.implausible).map((p) => [p.key, p.implausible]));
  for (const list of Object.values(scored)) {
    for (const p of list) {
      const f = flagged.get(p.key);
      if (f) p.implausible = f;
    }
  }
  for (const [storeId, items] of Object.entries(scored)) {
    let best = null;
    for (const p of items) {
      const u = unitFor(p, d, prefs);
      if (!u) continue;
      // A price we cannot believe must not become the headline number for a store. Neither may a
      // row whose own two numbers disagree about how much is in the package (sizeConflict):
      // keeping the sizeText of Costco's "Sweet Potatoes, 5 lbs" / "10 lb" halved the unit price
      // and handed it the best-price badge, which is the least safe way to resolve a
      // contradiction we cannot settle without asking the retailer. Both still appear in the list.
      if (!headlineEligible(p, { answerFloor: minScore })) continue;
      if (!best || u.perBase < best.unit.perBase - 1e-9 || (Math.abs(u.perBase - best.unit.perBase) < 1e-9 && p.score > best.item.score)) {
        best = { item: p, unit: u };
      }
    }
    if (best) out[storeId] = best;
  }
  return { dim: d, stores: out };
}

/**
 * Best price per store for a saved watch, in the measure it was saved with. Salsa, sour cream and trays of shrimp with their
 * sauce were read as fluid ounces until 29 Dec 2026 and are ounces of weight now, so a watch saved before that would find
 * nothing: when a volume watch has no store left, its weight is tried. The figure per ounce is the same, and so its history and
 * its target stay true. No other way round, and never while a store answers: trying every measure turned an "ice cream" watch
 * into an ice cream machine, by the piece, on a day when one store answered.
 */
export function bestForWatch(query, resultsByStore, opts = {}) {
  const best = bestPerStore(query, resultsByStore, opts);
  if (opts.dim !== 'volume' || Object.keys(best.stores).length) return best;
  const byWeight = bestPerStore(query, resultsByStore, { ...opts, dim: 'weight' });
  return Object.keys(byWeight.stores).length ? byWeight : best;
}

/**
 * The unit and target a watch is shown with. What the shopper saved is never changed: on a day the answer comes in the other
 * measure (bestForWatch) both are shown per ounce, because a target of $45 a gallon is 35 cents an ounce, not $45 a pound.
 */
export function watchShown(w) {
  const dim = w.result?.dim;
  const own = DISPLAY_UNITS[w.displayUnit]?.factor ? DISPLAY_UNITS[w.displayUnit] : null;
  if (own && (!dim || own.dim === dim)) return { unit: w.displayUnit, target: w.target ?? null };
  const unit = dim ? displayUnitsFor(dim)[0] ?? null : null;
  if (!own) return { unit, target: w.target ?? null };
  return { unit, target: w.target == null || own.dim === 'count' || dim === 'count' ? null : w.target / own.factor };
}

/**
 * A store's cheapest item that the unit comparison had to leave out, when it is cheaper at the
 * register than the item shown as that store's best (or when the store has no comparable item).
 *
 * The owner's own store check: Cartworth showed Jewel-Osco's butter at $7.99 while Jewel had a
 * pound of Lucerne at $4.99 on the same Instacart page, stated only as "4 each". Four sticks have no
 * price per pound, so the box was dropped without a word and the store looked 60% dearer than its
 * shelf. Where the weight can be established (butterSticks in src/normalize.js) it now is; where it
 * cannot, the item is still the store's cheapest at the register and the shopper must be told it
 * exists rather than shown a "best" it beats. This names it; the UI says "Cheaper item not
 * comparable per lb: Lucerne Unsalted Butter, 4 ct, $4.99".
 *
 * Only real matches (minScore), in stock when the caller asks for that, not sold by the pound, not
 * flagged as an implausible price, and without a unit price in the comparison's dimension. "Cheaper"
 * is the package price, the only figure such an item has: it says nothing per pound, and the line
 * must not either. So it is judged only against a store answer that has a register price too — not
 * against a price per pound (Festival's "Butterball Frozen Turkey, 1 ea, $2.89" is not "cheaper"
 * than a $14.49/lb deli loaf; those two numbers do not measure the same thing). A store with no
 * comparable item at all is named too (hasBest false): it is otherwise simply missing from the
 * comparison, which is how Costco's only heavy cream vanished from a Chicago search.
 *
 * Measured over the 116 captured Thanksgiving query groups (912 store/query pairs): 128 store answers
 * were beaten at the register by an item the comparison had left out on round 1's code, among them
 * Jewel's butter; see the round-2 report for the list after this round's size fixes.
 *
 * Returns { storeId: { item, reason, hasBest } }, reason one of 'count' (a count where the
 * comparison is by weight or volume), 'sizeConflict' (its own name and size disagree), 'noSize' or
 * 'otherDim'.
 */
export function excludedCheaper(query, resultsByStore, best, { include = [], exclude = [], prefs = {}, minScore = RELEVANT, inStockOnly = false } = {}) {
  const d = best?.dim;
  const out = {};
  if (!d) return out;
  for (const [storeId, items] of Object.entries(resultsByStore || {})) {
    let cheapest = null;
    for (const p of scoreItems(query, items || [], { include, exclude })) {
      if (p.score < minScore || (inStockOnly && p.available === false) || p.soldBy === 'lb' || p.implausible) continue;
      if (unitFor(p, d, prefs)) continue;
      const price = priceFor(p, prefs);
      if (!(price > 0)) continue;
      if (!cheapest || price < priceFor(cheapest, prefs) - 1e-9) cheapest = p;
    }
    if (!cheapest) continue;
    const shown = best.stores?.[storeId]?.item;
    if (shown) {
      const register = shown.soldBy === 'lb' ? shown.estPkg : priceFor(shown, prefs);
      if (!(register > 0) || !(priceFor(cheapest, prefs) < register - 0.004)) continue;
    }
    const reason = cheapest.sizeConflict ? 'sizeConflict' : cheapest.dim === 'count' ? 'count' : !cheapest.dim ? 'noSize' : 'otherDim';
    out[storeId] = { item: cheapest, reason, hasBest: !!shown };
  }
  return out;
}

/**
 * Real matches sold by the pound that the headline's dimension cannot rank, one per store, cheapest
 * pound first. The headline must say they exist.
 *
 * Phoenix's cheapest pumpkins in the third Halloween run were Bashas' at 44¢/lb and El Super's at
 * 33¢/lb, and the per-each "Best price" was a $2.19 small pumpkin. A per-lb pumpkin has no honest
 * price per pumpkin (pieceWeightVaries in shared/units.js: the retailers' own estimates ran from a
 * quarter pound to ten), so instead of inventing one the card says these are listed separately and
 * at what price. Produce with a typical piece weight (bananas, onions) has an estimated per-each
 * price and is ranked, so it never appears here. Returns [{ storeId, item, perLb }].
 */
export function perLbAside(items, dim, { prefs = {}, answerFloor = RELEVANT } = {}) {
  if (!dim || dim === 'weight') return [];
  const best = {};
  for (const p of items || []) {
    if (p.soldBy !== 'lb' || p.unit?.[dim] || p.implausible || !(p.score >= answerFloor)) continue;
    const perLb = priceFor(p, prefs);
    if (!(perLb > 0)) continue;
    if (!best[p.storeId] || perLb < best[p.storeId].perLb) best[p.storeId] = { storeId: p.storeId, item: p, perLb };
  }
  return Object.values(best).sort((a, b) => a.perLb - b.perLb || (a.storeId < b.storeId ? -1 : 1));
}

// ---------- price bases and the savings line ----------

/**
 * How far a listed price can sit from the shelf price at the shopper's own store, by basis.
 *
 * 'online' is the store's own Instacart listing, which the directory labels "Prices vary from
 * in-store". MEASURED in round 2, the one legitimate way: the same chain's printed weekly ad (Flipp)
 * against its Instacart listing of the same product and package, same ZIP, same week, 24 pairs
 * checked by hand plus the owner's own in-store check of Jewel. Instacart ran 0% to 20.0% above the
 * shelf (median 13.3%, mean 10.7%); Jewel 13 pairs, median 14.3%, max 20.0% (the owner's Lucerne
 * pound: $4.99 against Jewel's own $4.49, $6.99 against $5.99; Kerrygold $7.99 against $6.99). It
 * never ran meaningfully below (-0.2% once: a $4.99 listing against a $5.00 card price). Three
 * less certain pairs (a 2-for deal, an ad that prints no size) reached 34% and 43%. So an online
 * price is taken to be up to 25% above the shelf — below: 0.20 of the listed price — which covers
 * all 24 confident pairs; the round-1 figure of 0.15 (a 17.6% markup) covered 21 of them and was
 * why a Jewel listing could still "lose" to a shelf price its own store would have beaten.
 * Instacart storefronts that sell at in-store prices (Woodman's, Tony's, ALDI) are 'shelf': their
 * three pairs matched the ad to the cent.
 *
 * 'national' is a chain-wide listing answered by another location, with no address and no
 * distance, which can sit either side of the local price. Not measurable from anything captured;
 * +/-25% is a stated assumption (see the owner question in the round-2 report). 'est' is a unit
 * price worked out from a typical piece weight.
 */
export const BASIS_SPREAD = {
  shelf: { below: 0, above: 0 },
  online: { below: 0.2, above: 0 },
  national: { below: 0.25, above: 0.25 },
};
const EST_SPREAD = 0.3;
const BASIS_WORD = { shelf: 'shelf price', online: 'online price', national: 'chain-wide price' };
const BOTH_WORD = { online: 'both online prices', national: 'both chain-wide prices' };

function claimSide(x) {
  if (!x) return null;
  // Accepts a bestPerStore entry ({ item, unit }), a Compare-view row (product fields + cmp), or
  // a plain { product, perBase, est } — the three shapes the callers hold.
  const p = x.item || x.product || x;
  // Only a bestPerStore entry ({ item, unit }) has a single `unit`; a product or a Compare row carries
  // a `unit` MAP keyed by dimension, and reading that as one price found none (the web headline's
  // savings line never showed).
  const entry = !!(x.item && x.unit);
  const perBase = entry ? x.unit.perBase : x.cmp != null ? x.cmp : x.perBase;
  const est = !!(entry ? x.unit.est : x.cmp != null ? x.cmpEst : x.est);
  // A figure read from the listing's own slug (otherDimFromSlug) is badged "est." and never quoted as
  // a number, but it is the listing's size, not a typical piece weight: it is either right or far out
  // (flagSlugFigures), never 30% out. Given EST_SPREAD, Woodman's 7.93¢/oz pie crusts were "about the
  // same" as ALDI's 13.3¢ (Chicago, 22 Nov 2026), and 27 cached pie crust and dinner roll answers said
  // so at gaps of 25% or more. Only a typical-weight estimate is `rough`.
  const slug = !!(entry ? x.unit.slug : x.cmp != null ? x.cmpSlug : x.slug);
  const basis = BASIS_SPREAD[p.priceBasis] ? p.priceBasis : 'shelf';
  return { storeId: p.storeId, perBase, est, rough: est && !slug, basis, flagged: !!(p.implausible || p.sizeConflict) };
}

function spreadOf(side) {
  const b = BASIS_SPREAD[side.basis];
  const e = side.rough ? EST_SPREAD : 0;
  return { below: Math.max(b.below, e), above: Math.max(b.above, e) };
}

/**
 * The line under the best price, decided once for the website and the phone.
 *
 * "20.4c/lb (46%) less than the next-best store" is a claim about two prices, and it is only as
 * true as the less certain of them. At 53142 the headline said ALDI's shelf price was "1% less than
 * the next-best store, walmart" — a chain-wide listing from another location — and "1% less than
 * festivalfoods", an online price the app itself labels as varying from in-store. 11 of 19 basket
 * searches there had a headline like that. The rules:
 *
 *   - Never against a price the app has flagged (implausible, or sizes that disagree), on either
 *     side: "88% less than Festival" was quoted against a row badged "price looks wrong". -> null
 *   - An exact saving (amount and percent) only between two prices of the SAME basis, neither an
 *     estimate, and only when it rounds to at least 1%. -> kind 'exact'
 *   - Across bases, or with an estimate on either side, no number at all. If the winner is cheaper
 *     even after each price is moved to the far edge of its basis's spread (BASIS_SPREAD), say so
 *     without a number -> kind 'ahead'. If it is not, the ordering itself is inside the noise and
 *     the line says that no saving is claimed -> kind 'close'.
 *   - A figure read from a listing's slug is an estimate in name only: no number is quoted for it,
 *     but it carries no estimate spread. Against a price of the same basis it is 'ahead' from 1%,
 *     as two stated prices would be 'exact', and 'close' under that.
 *   - No runner-up, or a runner-up that is not dearer -> null.
 *
 * Every basis may still be RANKED: the list and the per-store chart order all of them, each wearing
 * its basis badge. What changes with the basis is only what may be said about the gap.
 *
 * Returns null or { kind, storeId, basis, pct?, diffPerBase?, text }. `text` is final except for
 * three placeholders the UI fills with its own formatting: {amount} (diffPerBase in the display
 * unit), {unit} (the display unit's label) and {store} (the runner-up's short name). Both clients
 * must render `text` and nothing else, so the phone and the website say the same sentence.
 */
/** How the dearer of two sides relates to the cheaper: 'exact', 'ahead', 'close', or null if b is not dearer. */
function relation(a, b) {
  if (!(a.perBase > 0) || !(b.perBase > a.perBase)) return null;
  if (a.basis === b.basis && !a.rough && !b.rough) {
    const pct = Math.round((1 - a.perBase / b.perBase) * 100);
    if (!a.est && !b.est) return pct >= 1 ? 'exact' : null;
    // A slug figure on either side: the same comparison, said without a number.
    return pct >= 1 ? 'ahead' : 'close';
  }
  return a.perBase * (1 + spreadOf(a).above) < b.perBase * (1 - spreadOf(b).below) ? 'ahead' : 'close';
}

export function savingsClaim(best, runnerUp) {
  const a = claimSide(best);
  const b = claimSide(runnerUp);
  if (!a || !b) return null;
  if (a.flagged || b.flagged) return null;
  const rel = relation(a, b);
  if (!rel) return null;
  // The parenthesis always describes the RUNNER-UP's price; the winner's own basis and "est." are
  // already badged on the headline itself.
  const qualifier = b.est ? 'estimated price' : BASIS_WORD[b.basis];
  if (rel === 'exact') {
    const pct = Math.round((1 - a.perBase / b.perBase) * 100);
    // Two online (or two chain-wide) listings compare exactly AS LISTINGS, and the sentence says so:
    // it is not a claim about either shelf.
    const as = BOTH_WORD[b.basis] ? ` (${BOTH_WORD[b.basis]})` : '';
    return { kind: 'exact', storeId: b.storeId, basis: b.basis, pct, diffPerBase: b.perBase - a.perBase, text: `{amount}/{unit} (${pct}%) less than the next-best store, {store}${as}` };
  }
  if (rel === 'ahead') return { kind: 'ahead', storeId: b.storeId, basis: b.basis, text: `Less than the next-best store, {store} (${qualifier})` };
  return { kind: 'close', storeId: b.storeId, basis: b.basis, text: `About the same as {store} (${qualifier}), so no saving is claimed` };
}

/**
 * Where every store stands against the listed winner, once each price is allowed the spread its
 * basis carries (BASIS_SPREAD). The per-store chart and the result list rank stores by listed price;
 * that order is only a claim about the listings. An Instacart price within the Instacart markup of
 * a shelf price is not evidence that the store is dearer — Jewel's $4.99 pound of Lucerne is $4.49 on
 * Jewel's own shelf — so such a store is 'close' to the winner, not 'dearer', and the UI must not
 * present it as beaten (see the round-2 handoff). Same rule as savingsClaim's 'close': the store's
 * lowest possible shelf price is at or below the winner's highest; between two prices of one basis,
 * a gap under 1% is 'close' too.
 *
 * Returns [{ storeId, perBase, basis, est, low, high, verdict }] cheapest listed first; verdict is
 * 'best' (the listed winner), 'close' or 'dearer'.
 */
const BASIS_RANK = { shelf: 0, online: 1, national: 2 };
/**
 * Order two equal unit prices: the store's own shelf price before an online (Instacart) listing,
 * before a chain-wide one, and an exact figure before an estimate. Equal prices used to fall to the
 * store id, so in the St. Patrick's run Mariano's Instacart listing ($3.99 for 5 lb of carrots) was
 * named the best price over the identical $3.99 on Woodman's shelf: "marianos" < "woodmans".
 */
export function tieBreak(a, b) {
  return (BASIS_RANK[a.basis ?? a.priceBasis] ?? 1) - (BASIS_RANK[b.basis ?? b.priceBasis] ?? 1)
    || (a.est || a.cmpEst ? 1 : 0) - (b.est || b.cmpEst ? 1 : 0);
}
/**
 * The order of the stores' best rows: cheaper first, then tieBreak, then the store id. The web page and standings() both
 * use it, so in a tie the store called "Best" is the one the others are measured against. The page used to keep the order
 * the stores answered in: in Atlanta, Sprouts' $3.99 strawberries were "Best" and "≈ same" at once, beside ALDI's $3.99
 * with no label (29 Dec 2026).
 */
export const byBestPrice = (a, b) => (a.perBase ?? a.cmp) - (b.perBase ?? b.cmp) || tieBreak(a, b) || (a.storeId < b.storeId ? -1 : a.storeId > b.storeId ? 1 : 0);

/**
 * Order two stores' best prices for a watch: cheaper unit price first; at the same price the shelf
 * price before an online or chain-wide listing and an exact figure before an estimate (tieBreak),
 * then the store id so the answer never depends on the order the stores answered in. A whole-turkey
 * watch in Chicago (13 Nov 2026) headlined Mariano's Instacart 99¢/lb over ALDI's 99¢ shelf price.
 * Rows are [storeId, { unitPerBase, priceBasis, est }], as a watch result's stores are.
 */
export function byWatchPrice([aId, a], [bId, b]) {
  return a.unitPerBase - b.unitPerBase || tieBreak(a, b) || (aId < bId ? -1 : aId > bId ? 1 : 0);
}

/**
 * A weekly-ad price that beats every price the stores list. Ads are not ranked with the listings (an
 * ad price has conditions, a limit and often no package size), so the best price stays the best
 * listed one; this is the ad the shopper should still hear about. Mariano's ad on 13 Nov 2026 had
 * Jennie-O frozen turkey at 58¢/lb with card, below every listed whole turkey in Chicago (99¢), and
 * Cartworth said 99¢.
 *
 * Only a per-pound ad price can be set against a per-pound listing: "$8.99" for a turkey breast says
 * nothing about how much breast. `ads` are the search's ad deals (scored by relevance); `best` is
 * { perBase, dim } of the best listing, per ounce for weight. Returns { deal, perBase } or null.
 */
export function adBeatsBest(ads, best) {
  if (!best || best.dim !== 'weight' || !(best.perBase > 0)) return null;
  let top = null;
  for (const d of ads || []) {
    if (!d.perLb || !(d.each > 0) || (d.score ?? 0) < RELEVANT || d.week === 'next') continue;
    const perBase = d.each / 16;
    if (perBase < best.perBase - 1e-9 && (!top || perBase < top.perBase)) top = { deal: d, perBase };
  }
  return top;
}

/** An ad deal's conditions, in the shopper's words: ["with card", "digital coupon", "limit 5"]. */
export function adTerms(d) {
  const t = [];
  if (d.needsCard) t.push('with card');
  if (d.needsCoupon) t.push('digital coupon');
  if (d.mustBuy > 1) t.push(`buy ${d.mustBuy}`);
  if (d.minSpend > 0) t.push(`with a $${d.minSpend} purchase`);
  const limit = d.limit || +(/\blimit\s+(\d+)/i.exec(d.disclaimer || '')?.[1] || 0);
  if (limit > 0) t.push(`limit ${limit}`);
  return t;
}

/**
 * Which row the other stores are measured against for "≈ same": the cheapest row, unless that is a
 * chain-wide ('national') listing and a local price exists, then the cheapest local one. A national
 * price carries +/-25%, so measured against it nearly every store came out "≈ same" (Detroit, 9 Nov
 * QA: 9 of 10 rows on "celery"), which says nothing. The cheapest local row itself is 'close' to the
 * national winner (it is inside that spread), and every other row is compared with it. Rows must be
 * sorted cheapest first. Mirrors Compare.closeAnchor in ios/App/Core/Compare.swift.
 */
export function closeAnchor(rows) {
  if (!rows.length || (rows[0].basis ?? rows[0].priceBasis) !== 'national') return 0;
  const i = rows.findIndex((r) => (r.basis ?? r.priceBasis) !== 'national');
  return i < 0 ? 0 : i;
}

export function standings(stores) {
  const rows = [];
  for (const [storeId, entry] of Object.entries(stores || {})) {
    const s = claimSide(entry);
    if (!s || !(s.perBase > 0)) continue;
    const sp = spreadOf(s);
    rows.push({ storeId, perBase: s.perBase, basis: s.basis, est: s.est, low: s.perBase * (1 - sp.below), high: s.perBase * (1 + sp.above), verdict: 'dearer' });
  }
  rows.sort(byBestPrice);
  if (!rows.length) return rows;
  rows[0].verdict = 'best';
  // Exactly the savings line's rule (relation): a store is 'dearer' only when the line under the
  // headline could say so about it, by a number or in words.
  const anchor = rows[closeAnchor(rows)];
  for (const r of rows.slice(1)) {
    if (r === anchor) { r.verdict = 'close'; continue; }
    const rel = relation(anchor, r);
    r.verdict = rel === 'exact' || rel === 'ahead' ? 'dearer' : 'close';
  }
  return rows;
}

/**
 * The same rules for "saves $X" between two trip plans (src/list.js plan()). A plan's total adds up
 * prices of whatever basis each line was bought at, so an exact dollar saving is stated only when
 * every line of both plans is a shelf price; otherwise the plans are compared on the range each
 * total could really be in (`low`..`high`, from BASIS_SPREAD) and the line is 'ahead' (cheaper even
 * at the far edges) or 'close' (no saving claimed). Returns null when `plan` is not cheaper, or
 * { kind, amount?, text } with {amount} left for the UI's money formatting.
 */
export function planSavingsClaim(plan, other) {
  if (!plan || !other || !(other.total > plan.total)) return null;
  const shelfOnly = (p) => Array.isArray(p.bases) && p.bases.every((b) => b === 'shelf');
  if (shelfOnly(plan) && shelfOnly(other)) {
    const amount = Math.round((other.total - plan.total) * 100) / 100;
    return amount >= 0.01 ? { kind: 'exact', amount, text: 'saves {amount}' } : null;
  }
  const high = plan.high ?? plan.total;
  const low = other.low ?? other.total;
  if (high < low) return { kind: 'ahead', text: 'cheaper, but some prices are online or chain-wide, so the exact saving is not known' };
  return { kind: 'close', text: 'about the same once online and chain-wide prices are allowed for' };
}

// ---------- trip planner amounts ----------

/**
 * How much of a list item to cost at every store (in base units).
 *
 * From the shopper's own text when it states a size. "chicken broth 32 oz" is what people type for
 * a quart, and the old rule only honoured a size in the SAME dimension as the matches: "32 oz"
 * parses as a weight, broth compares by volume, so the shopper's quantity was silently replaced by
 * the median package — Costco's 6 x 32 fl oz case, 192 fl oz, billed at $12.43 in a trip total
 * when 32 oz costs about $2.07. A plain "oz" against liquid matches is read as fluid ounces, the
 * same reading coerceLiquid gives a label that says "oz" on a drink. A size that cannot be used in
 * the comparison's dimension at all ("eggs 2 lb") is reported back as `unused` so the UI can say
 * it was not used, instead of pricing some other amount as if it were what was asked.
 *
 * Otherwise from the matches' median package: sizes[floor(n/2)], always a package size some store
 * in the results actually sells. The median moves with whichever results a device happened to
 * get — the two shipped screenshot sets costed "orange juice" at 46 and 50 fl oz, $2.51 and $2.73
 * at the same store for the same carton — and neither printed the amount. Round 2 considered
 * snapping it to a fixed ladder of amounts (1, 1.5, 2, 3, 4, 6, 8, 12, 16, 24, 32, 48 ...) and
 * measured it on 226 captured query groups: it moved 83 of the 226 costed amounts, by x0.75 to
 * x1.20 — a 14.5 oz can of green beans costed as 16 oz, 10.5 oz of condensed soup as 12, a 32 lb
 * turkey as 24 — amounts no store sells, to fix a disagreement that printing the amount already
 * makes honest. So the amount stays a real package, and both UIs print it beside every cost
 * (costedAmount in public/js/views/list.js, CostedAmount on iOS).
 *
 * Returns { base, fromText, unused? }.
 */
export function referenceAmount(text, items, dim) {
  const s = parseSize(text);
  if (s && s.base && !s.perWeight) {
    if (s.dim === dim) return { base: s.base, fromText: true };
    if (dim === 'volume' && s.dim === 'weight' && ['oz', 'ounce', 'ounces', 'onz'].includes(s.unit)) return { base: s.base, fromText: true };
  }
  const unused = s && s.base && !s.perWeight ? formatSize(s) : undefined;
  const out = (base) => (unused ? { base, fromText: false, unused } : { base, fromText: false });
  if (dim === 'weight' && items.some((p) => p.dim === 'weight' && p.soldBy === 'lb')) {
    const fixed = items.filter((p) => p.dim === 'weight' && p.base).map((p) => p.base).sort((a, b) => a - b);
    return out(fixed.length ? fixed[Math.floor(fixed.length / 2)] : 16);
  }
  const sizes = items.filter((p) => p.dim === dim && p.base).map((p) => p.base).sort((a, b) => a - b);
  if (!sizes.length) return out(dim === 'count' ? 1 : 16);
  return out(sizes[Math.floor(sizes.length / 2)]);
}

/** Strip a trailing/leading size from list text so it can be searched ("milk 1 gal" -> "milk"). */
export function searchTextFor(text) {
  const t = String(text || '').trim();
  const cleaned = t
    .replace(/\b\d+(?:\.\d+)?\s*(?:x\s*\d+(?:\.\d+)?\s*)?(?:fl\.?\s*oz|oz|lbs?|pounds?|gal(?:lons?)?|qt|quarts?|ct|count|pk|pack|dozen|doz|l|ml|g|kg)\b\.?/gi, ' ')
    .replace(/\s+/g, ' ')
    .trim();
  return cleaned || t;
}
