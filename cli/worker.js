// Node worker_threads worker: evaluates seed batches for cli/search.js.
'use strict';
const { parentPort } = require('worker_threads');
const path = require('path');
const E = require(path.join(__dirname, '..', 'engine', 'generated', 'analyzer.js'));
const SeedFinder = require(path.join(__dirname, '..', 'engine', 'finder.js'));
const handle = SeedFinder.createWorkerHandler(E);
parentPort.on('message', msg => {
  try { parentPort.postMessage(handle(msg)); }
  catch (e) { parentPort.postMessage({ type: 'error', errors: [e.stack || String(e)] }); }
});
