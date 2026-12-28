// Balatro Seed Finder: web UI.
(function () {
  'use strict';
  const E = window.BalatroEngine, F = window.SeedFinder, Coord = window.SearchCoordinator;
  const $ = sel => document.querySelector(sel);

  function h(tag, attrs, ...kids) {
    const el = document.createElement(tag);
    if (attrs) for (const k of Object.keys(attrs)) {
      const v = attrs[k];
      if (v == null || v === false) continue;
      if (k === 'class') el.className = v;
      else if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
      else if (k === 'value') el.value = v;
      else if (k === 'checked') el.checked = !!v;
      else el.setAttribute(k, v === true ? '' : v);
    }
    for (const kid of kids.flat(Infinity)) if (kid != null && kid !== false) el.append(kid.nodeType ? kid : String(kid));
    return el;
  }

  if (!E || !F || !Coord) {
    $('#app').replaceChildren(h('div', { class: 'setup' },
      h('h2', null, 'Engine not built yet'),
      h('p', null, 'Open a terminal in the project folder and run:'),
      h('pre', null, 'npm run setup'),
      h('p', null, 'then reload this page.')));
    return;
  }

  $('#engine-info').textContent = `Engine built ${new Date(E.builtAt).toLocaleString()} from balatrohq.com${E.fastRng ? ' · fast RNG' : ''}`;

  const cat = F.catalog(E);
  const rarityOf = {};
  for (const j of E.data.jokers) rarityOf[F.key(j.name)] = j.rarity;
  const info = name => cat.byKey[F.key(name)];
  const LEGENDARIES = E.data.jokers.filter(j => j.rarity === 'legendary').map(j => j.name);
  const STORAGE = 'balatro-seed-finder:query:v1';
  const CPU = Math.max(1, (navigator.hardwareConcurrency || 4) - 1);

  const PRESETS = [
    { name: 'Madness in the very first shop', query: { wants: [{ any: ['Madness'], byAnte: 1, byShop: 1 }], maxAnte: 1 } },
    { name: 'DNA + Glass Joker + Blueprint/Brainstorm by ante 4 (2 of 3)', query: { wants: [{ any: ['DNA'] }, { any: ['Glass Joker'] }, { any: ['Blueprint', 'Brainstorm'] }], minMatches: 2, maxAnte: 4 } },
    { name: 'Any legendary by ante 2', query: { wants: [{ any: LEGENDARIES }], maxAnte: 2 } },
    { name: 'Negative Blueprint or Brainstorm by ante 4', query: { wants: [{ any: ['Blueprint', 'Brainstorm'], edition: 'Negative' }], maxAnte: 4 } },
    { name: 'Blueprint AND Brainstorm by ante 5', query: { wants: [{ any: ['Blueprint'] }, { any: ['Brainstorm'] }], maxAnte: 5 } },
    { name: 'Perkeo by ante 3, no Needle/Psychic through ante 4', query: { wants: [{ any: ['Perkeo'], byAnte: 3 }], maxAnte: 4, avoidBosses: ['The Needle', 'The Psychic'] } },
  ];

  // ---------- state ----------
  function blankWant() { return { any: [], edition: 'any', stickers: 'any', byAnte: null, byShop: null, required: false }; }
  const DECKS = F.DECKS || [{ name: 'Red Deck', effect: '', changes: null }];
  const STAKES = F.STAKES || [{ name: 'White Stake', effect: '' }];
  const stakeLevel = name => Math.max(1, STAKES.findIndex(x => x.name === name) + 1);
  function merge(s) {
    const d = F.defaults();
    const q = Object.assign({}, d, s || {});
    q.lookIn = Object.assign({}, d.lookIn, (s && s.lookIn) || {});
    q.seeds = Object.assign({}, d.seeds, (s && s.seeds) || {});
    q.wants = (q.wants || []).map(w => Object.assign(blankWant(), w, { any: (w.any || []).slice() }));
    q.threads = (s && s.threads) || 0;
    q.listText = (s && s.listText) || '';
    return q;
  }
  let state;
  try { const s = JSON.parse(localStorage.getItem(STORAGE)); state = s && Array.isArray(s.wants) ? merge(s) : null; } catch (e) { state = null; }
  if (!state) state = merge(PRESETS[1].query);
  if (!state.wants.length) state.wants.push(blankWant());
  const save = () => { try { localStorage.setItem(STORAGE, JSON.stringify(state)); } catch (e) { /* ignore */ } };

  let focusWant = null;
  let run = null;          // current/last search
  let selectedSeed = null;

  // ---------- small UI helpers ----------
  function kindClass(it) {
    if (!it) return 'k-tag';
    if (it.kind === 'joker' || it.kind === 'legendary') return 'k-' + (rarityOf[F.key(it.name)] || 'common');
    return 'k-' + it.kind;
  }
  function kindLabel(it) {
    if (it.kind === 'joker') return rarityOf[F.key(it.name)] || 'joker';
    return it.kind;
  }
  function select(value, options, onchange, attrs) {
    return h('select', Object.assign({ onchange: e => onchange(e.target.value) }, attrs || {}),
      options.map(([v, label]) => h('option', { value: v, selected: String(v) === String(value) }, label)));
  }
  function num(value, onchange, attrs) {
    return h('input', Object.assign({ type: 'number', value, onchange: e => onchange(e.target.value) }, attrs || {}));
  }
  const anteOptions = n => Array.from({ length: n }, (_, i) => [String(i + 1), String(i + 1)]);
  const fmtN = n => Number(n).toLocaleString();

  // ---------- query panel ----------
  function changed(rerender = true) { save(); if (rerender) renderQuery(); }

  function acInput(w, i) {
    const input = h('input', { class: 'ac-input', placeholder: w.any.length ? 'or…' : 'Type a joker, legendary, tarot, voucher, tag…', 'data-want': i });
    const list = h('div', { class: 'ac-list', hidden: true });
    let matches = [], active = 0;
    function draw() {
      list.replaceChildren(...matches.map((it, j) => h('div', {
        class: 'ac-item' + (j === active ? ' active' : ''),
        onmousedown: e => { e.preventDefault(); pick(it); },
      }, h('span', { class: 'badge ' + kindClass(it) }, kindLabel(it)), h('span', { class: 'ac-name' }, it.name, it.gated ? ' ⚿' : ''), h('span', { class: 'ac-effect' }, it.effect || it.group))));
      list.hidden = !matches.length;
    }
    function update() {
      const k = F.key(input.value);
      if (!k) { matches = []; list.hidden = true; return; }
      matches = cat.items
        .filter(it => F.key(it.name).includes(k) && !w.any.some(n => F.key(n) === F.key(it.name)))
        .sort((a, b) => (F.key(a.name).startsWith(k) ? 0 : 1) - (F.key(b.name).startsWith(k) ? 0 : 1) || a.name.localeCompare(b.name))
        .slice(0, 14);
      active = 0;
      draw();
    }
    function pick(it) { w.any.push(it.name); focusWant = i; changed(); }
    input.addEventListener('input', update);
    input.addEventListener('focus', update);
    input.addEventListener('keydown', e => {
      if (e.key === 'Backspace' && !input.value && w.any.length) { w.any.pop(); focusWant = i; changed(); return; }
      if (list.hidden) return;
      if (e.key === 'ArrowDown') { active = Math.min(active + 1, matches.length - 1); draw(); e.preventDefault(); }
      else if (e.key === 'ArrowUp') { active = Math.max(active - 1, 0); draw(); e.preventDefault(); }
      else if (e.key === 'Enter' || e.key === 'Tab') { if (matches[active]) { pick(matches[active]); e.preventDefault(); } }
      else if (e.key === 'Escape') { list.hidden = true; }
    });
    input.addEventListener('blur', () => setTimeout(() => { list.hidden = true; }, 120));
    return h('div', { class: 'ac' }, input, list);
  }

  function wantNotes(w) {
    const notes = [];
    const items = w.any.map(info).filter(Boolean);
    const gated = items.filter(it => it.gated);
    if (gated.length) {
      const g = gated.map(it => it.name).join(', ');
      notes.push(state.gated === 'realistic'
        ? `${g} only shows up once you own the matching card (e.g. a Glass card for Glass Joker). The finder only counts it after the seed offers a way to get one.`
        : state.gated === 'assume' ? `${g}: assuming you already own the matching card.` : `${g} will never be found with "Gated jokers: never".`);
    }
    if (items.some(it => it.kind === 'legendary')) notes.push('Legendaries come from The Soul (in Arcana or Spectral packs). Using it takes that pack\'s pick.');
    if (items.some(it => it.kind === 'tag') && !state.lookIn.tags) notes.push('Turn on "Skip tags" below to search for tags.');
    if (items.some(it => it.kind === 'voucher') && !state.lookIn.vouchers) notes.push('Turn on "Vouchers" below to search for vouchers.');
    if (items.some(it => it.kind === 'spectral' && it.name !== 'The Soul' && it.name !== 'Black Hole') && state.deck !== 'Ghost Deck') notes.push('Spectral cards only appear in Spectral packs, unless you play the Ghost Deck (then the shop sells them too).');
    if (w.stickers && w.stickers !== 'any' && stakeLevel(state.stake) < 4) notes.push('Stickers only appear from Black Stake up, so this filter changes nothing on ' + state.stake + '.');
    return notes.map(n => h('div', { class: 'want-note' }, n));
  }

  function wantCard(w, i) {
    const chips = [];
    w.any.forEach((n, k) => {
      if (k > 0) chips.push(h('span', { class: 'or' }, 'or'));
      const it = info(n);
      chips.push(h('span', { class: 'chip' },
        it ? h('span', { class: 'badge ' + kindClass(it) }, kindLabel(it)) : null, n,
        h('button', { title: 'Remove', onclick: () => { w.any.splice(k, 1); focusWant = i; changed(); } }, '✕')));
    });
    chips.push(acInput(w, i));
    return h('div', { class: 'want' },
      h('div', { class: 'want-head' },
        h('span', { class: 'want-num' }, `Want ${i + 1}`),
        w.any.length > 1 ? h('span', { class: 'muted small' }, '(any one of these)') : null,
        h('span', { class: 'spacer' }),
        h('button', { class: 'icon', title: 'Remove this want', onclick: () => { state.wants.splice(i, 1); if (!state.wants.length) state.wants.push(blankWant()); changed(); } }, '✕')),
      h('div', { class: 'chips' }, chips),
      h('div', { class: 'want-opts' },
        h('label', null, 'Edition', select(w.edition, [['any', 'any'], ['none', 'no edition'], ['edition', 'any edition'], ['Foil', 'Foil'], ['Holographic', 'Holographic'], ['Polychrome', 'Polychrome'], ['Negative', 'Negative']], v => { w.edition = v; changed(false); })),
        h('label', null, 'By ante', select(w.byAnte || '', [['', `default (${state.maxAnte})`], ...anteOptions(12)], v => { w.byAnte = v ? Number(v) : null; changed(false); })),
        h('label', null, 'Shop', select(w.byShop || '', [['', 'any'], ['1', '1'], ['2', '2'], ['3', '3']], v => { w.byShop = v ? Number(v) : null; changed(false); }, { title: 'Deadline within that ante: shop 1 is the first shop visit of the ante' })),
        stakeLevel(state.stake) >= 4 ? h('label', null, 'Stickers', select(w.stickers || 'any', [['any', 'any'], ['none', 'no stickers'], ['notPerishable', 'not Perishable']], v => { w.stickers = v; changed(false); }, { title: 'Eternal (Black Stake+), Perishable (Orange+), Rental (Gold)' })) : null,
        h('label', { class: 'chk', title: 'Must be found, even if "need at least" allows skipping some wants' }, h('input', { type: 'checkbox', checked: w.required, onchange: e => { w.required = e.target.checked; changed(false); } }), 'required')),
      wantNotes(w));
  }

  function bossPicker() {
    const chosen = state.avoidBosses || [];
    const opts = [['', '+ add a boss to avoid…'], ...E.data.bosses.filter(b => !chosen.includes(b.name)).map(b => [b.name, `${b.name}${b.showdown ? ' (ante 8)' : ''}: ${b.effect}`])];
    return h('div', { class: 'chips' },
      chosen.map((b, k) => h('span', { class: 'chip' }, b, h('button', { title: 'Remove', onclick: () => { chosen.splice(k, 1); changed(); } }, '✕'))),
      select('', opts, v => { if (v) { state.avoidBosses = chosen.concat([v]); changed(); } }, { style: 'max-width: 260px' }));
  }

  function renderQuery() {
    const nW = state.wants.length;
    const minOpts = Array.from({ length: nW }, (_, i) => [String(i + 1), String(i + 1)]);
    const s = state.seeds;
    const root = $('#query');
    const parts = [
      h('h2', null, 'What do you want?'),
      h('div', { class: 'row' },
        select('', [['', 'Load an example…'], ...PRESETS.map((p, i) => [String(i), p.name])], v => {
          if (v === '') return;
          const keep = { seeds: state.seeds, threads: state.threads, listText: state.listText, maxResults: state.maxResults };
          state = merge(Object.assign({}, PRESETS[Number(v)].query, keep));
          changed();
        }, { style: 'width:100%' })),
      state.wants.map(wantCard),
      h('button', { class: 'btn small', onclick: () => { state.wants.push(blankWant()); focusWant = state.wants.length - 1; changed(); } }, '+ Add want'),

      h('h2', null, 'Rules'),
      h('div', { class: 'row' }, h('span', { class: 'lbl' }, 'Need at least'),
        select(state.minMatches == null ? String(nW) : String(Math.min(state.minMatches, nW)), minOpts, v => { state.minMatches = Number(v) === nW ? null : Number(v); changed(false); }),
        h('span', { class: 'muted' }, `of ${nW} want${nW === 1 ? '' : 's'}`)),
      h('div', { class: 'row' }, h('span', { class: 'lbl' }, 'Within ante'),
        select(String(state.maxAnte), anteOptions(12), v => { state.maxAnte = Number(v); changed(); }),
        h('span', { class: 'muted small' }, 'default deadline for every want')),
      h('div', { class: 'row' }, h('span', { class: 'lbl' }, 'Rerolls per shop'),
        select(String(state.rerolls), [['0', '0 (no rerolls)'], ...[1, 2, 3, 4, 5, 6, 8, 10].map(n => [String(n), String(n)])], v => { state.rerolls = Number(v); changed(false); })),
      h('div', { class: 'row' }, h('span', { class: 'lbl' }, 'Shop card slots'),
        select(String(state.shopSlots), [['2', '2 (normal)'], ['3', '3 (Overstock)'], ['4', '4 (Overstock Plus)']], v => { state.shopSlots = Number(v); changed(false); })),
      h('div', { class: 'row' }, h('span', { class: 'lbl' }, 'Look in'),
        [['shop', 'Shop cards'], ['packs', 'Booster packs'], ['vouchers', 'Vouchers'], ['tags', 'Skip tags']].map(([k, label]) =>
          h('label', { class: 'chk' }, h('input', { type: 'checkbox', checked: state.lookIn[k], onchange: e => { state.lookIn[k] = e.target.checked; changed(); } }), label))),
      h('div', { class: 'row' }, h('span', { class: 'lbl' }, 'Deck'),
        select(state.deck || 'Red Deck', DECKS.map(d => [d.name, d.name + (d.changes ? ' *' : '')]), v => { state.deck = v; changed(); }, { title: 'Decks marked * change shops, packs, vouchers or tags' })),
      (() => { const d = DECKS.find(x => x.name === (state.deck || 'Red Deck')) || DECKS[0]; return h('p', { class: 'help', style: 'margin-top:-4px' }, d.effect, d.changes ? h('br') : null, d.changes ? h('b', null, d.changes) : ' Same shops, packs and tags as the Red Deck.'); })(),
      state.deck === 'Nebula Deck' ? h('div', { class: 'row' }, h('span', { class: 'lbl' }, 'Most played hand'),
        select(state.telescopeHand || 'Pair', (F.HANDS || ['Pair']).map(x => [x, x]), v => { state.telescopeHand = v; changed(false); }, { title: 'Telescope puts this hand\'s planet first in every Celestial pack' })) : null,
      h('div', { class: 'row' }, h('span', { class: 'lbl' }, 'Stake'),
        select(state.stake || 'White Stake', STAKES.map(x => [x.name, x.name]), v => { state.stake = v; changed(); }, { title: 'Black Stake+: Eternal, Orange+: Perishable, Gold: Rental stickers on shop jokers' }),
        h('span', { class: 'muted small' }, (STAKES.find(x => x.name === state.stake) || STAKES[0]).effect)),
      h('div', { class: 'row' }, h('span', { class: 'lbl' }, 'Gated jokers'),
        select(state.gated, [['realistic', 'Realistic (need the card first)'], ['assume', 'Assume I have the cards'], ['never', 'Never (same as the website)']], v => { state.gated = v; changed(); }),
        h('span', { class: 'muted small', title: 'Glass Joker, Steel Joker, Stone Joker, Lucky Cat, Golden Ticket, Cavendish' }, 'ⓘ')),
      h('div', { class: 'row' }, h('span', { class: 'lbl' }, 'Avoid bosses'), bossPicker()),

      h('h2', null, 'Which seeds?'),
      h('div', { class: 'row' },
        [['numeric', 'Numbers 1, 2, 3…'], ['random', 'Random'], ['list', 'My list']].map(([m, label]) =>
          h('label', { class: 'chk' }, h('input', { type: 'radio', name: 'mode', checked: s.mode === m, onchange: () => { s.mode = m; changed(); } }), label))),
      s.mode === 'numeric' ? h('div', { class: 'row' },
        h('label', { class: 'field' }, 'start at', num(s.start, v => { s.start = Math.max(1, Number(v) || 1); changed(false); }, { min: 1 })),
        h('label', { class: 'field' }, 'check up to', num(s.count, v => { s.count = Math.max(1, Number(v) || 1); changed(false); }, { min: 1, style: 'width:120px' }), 'seeds')) : null,
      s.mode === 'random' ? h('div', { class: 'row' },
        h('label', { class: 'field' }, 'check up to', num(s.count, v => { s.count = Math.max(1, Number(v) || 1); changed(false); }, { min: 1, style: 'width:120px' }), 'random 8-character seeds')) : null,
      s.mode === 'list' ? h('textarea', { placeholder: 'Paste seeds separated by spaces, commas or new lines', oninput: e => { state.listText = e.target.value; save(); } }, state.listText) : null,
      h('div', { class: 'row' },
        h('label', { class: 'field' }, 'stop after', num(state.maxResults, v => { state.maxResults = Math.max(1, Number(v) || 20); changed(false); }, { min: 1, style: 'width:70px' }), 'matches'),
        h('label', { class: 'field' }, 'threads', select(String(state.threads || 0), [['0', `auto (${CPU})`], ...Array.from({ length: 16 }, (_, i) => [String(i + 1), String(i + 1)])], v => { state.threads = Number(v); changed(false); }))),
      s.mode === 'numeric' ? h('p', { class: 'help' }, 'Numbers with a 0 are checked as the game reads them: you can\'t type 0 in Balatro\'s seed box, so 10 becomes 1O.') : null,

      h('div', { class: 'actions' },
        h('button', { class: 'btn primary', id: 'go', disabled: !!(run && run.active), onclick: startSearch }, run && run.active ? 'Searching…' : 'Search'),
        h('button', { class: 'btn danger', disabled: !(run && run.active), onclick: () => run && run.coord.stop() }, 'Stop'),
        h('button', { class: 'btn', title: 'Save this query to use with the command-line tool', onclick: downloadQuery }, 'Save query'),
        h('button', { class: 'btn', title: 'Reset to an empty query', onclick: () => { state = merge({ wants: [blankWant()] }); changed(); } }, 'Reset')),
      explainer()];
    root.replaceChildren(...parts.flat(Infinity).filter(x => x != null && x !== false));

    if (focusWant != null) {
      const el = root.querySelector(`.ac-input[data-want="${focusWant}"]`);
      if (el) el.focus();
      focusWant = null;
    }
  }

  function explainer() {
    return h('details', { class: 'explain' },
      h('summary', null, 'How the finder reads a run'),
      h('ul', null,
        h('li', null, 'You play every blind (no skips). Ante 1 has 2 shops (after Small, after Big). Later antes have 3: shop 1 is right after the previous ante\'s Boss, then after Small, after Big.'),
        h('li', null, 'Each shop shows 2 cards and 2 packs. Rerolls show the next cards in that ante\'s shop queue. Rerolling or skipping blinds in your real run shifts what later shops show.'),
        h('li', null, 'A normal or Jumbo pack lets you take 1 card, a Mega pack 2. So two wants in the same normal pack count once.'),
        h('li', null, 'Gated jokers (Glass, Steel, Stone, Lucky Cat, Golden Ticket, Cavendish) need a matching card in your deck. In Realistic mode they only count after the seed offers one: the right tarot (Justice, Chariot, Tower, Magician, Devil), an enhanced card in a Standard pack, Marble Joker, Midas Mask, or Gros Michel for Cavendish (optimistic).'),
        h('li', null, 'Not modelled: deck/stake choice (site default), money, jokers created by Judgement, Wraith or Rare/Uncommon tags.')));
  }

  function downloadQuery() {
    const q = buildQuery();
    const blob = new Blob([JSON.stringify(q, null, 2)], { type: 'application/json' });
    const a = h('a', { href: URL.createObjectURL(blob), download: 'seed-query.json' });
    document.body.append(a); a.click(); a.remove();
  }

  function buildQuery() {
    const q = JSON.parse(JSON.stringify(state));
    q.wants = q.wants.filter(w => w.any.length);
    if (q.seeds.mode === 'list') q.seeds.list = (state.listText || '').split(/[\s,;]+/).filter(Boolean);
    delete q.listText; delete q.threads;
    return q;
  }

  // ---------- search ----------
  function startSearch() {
    const query = buildQuery();
    const cq = F.compile(query, E);
    if (cq.errors.length) { renderStatus(cq.errors); return; }
    const n = state.threads || CPU;
    const workers = [];
    for (let i = 0; i < n; i++) {
      const w = new Worker('worker.js');
      const ad = { post: m => w.postMessage(m), terminate: () => w.terminate(), onMessage: null };
      w.onmessage = e => ad.onMessage && ad.onMessage(e.data);
      w.onerror = e => { e.preventDefault(); ad.onMessage && ad.onMessage({ type: 'error', errors: [e.message || 'Worker failed to start'] }); };
      workers.push(ad);
    }
    run = { query, cq, results: [], active: true, progress: null, stats: null, errors: null, threads: n };
    selectedSeed = null;
    run.coord = Coord.createCoordinator({
      workers, query, batchSize: 50,
      onProgress: p => { run.progress = p; renderStatus(); },
      onMatch: m => { insertResult(m); renderResults(); },
      onError: errs => { run.errors = errs; },
      onDone: (final, stats) => { run.active = false; run.results = final; run.stats = stats; renderQuery(); renderStatus(); renderResults(); },
    });
    run.coord.start();
    renderQuery(); renderStatus(); renderResults(); $('#detail').replaceChildren();
  }

  function insertResult(m) {
    const arr = run.results;
    if (m.index == null) { arr.push(m); return; }
    let i = arr.length;
    while (i > 0 && arr[i - 1].index > m.index) i--;
    arr.splice(i, 0, m);
  }

  function renderStatus(errors) {
    const box = $('#status');
    const inspect = h('form', { class: 'inspect', onsubmit: e => { e.preventDefault(); const v = e.target.elements.s.value.trim(); if (v) showDetail(E.normalizeSeed(v)); } },
      h('input', { name: 's', type: 'text', placeholder: 'any seed' }), h('button', { class: 'btn small' }, 'Inspect'));
    if (errors) { box.replaceChildren(h('div', { class: 'status' }, h('span', { class: 'big' }, 'Can\'t search yet'), inspect), h('div', { class: 'errors' }, errors.join('\n'))); return; }
    if (!run) {
      box.replaceChildren(h('div', { class: 'status' }, h('span', { class: 'big' }, 'Ready'), h('span', { class: 'muted' }, 'Pick what you want on the left and press Search.'), inspect));
      return;
    }
    const p = run.progress, st = run.stats;
    const checked = p ? p.checked : 0;
    const parts = [h('span', { class: 'big' }, run.active ? 'Searching…' : st && st.reason === 'stopped' ? 'Stopped' : run.errors ? 'Error' : 'Done')];
    parts.push(h('span', null, `${fmtN(checked)} seeds checked`));
    if (p && p.rate) parts.push(h('span', { class: 'muted' }, `${fmtN(Math.round(p.rate))}/s on ${run.threads} threads`));
    if (p && p.frontier != null && p.mode === 'numeric') parts.push(h('span', { class: 'muted' }, `every seed ${fmtN(p.startIdx)}–${fmtN(Math.max(p.startIdx, p.frontier - 1))} done`));
    parts.push(h('span', null, `${run.results.length} match${run.results.length === 1 ? '' : 'es'}`));
    if (p && p.skipped) parts.push(h('span', { class: 'muted' }, `${fmtN(p.skipped)} unreadable seed${p.skipped === 1 ? '' : 's'} skipped${st && st.skippedSeeds && st.skippedSeeds.length ? ` (${st.skippedSeeds.slice(0, 5).join(', ')})` : ''}`));
    parts.push(inspect);
    let frac = 0;
    if (p) frac = p.mode === 'random' ? checked / p.total : (p.frontier - p.startIdx) / p.total;
    if (!run.active && run.results.length >= run.query.maxResults) frac = 1;
    const bar = h('div', { class: 'bar' }, h('div', { style: `width:${Math.min(100, Math.max(0, frac * 100)).toFixed(1)}%` }));
    box.replaceChildren(h('div', { class: 'status' }, parts, bar), ...(run.errors ? [h('div', { class: 'errors' }, run.errors.join('\n'))] : []));
  }

  function renderResults() {
    const box = $('#results');
    if (!run) { box.replaceChildren(); return; }
    if (!run.results.length) {
      box.replaceChildren(h('div', { class: 'empty' }, run.active ? 'No matches yet…' : 'No seeds matched. Try a later ante, rerolls, "need at least" fewer wants, or more seeds.'));
      return;
    }
    const rows = run.results.map((r, i) => h('tr', {
      class: 'row-r' + (r.seed === selectedSeed ? ' sel' : ''),
      onclick: () => showDetail(r.seed, true),
    },
    h('td', { class: 'muted' }, String(i + 1)),
    h('td', null, h('span', { class: 'seed' }, r.seed)),
    h('td', null, h('span', { class: 'score' + (r.matched === r.total ? ' full' : '') }, `${r.matched}/${r.total}`)),
    h('td', null, r.picks.map(p => h('span', { class: 'pick', title: `${p.want} → ${p.got} @ ${p.where}` }, p.got, ' ', h('small', null, shortWhere(p.where)))),
    r.missing.length ? h('span', { class: 'muted small' }, `missing: ${r.missing.join(', ')}`) : null),
    h('td', null, h('a', { href: `https://balatrohq.com/tools/seed-analyzer/?seed=${encodeURIComponent(r.seed)}`, target: '_blank', rel: 'noopener', onclick: e => e.stopPropagation(), title: 'Open on balatrohq.com' }, '↗'))));
    box.replaceChildren(
      h('div', { class: 'row', style: 'justify-content:space-between' },
        h('span', { class: 'muted small' }, run.query.seeds.mode === 'random' ? 'Click a seed to see its shops.' : 'Matches in seed order. Click a seed to see its shops.'),
        h('span', null,
          h('button', { class: 'btn small', onclick: copySeeds }, 'Copy seeds'), ' ',
          h('button', { class: 'btn small', onclick: downloadCsv }, 'Download CSV'))),
      h('table', { class: 'res' },
        h('thead', null, h('tr', null, h('th', null, '#'), h('th', null, 'Seed'), h('th', null, 'Wants'), h('th', null, 'Where'), h('th', null, ''))),
        h('tbody', null, rows)));
  }

  const shortWhere = w => w.replace(/^Ante (\d+) · Shop (\d+) · /, 'A$1 S$2 · ').replace(/^Ante (\d+) /, 'A$1 ').replace(/ \(pick \d+ of \d+\)/, '');

  function copySeeds() {
    const text = run.results.map(r => r.seed).join('\n');
    navigator.clipboard && navigator.clipboard.writeText(text);
  }
  function downloadCsv() {
    const esc = s => `"${String(s).replace(/"/g, '""')}"`;
    const lines = [['seed', 'matched', 'total', 'picks', 'missing'].join(',')];
    for (const r of run.results) lines.push([r.seed, r.matched, r.total, esc(r.picks.map(p => `${p.got} @ ${p.where}`).join(' | ')), esc(r.missing.join(' | '))].join(','));
    const a = h('a', { href: URL.createObjectURL(new Blob([lines.join('\n')], { type: 'text/csv' })), download: 'seeds.csv' });
    document.body.append(a); a.click(); a.remove();
  }

  // ---------- seed detail ----------
  function itemEl(it, picked, cq, extraClass) {
    if (!it) return h('span', { class: 'it' }, '?');
    const wanted = it.wanted != null ? it.wanted : !!(cq && F.isWanted(cq, it));
    const ci = it.kind === 'card' ? null : info(it.spawn || it.name);
    const color = it.kind === 'card' ? '#c9ced6' : getComputedStyle(document.documentElement).getPropertyValue('--' + (ci && (ci.kind === 'joker' || ci.kind === 'legendary') ? (rarityOf[F.key(ci.name)] || 'common') : (ci ? ci.kind : 'tag'))).trim();
    const label = it.spawn ? `The Soul → ${it.spawn}${it.spawnEdition ? ` (${it.spawnEdition})` : ''}` : it.name;
    return h('span', {
      class: 'it' + (picked ? ' picked' : wanted ? ' hit' : '') + (it.gatedBy || it.wouldBe ? ' gated' : '') + (extraClass ? ' ' + extraClass : ''),
      title: [ci && ci.effect, it.note, it.orig ? `Without the unlock this card is ${it.orig.name}` : null].filter(Boolean).join('\n') || null,
    },
    h('span', { class: 'dot', style: `background:${color}` }), label,
    it.edition ? h('span', { class: 'ed' }, it.edition) : null,
    ...(it.stickers || []).map(st => h('span', { class: 'ed st-' + st.toLowerCase() }, st)),
    picked ? h('span', { class: 'want-tag' }, '✓') : null);
  }

  // fromRun: a result row (use that search's settings); otherwise Inspect (use what's on screen now).
  function showDetail(seed, fromRun) {
    selectedSeed = seed;
    const cq = fromRun && run ? run.cq : F.compile(buildQuery(), E);
    const useCq = cq && !cq.errors.length ? cq : F.compile(Object.assign(buildQuery(), { wants: [] , avoidBosses: [] }), E);
    const d = F.describe(seed, useCq, E);
    const ev = d.evaluation;
    const antes = d.antes.map(A => h('div', { class: 'ante' },
      h('div', { class: 'ante-head' },
        h('span', { class: 't' }, `Ante ${A.ante}`),
        h('span', { class: 'pill' + (A.bossAvoided ? ' bad' : ''), title: A.boss && A.boss.effect }, `Boss: ${A.boss ? A.boss.name : '?'}`),
        h('span', { class: 'pill' + (A.voucherPicked ? ' picked' : ''), title: (info(A.voucher) || {}).effect }, `Voucher: ${A.voucher}`),
        h('span', { class: 'pill' + (A.tags[0].picked ? ' picked' : '') }, `Small tag: ${A.tags[0].name}`),
        h('span', { class: 'pill' + (A.tags[1].picked ? ' picked' : '') }, `Big tag: ${A.tags[1].name}`),
        A.bonusTag ? h('span', { class: 'pill' + (A.bonusTag.picked ? ' picked' : ''), title: `From ${A.bonusTag.from}, after the previous Boss Blind` }, `+ ${A.bonusTag.name}`) : null),
      A.visits.map(v => {
        const byR = {};
        for (const s of v.slots) (byR[s.reroll] = byR[s.reroll] || []).push(s);
        return h('div', { class: 'visit' },
          h('div', { class: 'vl' }, h('b', null, `Shop ${v.visit}`), v.label),
          h('div', null,
            Object.keys(byR).map(r => h('div', { class: 'lineup' }, h('span', { class: 'lab' }, r === '0' ? 'cards' : `reroll ${r}`), byR[r].map(s => itemEl(s.item, s.picked, useCq)))),
            h('div', { class: 'lineup' }, h('span', { class: 'lab' }, 'packs'),
              v.packs.map(p => h('span', { class: 'pack' + (p.picked ? ' picked' : '') }, h('span', { class: 'pl' }, p.label), p.items.map(it => itemEl(it, false, useCq)))))));
      })));
    const gateList = Object.entries(d.gates);
    $('#detail').replaceChildren(h('div', { class: 'detail' },
      h('div', { class: 'detail-head' },
        h('span', { class: 'seed' }, seed),
        h('button', { class: 'btn small', onclick: () => navigator.clipboard && navigator.clipboard.writeText(seed) }, 'Copy'),
        h('a', { href: `https://balatrohq.com/tools/seed-analyzer/?seed=${encodeURIComponent(seed)}`, target: '_blank', rel: 'noopener' }, 'Open on balatrohq.com ↗'),
        h('span', { class: 'muted small' }, `${useCq.q.deck}${useCq.q.deck === 'Nebula Deck' ? ` (${useCq.q.telescopeHand})` : ''} · ${useCq.q.stake} · ${useCq.q.rerolls} reroll(s)/shop · ${useCq.q.shopSlots} slots · gated: ${useCq.q.gated}`)),
      useCq.q.deck !== 'Red Deck' || useCq.q.stake !== 'White Stake' ? h('p', { class: 'help' }, 'balatrohq.com always shows the Red Deck on White Stake, so its page will differ for this deck/stake.') : null,
      ev ? h('div', { class: 'summary' },
        h('b', null, `${ev.matched}/${ev.total} wants`), ev.bossFail ? h('span', { class: 'errors' }, `  rejected: boss ${ev.bossFail}`) : null,
        h('ul', null,
          ev.picks.map(p => h('li', null, h('b', null, p.got), ` for "${p.want}" at ${p.where}`)),
          ev.missing.map(m => h('li', { class: 'muted' }, `not found: ${m}`)),
          ev.notes.map(n => h('li', { class: 'muted' }, n)))) : null,
      antes,
      gateList.length ? h('p', { class: 'help' }, 'Earliest way to unlock gated jokers on this seed: ', gateList.map(([k, v]) => `${F.GATES[k].label} via ${v.how}`).join('; ')) : null,
      h('p', { class: 'help' }, 'Green = what the finder picked for your wants. Dashed green = another copy of something you want. Orange dashed = depends on owning a gated card. If the website shows a different card there, that\'s because it never models gated jokers.')));
    renderResults();
    $('#detail').scrollIntoView({ behavior: 'smooth', block: 'start' });
  }

  renderQuery();
  renderStatus();
})();
