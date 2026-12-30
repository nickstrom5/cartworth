// The Big Game list, 29 Dec 2026: frozen pizza, soda and wings in six metros (every cached answer read row by row).
import test from 'node:test';
import assert from 'node:assert/strict';
import { relevance, RELEVANT } from '../shared/match.js';
import { makeProduct } from '../src/normalize.js';
import { bestPerStore } from '../shared/compare.js';

const score = (q, name, category = '', brand = '') => relevance(q, { name, category, brand, rank: 0, total: 20 });
const yes = (q, ...p) => assert.ok(score(q, ...p) >= RELEVANT, `${q}: ${p[0]} scored ${score(q, ...p)}`);
const no = (q, ...p) => assert.ok(score(q, ...p) < RELEVANT, `${q}: ${p[0]} scored ${score(q, ...p)}`);

test('DEFECT: a pizza in "Frozen Pizzas" answers "frozen pizza" without the word frozen in its name', () => {
  yes('frozen pizza', "Mama Cozzi's Pizza Kitchen Pepperoni Rising Crust Pizza", 'Frozen Pizzas', "Mama Cozzi's Pizza Kitchen");
  yes('frozen pizza', 'Kirkland Signature Artisan Crust Pepperoni Pizza, 21.52 oz, 4-count', 'Frozen Pizzas', 'Kirkland Signature');
  yes('frozen pizza', 'Great Value Rising Crust Supreme Pizza', 'Frozen Pizzas', 'Great Value');
  yes('frozen pizza', 'Red Baron Deep Dish Singles Pepperoni Pizzas', 'Frozen Pizzas', 'Red Baron');
});

test('DEFECT: a pizza is named for its toppings and crust', () => {
  yes('frozen pizza', "Mama Cozzi's Pizza Kitchen Rising Crust Four Cheese Pizza", 'Frozen Pizzas', "Mama Cozzi's Pizza Kitchen");
  yes('frozen pizza', "Jack's Original Thin Crust Sausage & Pepperoni Pizza", 'Frozen Pizzas', "Jack's");
  yes('frozen pizza', 'DiGiorno Cheese Stuffed Crust Pepperoni Pizza', 'Frozen Pizzas', 'DiGiorno');
  yes('pizza', "Stouffer's Cheese French Bread Pizza", 'Frozen Pizzas', "Stouffer's");
  yes('frozen pizza', 'DiGiorno Frozen Pizza - Pepperoni Pizza - Crispy Pan Pizza Crust', 'Frozen Pizzas', 'DiGiorno');
});

test('DEFECT: dough, crusts, poppers, puffs and pockets are not a pizza', () => {
  no('frozen pizza', "Tiseo's Frozen Pizza Dough Frozen Pizza Dough", 'Frozen Dough', "Tiseo's Frozen Pizza Dough");
  no('frozen pizza', "Annie's Frozen Uncured Pepperoni Pizza Poppers", 'Frozen Pizza Snacks', "Annie's");
  no('frozen pizza', 'Caulipower Cauliflower Pizza Crust', 'Frozen Pizza Crusts', 'Caulipower');
  no('frozen pizza', 'Iltaco Four Cheese Pizza Puff', 'Frozen Pizza Snacks', 'Iltaco');
  no('pizza', 'Hot Pockets Pepperoni Pizza - 4 Pack', 'Frozen Pockets and Sandwiches', 'Hot Pockets');
  no('frozen pizza', 'Tuscan Kitchen Meatball Calzone', 'Prepared Pizza', 'Tuscan Kitchen');
  no('pizza crust', 'Red Baron Four Cheese Pizza', 'Frozen Pizzas', 'Red Baron');
});

test('DEFECT: a gluten and grain free pizza, a pesto pizza and a ricotta pizza are pizzas', () => {
  yes('frozen pizza', 'Against The Grain Gluten & Grain Free Margherita Pizza, Family Size, Nut Free', 'Frozen Pizzas', 'Against The Grain');
  yes('frozen pizza', 'Sprouts Basil Pesto Chicken Pizza', 'Frozen Pizzas', 'Sprouts');
  yes('frozen pizza', 'Natural Grocers Organic Spinach Ricotta Pizza', 'Frozen Pizzas', 'Natural Grocers');
});

