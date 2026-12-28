#!/usr/bin/env node
// Builds engine/generated/analyzer.js from the seed analyzer that balatrohq.com ships to the browser.
//
// The site runs its Balatro seed simulator entirely client-side (inside its Next.js JS bundle).
// This script downloads that bundle, locates the simulator module + the data tables it needs,
// and writes them into one standalone file that works in Node and in browser Web Workers.
// It also writes a second copy with the "enhancement-gated" jokers unlocked (Glass Joker, Steel Joker,
// Stone Joker, Lucky Cat, Golden Ticket, Cavendish) so the finder can model owning e.g. a Glass card.
//
// Usage: node tools/build-engine.js
// The generated file is third-party code. Keep the credit in its header and in NOTICE.md.

'use strict';
const fs = require('fs');
const path = require('path');
const vm = require('vm');

const SITE = 'https://balatrohq.com';
const PAGE = SITE + '/tools/seed-analyzer/';
const OUT_DIR = path.join(__dirname, '..', 'engine', 'generated');
const OUT_FILE = path.join(OUT_DIR, 'analyzer.js');
const UA = 'Mozilla/5.0';
const GATED = ['Stone_Joker', 'Steel_Joker', 'Glass_Joker', 'Golden_Ticket', 'Lucky_Cat', 'Cavendish'];

// Drop-in replacement for the site's BigInt LuaJIT PRNG (TW223 / math.random) using 32-bit halves.
// Same constructor/random()/randint() behaviour; verified bit-for-bit against the original at build time.
const FAST_RNG_SRC = `var __FastRNG = (function () {
  var f64 = new Float64Array(1), u32 = new Uint32Array(f64.buffer);
  f64[0] = 1; var HI = u32[1] === 0x3ff00000 ? 1 : 0, LO = 1 - HI;
  var PI = Math.PI, EU = Math.E, TWO32 = 4294967296, TWO52 = 4503599627370496;
  function R(seed) {
    var a = seed, sh = [1, 6, 9, 17];
    for (var i = 0; i < 4; i++) {
      a = a * PI + EU;
      f64[0] = a;
      var lo = u32[LO], hi = u32[HI], n = (1 << sh[i]) >>> 0;
      if (hi === 0 && lo < n) lo = (lo + n) >>> 0;
      this['h' + i] = hi; this['l' + i] = lo;
    }
    for (var j = 0; j < 10; j++) this._step();
  }
  R.prototype._step = function () {
    var zh, zl, ah, al, sh, sl, bh, bl;
    // component 0: k1=31 k2=45 k3=1 k4=18
    zh = this.h0; zl = this.l0;
    ah = (((zh << 31) | (zl >>> 1)) ^ zh) >>> 0; al = ((zl << 31) ^ zl) >>> 0;
    sl = ah >>> 13; sh = 0;
    bl = (zl & 0xFFFFFFFE) >>> 0; bh = zh;
    zh = (sh ^ (((bh << 18) | (bl >>> 14)) >>> 0)) >>> 0; zl = (sl ^ ((bl << 18) >>> 0)) >>> 0;
    this.h0 = zh; this.l0 = zl; var rh = zh, rl = zl;
    // component 1: k1=19 k2=30 k3=6 k4=28
    zh = this.h1; zl = this.l1;
    ah = (((zh << 19) | (zl >>> 13)) ^ zh) >>> 0; al = ((zl << 19) ^ zl) >>> 0;
    sl = ((al >>> 30) | (ah << 2)) >>> 0; sh = ah >>> 30;
    bl = (zl & 0xFFFFFFC0) >>> 0; bh = zh;
    zh = (sh ^ (((bh << 28) | (bl >>> 4)) >>> 0)) >>> 0; zl = (sl ^ ((bl << 28) >>> 0)) >>> 0;
    this.h1 = zh; this.l1 = zl; rh ^= zh; rl ^= zl;
    // component 2: k1=24 k2=48 k3=9 k4=7
    zh = this.h2; zl = this.l2;
    ah = (((zh << 24) | (zl >>> 8)) ^ zh) >>> 0; al = ((zl << 24) ^ zl) >>> 0;
    sl = ah >>> 16; sh = 0;
    bl = (zl & 0xFFFFFE00) >>> 0; bh = zh;
    zh = (sh ^ (((bh << 7) | (bl >>> 25)) >>> 0)) >>> 0; zl = (sl ^ ((bl << 7) >>> 0)) >>> 0;
    this.h2 = zh; this.l2 = zl; rh ^= zh; rl ^= zl;
    // component 3: k1=21 k2=39 k3=17 k4=8
    zh = this.h3; zl = this.l3;
    ah = (((zh << 21) | (zl >>> 11)) ^ zh) >>> 0; al = ((zl << 21) ^ zl) >>> 0;
    sl = ah >>> 7; sh = 0;
    bl = (zl & 0xFFFE0000) >>> 0; bh = zh;
    zh = (sh ^ (((bh << 8) | (bl >>> 24)) >>> 0)) >>> 0; zl = (sl ^ ((bl << 8) >>> 0)) >>> 0;
    this.h3 = zh; this.l3 = zl; rh ^= zh; rl ^= zl;
    this.rh = rh >>> 0; this.rl = rl >>> 0;
  };
  R.prototype.random = function () { this._step(); return ((this.rh & 0xFFFFF) * TWO32 + this.rl) / TWO52; };
  R.prototype.randint = function (lo, hi) { return Math.floor(this.random() * (hi - lo + 1)) + lo; };
  return R;
})();`;

