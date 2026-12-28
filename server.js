#!/usr/bin/env node
// Cartworth — grocery price checker. Works anywhere in the US: set a ZIP and it finds the
// chains near you, then prices any item at each of them.
// Run: npm start   (then open http://localhost:4747)
//
// The server is a stateless price proxy. It holds no visitor state at all: no sessions, no
// cookies, no accounts, no per-person rows. Every request carries what it needs (see
// src/context.js), and the only things kept on disk are shared infrastructure — the HTTP/price
// cache, the Instacart guest session, weekly-ad details, and the impersonal product price history.
// Each visitor's ZIP, stores, preferences, shopping list, watchlist and search history live in
// their own browser (public/js/store.js).

// node:sqlite prints an ExperimentalWarning on some Node versions; it is stable enough for us.
process.removeAllListeners('warning');
process.on('warning', (w) => {
  if (w.name === 'ExperimentalWarning' && /SQLite/i.test(w.message)) return;
  console.warn(w);
});

import http from 'node:http';
import fs from 'node:fs';
import zlib from 'node:zlib';
import crypto from 'node:crypto';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const { contextFrom, requireZip, storeZip, queryFrom, DEFAULTS, LIMITS, RADIUS_MILES, snapRadius } = await import('./src/context.js');
const { takeRequest, allowFresh, admitCold, canAdmit, clientKey, guardStats } = await import('./src/guard.js');
const search = await import('./src/search.js');
const deals = await import('./src/deals.js');
const flipp = await import('./src/adapters/flipp.js');
const watch = await import('./src/watch.js');
const list = await import('./src/list.js');
const history = await import('./src/history.js');
const kroger = await import('./src/adapters/kroger.js');
const instacart = await import('./src/adapters/instacart.js');
const wholefoods = await import('./src/adapters/wholefoods.js');
const traderjoes = await import('./src/adapters/traderjoes.js');
const { STORES, STORE_BY_ID, CORE_STORE_IDS, slotFor } = await import('./shared/stores.js');
const { directory, defaultStoreIds } = await import('./src/directory.js');
const { stats: httpStats, hostBacklog, requestScope } = await import('./src/http.js');
const { cachePurge, db, DB_PATH, dbStatus, legacyReport, maintain, purgeLegacy, softWriteFailures, RETAIN } = await import('./src/db.js');
const { pruneMem } = await import('./src/cache.js');
// The disk purge and the in-memory copies follow the same retention (src/db.js RETAIN), which is
// what site/privacy.html states.
const purgeCaches = () => cachePurge() + pruneMem({ searchDays: RETAIN.searchStaleDays, adSearchDays: RETAIN.adSearchStaleDays, otherDays: RETAIN.cacheStaleDays });

const ROOT = path.dirname(fileURLToPath(import.meta.url));
const PORT = +process.env.PORT || 4747;
const HOST = process.env.HOST || '127.0.0.1';
const LOOPBACK_ONLY = ['127.0.0.1', 'localhost', '::1'].includes(HOST);
const STARTED_AT = Date.now();
const STATIC = { '/': path.join(ROOT, 'public'), '/shared/': path.join(ROOT, 'shared') };
const MIME = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8', '.json': 'application/json; charset=utf-8', '.svg': 'image/svg+xml', '.png': 'image/png',
  '.woff2': 'font/woff2',
  '.ico': 'image/x-icon', '.txt': 'text/plain; charset=utf-8', '.webmanifest': 'application/manifest+json',
};

// ---------------- search radius ----------------
// RADIUS_MILES and snapRadius live in src/context.js, beside the clamp they refine, so that
// src/search.js can apply the same radius to a price search. Re-exported here for the tests.
export { RADIUS_MILES, snapRadius };