test('control: cheese, sausage and toppings sold for a pizza are not a pizza', () => {
  no('pizza', 'Galbani Shredded Pizza Cheese', 'Shredded Cheese', 'Galbani');
  no('pizza', 'Kraft Shredded Pizza Cheese', '', 'Kraft');
  no('pizza', 'Al Fresco Pizza Chicken Sausage', 'Chicken Sausage', 'Al Fresco');
  no('pizza', 'Hormel Pizza Bacon Topping', 'Bacon', 'Hormel');
  yes('frozen pizza', "Amy's Frozen Cheese Pizza, Hand Stretched Crust", null, "Amy's"); // Whole Foods names no aisle
});

test('control: Lunchables pizza is found by its own name, and is no answer to "pizza"', () => {
  yes('lunchables pizza', 'Lunchables Extra Cheesy Pizza and Pepperoni Pizza Variety Pack', 'Snack Packs', 'Lunchables');
  no('pizza', 'Lunchables Extra Cheesy Pizza and Pepperoni Pizza Variety Pack', 'Snack Packs', 'Lunchables');
});

test('control: the things around a pizza still answer their own search', () => {
  yes('pizza dough', "Tiseo's Frozen Pizza Dough", 'Frozen Dough');
  yes('pizza crust', 'Boboli Original Pizza Crust', 'Pizza Crust', 'Boboli');
  yes('pizza sauce', "Rao's Classic Pizza Sauce", 'Pizza Sauce', "Rao's");
  yes('pizza rolls', "Totino's Pepperoni Pizza Rolls", 'Frozen Pizza Snacks', "Totino's");
  yes('pizza puffs', 'Iltaco Deluxe Pizza Puffs', 'Frozen Pizza Snacks', 'Iltaco');
});

test('DEFECT: a cola is a soda where the store files it as one, and so are cream soda and Citrus Drop', () => {
  yes('soda', 'Summit Cola, 2 Liter Bottle', 'Cola', 'Summit');
  yes('soda', 'Pepsi, 12 fl oz, 36-count', 'Cola', 'Pepsi');
  yes('soda', 'Summit Citrus Twist, 2 Liter Bottle', 'Fruit Flavored Soda', 'Summit');
  yes('soda', 'Big K Soda, Citrus Drop', 'Fruit Flavored Soda', 'Big K');
  yes('soda', "Virgil's Cream Soda", 'Cream Soda', "Virgil's");
  yes('soda', 'Wahaha Vitamin A&D & Calcium Soft Drink', 'Fruit Flavored Soda', 'Wahaha');
  yes('diet soda', 'Diet Coke, 12 fl oz, 35-count', 'Cola', 'Coca-Cola');
});

test('DEFECT: "sodas" finds what "soda" finds', () => {
  yes('sodas', "Sam's Choice Cola Soda, Bottle", 'Cola', "Sam's Choice");
  yes('sodas', 'Summit Cola, 2 Liter Bottle', 'Cola', 'Summit');
  yes('diet sodas', 'Diet Coke, 12 fl oz, 35-count', 'Cola', 'Coca-Cola');
  no('sodas', 'French Market Sparkling Lemonade', 'Sodas & Mixers', "Trader Joe's");
});

test('DEFECT: a plural that ends in -as finds what its singular finds', () => {
  yes('salsas', 'Pace Chunky Salsa Medium', 'Salsas', 'Pace');
  yes('teas', 'Lipton Black Tea Bags', 'Black Tea', 'Lipton');
  yes('pastas', 'Barilla Penne Pasta', 'Penne', 'Barilla');
  yes('granolas', 'Bear Naked Granola, Fit', 'Granola', 'Bear Naked');
});

test('control: ice cream and baking soda toothpaste are not let in with cream soda', () => {
  no('soda', 'Breyers Cream Soda Float Ice Cream', 'Ice Cream', 'Breyers');
  no('baking soda', 'Arm & Hammer Baking Soda Cream Toothpaste', 'Toothpaste', 'Arm & Hammer');
});

test('control: baking soda, soda crackers, seltzer and lemonade are not soda', () => {
  no('soda', 'Arm & Hammer Pure Baking Soda', 'Baking Soda', 'Arm & Hammer');
  no('soda', 'Keebler Export Soda Crackers Tin', 'Crackers', 'Keebler');
  no('soda', 'Polar Seltzer Sparkling Seltzer Water', 'Sparkling Water', 'Polar');
  no('soda', 'French Market Sparkling Lemonade', 'Sodas & Mixers', "Trader Joe's");
  no('baking soda', 'Coca-Cola Cola', 'Cola', 'Coca-Cola');
  no('club soda', 'Pepsi Cola', 'Cola', 'Pepsi');
});

