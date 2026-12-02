// Every cached row of chosen searches, re-normalised with today's code, one JSON line per row: its
// size, unit prices, flags and relevance, and whether it is its store's pick in today's answer.
// For questions the answers file cannot settle ("what does every Sam's Club butter row look like?").
// Offline: no request leaves this Mac.
//
//   node ops/coverage/rescore-rows.mjs --in cache.tsv [--q "butter"] [--zip 82001] [--store samsclub]
//        [--name "member'?s mark"] [--min 0.5] [--out rows.jsonl]
// --q, --zip and --store take comma-separated lists; --name is a case-insensitive regular expression
// on the product name; --min keeps rows scoring at least that for the search (default 0: every row).
import fs from 'node:fs';
import { readGroups, renormalizeAll, answer, perShow } from './rescore-lib.mjs';
import { relevance, RELEVANT } from '../../shared/match.js';

const argv = process.argv.slice(2);
const opt = (name, dflt) => { const i = argv.indexOf(name); return i < 0 ? dflt : argv[i + 1]; };
const list = (name) => { const v = opt(name, null); return v ? new Set(v.split(',').map((s) => s.trim())) : null; };
const IN = opt('--in', null);
const QS = list('--q');
const ZIPS = list('--zip');
const STORES = list('--store');
const NAME = opt('--name', null) ? new RegExp(opt('--name', null), 'i') : null;
const MIN = +opt('--min', 0);
const OUT = opt('--out', null);

const { groups } = await readGroups(IN || process.stdin, (z, q) => (!ZIPS || ZIPS.has(z)) && (!QS || QS.has(q)));
const out = OUT ? fs.createWriteStream(OUT) : process.stdout;
let n = 0;
for (const [k, cachedByStore] of groups) {
  const [zip, q] = k.split('\t');
  const fresh = renormalizeAll(cachedByStore);
  const a = answer(q, fresh); // marks implausible rows, as the app does
  const dim = a.best.dim;
  const rank = new Map(a.rows.map((r, i) => [r.storeId, { rank: i + 1, verdict: r.verdict, basis: r.basis, est: r.est }]));
  for (const [storeId, items] of Object.entries(fresh)) {
    if (STORES && !STORES.has(storeId)) continue;
    const pickKey = a.best.stores[storeId]?.item?.key;
    for (const p of items) {
      if (NAME && !NAME.test(p.name || '')) continue;
      const score = relevance(q, p);
      if (score < MIN) continue;
      const u = p.unit?.[dim];
      out.write(JSON.stringify({
        zip, q, answerDim: dim, storeId, name: p.name, brand: p.brand ?? null, size: p.size ?? null, sizeText: p.sizeText ?? null,
        sizeSource: p.sizeSource ?? null, dim: p.dim ?? null, base: p.base ?? null, price: p.price, regularPrice: p.regularPrice ?? null,
        memberPrice: p.memberPrice ?? null, soldBy: p.soldBy ?? null, priceBasis: p.priceBasis ?? null, category: p.category ?? null,
        unit: p.unit ?? null, shown: u ? perShow(u.perBase, dim, q) : null, score: +score.toFixed(3), relevant: score >= RELEVANT,
        pick: !!pickKey && pickKey === p.key, store: rank.get(storeId) ?? null,
        sizeConflict: p.sizeConflict ?? null, implausible: p.implausible ?? null, carried: p.carried ?? null, url: p.url ?? null,
      }) + '\n');
      n += 1;
    }
  }
}
if (OUT) { out.end(); console.log(`${n} rows from ${groups.size} answers; wrote ${OUT}`); }
