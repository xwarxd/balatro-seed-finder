// Query and result models shared by the UI and the engine bridge.
import 'dart:convert';

/// Same normalisation the engine uses to compare names ("Glass Joker" == "glassjoker").
String itemKey(String? s) => (s ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

int? _intOrNull(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toInt() == 0 ? null : v.toInt();
  final n = int.tryParse(v.toString());
  return n == null || n == 0 ? null : n;
}

int _int(Object? v, int dflt) {
  if (v is num) return v.toInt();
  return int.tryParse('${v ?? ''}') ?? dflt;
}

const editions = ['any', 'none', 'edition', 'Foil', 'Holographic', 'Polychrome', 'Negative'];
const editionLabels = {
  'any': 'Any',
  'none': 'No edition',
  'edition': 'Any edition',
  'Foil': 'Foil',
  'Holographic': 'Holographic',
  'Polychrome': 'Polychrome',
  'Negative': 'Negative',
};

const stickerFilters = ['any', 'none', 'notPerishable'];
const stickerLabels = {'any': 'Any', 'none': 'No stickers', 'notPerishable': 'Not Perishable'};

/// Stake names in order; each includes the ones before it.
const stakeNames = ['White Stake', 'Red Stake', 'Green Stake', 'Black Stake', 'Blue Stake', 'Purple Stake', 'Orange Stake', 'Gold Stake'];
int stakeLevel(String stake) => stakeNames.indexOf(stake) + 1 < 1 ? 1 : stakeNames.indexOf(stake) + 1;

const gatedModes = ['realistic', 'assume', 'never'];
const gatedLabels = {
  'realistic': 'Realistic (need the card first)',
  'assume': 'Assume I have the cards',
  'never': 'Never (same as the website)',
};

/// One thing the user wants: any one of [any], optionally with an edition and a deadline.
class Want {
  List<String> any;
  String edition;
  String stickers; // any | none | notPerishable (stakes with stickers only)
  int? byAnte;
  int? byShop;
  bool required;

  Want({List<String>? any, this.edition = 'any', this.stickers = 'any', this.byAnte, this.byShop, this.required = false}) : any = any ?? [];

  Map<String, dynamic> toJson() => {
        'any': any,
        'edition': edition,
        'stickers': stickers,
        'byAnte': byAnte,
        'byShop': byShop,
        'required': required,
      };

  factory Want.fromJson(Map<String, dynamic> j) {
    final ed = j['edition']?.toString() ?? 'any';
    final st = j['stickers']?.toString() ?? 'any';
    return Want(
      any: [for (final x in (j['any'] as List? ?? const [])) x.toString()],
      edition: editions.contains(ed) ? ed : 'any',
      stickers: stickerFilters.contains(st) ? st : 'any',
      byAnte: _intOrNull(j['byAnte']),
      byShop: _intOrNull(j['byShop']),
      required: j['required'] == true,
    );
  }
}

enum SeedMode { numeric, random, list }

List<String> parseSeedList(String text) =>
    text.split(RegExp(r'[\s,;]+')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();

/// Everything on the search screen. [toEngineJson] is what the JS engine receives.
class Query {
  List<Want> wants;
  int? minMatches; // null = all wants
  int maxAnte;
  int rerolls;
  int shopSlots;
  bool lookShop, lookPacks, lookVouchers, lookTags;
  String gated;
  String deck;
  String stake;
  String telescopeHand; // Nebula Deck: most played hand
  List<String> avoidBosses;
  SeedMode mode;
  int start;
  int count;
  String listText;
  int maxResults;
  int threads; // 0 = auto

  Query({
    List<Want>? wants,
    this.minMatches,
    this.maxAnte = 4,
    this.rerolls = 0,
    this.shopSlots = 2,
    this.lookShop = true,
    this.lookPacks = true,
    this.lookVouchers = true,
    this.lookTags = false,
    this.gated = 'realistic',
    this.deck = 'Red Deck',
    this.stake = 'White Stake',
    this.telescopeHand = 'Pair',
    List<String>? avoidBosses,
    this.mode = SeedMode.numeric,
    this.start = 1,
    this.count = 1000000,
    this.listText = '',
    this.maxResults = 20,
    this.threads = 0,
  })  : wants = wants ?? [Want()],
        avoidBosses = avoidBosses ?? [];

  /// Shop card slots the search uses: Zodiac Deck starts with Overstock (3).
  int get effectiveSlots => deck == 'Zodiac Deck' && shopSlots < 3 ? 3 : shopSlots;
  bool get hasStickers => stakeLevel(stake) >= 4;

  /// Wants that have at least one item (empty want cards are ignored).
  List<Want> get filledWants => wants.where((w) => w.any.isNotEmpty).toList();

  /// "Need at least K" as shown in the UI, clamped to the number of filled wants.
  int effectiveMin() {
    final n = filledWants.length;
    final req = filledWants.where((w) => w.required).length;
    final k = minMatches == null ? n : minMatches!.clamp(n == 0 ? 0 : 1, n == 0 ? 0 : n);
    return k < req ? req : k;
  }

  Map<String, dynamic> toEngineJson() {
    final filled = filledWants;
    return {
      'wants': [for (final w in filled) w.toJson()],
      'minMatches': minMatches == null || minMatches! >= filled.length ? null : minMatches,
      'maxAnte': maxAnte,
      'rerolls': rerolls,
      'shopSlots': shopSlots,
      'lookIn': {'shop': lookShop, 'packs': lookPacks, 'vouchers': lookVouchers, 'tags': lookTags},
      'gated': gated,
      'deck': deck,
      'stake': stake,
      'telescopeHand': telescopeHand,
      'avoidBosses': avoidBosses,
      'seeds': {
        'mode': mode.name,
        'start': start,
        'count': count,
        'list': mode == SeedMode.list ? parseSeedList(listText) : <String>[],
      },
      'maxResults': maxResults,
    };
  }

  Map<String, dynamic> toJson() {
    final j = toEngineJson();
    j['wants'] = [for (final w in wants) w.toJson()];
    j['minMatches'] = minMatches;
    (j['seeds'] as Map<String, dynamic>).remove('list');
    j['listText'] = listText;
    j['threads'] = threads;
    return j;
  }

  factory Query.fromJson(Map<String, dynamic> j) {
    final look = (j['lookIn'] as Map?) ?? const {};
    final seeds = (j['seeds'] as Map?) ?? const {};
    final modeName = seeds['mode']?.toString() ?? 'numeric';
    final wants = [for (final w in (j['wants'] as List? ?? const [])) Want.fromJson(Map<String, dynamic>.from(w as Map))];
    final gated = j['gated']?.toString() ?? 'realistic';
    final mm = j['minMatches'];
    return Query(
      wants: wants.isEmpty ? [Want()] : wants,
      minMatches: mm == null ? null : _int(mm, 1),
      maxAnte: _int(j['maxAnte'], 4).clamp(1, 12),
      rerolls: _int(j['rerolls'], 0).clamp(0, 50),
      shopSlots: _int(j['shopSlots'], 2).clamp(1, 4),
      lookShop: look['shop'] != false,
      lookPacks: look['packs'] != false,
      lookVouchers: look['vouchers'] != false,
      lookTags: look['tags'] == true,
      gated: gatedModes.contains(gated) ? gated : 'realistic',
      deck: j['deck']?.toString() ?? 'Red Deck',
      stake: stakeNames.contains(j['stake']?.toString()) ? j['stake'].toString() : 'White Stake',
      telescopeHand: j['telescopeHand']?.toString() ?? 'Pair',
      avoidBosses: [for (final b in (j['avoidBosses'] as List? ?? const [])) b.toString()],
      mode: SeedMode.values.firstWhere((m) => m.name == modeName, orElse: () => SeedMode.numeric),
      start: _int(seeds['start'], 1).clamp(1, 99999999),
      count: _int(seeds['count'], 1000000).clamp(1, 100000000),
      listText: j['listText']?.toString() ?? ((seeds['list'] as List?)?.join('\n') ?? ''),
      maxResults: _int(j['maxResults'], 20).clamp(1, 10000),
      threads: _int(j['threads'], 0).clamp(0, 32),
    );
  }

  Query copy() => Query.fromJson(jsonDecode(jsonEncode(toJson())) as Map<String, dynamic>);
}

// ---------- catalog ----------

class CatalogItem {
  final String name, kind, group, effect;
  final bool gated;
  final String? rarity;
  CatalogItem({required this.name, required this.kind, required this.group, required this.effect, required this.gated, this.rarity});
  String get key => itemKey(name);

  factory CatalogItem.fromJson(Map<String, dynamic> j) => CatalogItem(
        name: j['name'].toString(),
        kind: j['kind'].toString(),
        group: j['group']?.toString() ?? '',
        effect: j['effect']?.toString() ?? '',
        gated: j['gated'] == true,
        rarity: j['rarity']?.toString(),
      );
}

class Boss {
  final String name, effect;
  final bool showdown;
  final int minAnte;
  Boss({required this.name, required this.effect, required this.showdown, required this.minAnte});
  factory Boss.fromJson(Map<String, dynamic> j) => Boss(
        name: j['name'].toString(),
        effect: j['effect']?.toString() ?? '',
        showdown: j['showdown'] == true,
        minAnte: _int(j['minAnte'], 1),
      );
}

class DeckInfo {
  final String name, effect;
  final String? changes; // what it changes for the finder; null = same as Red Deck
  const DeckInfo(this.name, this.effect, this.changes);
  factory DeckInfo.fromJson(Map<String, dynamic> j) => DeckInfo(j['name'].toString(), j['effect']?.toString() ?? '', j['changes']?.toString());
}

class StakeInfo {
  final String name, effect;
  const StakeInfo(this.name, this.effect);
  factory StakeInfo.fromJson(Map<String, dynamic> j) => StakeInfo(j['name'].toString(), j['effect']?.toString() ?? '');
}

class EngineInfo {
  final String builtAt;
  final bool fastRng;
  final int cpu;
  final List<CatalogItem> items;
  final List<Boss> bosses;
  final Map<String, String> gates;
  final List<DeckInfo> decks;
  final List<StakeInfo> stakes;
  final List<String> hands;
  final Map<String, CatalogItem> byKey;

  EngineInfo({
    required this.builtAt,
    required this.fastRng,
    required this.cpu,
    required this.items,
    required this.bosses,
    required this.gates,
    this.decks = const [DeckInfo('Red Deck', '+1 discard every round', null)],
    this.stakes = const [StakeInfo('White Stake', 'Base difficulty')],
    this.hands = const ['Pair'],
  }) : byKey = {for (final it in items) it.key: it};

  DeckInfo deck(String name) => decks.firstWhere((d) => d.name == name, orElse: () => decks.first);
  StakeInfo stake(String name) => stakes.firstWhere((s) => s.name == name, orElse: () => stakes.first);

  CatalogItem? lookup(String? name) => byKey[itemKey(name)];
  List<String> get legendaries => [for (final it in items) if (it.kind == 'legendary') it.name];

  factory EngineInfo.fromJson(Map<String, dynamic> j) => EngineInfo(
        builtAt: j['builtAt']?.toString() ?? '',
        fastRng: j['fastRng'] == true,
        cpu: _int(j['cpu'], 4).clamp(1, 64),
        items: [for (final x in (j['items'] as List)) CatalogItem.fromJson(Map<String, dynamic>.from(x as Map))],
        bosses: [for (final x in (j['bosses'] as List)) Boss.fromJson(Map<String, dynamic>.from(x as Map))],
        gates: {for (final e in ((j['gates'] as Map?) ?? const {}).entries) e.key.toString(): e.value.toString()},
        decks: (j['decks'] as List?)?.isNotEmpty == true
            ? [for (final x in (j['decks'] as List)) DeckInfo.fromJson(Map<String, dynamic>.from(x as Map))]
            : const [DeckInfo('Red Deck', '+1 discard every round', null)],
        stakes: (j['stakes'] as List?)?.isNotEmpty == true
            ? [for (final x in (j['stakes'] as List)) StakeInfo.fromJson(Map<String, dynamic>.from(x as Map))]
            : const [StakeInfo('White Stake', 'Base difficulty')],
        hands: (j['hands'] as List?)?.isNotEmpty == true ? [for (final x in (j['hands'] as List)) x.toString()] : const ['Pair'],
      );
}

// ---------- results ----------

class Pick {
  final String want, got, where;
  final int ante, visit;
  Pick({required this.want, required this.got, required this.where, required this.ante, required this.visit});
  factory Pick.fromJson(Map<String, dynamic> j) => Pick(
        want: j['want']?.toString() ?? '',
        got: j['got']?.toString() ?? '',
        where: j['where']?.toString() ?? '',
        ante: _int(j['ante'], 0),
        visit: _int(j['visit'], 0),
      );
}

class MatchResult {
  final String seed;
  final int? index;
  final int matched, total;
  final List<Pick> picks;
  final List<String> missing, notes;
  MatchResult({required this.seed, this.index, required this.matched, required this.total, required this.picks, required this.missing, required this.notes});

  factory MatchResult.fromJson(Map<String, dynamic> j) => MatchResult(
        seed: j['seed'].toString(),
        index: j['index'] == null ? null : _int(j['index'], 0),
        matched: _int(j['matched'], 0),
        total: _int(j['total'], 0),
        picks: [for (final p in (j['picks'] as List? ?? const [])) Pick.fromJson(Map<String, dynamic>.from(p as Map))],
        missing: [for (final m in (j['missing'] as List? ?? const [])) m.toString()],
        notes: [for (final m in (j['notes'] as List? ?? const [])) m.toString()],
      );

  String toText() {
    final b = StringBuffer('$seed  $matched/$total');
    for (final p in picks) {
      b.write('\n  ${p.got} @ ${p.where}');
    }
    if (missing.isNotEmpty) b.write('\n  missing: ${missing.join(', ')}');
    return b.toString();
  }
}

/// "Ante 2 · Shop 3 · slot 2" -> "A2 S3 · slot 2"
String shortWhere(String w) => w
    .replaceFirstMapped(RegExp(r'^Ante (\d+) · Shop (\d+) · '), (m) => 'A${m[1]} S${m[2]} · ')
    .replaceFirstMapped(RegExp(r'^Ante (\d+) '), (m) => 'A${m[1]} ')
    .replaceFirst(RegExp(r' \(pick \d+ of \d+\)'), '');

String fmtInt(num n) {
  final s = n.round().abs().toString();
  final b = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

String seedUrl(String seed) => 'https://balatrohq.com/tools/seed-analyzer/?seed=${Uri.encodeQueryComponent(seed)}';
