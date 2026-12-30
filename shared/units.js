// Package-size parsing and unit-price math. Shared by the server and the browser.
//
// Every size is normalized to one of three dimensions with a base unit:
//   weight -> ounces (oz), volume -> fluid ounces (floz), count -> each (ct)
// Unit prices are stored per base unit and converted for display.

export const DIMS = ['weight', 'volume', 'count'];

const UNIT_ALIASES = {
  // weight (value = ounces)
  oz: ['weight', 1], ounce: ['weight', 1], ounces: ['weight', 1], onz: ['weight', 1], wt: ['weight', 1],
  lb: ['weight', 16], lbs: ['weight', 16], pound: ['weight', 16], pounds: ['weight', 16],
  g: ['weight', 0.03527396], gr: ['weight', 0.03527396], gm: ['weight', 0.03527396], gram: ['weight', 0.03527396], grams: ['weight', 0.03527396],
  kg: ['weight', 35.27396], kgs: ['weight', 35.27396], kilo: ['weight', 35.27396], kilogram: ['weight', 35.27396], kilograms: ['weight', 35.27396],
  mg: ['weight', 0.00003527396],
  // volume (value = fluid ounces)
  floz: ['volume', 1], fz: ['volume', 1], fo: ['volume', 1], 'fluid ounce': ['volume', 1], 'fluid ounces': ['volume', 1],
  gal: ['volume', 128], gals: ['volume', 128], gallon: ['volume', 128], gallons: ['volume', 128], gl: ['volume', 128],
  qt: ['volume', 32], qts: ['volume', 32], quart: ['volume', 32], quarts: ['volume', 32],
  pt: ['volume', 16], pts: ['volume', 16], pint: ['volume', 16], pints: ['volume', 16],
  cup: ['volume', 8], cups: ['volume', 8],
  l: ['volume', 33.8140227], lt: ['volume', 33.8140227], ltr: ['volume', 33.8140227], liter: ['volume', 33.8140227], liters: ['volume', 33.8140227], litre: ['volume', 33.8140227], litres: ['volume', 33.8140227],
  ml: ['volume', 0.0338140227], mls: ['volume', 0.0338140227], milliliter: ['volume', 0.0338140227], milliliters: ['volume', 0.0338140227],
  cl: ['volume', 0.338140227],
  // count (value = each)
  ct: ['count', 1], cnt: ['count', 1], count: ['count', 1], each: ['count', 1], ea: ['count', 1],
  pc: ['count', 1], pcs: ['count', 1], piece: ['count', 1], pieces: ['count', 1],
  pk: ['count', 1], pack: ['count', 1], packs: ['count', 1], pkg: ['count', 1],
  dozen: ['count', 12], dz: ['count', 12], doz: ['count', 12],
  roll: ['count', 1], rolls: ['count', 1], sheet: ['count', 1], sheets: ['count', 1],
  bunch: ['count', 1], head: ['count', 1], bag: ['count', 1], can: ['count', 1], cans: ['count', 1],
  bottle: ['count', 1], bottles: ['count', 1], bar: ['count', 1], bars: ['count', 1],
  pouch: ['count', 1], pouches: ['count', 1], stick: ['count', 1], sticks: ['count', 1],
  capsule: ['count', 1], capsules: ['count', 1], pod: ['count', 1], pods: ['count', 1], 'k-cup': ['count', 1], 'k-cups': ['count', 1],
  tablet: ['count', 1], tablets: ['count', 1], load: ['count', 1], loads: ['count', 1], wipes: ['count', 1],
  egg: ['count', 1], eggs: ['count', 1], unit: ['count', 1], units: ['count', 1],
};

// Multi-word aliases must be matched before single words.
const UNIT_PATTERN = [
  'fl\\.?\\s*oz\\.?', 'fluid\\s+ounces?', 'k-cups?',
  ...Object.keys(UNIT_ALIASES).filter((k) => !k.includes(' ') && !k.includes('-')).sort((a, b) => b.length - a.length),
].join('|');

// Longest alternatives first: "1 1/2" must match as a mixed number, not as "1" followed by "1/2".
const NUM = '(\\d+\\s+\\d+\\/\\d+|\\d+\\/\\d+|\\d+(?:\\.\\d+)?|\\.\\d+)';
const SIZE_RE = new RegExp(`${NUM}\\s*(?:-|to)?\\s*(?:${NUM}\\s*)?(${UNIT_PATTERN})\\b\\.?`, 'i');
/**
 * A gram figure followed by a nutrient is a nutrition claim, not the package. Meijer lists
 * "Kellogg's Froot Loops With Marshmallows Breakfast Cereal 12g Whole Grains Family Size 16.2 oz":
 * the first size in the name is 12 g, so the name "said" 12 g against a stated 16.2 oz and the
 * size-conflict guard fired on a row whose numbers agree. Tony's "Pop-Tarts ..., 10g Protein" and
 * Sam's "Jif ..., 7g Protein (7% DV)" are the same shape in the captured results. Such a figure is
 * skipped and the next size in the text is used, if there is one.
 */
const NUTRIENT_AFTER_RE = /^\s*(?:of\s+)?(?:whole\s+grains?|protein|fib(?:er|re)|(?:added\s+|total\s+)?sugars?|(?:net\s+)?carbs?|carbohydrates?|(?:sat(?:urated)?\s+|trans\s+)?fat|sodium|caffeine|collagen)\b/i;
const SIZE_RE_ALL = new RegExp(SIZE_RE.source, 'gi');
const NUTRITION_CLAIM_RE = new RegExp(`(?<![\\d.])\\d+(?:\\.\\d+)?\\s*(?:g|gr|gm|grams?|mg)\\b(?=${NUTRIENT_AFTER_RE.source.slice(1)})`, 'gi');

/**
 * A slash between two whole numbers is a fraction only when it reads like one. "3/4 lb" and "1/2
 * gal" are; "4/4 oz" (Kroger's "4/4 oz Elgin Stick ... Butter 1 lb": four 4 oz sticks) and "24/16
 * Oz" (Cermak's panela: a 24-count case of the 16 oz unit it sells) are pack notation, and parsed
 * as fractions they said 1 oz and 1.5 oz and set off the size-conflict guard against correct rows.
 * Which side is the count is not knowable — 4x4 is the retail pack, 24x16 is the wholesaler's case —
 * so such a figure is not read as a size at all, and the next size in the text is used instead.
 */
function packNotation(numText) {
  const f = /^(\d+)\/(\d+)$/.exec(String(numText || '').trim());
  if (!f) return false;
  const a = +f[1], b = +f[2];
  const gcd = (x, y) => (y ? gcd(y, x % y) : x);
  return a >= b || gcd(a, b) > 1;
}

/**
 * Two numbers with no dash or "to" between them are a range only when they read as one: Martin's "YOUNG
 * TURKEY 10 16LB" is 10 to 16 lb, but in "Shrimp Ring 31-37 16 oz" the 37 closes a count grade (31 to 37
 * shrimp a pound) and in "1 0.5 gal" ("1 Half Gallon") the second number is the size. Meijer's ring read as
 * 37 oz and was withheld (the New Year's run, 29 Dec 2026).
 */
function notARange(s, m) {
  const gap = m[0].slice(m[1].length, m[0].indexOf(m[2], m[1].length));
  if (/-|to/i.test(gap)) return false;
  return parseNumber(m[2]) <= parseNumber(m[1]) || /\d\s?-$/.test(s.slice(0, m.index));
}

