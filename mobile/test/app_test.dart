// Widget tests with a fake engine fed by real engine output (test/fixtures, made by running host.js).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seed_finder/engine.dart';
import 'package:seed_finder/main.dart';
import 'package:seed_finder/models.dart';
import 'package:seed_finder/presets.dart';
import 'package:seed_finder/state.dart';

dynamic fixture(String name) => jsonDecode(File('test/fixtures/$name').readAsStringSync());

class FakeEngine extends EngineApi {
  final EngineInfo _info = EngineInfo.fromJson(Map<String, dynamic>.from(fixture('info.json') as Map));
  SearchRun? _run;
  int _id = 0;
  int describeCalls = 0;
  Map<String, dynamic>? lastDescribeQuery;
  Map<String, dynamic>? lastSearchQuery;

  @override
  EngineStatus get status => EngineStatus.ready;
  @override
  String? get error => null;
  @override
  EngineInfo? get info => _info;
  @override
  SearchRun? get run => _run;

  @override
  Future<void> start() async {}

  @override
  Future<List<String>> validate(Map<String, dynamic> query) async {
    final errors = <String>[];
    for (final w in (query['wants'] as List)) {
      for (final n in (w as Map)['any'] as List) {
        if (_info.lookup(n.toString()) == null) errors.add('unknown item "$n"');
      }
    }
    return errors;
  }

  @override
  SearchRun startSearch(Query query) {
    final q = query.copy();
    lastSearchQuery = q.toEngineJson();
    final run = SearchRun(id: ++_id, query: q, engineQuery: q.toEngineJson());
    _run = run;
    final results = fixture('results.json') as List;
    run.handle({'type': 'started', 'searchId': run.id, 'threads': 7, 'minMatches': 2, 'labels': ['DNA', 'Glass Joker', 'Blueprint or Brainstorm']});
    // Matches arrive out of order, like from parallel workers.
    for (final m in results.reversed) {
      run.handle({'type': 'match', 'searchId': run.id, 'm': m});
    }
    run.handle({
      'type': 'progress',
      'searchId': run.id,
      'p': {'checked': 300, 'skipped': 0, 'found': results.length, 'secs': 0.5, 'rate': 600, 'total': 1000000, 'frontier': 250, 'startIdx': 1, 'mode': 'numeric'},
    });
    notifyListeners();
    return run;
  }

  void finish() {
    final r = _run!;
    r.handle({
      'type': 'done',
      'searchId': r.id,
      'results': fixture('results.json'),
      'stats': {'checked': 400, 'skipped': 2, 'skippedSeeds': ['!!!', '??'], 'secs': 0.7, 'reason': 'complete', 'frontier': 401, 'total': 1000000, 'startIdx': 1, 'mode': 'numeric'},
      'progress': null,
      'errors': null,
      'threads': 7,
    });
    notifyListeners();
  }

  @override
  void stopSearch() {}

  @override
  Future<Map<String, dynamic>> describe(String seed, Map<String, dynamic> query, {int antes = 0}) async {
    describeCalls++;
    if (seed.toUpperCase() == 'BAD') throw EngineError('Enter a seed: letters and numbers, up to 8 characters.');
    lastDescribeQuery = query;
    final file = switch (seed) {
      '35' => 'describe_35.json',
      '45' => 'describe_45_ghost_gold.json',
      '2' => 'describe_2_anaglyph.json',
      _ => 'describe_7974.json',
    };
    return Map<String, dynamic>.from(fixture(file) as Map);
  }
}

Future<FakeEngine> pumpApp(WidgetTester tester, {Query? query, Size size = const Size(360, 780), double textScale = 1}) async {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final engine = FakeEngine();
  await tester.pumpWidget(SeedFinderApp(state: AppState(query ?? starterQuery()), engine: engine));
  await tester.pumpAndSettle();
  return engine;
}

/// Scrolls a list to the end, failing on any layout overflow along the way.
Future<void> scrollThrough(WidgetTester tester, Finder list, {bool settle = true}) async {
  for (var i = 0; i < 30; i++) {
    await tester.drag(list, const Offset(0, -500));
    await tester.pump();
    final e = tester.takeException();
    if (e != null) fail('Layout problem while scrolling: $e');
  }
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 400));
  }
}

