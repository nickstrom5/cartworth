// QA round of 29 Dec 2026: the winter occasion lists (New Year's, Lunar New Year, Big Game Sunday,
// Valentine's Day) run live in six metros (60614, 11375, 90019, 75206, 30308, 98103), every answer read
// by an auditor and checked by a skeptic. One section per fix; the rows are the real ones, from
// ops/coverage/qa-2026-12-29.md.
//
// Convention: "DEFECT: …" failed before the fix; "control: …" held before and must keep holding.
// Nothing here touches the network.
import test from 'node:test';
import assert from 'node:assert/strict';
import { makeProduct } from '../src/normalize.js';
import { parseSize, coerceLiquid } from '../shared/units.js';
import { relevance, RELEVANT } from '../shared/match.js';
import { bestPerStore, standings, savingsClaim } from '../shared/compare.js';

let seq = 0;
const row = (storeId, name, sizeText, price, extra = {}) => makeProduct({ storeId, id: String(++seq), name, sizeText, price, soldBy: 'each', ...extra });
const answer = (q, rows) => {
  const by = {};
  for (const r of rows) (by[r.storeId] ||= []).push(r);
  const best = bestPerStore(q, by, { prefs: { cardPrices: true } });
  const order = standings(best.stores);
  const claim = order.length > 1 ? savingsClaim(best.stores[order[0].storeId], best.stores[order[1].storeId]) : null;
  return { best, order, claim, winner: best.stores[order[0]?.storeId]?.item || best.stores[order[0]?.storeId]?.product };
};
const score = (q, name, category = '', brand = '') => relevance(q, { name, category, brand });
const yes = (q, name, category, brand) => assert.ok(score(q, name, category, brand) >= RELEVANT, `"${name}" should answer "${q}" (${score(q, name, category, brand).toFixed(2)})`);
const no = (q, name, category, brand) => assert.ok(score(q, name, category, brand) < RELEVANT, `"${name}" should not answer "${q}" (${score(q, name, category, brand).toFixed(2)})`);

// ---- New Year's: shrimp cocktail -------------------------------------------------------------------

test('DEFECT: the tomato-and-shrimp drink is not a shrimp cocktail', () => {
  no('shrimp cocktail', 'Camaronazo Tomato & Shrimp Cocktail, Spicy', 'Vegetable Juice', 'Camaronazo');
  no('shrimp cocktail', 'Camaronazo Tomato & Shrimp Cocktail, Chelada Lime', 'Other Cocktail Mixers', 'Camaronazo');
  no('shrimp cocktail', 'Camaronazo Cocktail, From Concentrate, Spicy, Tomato & Shrimp', 'Bloody Mary Mixers', 'Camaronazo');
  // control: an aisle that names the seafood searched for is not a drinks aisle for it.
  yes('clam juice', 'Bar Harbor Clam Juice', 'Clam Juice', 'Bar Harbor');
});

test('DEFECT: a shrimp ring, and cooked shrimp with its sauce, is a shrimp cocktail', () => {
  yes('shrimp cocktail', 'Fremont Fish Market Cooked Shrimp Ring with Cocktail Sauce', 'Frozen Whole Shrimp', 'Fremont Fish Market');
  yes('shrimp cocktail', 'Kroger® Medium Shrimp Small Tray with Cocktail Sauce', 'Prepared Shrimp', 'Kroger');
  yes('shrimp cocktail', 'CenSea 31 40 Large Shrimp Ring with Sauce', 'Frozen Whole Shrimp', 'Censea');
  yes('shrimp cocktail', 'Aqua Star Cooked Shrimp & Cocktail Sauce', 'Prepared Shrimp', 'Aqua Star');
  yes('shrimp cocktail', "Frederik's by Meijer Cooked Shrimp Ring 31-37 16 oz", 'Frozen Whole Shrimp', "Frederik's By Meijer");
  yes('cocktail shrimp', 'Specially Selected Cooked Cocktail Shrimp Ring', 'Frozen Shrimp', 'Specially Selected');
});

test('control: raw, breaded or imitation shrimp, and a jar of sauce, are not a shrimp cocktail', () => {
  no('shrimp cocktail', 'Raw Shrimp Ring, Uncooked', 'Frozen Whole Shrimp');
  no('shrimp cocktail', 'SeaPak Breaded Butterfly Shrimp with Cocktail Sauce', 'Frozen Breaded Shrimp');
  no('shrimp cocktail', 'Louis Kemp Surimi Shrimp Shapes with Cocktail Sauce', 'Imitation Crab');
  no('shrimp cocktail', "Heinz Zesty Cocktail Sauce", 'Cocktail Sauce');
  yes('cocktail sauce', "Heinz Zesty Cocktail Sauce", 'Cocktail Sauce');
});