/** First size in `s` that is not a nutrition claim or pack notation. Same shape as String#match. */
function matchSize(s) {
  SIZE_RE_ALL.lastIndex = 0;
  let m;
  while ((m = SIZE_RE_ALL.exec(s))) {
    const u = lookupUnit(m[3]);
    if (u && u.dim === 'weight' && /^(?:g|gr|gm|grams?|mg)$/.test(u.key) && NUTRIENT_AFTER_RE.test(s.slice(m.index + m[0].length))) continue;
    if (packNotation(m[1]) || packNotation(m[2])) continue;
    if (m[2] != null && notARange(s, m)) { SIZE_RE_ALL.lastIndex = m.index + m[0].indexOf(m[2], m[1].length); continue; }
    return m;
  }
  return null;
}
// "12 x 12 fl oz", "12 pk / 12 fl oz", "6 ct, 16.9 fl oz", "24 - 16.9 fl oz", "12pk 12oz".
// (?<![\d.]) stops the count being digits pulled out of a decimal: without it "1.5-2 lb" parsed
// as five 2-lb packs and priced a chicken breast at 7 cents a pound.
// A bare "/" separator is excluded because "3/4 lb" is a fraction, not three 4-lb packs; a
// slash-separated multipack ("12 pk / 12 fl oz") still matches via the pack-word branch.
// A "#10 Can" is a can size, not ten cans: Smart & Final's "Ocean Spray Whole Cranberry Sauce, ...,
// #10 Can, 117oz" read as 10 x 117 oz, $0.16/lb (every cached answer re-scored, 19 Nov 2026).
const MULTI_RE = new RegExp(
  `(?<![\\d.#])(\\d+)\\s*-?\\s*(?:x|×|pk\\.?|pack|ct\\.?|count|cans?|bottles?)\\s*(?:\\/|,|x|×|-|of)?\\s*${NUM}\\s*(${UNIT_PATTERN})\\b`,
  'i'
);
const MULTI_RE_1B = new RegExp(
  `(?<![\\d.])(\\d+)\\s*(?:,|x|×|-|of)\\s*${NUM}\\s*(${UNIT_PATTERN})\\b`,
  'i'
);
const MULTI_RE_2 = new RegExp(`(?<![\\d.])(\\d+)\\s*(?:pk\\.?|pack|ct\\.?|count)\\s+${NUM}\\s*(${UNIT_PATTERN})\\b`, 'i');
/**
 * A COUNT WORD before the size ("12 ct, 15 oz", "6-Pack, 5.63 LB", "24 Count, 6.75 FL OZ") says
 * how many of something there are, but not whether the size that follows is each one or all of
 * them. An explicit multiplication sign ("4 x 14.4 oz") does say, and is not covered here.
 *
 * Read as a multipack, "Sara Lee Hawaiian Rolls, 12 ct, 15 oz" became 12 x 15 oz = 180 oz: 23.9c/lb
 * for rolls that are $2.87/lb, which took the BEST PRICE headline at 53211 with "46% less" on top.
 * The bag holds twelve rolls and weighs 15 oz in all.
 *
 * Measured, not guessed. Every listing round 1 captured (7,939 distinct name/size pairs, four ZIPs)
 * was scanned for a count word directly before a size, and each of the 11 hits classified by hand
 * against its price, stated size and URL:
 *   - VOLUME, 5 of 5 are packs of N containers: SunnyD "24 Count, 6.75 FL OZ Bottles" at $9.32,
 *     ALDI juice "6 Pack, 8 fl oz Bottles" (stated size 48 fl oz = 6 x 8), "8 Pack, 6.75 fl oz
 *     Juice Boxes" twice, a "6 pack, 12 fl oz" cider. Drinks are labelled per container.
 *   - WEIGHT, 3 of 4 state the whole package: the Sara Lee rolls (stated size "12 ct"), Sam's
 *     "Hamburger Buns, 16 count, 30 oz" (stated "16 ct"; 30 lb of buns for $4.93 is not a thing),
 *     and Sam's "Hormel Chili with Beans 6-Pack, 5.63 LB" (stated "15 oz": 6 x 15 oz IS 5.63 lb, so
 *     the multipack reading priced it at 40c/lb against a true $2.39). This is the US NET WT
 *     convention: the count is pieces, the weight is the package. The same names with other words
 *     in between ("Artesano 12 ct, White, Bakery Rolls, Dinner Rolls, 18 oz") were already read as
 *     the package, and 11 of those 12 are right to be; only adjacency ever made them multiply. The
 *     twelfth, ALDI "Lunch Buddies 12pk ..., 3.2 oz Pouch", is priced from its stated 38.4 oz.
 *   - The fourth, Costco "Artesano the Original Bakery Bread, 2-count, 20 oz" at $7.08, really is
 *     two 20 oz loaves; Costco's stated size is "20 oz", one loaf, which is how warehouse clubs
 *     state every multipack. That is settled in pickSize (src/normalize.js), which has the stated
 *     size, not here: the parse alone cannot tell these apart, and when it cannot, it takes the
 *     reading that cannot make a price too cheap. A missed pack is too dear and loses; an invented
 *     one is too cheap and wins.
 * (?<![\d.]) as in MULTI_RE. ' x ' and '×' are not count words and keep the multipack reading.
 *
 * Only words that count PIECES qualify: ct, count, cnt, and "pack" spelled out. The abbreviation
 * "pk" and a container noun ("6 cans, 15 oz") count PACKAGES, and keep the multipack reading.
 * Measured in round 2 over every captured name that uses "Npk" (16 distinct products): 15 are
 * packs of units — Whole Foods cider, broth and green-bean "4pk"/"6pk"/"9pk", ALDI "Lunch Buddies
 * 12pk", duraflame "6pk" of 6 lb logs that Instacart itself states as "6 x 6 lb". The sixteenth,
 * King's Hawaiian "Savory Butter Rolls 4PK" (stated 4 ct), counts rolls but states no weight, so
 * this rule never sees it.
 * Round 2's first cut included "pk" here and read "12pk 12oz" — a twelve-pack of cans — as one
 * 12 oz package, twelve times too dear; the iOS suite's "unambiguous multipack" control caught it.
 * Whole Foods' own titles show the same split: 8 of 8 "pk" titles are packs of units, while its
 * spelled-out "N Pack"/"N Count" titles state the whole box (see splitNameSize in
 * src/adapters/wholefoods.js).
 */
/**
 * A COUNT AFTER a weight, written "9ct" or "48 Count" with no hyphen, is as ambiguous as a count
 * before it. Measured over every captured name of the form "M oz, N count" (153, round 3):
 *   - "N-count" / "N-pack" with a hyphen is Costco's and Sam's multipack spelling, and every one is
 *     N units of M ("Kerrygold Pure Irish Butter, Salted, 8 oz, 4-count").
 *   - "N pack" / "N pk" count packages, as COUNT_WORD_FIRST_RE's note found.
 *   - "N ct" / "N count" on a WEIGHT splits: "Tillamook Farmstyle Medium Cheddar Cheese Slices,
 *     8oz, 9ct" is nine slices in an 8 oz pack (stated 8 oz, $5.49) and "Ferrero Rocher ..., 21.2 oz,
 *     48 Count" is 48 chocolates in 21.2 oz; read as packs they were 9x and 48x too cheap, and the
 *     Tillamook slices took Chicago's cheddar headline at $1.22/lb in the round-3 price check.
 *     "Tillamook ... Snack Portions, 0.75oz, 10ct", "Chobani Greek Yogurt Cups, 5.3 oz, 12 Count" and
 *     "Stonyfield ... Yogurt Pouches, 3.5 oz., 4 Ct" really are N of M, and each says so with a plural
 *     container word in the name (CONTAINER_IN_NAME_RE, applied by sizeFromName).
 * So such a weight is read as the package, the reading that cannot be too cheap, and carries
 * `countAfter` so that a container word in the name can turn it back into the pack. A retailer that
 * states the pack's total ("12.5 oz, 4 count" stated 50 oz) is priced from that already: pickSize
 * prefers a measured stated size to the name's. Volumes keep the pack reading: drinks are labelled
 * per container.
 */
const CONTAINER_IN_NAME_RE = /\b(?:cups|pouches|portions|packets|cans|bottles|jars|tubs|cartons|containers|boxes|bars|pods|sticks|packs|bags|cartridges|k-cups)\b/i;

// The most a "M lb, N-count" multipack weighs in all (100 lb): past it the count is pieces.
const MAX_PACK_OZ = 1600;
const PIECES_MIN_COUNT = 10;
const PIECES_MIN_UNIT_OZ = 24;
const COUNT_WORD_FIRST_RE = /^\s*\d+\s*-?\s*(?:pack|packs|ct\.?|count|cnt)\b/i;
const CONTAINERS_AFTER_RE = /^\s*\.?\s*(?:[a-z]+\s+)?(?:cups|cans|bottles|pouches|packets|jars|tubs|cartons|containers|boxes)\b/i;
// The count can also come AFTER the size: "12 fl oz, 12 Pack Cans", "5.3 oz, 12 Count".
const MULTI_RE_TRAILING = new RegExp(
  // The hyphen in "12-pack" is not optional in the wild: Costco lists nearly every case that way
  // ("16.9 fl oz, 12-pack"). Without it the size resolved to a bare count of 12 and the volume was
  // thrown away, which prices a case of shakes per bottle.
  `${NUM}\\s*(${UNIT_PATTERN})\\b[\\s,.]*-?[\\s,.]*(?<![\\d.])(\\d+)(\\s*-?\\s*)(pk\\.?|pack|ct\\.?|count)\\b`,
  'i'
);

export function parseNumber(s) {
  if (s == null) return NaN;
  s = String(s).trim();
  const mixed = s.match(/^(\d+)\s+(\d+)\/(\d+)$/);
  if (mixed) return +mixed[1] + +mixed[2] / +mixed[3];
  const frac = s.match(/^(\d+)\/(\d+)$/);
  if (frac) return +frac[1] / +frac[2];
  return parseFloat(s);
}

