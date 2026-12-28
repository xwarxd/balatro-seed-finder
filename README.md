<p align="center">
  <img src="docs/images/icon.png" alt="Balatro Seed Finder icon" width="110">
</p>

# Balatro Seed Finder

Tell it which jokers, cards, vouchers or tags you want early in a Balatro run, and it finds seeds that have them. It works on your PC and on Android, and the search runs on your own device.

In Balatro, the seed decides what every shop, pack and boss will be. Instead of restarting until you get lucky, pick the cards you want and how early you want them. You get a list of seeds, and you can open each one to see what the run will offer before you play it.

<p align="center">
  <img src="docs/images/web.png" alt="Searching for seeds with DNA, Glass Joker and Blueprint or Brainstorm" width="850">
</p>

## What it does

- **Search for several things at once**, like DNA and Glass Joker, plus either Blueprint or Brainstorm.
- **Set limits**, such as "by ante 2" or "at least 2 of these 3".
- **Skip seeds with bosses you hate.**
- **Look inside any seed** to see its shops, packs, vouchers, tags and bosses.
- **Choose your deck and stake.**

## Use it on Android

Download the APK from the [latest release](https://github.com/xwarxd/balatro-seed-finder/releases/latest) and open it on your phone.

## Use it on a PC

1. Install [Node.js](https://nodejs.org) 18 or newer.
2. Download this project: press **Code**, then **Download ZIP**, and unzip it.
3. Open a terminal in the folder and run `npm start`.
4. Open http://localhost:5177 in your browser.

There is also a command-line version. The [technical notes](docs/technical-notes.md) cover it, along with how a run is modelled.

## Ideas and requests

Would you like a new feature, or did something not work? Feel free to [tell me here](https://github.com/xwarxd/balatro-seed-finder/issues/new). You do not need to be technical, just describe what you would like. All ideas are welcome, big or small, and I reply quickly.

## Credits

The seed engine comes from [Balatro HQ](https://balatrohq.com/tools/seed-analyzer/) and is based on [Immolate](https://github.com/SpectralPack/Immolate) by SpectralPack. The search, website and Android app were built on top of it. Read [NOTICE.md](NOTICE.md) for the details.

This is a fan project. It is not connected to LocalThunk or Playstack.

Licence: [MIT](LICENSE) for this project's own code. The seed engine has its own terms, listed in [NOTICE.md](NOTICE.md).