test('DEFECT: ice glazed wings are raw wings', () => {
  yes('chicken wings', 'Great Value Chicken Party Wings, Flats & Drummettes, Ice Glazed', 'Frozen Chicken Wings', 'Great Value');
  no('chicken wings', 'Jumbo BBQ Glazed Wings', 'Chicken Wings');
});

const can = (storeId, id, name, sizeText, price) => makeProduct({ storeId, id, name, sizeText, price, category: 'Other Soda' });
const cans = () => Object.fromEntries(['a', 'b', 'c', 'd', 'e', 'f'].map((s, i) => [s, [can(s, '1', `Prebiotic Soda ${s}`, '12 fl oz', 1.79 + i / 10), can(s, '2', `Probiotic Soda ${s}`, '12 fl oz', 1.89 + i / 10)]]));

test('DEFECT: a cheap 2 L bottle two stores sell is not a mistyped size', () => {
  const r = bestPerStore('soda', { ...cans(), kroger: [can('kroger', '1', 'Big K Orange Soda', '2 L', 1.09)], publix: [can('publix', '1', 'Publix Lemon Lime Soda', '2 L', 1.11)] });
  assert.equal(r.stores.kroger?.item.price, 1.09);
  assert.equal(r.stores.publix?.item.price, 1.11);
});

test('control: one store alone, or one catalogue entry at two, still counts as a mistyped size', () => {
  const alone = bestPerStore('soda', { ...cans(), kroger: [can('kroger', '1', 'Big K Orange Soda', '2 L', 1.09)] });
  assert.equal(alone.stores.kroger, undefined);
  const twice = bestPerStore('soda', { ...cans(), kroger: [can('kroger', '1', 'Big K Orange Soda', '2 L', 1.09)], ralphs: [can('ralphs', '1', 'Big K Orange Soda', '2 L', 1.09)] });
  assert.equal(twice.stores.kroger, undefined);
});

// The independent review, 29 Dec 2026.
test('review: a twelve-pack no cheaper than another store\'s big bottle is not a size typed wrong', () => {
  const pack = (price) => makeProduct({ storeId: 'aldi', id: '1', name: 'Summit Cola, 12-Pack', sizeText: '12 fl oz', packText: '12 x 12 fl oz', price, category: 'Cola', url: 'https://www.aldi.us/store/aldi/products/18648441-summit-cola-12-fl-oz' });
  const bottles = { kroger: [can('kroger', '1', 'Big K Orange Soda', '2 L', 1.09)], publix: [can('publix', '1', 'Publix Lemon Lime Soda', '2 L', 1.11)] };
  assert.equal(bestPerStore('soda', { ...cans(), ...bottles, aldi: [pack(3.25)] }).stores.aldi?.item.price, 3.25);
  // The price of one can on the listing of twelve stays out: the bottles are dearer, so they do not vouch for it.
  assert.equal(bestPerStore('soda', { ...cans(), ...bottles, aldi: [pack(1.59)] }).stores.aldi, undefined);
});
test('review: one catalogue entry under two names does not vouch for itself', () => {
  const cream = (storeId, id, name, sizeText, price, url) => makeProduct({ storeId, id, name, sizeText, price, category: 'Heavy Creams', url });
  const url = 'https://www.instacart.com/products/123-darigold-heavy-whipping-cream';
  const r = bestPerStore('heavy cream', {
    qfc: [cream('qfc', '1', 'Darigold Heavy Whipping Cream', '1 gal', 5.99, url)],
    fredmeyer: [cream('fredmeyer', '1', 'Darigold 40% Heavy Whipping Cream', '1 gal', 5.79, url)],
    safeway: [cream('safeway', '1', 'Lucerne Heavy Whipping Cream', '16 fl oz', 4.99), cream('safeway', '2', 'Organic Valley Heavy Whipping Cream', '16 fl oz', 7.49)],
    pcc: [cream('pcc', '1', 'Organic Valley Heavy Whipping Cream', '16 fl oz', 7.99)],
    aldi: [cream('aldi', '1', 'Friendly Farms Heavy Whipping Cream', '16 fl oz', 4.75)],
  });
  assert.equal(r.stores.fredmeyer, undefined);
  assert.equal(r.stores.qfc, undefined);
  assert.equal(r.stores.aldi?.item.price, 4.75);
});