function lookupUnit(raw) {
  if (!raw) return null;
  let u = raw.toLowerCase().replace(/\./g, '').replace(/\s+/g, ' ').trim();
  if (/^fl ?oz$/.test(u) || /^fluid ounces?$/.test(u)) u = 'floz';
  return UNIT_ALIASES[u] ? { key: u, dim: UNIT_ALIASES[u][0], factor: UNIT_ALIASES[u][1] } : null;
}

/**
 * Parse a package size string.
 * Returns { dim, base, amount, unit, count, perWeight, range, text } or null.
 *   base: size in base units (oz / floz / ct)
 *   perWeight: true when the item is sold by weight ("per lb") and has no fixed size
 */
/**
 * Bound what the size regexes see. Several backtrack on long runs of digits: 400 digits took about
 * 1.5 s and 2,000 about 30 s (the security review), and product names come from retailers with no
 * length limit. No real size needs more than a couple of hundred characters or a 9-digit number.
 */
function boundSizeText(v) {
  return String(v).slice(0, 200).replace(/\d{10,}/g, (d) => d.slice(0, 9));
}

export function parseSize(input) {
  if (input == null) return null;
  let s = boundSizeText(input).replace(/[\u00ae\u2122]/g, ' ').replace(/\u00a0/g, ' ').trim();
  if (!s) return null;
  const lower = s.toLowerCase();

  // "1 per lb" is how Stop & Shop, Giant, Martin's, Key Food, El Super and Redner's state a price per
  // pound on a row sold "each" (56 cached rows, 12 listings, 22 Nov 2026): Stop & Shop's loose celery
  // sticks at $1.19 had no size, and the store was shown on a $3.59/lb bag.
  if (/^(?:1\s+)?(?:priced\s+)?per\s+(lb|pound|kg)\b/.test(lower) || /^(?:avg\.?\s*)?\/\s*lb$/.test(lower) || lower === 'lb' || lower === 'per lb') {
    return { dim: 'weight', base: null, amount: null, unit: 'lb', count: 1, perWeight: true, range: false, text: s };
  }
  // "1 avocado" is one avocado (Walmart's "Hass Large Avocado", $0.73, had no price at all). Not "1 onion":
  // Walmart writes that on a $3.46 bag (the Big Game list, 29 Dec 2026).
  if (/^(?:1\s+)?each$|^ea\.?$|^1\s*ea\.?$|^1\s+avocado$/.test(lower)) {
    return { dim: 'count', base: 1, amount: 1, unit: 'each', count: 1, perWeight: false, range: false, text: s };
  }
  // A bare volume unit is one of it: Weis states its "Dairy Star Heavy Whipping Cream" as just "qt"
  // (20 Nov 2026). Nothing is priced per quart, so it cannot mean what a bare "lb" means.
  if (/^(?:qt|quart|pt|pint|gal|gallon)\.?$/.test(lower)) return parseSize(`1 ${lower.replace(/\.$/, '')}`);

  // "12 Double Rolls", "6 Mega Rolls", "8 Family Size Bars"
  s = s.replace(/(\d)\s+(?:double|triple|mega|huge|giant|super|jumbo|family(?:\s+size)?|big|regular|large|xl)\s+(?=[a-z])/i, '$1 ');

  // Spelled-out fractions, which appear on milk and butter listings with no digits at all.
  s = s
    .replace(/\bhalf\s+(gallon|gal|pint|pt|dozen|lb|pound|liter|litre)\b/gi, '0.5 $1')
    // "three-quarter" must be rewritten BEFORE "quarter", or the quarter rule fires first and
    // turns it into "three-0.25 pound", which then parses as 4 oz instead of 12.
    .replace(/\bthree[- ]quarters?\s+(pound|lb|gallon|gal)\b/gi, '0.75 $1')
    .replace(/\bquarter\s+(pound|lb|gallon|gal)\b/gi, '0.25 $1')
    .replace(/\b(?:a|one)\s+dozen\b/gi, '12 ct')
    .replace(/\bhalf[- ]dozen\b/gi, '6 ct');

  // Count-before-size, then count-after-size ("12 fl oz, 12 Pack").
  let m = s.match(MULTI_RE) || s.match(MULTI_RE_2) || s.match(MULTI_RE_1B);
  let n = m ? parseInt(m[1], 10) : NaN;
  let each = m ? parseNumber(m[2]) : NaN;
  let u = m ? lookupUnit(m[3]) : null;
  if (m && u && COUNT_WORD_FIRST_RE.test(m[0]) && !/^\s*\d+(?:\.\d+)?\s*(?:-|to)\s*\d/.test(m[0]) && n > 1 && n <= 200 && each > 0 && u.dim !== 'count' && !isDoseNotPackage(u, each)) {
    // "N ct, M oz": see COUNT_WORD_FIRST_RE. Volume keeps the pack reading (drinks are labelled per
    // container); weight is read as the package's net weight. Both carry `countFirst` so pickSize
    // can overrule the reading when the retailer's own stated size settles it arithmetically.
    const countFirst = { n, unitBase: round(each * u.factor) };
    // ...unless the text itself says the size is per container: a PLURAL container noun right
    // after it ("12-count 5.3 oz cups", "6 Pack, 8 fl oz Bottles", "8 Pack, 6.75 fl oz Juice
    // Boxes") means each of those holds that much. Singular does not ("15 oz Bag" is the bag).
    const perContainer = CONTAINERS_AFTER_RE.test(s.slice(s.indexOf(m[0]) + m[0].length));
    if (u.dim === 'weight' && !perContainer) return { dim: u.dim, base: round(each * u.factor), amount: each, unit: u.key, count: 1, perWeight: false, range: false, text: s, countFirst };
    return { dim: u.dim, base: round(n * each * u.factor), amount: each, unit: u.key, count: n, perWeight: false, range: false, text: s, countFirst };
  }
  if (!m) {
    const t = s.match(MULTI_RE_TRAILING);
    if (t) {
      each = parseNumber(t[1]);
      u = lookupUnit(t[2]);
      n = parseInt(t[3], 10);
      m = t;
      // "8oz, 9ct": see CONTAINER_IN_NAME_RE. A weight followed by an unhyphenated piece count is
      // the package, with the count kept for sizeFromName and pickSize to settle.
      const pieceWord = /^(?:ct|count)/i.test(t[5]) && !t[4].includes('-');
      // ...and so is a weight whose "N-count" would make a pack no one sells: Costco's "Dinner Rolls,
      // 7.5 lbs, 60-count" is sixty rolls in 7.5 lb, and read as sixty 7.5 lb packs it was 450 lb at
      // $0.03/lb; "Hamburger Buns, 32 oz, 16-count" was 32 lb of buns at $0.17/lb (19 Nov 2026). The
      // hyphenated spelling is the clubs' multipack (see above), and in the QA cache every real one is
      // either under PIECES_MIN_COUNT units ("French Fries, 5 lbs, 6-count") or under PIECES_MIN_UNIT_OZ
      // each ("Butter, Salted, Block, 1 lb, 30-count"); ten or more of 24 oz or more are pieces.
      const tooBig = u && u.dim === 'weight' && (n * each * u.factor > MAX_PACK_OZ || (n >= PIECES_MIN_COUNT && each * u.factor >= PIECES_MIN_UNIT_OZ));
      if ((pieceWord || tooBig) && u && u.dim === 'weight' && n > 1 && n <= 200 && each > 0 && !isDoseNotPackage(u, each)) {
        return { dim: u.dim, base: round(each * u.factor), amount: each, unit: u.key, count: 1, perWeight: false, range: false, text: s, countAfter: { n, unitBase: round(each * u.factor) } };
      }
    }
  }
  if (m && u) {
    // "10-15 oz" is a range, not ten 15-oz packs. Any dash-joined pair of plain numbers followed
    // by a unit is a range, regardless of which side is larger.
    const dashRange = /^\s*\d+(?:\.\d+)?\s*(?:-|to)\s*\d/.test(m[0]);
    if (isDoseNotPackage(u, each)) return null;
    if (!dashRange && n > 1 && n <= 200 && each > 0 && u.dim !== 'count') {
      return { dim: u.dim, base: round(n * each * u.factor), amount: each, unit: u.key, count: n, perWeight: false, range: false, text: s };
    }
  }

  m = matchSize(s);
  if (m) {
    const a = parseNumber(m[1]);
    const b = m[2] != null ? parseNumber(m[2]) : NaN;
    const u = lookupUnit(m[3]);
    // A milligram figure on a label is a dose, not a package size ("Vitamin D3, 25 mg"). Treating
    // it as the package gives a true but useless number — hundreds of thousands of dollars per
    // pound. Fall through to "each" instead, which is how these are actually sold.
    if (u && isDoseNotPackage(u, a)) return null;
    if (u && a > 0) {
      // "12.2-14.4 oz" style ranges: keep the low end but flag it
      const range = Number.isFinite(b) && b > a;
      return { dim: u.dim, base: round(a * u.factor), amount: a, unit: u.key, count: 1, perWeight: false, range, text: s };
    }
  }

  // "12" alone with no unit — too ambiguous
  return null;
}

