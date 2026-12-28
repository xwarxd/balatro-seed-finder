# Balatro Seed Finder

Search Balatro seeds for any combination of things you want early in a run: jokers (with editions), legendaries from The Soul, tarot/planet/spectral cards, vouchers and skip tags. You can also reject seeds with bosses you hate. It has a web page and a command-line tool, and everything runs on your own computer.

The simulation comes from [balatrohq.com's seed analyzer](https://balatrohq.com/tools/seed-analyzer/), which runs entirely in the browser. `npm run setup` downloads that code and pulls out just the seed engine. The finder adds the search on top.

## Setup (once)

Requires [Node.js](https://nodejs.org) 18 or newer.

```
npm run setup
```

This creates `engine/generated/analyzer.js` and runs self-tests. Run it again if the site updates its analyzer. The generated file is third-party code. See [NOTICE.md](../NOTICE.md).

## Web UI

```
npm start
```

Then open http://localhost:5177/.

- **Wants:** type a name and pick it from the list. Add several items to one want to accept any of them, like "Blueprint or Brainstorm". Each want can have an edition (e.g. Negative), its own deadline (e.g. "by ante 1, shop 1" means the very first shop) and a **required** flag.
- **Rules:**
  - **Need at least K of N wants:** e.g. 2 of 3.
  - **Within ante:** the default deadline for every want.
  - **Rerolls per shop:** how many times you're willing to reroll in each shop.
  - **Shop card slots:** 2 normally; 3 or 4 if you buy Overstock or Overstock Plus.
  - **Look in:** where to search (shop cards, packs, vouchers, skip tags).
  - **Gated jokers:** how to treat Glass Joker and the other jokers that need a card first (see below).
  - **Avoid bosses:** reject seeds that have these bosses by your ante limit.
- **Seeds:**
  - **Numbers 1, 2, 3…:** results come back in order, so the first match is the lowest seed.
  - **Random:** random 8-character seeds, like the game's.
  - **My list:** paste in seeds to check.
- Click a result to see every shop, pack, voucher, tag and boss through your ante limit. What the finder picked is highlighted. Use **Inspect** to look at any seed.
- **Save query** downloads the query as JSON for the command-line tool.

## Android app

`mobile/` is a Flutter app with the same finder: a native phone UI with the engine running in a hidden WebView, so it gets a JIT and one worker per CPU core. Everything stays on the phone.

```
npm run build:apk
```

This copies the engine into `mobile/assets/engine/`, builds a release APK with Flutter, and puts it in your Downloads folder as `BalatroSeedFinder-<version>.apk`. It needs the Flutter SDK and the Android SDK. Run `npm run setup` first.

- Install it by opening the APK on your phone. You may need to allow installs from your file manager or browser.
- The release build is signed with `mobile/android/app/release.jks`. Its passwords are in `mobile/android/key.properties`. Both are git-ignored. Keep a copy: updates only install over the old app if they're signed with the same key.
- The APK contains third-party code. See [NOTICE.md](../NOTICE.md).
- `cd mobile && flutter test` runs the UI tests. They use fixtures made by the real engine, in `mobile/test/fixtures`.

## Command line

```
node cli/search.js --want DNA --want "Glass Joker" --want "Blueprint|Brainstorm" --ante 4 --min 2
node cli/search.js --want "Madness @1.1" --no-packs          # in the very first shop's card slots
node cli/search.js --want "Perkeo @2" --random --max 5        # Perkeo from The Soul by ante 2
node cli/search.js --want "Blueprint|Brainstorm #Negative" --ante 4
node cli/search.js --want Blueprint --want Brainstorm --ante 5 --rerolls 2
node cli/search.js --want "Perkeo @3" --avoid "The Needle" --ante 4
node cli/search.js queries/dna-glass-blueprint.json           # a saved query
node cli/search.js --want "Ectoplasm|Ankh @3" --deck Ghost       # Ghost Deck: spectral cards in the shop
node cli/search.js --want "Blueprint ~noperish" --stake "Gold Stake" --ante 4
node cli/inspect.js 7974 --antes 4 --want DNA                  # print a seed's shops
node cli/inspect.js 45 --deck "Ghost Deck" --stake "Gold Stake" # ...on another deck and stake
node cli/search.js --help                                      # all options
```

Want syntax: `A|B` means A or B. `@3` means by ante 3, and `@1.1` means by ante 1, shop 1. `#Negative` sets an edition: `Foil`, `Holographic`, `Polychrome`, `Negative`, `edition` (any edition) or `none`. `~none` means no stickers and `~noperish` means not Perishable. A trailing `!` makes the want required.

Deck and stake: `--deck "Ghost Deck"`, `--stake "Gold Stake"`, and for Nebula Deck `--hand Flush` (your most played hand).

## How a run is modelled

- You play every blind (no skips). Ante 1 has 2 shops: after the Small and Big Blind. Later antes have 3 shops. **Shop 1 of ante N is the shop right after ante N-1's Boss**, then come the shops after the Small and Big Blind. So "within ante 4" covers everything up to the shop after the ante 4 Big Blind.
- Each shop shows 2 cards and 2 packs. Each reroll reveals the next 2 cards in that ante's shop queue. In a real run, rerolling or skipping a blind shifts what later shops show.
- Normal and Jumbo packs let you take 1 card, and Mega packs 2. Two wants in the same normal pack count as one, and each shop card covers one want.
- **Gated jokers:** Glass Joker, Steel Joker, Stone Joker, Lucky Cat and Golden Ticket only appear once your deck has the matching enhanced card. Cavendish appears once Gros Michel has gone extinct. The website never shows them. The finder offers 3 modes:
  - **Realistic** (default): a gated joker counts only after the seed has offered a way to get its card earlier. That means the right tarot (Justice, The Chariot, The Tower, The Magician or The Devil), an enhanced card in a Standard pack, Marble Joker, Midas Mask, or Gros Michel for Cavendish (optimistic).
  - **Assume:** you already have the cards.
  - **Never:** matches the website.
- **Decks:** balatrohq.com always simulates the Red Deck. Its simulator is a port of [Immolate](https://github.com/SpectralPack/Immolate), and `npm run setup` patches Immolate's deck and stake rules back in:
  - **Ghost Deck:** spectral cards can show up in the shop (weight 2 against jokers 20, tarots 4 and planets 4). That shifts which other cards show up too.
  - **Zodiac Deck:** starts with Tarot Merchant and Planet Merchant (tarots and planets weigh 9.6 each, so about half the shop cards are consumables), plus Overstock (3 card slots).
  - **Magic, Nebula and Zodiac Decks:** they start with vouchers that count as bought, so the upgrades (Omen Globe, Observatory, the Tycoons, Overstock Plus) can be the voucher from ante 1.
  - **Nebula Deck:** Telescope makes the first card of every Celestial pack the planet for your most played hand, which you set. The game places that card without drawing a random number, so the rest of the pack shifts by one.
  - **Anaglyph Deck:** a free Double Tag after every Boss Blind.
  - The other decks don't change shops, packs, vouchers, tags or bosses. Skip tags and bosses are the same on every deck.
- **Stakes:** shop and Buffoon-pack jokers can get stickers: Eternal from Black Stake, Perishable from Orange, Rental on Gold. These come from the game's own random streams and don't change which jokers appear. Each want can filter stickers.
- **Checks:** with the Red Deck on White Stake, the patched engine is checked bit for bit against the site's code at setup. Deck shops, editions and stickers were checked against a separate simulator written from Immolate's and Blueprint's rules: 288,000 shop cards, no differences. Telescope comes from the game's code; neither of those tools models it.
- **Not modelled:** money; cards you start with or hold (Ghost Deck's Hex, Magic Deck's Fools), which the reference tools ignore too; effects of vouchers you buy during the run (only a deck's starting vouchers count); and jokers created by Judgement, Wraith or the Rare/Uncommon skip tags.
- **Seeds with a 0:** you can't type `0` in the game's seed box (it becomes `O`), so numeric seeds are checked as the game reads them. For example, `10` is checked as `1O`.

## Files

| Path | What it is |
|---|---|
| `tools/build-engine.js` | Downloads the site's code, extracts the engine, patches in deck and stake support, adds a faster drop-in RNG (checked bit-for-bit against the original) and a variant with gated jokers unlocked. |
| `engine/finder.js` | Query model, shop timing, gated-joker logic, matching wants to pickups. |
| `engine/coordinator.js` | Splits seed ranges across workers and keeps results in seed order. |
| `web/` | Web UI (`index.html`, `app.js`, `style.css`, `worker.js`). |
| `cli/` | Command-line search and inspect. |
| `server.js` | Local static server for the web UI (localhost only). |
| `queries/` | Example saved queries. |
| `mobile/` | Android app (Flutter). `lib/` is the UI, `assets/engine/host.js` is the bridge to the engine. |
| `tools/build-apk.js` | Copies the engine into the app, builds the release APK and copies it to Downloads. |