test('DEFECT: shrimp sold with its sauce is weighed, not poured', () => {
  const tray = row('marianos', 'Kroger® Medium Shrimp Small Tray with Cocktail Sauce', '11 oz', 5.99, { brand: 'Kroger', category: 'Prepared Shrimp' });
  assert.deepEqual([tray.dim, tray.base], ['weight', 11]);
  // Kroger's own shrimp cocktail states fluid ounces in the shrimp case.
  const floz = row('kroger', 'Kroger® Shrimp Cocktail with Cocktail Sauce', '7 fl oz', 6.99, { brand: 'Kroger', category: 'Prepared Shrimp' });
  assert.deepEqual([floz.dim, floz.base], ['weight', 7]);
  // Any food served with a sauce, not only shrimp.
  for (const [store, name, size, price, category] of [
    ['fredmeyer', 'Dockside Classics Premium Crab Cakes with Cocktail Sauce 4 Count', '12 oz', 6.99, 'Crab Cakes'],
    ['freshthyme', 'Niman Ranch Pulled Pork with Barbecue Sauce', '14 oz', 9.69, 'Prepared Pulled Pork'],
    ['kroger', 'Chop House Sirloin Steak with Steakhouse Sauce', '10 oz', 12.99, 'Sirloin Steaks'],
    ['x', 'Cooked Shrimp with Rémoulade Sauce', '12 oz', 9.99, 'Prepared Shrimp'],
  ]) assert.equal(row(store, name, size, price, { category }).dim, 'weight', name);
});

test('control: a sauce, a marinade and the shrimp drink are still poured', () => {
  assert.equal(coerceLiquid(parseSize('21 oz'), 'Soy Vay Veri Veri Teriyaki Marinade and Sauce').dim, 'volume');
  assert.equal(coerceLiquid(parseSize('12 oz'), 'Heinz Zesty Cocktail Sauce').dim, 'volume');
  assert.equal(coerceLiquid(parseSize('14.5 oz'), 'Hunt\'s Tomato Sauce').dim, 'volume');
  assert.equal(row('caputos', 'Camaronazo Tomato & Shrimp Cocktail, Spicy', '32 fl oz', 4.29, { category: 'Vegetable Juice' }).dim, 'volume');
});

test("DEFECT: Los Angeles's best shrimp cocktail is shrimp, by the pound", () => {
  // Before: El Super's Camaronazo at $10.98 per gallon, and every real one out of the comparison.
  const a = answer('shrimp cocktail', [
    row('elsuper', 'Camaronazo Cocktail, From Concentrate, Spicy, Tomato & Shrimp', '64 fl oz', 5.49, { brand: 'Camaronazo', category: 'Bloody Mary Mixers' }),
    row('northgate', 'Small Shrimp Cocktail', '19.6 oz', 10.49, { category: 'Prepared Shrimp', priceBasis: 'online' }),
    row('aldi', 'Fremont Fish Market Cooked Shrimp Ring with Cocktail Sauce', '16 oz', 8.99, { brand: 'Fremont Fish Market', category: 'Frozen Whole Shrimp' }),
    row('ralphs', 'Kroger® Medium Shrimp Small Tray with Cocktail Sauce', '11 oz', 6.99, { brand: 'Kroger', category: 'Prepared Shrimp', priceBasis: 'online' }),
  ]);
  assert.equal(a.best.dim, 'weight');
  assert.deepEqual(a.order.map((r) => r.storeId), ['northgate', 'aldi', 'ralphs']);
});

test('DEFECT: a link that names the shrimp in Spanish names the same product', () => {
  const p = row('cermak', 'LARGE COCKTAIL SHRIMP', 'per lb', 10.19, { soldBy: 'lb', category: 'Prepared Shrimp', url: 'https://www.instacart.com/products/22128856-camaron-cocido-per-lb' });
  assert.equal(p.sizeConflict || null, null);
});

// ---- A count grade is not a size ----------------------------------------------------------------------

test('DEFECT: "31-37" before "16 oz" counts the shrimp in a pound', () => {
  const pick = (s) => { const p = parseSize(s); return [p.amount, p.unit, !!p.range]; };
  assert.deepEqual(pick('Cooked Shrimp Ring 31-37 16 oz'), [16, 'oz', false]);
  assert.deepEqual(pick('Cooked Shrimp 26-30 2 lb'), [2, 'lb', false]);
  // Here the size is above the count, so only the dash before "20" says that it closes a count grade.
  assert.deepEqual(pick('Raw Shrimp 16-20 32 oz'), [32, 'oz', false]);
  const ring = row('meijer', "Frederik's by Meijer Cooked Shrimp Ring 31-37 16 oz", '16 oz', 9.99, { category: 'Frozen Whole Shrimp' });
  assert.equal(ring.sizeConflict || null, null);
  assert.equal(ring.base, 16);
  // "1 Half Gallon" is half a gallon, not one: Kowalski's Autumnwood Farm milk was $5.89 a gallon.
  assert.equal(row('kowalskis', 'Autumnwood Farm Homogenized Whole Milk', '1 Half Gallon', 5.89).base, 64);
});

