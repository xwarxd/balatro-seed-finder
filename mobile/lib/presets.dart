import 'models.dart';

const _legendaries = ['Canio', 'Triboulet', 'Yorick', 'Chicot', 'Perkeo'];

class Preset {
  final String name;
  final String description;
  final Query Function() build;
  const Preset(this.name, this.description, this.build);
}

final presets = <Preset>[
  Preset('Madness in the very first shop', 'Ante 1, shop 1, in the shop card slots or the Buffoon pack',
      () => Query(wants: [Want(any: ['Madness'], byAnte: 1, byShop: 1)], maxAnte: 1)),
  Preset('DNA + Glass Joker + Blueprint/Brainstorm', '2 of the 3 by ante 4', () => Query(wants: [
        Want(any: ['DNA']),
        Want(any: ['Glass Joker']),
        Want(any: ['Blueprint', 'Brainstorm']),
      ], minMatches: 2, maxAnte: 4)),
  Preset('Any legendary by ante 2', 'Canio, Triboulet, Yorick, Chicot or Perkeo from The Soul',
      () => Query(wants: [Want(any: [..._legendaries])], maxAnte: 2)),
  Preset('Negative Blueprint or Brainstorm', 'By ante 4', () => Query(wants: [Want(any: ['Blueprint', 'Brainstorm'], edition: 'Negative')], maxAnte: 4)),
  Preset('Blueprint AND Brainstorm', 'Both by ante 5, with 1 reroll per shop',
      () => Query(wants: [Want(any: ['Blueprint']), Want(any: ['Brainstorm'])], maxAnte: 5, rerolls: 1)),
  Preset('Perkeo by ante 3, no Needle or Psychic', 'And neither boss through ante 4',
      () => Query(wants: [Want(any: ['Perkeo'], byAnte: 3)], maxAnte: 4, avoidBosses: ['The Needle', 'The Psychic'])),
  Preset('Negative Tag in ante 1 or 2', 'From skipping a blind', () => Query(wants: [Want(any: ['Negative Tag'])], maxAnte: 2, lookTags: true)),
  Preset('Ghost Deck: Ectoplasm or Ankh in the shop', 'By ante 3, plus Blueprint or Brainstorm by ante 4 (2 of 2)',
      () => Query(deck: 'Ghost Deck', wants: [Want(any: ['Ectoplasm', 'Ankh'], byAnte: 3), Want(any: ['Blueprint', 'Brainstorm'])], maxAnte: 4)),
];

/// The query a fresh install starts with.
Query starterQuery() => presets[1].build();

/// Applies a preset but keeps the user's seed settings (and deck/stake, unless the preset is about a deck).
Query applyPreset(Preset p, Query current) {
  final q = p.build();
  if (q.deck == 'Red Deck') {
    q
      ..deck = current.deck
      ..telescopeHand = current.telescopeHand;
  }
  q
    ..stake = current.stake
    ..mode = current.mode
    ..start = current.start
    ..count = current.count
    ..listText = current.listText
    ..maxResults = current.maxResults
    ..threads = current.threads;
  return q;
}