// ---------------- helpers ----------------
// Sent with every static file. The CSP matches what the app actually loads: its own scripts and
// styles (public/ and /shared/), its own API, retailer product images over https, and nothing else.
const SECURITY_HEADERS = {
  'x-content-type-options': 'nosniff',
  'referrer-policy': 'strict-origin-when-cross-origin',
  'x-frame-options': 'DENY',
  // Ignored over plain http (localhost); over https, the browser never downgrades.
  'strict-transport-security': 'max-age=31536000',
  'content-security-policy': "default-src 'self'; img-src 'self' https: data:; style-src 'self' 'unsafe-inline'; script-src 'self'; connect-src 'self'; font-src 'self'; object-src 'none'; base-uri 'self'; frame-ancestors 'none'; form-action 'self'",
  // Every powerful browser feature off, for this page and anything it could ever embed. The app asks
  // for a ZIP, never for location; it only writes to the clipboard (List > Copy), for itself.
  'permissions-policy': 'accelerometer=(), browsing-topics=(), camera=(), clipboard-write=(self), display-capture=(), geolocation=(), gyroscope=(), microphone=(), payment=(), usb=()',
  // A window this page opens cannot reach back into it (window.opener), and vice versa.
  'cross-origin-opener-policy': 'same-origin',
};
function send(res, status, body, headers = {}) {
  let data = typeof body === 'string' ? body : JSON.stringify(body);
  // API answers are compressed like the static files (/api/state is ~21 KB of JSON on every app
  // load). Fast settings: these are built per request, not cached.
  const enc = data.length > 1024 && res.req ? pickEncoding(res.req) : null;
  if (enc) {
    data = enc === 'br'
      ? zlib.brotliCompressSync(data, { params: { [zlib.constants.BROTLI_PARAM_QUALITY]: 4 } })
      : zlib.gzipSync(data, { level: 6 });
    headers = { ...headers, 'content-encoding': enc, vary: 'Accept-Encoding' };
  }
  res.writeHead(status, { 'content-type': typeof body === 'string' ? 'text/plain; charset=utf-8' : 'application/json; charset=utf-8', 'cache-control': 'no-store', 'x-content-type-options': 'nosniff', ...headers });
  res.end(data);
}
async function readBody(req) {
  const chunks = [];
  let size = 0;
  for await (const c of req) {
    size += c.length;
    if (size > 1_000_000) throw Object.assign(new Error('Request too large'), { status: 413 });
    chunks.push(c);
  }
  if (!chunks.length) return {};
  let body;
  try {
    body = JSON.parse(Buffer.concat(chunks).toString('utf8'));
  } catch {
    throw Object.assign(new Error('Invalid JSON'), { status: 400 });
  }
  // Every route reads fields off the body: `null` or a bare string was a TypeError and a 500.
  if (!body || typeof body !== 'object' || Array.isArray(body)) throw Object.assign(new Error('Send a JSON object'), { status: 400 });
  return body;
}
// Text assets compressed once per version (ETag) and kept in memory. Lighthouse's mobile run in the
// launch review: 317 KB of the 569 KB first visit was uncompressed text, and Largest Contentful
// Paint was 4.4 s. Done here rather than left to a CDN, so the app is fast on any host.
const COMPRESSIBLE = new Set(['.html', '.js', '.mjs', '.css', '.json', '.svg', '.txt', '.webmanifest']);
const compressedCache = new Map(); // `${file}|${etag}|${enc}` -> Buffer
let compressedBytes = 0;
function compressed(file, etag, enc) {
  const key = `${file}|${etag}|${enc}`;
  let buf = compressedCache.get(key);
  if (buf) return buf;
  const raw = fs.readFileSync(file);
  buf = enc === 'br'
    ? zlib.brotliCompressSync(raw, { params: { [zlib.constants.BROTLI_PARAM_QUALITY]: 9, [zlib.constants.BROTLI_PARAM_SIZE_HINT]: raw.length } })
    : zlib.gzipSync(raw, { level: 9 });
  // Bounded: the app's text is ~600 KB, so 32 MB only matters if files keep changing under a live server.
  if (compressedBytes + buf.length > 32 * 1024 * 1024) { compressedCache.clear(); compressedBytes = 0; }
  compressedCache.set(key, buf);
  compressedBytes += buf.length;
  return buf;
}
// The ETag is the file's content hash, not its size and mtime: every deploy checks the repo out
// afresh, so every file's mtime is the deploy's (all of app.cartworth.app's ETags ended in the same
// "-mxdj1n9k", 7 Dec 2026), and each deploy, an iOS-only merge included, made every returning
// visitor download all ~280 KB again. Hashed once per (size, mtime), so a file edited under a
// running server still gets a new tag.
const contentTags = new Map(); // file -> { size, mtimeMs, etag }
function contentTag(file, st) {
  const hit = contentTags.get(file);
  if (hit && hit.size === st.size && hit.mtimeMs === st.mtimeMs) return hit.etag;
  const etag = `W/"${crypto.createHash('sha256').update(fs.readFileSync(file)).digest('base64url').slice(0, 22)}"`;
  contentTags.set(file, { size: st.size, mtimeMs: st.mtimeMs, etag });
  return etag;
}
function pickEncoding(req) {
  const ae = String(req.headers['accept-encoding'] || '');
  if (/\bbr\b/.test(ae)) return 'br';
  if (/\bgzip\b/.test(ae)) return 'gzip';
  return null;
}