test('control: a range is still a range, with or without its dash', () => {
  const pick = (s) => { const p = parseSize(s); return [p.amount, !!p.range]; };
  assert.deepEqual(pick('12-14 oz'), [12, true]);
  assert.deepEqual(pick('12 to 14 oz'), [12, true]);
  assert.deepEqual(pick('YOUNG TURKEY 10 16LB'), [10, true]);
  assert.deepEqual(pick('Turkey. 20 24 Pounds'), [20, true]);
  assert.deepEqual(pick('1 1/2 lb'), [1.5, false]);
});

// ---- New Year's: sparkling wine ------------------------------------------------------------------------

test('DEFECT: a wine cooler, a flavoured sparkletini and a flute are not sparkling wine', () => {
  no('sparkling wine', 'Matua Cooler Sauvignon Blanc Sparkling White Wine, New Zealand, 4-Pack Aluminum Can', 'Wine-Based Cocktails', 'Matua');
  no('sparkling wine', 'Verdi Raspberry Sparkletini', 'Sparkling Wine', 'Verdi');
  no('sparkling wine', 'Mainstays Champagne Flute', 'Champagne Glasses', 'Mainstays');
  no('champagne', 'Better Homes & Gardens Flared Champagne Flute - Clear', 'Champagne Glasses');
  no('sparkling wine', 'Tropi-Cola Sparkling Cola Champagne Soda', 'Other Soda', 'Tropi-Cola');
  yes('champagne flutes', 'Mainstays Champagne Flute', 'Champagne Glasses', 'Mainstays');
});

test('DEFECT: a bottle the store files under Champagne or Sparkling Rose is sparkling wine', () => {
  yes('sparkling wine', 'House Wine Rose Bubbles', 'Sparkling Rose', 'House Wine');
  yes('sparkling wine', 'Scandi Brut', 'Champagne', 'Scandi');
  yes('sparkling wine', 'Champagne Laurent-Perrier La Cuvée', 'Champagne', 'Champagne Laurent-Perrier');
  // "Extra Dry" is a sweetness, not dry milk.
  yes('sparkling wine', "Cook's California Champagne Extra Dry White Sparkling Wine Bottle", 'Sparkling Wine', "Cook's");
});

test('control: still wine and sparkling water do not answer "sparkling wine"', () => {
  no('sparkling wine', 'Barefoot Cabernet Sauvignon Red Wine', 'Cabernet Sauvignon', 'Barefoot');
  no('sparkling wine', 'Spindrift Unsweetened Strawberry Lemonade Sparkling Water', 'Sparkling Water', 'Spindrift');
  yes('mimosa', 'Soleil Mimosa Classic Orange', 'Wine-Based Cocktails');
});

// ---- New Year's: crackers ------------------------------------------------------------------------------

test('DEFECT: saltines, Ritz and butter crackers are crackers whatever their label adds', () => {
  yes('crackers', 'Premium Original Saltine Crackers, Lunch Snacks 16 oz', 'Crackers', 'Premium');
  yes('crackers', 'Ritz Original Crackers, Snacks For Kids And Adults, Lunch Snacks 13.7 oz', 'Crackers', 'Ritz');
  yes('crackers', "Carr's Original Table Water Crackers, Baked Snack Crackers", 'Crackers', "Carr's");
  yes('crackers', 'All-American Sweet Butter Snack Crackers', 'Crackers');
  yes('crackers', "Annie's Cheddar Squares Organic Cheese Crackers", 'Crackers', "Annie's");
});

test('DEFECT: cheese cut for crackers is cheese; control: it is still found by name', () => {
  no('crackers', 'Cabot Colby Jack Cheese Cracker Cuts, 7 oz', 'Cheese Blend', 'Cabot');
  no('crackers', 'Cracker Barrel Extra Sharp Cheddar Cheese Cracker Cuts Tray (24ct)', 'Cheddar', 'Cracker Barrel');
  yes('cracker barrel cheese', 'Cracker Barrel Extra Sharp Cheddar Cheese', 'Cheddar', 'Cracker Barrel');
  yes('cheese', 'Cabot Colby Jack Cheese Cracker Cuts, 7 oz', 'Cheese Blend', 'Cabot');
  yes('cheese', 'Tillamook Cracker Cut Tray, 19.5 oz', 'Cheese Party Trays', 'Tillamook');
});

