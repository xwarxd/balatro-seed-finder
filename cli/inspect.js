#!/usr/bin/env node
// Print a seed's shops, packs, vouchers, tags and bosses ante by ante, the way the finder sees them.
//   node cli/inspect.js <seed> [--antes N] [--rerolls R] [--slots S] [--gated realistic|assume|never]
//                       [--deck "Ghost Deck"] [--stake "Gold Stake"] [--hand Flush] [--want "X|Y"]...
'use strict';
const fs = require('fs');
const path = require('path');
const ROOT = path.join(__dirname, '..');
const ENGINE = path.join(ROOT, 'engine', 'generated', 'analyzer.js');
const SeedFinder = require(path.join(ROOT, 'engine', 'finder.js'));

const USAGE = 'Usage: node cli/inspect.js <seed> [--antes N] [--rerolls R] [--slots S] [--gated realistic|assume|never] [--deck "Ghost Deck"] [--stake "Gold Stake"] [--hand Flush] [--want "X|Y"]...';
const args = process.argv.slice(2);
if (!args.length || args.includes('--help')) {
  console.log(USAGE);
  process.exit(0);
}
if (!fs.existsSync(ENGINE)) { console.error('Engine not built yet. Run:  npm run setup'); process.exit(1); }
const E = require(ENGINE);
const q = SeedFinder.defaults();
let seed = null;
for (let i = 0; i < args.length; i++) {
  const t = args[i];
  if (t === '--antes') q.maxAnte = Number(args[++i]);
  else if (t === '--rerolls') q.rerolls = Number(args[++i]);
  else if (t === '--slots') q.shopSlots = Number(args[++i]);
  else if (t === '--gated') q.gated = args[++i];
  else if (t === '--deck') q.deck = args[++i];
  else if (t === '--stake') q.stake = args[++i];
  else if (t === '--hand') q.telescopeHand = args[++i];
  else if (t === '--want') q.wants.push({ any: args[++i].split('|').map(s => s.trim()) });
  else seed = t;
}
seed = E.normalizeSeed(seed);
const cq = SeedFinder.compile(q, E);
const realErrors = cq.errors.filter(e => !/Add at least one want/.test(e));
if (realErrors.length) { console.error(realErrors.join('\n')); process.exit(2); }
if (!seed) { console.error('Enter a seed (letters and numbers, up to 8).'); process.exit(2); }
const d = SeedFinder.describe(seed, cq, E);

const fmt = it => !it ? '?' : (it.spawn ? `The Soul -> ${it.spawn}${it.spawnEdition ? ` [${it.spawnEdition}]` : ''}` : it.name + (it.edition ? ` [${it.edition}]` : '') + (it.stickers ? ` <${it.stickers.join(', ')}>` : ''))
  + (it.note ? `  {${it.note}${it.orig ? `; otherwise ${it.orig.name}` : ''}}` : '');
const mark = p => p ? `   <== ${p.join(', ')}` : '';
console.log(`Seed ${seed}   https://balatrohq.com/tools/seed-analyzer/?seed=${seed}`);
console.log(`(${d.deck.name}, ${d.stake}${d.telescopeHand ? `, most played hand ${d.telescopeHand}` : ''}; no skips; ${cq.q.rerolls} reroll(s) per visit; ${cq.q.shopSlots} shop slots; gated jokers: ${cq.q.gated})`);
if (d.deck.changes) console.log(`${d.deck.name}: ${d.deck.changes}`);
if (d.deck.name !== 'Red Deck' || d.stake !== 'White Stake') console.log('(balatrohq.com always shows Red Deck / White Stake, so its page will differ.)');
console.log('');
for (const A of d.antes) {
  const bonus = A.bonusTag ? `   + ${A.bonusTag.name} from ${A.bonusTag.from}${mark(A.bonusTag.picked)}` : '';
  console.log(`ANTE ${A.ante}   boss: ${A.boss ? A.boss.name : '?'}${A.bossAvoided ? ' (AVOIDED)' : ''}   voucher: ${A.voucher}${mark(A.voucherPicked)}   skip tags: ${A.tags.map(t => t.name).join(' / ')}${bonus}`);
  for (const v of A.visits) {
    console.log(`  Shop ${v.visit} (${v.label})`);
    const byReroll = {};
    for (const s of v.slots) (byReroll[s.reroll] = byReroll[s.reroll] || []).push(s);
    for (const r of Object.keys(byReroll)) {
      console.log(`    ${r === '0' ? 'cards   ' : `reroll ${r}`}: ${byReroll[r].map(s => fmt(s.item) + mark(s.picked)).join('  |  ')}`);
    }
    for (const p of v.packs) console.log(`    ${p.label}: ${p.items.map(fmt).join(', ')}${mark(p.picked)}`);
  }
}
const g = Object.entries(d.gates);
if (g.length) {
  console.log('\nEarliest unlock for gated jokers:');
  for (const [k, v] of g) console.log(`  ${SeedFinder.GATES[k].label} -> ${v.how}`);
}
if (d.evaluation) {
  const ev = d.evaluation;
  console.log(`\nWants satisfied: ${ev.matched}/${ev.total}${ev.missing.length ? `   missing: ${ev.missing.join(', ')}` : ''}`);
}
