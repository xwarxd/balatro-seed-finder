// SeedFinder: query evaluation on top of the generated BalatroEngine.
// Works in Node (require) and in browsers / Web Workers (global SeedFinder).
//
// Run model (what "available by ante X" means):
//   * You play every blind (no skips). Ante 1 has 2 shop visits (after Small, after Big blind).
//     Antes 2+ have 3 visits: shop 1 = right after the previous ante's Boss, then after Small, after Big.
//   * Each visit shows `shopSlots` cards (2 by default) and 2 booster packs. `rerolls` = rerolls you are
//     willing to do per visit; each reroll reveals the next `shopSlots` cards of that ante's shop queue.
//   * A pack lets you take `choices` cards (Mega packs: 2, others: 1), so two wants in the same normal
//     pack only count once. Each shop card can satisfy one want.
//   * Enhancement-gated jokers (Glass Joker, Steel Joker, Stone Joker, Lucky Cat, Golden Ticket,
//     Cavendish) only enter the pool once you own the matching card. In "realistic" mode they count only
//     after the seed offers a way to get one (e.g. Justice tarot or a Glass card in a Standard pack).
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.SeedFinder = factory();
})(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  const key = s => String(s == null ? '' : s).toLowerCase().replace(/[^a-z0-9]/g, '');
  const EDITIONS = ['Foil', 'Holographic', 'Polychrome', 'Negative'];
  const RANDOM_CHARS = '123456789ABCDEFGHIJKLMNPQRSTUVWXYZ'; // what the game uses for random seeds
  const NORMAL_PACK_SIZE = { Arcana: 3, Celestial: 3, Standard: 3, Buffoon: 2, Spectral: 2 };
  const STICKER_FILTERS = ['any', 'none', 'notPerishable'];

  // Decks: what each one does in the game, and what that changes for the finder (null = nothing).
  const DECKS = [
    { name: 'Red Deck', effect: '+1 discard every round', changes: null },
    { name: 'Blue Deck', effect: '+1 hand every round', changes: null },
    { name: 'Yellow Deck', effect: 'Start with an extra $10', changes: null },
    { name: 'Green Deck', effect: '$2 per remaining hand and $1 per remaining discard at end of round; no interest', changes: null },
    { name: 'Black Deck', effect: '+1 Joker slot, -1 hand every round', changes: null },
    { name: 'Magic Deck', effect: 'Start with the Crystal Ball voucher and 2 copies of The Fool', changes: 'Crystal Ball counts as bought, so Omen Globe can be the voucher from ante 1.' },
    { name: 'Nebula Deck', effect: 'Start with the Telescope voucher; -1 consumable slot', changes: 'Telescope: the first card of every Celestial pack is the planet for your most played hand, and the rest of the pack shifts. Observatory can be the voucher from ante 1.' },
    { name: 'Ghost Deck', effect: 'Spectral cards may appear in the shop; start with a Hex card', changes: 'Shops can show spectral cards (about 1 card in 15), which also changes which jokers, tarots and planets show up.' },
    { name: 'Abandoned Deck', effect: 'Start with no face cards', changes: null },
    { name: 'Checkered Deck', effect: 'Start with 26 Spades and 26 Hearts', changes: null },
    { name: 'Zodiac Deck', effect: 'Start with Tarot Merchant, Planet Merchant and Overstock', changes: 'About half the shop cards are tarots or planets, shops have 3 card slots, and Tarot Tycoon, Planet Tycoon or Overstock Plus can be the voucher from ante 1.' },
    { name: 'Painted Deck', effect: '+2 hand size, -1 Joker slot', changes: null },
    { name: 'Anaglyph Deck', effect: 'After defeating each Boss Blind, gain a Double Tag', changes: 'A free Double Tag after every Boss Blind (counts for Double Tag wants).' },
    { name: 'Plasma Deck', effect: 'Balance Chips and Mult when scoring; X2 base Blind size', changes: null },
    { name: 'Erratic Deck', effect: 'All ranks and suits are randomized', changes: null },
  ];
  // Each stake includes the ones before it.
  const STAKES = [
    { name: 'White Stake', effect: 'Base difficulty' },
    { name: 'Red Stake', effect: 'Small Blind gives no reward money' },
    { name: 'Green Stake', effect: 'Required score scales faster each ante' },
    { name: 'Black Stake', effect: "Shop jokers can be Eternal (can't be sold or destroyed)" },
    { name: 'Blue Stake', effect: '-1 discard' },
    { name: 'Purple Stake', effect: 'Required score scales faster each ante' },
    { name: 'Orange Stake', effect: 'Shop jokers can be Perishable (debuffed after 5 rounds)' },
    { name: 'Gold Stake', effect: 'Shop jokers can be Rental ($3 per round)' },
  ];
  const HANDS = ['High Card', 'Pair', 'Two Pair', 'Three of a Kind', 'Straight', 'Flush', 'Full House', 'Four of a Kind', 'Straight Flush'];

  // How each gated joker gets unlocked, and which seed items can unlock it.
  const GATES = {
    glassjoker: { label: 'a Glass card', tarot: 'Justice', enh: 'glass' },
    steeljoker: { label: 'a Steel card', tarot: 'The Chariot', enh: 'steel' },
    stonejoker: { label: 'a Stone card', tarot: 'The Tower', enh: 'stone', joker: 'Marble Joker' },
    luckycat: { label: 'a Lucky card', tarot: 'The Magician', enh: 'lucky' },
    goldenticket: { label: 'a Gold card', tarot: 'The Devil', enh: 'gold', joker: 'Midas Mask' },
    cavendish: { label: 'Gros Michel going extinct', joker: 'Gros Michel', optimistic: true },
  };

  function defaults() {
    return {
      wants: [],            // [{ any: ["Blueprint","Brainstorm"], edition: "any", stickers: "any", byAnte: null, byShop: null, required: false }]
      minMatches: null,     // null = all wants
      maxAnte: 4,           // default deadline for wants + range for avoidBosses
      rerolls: 0,           // rerolls per shop visit
      shopSlots: 2,         // 2 normally, 3 with Overstock, 4 with Overstock Plus
      lookIn: { shop: true, packs: true, vouchers: true, tags: false },
      gated: 'realistic',   // realistic | assume | never
      deck: 'Red Deck',
      stake: 'White Stake',
      telescopeHand: 'Pair', // Nebula Deck: your most played poker hand
      avoidBosses: [],
      seeds: { mode: 'numeric', start: 1, count: 1000000, list: [] },
      maxResults: 20,
    };
  }

  const catalogCache = typeof WeakMap !== 'undefined' ? new WeakMap() : null;
  function catalog(E) {
    if (catalogCache && catalogCache.has(E)) return catalogCache.get(E);
    const cap = s => s ? s[0].toUpperCase() + s.slice(1) : s;
    const items = [];
    for (const j of E.data.jokers) items.push({ name: j.name, kind: j.rarity === 'legendary' ? 'legendary' : 'joker', group: j.rarity === 'legendary' ? 'Legendary jokers (via The Soul)' : `${cap(j.rarity)} jokers`, effect: j.effect, gated: !!GATES[key(j.name)] });
    for (const c of E.data.consumables) items.push({ name: c.name, kind: c.type, group: `${cap(c.type)} cards`, effect: c.effect });
    for (const v of E.data.vouchers) items.push({ name: v.name, kind: 'voucher', group: 'Vouchers', effect: v.effect });
    for (const t of E.data.tags) items.push({ name: t, kind: 'tag', group: 'Skip tags', effect: '' });
    const byKey = {};
    for (const it of items) byKey[key(it.name)] = it;
    const bossByKey = {};
    for (const b of E.data.bosses) bossByKey[key(b.name)] = b;
    const c = { items, byKey, bosses: E.data.bosses, bossByKey };
    if (catalogCache) catalogCache.set(E, c);
    return c;
  }

  const clampInt = (v, lo, hi, dflt) => { const n = Math.floor(Number(v)); return Number.isFinite(n) ? Math.min(hi, Math.max(lo, n)) : dflt; };

  function editDistance(a, b) {
    const row = Array.from({ length: b.length + 1 }, (_, j) => j);
    for (let i = 1; i <= a.length; i++) {
      let prev = row[0]; row[0] = i;
      for (let j = 1; j <= b.length; j++) {
        const tmp = row[j];
        row[j] = Math.min(row[j] + 1, row[j - 1] + 1, prev + (a[i - 1] === b[j - 1] ? 0 : 1));
        prev = tmp;
      }
    }
    return row[b.length];
  }
  // Closest catalog name for a typo, or null.
  function suggest(name, names) {
    const k = key(name);
    if (!k) return null;
    const contains = names.filter(n => key(n).includes(k));
    if (contains.length === 1) return contains[0];
    let best = null, bd = Infinity;
    for (const n of names) { const d = editDistance(k, key(n)); if (d < bd) { bd = d; best = n; } }
    return bd <= Math.max(2, Math.floor(k.length / 3)) ? best : null;
  }

  function compile(query, E) {
    const d = defaults();
    const q = Object.assign({}, d, query || {});
    q.lookIn = Object.assign({}, d.lookIn, (query && query.lookIn) || {});
    q.seeds = Object.assign({}, d.seeds, (query && query.seeds) || {});
    const errors = [];
    const cat = catalog(E);
    q.maxAnte = clampInt(q.maxAnte, 1, 39, 4);
    q.rerolls = clampInt(q.rerolls, 0, 50, 0);
    q.shopSlots = clampInt(q.shopSlots, 1, 4, 2);
    q.maxResults = clampInt(q.maxResults, 1, 100000, 20);
    if (!['realistic', 'assume', 'never'].includes(q.gated)) q.gated = 'realistic';
    const deckNames = DECKS.map(d => d.name), stakeNames = STAKES.map(x => x.name);
    const findName = (v, names) => names.find(n => key(n) === key(v) || key(n) === key(v) + 'deck' || key(n) === key(v) + 'stake');
    const deck = findName(q.deck || 'Red Deck', deckNames), stake = findName(q.stake || 'White Stake', stakeNames);
    if (!deck) { const s2 = suggest(q.deck, deckNames); errors.push(`Unknown deck "${q.deck}"${s2 ? ` (did you mean "${s2}"?)` : ''}`); }
    if (!stake) { const s2 = suggest(q.stake, stakeNames); errors.push(`Unknown stake "${q.stake}"${s2 ? ` (did you mean "${s2}"?)` : ''}`); }
    q.deck = deck || 'Red Deck';
    q.stake = stake || 'White Stake';
    if (!HANDS.includes(q.telescopeHand)) q.telescopeHand = HANDS.find(h => key(h) === key(q.telescopeHand)) || 'Pair';
    if (!E.hasDeckSupport && (q.deck !== 'Red Deck' || q.stake !== 'White Stake')) errors.push('This engine build has no deck/stake support. Run "npm run setup" again.');
    // Zodiac Deck starts with Overstock: at least 3 shop card slots.
    if (q.deck === 'Zodiac Deck') q.shopSlots = Math.max(q.shopSlots, 3);

    const wants = (q.wants || []).map((w, i) => {
      const names = [];
      for (const n of (w.any || [])) {
        const c = cat.byKey[key(n)];
        if (!c) {
          const s = suggest(n, cat.items.map(it => it.name));
          errors.push(`Want #${i + 1}: unknown item "${n}"${s ? ` (did you mean "${s}"?)` : ''}`);
        } else if (!names.includes(c)) names.push(c);
      }
      if (!names.length) errors.push(`Want #${i + 1} has no items.`);
      const edition = w.edition || 'any';
      if (!['any', 'none', 'edition'].includes(edition) && !EDITIONS.includes(edition)) errors.push(`Want #${i + 1}: unknown edition "${edition}"`);
      const stickers = STICKER_FILTERS.includes(w.stickers) ? w.stickers : 'any';
      const byAnte = w.byAnte ? clampInt(w.byAnte, 1, 39, q.maxAnte) : q.maxAnte;
      const byShop = w.byShop ? clampInt(w.byShop, 1, 3, null) : null;
      const edLabel = (edition === 'any' ? '' : edition === 'none' ? ' (no edition)' : edition === 'edition' ? ' (any edition)' : ` (${edition})`)
        + (stickers === 'none' ? ' (no stickers)' : stickers === 'notPerishable' ? ' (not Perishable)' : '');
      return {
        index: i,
        label: w.label || names.map(n => n.name).join(' or ') + edLabel,
        keys: new Set(names.map(n => key(n.name))),
        edition, stickers, byAnte, byShop,
        required: !!w.required,
        gated: names.some(n => GATES[key(n.name)]),
      };
    });

    const avoid = new Set();
    for (const b of (q.avoidBosses || [])) {
      if (!cat.bossByKey[key(b)]) {
        const s = suggest(b, cat.bosses.map(x => x.name));
        errors.push(`Unknown boss "${b}"${s ? ` (did you mean "${s}"?)` : ''}`);
      } else avoid.add(key(b));
    }
    if (!wants.length && !avoid.size && !errors.length) errors.push('Add at least one want (or a boss to avoid).');

    const required = wants.filter(w => w.required).length;
    // At least 1 when there are wants: "0 of N" would make every seed match.
    let minMatches = q.minMatches == null || q.minMatches === '' ? wants.length : clampInt(q.minMatches, Math.min(1, wants.length), wants.length, wants.length);
    minMatches = Math.max(minMatches, required);
    const horizon = Math.max(q.maxAnte, ...wants.map(w => w.byAnte));
    const window = q.shopSlots * (1 + q.rerolls);
    return {
      q, wants, minMatches, horizon, window, avoid, errors,
      queue: 3 * window,
      needGated: q.gated !== 'never' && E.hasGatedVariant && wants.some(w => w.gated),
      engineOpts: { deck: q.deck, stake: q.stake, telescopeHand: q.telescopeHand },
    };
  }

  // ---------- timeline: every offer (shop card, pack, voucher, tag) with a time and capacity ----------

  const T = (ante, local) => ante * 100 + local;

  function packLabel(p) {
    const size = p.choices >= 2 ? 'Mega ' : p.size > (NORMAL_PACK_SIZE[p.kind] || p.size) ? 'Jumbo ' : '';
    return `${size}${p.kind} pack (pick ${p.choices} of ${p.size})`;
  }

  function toItem(c) {
    if (!c) return null;
    if (c.kind === 'card') return { name: c.name, kind: 'card', keys: c.keys || [] };
    const it = { name: c.name, kind: c.kind, edition: c.edition || null };
    if (c.stickers && c.stickers.length) it.stickers = c.stickers.slice();
    if (c.spawns) { it.spawn = c.spawns.name; it.spawnEdition = c.spawns.edition || null; }
    return it;
  }

  function timeline(seed, cq, E, withGated) {
    const opts = Object.assign({ antes: cq.horizon, shopCount: cq.queue }, cq.engineOpts || {});
    const base = E.analyze(seed, opts);
    const unl = withGated && E.hasGatedVariant && cq.q.gated !== 'never' ? E.analyzeWithGated(seed, opts) : null;
    const S = cq.q.shopSlots, W = cq.window;
    const offers = [];
    let id = 0;
    for (let a = 1; a <= cq.horizon; a++) {
      const A = base[a - 1], U = unl ? unl[a - 1] : null;
      if (!A) break;
      const nv = a === 1 ? 2 : 3;
      offers.push({ id: id++, ante: a, visit: 0, kind: 'voucher', t: T(a, 0), cap: 1, items: [{ name: A.voucher.name, kind: 'voucher' }], where: `Ante ${a} voucher` });
      A.tags.forEach((tg, i) => {
        const visit = a === 1 ? i : i + 1;
        offers.push({ id: id++, ante: a, visit, kind: 'tag', t: T(a, 2 * visit - 0.5), cap: 1, items: [{ name: tg, kind: 'tag' }], where: `Ante ${a} ${i === 0 ? 'Small' : 'Big'} Blind skip tag` });
      });
      // Anaglyph Deck: a Double Tag right after the previous ante's Boss Blind.
      if (a >= 2 && cq.q.deck === 'Anaglyph Deck') {
        offers.push({ id: id++, ante: a, visit: 0, kind: 'tag', bonus: true, t: T(a, -0.75), cap: 1, items: [{ name: 'Double Tag', kind: 'tag' }], where: `Ante ${a} · Double Tag from Anaglyph Deck (after the ante ${a - 1} Boss)` });
      }
      for (let p = 0; p < nv * W && p < A.shop.length; p++) {
        const v = Math.floor(p / W), within = p % W, r = Math.floor(within / S), slot = within % S;
        // Rerolls happen after the visit's packs (2v+1) and must stay before the next tag (2v+1.5)
        // and the next visit (2v+2) even with the maximum of 50 rerolls.
        offers.push({
          id: id++, ante: a, visit: v, kind: 'slot', reroll: r, slot, t: T(a, r === 0 ? 2 * v : 2 * v + 1 + r / 128), cap: 1,
          items: [toItem(A.shop[p])], alt: U ? [toItem(U.shop[p])] : null,
          where: `Ante ${a} · Shop ${v + 1} · ${r ? `reroll ${r}, ` : ''}slot ${slot + 1}`,
        });
      }
      A.packs.forEach((pk, j) => {
        const v = Math.floor(j / 2);
        if (v >= nv) return;
        const Up = U ? U.packs[j] : null;
        offers.push({
          id: id++, ante: a, visit: v, kind: 'pack', packKind: pk.kind, t: T(a, 2 * v + 1), cap: pk.choices,
          items: (pk.cards || []).map(toItem), alt: Up && Up.cards && Up.cards.length === (pk.cards || []).length ? Up.cards.map(toItem) : null,
          where: `Ante ${a} · Shop ${v + 1} · ${packLabel(pk)}`,
        });
      });
    }
    offers.sort((x, y) => x.t - y.t);

    // Earliest way to unlock each gated joker (from site-accurate items).
    const gates = {};
    for (const o of offers) {
      if (o.kind === 'voucher' || o.kind === 'tag') continue;
      for (const it of o.items) {
        if (!it) continue;
        for (const gk in GATES) {
          const g = GATES[gk];
          let t = null, how = null;
          if (g.tarot && it.name === g.tarot) { t = o.t; how = `${g.tarot} at ${o.where}`; }
          else if (g.enh && it.kind === 'card' && it.keys.includes(g.enh)) { t = o.t; how = `${it.name} at ${o.where}`; }
          else if (g.joker && it.name === g.joker) { t = o.t + 1.5; how = `${g.joker} at ${o.where}`; }
          if (t != null && (!gates[gk] || t < gates[gk].t)) gates[gk] = { t, how };
        }
      }
    }

    // Swap in gated jokers where the unlocked simulation has one and the player can have unlocked it.
    // The card that shows when you have NOT unlocked it stays reachable as `orig`, so a want for that
    // card still matches (searches without gated wants never swap, and must agree with the detail view).
    if (unl) {
      for (const o of offers) {
        if (!o.alt) continue;
        o.items = o.items.map((it, i) => {
          const u = o.alt[i];
          if (!u || !it || u.name === it.name) return it;
          const gk = key(u.name);
          if (!GATES[gk]) return it;
          if (cq.q.gated === 'assume') return Object.assign({}, u, { note: `assumes you own ${GATES[gk].label}`, gatedBy: gk, orig: it });
          const gate = gates[gk];
          const ok = gate && (o.kind === 'pack' ? gate.t <= o.t : gate.t < o.t);
          if (!ok) return Object.assign({}, it, { note: `would be ${u.name} if you owned ${GATES[gk].label}`, wouldBe: u.name });
          return Object.assign({}, u, { note: `needs ${GATES[gk].label}: ${gate.how}${GATES[gk].optimistic ? ' (optimistic)' : ''}`, gatedBy: gk, orig: it });
        });
      }
    }
    return { seed, antes: base.slice(0, cq.horizon), offers, gates };
  }

  // ---------- evaluation ----------

  const lookInKind = { slot: 'shop', pack: 'packs', voucher: 'vouchers', tag: 'tags' };

  function stickersOk(want, it) {
    const s = it.stickers || [];
    if (want.stickers === 'none') return s.length === 0;
    if (want.stickers === 'notPerishable') return !s.includes('Perishable');
    return true;
  }

  function editionOk(want, it) {
    const e = it.edition || null;
    switch (want.edition) {
      case 'any': return true;
      case 'none': return !e;
      case 'edition': return !!e;
      default: return e === want.edition;
    }
  }

  function describeItem(it, viaSpawn) {
    if (viaSpawn) return `${it.spawn}${it.spawnEdition ? ` (${it.spawnEdition})` : ''} (from The Soul)`;
    const extra = [it.edition, ...(it.stickers || [])].filter(Boolean);
    return it.name + (extra.length ? ` (${extra.join(', ')})` : '');
  }

  // Does item `it` satisfy want `w`? Checks the card itself, then the legendary The Soul creates.
  function matchItem(w, it) {
    if (w.keys.has(key(it.name)) && editionOk(w, it) && stickersOk(w, it)) return { item: it, spawn: false };
    // The Soul's legendary goes straight to your jokers, so it never has stickers.
    if (it.spawn && w.keys.has(key(it.spawn)) && editionOk(w, { edition: it.spawnEdition || null })) return { item: it, spawn: true };
    return null;
  }

  function isWanted(cq, it) {
    if (!it) return false;
    return cq.wants.some(w => w.keys.has(key(it.name)) || (it.spawn && w.keys.has(key(it.spawn))) || (it.orig && w.keys.has(key(it.orig.name))));
  }

  function evaluate(seed, cq, E, tl) {
    tl = tl || timeline(seed, cq, E, cq.needGated);
    const res = { seed, pass: false, matched: 0, total: cq.wants.length, picks: [], missing: [], notes: [], score: 0 };

    for (let a = 1; a <= cq.q.maxAnte && cq.avoid.size; a++) {
      const b = tl.antes[a - 1] && tl.antes[a - 1].boss;
      if (b && cq.avoid.has(key(b.name))) { res.bossFail = `${b.name} (ante ${a})`; return res; }
    }

    const cands = cq.wants.map(w => {
      const list = [];
      for (const o of tl.offers) {
        if (!cq.q.lookIn[lookInKind[o.kind]]) continue;
        if (!(o.ante < w.byAnte || (o.ante === w.byAnte && (w.byShop == null || o.visit < w.byShop)))) continue;
        for (const it of o.items) {
          if (!it) continue;
          let m = matchItem(w, it);
          if (!m && it.orig) { m = matchItem(w, it.orig); if (m) m.instead = it; }
          if (m) { list.push({ offer: o, item: m.item, spawn: m.spawn, instead: m.instead || null }); break; }
        }
      }
      return list;
    });

    // Max matching wants -> offers, respecting each offer's capacity (Kuhn's algorithm).
    const assigned = new Array(cq.wants.length).fill(null);
    const holders = {};
    function tryAssign(w, seen) {
      for (const c of cands[w]) {
        const o = c.offer;
        if (seen.has(o.id)) continue;
        seen.add(o.id);
        const h = holders[o.id] || (holders[o.id] = []);
        if (h.length < o.cap) { h.push(w); assigned[w] = c; return true; }
        for (let k = 0; k < h.length; k++) {
          if (tryAssign(h[k], seen)) { h[k] = w; assigned[w] = c; return true; }
        }
      }
      return false;
    }
    const order = cq.wants.map((w, i) => i).sort((x, y) => (cq.wants[y].required - cq.wants[x].required) || (cands[x].length - cands[y].length));
    for (const w of order) tryAssign(w, new Set());

    let timeSum = 0;
    cq.wants.forEach((w, i) => {
      const c = assigned[i];
      if (!c) { res.missing.push(w.label); return; }
      res.matched++;
      timeSum += c.offer.t;
      res.picks.push({ want: w.label, got: describeItem(c.item, c.spawn), where: c.offer.where, ante: c.offer.ante, visit: c.offer.visit, offerId: c.offer.id });
      if (c.item.note && c.item.gatedBy) res.notes.push(`${c.item.name}: ${c.item.note}`);
      if (c.instead) res.notes.push(`${c.item.name} at ${c.offer.where}: only if you don't own ${GATES[c.instead.gatedBy].label} by then (otherwise that card is ${c.instead.name})`);
    });
    res.picks.sort((x, y) => x.ante - y.ante || x.visit - y.visit);
    const requiredOk = cq.wants.every((w, i) => !w.required || assigned[i]);
    res.pass = requiredOk && res.matched >= cq.minMatches;
    res.score = res.matched * 1e6 - timeSum;
    return res;
  }

  // Full ante-by-ante breakdown for one seed (for the detail view / CLI inspect).
  // opts.antes: show more antes than the query needs (doesn't change the evaluation).
  function describe(seed, cq, E, opts) {
    const extra = opts && opts.antes ? clampInt(opts.antes, 1, 39, cq.horizon) : 0;
    const cqv = extra > cq.horizon ? Object.assign({}, cq, { horizon: extra }) : cq;
    const tl = timeline(seed, cqv, E, cq.q.gated !== 'never');
    const ev = cq.wants.length ? evaluate(seed, cq, E, tl) : null;
    const picked = {};
    if (ev) for (const p of ev.picks) (picked[p.offerId] = picked[p.offerId] || []).push(p.want);
    const mark = it => it ? Object.assign({}, it, { wanted: isWanted(cq, it) }) : it;
    const antes = tl.antes.map(A => {
      const a = A.ante, nv = a === 1 ? 2 : 3;
      const offers = tl.offers.filter(o => o.ante === a);
      const visits = [];
      for (let v = 0; v < nv; v++) {
        const slots = offers.filter(o => o.kind === 'slot' && o.visit === v).sort((x, y) => x.reroll - y.reroll || x.slot - y.slot);
        const packs = offers.filter(o => o.kind === 'pack' && o.visit === v);
        visits.push({
          visit: v + 1,
          label: a === 1 ? (v === 0 ? 'after Small Blind' : 'after Big Blind') : ['after previous Boss', 'after Small Blind', 'after Big Blind'][v],
          slots: slots.map(o => ({ reroll: o.reroll, slot: o.slot + 1, item: mark(o.items[0]), picked: picked[o.id] || null })),
          packs: packs.map(o => ({ label: o.where.split(' · ').pop(), kind: o.packKind, items: o.items.map(mark), picked: picked[o.id] || null })),
        });
      }
      const voucherOffer = offers.find(o => o.kind === 'voucher');
      const tagOffers = offers.filter(o => o.kind === 'tag' && !o.bonus);
      const bonusOffer = offers.find(o => o.kind === 'tag' && o.bonus);
      return {
        ante: a, boss: A.boss, voucher: A.voucher.name, voucherPicked: picked[voucherOffer.id] || null,
        voucherWanted: isWanted(cq, voucherOffer.items[0]),
        bossAvoided: a <= cq.q.maxAnte && !!A.boss && cq.avoid.has(key(A.boss.name)),
        tags: tagOffers.map(o => ({ name: o.items[0].name, picked: picked[o.id] || null, wanted: isWanted(cq, o.items[0]) })), visits,
        bonusTag: bonusOffer ? { name: bonusOffer.items[0].name, from: cq.q.deck, picked: picked[bonusOffer.id] || null, wanted: isWanted(cq, bonusOffer.items[0]) } : null,
      };
    });
    const deckInfo = DECKS.find(d => d.name === cq.q.deck) || DECKS[0];
    return {
      seed, antes, evaluation: ev, gates: tl.gates,
      deck: deckInfo, stake: cq.q.stake, telescopeHand: cq.q.deck === 'Nebula Deck' ? cq.q.telescopeHand : null,
    };
  }

  // ---------- seeds ----------

  function numericSeed(i, E) { return E.normalizeSeed(String(i)); }
  function randomSeed(rand) {
    let s = '';
    for (let i = 0; i < 8; i++) s += RANDOM_CHARS[Math.floor(rand() * RANDOM_CHARS.length)];
    return s;
  }

  // Message handler shared by browser Web Workers and Node worker_threads.
  function createWorkerHandler(E) {
    let cq = null;
    return function handle(msg) {
      if (msg.type === 'init') {
        const c = compile(msg.query, E);
        if (c.errors.length) return { type: 'error', errors: c.errors };
        cq = c;
        return { type: 'ready' };
      }
      if (msg.type === 'job') {
        if (!cq) return { type: 'error', errors: ['Worker got a job before init'] };
        const matches = [], skippedSeeds = [];
        let checked = 0;
        // One unreadable seed (e.g. "!!!" in a pasted list) is skipped instead of aborting the search.
        const run = (seed, index, raw) => {
          checked++;
          let r = null;
          if (seed) { try { r = evaluate(seed, cq, E); } catch (e) { r = null; } }
          if (!r) { skippedSeeds.push(String(raw != null ? raw : seed)); return; }
          if (r.pass) { r.index = index; matches.push(r); }
        };
        if (msg.mode === 'numeric') for (let i = msg.from; i < msg.to; i++) run(numericSeed(i, E), i);
        else if (msg.mode === 'list') msg.seeds.forEach((s, i) => run(E.normalizeSeed(String(s)), msg.from + i, s));
        else if (msg.mode === 'random') for (let i = 0; i < msg.count; i++) run(randomSeed(Math.random), null);
        return { type: 'done', jobId: msg.jobId, from: msg.from, to: msg.to, checked, matches, skipped: skippedSeeds.length, skippedSeeds: skippedSeeds.slice(0, 20) };
      }
      return { type: 'error', errors: [`unknown message ${msg.type}`] };
    };
  }

  return { defaults, compile, catalog, timeline, evaluate, describe, numericSeed, randomSeed, createWorkerHandler, key, isWanted, EDITIONS, GATES, DECKS, STAKES, HANDS, STICKER_FILTERS };
});
