// The Valentine's Day list priced live in six metros, 29 Dec 2026 (ops/coverage/qa-2026-12-29.md).
// "DEFECT: ..." failed on the code before it; "control: ..." must keep holding.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { relevance, RELEVANT } from '../shared/match.js';
import { freshProduceAisle } from '../shared/units.js';
import { makeProduct } from '../src/normalize.js';
import { bestPerStore, standings, byBestPrice } from '../shared/compare.js';

const score = (q, name, category = '', brand = '', extra = {}) => relevance(q, { name, category, brand, ...extra });
const yes = (q, ...a) => assert.ok(score(q, ...a) >= RELEVANT, `"${a[0]}" should answer "${q}" (${score(q, ...a).toFixed(2)})`);
const no = (q, ...a) => assert.ok(score(q, ...a) < RELEVANT, `"${a[0]}" should not answer "${q}" (${score(q, ...a).toFixed(2)})`);

test('DEFECT: a food flavoured with chocolate is not chocolate', () => {
  no('chocolate', 'Dolce Mia Chocolate Dream Italian Dessert Collection, 12.7 oz, 6-count', 'Other Bakery Desserts');
  no('chocolate', 'Chocolate Brooklyn Babka', 'Sweet Stuff', "Trader Joe's");
  no('chocolate', 'Northgate Market Rosca De Chocolate', 'Other Bakery Desserts');
  no('chocolate', 'Chocolate Mascarpone', 'Cream and Creamy Cheeses', "Trader Joe's");
  no('chocolate', 'Dipped Chocolate Deli Pop', 'Other Bakery Desserts');
  no('chocolate', 'Oishi Chocolate Pillows', 'Packaged Cookies');
  no('chocolate', 'Dark Chocolate Mini Grahams');
  no('chocolate', 'Organic Premium Hot Chocolate');
  no('chocolate', 'Cortes Embajador Sweet Baking Chocolate', 'Baking Bars');
});
test('DEFECT: chocolate candy is chocolate', () => {
  yes('chocolate', "Hershey's Milk Chocolate XL, Candy Bar, 4.4 oz (16 Pieces)", 'Chocolate Candies', "Hershey's");
  yes('chocolate', "Hershey's Milk Chocolate Snack Size, Candy Bag, 10.35 oz", 'Chocolate Candies', "Hershey's");
  yes('chocolate', 'Dove PROMISES Holiday Gifts Milk Chocolate Candy Christmas', 'Chocolate Candies', 'Dove');
  yes('chocolate', "Hershey's NUGGETS Milk Chocolate Candy Share Pack, 9.2 oz", 'Chocolate Candies', "Hershey's");
  yes('chocolate', "M&M's Milk Chocolate Candy, 62 oz Jar", 'Chocolate Candies', "M&M's");
  yes('chocolate', 'Lindt Lindor Assorted Chocolate Candy Truffles', 'Chocolate Candies', 'Lindt');
  yes('milk chocolate', "Hershey's Milk Chocolate Candy Bar", 'Chocolate Candies', "Hershey's");
  yes('dark chocolate', 'Lindt Excellence 85% Cocoa Dark Chocolate Candy Bar', 'Chocolate Candies', 'Lindt');
});
test('control: longer chocolate searches and store-brand chocolate are unchanged', () => {
  yes('chocolate', 'Choceur Dark Chocolate', 'Chocolate Candies', 'Choceur');
  yes('chocolate', "Tony's Chocolonely Dark Chocolate", 'Chocolate Candies');
  yes('chocolate', 'Milk Chocolate Bar');
  yes('baking chocolate', 'Cortes Embajador Sweet Baking Chocolate', 'Baking Bars');
  yes('hot chocolate', 'Organic Premium Hot Chocolate');
  yes('chocolate chips', 'Semi-Sweet Chocolate Chips', 'Chocolate Chips');
  yes('chocolate cake', 'Chocolate Cake', 'Bakery Cakes');
  no('chocolate milk', 'Milkita Chocolate Milk Candy', 'Chewy Candies');
});
test('DEFECT: a frozen or dried berry is not the fresh fruit', () => {
  no('strawberries', 'Great Value Whole Strawberries', 'Frozen Strawberries', 'Great Value');
  no('strawberries', "Member's Mark Sliced Strawberries", 'Frozen Strawberries');
  no('strawberries', 'Signature SELECT Strawberries & Bananas, Sliced', 'Frozen Fruit Mixes');
  no('strawberries', "Karen's Naturals Organic Just Strawberries", 'Dried Berries');
  no('blueberries', 'Kirkland Signature Organic Blueberries, 3 lbs', 'Frozen Blueberries');
  no('strawberries', 'Sliced Strawberries', '', '', { dim: 'weight', base: 48 });
});
test('control: fresh berries, cut or not, and an asked-for form', () => {
  yes('strawberries', 'Strawberries Package', 'Strawberries');
  yes('strawberries', 'Limited Edition Fresh Strawberries', 'Strawberries');
  yes('strawberries', 'Metropolitan Market Sliced Strawberries', 'Strawberries', '', { dim: 'weight', base: 16 });
  yes('frozen strawberries', 'Great Value Whole Strawberries', 'Frozen Strawberries', 'Great Value');
  yes('dried cranberries', "Ocean Spray Craisins Dried Cranberries", 'Dried Berries', 'Ocean Spray');
  yes('raisins', 'Sun-Maid Raisins', 'Raisins', 'Sun-Maid');
});
test('DEFECT: preserves and yoghurt are not strawberries', () => {
  no('strawberries', 'Strawberry Preserves made with Fresh Strawberries', 'Nut Butters & Fruit Spreads', "Trader Joe's");
  no('strawberries', 'Strawberry Rhubarb Yoghurt');
  no('strawberries', 'Strawberry Soft Licorice');
  no('apricots', 'Organic Apricot Preserves', 'Nut Butters & Fruit Spreads', "Trader Joe's");
  yes('candy', 'YumEarth Organic Gluten Free Licorice, Strawberry', 'Licorice Candy');
  yes('strawberries', 'Strawberries 1 Lb', 'Fruits', "Trader Joe's");
  yes('strawberry preserves', 'Smucker\'s Strawberry Preserves', 'Fruit Preserves', "Smucker's");
});
test('DEFECT: a glass, a lipstick, a cooking wine and a sauce are not wine', () => {
  no('wine', 'Mainstays Cachet Stemless Glass', 'Wine Glasses', 'Mainstays');
  no('wine', 'Revlon Lip Liner, Longwear, Wine 670', 'Lip Liner', 'Revlon');
  no('wine', 'Wine Cooking Red');
  no('wine', 'Red Wine Jus');
  yes('champagne flutes', 'Mainstays Champagne Flute', 'Champagne Glasses', 'Mainstays');
  yes('wine glasses', 'Mainstays Stemless Wine Glasses', 'Wine Glasses', 'Mainstays');
});
test('DEFECT: a wine named by its grape is wine', () => {
  yes('wine', 'Kirkland Signature Cabernet Sauvignon, 3 L', 'Cabernet Sauvignon', 'Kirkland Signature');
  yes('wine', 'Franzia Crisp White', 'White Blend', 'Franzia');
  yes('wine', 'Charles Shaw Merlot', 'Wine, Beer & Liquor', "Trader Joe's");
  // "Extra Dry" is how sweet it is, not dry goods.
  yes('wine', 'Freixenet Cordon Negro Extra Dry Cava Sparkling White Wine', 'Cava', 'Freixenet');
  no('wine', 'Goya Dry White Cooking Wine', 'Cooking Wine', 'Goya');
  no('wine', 'Simpler Times Lager', 'Wine, Beer & Liquor', "Trader Joe's");
  no('wine', "Welch's Concord Grape Juice", 'Grape Juice', "Welch's");
});
test('DEFECT: a fish cut, a frozen dinner and jerky are not steak', () => {
  no('steak', 'Fresh Catfish Steak', 'Catfish Steaks');
  no('steak', 'Buffalo Steak', 'Buffalo');
  no('steak', 'Shark Steak', 'Shark');
  no('steak', "Night Hawk Steak 'N Taters", 'Other Frozen Entrees');
  no('steak', "Jack Link's Extra Thick Cut Original Steak Strips", 'Meat Jerky');
  yes('steak', 'Beef Heel Steak', 'Beef Steak');
  yes('steak', 'Philly Gourmet Steaks, 100% Pure Beef, Sliced', 'Frozen Steaks');
  yes('steak', 'Great Range Bison Ribeye Steak', 'Bison');
  yes('swordfish steak', 'Swordfish Steak', 'Swordfish Steaks');
  // A whole cut and cubes are not steaks, though the store files them beside the steaks.
  no('steak', 'Kirkland Signature USDA Prime Beef Ribeye Whole Boneless', 'Ribeye Steak', 'Kirkland Signature');
  no('steak', 'Beef Round Cubes', 'Cubed Steak');
  yes('steak', "Tony's Fresh Market Delmonico Boneless Chuck", 'Chuck Steak');
});
test('DEFECT: a soup packet is not asparagus', () => {
  no('asparagus', 'Maggi Sby Creamy Asparagus', 'Instant Soup', 'Maggi');
  yes('asparagus', 'White Asparagus', 'Asparagus');
});

