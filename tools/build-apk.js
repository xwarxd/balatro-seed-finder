#!/usr/bin/env node
// Builds the Android app (mobile/) and copies the release APK to your Downloads folder.
//   node tools/build-apk.js            sync engine + build + copy
//   node tools/build-apk.js --sync     only copy the engine files into mobile/assets/engine
'use strict';
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const ROOT = path.join(__dirname, '..');
const MOBILE = path.join(ROOT, 'mobile');
const ASSETS = path.join(MOBILE, 'assets', 'engine');
const FILES = [
  ['engine/generated/analyzer.js', 'analyzer.js'],
  ['engine/finder.js', 'finder.js'],
  ['engine/coordinator.js', 'coordinator.js'],
];

function sync() {
  for (const [from] of FILES) {
    if (!fs.existsSync(path.join(ROOT, from))) {
      console.error(`Missing ${from}. Run "npm run setup" first.`);
      process.exit(1);
    }
  }
  fs.mkdirSync(ASSETS, { recursive: true });
  for (const [from, to] of FILES) fs.copyFileSync(path.join(ROOT, from), path.join(ASSETS, to));
  console.log(`Engine copied into ${path.relative(ROOT, ASSETS)}`);
}

// Finds the flutter executable ourselves: a stray quote in PATH (common on Windows) stops cmd.exe from finding it.
function findFlutter() {
  if (process.env.FLUTTER) return process.env.FLUTTER;
  const exts = process.platform === 'win32' ? ['.bat', '.cmd', '.exe'] : [''];
  for (const dir of (process.env.PATH || '').split(path.delimiter)) {
    const d = dir.replace(/"/g, '').trim();
    if (!d) continue;
    for (const e of exts) {
      const f = path.join(d, 'flutter' + e);
      if (fs.existsSync(f)) return f;
    }
  }
  return 'flutter';
}

function run(cmd, args) {
  console.log(`> ${cmd} ${args.join(' ')}`);
  const win = process.platform === 'win32';
  const r = spawnSync(win ? `"${cmd}"` : cmd, args, { cwd: MOBILE, stdio: 'inherit', shell: win });
  if (r.status !== 0) { console.error(`${cmd} failed (exit ${r.status}).`); process.exit(r.status || 1); }
}

sync();
if (process.argv.includes('--sync')) process.exit(0);

const flutter = findFlutter();
run(flutter, ['pub', 'get']);
run(flutter, ['build', 'apk', '--release']);

const apk = path.join(MOBILE, 'build', 'app', 'outputs', 'flutter-apk', 'app-release.apk');
const version = (fs.readFileSync(path.join(MOBILE, 'pubspec.yaml'), 'utf8').match(/^version:\s*([^\s+]+)/m) || [])[1] || 'dev';
const dest = path.join(os.homedir(), 'Downloads', `BalatroSeedFinder-${version}.apk`);
fs.copyFileSync(apk, dest);
console.log(`\nAPK: ${dest} (${(fs.statSync(dest).size / 1048576).toFixed(1)} MB)`);
