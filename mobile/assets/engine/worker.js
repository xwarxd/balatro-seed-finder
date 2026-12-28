// Web Worker for the Android app: evaluates batches of seeds.
importScripts('analyzer.js', 'finder.js');
var handle = SeedFinder.createWorkerHandler(BalatroEngine);
onmessage = function (e) {
  try { postMessage(handle(e.data)); }
  catch (err) { postMessage({ type: 'error', errors: [String((err && err.stack) || err)] }); }
};