test('DEFECT: a box of wine is not a size typed wrong when another store sells one as cheap', () => {
  let n = 0;
  const w = (storeId, name, sizeText, price, category) => makeProduct({ storeId, id: String(++n), name, sizeText, price, category, soldBy: 'each' });
  const by = (rows) => rows.reduce((o, r) => { (o[r.storeId] ||= []).push(r); return o; }, {});
  const bottles = [['vons', 'Barefoot Red Wine', 9.99], ['ralphs', 'Bogle Red Wine', 10.99], ['gelsons', 'Meiomi Red Wine', 14.99], ['pavilions', 'Decoy Red Wine', 15.99], ['aldi', 'Winking Owl Red Wine', 10.99]]
    .map(([s, name, p]) => w(s, name, '750 ml', p, 'Red Blend'));
  const box = w('kroger', 'Franzia Sunset Blush, Pink Wine, 5L', '5 L', 9.99, 'Rose');
  const jug = w('fiesta', 'Carlo Rossi Sweet Red Wine', '4 L', 10.99, 'Red Blend');
  const first = (rows) => { const b = bestPerStore('wine', by(rows)); return standings(b.stores)[0].storeId; };
  assert.equal(first([...bottles, box, jug]), 'kroger');
  // control: alone, it is still doubted (Save-A-Lot's one avocado stated as a case of forty).
  assert.notEqual(first([...bottles, w('kroger', 'Franzia Sunset Blush, Pink Wine, 5L', '5 L', 9.99, 'Rose')]), 'kroger');
});