test('control: by weight, two cheap big bags do not vouch for each other', () => {
  // La Moderna's kilo of animal crackers is not what "crackers" costs, whoever else sells one.
  const boxes = [['aldi', 'Savoritz Sourdough Rosemary Crackers', '5 oz', 2.99], ['aldi', 'Savoritz Cranberry & Sea Salt Artisan Crisps', '5.3 oz', 4.29], ['jewel', "Carr's Table Water Crackers", '4.25 oz', 3.99], ['marianos', 'Kii Naturals Artisan Crisps', '5.3 oz', 5.49]]
    .map(([s, n, z, p]) => row(s, n, z, p, { category: 'Crackers' }));
  const bag = row('superiorgrocers', 'La Moderna Animalitos Animal Crackers', '1 kg', 2.19, { category: 'Packaged Cookies' });
  const other = row('northgate', 'Gamesa Animalitos Crackers', '1 kg', 2.29, { category: 'Packaged Cookies' });
  const a = answer('crackers', [...boxes, bag, other]);
  assert.equal(a.best.dim, 'weight');
  assert.equal(a.order[0].storeId, 'aldi');
  assert.equal(bag.implausible?.sizeOutlier, true);
});
// ---- New Year's: black-eyed peas, cabbage --------------------------------------------------------------

test('DEFECT: black-eyed peas are beans, and come seasoned', () => {
  yes('black-eyed peas', 'Stater Bros. Blackeye Peas Beans', 'Canned Black Eyed Peas', 'Stater Bros.');
  yes('black-eyed peas', 'Iberia Black Eyed Beans', 'Dried Black Eyed Peas', 'Iberia');
  yes('black-eyed peas', "Luck's Blackeye Peas Seasoned with Pork", 'Canned Black Eyed Peas', "Luck's");
  no('black-eyed peas', 'Goya Black Beans', 'Canned Black Beans', 'Goya');
  no('black-eyed peas', 'Green Giant Sweet Peas', 'Canned Peas', 'Green Giant');
});

test('DEFECT: kraut is not a cabbage, and a Dew Drop cabbage is one', () => {
  no('cabbage', 'Organic Red Beet & Cabbage Kraut', '', 'Wildbrine');
  no('cabbage', 'Jongga Sliced Cabbage Kimchi', 'Kimchi');
  yes('cabbage', 'Dew Drop Cabbage', 'Veggies', 'Trader Joe’s');
  yes('cabbage', 'Green Cabbage', 'Cabbage');
  yes('kimchi', 'Jongga Sliced Cabbage Kimchi', 'Kimchi');
});

// ---- New Year's: cheese --------------------------------------------------------------------------------

test('DEFECT: Neufchatel is cream cheese, not a store\'s cheese', () => {
  no('cheese', 'Neufchatel Cheese', 'Cream and Creamy Cheeses', 'Trader Joe’s');
  yes('cream cheese', 'Neufchatel Cheese', 'Cream and Creamy Cheeses', 'Trader Joe’s');
  yes('neufchatel', 'Neufchatel Cheese', 'Cream and Creamy Cheeses', 'Trader Joe’s');
});

test('DEFECT: a cheese named by its variety alone answers "cheese"', () => {
  yes('cheese', 'Sharp Cheddar', '', 'Hooks');
  yes('cheese', 'First street FS SHARP CHEDDAR 2LB', 'Cheddar', 'First Street');
  yes('cheese', 'Urban Meadow Shredded Mozzarella', 'Mozzarella', 'Urban Meadow');
  yes('cheese', 'Member’s Mark Muenster Slice', 'Muenster', 'Member’s Mark');
  yes('cheddar cheese', 'Tillamook Medium Cheddar Block 8 oz', 'Cheddar', 'Tillamook');
  yes('sliced cheese', 'Wellsley Farms Sliced Provolone', 'Provolone', 'Wellsley Farms');
  yes('cheese', 'Fresh Thyme Market Smoked Gouda Cheese', 'Gouda', 'Fresh Thyme Market');
});

test('control: a cheese flavour, a cheese dish and another cheese do not', () => {
  no('cheese', 'Smartfood White Cheddar', 'Popcorn', 'Smartfood');
  no('cheese', 'Goldfish Baked Cheddar', 'Crackers', 'Goldfish');
  no('cheese', "Annie's Shells & White Cheddar", 'Boxed Macaroni and Cheese', "Annie's");
  no('cheese', 'Swiss Chard', 'Leafy Greens');
  no('cheese', 'Turkey & Swiss', 'Deli Sandwiches');
  no('cream cheese', 'Sharp Cheddar', 'Cheddar');
  no('mozzarella cheese', 'Sharp Cheddar', 'Cheddar');
});

test('DEFECT: a cheese snack and a cheese meal are not cheese', () => {
  no('cheese', "Leslie's I Heart Cheese", 'Other Snacks', "Leslie's");
  no('cheese', 'Pulmuone Mozzarella Cheese Topokki', 'Frozen Asian Meals', 'Pulmuone');
  no('cheese', 'Moon Cheese Oh My Gouda', 'Cheese Crisps', 'Moon Cheese');
  yes('cheese', 'Sargento String Cheese Snacks', 'Snack Cheese', 'Sargento');
});

