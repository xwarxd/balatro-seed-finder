// Browser Web Worker: evaluates seed batches for the web UI.
importScripts('../engine/generated/analyzer.js', '../engine/finder.js');
var handle = SeedFinder.createWorkerHandler(BalatroEngine);
onmessage = function (e) {
  try { postMessage(handle(e.data)); }
  catch (err) { postMessage({ type: 'error', errors: [String((err && err.stack) || err)] }); }
};