// Replace `class X{_step(){...}...}` (the BigInt PRNG) with `class X extends __FastRNG{}`.
// ---------- deck & stake support ----------
// The site always simulates Red Deck on White Stake. Its simulator is a port of Immolate's analyzer
// (github.com/SpectralPack/Immolate), which knows decks and stakes. These patches put that back:
//   * shop odds: jokers 20, tarots 4 (9.6 with Tarot Merchant), planets 4 (9.6 with Planet Merchant),
//     spectrals 2 on Ghost Deck (Immolate get_shop_instance / next_shop_item)
//   * starting vouchers: Magic = Crystal Ball, Nebula = Telescope, Zodiac = Tarot Merchant + Planet
//     Merchant + Overstock. They count as bought, so their upgrades can show up from ante 1
//   * Telescope (Nebula): a Celestial pack's first card is the planet for your most played hand. The game
//     forces that card without drawing from the pack's random stream, so the other cards shift by one
//   * stake stickers on shop / Buffoon-pack jokers: Eternal from Black Stake, Perishable from Orange,
//     Rental from Gold, using the game's own streams (etperpoll / packetper, ssjr / packssjr)
// With the default Red Deck + White Stake every patch reduces to the original arithmetic, and the build
// checks that bit for bit against the site's own code.
const DECK_SRC = `var __DECK_RULES = {
  'Red Deck': {}, 'Blue Deck': {}, 'Yellow Deck': {}, 'Green Deck': {}, 'Black Deck': {},
  'Magic Deck': { vouchers: ['Crystal_Ball'] },
  'Nebula Deck': { vouchers: ['Telescope'] },
  'Ghost Deck': { spectralRate: 2 },
  'Abandoned Deck': {}, 'Checkered Deck': {},
  'Zodiac Deck': { vouchers: ['Tarot_Merchant', 'Planet_Merchant', 'Overstock'] },
  'Painted Deck': {}, 'Anaglyph Deck': {}, 'Plasma Deck': {}, 'Erratic Deck': {}
};
function __deckRules(name) {
  var d = __DECK_RULES[name] || {}, v = d.vouchers || [];
  return { vouchers: v, spectralRate: d.spectralRate || 0, telescope: v.indexOf('Telescope') >= 0 };
}
var __STAKES = ['White Stake', 'Red Stake', 'Green Stake', 'Black Stake', 'Blue Stake', 'Purple Stake', 'Orange Stake', 'Gold Stake'];
function __stakeLevel(s) {
  if (typeof s === 'number') return Math.max(1, Math.min(8, Math.floor(s) || 1));
  var i = __STAKES.indexOf(s);
  return i >= 0 ? i + 1 : 1;
}
var __HAND_PLANETS = { 'High Card': 'Pluto', 'Pair': 'Mercury', 'Two Pair': 'Uranus', 'Three of a Kind': 'Venus', 'Straight': 'Saturn',
  'Flush': 'Jupiter', 'Full House': 'Earth', 'Four of a Kind': 'Mars', 'Straight Flush': 'Neptune' };
function __handPlanet(h) { return __HAND_PLANETS[h] || 'Mercury'; }
var __NO_ETERNAL = new Set(['Gros_Michel', 'Ice_Cream', 'Cavendish', 'Luchador', 'Turtle_Bean', 'Diet_Cola', 'Popcorn', 'Ramen', 'Seltzer', 'Mr_Bones', 'Invisible_Joker']);
var __NO_PERISH = new Set(['Ceremonial_Dagger', 'Ride_the_Bus', 'Runner', 'Constellation', 'Green_Joker', 'Red_Card', 'Madness', 'Square_Joker',
  'Vampire', 'Rocket', 'Obelisk', 'Lucky_Cat', 'Flash_Card', 'Spare_Trousers', 'Castle', 'Wee_Joker']);
function __wst(o, s) { if (s && s.length) o.stickers = s; return o; }
`;

