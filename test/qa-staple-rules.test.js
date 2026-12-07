// The staple definitions in scripts/sampler/staples.js decide which product stands for "cheddar" or
// "orange juice" in the price statistics. These pin the two wrong picks the Claude match audit of
// 7 Dec 2026 found in the September price run (ops/coverage/match-audit-2026-12-07.jsonl), each
// beside the ordinary product that must still qualify.
import test from 'node:test';
import assert from 'node:assert/strict';
import { STAPLES } from '../scripts/sampler/staples.js';
import { checkItem } from '../scripts/sampler/match.js';

const staple = (id) => STAPLES.find((s) => s.id === id);
const cheese = (name, brand) => ({ name, brand, category: 'Cheddar', price: 2.99, dim: 'weight', base: 8, soldBy: 'each', unit: { weight: { perBase: 2.99 / 8 } } });
const juice = (name, brand, flOz = 52) => ({ name, brand, category: 'Orange Juice', price: 3.49, dim: 'volume', base: flOz, soldBy: 'each', unit: { volume: { perBase: 3.49 / flOz } } });

test('cheddar: a flavoured cheddar is refused, a plain block qualifies', () => {
  assert.match(checkItem(staple('cheddar'), cheese('Emporium Selection Cranberry White Cheddar Cheese', 'Emporium Selection')), /^reject:/);
  assert.equal(checkItem(staple('cheddar'), cheese('Happy Farms Mild Cheddar Cheese Block', 'Happy Farms')), null);
});

test('orange juice: a reduced-sugar juice is refused, ordinary and no-sugar-added juice qualify', () => {
  const oj = staple('orange-juice');
  for (const name of ['TOPS 50% Less Sugar No Pulp Orange Juice', 'Reduced Sugar Orange Juice', 'Low-Sugar Orange Juice No Pulp', 'Lower Sugar Orange Juice']) {
    assert.match(checkItem(oj, juice(name, 'Tops')), /^reject:/, name);
  }
  assert.equal(checkItem(oj, juice('TOPS No Pulp 100% Orange Juice', 'Tops')), null);
  assert.equal(checkItem(oj, juice('100% Orange Juice No Sugar Added Pulp Free', 'Kroger', 64)), null);
});