function serveStatic(req, res, pathname) {
  let base = STATIC['/'];
  let rel = pathname;
  if (pathname.startsWith('/shared/')) {
    base = STATIC['/shared/'];
    rel = pathname.slice('/shared'.length);
  }
  if (rel === '/' || rel === '') rel = '/index.html';
  // A malformed escape ("/%") threw out of the request handler and took the whole server down; a
  // NUL byte made fs.stat throw synchronously. Both are the visitor's mistake: 400.
  let decoded;
  try {
    decoded = decodeURIComponent(rel);
  } catch {
    return send(res, 400, 'Bad request');
  }
  if (decoded.includes('\0')) return send(res, 400, 'Bad request');
  const file = path.normalize(path.join(base, decoded));
  // With the separator: "public-old/" also starts with "public".
  if (file !== base && !file.startsWith(base.endsWith(path.sep) ? base : base + path.sep)) return send(res, 403, 'Forbidden');
  fs.stat(file, (err, st) => {
    if (err || !st.isFile()) {
      // SPA fallback for hash-less deep links. Not for dot paths: the app has no /.env or /.git,
      // and answering them with the page made scanners report both as exposed (7 Oct review).
      if (!path.extname(rel) && !/(^|\/)\./.test(decoded)) return serveStatic(req, res, '/');
      return send(res, 404, 'Not found');
    }
    // 'no-cache' means "check with me first", which only saves anything with a validator: without
    // one every visit re-downloaded every script, font and stylesheet in full (launch review).
    let etag;
    try {
      etag = contentTag(file, st);
    } catch {
      return send(res, 500, 'Could not read file');
    }
    const canCompress = COMPRESSIBLE.has(path.extname(file)) && st.size > 1024;
    const headers = { 'content-type': MIME[path.extname(file)] || 'application/octet-stream', 'cache-control': 'no-cache', etag, 'last-modified': st.mtime.toUTCString(), ...(canCompress ? { vary: 'accept-encoding' } : {}), ...SECURITY_HEADERS };
    if (String(req.headers['if-none-match'] || '').split(/\s*,\s*/).includes(etag)) {
      res.writeHead(304, headers);
      return res.end();
    }
    const enc = canCompress ? pickEncoding(req) : null;
    if (enc) {
      let body;
      try {
        body = compressed(file, etag, enc);
      } catch {
        return send(res, 500, 'Could not read file');
      }
      res.writeHead(200, { ...headers, 'content-encoding': enc, 'content-length': body.length });
      return res.end(req.method === 'HEAD' ? undefined : body);
    }
    res.writeHead(200, { ...headers, 'content-length': st.size });
    if (req.method === 'HEAD') return res.end();
    fs.createReadStream(file).pipe(res);
  });
}

/** Build the request context, and fold the fresh-request budget into it. */
function ctxFor(req, url, body = null) {
  const ctx = contextFrom(url, body, req.headers);
  if (ctx.fresh && !allowFresh(req)) ctx.fresh = false; // over budget: serve the cache, spare the retailer
  // Asked by searchStore before any lookup that would reach a retailer (see src/guard.js admitCold).
  // Not enumerable, so it never lands in a cache key or a response.
  // A check, not a charge: http.js charges each request that actually leaves (requestScope below).
  Object.defineProperty(ctx, 'admitCold', { value: (hosts) => canAdmit(req, hosts, Date.now(), hostBacklog), enumerable: false });
  return ctx;
}