const DECK_EDITS = [
  // options: { deck, stake, telescopeHand }
  ['let{antes:a=8,shopCount:r=8}=arguments.length>1&&void 0!==arguments[1]?arguments[1]:{}',
    'let __opt=arguments.length>1&&void 0!==arguments[1]?arguments[1]:{},{antes:a=8,shopCount:r=8}=__opt,__deck=__deckRules(__opt.deck),__stake=__stakeLevel(__opt.stake),__tele=__deck.telescope?__handPlanet(__opt.telescopeHand):null'],
  // starting vouchers count as bought (same bookkeeping as the analyzer's own voucher activation) + sticker roller
  ['let k=new Set,h=!1;',
    'let k=new Set,h=!1;for(const __v of __deck.vouchers){let __i=J.indexOf(__v);k.add(__v),u.add(__v),__i%2==1?k.add(J[__i-1]):u.delete(J[__i+1])}'
    + 'function __stk(__pk,__a,__j){let __p=t((__pk?"packetper":"etperpoll")+__a),__s=[];__stake>=4&&__p>.7&&!__NO_ETERNAL.has(__j)&&__s.push("Eternal");'
    + '__stake>=7&&__p>.4&&__p<=.7&&!__NO_PERISH.has(__j)&&__s.push("Perishable");__stake>=8&&t((__pk?"packssjr":"ssjr")+__a)>.7&&__s.push("Rental");return __s}'],
  // shop odds from deck + owned vouchers (Red Deck: 20+4+4+0 = 28, exactly the original)
  ['let a=28*t("cdt"+e);return a<20?{type:"joker",...v("Shop",e)}:a<24?{type:"tarot",value:I("Shop",e,!1)}:{type:"planet",value:x("Shop",e,!1)}',
    'let __tr=k.has("Tarot_Tycoon")?32:k.has("Tarot_Merchant")?9.6:4,__pr=k.has("Planet_Tycoon")?32:k.has("Planet_Merchant")?9.6:4,a=(20+__tr+__pr+__deck.spectralRate)*t("cdt"+e);'
    + 'return a<20?{type:"joker",...v("Shop",e)}:a<20+__tr?{type:"tarot",value:I("Shop",e,!1)}:a<20+__tr+__pr?{type:"planet",value:x("Shop",e,!1)}:{type:"spectral",value:_("Spectral",w.Shop,e,S)}'],
  // stickers for shop and Buffoon-pack jokers
  ['function v(e,a){let r=function(e,a){let r=t("rarity"+a+w[e]);',
    'function v(e,a){let __j=__v0(e,a);"Shop"!==e&&"Buffoon"!==e||__stake<4||(__j.stickers=__stk("Buffoon"===e,a,__j.joker));return __j}function __v0(e,a){let r=function(e,a){let r=t("rarity"+a+w[e]);'],
  ['"joker"===a.type?s.push(Y(a.joker,a.edition)):s.push(U(a.value))',
    '"joker"===a.type?s.push(__wst(Y(a.joker,a.edition),a.stickers)):s.push(U(a.value))'],
  ['"Buffoon"===r?l.map(e=>Y(e.joker,e.edition))',
    '"Buffoon"===r?l.map(e=>__wst(Y(e.joker,e.edition),e.stickers))'],
  // Telescope: first Celestial card forced, without consuming the pack's random draws
  ['else if("Celestial"===r){for(let e=0;e<o;e++){let e=x("Celestial",a,!0);l.push(e),u.add(e)}for(let e of l)u.delete(e)}',
    'else if("Celestial"===r){for(let __i=0;__i<o;__i++){let e=0===__i&&__tele?__tele:x("Celestial",a,!0);l.push(e),u.add(e)}for(let e of l)u.delete(e)}'],
];