// ---- A package price on a row sold by the pound ---------------------------------------------------------

test('DEFECT: Key Food\'s 8 oz cheddar at $1.99 is not $1.99 a pound', () => {
  const cheddar = (sizeText, soldBy) => row('keyfood', 'Urban Meadow Extra Sharp Cheddar Cheese', sizeText, 1.99, { soldBy, brand: 'Urban Meadow', category: 'Cheddar' });
  const perLb = cheddar('per lb', 'lb'), pack = cheddar('8 oz', 'each');
  const a = answer('cheese', [
    perLb, pack,
    row('aldi', 'Happy Farms Colby Jack Cheese', '16 oz', 2.98, { category: 'Cheese Blend' }),
    row('walmart', 'Great Value Sharp Cheddar Cheese', '8 oz', 1.97, { category: 'Cheddar' }),
  ]);
  assert.equal(perLb.implausible?.packagePrice, true);
  assert.equal(pack.implausible || null, null);
  assert.equal(a.best.stores.keyfood.item.key, pack.key);
  assert.equal(a.order[0].storeId, 'aldi');
});

test('control: a price per pound beside a package of another price, or with an estimated weight, stands', () => {
  const lb = row('keyfood', 'Fresh Ground Beef 80% Lean', 'per lb', 4.99, { soldBy: 'lb', category: 'Ground Beef' });
  const pack = row('keyfood', 'Fresh Ground Beef 80% Lean', '12 oz', 5.49, { category: 'Ground Beef' });
  const est = row('keyfood', 'Boneless Ribeye Steak', 'per lb', 9.99, { soldBy: 'lb', estPkg: 8.4, category: 'Beef Steak' });
  const same = row('keyfood', 'Boneless Ribeye Steak', '13 oz', 9.99, { category: 'Beef Steak' });
  answer('ground beef', [lb, pack]);
  answer('ribeye steak', [est, same]);
  assert.equal(lb.implausible || null, null);
  assert.equal(est.implausible || null, null);
});

// ---- A pack line over a size that is already the whole pack ----------------------------------------------

test('DEFECT: six packets that add up to the stated size are not counted six times', () => {
  // Natural Grocers, 75206: "7.4 oz", with the line "6 x 7.4 oz" and a slug that weighs one packet.
  const schar = row('naturalgrocers', 'Schar Table Crackers', '7.4 oz', 6.79, { category: 'Crackers', packText: '6 x 7.4 oz', url: 'https://www.instacart.com/products/1-schar-table-crackers-gluten-free-6-pack-1-2-oz' });
  assert.deepEqual([schar.base, schar.sizeConflict || null], [7.4, null]);
  const spindrift = row('cermak', 'Spindrift Unsweetened Strawberry Lemonade Sparkling Water', '96 fl oz', 10.19, { category: 'Sparkling Water', packText: '8 x 96 fl oz', url: 'https://www.instacart.com/products/24505983-spindrift-sparkling-water-strawberry-lemonade-8-pack-12-fl-oz?retailerSlug=cermak-fresh-market' });
  assert.deepEqual([spindrift.base, spindrift.sizeConflict || null], [96, null]);
});

test('control: a pack line over the size of one package is still multiplied', () => {
  const honey = row('samsclub', 'Honey Maid Honey Graham Crackers, 4 Pack', '14.4 oz', 13.99, { category: 'Graham Crackers', packText: '4 x 14.4 oz', url: 'https://www.instacart.com/products/1-honey-maid-graham-crackers-4-pack-14-4-oz' });
  assert.equal(honey.base, 57.6);
  const matua = row('groceryoutlet', 'Matua Cooler Sauvignon Blanc Sparkling White Wine, New Zealand, 4-Pack Aluminum Can', '8.4 fl oz', 4.99, { category: 'Wine-Based Cocktails', packText: '4 x 8.4 fl oz', url: 'https://www.instacart.com/products/29803029-matua-sauvignon-blanc-kiwi-cooler-4-pack' });
  assert.equal(matua.base, 33.6);
});

test('DEFECT: a pack line over a stated size that the name shows is the total', () => {
  // Four bottles of 6.76 are 27.2 fl oz; ten mini cans of 7.5 are 75.
  assert.equal(row('freshmarket', 'Fever-Tree Pineapple Ginger Beer Soda, 4-pack, 6.76oz Bottle, 0.0% ABV', '27.2 fl oz', 7.89, { packText: '4 x 27.2 fl oz' }).base, 27.2);
  assert.equal(row('groceryoutlet', '7UP Lime Lemon Soda, 7.5 fl oz mini cans, 10 pack', '75 fl oz', 6.49, { packText: '10 x 75 fl oz' }).base, 75);
  // control: the line still makes a case of a can, in ounces or fluid ounces, named or not.
  assert.equal(row('aldi', 'Sprite Lemon Lime Soda, 12 Pack', '12 oz', 8.1, { packText: '12 x 12 oz', category: 'Lemon & Lime Soda' }).base, 144);
  assert.equal(row('x', 'Coca-Cola Soda, 12 fl oz Cans, 12 Pack', '12 fl oz', 8.1, { packText: '12 x 12 fl oz' }).base, 144);
});