async function resolveLocation(storeId, ctx, fresh = false) {
  const src = search.sourceFor(storeId, ctx);
  const zip = storeZip(ctx, storeId);
  if (!src || !zip) return null;
  switch (src.type) {
    case 'instacart': {
      const s = await instacart.resolveShop({ ...src, storeId }, zip, { fresh });
      if (!s || s.none) return { none: true };
      // A canonical shop is Instacart's chain-wide storefront, not a store near this ZIP. Showing
      // its address and distance would tell the shopper their nearest Sam's Club is 1,400 miles
      // away, which is worse than saying nothing.
      if (s.canonical) return { canonical: true, name: s.name, priceNote: 'Chain-wide listing — no store near you on Instacart' };
      return { name: s.label || s.name, address: s.address, distance: s.distance, serviceType: s.serviceType, priceNote: s.serviceType === 'instore' ? 'In-store shelf prices' : s.priceNote };
    }
    case 'wholefoods': {
      const s = await wholefoods.resolveStore(zip, { fresh });
      return s.none ? { none: true } : { name: s.name, address: s.address, distance: s.distance, priceNote: 'Store shelf prices' };
    }
    case 'traderjoes': {
      const s = await traderjoes.resolveStore(zip, { fresh });
      return s.none ? { none: true } : { name: s.name, address: s.address, distance: s.distance, priceNote: 'Posted prices' };
    }
    case 'kroger': {
      const s = await kroger.resolveStore(ctx, zip, src.chain, { fresh });
      return s.none ? { none: true } : { name: s.name, address: s.address, distance: s.distance, priceNote: 'Exact store prices (Kroger API)' };
    }
    default:
      return null;
  }
}

// ---------------- routes ----------------
const routes = [];
const route = (method, pattern, handler) => {
  const keys = [];
  const re = new RegExp('^' + pattern.replace(/:(\w+)/g, (_, k) => (keys.push(k), '([^/]+)')) + '$');
  routes.push({ method, re, keys, handler });
};

/**
 * Server health and catalog metadata. It used to return the one global settings row, which is
 * exactly the thing that made this app single-user; now it returns nothing about anybody. The
 * browser boots from its own localStorage and uses this only to know what the server can do.
 */
route('GET', '/api/state', async () => ({
  version: 2,
  app: 'cartworth',
  stateless: true,
  startedAt: STARTED_AT,
  uptimeMs: Date.now() - STARTED_AT,
  catalog: {
    storeCount: STORES.length,
    coreStoreIds: CORE_STORE_IDS,
    stores: STORES.map((s) => ({
      id: s.id, name: s.name, short: s.short, slot: slotFor(s.id), note: s.note || null,
      priceSource: s.price?.type || null,
      canUseKroger: s.alt?.type === 'kroger',
      hasAds: !!(s.ads && s.ads.length),
      states: s.states || null,
    })),
  },
  defaults: DEFAULTS,
  limits: LIMITS,
  counts: history.historyCounts(),
  health: search.getHealth(),
}));

// `ok` is a claim, so it has to be computed. It was hard-coded true, which meant an instance that
// had failed over to the in-memory database — no history, no cache, nothing surviving a restart —
// reported healthy and stayed in the load balancer's rotation serving degraded results.
//
// `softWrites` is the other half. A write that fails is swallowed on purpose (a visitor's search
// should not 500 because the history write lost a race), so a disk filling up is otherwise
// completely silent: every search still succeeds and nothing is recorded. The counter self-clears
// after a quiet minute, so a non-zero value means failures are happening NOW.
/**
 * The operator's view: database path and last write error, per-host traffic, guard and Kroger
 * usage. Only for a request from this machine or one carrying BASKET_HEALTH_TOKEN; everyone else
 * gets up/down (the security review: the database path and error text were public).
 */