function deckPatch(src) {
  let out = src;
  for (const [from, to] of DECK_EDITS) {
    const n = out.split(from).length - 1;
    if (n !== 1) { log(`  deck patch: expected 1 match, found ${n}: ${from.slice(0, 70)}...`); return null; }
    out = out.replace(from, () => to);
  }
  return out;
}

function fastPatch(src) {
  if (!src) return null;
  const m = src.match(/class ([A-Za-z_$][\w$]*)\{_step\(\)\{/);
  if (!m) return null;
  const open = m.index + m[0].indexOf('{');
  let depth = 0, i = open;
  for (; i < src.length; i++) {
    if (src[i] === '{') depth++;
    else if (src[i] === '}' && --depth === 0) break;
  }
  return src.slice(0, m.index) + `class ${m[1]} extends __FastRNG{}` + src.slice(i + 1);
}

async function get(url) {
  const res = await fetch(url, { headers: { 'User-Agent': UA } });
  if (!res.ok) throw new Error(`GET ${url} -> HTTP ${res.status}`);
  return res.text();
}

function log(msg) { process.stdout.write(msg + '\n'); }

async function main() {
  log(`Fetching ${PAGE}`);
  const html = await get(PAGE);
  const chunkPaths = [...new Set([...html.matchAll(/\/_next\/static\/chunks\/[^"'\s]+?\.js/g)].map(m => m[0]))];
  if (!chunkPaths.length) throw new Error('No JS chunks found on the page; the site layout may have changed.');
  log(`Found ${chunkPaths.length} script chunks, downloading...`);

  // Collect webpack module factories from every chunk without executing any module code.
  const factories = {};
  await Promise.all(chunkPaths.map(async p => {
    const url = SITE + p.split('/').map(s => encodeURIComponent(decodeURIComponent(s))).join('/');
    let src;
    try { src = await get(url); } catch (e) { log(`  skip ${p}: ${e.message}`); return; }
    const sandbox = { self: { webpackChunk_N_E: [] } };
    sandbox.window = sandbox.self; sandbox.globalThis = sandbox.self;
    try { vm.runInNewContext(src, sandbox, { timeout: 2000 }); } catch (e) { /* runtime/polyfill chunks touch the DOM; ignore */ }
    for (const chunk of sandbox.self.webpackChunk_N_E) {
      if (!Array.isArray(chunk) || typeof chunk[1] !== 'object') continue;
      for (const [id, f] of Object.entries(chunk[1])) if (typeof f === 'function') factories[id] = f;
    }
  }));

  // The simulator module contains Balatro's pseudohash constant and the shopCount option.
  const mainId = Object.keys(factories).find(id => {
    const s = factories[id].toString();
    return s.includes('1.1239285023') && s.includes('shopCount');
  });
  if (!mainId) throw new Error('Could not find the seed simulator module in the site bundle.');
  log(`Simulator module: ${mainId}`);

  // Resolve static dependencies: (e,a,r)=>{ ... r(1234) ... }
  const needed = new Set();
  (function walk(id) {
    if (needed.has(id)) return;
    if (!factories[id]) { log(`  note: reference to module ${id} not found in bundle (probably not a real dependency)`); return; }
    needed.add(id);
    const s = factories[id].toString();
    const params = (s.match(/^\s*(?:function\s*)?\(([^)]*)\)/) || s.match(/^\s*([A-Za-z_$][\w$]*)\s*=>/) || [])[1];
    const reqName = params ? params.split(',').map(x => x.trim())[2] : null;
    if (!reqName) return;
    const re = new RegExp(`(?<![\\w$.])${reqName.replace(/\$/g, '\\$')}\\((\\d+)\\)`, 'g');
    for (const m of s.matchAll(re)) walk(m[1]);
  })(mainId);
  log(`Modules needed: ${[...needed].join(', ')}`);

  // Run the modules to identify exports by behaviour.
  const req = makeRequire(factories);
  const mainExports = req(mainId);
  let analyzeKey = null, normalizeKey = null;
  for (const k of Object.keys(mainExports)) {
    const fn = mainExports[k];
    if (typeof fn !== 'function') continue;
    try {
      const r = fn('73', { antes: 1, shopCount: 2 });
      if (Array.isArray(r) && r[0] && Array.isArray(r[0].shop)) { analyzeKey = k; continue; }
    } catch (e) { /* not it */ }
    try { if (fn('x10o') === 'X1OO') normalizeKey = k; } catch (e) { /* not it */ }
  }
  if (!analyzeKey) throw new Error('Could not identify the analyze() export.');
  log(`analyze export: ${analyzeKey}, normalize export: ${normalizeKey || '(none, using built-in)'}`);

  // Identify data tables among the dependencies.
  const dataIds = { jokers: null, consumables: null, vouchers: null };
  for (const id of needed) {
    if (id === mainId) continue;
    const ex = req(id);
    if (!Array.isArray(ex) || !ex.length) continue;
    if (ex[0].rarity !== undefined) dataIds.jokers = id;
    else if (ex[0].type !== undefined) dataIds.consumables = id;
    else if (ex[0].tier !== undefined || /^v_/.test(ex[0].key || '')) dataIds.vouchers = id;
  }
  log(`Data tables: ${JSON.stringify(dataIds)}`);

  // Tags and bosses live inside the simulator source.
  let mainSrc = factories[mainId].toString();
  const deckSrc = deckPatch(mainSrc);
  if (deckSrc) { mainSrc = deckSrc; log('Deck & stake support patched in.'); }
  else log('WARNING: the simulator changed shape; deck & stake options are disabled (Red Deck / White Stake only).');
  const stringArrays = [...mainSrc.matchAll(/\[(?:"[A-Za-z0-9_]+",?)+\]/g)].map(m => ({ start: m.index, text: m[0], items: JSON.parse(m[0]) }));
  const tagArr = stringArrays.filter(a => a.items.every(t => /_Tag$/.test(t))).sort((x, y) => y.items.length - x.items.length)[0];
  const tags = tagArr ? tagArr.items.map(t => t.replace(/_/g, ' ')) : [];
  const bosses = [...mainSrc.matchAll(/\["(bl_[a-z_]+)","([^"]+)",(\d+),(!0|!1),"([^"]*)"\]/g)]
    .map(m => ({ key: m[1], name: m[2], minAnte: Number(m[3]), showdown: m[4] === '!0', effect: m[5] }));
  log(`Tags: ${tags.length}, bosses: ${bosses.length}`);

  // Make the gated-jokers-unlocked variant: drop gated names from the initial exclusion list.
  // The exclusion list is the one array that mixes secret planets with gated jokers.
  let gatedSrc = null;
  const excl = stringArrays.find(a => a.items.includes('Planet_X') && a.items.includes('Glass_Joker'));
  if (excl) {
    const missing = GATED.filter(g => !excl.items.includes(g));
    if (missing.length) log(`WARNING: gated jokers not found in exclusion list: ${missing.join(', ')}`);
    const kept = excl.items.filter(n => !GATED.includes(n));
    gatedSrc = mainSrc.slice(0, excl.start) + JSON.stringify(kept) + mainSrc.slice(excl.start + excl.text.length);
  } else {
    log('WARNING: could not find the gated-joker exclusion list; Glass Joker & co. will never appear.');
  }

  // Write the standalone engine (first with the fast PRNG, verified against the original below).
  const render = fast => {
    const mainOut = fast ? fastPatch(mainSrc) : mainSrc;
    const gatedOut = fast ? fastPatch(gatedSrc) : gatedSrc;
    const factoryEntries = [...needed].map(id => `  ${JSON.stringify(id)}: ${id === mainId ? mainOut : factories[id].toString()}`).join(',\n');
    return `/* AUTO-GENERATED by tools/build-engine.js on ${new Date().toISOString()}
 * Source: ${PAGE} (the seed simulator that site runs in your browser).
 * Made by Balatro HQ (https://balatrohq.com), based on Immolate by SpectralPack. See NOTICE.md. Re-run "npm run setup" to refresh.
 */
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.BalatroEngine = factory();
})(typeof self !== 'undefined' ? self : this, function () {
${fast ? FAST_RNG_SRC : ''}
${DECK_SRC}
var FACTORIES = {
${factoryEntries}
};
var GATED_MAIN = ${gatedOut || 'null'};
function makeRequire(factories) {
  var cache = {};
  function req(id) {
    if (cache[id]) return cache[id].exports;
    var m = cache[id] = { exports: {} };
    factories[id].call(m.exports, m, m.exports, req);
    return m.exports;
  }
  req.d = function (e, defs) { for (var k in defs) if (!Object.prototype.hasOwnProperty.call(e, k)) Object.defineProperty(e, k, { enumerable: true, get: defs[k] }); };
  req.n = function (m) { var g = m && m.__esModule ? function () { return m.default; } : function () { return m; }; req.d(g, { a: g }); return g; };
  req.r = function (e) { Object.defineProperty(e, '__esModule', { value: true }); };
  req.o = function (o, p) { return Object.prototype.hasOwnProperty.call(o, p); };
  return req;
}
var MAIN = ${JSON.stringify(mainId)};
var base = makeRequire(FACTORIES);
var gatedFactories = Object.assign({}, FACTORIES);
if (GATED_MAIN) gatedFactories[MAIN] = GATED_MAIN;
var gated = makeRequire(gatedFactories);
var A = base(MAIN), AG = gated(MAIN);
function normalizeSeed(s) {
  ${normalizeKey ? `return A[${JSON.stringify(normalizeKey)}](s);` : `return String(s || '').toUpperCase().replace(/0/g, 'O').replace(/[^A-Z1-9]/g, '').slice(0, 8);`}
}
return {
  builtAt: ${JSON.stringify(new Date().toISOString())},
  source: ${JSON.stringify(PAGE)},
  fastRng: ${fast ? 'true' : 'false'},
  hasGatedVariant: ${gatedSrc ? 'true' : 'false'},
  hasDeckSupport: ${deckSrc ? 'true' : 'false'},
  decks: ${deckSrc ? 'Object.keys(__DECK_RULES)' : "['Red Deck']"},
  stakes: ${deckSrc ? '__STAKES.slice()' : "['White Stake']"},
  hands: Object.keys(__HAND_PLANETS),
  gatedJokers: ${JSON.stringify(GATED.map(g => g.replace(/_/g, ' ')))},
  analyze: function (seed, opts) { return A[${JSON.stringify(analyzeKey)}](seed, opts); },
  analyzeWithGated: function (seed, opts) { return AG[${JSON.stringify(analyzeKey)}](seed, opts); },
  normalizeSeed: normalizeSeed,
  data: {
    jokers: ${dataIds.jokers ? `base(${JSON.stringify(dataIds.jokers)}).map(function (j) { return { name: j.name, rarity: j.rarity, effect: j.effect }; })` : '[]'},
    consumables: ${dataIds.consumables ? `base(${JSON.stringify(dataIds.consumables)}).map(function (c) { return { name: c.name, type: c.type, effect: c.effect }; })` : '[]'},
    vouchers: ${dataIds.vouchers ? `base(${JSON.stringify(dataIds.vouchers)}).map(function (v) { return { name: v.name, effect: v.effect }; })` : '[]'},
    tags: ${JSON.stringify(tags)},
    bosses: ${JSON.stringify(bosses)}
  }
};
});
`;
  };

  fs.mkdirSync(OUT_DIR, { recursive: true });
  const load = () => { delete require.cache[require.resolve(OUT_FILE)]; return require(OUT_FILE); };
  let E = null;
  if (fastPatch(mainSrc)) {
    fs.writeFileSync(OUT_FILE, render(true));
    E = load();
    // Bit-exact check of the fast PRNG against the site's original code.
    const orig = mainExports[analyzeKey];
    const seeds = [];
    for (let i = 1; i <= 250; i++) seeds.push(String(i));
    let x = 12345;
    const rnd = () => (x = (x * 1103515245 + 12345) % 2147483648) / 2147483648;
    for (let i = 0; i < 250; i++) { let s = ''; for (let k = 0; k < 8; k++) s += '123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'[Math.floor(rnd() * 35)]; seeds.push(s); }
    let bad = null;
    for (const s of seeds) {
      if (JSON.stringify(orig(s, { antes: 8, shopCount: 20 })) !== JSON.stringify(E.analyze(s, { antes: 8, shopCount: 20 }))) { bad = s; break; }
    }
    if (bad) {
      log(`WARNING: fast PRNG differs from the original on seed ${bad}; using the original (slower) PRNG.`);
      E = null;
    } else {
      const t1 = Date.now(); for (const s of seeds.slice(0, 100)) orig(s, { antes: 4, shopCount: 6 });
      const t2 = Date.now(); for (const s of seeds.slice(0, 100)) E.analyze(s, { antes: 4, shopCount: 6 });
      const t3 = Date.now();
      log(`Fast PRNG verified identical on ${seeds.length} seeds x 8 antes (${((t2 - t1) / Math.max(1, t3 - t2)).toFixed(1)}x faster).`);
    }
  }
  if (!E) { fs.writeFileSync(OUT_FILE, render(false)); E = load(); }
  log(`Wrote ${path.relative(process.cwd(), OUT_FILE)} (${(fs.statSync(OUT_FILE).size / 1024).toFixed(0)} KB)`);

  // Self-test the generated file.
  const checks = [];
  const s73 = E.analyze('73', { antes: 1, shopCount: 2 })[0].shop.map(c => c.name).join(' | ');
  checks.push(['seed 73 ante 1 shop = "Jupiter | Clever Joker"', s73 === 'Jupiter | Clever Joker', s73]);
  const s139 = E.analyze('139', { antes: 1, shopCount: 2 })[0].shop[1].name;
  checks.push(['seed 139 ante 1 slot 2 = Madness', s139 === 'Madness', s139]);
  let gBase = 0, gUnl = 0;
  for (let i = 1; i <= 300; i++) {
    for (const a of E.analyze(String(i), { antes: 4, shopCount: 6 })) gBase += a.shop.filter(c => c.name === 'Glass Joker').length;
    for (const a of E.analyzeWithGated(String(i), { antes: 4, shopCount: 6 })) gUnl += a.shop.filter(c => c.name === 'Glass Joker').length;
  }
  checks.push(['Glass Joker hidden in site mode', gBase === 0, gBase]);
  checks.push(['Glass Joker appears in unlocked mode', gUnl > 0, gUnl]);
  const names = new Set(E.data.jokers.map(j => j.name).concat(E.data.consumables.map(c => c.name)));
  const unknown = new Set();
  for (let i = 1; i <= 150; i++) for (const a of E.analyzeWithGated(String(i), { antes: 8, shopCount: 12 })) {
    for (const c of a.shop) if (!names.has(c.name)) unknown.add(c.name);
    for (const p of a.packs) for (const c of p.cards || []) if (c.kind !== 'card' && !names.has(c.name)) unknown.add(c.name);
  }
  checks.push(['all generated item names are in the catalog', unknown.size === 0, [...unknown].join(', ') || 'ok']);
  if (deckSrc) {
    // Deck/stake sanity: default options must equal no options; Ghost Deck shops get spectrals; Zodiac shops
    // get more consumables; stickers only from Black Stake up.
    const count = (opts, pred) => { let n = 0; for (let i = 1; i <= 200; i++) for (const a of E.analyze(String(i), Object.assign({ antes: 4, shopCount: 10 }, opts))) n += a.shop.filter(pred).length; return n; };
    const same = JSON.stringify(E.analyze('7974', { antes: 8, shopCount: 20 })) === JSON.stringify(E.analyze('7974', { antes: 8, shopCount: 20, deck: 'Red Deck', stake: 'White Stake' }));
    checks.push(['explicit Red Deck / White Stake = default', same, same]);
    const spec = count({ deck: 'Ghost Deck' }, c => c.kind === 'spectral'), specRed = count({}, c => c.kind === 'spectral');
    checks.push(['Ghost Deck shops have spectral cards (~6.7%)', specRed === 0 && spec > 440 && spec < 630, `${spec} of 8000 (red: ${specRed})`]);
    const cons = count({ deck: 'Zodiac Deck' }, c => c.kind === 'tarot' || c.kind === 'planet'), consRed = count({}, c => c.kind === 'tarot' || c.kind === 'planet');
    checks.push(['Zodiac Deck shops have more tarots/planets (~49% vs ~29%)', cons > consRed * 1.4, `${cons} vs ${consRed}`]);
    const st = count({ stake: 'Gold Stake' }, c => !!c.stickers), stW = count({ stake: 'Blue Stake' }, c => c.stickers && c.stickers.includes('Perishable'));
    checks.push(['Gold Stake jokers get stickers; Blue Stake no perishables', st > 1000 && stW === 0, `${st} / ${stW}`]);
  }
  log('Self-test:');
  for (const [label, ok, got] of checks) log(`  ${ok ? 'PASS' : 'WARN'}  ${label}${ok ? '' : `  (got: ${got})`}`);
  log(`Catalog: ${E.data.jokers.length} jokers, ${E.data.consumables.length} consumables, ${E.data.vouchers.length} vouchers, ${E.data.tags.length} tags, ${E.data.bosses.length} bosses`);
}

function makeRequire(factories) {
  const cache = {};
  function req(id) {
    if (cache[id]) return cache[id].exports;
    const m = cache[id] = { exports: {} };
    factories[id].call(m.exports, m, m.exports, req);
    return m.exports;
  }
  req.d = (e, defs) => { for (const k in defs) if (!Object.prototype.hasOwnProperty.call(e, k)) Object.defineProperty(e, k, { enumerable: true, get: defs[k] }); };
  req.n = m => { const g = m && m.__esModule ? () => m.default : () => m; req.d(g, { a: g }); return g; };
  req.r = e => Object.defineProperty(e, '__esModule', { value: true });
  req.o = (o, p) => Object.prototype.hasOwnProperty.call(o, p);
  return req;
}

main().catch(e => { console.error('Build failed:', e.message); process.exit(1); });
