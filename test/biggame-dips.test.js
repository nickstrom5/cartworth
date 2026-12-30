// Tortilla chips, salsa, avocados and sour cream: rows from the Big Game list (29 Dec 2026).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { makeProduct } from '../src/normalize.js';
import { relevance, RELEVANT } from '../shared/match.js';

const row = (o) => makeProduct({ storeId: 'x', id: '1', price: 2.49, soldBy: 'each', url: 'https://www.instacart.com/products/1-x', ...o });
const answers = (q, o) => relevance(q, row(o)) >= RELEVANT;

test('salsa and sour cream in ounces are weights, whatever the aisle says', () => {
  for (const [name, sizeText, category] of [
    ['Salsa Autentica', '12 Oz', 'Salsa & Hot Sauce'],
    ['Pico de Gallo Salsa Mild', '12 Oz', 'Salsa & Hot Sauce'],
    ['Fresh Thyme Market Tequila Lime Salsa', '16 oz', 'Salsas'],
    ['Straus Family Creamery Organic Sour Cream made with organic milk and enzymes', '8 oz', 'Sour Cream'],
    ['Ludwig Dairy 18% Milk Fat Sour Cream', '8 oz', 'Sour Cream'],
  ]) assert.equal(row({ name, sizeText, category }).dim, 'weight', name);
});

test('a hot sauce stays a liquid', () => {
  for (const [name, sizeText, category] of [
    ['Sriracha Sauce', '18 Oz', 'Salsa & Hot Sauce'],
    ['Salsa Huichol Hot Sauce', '6.5 oz', 'Hot Sauces'],
    ['Hot Mama Salsa Hot Chili Oil', '9 oz', 'Chili Oil'],
    ['Salsa Huichol Black', '6.4 fl oz', 'Hot Sauces'],
  ]) assert.equal(row({ name, sizeText, category }).dim, 'volume', name);
});

test('sour cream stated in fluid ounces is not read as net weight', () => {
  // Jewel's "16 fl oz" at $1.99 is the 8 oz tub: as 16 oz it would be half the true price.
  const p = row({ name: 'Lucerne Sour Cream', sizeText: '16 fl oz', price: 1.99, category: 'Sour Cream', url: 'https://www.instacart.com/products/7218-lucerne-sour-cream-8-oz' });
  assert.equal(p.unit.weight, undefined);
});

test('one avocado is one avocado', () => {
  assert.equal(row({ name: 'Hass Large Avocado', sizeText: '1 avocado', price: 0.73, category: 'Hass Avocado' }).unit.count.perBase, 0.73);
  assert.equal(row({ storeId: 'wholefoods', name: 'Medium Hass Avocado', sizeText: '', price: 0.69 }).unit.count.perBase, 0.69);
  assert.equal(row({ storeId: 'wholefoods', name: 'Medium Hass Avocado', sizeText: '', price: 0.69 }).sizeSource, 'derived');
  assert.equal(row({ name: 'Medium Hass Avocado', sizeText: '', price: 0.69 }).unit.count, undefined);
  assert.equal(row({ storeId: 'wholefoods', name: 'Hass Avocado Bag', sizeText: '', price: 3.88 }).unit.count, undefined);
  assert.equal(row({ name: 'Red Onions', sizeText: '1 onion', price: 3.46, category: 'Red Onions' }).unit.count, undefined);
});

test('kitchen tools are not the food', () => {
  assert.ok(!answers('avocados', { name: 'Avocado Slicer Green', sizeText: '1 EA' }));
  assert.ok(!answers('cheese', { name: 'Cheese Slicer', sizeText: '1 EA' }));
  assert.ok(answers('avocado slicer', { name: 'Avocado Slicer Green', sizeText: '1 EA' }));
  assert.ok(answers('avocados', { name: 'Medium Hass Avocado', sizeText: '' }));
});

test('snacks flavoured with sour cream, and cheese dips', () => {
  assert.ok(!answers('sour cream', { name: "World's Puffiest Sour Cream & Onion Corn Puffs", sizeText: '7 Oz', category: 'Chips, Crackers & Crunchy Bites' }));
  assert.ok(answers('sour cream chips', { name: "Lay's Sour Cream & Onion Potato Chips", sizeText: '7.75 oz', category: 'Potato Chips' }));
  assert.ok(answers('sour cream', { name: 'Daisy Sour Cream', sizeText: '16 oz', category: 'Sour Cream' }));
  assert.ok(!answers('salsa', { name: 'Casa Mamita Salsa Con Queso', sizeText: '15 oz', category: 'Shelf Stable Queso Dip' }));
  assert.ok(answers('salsa con queso', { name: 'Casa Mamita Salsa Con Queso', sizeText: '15 oz', category: 'Shelf Stable Queso Dip' }));
});

test('the ounces again in the slug are not a count', () => {
  const chips = row({ name: 'Calidad Round Yellow Corn Tortilla Chips, Jumbo Size, 24 Ounce Bag', sizeText: '24 oz', price: 3.99, category: 'Tortilla Chips', url: 'https://www.instacart.com/products/27574649-calidad-nachos-round-tortilla-chips-24-ct' });
  assert.equal(chips.size, '24 oz');
  const rolls = row({ name: 'Great Value Brown and Serve Dinner Rolls', sizeText: '12 oz', price: 1.05, category: 'Rolls', url: 'https://www.instacart.com/products/1-great-value-dinner-rolls-12-ct' });
  assert.ok(rolls.unit.count);
  // The number is both here: eight crescent rolls in 8 oz.
  const crescents = row({ name: 'Meijer Flaky Butter Crescent Rolls 8 oz', sizeText: '8 oz', price: 2.49, category: 'Pastry Doughs', url: 'https://www.instacart.com/products/17063942-meijer-flaky-butter-flavored-crescent-rolls-8-ct' });
  assert.equal(crescents.size, '8 oz · 8 ct');
  // So does a box of small bags, and ten tortillas in 10 oz.
  const box = row({ name: 'Potato Chips Multipack, 18 Ounce', sizeText: '18 oz', price: 9.98, category: 'Variety Pack Chips', url: 'https://www.instacart.com/products/1-potato-chips-18-ct' });
  assert.equal(box.size, '18 oz · 18 ct');
  const tortillas = row({ name: 'Flour Tortillas 10 oz', sizeText: '10 oz', category: 'Tortillas', url: 'https://www.instacart.com/products/1-flour-tortillas-10-ct' });
  assert.equal(tortillas.size, '10 oz · 10 ct');
});

test('a bag of avocados with no count stated is not one avocado', () => {
  assert.equal(row({ name: 'Hass Avocados', sizeText: 'each', price: 8.89, category: 'Hass Avocado' }).unit.count, undefined);
  assert.equal(row({ name: 'Large Avocados, each', sizeText: 'each', price: 0.55, category: 'Hass Avocado' }).unit.count.perBase, 0.55);
  assert.equal(row({ name: 'Avocado', sizeText: '1 each', price: 5.99, category: 'Hass Avocado' }).unit.count.perBase, 5.99);
  assert.ok(row({ name: 'Large Avocado Hass Variety, 5-count', sizeText: 'each', price: 10.56, category: 'Hass Avocado' }).unit.count);
});

// The independent review, 29 Dec 2026.
test('review: ketchup and mayonnaise "with … sauce" stay liquids', () => {
  assert.equal(row({ name: 'Ketchup with Sriracha Sauce', sizeText: '14 oz', category: 'Ketchup' }).dim, 'volume');
  assert.equal(row({ name: 'Mayonnaise with Hot Sauce', sizeText: '12 oz', category: 'Mayonnaise' }).dim, 'volume');
});
