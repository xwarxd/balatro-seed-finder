#!/usr/bin/env node
// Command-line seed search. Run with --help for usage.
'use strict';
const fs = require('fs');
const os = require('os');
const path = require('path');
const { Worker } = require('worker_threads');

const ROOT = path.join(__dirname, '..');
const ENGINE = path.join(ROOT, 'engine', 'generated', 'analyzer.js');
const SeedFinder = require(path.join(ROOT, 'engine', 'finder.js'));
const { createCoordinator } = require(path.join(ROOT, 'engine', 'coordinator.js'));

const HELP = `
Balatro seed finder (CLI)

  node cli/search.js [query.json] [options]

Wants (repeat --want; each want is satisfied by ANY of its |-separated items):
  --want "DNA"                      DNA
  --want "Blueprint|Brainstorm"     Blueprint or Brainstorm
  --want "Madness @1.1"             ...by ante 1, shop visit 1 (the very first shop)
  --want "Perkeo @3"                ...by ante 3 (legendaries come from The Soul)
  --want "Blueprint #Negative"      ...with an edition: Foil, Holographic, Polychrome, Negative,
                                       edition (any edition), none (no edition)
  --want "DNA !"                    required, even when --min allows skipping some wants
  --want "Blueprint ~none"          no stickers (Eternal/Perishable/Rental); ~noperish = anything but Perishable

Rules:
  --ante N          default deadline for every want (default 4)
  --min K           seed must satisfy at least K wants (default: all)
  --rerolls R       rerolls you'd do per shop visit (default 0)
  --slots S         shop card slots: 2 (default), 3 with Overstock, 4 with Overstock Plus
  --no-shop --no-packs --no-vouchers --tags     where to look (tags = skip-blind tags, off by default)
  --gated MODE      realistic (default) | assume | never   (Glass Joker, Steel Joker, Stone Joker, Lucky Cat,
                    Golden Ticket, Cavendish need a matching card first)
  --avoid "The Needle"              reject seeds with this boss within --ante (repeatable)

Deck & stake:
  --deck "Ghost Deck"   Red (default), Blue, Yellow, Green, Black, Magic, Nebula, Ghost, Abandoned, Checkered,
                        Zodiac, Painted, Anaglyph, Plasma, Erratic. Changes shops for Ghost (spectrals),
                        Zodiac (more tarots/planets, 3 slots), Magic/Nebula/Zodiac (starting vouchers),
                        Nebula (Telescope) and Anaglyph (Double Tag after each Boss)
  --stake "Gold Stake"  White (default) ... Gold. Black+ adds Eternal, Orange+ Perishable, Gold Rental stickers
  --hand Flush          Nebula Deck: your most played hand (default Pair)

Seeds:
  --start N         numeric seeds start here (default 1); 0 becomes O like in the game
  --count N         how many seeds to check (default 1000000)
  --random          random 8-character seeds instead of 1,2,3,...
  --seeds "A,B,C"   check only these seeds
  --max N           stop after N matches (default 20)
  --threads N       worker threads (default: CPU count - 1)
  --json            print results as JSON
`;

function parseArgs(argv) {
  const a = { wants: [], avoid: [], seeds: null };
  for (let i = 0; i < argv.length; i++) {
    const t = argv[i], v = () => argv[++i];
    switch (t) {
      case '-h': case '--help': a.help = true; break;
      case '--want': a.wants.push(v()); break;
      case '--ante': a.ante = v(); break;
      case '--min': a.min = v(); break;
      case '--rerolls': a.rerolls = v(); break;
      case '--slots': a.slots = v(); break;
      case '--no-shop': a.noShop = true; break;
      case '--no-packs': a.noPacks = true; break;
      case '--no-vouchers': a.noVouchers = true; break;
      case '--tags': a.tags = true; break;
      case '--gated': a.gated = v(); break;
      case '--avoid': a.avoid.push(v()); break;
      case '--deck': a.deck = v(); break;
      case '--stake': a.stake = v(); break;
      case '--hand': a.hand = v(); break;
      case '--start': a.start = v(); break;
      case '--count': a.count = v(); break;
      case '--random': a.random = true; break;
      case '--seeds': a.seeds = v(); break;
      case '--max': a.max = v(); break;
      case '--threads': a.threads = v(); break;
      case '--json': a.json = true; break;
      default:
        if (t.startsWith('--')) throw new Error(`Unknown option ${t} (see --help)`);
        a.file = t;
    }
  }
  return a;
}