// ---- Cheese by its variety -------------------------------------------------------------------------

test('DEFECT: a variety is answered by cheese that says so', () => {
  yes('cheddar', 'Kraft Sharp Cheddar Cheese', 'Cheddar', 'Kraft');
  yes('mozzarella', 'Great Value Low Moisture Part Skim Mozzarella Cheese', 'Mozzarella', 'Great Value');
  yes('gouda', 'Smoked Gouda Cheese', 'Gouda');
  yes('string cheese', 'Frigo Cheese Heads String Cheese Snacks', 'String Cheese', 'Frigo');
  yes('mozzarella sticks', 'Farm Rich Breaded Mozzarella Sticks', 'Frozen Cheese Sticks', 'Farm Rich');
});

test('control: a dish made with the variety, or another form of it, is not that cheese', () => {
  no('cheddar', "Reese's Premium Cheddar Cheese Croutons", 'Croutons');
  no('mozzarella', 'Pulmuone Mozzarella Cheese Topokki', 'Frozen Asian Meals', 'Pulmuone');
  no('fresh mozzarella', 'Great Value Shredded Mozzarella Cheese', 'Mozzarella', 'Great Value');
  no('cheddar', 'Goldfish Cheddar Cheese Crackers', 'Crackers', 'Goldfish');
});

// ---- Lunar New Year: wrappers, bok choy, noodles, mandarins ----------------------------------------

const WRAPS = 'Frozen Dumpling and Wonton Wraps';
test('DEFECT: gyoza and potsticker wrappers, wraps and skins are dumpling wrappers', () => {
  yes('dumpling wrappers', 'Shirakiku Gyoza Wraps', WRAPS, 'Shirakiku');
  yes('dumpling wrappers', 'Nanka Seimen Golden Dragon Gyoza Skins', WRAPS);
  yes('dumpling wrappers', 'Twin Dragon Premium Potstickers Gyoza Wrappers', 'Wrapping Dough');
  yes('dumpling wrappers', 'New Hong Kong Noodle Pot Sticker Wraps', 'Wraps');
  yes('dumpling wrappers', 'Haitai Dumpling Skin', 'Frozen Dumplings');
  yes('wonton wrappers', 'Nasoya Won Ton Wraps', 'Wrapping Dough');
  yes('egg roll wrappers', "Melissa's Egg Roll Wraps", 'Wrapping Dough');
});

test('control: another wrapper, or the food made with one, is not a dumpling wrapper', () => {
  yes('dumpling wrappers', 'Wei-Chuan Dumpling Wrapper', WRAPS, 'Wei-Chuan');
  no('dumpling wrappers', 'Twin Dragon Egg Roll Wrappers', 'Wrapping Dough');
  no('dumpling wrappers', 'Blue Dragon Spring Roll Wrappers', 'Wrapping Dough');
  no('dumpling wrappers', 'Ajinomoto Chicken Hane Gyoza Dumplings', 'Frozen Dumplings');
  no('dumpling wrappers', 'Pulmuone Thin Wrap Kimchi Dumplings', 'Frozen Dumplings');
});

test('DEFECT: a wrapper is not the food made with it', () => {
  no('dumplings', 'Wei-Chuan Dumpling Wrapper', 'Frozen Dumplings', 'Wei-Chuan');
  no('wontons', "Frieda's Wonton Wrappers", 'Wrapping Dough');
  no('egg rolls', 'Twin Dragon Egg Roll Wrappers', 'Wrapping Dough');
  yes('gyoza', 'Ajinomoto Gyoza', 'Frozen Dumplings', 'Ajinomoto');
});

test('DEFECT: the Bok Choy aisle does not make a napa cabbage bok choy', () => {
  for (const n of ['Napa Cabbage', 'On Choy', 'Organic Girl Rebel Greens']) no('bok choy', n, 'Bok Choy');
  for (const n of ['Bok Choy', 'Baby Bok Choy', 'MAIN PLU Bok Choy', 'Taiwanese Bokchoy', 'Taylor Farms Baby Bok-Choy', 'Pak Choi']) yes('bok choy', n, 'Bok Choy');
  yes('pak choi', 'Baby Bok Choy', 'Bok Choy');
  yes('napa cabbage', 'Napa Cabbage', 'Bok Choy');
});