/// Like pumpAndSettle, for screens with an endless spinner (a running search).
Future<void> pumpFor(WidgetTester tester, [int ms = 600]) async {
  for (var t = 0; t < ms; t += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Drags [list] until [target] can actually be tapped (not hidden under the bottom bar).
Future<void> scrollTo(WidgetTester tester, Finder list, Finder target, {double dy = -250}) async {
  for (var i = 0; i < 40 && target.hitTestable().evaluate().isEmpty; i++) {
    await tester.drag(list, Offset(0, dy));
    await tester.pumpAndSettle();
  }
  expect(target.hitTestable(), findsWidgets);
}

Finder homeScrollable() => find.descendant(of: find.byKey(const ValueKey('home-list')), matching: find.byType(Scrollable)).first;

void main() {
  test('query survives a JSON round trip and builds the engine query', () {
    final q = Query(
      wants: [Want(any: ['DNA'], byAnte: 2), Want(any: ['Blueprint', 'Brainstorm'], edition: 'Negative', required: true), Want()],
      minMatches: 1,
      rerolls: 3,
      lookTags: true,
      avoidBosses: ['The Needle'],
      mode: SeedMode.list,
      listText: 'abc, 123\n7974',
    );
    final back = Query.fromJson(jsonDecode(jsonEncode(q.toJson())) as Map<String, dynamic>);
    expect(back.wants.length, 3);
    expect(back.wants[1].edition, 'Negative');
    expect(back.wants[1].required, isTrue);
    expect(back.listText, q.listText);
    final e = back.toEngineJson();
    expect((e['wants'] as List).length, 2, reason: 'empty wants are dropped');
    expect((e['seeds'] as Map)['list'], ['abc', '123', '7974']);
    expect(e['minMatches'], 1);
    expect(back.effectiveMin(), 1, reason: '1 required want keeps the minimum at 1');
    expect(Query(wants: [Want(any: ['A']), Want(any: ['B'])], minMatches: 5).toEngineJson()['minMatches'], isNull);
  });

  test('helpers', () {
    expect(itemKey('Glass Joker'), 'glassjoker');
    expect(shortWhere('Ante 2 · Shop 1 · Jumbo Arcana pack (pick 1 of 5)'), 'A2 S1 · Jumbo Arcana pack');
    expect(fmtInt(1234567), '1,234,567');
    expect(seedUrl('1O5'), 'https://balatrohq.com/tools/seed-analyzer/?seed=1O5');
  });

  for (final size in const [Size(320, 640), Size(360, 780), Size(412, 915)]) {
    testWidgets('home screen lays out at ${size.width.toInt()}x${size.height.toInt()}', (tester) async {
      await pumpApp(tester, size: size);
      expect(find.text('Seed Finder'), findsOneWidget);
      expect(find.text('DNA'), findsWidgets);
      await scrollThrough(tester, find.byKey(const ValueKey('home-list')));
      expect(find.text('Threads'), findsOneWidget);
    });
  }

  testWidgets('home screen survives large text', (tester) async {
    await pumpApp(tester, size: const Size(360, 740), textScale: 1.35);
    await scrollThrough(tester, find.byKey(const ValueKey('home-list')));
  });

  testWidgets('pick items for a want', (tester) async {
    await pumpApp(tester, query: Query());
    await tester.tap(find.byKey(const ValueKey('choose-0')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'blue');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pick-blueprint')));
    await tester.pumpAndSettle();
    // Second item: clear the search and use the Legendary filter.
    await tester.enterText(find.byType(TextField).first, '');
    await tester.tap(find.text('Legendary'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pick-perkeo')));
    await tester.pumpAndSettle();
    expect(find.text('Use 2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('picker-done')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'Blueprint'), findsOneWidget);
    expect(find.widgetWithText(InputChip, 'Perkeo'), findsOneWidget);
    expect(find.textContaining('Legendaries come from The Soul'), findsOneWidget);
  });

  testWidgets('a tag want offers to turn on skip tags', (tester) async {
    await pumpApp(tester, query: Query(wants: [Want(any: ['Negative Tag'])]));
    expect(find.text('Skip tags are not being searched.'), findsOneWidget);
    await tester.tap(find.text('Turn on'));
    await tester.pumpAndSettle();
    expect(find.text('Skip tags are not being searched.'), findsNothing);
  });

  testWidgets('examples replace the wants but keep seed settings', (tester) async {
    await pumpApp(tester, query: Query(mode: SeedMode.random, count: 5000, maxResults: 7));
    await tester.tap(find.byKey(const ValueKey('examples-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(presets.first.name));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'Madness'), findsOneWidget);
    final state = tester.widget<SeedFinderApp>(find.byType(SeedFinderApp)).state;
    expect(state.query.mode, SeedMode.random);
    expect(state.query.count, 5000);
    expect(state.query.maxResults, 7);
    expect(state.query.wants.single.byShop, 1);
  });

  testWidgets('search, results in seed order, then a seed detail', (tester) async {
    final engine = await pumpApp(tester);
    await tester.tap(find.byKey(const ValueKey('search-button')));
    await pumpFor(tester);
    expect(find.byKey(const ValueKey('run-status')), findsOneWidget);
    expect(find.text('Searching…'), findsOneWidget);
    // Seeds were delivered in reverse; the list must be in seed order.
    expect(engine.run!.visible.map((r) => r.seed).toList(), ['19', '53', '15O', '183', '2O3', '241']);
    expect(find.byKey(const ValueKey('result-19')), findsOneWidget);
    expect(find.byKey(const ValueKey('stop-button')), findsOneWidget);

    engine.finish();
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsOneWidget);
    expect(find.textContaining('2 unreadable seeds skipped'), findsOneWidget);
    expect(find.byKey(const ValueKey('stop-button')), findsNothing);
    await scrollThrough(tester, find.byKey(const ValueKey('results-list')));
    await tester.drag(find.byKey(const ValueKey('results-list')), const Offset(0, 5000));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('result-19')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('eval-title')), findsOneWidget);
    expect(find.text('3/3 wants'), findsOneWidget);
    expect(find.text('Ante 1'), findsOneWidget);
    await scrollThrough(tester, find.byKey(const ValueKey('detail-list')));
    expect(find.text('Earliest way to unlock gated jokers'), findsOneWidget);

    // Back on the home screen the banner shows the finished search.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('Last search: 6 matches'), findsOneWidget);
  });

  testWidgets('detail view at the narrowest width', (tester) async {
    await pumpApp(tester, size: const Size(320, 640), textScale: 1.2);
    await tester.tap(find.byKey(const ValueKey('inspect-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('inspect-field')), 'x35!');
    await tester.pumpAndSettle();
    expect(find.text('X35'), findsOneWidget, reason: 'seed box keeps letters/digits, upper-cased');
    await tester.enterText(find.byKey(const ValueKey('inspect-field')), '35');
    await tester.tap(find.byKey(const ValueKey('inspect-go')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Boss', findRichText: true), findsWidgets);
    await scrollThrough(tester, find.byKey(const ValueKey('detail-list')));
    // Tap a card for its details sheet.
    await tester.drag(find.byKey(const ValueKey('detail-list')), const Offset(0, 8000));
    await tester.pumpAndSettle();
    final soul = find.textContaining('The Soul →');
    await tester.scrollUntilVisible(soul, 300, scrollable: find.descendant(of: find.byKey(const ValueKey('detail-list')), matching: find.byType(Scrollable)).first);
    await tester.pumpAndSettle();
    await tester.tap(soul.first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Perkeo'), findsWidgets);
  });

  testWidgets('a bad seed shows the engine error', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const ValueKey('inspect-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('inspect-field')), 'bad');
    await tester.tap(find.byKey(const ValueKey('inspect-go')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Enter a seed'), findsOneWidget);
  });

  testWidgets('cannot search with nothing picked', (tester) async {
    final engine = await pumpApp(tester, query: Query());
    await tester.tap(find.byKey(const ValueKey('search-button')));
    await tester.pump();
    expect(find.textContaining('Pick at least one'), findsOneWidget);
    expect(engine.run, isNull);
  });

  testWidgets('avoid a boss and remove a want', (tester) async {
    await pumpApp(tester);
    await scrollTo(tester, find.byKey(const ValueKey('home-list')), find.byKey(const ValueKey('add-boss')));
    await tester.tap(find.byKey(const ValueKey('add-boss')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('The Arm'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'The Arm'), findsOneWidget);
    final state = tester.widget<SeedFinderApp>(find.byType(SeedFinderApp)).state;
    expect(state.query.avoidBosses, ['The Arm']);
    await scrollTo(tester, find.byKey(const ValueKey('home-list')), find.byKey(const ValueKey('remove-want-0')), dy: 250);
    await tester.tap(find.byKey(const ValueKey('remove-want-0')));
    await tester.pumpAndSettle();
    expect(state.query.wants.length, 2);
  });


  testWidgets('deck and stake: Ghost Deck on Gold Stake', (tester) async {
    final engine = await pumpApp(tester, query: Query(wants: [Want(any: ['Ectoplasm']), Want(any: ['Blueprint'])]));
    final state = tester.widget<SeedFinderApp>(find.byType(SeedFinderApp)).state;
    expect(find.textContaining('Spectral cards only show up in Spectral packs'), findsOneWidget);
    await tester.tap(find.text('Use Ghost'));
    await tester.pumpAndSettle();
    expect(state.query.deck, 'Ghost Deck');
    expect(find.textContaining('Spectral cards only show up in Spectral packs'), findsNothing);

    // No sticker filter until Black Stake.
    expect(find.byKey(const ValueKey('stickers-1')), findsNothing);
    state.update((q) => q.stake = 'Gold Stake');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stickers-1')), findsOneWidget);
    await scrollTo(tester, find.byKey(const ValueKey('home-list')), find.byKey(const ValueKey('stake')));
    expect(find.textContaining('Eternal, Perishable, Rental'), findsOneWidget);
    expect(find.textContaining('Shops can show spectral cards'), findsOneWidget);
    await scrollThrough(tester, find.byKey(const ValueKey('home-list')));

    // The engine gets the deck, stake and the want's sticker filter.
    state.update((q) => q.wants[1].stickers = 'notPerishable');
    final eq = state.query.toEngineJson();
    expect(eq['deck'], 'Ghost Deck');
    expect(eq['stake'], 'Gold Stake');
    expect(((eq['wants'] as List)[1] as Map)['stickers'], 'notPerishable');
    expect(engine.info!.decks.length, 15);
  });

  testWidgets('Zodiac Deck forces at least 3 shop slots, Nebula asks for a hand', (tester) async {
    await pumpApp(tester);
    final state = tester.widget<SeedFinderApp>(find.byType(SeedFinderApp)).state;
    state.update((q) => q.deck = 'Zodiac Deck');
    await tester.pumpAndSettle();
    expect(state.query.effectiveSlots, 3);
    await scrollTo(tester, find.byKey(const ValueKey('home-list')), find.text('Zodiac Deck starts with Overstock'));
    state.update((q) => q.deck = 'Nebula Deck');
    await tester.pumpAndSettle();
    await scrollTo(tester, find.byKey(const ValueKey('home-list')), find.byKey(const ValueKey('telescope-hand')), dy: 250);
    expect(find.byKey(const ValueKey('telescope-hand')), findsOneWidget);
    expect(state.query.effectiveSlots, 2);
  });

  testWidgets('examples keep the deck and stake (except deck examples)', (tester) async {
    await pumpApp(tester, query: Query(deck: 'Magic Deck', stake: 'Black Stake'));
    final state = tester.widget<SeedFinderApp>(find.byType(SeedFinderApp)).state;
    expect(applyPreset(presets.first, state.query).deck, 'Magic Deck');
    expect(applyPreset(presets.first, state.query).stake, 'Black Stake');
    final ghost = presets.firstWhere((p) => p.name.startsWith('Ghost Deck'));
    expect(applyPreset(ghost, state.query).deck, 'Ghost Deck');
    expect(applyPreset(ghost, state.query).stake, 'Black Stake');
  });

  testWidgets('detail shows deck, stickers and Anaglyph tags', (tester) async {
    final engine = await pumpApp(tester, size: const Size(340, 700), query: Query(deck: 'Ghost Deck', stake: 'Gold Stake'));
    await tester.tap(find.byKey(const ValueKey('inspect-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('inspect-field')), '45');
    await tester.tap(find.byKey(const ValueKey('inspect-go')));
    await tester.pumpAndSettle();
    expect(engine.lastDescribeQuery!['deck'], 'Ghost Deck', reason: 'Inspect uses the current deck');
    expect(find.text('Ghost Deck · Gold Stake'), findsOneWidget);
    expect(find.textContaining('balatrohq.com always shows Red Deck'), findsOneWidget);
    expect(find.text('Eternal'), findsWidgets);
    await scrollTo(tester, find.byKey(const ValueKey('detail-list')), find.text('Certificate').first);
    await tester.tap(find.text('Certificate').first);
    await tester.pumpAndSettle();
    expect(find.textContaining("can't be sold"), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await scrollThrough(tester, find.byKey(const ValueKey('detail-list')));
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('inspect-button')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('inspect-field')), '2');
    await tester.tap(find.byKey(const ValueKey('inspect-go')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('ante-2')), 300,
        scrollable: find.descendant(of: find.byKey(const ValueKey('detail-list')), matching: find.byType(Scrollable)).first);
    expect(find.textContaining('Free', findRichText: true), findsWidgets);
  });

  testWidgets('about page', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('How it works'));
    await tester.pumpAndSettle();
    await scrollThrough(tester, find.byType(ListView));
    expect(find.textContaining('258 items'), findsOneWidget);
  });
}
