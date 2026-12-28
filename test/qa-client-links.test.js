// Links built from data, and what an export file carries (client security review, 28 Dec 2026).
//
// Preact writes any string into href unchanged. Product links reach the web app from the server, but
// also from localStorage and from an imported export file, which anyone can hand-write: a watch whose
// saved result says url: "javascript:…" rendered a live javascript: link on app.cartworth.app, and only
// the CSP's script-src stopped it running with this origin's localStorage (Kroger keys included).
import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { importPublic } from './helpers/browser-modules.js';

const ROOT = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const { safeHref, linkDestination } = await importPublic('js/format.js');

test('DEFECT: a link that is not an http(s) web page is never rendered', () => {
  for (const bad of [
    'javascript:alert(1)', ' javascript:alert(1)', 'JaVaScRiPt:alert(1)', 'java\tscript:alert(1)',
    'data:text/html,<script>alert(1)</script>', 'vbscript:x', 'file:///etc/passwd', 'blob:https://x/1',
    '/relative/path', '//evil.example/x', '', null, undefined, 42, { href: 'https://x' },
  ]) {
    assert.equal(safeHref(bad), null, `${JSON.stringify(bad)} must not become a link`);
    assert.equal(linkDestination(bad, { id: 'walmart', short: 'Walmart' }), null);
  }
});

test('control: real product and flyer links pass through', () => {
  for (const ok of [
    'https://www.instacart.com/products/123-milk?retailerSlug=target',
    'https://www.traderjoes.com/home/products/pdp/milk-012345',
    'https://www.wholefoodsmarket.com/sales-flyer?store-id=10001',
  ]) assert.equal(safeHref(ok), ok);
  assert.equal(linkDestination('https://www.instacart.com/products/1-x', null).text, 'Open on Instacart');
});

test('DEFECT: every <a href> built from data in the web app goes through safeHref or linkDestination', () => {
  const dir = path.join(ROOT, 'public/js/views');
  const bare = [];
  for (const f of fs.readdirSync(dir)) {
    const src = fs.readFileSync(path.join(dir, f), 'utf8');
    for (const m of src.matchAll(/href=\$\{([^}]+)\}/g)) {
      const expr = m[1].trim();
      const line = src.slice(0, m.index).split('\n').length;
      const context = src.split('\n').slice(Math.max(0, line - 4), line).join('\n');
      if (/^safeHref\(/.test(expr)) continue;
      // compare.js and product.js render the link only when linkDestination (which calls safeHref) said yes.
      if (/\bdest\b/.test(context) && /linkDestination/.test(src)) continue;
      bare.push(`${f}:${line} href=\${${expr}}`);
    }
  }
  assert.deepEqual(bare, []);
});