test('DEFECT: a pasta shape, and a noodle bowl to eat from, are not noodles', () => {
  no('noodles', 'Creamette Mezze Penne', 'Egg Noodles', 'Creamette');
  no('noodles', 'Over & Back Noodle Bowls with Chopsticks', 'Bowls');
  yes('noodles', 'Pad Thai Rice Noodle', 'Rice Noodles');
  yes('noodles', 'No Yolks Enriched Macaroni Product Extra Broad Noodles', 'Egg Noodles', 'No Yolks');
  yes('penne', 'Creamette Mezze Penne', 'Egg Noodles', 'Creamette');
});

test('DEFECT: a can is not the fruit asked for alone', () => {
  no('mandarins', 'Geisha Mandarin Oranges', 'Canned Oranges', 'Geisha');
  yes('mandarins', 'Wonderful Halos Mandarin Oranges', 'Mandarins');
  yes('mandarins', 'Satsuma', 'Mandarins');
  yes('mandarin oranges', 'Geisha Mandarin Oranges', 'Canned Oranges', 'Geisha');
  yes('whole tomatoes', 'Cento Whole Peeled Tomatoes', 'Canned Whole Tomatoes', 'Cento');
});

test('DEFECT: canned fruit is answered by what a can holds', () => {
  yes('canned peaches', 'Del Monte Sliced Peaches in Heavy Syrup', 'Canned Peaches', 'Del Monte');
  yes('canned tomatoes', "Hunt's Diced Tomatoes", 'Canned Tomatoes', "Hunt's");
  yes('pineapple chunks', 'Dole Pineapple Chunks in 100% Pineapple Juice', 'Canned Pineapple', 'Dole');
  yes('tuna', 'Genova Yellowfin Tuna in Extra Virgin Olive Oil', 'Canned Tuna', 'Genova');
  // control: what it is packed in is not the product.
  no('olive oil', 'Genova Yellowfin Tuna in Extra Virgin Olive Oil', 'Canned Tuna', 'Genova');
  no('pineapple juice', 'Dole Pineapple Chunks in 100% Pineapple Juice', 'Canned Pineapple', 'Dole');
});

test('DEFECT: a pack whose stated size is already the whole pack is not a store\'s price', () => {
  const at = (name, sizeText, price, packText) => row('sprouts', name, sizeText, price, { packText });
  const pack = at('Momofuku Sweet & Spicy Noodles 4 Pack', '14.11 oz', 11.49, '4 x 14.11 oz');
  const egg = at('Sprouts Organic Wide Egg Noodles', '16 oz', 3.49);
  assert.equal(pack.size, '4 × 14.11 oz');
  assert.equal(answer('noodles', [pack, at('Momofuku Sweet & Spicy Noodles Single Packet', '3.53 oz', 3.99), egg]).winner.id, egg.id);
  assert.equal(pack.implausible.packTotal, true);
});

test('control: a right pack, a club case and an ordinary saving keep their prices', () => {
  const at = (name, sizeText, price, packText) => row('samsclub', name, sizeText, price, { packText });
  // One of the four weighs what the single weighs.
  const right = at('Momofuku Sesame Miso Noodles 4 Pack', '3.62 oz', 11.49, '4 x 3.62 oz');
  assert.equal(answer('noodles', [right, at('Momofuku Sesame Miso Noodles Single Packet', '3.62 oz', 3.99)]).winner.id, right.id);
  // Sam's 4 x 1 lb of butter beside a "4 oz" listing of the same case.
  const butter = at("Member's Mark Salted Sweet Cream Butter Sticks 4 Pack", '16 oz', 11.88, '4 x 16 oz');
  assert.equal(answer('butter', [butter, at("Member's Mark Salted Butter", '4 oz', 11.64)]).winner.id, butter.id);
  // Two pounds for the price of two half pounds.
  const two = at('Kraft Shredded Cheddar Cheese 2 Pack', '16 oz', 8.99, '2 x 16 oz');
  assert.equal(answer('shredded cheddar cheese', [two, at('Kraft Shredded Cheddar Cheese', '8 oz', 4.49)]).winner.id, two.id);
});