/**
 * A capacity is not a net quantity. "Reynolds Turkey Size Oven Bags, Holds Up to 24 Pounds, 2 Count"
 * parsed as two 24 lb packages — 768 oz of oven bag at 5c/lb — and in a whole-turkey search at
 * 53211 those were the five cheapest per-pound rows at five stores, above every real bird. "Up to"
 * and "holds"/"fits" state what the thing takes, never what is in the box. Only the Reynolds bags
 * carry such a phrase in the captured results; the rule is written for the shape, not the brand.
 */
const CAPACITY_RE = /\b(?:(?:holds?|fits?|accommodates?|for)\s+)?up\s+to\s+\d+(?:\.\d+)?\s*-?\s*(?:lbs?|pounds?|oz|ounces?|kg|qts?|quarts?|gal(?:lons?)?|cups?|servings?)\b|\b(?:holds?|fits?)\s+\d+(?:\.\d+)?\s*-?\s*(?:lbs?|pounds?|oz|ounces?|kg|qts?|quarts?|gal(?:lons?)?)\b/gi;

const COUNT_OF_PACKS_RE = /(?<![\d.])(\d+)\s*-?\s*(?:ct|count)\.?\s*,\s*(\d+)\s*-?\s*(?:pk|packs?)\b/i;

// Size is often embedded at the end of a product name: "Organic Whole Milk, 64 FZ", "Eggs Large 12ct"
export function sizeFromName(name) {
  if (!name) return null;
  // Nutrition claims ("12g Whole Grains", "10g Protein") are not sizes; see NUTRIENT_AFTER_RE.
  // Nor is what a product HOLDS: see CAPACITY_RE.
  name = boundSizeText(name).replace(NUTRITION_CLAIM_RE, ' ').replace(CAPACITY_RE, ' ');
  const parts = String(name).split(/,\s*/);
  // Try progressively longer tails before single segments: a pack size is often split across two
  // of them ("Coca-Cola, 12 fl oz, 12 Pack Cans"), and parsing only the last segment would keep
  // the count and silently throw away the 12 fl oz.
  for (let i = Math.max(0, parts.length - 3); i < parts.length - 1; i++) {
    const tail = parts.slice(i).join(', ');
    const p = parseSize(tail);
    // A count-first weight ("12 ct, 15 oz") parses with count 1 but must still be returned from
    // here WITH its stated count: dropping to the last segment alone would lose the "2-count" that
    // pickSize needs to recognise Costco's two 20 oz loaves.
    if (p && !p.perWeight && (p.count > 1 || p.countFirst || p.countAfter) && p.dim !== 'count') return p.countAfter ? packIfContainers(p, name) : p;
  }
  for (let i = parts.length - 1; i >= 0; i--) {
    const p = parseSize(parts[i]);
    if (p && !p.perWeight) {
      // Two counts are a pack of packs: Costco's "King's Hawaiian, Hawaiian Sweet Rolls, 16-count,
      // 2-pack" (slug "...twin-pack-32-ct") read as 2, $4.16 a roll, in 23 ZIPs (19 Nov 2026).
      const cc = p.dim === 'count' && String(name).match(COUNT_OF_PACKS_RE);
      if (cc && +cc[2] === p.base && +cc[1] > 1 && +cc[1] * +cc[2] <= 500) return { ...p, base: +cc[1] * +cc[2], amount: +cc[1] * +cc[2], unit: 'ct' };
      return p.countAfter ? packIfContainers(p, name) : p;
    }
  }
  const m = String(name).match(new RegExp(`(\\d+\\s*(?:x|pk|pack|ct)?\\s*(?:\\/|x|-)?\\s*)?${NUM}\\s*(${UNIT_PATTERN})\\b`, 'i'));
  if (m) return parseSize(m[0]);
  // A container word with no number: "Alta Dena Whole Milk, Paper Quart" is one quart. Walmart listed
  // it as "1 gal" at $1.98 and, with the name read as having no size, it became Los Angeles's best
  // milk at $1.98 a GALLON (the nationwide audit). Only for liquids: a "Quart Freezer Bag" is not.
  const bare = /\b(gallon|quart|pint)\b/i.exec(String(name));
  if (bare && looksLiquid(name)) return parseSize(`1 ${bare[1]}`);
  return null;
}

/** "Yogurt Cups, 5.3 oz, 12 Count": the name counts containers, so the count-after reading is N of M. */
/** The name counts containers ("Cups", "Cans", "Pouches"): each holds the stated size. */
export const namesContainers = (name) => CONTAINER_IN_NAME_RE.test(String(name || ''));

function packIfContainers(p, name) {
  if (!CONTAINER_IN_NAME_RE.test(String(name))) return p;
  const { n, unitBase } = p.countAfter;
  // Sticks of butter are pieces of the stated weight, a quarter pound each: Meijer's "Salted Butter
  // Sticks 8 oz 2 ct" is one half-pound pack, and read as two it was $2.69/lb, the runner-up named
  // in four cities' butter claims (19 Nov 2026). "4 oz, 4 ct" is still four sticks.
  if (/\bbutter\b/i.test(name) && /\bsticks\b/i.test(name) && Math.abs(unitBase / n - 4) <= 0.08) return p;
  return { ...p, base: round(n * unitBase), count: n, countAfter: undefined };
}

/** True when a parsed weight is a dosage rather than the size of the package. */
function isDoseNotPackage(u, amount) {
  if (u.dim !== 'weight') return false;
  if (u.key === 'mg') return true;
  // Loose spices and yeast packets start around 5 g; anything below that is a dose.
  if ((u.key === 'g' || u.key === 'gram' || u.key === 'grams') && amount < 3) return true;
  return false;
}

function round(n) {
  if (!Number.isFinite(n)) return n;
  // Keep enough significant figures that a milligram size never collapses to zero and take the
  // item out of the comparison without anyone noticing.
  if (n !== 0 && Math.abs(n) < 0.001) return n;
  return Math.round(n * 10000) / 10000;
}

// ---------- unit prices ----------

// Display units: [label, dim, basePerDisplay]
export const DISPLAY_UNITS = {
  oz: { label: 'oz', dim: 'weight', factor: 1 },
  lb: { label: 'lb', dim: 'weight', factor: 16 },
  kg: { label: 'kg', dim: 'weight', factor: 35.27396 },
  floz: { label: 'fl oz', dim: 'volume', factor: 1 },
  qt: { label: 'qt', dim: 'volume', factor: 32 },
  gal: { label: 'gal', dim: 'volume', factor: 128 },
  l: { label: 'L', dim: 'volume', factor: 33.8140227 },
  ct: { label: 'ea', dim: 'count', factor: 1 },
  dozen: { label: 'dozen', dim: 'count', factor: 12 },
};

export function displayUnitsFor(dim) {
  return Object.entries(DISPLAY_UNITS).filter(([, v]) => v.dim === dim).map(([k]) => k);
}

/** Convert a per-base-unit price to a display unit (e.g. per-floz -> per gal). */
export function toDisplay(perBase, displayUnit) {
  const d = DISPLAY_UNITS[displayUnit];
  if (!d || perBase == null) return null;
  return perBase * d.factor;
}

/**
 * Compute unit prices for a product.
 * price: effective package price (sale if on sale)
 * size: parsed size (from parseSize)
 * perLbPrice: price per pound for weight-priced items
 * estEach: estimated price per piece for weight-priced produce (Instacart "each (est.)")
 * Returns { weight?:{perBase,est}, volume?:{...}, count?:{...} }
 */
export function unitPrices({ price, size, perLbPrice, estEach, estPkgWeightOz }) {
  const out = {};
  if (perLbPrice > 0) out.weight = { perBase: perLbPrice / 16, est: false };
  if (estEach > 0) out.count = { perBase: estEach, est: true };
  if (price > 0 && size && size.base > 0 && !size.perWeight) {
    const perBase = price / size.base;
    if (!out[size.dim]) out[size.dim] = { perBase, est: !!size.range };
    // A fixed-count package of a weighed good ("5 ct" chicken) still has a count price.
  }
  if (!out.weight && price > 0 && estPkgWeightOz > 0) out.weight = { perBase: price / estPkgWeightOz, est: true };
  return out;
}