function operator(req) {
  const token = process.env.BASKET_HEALTH_TOKEN;
  if (token && req.headers['x-health-token'] === token) return true;
  const a = String(req.socket?.remoteAddress || '');
  const local = a === '127.0.0.1' || a === '::1' || a === '::ffff:127.0.0.1';
  return local && !req.headers['x-forwarded-for'] && !req.headers['cf-connecting-ip'];
}

route('GET', '/api/health', async (req) => (!operator(req) ? { ok: !dbStatus.degraded && softWriteFailures.count === 0 } : {
  ok: !dbStatus.degraded && softWriteFailures.count === 0,
  uptimeMs: Date.now() - STARTED_AT,
  db: { degraded: dbStatus.degraded, reason: dbStatus.reason, path: dbStatus.path },
  softWrites: { count: softWriteFailures.count, last: softWriteFailures.last },
  stores: search.getHealth(),
  http: httpStats,
  guard: guardStats(),
  kroger: kroger.krogerUsage(),
}));

route('GET', '/api/directory', async (req, url) => {
  const ctx = ctxFor(req, url);
  const zip = requireZip(ctx);
  // `dir.maxMiles` comes back from the build, so the radius in the response is the one that was
  // actually applied to the distances — never the one that was asked for.
  const dir = await directory(zip, { maxMiles: snapRadius(ctx.maxMiles), fresh: ctx.fresh });
  return { ...dir, radiusOptions: RADIUS_MILES, suggested: defaultStoreIds(dir) };
});

route('GET', '/api/locations', async (req, url) => {
  const ctx = ctxFor(req, url);
  requireZip(ctx);
  await kroger.ensureValidated(ctx);
  const out = {};
  await Promise.all(ctx.stores.map(async (id) => {
    try {
      out[id] = await resolveLocation(id, ctx, ctx.fresh);
    } catch (err) {
      // Generic: the underlying message can carry a retailer's reply or a network address.
      out[id] = { error: err.busy ? 'Cartworth is busy; try again in a minute.' : 'Could not look up this store right now.' };
    }
  }));
  return out;
});

route('GET', '/api/search', async (req, url, res) => {
  const ctx = ctxFor(req, url);
  const q = queryFrom(url);
  requireZip(ctx);
  await kroger.ensureValidated(ctx);
  const ids = ctx.stores.filter((id) => STORE_BY_ID[id]);

  res.writeHead(200, { 'content-type': 'text/event-stream; charset=utf-8', 'cache-control': 'no-store', connection: 'keep-alive', 'x-accel-buffering': 'no' });
  let closed = false;
  req.on('close', () => {
    closed = true;
  });
  // A write after the stream ended raised an 'error' on res that nothing listened for, and that
  // ended the process for every visitor (QA review, 28 Dec 2026). Never write after the end, and
  // log rather than crash if the socket fails some other way.
  res.on('error', (err) => console.error('[GET /api/search] response', err?.code || err));
  const emit = (event, data) => {
    if (!closed && !res.writableEnded) res.write(`event: ${event}\ndata: ${JSON.stringify(data)}\n\n`);
  };
  const t0 = Date.now();
  emit('start', { query: q, stores: ids, zip: ctx.zip });
  const tasks = ids.map(async (id) => {
    // Each store answers on its own: one store's exception must not end the stream for the others.
    try {
      if (!search.sourceFor(id, ctx)) {
        emit('store', { storeId: id, status: 'unsupported', items: [], message: STORE_BY_ID[id].note || 'No price lookup for this store' });
        return;
      }
      const r = await search.searchStore(id, q, ctx, { fresh: ctx.fresh });
      if (r.items?.length) r.items = search.withHistory(r.items, { record: !r.stale });
      emit('store', r);
    } catch (err) {
      console.error(`[GET /api/search] ${id}`, err);
      emit('store', { storeId: id, status: 'error', items: [], error: 'Could not check this store just now.' });
    }
  });
  // Not err.message: it names the upstream URL and, on a network error, the address it failed on.
  const ads = search.searchAds(q, ctx).then((d) => emit('ads', { deals: d })).catch((err) => emit('ads', { deals: [], error: err.busy ? 'Cartworth is busy; weekly ads were not checked just now.' : 'Could not check the weekly ads right now.' }));
  await Promise.all([...tasks, ads]);
  emit('done', { ms: Date.now() - t0 });
  res.end();
  return undefined;
});