// The independent review of these fixes, 29 Dec 2026: searches next to the lists' own that the fixes had opened too far.
test('review: fresh mozzarella says fresh, or its shape', () => {
  no('fresh mozzarella', 'Happy Farms Mozzarella Cheese Block', 'Mozzarella', 'Happy Farms');
  no('fresh mozzarella', 'Galbani Mozzarella Cheese, 32 oz', 'Mozzarella', 'Lactalis Retail Dairy Inc');
  // Two stores have the word in their own name.
  no('fresh mozzarella', 'Fresh Thyme Market Shredded Whole Milk Mozzarella Cheese', 'Mozzarella', 'Fresh Thyme Market');
  no('fresh mozzarella', 'The Fresh Market Mozzarella Low-moisture Part-skim Shredded Cheese', 'Mozzarella', 'The Fresh Market');
  yes('fresh mozzarella', 'Kirkland Signature Fresh Mozzarella, 18 oz, 2-count', 'Mozzarella', 'Kirkland Signature');
  yes('fresh mozzarella', 'BelGioioso Fresh Mozzarella Cheese, Ball', 'Mozzarella', 'Belgioioso');
  yes('fresh mozzarella', "Stew Leonard's Mozzarella Knots", 'Mozzarella', "Stew Leonard's");
  yes('mozzarella', 'Happy Farms Mozzarella Cheese Block', 'Mozzarella', 'Happy Farms');
});
test('review: a blend or a tray of cheeses is not the one asked for', () => {
  no('cheddar', 'Kirkland Signature Cheddar Jack Cheese, 2.5 lbs, 2-count', 'Cheese Blend', 'Pacific Cheese');
  no('provolone cheese', 'Member’s Mark 3 Cheese Blend Low-moisture Part-skim Mozzarella Not Smoked Provolone & Mild Cheddar Cheeses', 'Cheese Blend', 'Member’S Mark');
  no('shredded parmesan', 'Shredded Parmesan Cheese Alternative', 'Slices, Shreds, Crumbles', 'Trader Joe’s');
  yes('cheese', 'Kirkland Signature Cheddar Jack Cheese, 2.5 lbs, 2-count', 'Cheese Blend', 'Pacific Cheese');
  yes('shredded cheese', 'Kraft Mexican Style Cheddar Jack Shredded Cheese', 'Cheese Blend', 'Kraft');
  yes('colby jack', 'Great Value Colby & Monterey Jack Deli Style Sliced Cheese', 'Cheese Blend', 'Great Value');
});
test('review: breaded mozzarella sticks are not cheese, nor is cheese Cracker Jack', () => {
  no('cheese', 'Member’s Mark Battered Mozzarella Sticks', 'Frozen Mozzarella Sticks', 'Member’S Mark');
  no('mozzarella', 'Farm Rich Breaded Mozzarella Cheese Sticks', 'Frozen Mozzarella Sticks', 'Farm Rich');
  yes('mozzarella sticks', 'Farm Rich Breaded Mozzarella Cheese Sticks', 'Frozen Mozzarella Sticks', 'Farm Rich');
  no('cracker jack', 'Cabot Colby Jack Cheese Cracker Cuts, 7 oz', 'Cheese Blend', 'Cabot');
  no('cracker jack', 'Cheez-It Cheddar Jack Letters Baked Snack Crackers, Lunch Snacks, Family Size', 'Crackers', 'Cheez-It');
  yes('cracker jack', 'Cracker Jack Popcorn & Peanuts, Coated, Original Caramel', 'Popcorn', 'Cracker Jack');
});
test('review: white zinfandel is pink, rice wine is for cooking, and one juice is not another', () => {
  no('white wine', 'Zinful White Zinfandel', 'White Zinfandel', 'Zinful');
  yes('white zinfandel', 'Zinful White Zinfandel', 'White Zinfandel', 'Zinful');
  yes('wine', 'Zinful White Zinfandel', 'White Zinfandel', 'Zinful');
  yes('white wine', 'Chateau Ste. Michelle Vintage Select Riesling Washington White Wine', 'Riesling', 'Chateau Ste. Michelle');
  yes('rice wine', 'Morita Organic Cooking Rice Wine', 'Cooking Wine', 'Morita');
  no('lemons', 'Bowl & Basket Mandarin Oranges In White Grape & Lemon Juice', 'Mandarines', 'Bowl & Basket');
  no('apple juice', 'Ocean Spray Cranberry Cider', 'Apple Juice and Cider', 'Ocean Spray');
  yes('cranberry juice', 'Ocean Spray Cranberry Juice Cocktail', 'Cranberry Juice', 'Ocean Spray');
});
test('review: the grams of protein on a label are not the weight of a bar', () => {
  // Made-up listings: no captured name has a claim that adds up.
  const bar = (name, sizeText, packText) => makeProduct({ storeId: 'kroger', id: '1', name, sizeText, packText, price: 8.99, category: 'Energy Bars' });
  assert.equal(bar('CLIF BAR Crunchy Peanut Butter 11g Protein Energy Bars, 6 Pack', '2.4 oz', '6 x 2.4 oz').size, '6 × 2.4 oz');
  assert.equal(bar('Acme 10g Plant Protein Bars, 5 Pack', '1.76 oz', '5 x 1.76 oz').size, '5 × 1.76 oz');
  // ...and a bar's own 52 g still says that 624 g is the twelve of them.
  assert.ok(Math.abs(bar('RXBAR 52g Protein Bars, 12 Pack', '624 g', '12 x 624 g').base - 22.01) < 0.01);
});
