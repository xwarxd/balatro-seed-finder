import 'package:flutter/material.dart';

import '../state.dart';
import '../theme.dart';
import '../widgets/common.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final engine = AppScope.of(context).engine;
    final info = engine.info;
    Widget bullet(String t) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(padding: EdgeInsets.only(top: 7), child: Dot(AppColors.accent, size: 6)),
            const SizedBox(width: 10),
            Expanded(child: Text(t, style: const TextStyle(height: 1.4))),
          ]),
        );
    DateTime? built;
    if (info != null) built = DateTime.tryParse(info.builtAt)?.toLocal();
    return Scaffold(
      appBar: AppBar(title: const Text('How it works')),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
        const SectionHeader('How the finder reads a run'),
        bullet('You play every blind (no skips). Ante 1 has 2 shops: after the Small and Big Blind. Later antes have 3: shop 1 is right after the previous ante\'s Boss, then after the Small and Big Blind.'),
        bullet('Each shop shows 2 cards (more with Overstock) and 2 packs. Each reroll shows the next cards in that ante\'s shop queue. Rerolling more than you set, or skipping blinds, shifts what later shops show in your real run.'),
        bullet('Normal and Jumbo packs let you take 1 card, Mega packs 2. So two wants in the same normal pack count once.'),
        bullet('Legendary jokers come from The Soul, found in Arcana and Spectral packs.'),
        bullet('Gated jokers (Glass Joker, Steel Joker, Stone Joker, Lucky Cat, Golden Ticket, Cavendish) only appear once you own the matching card. In Realistic mode they count only after the seed offers one: Justice, The Chariot, The Tower, The Magician or The Devil, an enhanced card in a Standard pack, Marble Joker, Midas Mask, or Gros Michel for Cavendish.'),
        bullet('Decks: Ghost Deck puts spectral cards in the shop, Zodiac Deck fills it with tarots and planets (and 3 card slots), Magic, Nebula and Zodiac start with vouchers (so their upgrades can show up from ante 1), Nebula\'s Telescope puts your most played hand\'s planet first in Celestial packs, and Anaglyph gives a Double Tag after each Boss. The other decks don\'t change shops, packs or tags.'),
        bullet('Stakes: from Black Stake, shop and Buffoon-pack jokers can be Eternal; from Orange, Perishable; on Gold, Rental. Skip tags and bosses are the same on every deck and stake.'),
        bullet('Not modelled: money, cards you start with or hold (Ghost Deck\'s Hex, Magic Deck\'s Fools), voucher effects other than a deck\'s starting vouchers, and jokers made by Judgement, Wraith or the Rare/Uncommon tags.'),
        bullet('You can\'t type 0 in the game\'s seed box (it becomes O), so numbered seeds are checked the way the game reads them: 10 is 1O.'),
        const SectionHeader('Engine'),
        Text(
          info == null
              ? 'Not loaded (${engine.status.name}).'
              : 'Simulator from balatrohq.com\'s seed analyzer, built ${built != null ? '${built.year}-${built.month.toString().padLeft(2, '0')}-${built.day.toString().padLeft(2, '0')}' : info.builtAt}'
                  '${info.fastRng ? ', with a faster drop-in random number generator (checked bit-for-bit)' : ''}. '
                  '${info.items.length} items, ${info.bosses.length} bosses. Runs entirely on this phone using ${engine.defaultThreads} of ${info.cpu} CPU cores by default.',
          style: const TextStyle(color: AppColors.muted, height: 1.4),
        ),
        const SizedBox(height: 16),
        const Text('For personal use. The simulator is balatrohq.com\'s code, so please don\'t publish this app.',
            style: TextStyle(color: AppColors.muted, height: 1.4)),
      ]),
    );
  }
}