// From the review of the rules above.
test('review: an aisle that only starts with chocolate is another food', () => {
  no('chocolate', 'Kroger Chocolate Pie', 'Chocolate Pie');
  no('chocolate', 'Chocolate Covered Pretzels', 'Chocolate Covered Pretzels');
  no('chocolate', 'Petit Chocolat Specialty Wine', 'Chocolate Wine');
});
test('review: a pound of whole strawberries filed with the fresh ones stays; a two-pound bag and a mixed bowl do not', () => {
  yes('strawberries', 'Whole Strawberries', 'Strawberries', '', { dim: 'weight', base: 16 });
  no('strawberries', 'Whole Strawberries', '', '', { dim: 'weight', base: 16 });
  no('strawberries', 'Western Beef Whole Strawberries', 'Strawberries', 'Western Beef', { dim: 'weight', base: 32 });
  no('strawberries', 'Strawberry, Tangerine & Grape Bowl', 'Mixed Fruits');
  yes('strawberries', "Gelson's Sliced Strawberries", 'Mixed Fruits', "Gelson's");
});
test('review: the crockery rule leaves the other things kept with wine glasses', () => {
  yes('wine decanter', 'Glass Wine Decanter', 'Wine Glasses');
  yes('cocktail glasses', 'Libbey Martini Glasses', 'Cocktail Glasses');
});
test('review: a grenache rosé is wine', () => {
  yes('wine', 'Browne Family Vineyard, Grenache Rosé, Columbia Valley, 750 ml', 'Grenache Rose');
});
test('review: a counter that sells meat and fish still sells steak', () => {
  yes('steak', 'Beef Ribeye Steak', 'Meat & Seafood');
  no('steak', 'Catfish Steak', 'Meat & Seafood');
});

