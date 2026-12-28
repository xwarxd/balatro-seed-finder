// Engine host for the Android app. Runs inside a hidden WebView and talks to the Flutter UI through
// the `Bridge` JavaScript channel (JS -> Dart) and `host.*` calls (Dart -> JS).
//
// Messages sent to Dart (all JSON):
//   ready    { info }                         engine loaded; catalog for the UI
//   fatal    { message }                      engine could not load
//   reply    { reqId, data | error }          answer to compile / describe
//   started  { searchId, threads, ... }       search is running
//   progress { searchId, p }                  throttled progress
//   match    { searchId, m }                  a passing seed (may later be trimmed in ordered modes)
//   done     { searchId, results, stats, progress, errors }
//   log      { level, message }
(function () {
  'use strict';
  function send(msg) {
    try { Bridge.postMessage(JSON.stringify(msg)); } catch (e) { /* bridge missing (desktop browser) */ }
  }
  self.addEventListener('error', function (e) {
    send({ type: 'log', level: 'error', message: String(e.message) + ' (' + e.filename + ':' + e.lineno + ')' });
  });

  var E = self.BalatroEngine, F = self.SeedFinder, C = self.SearchCoordinator;
  if (!E || !F || !C) {
    send({ type: 'fatal', message: 'The search engine files are missing from this build of the app.' });
    return;
  }

  var CPU = Math.max(1, navigator.hardwareConcurrency || 4);
  var current = null;
  var errMsg = function (e) { return String((e && e.message) || e); };

  function catalogInfo() {
    var cat = F.catalog(E);
    var rarity = {};
    E.data.jokers.forEach(function (j) { rarity[F.key(j.name)] = j.rarity; });
    var gates = {};
    Object.keys(F.GATES).forEach(function (k) { gates[k] = F.GATES[k].label; });
    return {
      builtAt: E.builtAt, fastRng: !!E.fastRng, hasGatedVariant: !!E.hasGatedVariant, cpu: CPU,
      items: cat.items.map(function (it) {
        return { name: it.name, kind: it.kind, group: it.group, effect: it.effect || '', gated: !!it.gated, rarity: rarity[F.key(it.name)] || null };
      }),
      bosses: E.data.bosses.map(function (b) {
        return { name: b.name, effect: b.effect || '', showdown: !!b.showdown, minAnte: b.minAnte || 1 };
      }),
      gates: gates,
      hasDeckSupport: !!E.hasDeckSupport,
      decks: (F.DECKS || []).map(function (d) { return { name: d.name, effect: d.effect, changes: d.changes || null }; }),
      stakes: (F.STAKES || []).map(function (x) { return { name: x.name, effect: x.effect }; }),
      hands: (F.HANDS || []).slice(),
    };
  }

  self.host = {
    compile: function (reqId, query) {
      try {
        var cq = F.compile(query, E);
        send({ type: 'reply', reqId: reqId, data: { errors: cq.errors, minMatches: cq.minMatches, wants: cq.wants.length } });
      } catch (e) { send({ type: 'reply', reqId: reqId, error: errMsg(e) }); }
    },

    search: function (searchId, query, threads) {
      if (current) { var old = current; current = null; try { old.coord.stop(); } catch (e) { /* ignore */ } }
      var cq;
      try { cq = F.compile(query, E); } catch (e) { return send({ type: 'done', searchId: searchId, results: [], stats: null, errors: [errMsg(e)] }); }
      if (cq.errors.length) return send({ type: 'done', searchId: searchId, results: [], stats: null, errors: cq.errors });

      var n = Math.max(1, Math.min(32, Math.floor(threads) || Math.max(1, CPU - 1)));
      var workers = [];
      try {
        for (var i = 0; i < n; i++) {
          (function () {
            var w = new Worker('worker.js');
            var ad = { post: function (m) { w.postMessage(m); }, terminate: function () { w.terminate(); }, onMessage: null };
            w.onmessage = function (e) { if (ad.onMessage) ad.onMessage(e.data); };
            w.onerror = function (e) {
              if (e && e.preventDefault) e.preventDefault();
              if (ad.onMessage) ad.onMessage({ type: 'error', errors: [(e && e.message) || 'A search worker failed to start'] });
            };
            workers.push(ad);
          })();
        }
      } catch (e) {
        workers.forEach(function (w) { try { w.terminate(); } catch (x) { /* ignore */ } });
        return send({ type: 'done', searchId: searchId, results: [], stats: null, errors: ['Could not start the search workers: ' + errMsg(e)] });
      }

      var run = { id: searchId, last: null, lastSent: 0, errors: null };
      run.coord = C.createCoordinator({
        workers: workers, query: query, batchSize: 50,
        onProgress: function (p) {
          run.last = p;
          var now = Date.now();
          if (now - run.lastSent >= 250) { run.lastSent = now; send({ type: 'progress', searchId: searchId, p: p }); }
        },
        onMatch: function (m) { send({ type: 'match', searchId: searchId, m: m }); },
        onError: function (errs) { run.errors = errs; },
        onDone: function (results, stats) {
          if (current === run) current = null;
          send({ type: 'done', searchId: searchId, results: results, stats: stats, progress: run.last, errors: run.errors, threads: n });
        },
      });
      current = run;
      send({ type: 'started', searchId: searchId, threads: n, wants: cq.wants.length, minMatches: cq.minMatches, labels: cq.wants.map(function (w) { return w.label; }) });
      run.coord.start();
    },

    stop: function (searchId) {
      if (current && (searchId == null || current.id === searchId)) current.coord.stop();
    },

    // Full breakdown of one seed. Falls back to "no wants" when the query can't be compiled,
    // so Inspect always works.
    describe: function (reqId, seed, query, antes) {
      try {
        var s = E.normalizeSeed(String(seed == null ? '' : seed));
        if (!s) throw new Error('Enter a seed: letters and numbers, up to 8 characters.');
        var q = query || {};
        var cq = F.compile(q, E), usedWants = true;
        if (cq.errors.length) {
          cq = F.compile(Object.assign({}, q, { wants: [], avoidBosses: [] }), E);
          usedWants = false;
        }
        var d = F.describe(s, cq, E, { antes: antes || 0 });
        d.settings = {
          rerolls: cq.q.rerolls, shopSlots: cq.q.shopSlots, gated: cq.q.gated, maxAnte: cq.q.maxAnte,
          deck: cq.q.deck, stake: cq.q.stake, telescopeHand: cq.q.deck === 'Nebula Deck' ? cq.q.telescopeHand : null,
          antes: d.antes.length, usedWants: usedWants, wants: cq.wants.map(function (w) { return w.label; }),
        };
        d.gates = Object.keys(d.gates).map(function (k) { return { key: k, label: F.GATES[k].label, how: d.gates[k].how }; });
        send({ type: 'reply', reqId: reqId, data: d });
      } catch (e) { send({ type: 'reply', reqId: reqId, error: errMsg(e) }); }
    },
  };

  send({ type: 'ready', info: catalogInfo() });
})();