/** Pick a sensible default display unit for a dimension given observed package sizes (in base units). */
export function defaultDisplayUnit(dim, sizes = [], query = '') {
  const q = String(query).toLowerCase();
  if (dim === 'count') return /\beggs?\b/.test(q) ? 'dozen' : 'ct';
  const sorted = sizes.filter((x) => x > 0).sort((a, b) => a - b);
  const med = sorted.length ? sorted[Math.floor(sorted.length / 2)] : 0;
  if (dim === 'weight') return med >= 12 || !sorted.length ? 'lb' : 'oz';
  if (dim === 'volume') {
    if (/\b(milk|juice|water|tea|lemonade|cider|oj)\b/.test(q) && med >= 32) return 'gal';
    return med >= 96 ? 'gal' : 'floz';
  }
  return 'ct';
}

const UNIT_LABEL = {
  floz: 'fl oz', fz: 'fl oz', fo: 'fl oz', gl: 'gal', gals: 'gal', gallon: 'gal', gallons: 'gal', lbs: 'lb', pound: 'lb', pounds: 'lb',
  ounce: 'oz', ounces: 'oz', onz: 'oz', wt: 'oz', l: 'L', lt: 'L', ltr: 'L', liter: 'L', liters: 'L', litre: 'L', litres: 'L',
  mls: 'ml', milliliter: 'ml', milliliters: 'ml', qts: 'qt', quart: 'qt', quarts: 'qt', pint: 'pt', pints: 'pt', pts: 'pt',
  cnt: 'ct', count: 'ct', each: 'ea', dz: 'dozen', doz: 'dozen', gr: 'g', gm: 'g', gram: 'g', grams: 'g', kgs: 'kg',
};

export function unitLabel(unit) {
  return UNIT_LABEL[unit] || unit;
}

// Stores often write "12 oz" for canned/bottled drinks where they mean fluid ounces.
// Words that mean the package really holds a liquid. Deliberately excludes "can" and "bottle" on
// their own: canned corn and canned pumpkin are sold by net weight, and "pop" alone matched
// Pop-Tarts. A container word only counts when something else on the label is also a drink.
// 'soup' is deliberately absent: a can or pouch of soup is labelled NET WT (condensed cream of
// mushroom is 10.5 oz of food, not 10.5 fluid ounces), and treating it as a liquid published
// "$8.90/gal" for a can of ALDI condensed soup. Broth and stock stay, because those really are
// sold in fluid ounces — the 158 broth coercions across the four-ZIP sweep are all correct.
// Pourable cream is a liquid too. Heavy cream is sold in pints and quarts, and a store that states
// its carton as "16 oz" means 16 fl oz: without these, Whole Foods' "Organic Heavy Cream, 16 OZ"
// ($4.09), Tony's "Best Choice Heavy Whipping Cream 16 oz" and Costco's only heavy cream, "Maola
// 40% Heavy Whipping Cream, 32 oz" at $4.84 — the cheapest quart in Chicago — were weights in a
// heavy-cream search that compares by volume, and dropped out of it (14 captured listings). Not
// "whipped" cream or "table cream": Reddi-wip and Nestlé Media Crema are sold by NET WT.
const LIQUID_RE = /\b(beer|ale|lager|ipa|seltzer|soda|cola|sparkling water|water|juice|lemonade|drink|beverage|milk|kefir|creamer|tea|kombucha|cider|wine|vodka|whiskey|rum|tequila|gin|spirits?|broth|stock|smoothie|shake|coffee drink|cold brew|energy drink|sports drink|gatorade|oil|vinegar|syrup|sauce|dressing|soda pop|heavy (?:whip(?:ping)? )?cream|whipping cream|half (?:&|and|n) half|half-and-half|egg ?nog|buttermilk)\b/i;
// The catalogue sometimes writes cream backwards or plainly: Whole Foods' "Cream Heavy Whipping" (32 oz,
// $12.99) and Bashas' "Danzeisen Dairy Cream" (a 16 oz glass bottle) stayed weights in an answer by
// volume (every cached answer re-scored, 20 Nov 2026). In the product's own name only: read across the
// aisle's name, "Double Cream" + "Heavy Creams" was "cream heavy"; and never a whipped topping (BJ's
// "Reddi-wip Original Whipped Dairy Cream Topping" is sold by net weight), nor cream cheese.
const OWN_NAME_CREAM_RE = /\b(?:cream,? heavy(?: whip(?:ping)?)?|(?<!whipped )(?<!non-)dairy cream(?! cheese| topping))\b/i;
// Containers that only imply a liquid alongside a real liquid word.
const CONTAINER_RE = /\b(cans?|bottles?|jugs?|cartons?)\b/i;
// "Cut Sweet Potatoes in Syrup", "Peaches in Light Syrup", "Tuna in Water": what follows "in" is
// the packing medium, not the product. The can is still sold by NET WEIGHT. Without this, two
// 40 oz cans of the same cut sweet potato at the same $4.99 on the same Mariano's shelf landed in
// different dimensions — one compared per pound at $2.00, the other quoted at $15.97 per gallon
// and dropped out of the comparison entirely — purely because one label said "in Syrup".
//
// The medium is usually qualified, and a fixed list of qualifiers missed the commonest canned-fruit
// label of all: "Sweet Harvest Peach Slices in 100% Juice", "Pineapple Chunks in Pineapple Juice",
// "Diced Tomatoes In Tomato Juice" were all still quoted per gallon, while the same fruit "in Heavy
// Syrup" was compared per pound. Up to two words may now sit between "in" and the medium, and a
// "with Coconut Water" tacked on after it is part of the medium too. Every one of the 45 captured
// names with an "in ... <medium>" phrase was checked: all are net-weight cans, jars, pouches or
// pet food, and none is a drink.
const PACKING_MEDIUM_RE = /\b(?:packed\s+)?in\s+(?:[a-z0-9%'-]+\s+){0,2}(?:syrup|juices?|water|brine|oil|sauce|gravy)(?:\s+(?:with|and)\s+(?:[a-z'-]+\s+){0,2}(?:water|juices?|syrup))?\b/gi;

export function looksLiquid(name) {
  const n = String(name || '').replace(PACKING_MEDIUM_RE, ' ');
  if (LIQUID_RE.test(n)) return true;
  // "12 pk cans" is only a liquid if the label names a drink somewhere too.
  return CONTAINER_RE.test(n) && /\b(soda|cola|beer|seltzer|juice|water|drink|energy)\b/i.test(n);
}

/** Reinterpret a weight-oz size as fluid ounces for liquids ("12 pk, 12 oz cans"). */
// Things sold by net weight even though a liquid word appears on the label. Flavour words like
// "chocolate" and "strawberry" are NOT here: chocolate milk is still milk, and vetoing it put the
// flavoured version in a different dimension from the plain one, so they stopped comparing.
// Canned and jarred solids. 'cranberr(y|ies)' and 'jellied' were added because a 14 oz can of
// jellied cranberry sauce is NET WT 14 oz of gel — about 10.5 fluid ounces — so quoting it at
// "$14.54/gal" understated it by roughly a third; 'yam'/'sweet potato' because the same cut sweet
// potato compared in two different dimensions depending on whether its label mentioned syrup; and
// 'soup'/'condensed' to keep container words from dragging a soup can back into volume.
//
// Dry and concentrated forms of a liquid are sold by net weight too, and quoting them per gallon
// put them into the same comparison as the ready-to-drink thing at absurd figures: Whole Foods'
// Bare Bones "Chicken Broth Pantry Pack" (instant broth sticks, NET WT 2.12 oz) read $422/gal in a
// chicken-broth search whose real broths sat near $10/gal, the worst unit price in the whole Chicago
// sweep. Same shape: "Instant Chicken Bone Broth Sticks" at 0.53 "fl oz", LonoLife "Individual
// Packets", Trader Joe's "Chicken Broth Concentrate", every "Instant Non-Fat Dry Milk", and a tub of
// "Celery Sticks" in water. 'concentrate' does not fire on "From Concentrate", which is juice.
//
// 'butter' does not fire on "Butter Chicken": that is a curry, not a dairy fat. Kettle & Fire's
// "Organic Butter Chicken Bone Broth" and "Organic Classic Chicken Bone Broth", both 16.9 OZ at the
// same $7.99, landed in different dimensions because of it and so could never be compared.
//
// A cut of meat named after a drink is still meat: Jennie-O's "Tequila Lime Flavor Turkey Breast
// Tenderloin, 24 OZ" read as 24 fl oz and left the per-pound comparison (Fred Meyer, the Thanksgiving
// core list of 18 Nov 2026). Same for "Milk Chocolate Pecan Patties" and Oscar Mayer's "Ham & Water
// Product ... Lunch Meat". The only meat rows among 283,088 cached that were read as liquids.
// Nor is gravy, stuffing or bread. makeProduct reads the aisle too, and Trader Joe's files its
// "Turkey Gravy", a 17.6 oz carton at $1.69, under "Dressing & Seasoning": read as 17.6 fl oz it had
// no price per pound, so Trader Joe's had no gravy in 30 of 32 ZIPs and would have won 22 of them.
// "Franz Milk Rolls" and "Olivia's Croutons Cornbread Dressing" the same (19 Nov 2026). These words
// (BREAD_GRAVY_RE) give way when the product's own name says it is poured: "Spring Roll Sweet Chili
// Sauce", "Home Style Gravy Sauce" (a tomato sauce), "Cinnamon Roll Coffee Creamer". The name, not the
// aisle: an aisle called "Gravies & Sauces" does not make a jar of gravy a sauce.
const SOLID_RE = /\b(gelatin|jell-?o|bites?|bars?|cookies?|candy|chips?|cheese|crackers?|cereal|powder|mix|bread|cake|pastr(?:y|ies)|snacks?|nuts?|jerky|butter(?!\s+chicken)|beans?|noodles?|pasta|rice|flakes|granola|pretzels?|popcorn|gummies|grounds?|whole bean|k-cups?|pods?|tea bags?|frozen|yogurt|yoghurt|skyr|cottage|ricotta|curds?|oats?|oatmeal|flour|sugar|cocoa|corn|pumpkin|tuna|salmon|soups?|soup mix|condensed|kernel|cranberr(?:y|ies)|jellied|yams?|sweet potato(?:es)?|pie filling|muffins?|donuts?|doughnuts?|instant|(?<!non-)sticks?|stick packs?|packets?|(?<!from\s)concentrate|cubes?|bouillon|granules?|pantry pack|dry milk|tenderloins?|patt(?:y|ies)|lunch ?meat)\b/i;