route('GET', '/api/deals', async (req, url) => {
  const ctx = ctxFor(req, url);
  requireZip(ctx);
  const week = url.searchParams.get('week') === 'next' ? 'next' : 'current';
  return deals.getDeals(ctx, { week, fresh: ctx.fresh });
});

route('GET', '/api/deals/progress', async (req, url) => {
  ctxFor(req, url); // validates zip/stores if sent; the answer itself is about flyers, not people
  const ids = (url.searchParams.get('flyers') || '').split(',').map(Number).filter(Boolean).slice(0, 40);
  return deals.enrichmentProgress(ids);
});

route('GET', '/api/deals/item/:id', async (req, url, res, p) => {
  const id = Number(p.id);
  // Flipp item ids are positive integers; -5, 1.5 and Infinity used to reach Flipp as real requests.
  if (!Number.isSafeInteger(id) || id <= 0) throw Object.assign(new Error('Bad item id'), { status: 400 });
  return { detail: await flipp.itemDetail(id) };
});

// Price history is keyed by product, not by person: an impersonal record of what something cost,
// built from every search anyone runs and served back to everyone.
// `?location=` scopes the series to one physical store, which is what the modal's heading already
// claims ("Price history at Jewel-Osco"). Three distinct states, and the difference matters:
//   absent        → undefined → un-scoped. productHistory refuses to mix stores, so a product sold
//                   at 2+ locations comes back with an EMPTY series and `mixed: true`. That was the
//                   only thing the browser ever sent, so every multi-store product's chart was dead.
//   present/empty → null → the chain-wide series, which is where a `national` price is filed.
//                   A national-basis product has no location, and null is its location, not "any".
//   present       → that store's series.
route('GET', '/api/history/:key', async (req, url, res, p) => {
  const raw = url.searchParams.get('location');
  const locationId = raw === null ? undefined : raw === '' ? null : raw;
  let key;
  try {
    key = decodeURIComponent(p.key);
  } catch {
    throw Object.assign(new Error('Bad product key'), { status: 400 });
  }
  return history.productHistory(key, locationId);
});

/**
 * Re-price one watched item. The watchlist lives in the browser; this checks a single spec and
 * hands back the result plus one history point per store for the browser to keep.
 */
route('POST', '/api/watch/check', async (req, url) => {
  const body = await readBody(req);
  const ctx = ctxFor(req, url, body);
  requireZip(ctx);
  await kroger.ensureValidated(ctx);
  return watch.checkWatch(body, ctx, { fresh: ctx.fresh });
});

/** Plan a trip from the list in the request body. The list itself is never stored here. */
route('POST', '/api/list/optimize', async (req, url) => {
  const body = await readBody(req);
  const ctx = ctxFor(req, url, body);
  requireZip(ctx);
  await kroger.ensureValidated(ctx);
  return list.optimize(body.items, ctx, { fresh: ctx.fresh });
});

/** Check a visitor's Kroger keys. They arrive in headers and are used for this request only. */
route('POST', '/api/kroger/test', async (req, url) => {
  const body = await readBody(req);
  const ctx = ctxFor(req, url, body);
  const zip = requireZip(ctx);
  // Tests a visitor's OWN keys. Without this check a bare request tested the server's keys, minting
  // a fresh token on the owner's credentials every time (the security review).
  if (!kroger.hasKeys(ctx) || ctx.kroger.server) throw Object.assign(new Error('Send both the client ID and secret'), { status: 400 });
  return kroger.testKeys(ctx, zip);
});

// ---------------- server ----------------
/**
 * Same-origin only. Hosted, "this app's own pages" means the origin the page was served from;
 * localhost stays allowed so `npm start` and dev tooling keep working. Set BASKET_ALLOWED_ORIGINS
 * to a comma-separated list to permit others.
 */
