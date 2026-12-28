#!/usr/bin/env node
// Tiny static file server for the web UI (Web Workers don't run from file:// URLs).
// Serves only web/ and engine/, on localhost only.
'use strict';
const http = require('http');
const fs = require('fs');
const path = require('path');

const ROOT = __dirname;
const PORT = Number(process.env.PORT) || 5177;
const ALLOWED = ['web', 'engine'].map(d => path.join(ROOT, d) + path.sep);
const TYPES = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8', '.json': 'application/json; charset=utf-8', '.svg': 'image/svg+xml' };

if (!fs.existsSync(path.join(ROOT, 'engine', 'generated', 'analyzer.js'))) {
  console.log('Note: engine not built yet. Run "npm run setup" first, then reload the page.');
}

http.createServer((req, res) => {
  let p;
  try { p = decodeURIComponent(new URL(req.url, 'http://localhost').pathname); } catch (e) { res.writeHead(400); return res.end('Bad request'); }
  if (p === '/' || p === '/web') { res.writeHead(302, { Location: '/web/' }); return res.end(); }
  if (p.endsWith('/')) p += 'index.html';
  const file = path.normalize(path.join(ROOT, p));
  if (!ALLOWED.some(dir => file.startsWith(dir))) { res.writeHead(404); return res.end('Not found'); }
  fs.readFile(file, (err, data) => {
    if (err) { res.writeHead(404); return res.end('Not found'); }
    res.writeHead(200, { 'Content-Type': TYPES[path.extname(file)] || 'application/octet-stream', 'Cache-Control': 'no-cache' });
    res.end(data);
  });
}).listen(PORT, '127.0.0.1', () => {
  console.log(`Balatro Seed Finder running at  http://localhost:${PORT}/  (Ctrl+C to stop)`);
});
