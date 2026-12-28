// Preload that makes every outbound network call fail, so a local run of the server can never reach a
// retailer, Instacart or Flipp from this Mac. Listening for local requests still works.
//   BASKET_DATA_DIR=<scratch>/data PORT=<port> node --import ./ops/coverage/no-net.mjs server.js
// (src/http.js has BASKET_OFFLINE=1 too; this also stops fetch and sockets that bypass it.)
import http from 'node:http';
import https from 'node:https';
import net from 'node:net';
import tls from 'node:tls';
import dns from 'node:dns';
import { syncBuiltinESMExports } from 'node:module';

const refuse = (what) => () => { throw new Error(`network disabled by no-net.mjs (${what})`); };
globalThis.fetch = async (input) => { throw new Error(`network disabled by no-net.mjs (fetch ${String(input?.url || input).slice(0, 80)})`); };
http.request = refuse('http.request');
http.get = refuse('http.get');
https.request = refuse('https.request');
https.get = refuse('https.get');
net.connect = refuse('net.connect');
net.createConnection = refuse('net.createConnection');
tls.connect = refuse('tls.connect');
// listen() resolves its own address through dns.lookup: local names pass, every other name is refused.
const lookup = dns.lookup;
const LOCAL = new Set(['127.0.0.1', 'localhost', '::1', '0.0.0.0', '::']);
dns.lookup = (host, opts, cb) => (LOCAL.has(String(host)) ? lookup(host, opts, cb) : (typeof opts === 'function' ? opts : cb)(new Error(`dns disabled by no-net.mjs (${host})`)));
syncBuiltinESMExports();
console.error('[no-net] outbound network disabled for this process');