// Fruit asked for alone is the fresh fruit: every captured row of 21 fruits was read under this rule.
test('DEFECT: what a store files away from its fresh produce is not the fruit', () => {
  no('strawberries', 'Fanta Strawberry Soda Bottle', 'Fruit Flavored Soda', 'Fanta');
  no('strawberries', 'Seoul Milk Strawberry Angpang Milk', 'Strawberry Milk', 'Seoul Milk');
  no('strawberries', "Mott's Strawberry Applesauce", 'Applesauce', "Mott's");
  no('strawberries', 'Strawberry And Whipped Topping Tray', 'Fresh Fruit and Vegetable Party Trays');
  no('cherries', 'Coca-Cola Cherry Soda Cans', 'Cola', 'Coca-Cola');
  no('cherries', 'Sprouts Cherry Turnovers', 'Turnovers', 'Sprouts');
  no('apples', 'Fresh Thyme Market Apple Turnovers', 'Turnovers', 'Fresh Thyme Market');
  no('apples', 'Apple AirTag (2nd generation), 4-pack', 'Item Trackers', 'Apple');
  no('oranges', 'Dozen Orange Roses', 'Fresh Cut Roses');
  no('oranges', 'Publix Deli Cranberry Orange Relish', 'Relish', 'Publix');
  no('lemons', 'Bonne Maman Lemon Curd', 'Fruit Curds', 'Bonne Maman');
  no('limes', 'Kikkoman Ponzu, Lime', 'Other Sauces', 'Kikkoman');
});
test('control: fresh fruit answers from every fresh aisle, and from a store that names none', () => {
  yes('apples', 'Honeycrisp Apple', 'Honeycrisp Apples');
  yes('apples', 'Organic Gala Apples', 'Fruits', "Trader Joe's");
  yes('grapes', 'Red Seedless Grapes', 'Red Grapes');
  yes('tomatoes', 'Tomatoes on the Vine', 'Tomatoes on the Vine');
  yes('tomatoes', 'Roma Tomato', 'Veggies', "Trader Joe's");
  yes('oranges', 'Navel Orange', 'Navel Oranges');
  yes('bananas', 'Banana', 'Bananas');
  yes('avocados', 'Hass Avocado', 'Hass Avocado');
  yes('mandarins', 'Sumo Citrus', 'Mandarins');
  yes('mandarins', 'Organic Satsuma', 'Satsuma');
  yes('strawberries', 'Organic Strawberries');
  yes('strawberries', 'Organic Strawberries', 'Unclassifiable');
  // the fruit's own word in a longer search still finds what it names
  yes('strawberry soda', 'Fanta Strawberry Soda Bottle', 'Fruit Flavored Soda', 'Fanta');
  yes('apple turnovers', 'Fresh Thyme Market Apple Turnovers', 'Turnovers', 'Fresh Thyme Market');
});
test('a fresh produce aisle is known by its name', () => {
  for (const c of ['Strawberries', 'Hass Avocado', 'Veggies', 'Fruits', 'Sweet Potatoes', 'Baby Carrots', 'Fresh Vegetables', 'Bananas', 'Yellow Onions', 'Scallions', 'Tomatoes on the Vine', 'Cilantro']) assert.equal(freshProduceAisle(c), true, c);
  for (const c of ['Frozen Strawberries', 'Canned Peaches', 'Dried Berries', 'Prepared Potatoes', 'Boxed Potato Sides', 'Apple Pie', 'Potato Chips', 'Fruit Flavored Soda', 'Banana Milk', 'Frozen Corn', 'Item Trackers', 'Fruit Snacks', 'Peanuts', '', null, undefined]) assert.equal(freshProduceAisle(c), false, String(c));
});
test('DEFECT: in a tie the page and the comparison call the same store the best', () => {
  // Atlanta: Sprouts and ALDI both sell a pound of strawberries for $3.99. Sprouts had answered first.
  const rows = ['sprouts', 'aldi', 'samsclub'].map((storeId, i) => ({ storeId, cmp: i < 2 ? 3.99 / 16 : 4.34 / 16, priceBasis: i < 2 ? 'shelf' : 'online' }));
  const page = [...rows].sort(byBestPrice).map((r) => r.storeId);
  assert.deepEqual(page, ['aldi', 'sprouts', 'samsclub']);
  const verdicts = standings(Object.fromEntries(rows.map((r) => [r.storeId, { product: r, perBase: r.cmp }])));
  assert.deepEqual(verdicts.map((r) => [r.storeId, r.verdict]), [['aldi', 'best'], ['sprouts', 'close'], ['samsclub', 'close']]);
  // The shelf price still comes before an online listing at the same price.
  assert.equal([{ storeId: 'marianos', cmp: 1, priceBasis: 'online' }, { storeId: 'woodmans', cmp: 1, priceBasis: 'shelf' }].sort(byBestPrice)[0].storeId, 'woodmans');
  const view = fs.readFileSync(new URL('../public/js/views/compare.js', import.meta.url), 'utf8');
  assert.match(view, /const bestRows = Object\.values\(best\)\.sort\(byBestPrice\);/);
});