const EXTRA_ORIGINS = String(process.env.BASKET_ALLOWED_ORIGINS || '').split(',').map((s) => s.trim()).filter(Boolean);
function originAllowed(req) {
  const origin = req.headers.origin;
  if (!origin) return true; // curl, same-origin GETs, EventSource on some engines
  if (EXTRA_ORIGINS.includes(origin)) return true;
  if (/^https?:\/\/(localhost|127\.0\.0\.1|\[::1\])(:\d+)?$/.test(origin)) return true;
  try {
    return new URL(origin).host === req.headers.host;
  } catch {
    return false;
  }
}

const server = http.createServer(async (req, res) => {
  try {
    await handle(req, res);
  } catch (err) {
    // Last line of defence: nothing a visitor sends may end the process for everybody.
    console.error(`[${req.method} ${String(req.url).slice(0, 200)}]`, err);
    if (!res.headersSent) send(res, 400, { error: 'Bad request' });
    else res.end();
  }
});
// A request body is at most 1 MB of JSON, so 30 s to send a whole request is plenty; Node's default
// let a client trickling one byte every few seconds hold a socket for 5 minutes. Both limits cover
// receiving the request only, never the long streamed answer to a search.
server.requestTimeout = 30_000;
server.headersTimeout = 15_000;

async function handle(req, res) {
  // A fixed base: a Host header of "a b" made new URL() throw and crashed the server.
  const url = new URL(req.url, 'http://localhost');
  const pathname = url.pathname;
  if (!pathname.startsWith('/api/')) {
    if (req.method !== 'GET' && req.method !== 'HEAD') return send(res, 405, 'Method not allowed');
    return serveStatic(req, res, pathname);
  }
  if (!originAllowed(req)) return send(res, 403, { error: 'Cross-origin requests are not allowed' });
  // DNS rebinding: a page on evil.example whose name re-resolves to 127.0.0.1 is "same origin" by
  // the Host header it sends. A server listening only on this machine answers only local names.
  if (LOOPBACK_ONLY && !/^(localhost|127\.0\.0\.1|\[::1\])(:\d+)?$/i.test(String(req.headers.host || ''))) {
    return send(res, 403, { error: 'Unknown host' });
  }
  const budget = takeRequest(req);
  if (!budget.ok) return send(res, 429, { error: 'Too many requests — give it a moment.' }, { 'retry-after': String(budget.retryAfter) });

  for (const r of routes) {
    if (r.method !== req.method) continue;
    const m = pathname.match(r.re);
    if (!m) continue;
    const params = Object.fromEntries(r.keys.map((k, i) => [k, m[i + 1]]));
    try {
      // Every retailer request this route causes is counted against this visitor (src/http.js).
      const scope = { visitor: clientKey(req), admit: (host) => admitCold(req, [host], Date.now(), hostBacklog) };
      const out = await requestScope.run(scope, () => r.handler(req, url, res, params));
      if (out !== undefined && !res.headersSent) send(res, 200, out);
    } catch (err) {
      const status = err.status || 500;
      // A malformed request is one visitor's problem, not a server fault: log only real faults,
      // and never log the request's headers (they may carry that visitor's Kroger secret).
      if (status >= 500) console.error(`[${req.method} ${pathname}]`, err);
      // A 4xx message is written for the visitor, and so is a 5xx marked expose (the weekly-ads and
      // Kroger key-test messages); any other fault's message is ours (a TypeError, or an upstream
      // error naming the retailer URL and the address it failed on) and stays in the log.
      const shown = (status < 500 || err.expose) && err.message;
      if (!res.headersSent) send(res, status, { error: shown ? err.message : (err.busy ? 'Cartworth is busy; try again in a minute.' : 'Something went wrong') });
      else res.end();
    }
    return;
  }
  send(res, 404, { error: 'No such endpoint' });
}

process.on('unhandledRejection', (err) => console.error('[unhandledRejection]', err));

server.on('error', (err) => {
  if (err.code === 'EADDRINUSE') {
    console.error(`\nPort ${PORT} is already in use. Is Cartworth already running? Try: PORT=4748 npm start\n`);
    process.exit(1);
  }
  throw err;
});