function parseWant(s) {
  const w = { any: [], edition: 'any', byAnte: null, byShop: null, required: false };
  let rest = String(s);
  rest = rest.replace(/@(\d+)(?:\.(\d))?/, (_, an, sh) => { w.byAnte = Number(an); if (sh) w.byShop = Number(sh); return ''; });
  rest = rest.replace(/#([A-Za-z]+)/, (_, ed) => { w.edition = ed.toLowerCase() === 'edition' || ed.toLowerCase() === 'none' ? ed.toLowerCase() : ed[0].toUpperCase() + ed.slice(1).toLowerCase(); return ''; });
  rest = rest.replace(/!/, () => { w.required = true; return ''; });
  rest = rest.replace(/~([A-Za-z]+)/, (_, st) => { w.stickers = /^none|no$/i.test(st) ? 'none' : /perish/i.test(st) ? 'notPerishable' : 'any'; return ''; });
  w.any = rest.split('|').map(x => x.trim()).filter(Boolean);
  return w;
}

function buildQuery(a) {
  let q = SeedFinder.defaults();
  if (a.file) q = Object.assign(q, JSON.parse(fs.readFileSync(a.file, 'utf8')));
  if (a.wants.length) q.wants = a.wants.map(parseWant);
  if (a.ante != null) q.maxAnte = Number(a.ante);
  if (a.min != null) q.minMatches = Number(a.min);
  if (a.rerolls != null) q.rerolls = Number(a.rerolls);
  if (a.slots != null) q.shopSlots = Number(a.slots);
  q.lookIn = Object.assign({}, q.lookIn);
  if (a.noShop) q.lookIn.shop = false;
  if (a.noPacks) q.lookIn.packs = false;
  if (a.noVouchers) q.lookIn.vouchers = false;
  if (a.tags) q.lookIn.tags = true;
  if (a.gated) q.gated = a.gated;
  if (a.avoid.length) q.avoidBosses = a.avoid;
  if (a.deck) q.deck = a.deck;
  if (a.stake) q.stake = a.stake;
  if (a.hand) q.telescopeHand = a.hand;
  q.seeds = Object.assign({}, q.seeds);
  if (a.random) q.seeds.mode = 'random';
  if (a.seeds) { q.seeds.mode = 'list'; q.seeds.list = a.seeds.split(/[\s,]+/).filter(Boolean); }
  if (a.start != null) { q.seeds.start = Number(a.start); if (!a.random && !a.seeds) q.seeds.mode = 'numeric'; }
  if (a.count != null) q.seeds.count = Number(a.count);
  if (a.max != null) q.maxResults = Number(a.max);
  return q;
}

function main() {
  let a;
  try { a = parseArgs(process.argv.slice(2)); } catch (e) { console.error(e.message); process.exit(2); }
  if (a.help || (!a.file && !a.wants.length && !a.avoid.length)) { console.log(HELP); process.exit(a.help ? 0 : 2); }
  if (!fs.existsSync(ENGINE)) { console.error('Engine not built yet. Run:  npm run setup'); process.exit(1); }
  const E = require(ENGINE);
  const query = buildQuery(a);
  const cq = SeedFinder.compile(query, E);
  if (cq.errors.length) { console.error(cq.errors.join('\n')); process.exit(2); }

  const threads = Math.max(1, Number(a.threads) || (os.availableParallelism ? os.availableParallelism() : os.cpus().length) - 1);
  const seedsDesc = query.seeds.mode === 'random' ? `${query.seeds.count} random seeds`
    : query.seeds.mode === 'list' ? `${query.seeds.list.length} listed seeds`
    : `seeds ${query.seeds.start}..${query.seeds.start + query.seeds.count - 1}`;
  console.error(`Searching ${seedsDesc} with ${threads} threads for ${cq.minMatches} of ${cq.wants.length} wants: ${cq.wants.map(w => `${w.label}${w.required ? '!' : ''} [by ante ${w.byAnte}${w.byShop ? ` shop ${w.byShop}` : ''}]`).join(', ') || '(none)'}`);
  if (cq.avoid.size) console.error(`Avoiding bosses through ante ${cq.q.maxAnte}: ${query.avoidBosses.join(', ')}`);
  if (cq.q.deck !== 'Red Deck' || cq.q.stake !== 'White Stake') console.error(`Deck: ${cq.q.deck}${cq.q.deck === 'Nebula Deck' ? ` (most played hand: ${cq.q.telescopeHand})` : ''}, stake: ${cq.q.stake}`);

  const workers = [];
  for (let i = 0; i < threads; i++) {
    const w = new Worker(path.join(__dirname, 'worker.js'));
    const adapter = { post: m => w.postMessage(m), terminate: () => w.terminate(), onMessage: null };
    w.on('message', m => adapter.onMessage && adapter.onMessage(m));
    w.on('error', e => adapter.onMessage && adapter.onMessage({ type: 'error', errors: [e.stack || String(e)] }));
    workers.push(adapter);
  }

  let lastLog = 0;
  const coord = createCoordinator({
    workers, query, batchSize: 100,
    onProgress: p => {
      const now = Date.now();
      if (now - lastLog < 3000) return;
      lastLog = now;
      const pos = p.mode === 'numeric' && p.frontier != null ? `, every seed below ${p.frontier} done` : '';
      console.error(`  ... checked ${p.checked.toLocaleString()} (${Math.round(p.rate)}/s${pos}), matches so far: ${p.found}`);
    },
    onError: errs => console.error('Error:\n' + errs.join('\n')),
    onDone: (results, stats) => {
      if (a.json) { console.log(JSON.stringify({ query, results, stats }, null, 2)); return; }
      const covered = query.seeds.mode === 'numeric' && stats.frontier != null && stats.frontier > query.seeds.start
        ? ` (every seed ${query.seeds.start}..${stats.frontier - 1} checked)` : '';
      console.log(`\nChecked ${stats.checked.toLocaleString()} seeds in ${stats.secs.toFixed(1)}s${covered}. ${results.length} match(es)${stats.reason === 'stopped' ? ' (stopped early)' : ''}:\n`);
      if (stats.skipped) console.log(`Skipped ${stats.skipped} unreadable seed(s): ${stats.skippedSeeds.join(', ')}\n`);
      results.forEach((r, i) => {
        console.log(`#${i + 1}  seed ${r.seed}   ${r.matched}/${r.total} wants   https://balatrohq.com/tools/seed-analyzer/?seed=${r.seed}`);
        for (const p of r.picks) console.log(`      ${p.want}  ->  ${p.got}  @ ${p.where}`);
        if (r.missing.length) console.log(`      missing: ${r.missing.join(', ')}`);
        for (const n of r.notes) console.log(`      note: ${n}`);
      });
      if (!results.length) console.log('No seeds matched. Try a later ante, rerolls, a lower --min, or more seeds.');
    },
  });
  process.on('SIGINT', () => { console.error('\nStopping...'); coord.stop(); });
  coord.start();
}

main();
