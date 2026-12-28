// Coordinator: hands seed ranges to a pool of workers and collects matches.
// Environment-agnostic: each worker is an adapter { post(msg), onMessage: fn, terminate() }.
// In numeric / list mode it guarantees the reported matches are the FIRST ones in seed order,
// even though workers finish out of order.
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.SearchCoordinator = factory();
})(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  function createCoordinator(opts) {
    const { workers, query, onProgress, onMatch, onDone, onError } = opts;
    const batch = opts.batchSize || 100;
    const mode = (query.seeds && query.seeds.mode) || 'numeric';
    const ordered = mode !== 'random';
    const maxResults = Math.max(1, Number(query.maxResults) || 20);
    const list = mode === 'list' ? (query.seeds.list || []).map(s => String(s).trim()).filter(Boolean) : null;
    const startIdx = mode === 'numeric' ? Math.max(1, Math.floor(Number(query.seeds.start) || 1)) : 0;
    const total = mode === 'list' ? list.length : Math.max(1, Math.floor(Number(query.seeds.count) || 1));
    let limit = startIdx + total;   // exclusive end of the range we still care about (ordered modes)
    let next = startIdx;            // next index to hand out
    let randomLeft = total;
    let jobId = 0, inflight = 0, checked = 0, skipped = 0, stopped = false, finished = false;
    const skippedSeeds = [];      // a few unreadable seeds (list mode), for the UI
    const results = [];
    const doneRanges = new Map();
    let frontier = startIdx;        // every index below this has been checked (ordered modes)
    const t0 = Date.now();

    function progress() {
      const secs = (Date.now() - t0) / 1000;
      onProgress && onProgress({
        checked, skipped, found: results.length, secs, rate: secs > 0 ? checked / secs : 0,
        total, frontier: ordered ? frontier : null, startIdx, mode,
      });
    }

    function finish(reason) {
      if (finished) return;
      finished = true;
      workers.forEach(w => { try { w.terminate(); } catch (e) { /* ignore */ } });
      let final = results.slice();
      if (ordered) final = final.filter(r => r.index < limit).sort((a, b) => a.index - b.index).slice(0, maxResults);
      else final = final.slice(0, maxResults);
      progress();
      onDone && onDone(final, { checked, skipped, skippedSeeds, secs: (Date.now() - t0) / 1000, reason, frontier: ordered ? frontier : null, total, startIdx, mode });
    }

    function dispatch(w) {
      if (stopped || finished) return maybeFinish();
      let msg = null;
      if (ordered) {
        if (next < limit) {
          const from = next, to = Math.min(next + batch, limit);
          next = to;
          msg = mode === 'numeric'
            ? { type: 'job', jobId: ++jobId, mode, from, to }
            : { type: 'job', jobId: ++jobId, mode, from, to, seeds: list.slice(from, to) };
        }
      } else if (randomLeft > 0 && results.length < maxResults) {
        const n = Math.min(batch, randomLeft);
        randomLeft -= n;
        msg = { type: 'job', jobId: ++jobId, mode, count: n };
      }
      if (!msg) return maybeFinish();
      inflight++;
      w.post(msg);
    }

    function maybeFinish() {
      if (inflight > 0 || finished) return;
      const more = ordered ? next < limit : (randomLeft > 0 && results.length < maxResults);
      if (stopped || !more) finish(stopped ? 'stopped' : 'complete');
    }

    workers.forEach(w => {
      w.onMessage = msg => {
        if (finished) return;
        if (msg.type === 'error') { onError && onError(msg.errors || [String(msg)]); stopped = true; inflight = 0; return finish('error'); }
        if (msg.type === 'ready') return dispatch(w);
        if (msg.type === 'done') {
          inflight--;
          checked += msg.checked;
          skipped += msg.skipped || 0;
          for (const s of (msg.skippedSeeds || [])) if (skippedSeeds.length < 20) skippedSeeds.push(s);
          if (ordered) {
            doneRanges.set(msg.from, msg.to);
            while (doneRanges.has(frontier)) { const t = doneRanges.get(frontier); doneRanges.delete(frontier); frontier = t; }
          }
          for (const m of msg.matches) {
            if (ordered && m.index >= limit) continue;
            results.push(m);
            onMatch && onMatch(m);
          }
          if (ordered && results.length >= maxResults) {
            results.sort((a, b) => a.index - b.index);
            limit = Math.min(limit, results[maxResults - 1].index + 1);
          }
          progress();
          dispatch(w);
        }
      };
    });

    return {
      start() { workers.forEach(w => w.post({ type: 'init', query })); },
      stop() { stopped = true; finish('stopped'); },
    };
  }

  return { createCoordinator };
});