const BREAD_GRAVY_RE = /\b(?:grav(?:y|ies)|stuffing|croutons?|cornbread|rolls?|buns?)\b/i;
const POURED_RE = /\b(?:sauces?|creamers?|syrups?)\b/i;

// What a food comes with is not what it is: "Cooked Shrimp With Cocktail Sauce, 12 oz" is 12 oz of
// shrimp, and was read as 12 fl oz because of the sauce, so ACME's, Jewel's and Kroger's shrimp trays
// had no price per pound (the New Year's run, 29 Dec 2026). The product's own name only,
// and after "and" only cocktail sauce: "Soy Vay Teriyaki Marinade and Sauce" is poured.
// Accented words count ("with Rémoulade Sauce"), as they do for the iPhone's \w.
const SERVED_WITH_SAUCE_RE = /,?\s*(?:\bwith\b|\bw\/)\s*(?:[\p{Alphabetic}\p{M}\p{Nd}\p{Pc}'-]+\s+){0,3}?sauce\b.*$|,?\s*(?:\band\b|&)\s*cocktail\s+sauce\b.*$/iu;
const SAUCE_ITSELF_RE = /\b(?:sauces?|marinades?|dressings?|ketchup|catsup|mayo(?:nnaise)?)\b/i;
const withoutServedSauce = (name, ownName) => {
  const own = String(ownName || ''), all = String(name || '');
  if (!all.startsWith(own)) return all;
  const food = own.replace(SERVED_WITH_SAUCE_RE, '') + all.slice(own.length);
  return SAUCE_ITSELF_RE.test(food) ? all : food; // a marinade, or anything in a sauce aisle, is the sauce
};
// Salsa and sour cream are sold by net weight, whatever else the label or the aisle says. Trader Joe's files
// its salsas under "Salsa & Hot Sauce", so every "12 Oz" jar was 12 fl oz and only "Corn and Chile Tomato-less
// Salsa" ('corn') kept a price per pound; "Tequila Lime Salsa" and "Sour Cream made with organic milk" the same
// (the Big Game list, 29 Dec 2026). The product's own name only, and not a hot sauce, a dip or a chili oil.
// Only ounces are kept: a size stated in fluid ounces is left alone, because Jewel's and Safeway's "Lucerne Sour
// Cream", "16 fl oz" at $1.99, is the 8 oz tub (its URL, and the same product in eight other listings).
const SALSA_RE = /\b(?:salsas?|pico de gallo)\b/i;
const NOT_SALSA_RE = /\b(?:sauces?|oil|picante|chamoy|soya|dressings?|marinades?|vinegar|juice)\b/i;
const SOUR_CREAM_RE = /\bsour cream\b/i;
const NOT_SOUR_CREAM_RE = /\b(?:dips?|sauces?|dressings?|ranch)\b/i;
const aisleOf = (name, ownName) => (String(name || '').startsWith(String(ownName || '')) ? String(name || '').slice(String(ownName || '').length) : '');
function spoonedSolid(name, ownName) {
  const own = String(ownName || ''), aisle = aisleOf(name, ownName);
  if (SOUR_CREAM_RE.test(own)) return !NOT_SOUR_CREAM_RE.test(own);
  return SALSA_RE.test(own) && !NOT_SALSA_RE.test(own) && (!NOT_SALSA_RE.test(aisle) || SALSA_RE.test(aisle));
}
/** `name` is the label and aisle together; `ownName` the product's own name where they differ. */
export function coerceLiquid(size, name, ownName = name) {
  if (!size || size.dim !== 'weight' || size.perWeight) return size;
  if (!['oz', 'ounce', 'ounces', 'onz'].includes(size.unit)) return size;
  if (spoonedSolid(name, ownName)) return size;
  if (!(looksLiquid(withoutServedSauce(name, ownName)) || OWN_NAME_CREAM_RE.test(String(ownName || ''))) || SOLID_RE.test(String(name || ''))) return size;
  if (BREAD_GRAVY_RE.test(String(name || '')) && !POURED_RE.test(String(ownName || ''))) return size;
  return { ...size, dim: 'volume', unit: 'floz', liquidCoerced: true };
}

/**
 * The other way round: a canned solid stated in fluid ounces is the can's net weight.
 *
 * Every other store states these cans in ounces, so the answer is by weight, and a row stated in fl oz
 * had only a price per gallon and dropped out. Kroger's "Kroger Pumpkin, 29oz" (its slug "...-29-fl-oz",
 * its own name "29oz") was unpriced by weight in 20 ZIP/store rows; Erewhon's pumpkin puree and Vons'
 * O Organics "Solid Pack" pumpkin were stated "15 fl oz" where Sprouts and ShopRite state the same
 * product "15 oz"; Costco's Campbell's "Cream of Mushroom Soup, 10.5 fl oz, 12-Count" was unranked in
 * 11 ZIPs (every cached answer re-scored, 20 Nov 2026). The label's "oz" is NET WT; the feed's "fl" is
 * the mistake. Fluid ounces only: 348 ml is the metric volume of a 14 oz can of cranberry sauce, about
 * 11.8 fl oz, and read one for one it would be a quarter too small.
 *
 * Three things must hold, because the same words are on a great many things sold by the fluid ounce:
 * the product's own name says what it is, the aisle or the name says it is a can, and nothing in
 * either says drink, dessert or not food. Of 33 cached items whose words alone fitted, only the cans
 * did: the rest were pumpkin ice creams, Hood's pumpkin eggnog, REBBL's "Protein, Spiced Pumpkin Pie"
 * drink (which had become two stores' pumpkin pie), acrylic paint, hand soap, a candle refill, an ale,
 * and Nestle's "Lite Cream" from the Condensed Milk aisle.
 */
const CANNED_SOLID_RE = /\b(?:pumpkin|pie filling|cranberry sauce|jellied|cream of (?:mushroom|chicken|celery|potato)|green beans?|wax beans?|cut beans|yams?|sweet potato(?:es)?)\b/i;
const CAN_SIGNAL_RE = /\b(?:canned|cans?|solid pack|condensed)\b/i;
// ...nor a drink, which the review of this change found by name: a pumpkin cold brew, canned cocktail
// or energy drink "can" would have been read as a can of pumpkin. A packing medium ("Cut Sweet Potatoes
// in Syrup") is not a drink, so it is set aside before the test, as looksLiquid does.
const NOT_CANNED_SOLID_RE = /\b(?:spice|latte|creamer|coffee|cold brew|energy|beer|ale|lager|hard|cocktails?|martini|vodka|rum|whiske?y|tequila|mule|spritz|sparkling|water|cartons?|juice|drinks?|beverages?|protein|smoothies?|shakes?|syrup|milk|soda|seltzer|kombucha|cider|wine|tea|oil|vinegar|broth|stock|nectar|pouch(?:es)?|baby|kefir|yog(?:h)?urt|ice cream|ice|frozen|eggnog|nog|bisque|lentils?|paint|acrylic|soap|lotion|cleanser|moisturi[sz]er|creme|candle|refill|pickled)\b/i;
// Shrimp from the shrimp case, stated in fluid ounces: Kroger's "Shrimp Cocktail" is "7 fl oz" where
// other stores state "oz". The aisle must say shrimp (the tomato-and-shrimp drink is in Vegetable Juice).
const SHRIMP_RE = /\bshrimps?\b/i;
export function coerceSolid(size, name, ownName = name) {
  if (!size || size.dim !== 'volume' || size.perWeight || size.unit !== 'floz') return size;
  const own = String(ownName || ''), whole = String(name || '');
  if (SHRIMP_RE.test(own) && whole.startsWith(own) && SHRIMP_RE.test(whole.slice(own.length)) && !looksLiquid(withoutServedSauce(name, ownName))) return { ...size, dim: 'weight', unit: 'oz', solidCoerced: true };
  const all = String(name || '').replace(PACKING_MEDIUM_RE, ' ');
  if (!CANNED_SOLID_RE.test(String(ownName || '')) || !CAN_SIGNAL_RE.test(all) || NOT_CANNED_SOLID_RE.test(all)) return size;
  return { ...size, dim: 'weight', unit: 'oz', solidCoerced: true };
}

export function formatSize(size) {
  if (!size) return '';
  if (size.perWeight) return 'per lb';
  const u = unitLabel(size.unit);
  const amt = size.amount != null ? trimNum(size.amount) : '';
  if (size.count > 1) return `${size.count} × ${amt} ${u}`;
  return `${amt} ${u}`.trim();
}

export function trimNum(n) {
  if (n == null || !Number.isFinite(n)) return '';
  return String(Math.round(n * 100) / 100);
}

// ---------- produce: typical weight of one piece (lb), for comparing "each" vs "per lb" ----------
// Estimates only; results using them are always flagged as estimated.
const PRODUCE_LB = [
  [/\bbaby bananas?\b/, 0.15], [/\bplantains?\b/, 0.6], [/\bbananas?\b/, 0.33], [/\bavocados?\b/, 0.4], [/\blemons?\b/, 0.25], [/\blimes?\b/, 0.15],
  [/\b(honeycrisp|gala|fuji|granny smith|pink lady|braeburn|red delicious|golden delicious|envy|jazz|cosmic crisp|ambrosia)\b|\bapples?\b/, 0.4],
  [/\bnavel oranges?\b|\boranges?\b/, 0.45], [/\bgrapefruits?\b/, 1.0], [/\bmangos?\b|\bmangoes\b/, 0.75], [/\bpears?\b/, 0.45], [/\bpeach(es)?\b/, 0.35],
  [/\bnectarines?\b/, 0.33], [/\bplums?\b/, 0.2], [/\bkiwis?\b/, 0.2], [/\bpomegranates?\b/, 0.6],
  // Jalapenos before peppers: "Jalapeno Pepper" took the bell pepper's 0.4 lb, 8x a jalapeno.
  [/\bjalapenos?\b/, 0.05], [/\b(bell )?peppers?\b/, 0.4], [/\bcucumbers?\b/, 0.6], [/\bzucchini\b/, 0.5], [/\byellow squash\b/, 0.5], [/\beggplants?\b/, 1.0],
  [/\broma tomato(es)?\b/, 0.15], [/\btomato(es)?\b/, 0.33], [/\bsweet potato(es)?\b|\byams?\b/, 0.6], [/\bpotato(es)?\b/, 0.55],
  // A jumbo onion is nearer a pound: the retailers' own estimates in the QA cache put it at 0.9
  // (King Soopers) to 1.07 lb (Harris Teeter). At half a pound Trader Joe's "Jumbo Yellow Onions",
  // 99c each, read $1.98/lb and ranked last in 30 ZIPs; it is Seattle's best (19 Nov 2026).
  [/\bjumbo (?:[a-z]+ )?onions?\b/, 0.9],
  [/\bonions?\b/, 0.5], [/\bgarlic\b/, 0.12], [/\bartichokes?\b/, 0.5], [/\bcorn\b/, 0.6],
];
// What one loose piece can be. A name's count of 40 or more on loose produce is a carton grade
// (potatoes run 40 to 120 to the 50 lb carton): Haggen's "Russet Potato 80 ct", $7.99, was 44 lb of
// potatoes at $0.18/lb and Seattle's best russets. And a "1 each" row costing more than a piece of
// produce does is a bag: Sam's Club's "Sweet Potato (Yam)" at $5.36-$8.85 read $9-15/lb in 23 ZIPs
// and pulled the median the others are judged by (every cached answer re-scored, 19 Nov 2026).
export const PRODUCE_GRADE_COUNT = 40;
export const PRODUCE_PIECE_MAX = 5;

/**
 * Words that mean the produce word in the name is not one loose piece of produce.
 *
 * The estimate is multiplied by a price to publish a per-pound figure, so a wrong match invents a
 * number out of nothing. Live results gave us a 69¢ packet of "Mama Bean Vermicelli Tom Yam"
 * quoted at $1.15/lb as Woodman's cheapest yam, and a 6-count box of "Sweety Mochi, Ube Purple
 * Yam" — 7.5 oz of ice cream in total — quoted at $1.66/lb when the honest figure is $12.78/lb.
 * A container word is just as disqualifying: a "Yellow Onion Bag" is not one 0.5 lb onion, and
 * pricing it as one published $25.98/lb against a real onion median of $1.75.
 */
// 'bagged': Natural Grocers' "Produce Onions Cipollini (Bagged)", 1 ea at $0.19, was Dallas's best onions
// at an estimated $0.38/lb, the bag priced as one onion (the Thanksgiving core list).
// 'jack'/'cheese': "Pepper Jack Cheese Slices" matched the bell-pepper weight, so ten slices were
// four pounds of peppers and the pack read $0.60/lb (the state x holiday audit).
const NOT_ONE_PIECE_RE = /\b(juice|bread|chips?|sauce|dried|frozen|canned|jar|salsa|guacamole|oil|mix|pie|cake|smoothie|yogurt|candy|bar|powder|seasoning|soup|salad kit|noodles?|vermicelli|ramen|pasta|mochi|ice cream|dessert|cookies?|crackers?|syrup|bag(?:ged|s)?|case|box|carton|crate|tray|pack|instant|cut|sliced|diced|wedges?|fries|tots|puree|filling|tablets?|capsules?|caplets?|softgels?|pills?|gumm(?:y|ies)|mg|mcg|cheese|jack|slices|pepperoni|salami|sausage|jerky|flakes|crushed|ground|powder|rolls?|buns?|bagels?|fried|crispy|rings?|pickled|chopper)\b/;
// 'fried'/'crispy'/'rolls': Fred Meyer's "Simple Truth Organic Crispy French Fried Onions", a 6 oz can
// stated "1 each", was weighed as one fresh onion and was Portland's and Boise's best french fried
// onions at an estimated $7.98/lb; "Avocado Rolls", "Garlic Dinner Rolls" and "White Onion Dinner
// Rolls" were weighed as avocados, garlic and onions (every cached answer re-scored, 19 Nov 2026).

// A fresh produce aisle, by its own name: it ends in the fruit, vegetable or herb ("Hass Avocado", "Sweet Potatoes",
// "Veggies"), and nothing in it says that was cooked, dried or put in a can. The stores share Instacart's aisle names;
// these are the 350 fresh ones of the 2,300 captured by 29 Dec 2026. "Pepper" alone is the spice.
const PRODUCE_AISLE_RE = /(?:^| )(?:fruits?|vegetables?|veggies|produce|herbs?|[a-z]*berr(?:y|ies)|mandarin(?:e?s?|quat)|clementines?|tangerines?|tangelos?|satsumas?|bananas?|plantains?|apples?|oranges?|lemons?|limes?|grapefruits?|pomelos?|pummelos?|melogolds?|avocados?|mango(?:e?s)?|pears?|peach(?:es)?|nectarines?|plums?|apricots?|kiwis?|grapes?|cherr(?:y|ies)|pineapples?|[a-z]*melons?|papayas?|pomegranates?|figs?|dates|persimmons?|guavas?|coconuts?|dragonfruit|jackfruit|tomato(?:es)?|tomatoes on the vine|potato(?:es)?|yams?|onions?|shallots?|scallions?|leeks?|garlic|ginger|lemongrass|peppers|banana pepper|chil(?:es|is)|corn|carrots?|celery|cucumbers?|zucchini|squash(?:es)?|pumpkins?|eggplants?|artichokes?|asparagus|broccoli|broccolini|cauliflower|cabbages?|choy(?: sum)?|kale|spinach|lettuces?|[a-z]*greens|chards?|mushrooms?|beans?|peas|okra|beets?|turnips?|parsnips?|radish(?:es)?|rutabagas?|sprouts?|cilantro|parsley|basil|mint|dill|rosemary|thyme|sage|taro|root)$/;
const PROCESSED_AISLE_RE = /\b(?:canned|frozen|dried|dehydrated|pickled|prepared|boxed|packaged|minced|fried|baked|refried|roasted|crushed|sun|covered|candied|jelly|wheat|snacks?|nuts|curd)\b/;
export function freshProduceAisle(category) {
  const c = String(category || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/&/g, ' and ').replace(/[^a-z0-9]+/g, ' ').trim();
  return PRODUCE_AISLE_RE.test(c) && !PROCESSED_AISLE_RE.test(c);
}

export function produceWeightLb(name) {
  const n = String(name || '').toLowerCase();
  if (NOT_ONE_PIECE_RE.test(n) || pieceWeightVaries(n)) return null;
  for (const [re, lb] of PRODUCE_LB) if (re.test(n)) return lb;
  return null;
}

/**
 * Produce whose pieces differ too much in weight for any "each" price to be worked out from a price
 * per pound. A pumpkin weighs anything from a quarter pound to twenty-five, and the retailers'
 * own "each (est.)" figures show it: in the Halloween run Grocery Outlet's $0.99/lb "Small White
 * Pumpkin" came to $0.26 each (a quarter pound) and was Seattle's best pumpkin, Key Food's "Pumpkin"
 * came to 10 lb, and Star Market's "Orange Pumpkin Small/Mini - Weight Between 4-5 Lb" to 1.5 lb,
 * against its own label, which the orange's 0.45 lb in PRODUCE_LB then priced at $0.90 a pumpkin. Sold
 * by the pound, these keep their per-pound price and no per-piece one.
 */
const PIECE_WEIGHT_VARIES_RE = /\bpumpkins?\b/;

export function pieceWeightVaries(name) {
  return PIECE_WEIGHT_VARIES_RE.test(String(name || '').toLowerCase());
}

/**
 * Per-lb produce whose retailer "each (est.)" is not one of what the shopper buys: the pumpkins above,
 * and celery, whose estimate prices one rib. Hannaford's "Celery Stalk" at $3.39/lb came to $0.47
 * "each" and Weis's at $6.89/lb to $0.62, each the best celery in its ZIP against bunches at $1.50 to
 * $2.23 (Manchester NH and Newark, the Thanksgiving core list). Sold by the pound, these keep their
 * per-pound price and no per-piece one.
 */
const NO_EACH_ESTIMATE_RE = /\bcelery\b/;
export function noEachEstimate(name) {
  return pieceWeightVaries(name) || NO_EACH_ESTIMATE_RE.test(String(name || '').toLowerCase());
}

/**
 * One whole pumpkin at a fixed price, with its weight stated: Fry's "Pumpkin", 13 lb, $7.99 (the
 * third Halloween run, Phoenix). The $7.99 is what one pumpkin costs at the register, so it is a
 * real price per pumpkin, not an estimate, and it competes with the pumpkins sold "1 ea". Without it
 * the row had only a per-pound price and lost the per-each headline to a $2.19 small pumpkin. Two
 * pounds or more (a can is 15 oz, see CANNED_PUMPKIN_MAX_OZ in shared/match.js), one piece, and
 * nothing in the name that makes it seeds, a pack or a pie.
 */
const NOT_A_WHOLE_PUMPKIN_RE = /\b(?:seeds?|pepitas|spice|latte|bread|butter|ale|beer|porter)\b/;
export const WHOLE_PUMPKIN_MIN_OZ = 32;

export function weighedWholePumpkin(name, size) {
  const n = String(name || '').toLowerCase();
  if (!size || size.perWeight || size.dim !== 'weight' || (size.count || 1) > 1 || !(size.base >= WHOLE_PUMPKIN_MIN_OZ)) return false;
  return pieceWeightVaries(n) && !NOT_ONE_PIECE_RE.test(n) && !NOT_A_WHOLE_PUMPKIN_RE.test(n);
}

/**
 * A whole turkey sold at one price per bird with no weight on the listing: "Butterball Frozen Whole
 * Turkey, 1 ea, $19.99". A "turkey" or "whole turkey" search compares by the pound, because most
 * birds are sold by the pound ($0.49 to $2.99/lb in the four-ZIP Thanksgiving sweep), so a bird with
 * no weight had no price per pound and dropped out of "Best price" and the per-store chart, named
 * only as "not comparable per lb" (the Thanksgiving deals QA, 3 Nov; the turkey form of the
 * Halloween round's per-lb pumpkin bug). A whole bird, unlike a pumpkin, has a typical weight:
 * the 12 to 16 lb printed on most frozen birds. TYPICAL_TURKEY_LB turns a per-bird price into an
 * estimated price per pound, and a per-pound price into an estimated price per bird, and both are
 * always marked estimated.
 *
 * Only a whole bird: not breast, ground, deli, parts, a roast, a pet food, or a pan or bag for one.
 * And only a per-bird price of TURKEY_EACH_MIN or more: Festival's "Butterball Frozen Turkey, 1 ea,
 * $2.89" is a price per pound under an "each" label, and reading it as one bird made it 21¢/lb. The
 * floor was $5 until the Thanksgiving core list of 13-14 Nov 2026, where "1 ea" birds at $5.19-$5.79
 * won "whole turkey" in four of six states at 37-41¢/lb: Kowalski's organic fresh (Minneapolis),
 * Bravo's Jennie-O (Queens), Weis' kosher (Philadelphia), Metropolitan Market's free-range brined
 * (Seattle). Those are prices per pound; a bird sold whole costs $10 and up ($10.19 at Marc's, $12.99).
 */
export const TYPICAL_TURKEY_LB = 14;
export const TURKEY_EACH_MIN = 10;
// The least a package of whole turkey, or of turkey breast, works out to per pound: the cheapest
// either has sold for by the pound in any run (whole birds 37c/lb in the first four-ZIP sweep,
// bone-in breast 99c/lb at ALDI in Atlanta). A package that works out below it is a price per pound
// over the piece's weight (turkeyPerLbConflict in src/normalize.js): the whole birds it catches work
// out at 2-20c/lb, the breasts at 25-60c/lb. Set at the cheapest real price, not under it: the
// Butterball breast that Dillons lists at $2.99 is $3.99 at Smith's (67c/lb over its 6 lb) and would
// pass a lower floor at $4.99. A real package stands: Fry's "Kroger Frozen Whole Turkey", 14 lb at
// $9.66, is an exact 69c/lb, a 12 lb bird at $4.44 is 37c/lb, a 6 lb breast at $5.94 is 99c/lb.
export const TURKEY_WHOLE_PACKAGE_LB_MIN = 0.37;
export const TURKEY_BREAST_PACKAGE_LB_MIN = 0.99;
const TURKEY_RE = /\bturkeys?\b/;
const WHOLE_BIRD_RE = /\bwhole\b|\b(?:young|hen|tom)\s+turkeys?\b/;
const NOT_A_WHOLE_TURKEY_RE = /\b(?:breasts?|ground|deli|drums?(?:ticks?)?|wings?|thighs?|necks?|legs?|tenderloins?|cutlets?|roast|boneless|sliced|slices|lunch(?:meat)?|bacon|sausages?|jerky|sticks?|burgers?|patt(?:y|ies)|pastrami|ham|gravy|stuffing|stock|broth|brin(?:e|ing)|subs?|hoagies?|heros?|cheese|seasonings?|rubs?|spices?|gizzards?|hearts|livers?|tails|tenders|steaks?|neckbones?|feet|backs?|bags?|baster|pans?|roasters?|injector|thermometer|kit|rack|lifters?|meals?|dinners?|pot pie|pies?|sandwich(?:es)?|wraps?|dogs?|cats?|pets?|recipe|pate|food|treats?|chews?|kibble|toy|decorations?|candles?|cards?|books?|chocolate|candy|cookies?|cakes?|giblets?|half|halves|pieces?|chili|meatballs?|franks?|hot dogs?|kielbasa|loaf|salami|bologna)\b/;

export function wholeTurkey(name, category = '') {
  const n = String(name || '').toLowerCase();
  const c = String(category || '').toLowerCase();
  if (!TURKEY_RE.test(n) || NOT_A_WHOLE_TURKEY_RE.test(n)) return false;
  return WHOLE_BIRD_RE.test(n) || /\bwhole turkeys?\b/.test(c);
}