// Listen only when this file was started directly (`npm start`). Imported — by a test that wants
// to exercise one of the pure helpers above — it defines the routes and binds nothing.
const RUN_DIRECTLY = !!process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url);

// Retention that actually runs.
//
// Every window, index and compaction query in src/db.js was written against a measured 5.2 GB/yr
// of growth — and none of it had any effect, because nothing ever called it. The only automatic
// deletion in the whole server was the single cachePurge() below, on the boot path, so an instance
// that stays up for a month never purged anything at all.
//
// Two intervals, both deliberately modest, because node:sqlite is synchronous and every one of
// these runs on the event loop with nobody else's request able to move:
//   - the cache is the fastest-growing table (~27.5 KB a row) and its purge is a plain range
//     delete on cache_expires, so it can run often.
//   - the full sweep skips VACUUM. Ageing out and compacting are bounded per statement (worst
//     measured 300 ms against a 5,000 ms busy_timeout); VACUUM rebuilds the entire file behind a
//     write lock and belongs in the weekly cron, not in a live server.
//
// scripts/db-maintenance.js is still the one to schedule for the vacuum:
//   17 4 * * 0  cd /srv/cartworth && node scripts/db-maintenance.js --json >> /var/log/cartworth-db.log
const CACHE_PURGE_EVERY_MS = 6 * 60 * 60 * 1000;
const SWEEP_EVERY_MS = 24 * 60 * 60 * 1000;

function scheduleMaintenance() {
  setInterval(() => {
    const n = purgeCaches();
    if (n) console.log(`[db] purged ${n} stale cache row${n === 1 ? '' : 's'}`);
  }, CACHE_PURGE_EVERY_MS).unref();

  setInterval(() => {
    const r = maintain({ vacuumFile: false });
    const { observations, compacted, products, cache, flippDetails } = r.removed;
    console.log(
      `[db] swept: ${observations} aged out, ${compacted} compacted, ${products} products, ${cache} cache, ${flippDetails} flipp — ${r.after.bytes} bytes on disk`,
    );
  }, SWEEP_EVERY_MS).unref();
}

if (RUN_DIRECTLY) server.listen(PORT, HOST, () => {
  purgeCaches();
  scheduleMaintenance();
  console.log(`\n  🧺 Cartworth is running at http://localhost:${PORT}\n`);
  console.log(`  Stateless: every visitor's ZIP, stores, list and watchlist stay in their own browser.`);
  console.log(`  Shared data (cache + price history): ${DB_PATH}\n`);
  if (process.env.BASKET_PURGE_LEGACY === '1') {
    purgeLegacy();
    console.log('  Removed the legacy single-user tables and settings row from this database.\n');
  } else {
    const legacy = legacyReport();
    if (legacy.any) {
      const bits = [...legacy.tables, legacy.settingsRow ? 'the saved settings row (which held your Kroger client secret)' : null].filter(Boolean);
      console.warn(`  ⚠ This database still contains single-user data: ${bits.join(', ')}.`);
      console.warn('    Nothing reads it any more. Do not deploy this file. Run once with BASKET_PURGE_LEGACY=1 to delete it.\n');
    }
  }
});

// Graceful stop. A deploy or restart sends SIGTERM; closing and exiting at once cut off every
// search in progress (they stream for up to a minute). Stop accepting, let what is running finish
// for up to BASKET_SHUTDOWN_GRACE_MS, then close. A second signal stops at once.
const SHUTDOWN_GRACE_MS = +process.env.BASKET_SHUTDOWN_GRACE_MS || 10_000;
let stopping = false;
function stop(code = 0) {
  try {
    db.close();
  } catch {}
  process.exit(code);
}
for (const sig of RUN_DIRECTLY ? ['SIGINT', 'SIGTERM'] : []) {
  process.on(sig, () => {
    if (stopping) return stop(0);
    stopping = true;
    console.log(`[${sig}] finishing requests in progress (up to ${Math.round(SHUTDOWN_GRACE_MS / 1000)}s)…`);
    server.close(() => stop(0));
    server.closeIdleConnections();
    setTimeout(() => {
      server.closeAllConnections();
      stop(0);
    }, SHUTDOWN_GRACE_MS).unref();
  });
}
