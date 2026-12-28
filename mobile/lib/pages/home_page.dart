import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine.dart';
import '../models.dart';
import '../presets.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'about_page.dart';
import 'detail_page.dart';
import 'item_picker.dart';
import 'search_page.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.watch(context);
    return ListenableBuilder(
      listenable: Listenable.merge([scope.state, scope.engine]),
      builder: (context, _) {
        final q = scope.state.query;
        final engine = scope.engine;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Seed Finder', style: TextStyle(fontWeight: FontWeight.w700)),
            actions: [
              IconButton(
                key: const ValueKey('inspect-button'),
                tooltip: 'Inspect a seed',
                icon: const Icon(Icons.manage_search),
                onPressed: () => showInspectDialog(context),
              ),
              IconButton(
                key: const ValueKey('examples-button'),
                tooltip: 'Load an example',
                icon: const Icon(Icons.auto_awesome_outlined),
                onPressed: () => _showPresets(context),
              ),
              PopupMenuButton<String>(
                tooltip: 'More',
                onSelected: (v) {
                  if (v == 'reset') {
                    final cur = scope.state.query;
                    scope.state.replace(Query(
                      deck: cur.deck, stake: cur.stake, telescopeHand: cur.telescopeHand,
                      mode: cur.mode, start: cur.start, count: cur.count, listText: cur.listText, maxResults: cur.maxResults, threads: cur.threads));
                  } else if (v == 'about') {
                    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AboutPage()));
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'reset', child: ListTile(leading: Icon(Icons.restart_alt), title: Text('Clear wants & rules'), contentPadding: EdgeInsets.zero)),
                  PopupMenuItem(value: 'about', child: ListTile(leading: Icon(Icons.help_outline), title: Text('How it works'), contentPadding: EdgeInsets.zero)),
                ],
              ),
            ],
          ),
          body: ListView(
            key: const ValueKey('home-list'),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              const _EngineBanner(),
              if (engine.run != null) _RunBanner(run: engine.run!),
              SectionHeader('What do you want?', trailing: Text('${q.filledWants.length} of ${q.wants.length} filled', style: const TextStyle(color: AppColors.muted, fontSize: 12))),
              for (var i = 0; i < q.wants.length; i++) ...[
                WantCard(key: ValueKey('want-$i-${scope.state.revision}'), index: i),
                const SizedBox(height: 10),
              ],
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  key: const ValueKey('add-want'),
                  onPressed: () => scope.state.update((q) => q.wants.add(Want())),
                  icon: const Icon(Icons.add),
                  label: const Text('Add another want'),
                ),
              ),
              const SectionHeader('Deck & stake'),
              const RunCard(),
              const SectionHeader('Rules'),
              const RulesCard(),
              const SectionHeader('Which seeds?'),
              SeedsCard(key: ValueKey('seeds-${scope.state.revision}')),
            ],
          ),
          bottomNavigationBar: _SearchBar(engine: engine),
        );
      },
    );
  }

  void _showPresets(BuildContext context) {
    final scope = AppScope.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.panel,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
          child: ListView(shrinkWrap: true, children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Load an example', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            for (final p in presets)
              ListTile(
                leading: const Icon(Icons.bolt_outlined, color: AppColors.accent),
                title: Text(p.name),
                subtitle: Text(p.description, style: const TextStyle(color: AppColors.muted)),
                onTap: () {
                  scope.state.replace(applyPreset(p, scope.state.query));
                  Navigator.of(ctx).pop();
                },
              ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text('Your seed settings are kept.', style: TextStyle(color: AppColors.muted, fontSize: 12)),
            ),
          ]),
        ),
      ),
    );
  }
}

// ---------- banners ----------

class _EngineBanner extends StatelessWidget {
  const _EngineBanner();

  @override
  Widget build(BuildContext context) {
    final engine = AppScope.watch(context).engine;
    if (engine.status == EngineStatus.ready) return const SizedBox.shrink();
    if (engine.status == EngineStatus.starting) {
      return const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Card(
          child: Padding(
            padding: EdgeInsets.all(14),
            child: Row(children: [
              SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 12),
              Expanded(child: Text('Starting the search engine…')),
            ]),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Card(
        color: AppColors.bad.withValues(alpha: 0.12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('The search engine could not start', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(engine.error ?? '', style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 8),
            FilledButton.tonal(onPressed: engine.start, child: const Text('Try again')),
          ]),
        ),
      ),
    );
  }
}

class _RunBanner extends StatelessWidget {
  final SearchRun run;
  const _RunBanner({required this.run});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: run,
      builder: (context, _) {
        final n = run.visible.length;
        final title = run.active
            ? 'Searching… ${fmtInt(run.progress.checked)} checked'
            : run.status == RunStatus.error
                ? 'Last search failed'
                : 'Last search: $n match${n == 1 ? '' : 'es'}';
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Card(
            child: ListTile(
              key: const ValueKey('run-banner'),
              leading: run.active
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                  : Icon(run.status == RunStatus.error ? Icons.error_outline : Icons.check_circle_outline,
                      color: run.status == RunStatus.error ? AppColors.bad : AppColors.good),
              title: Text(title),
              subtitle: Text(
                run.active ? '$n match${n == 1 ? '' : 'es'} so far · tap to view' : 'Tap to see the results',
                style: const TextStyle(color: AppColors.muted),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SearchPage())),
            ),
          ),
        );
      },
    );
  }
}

class _SearchBar extends StatelessWidget {
  final EngineApi engine;
  const _SearchBar({required this.engine});

  @override
  Widget build(BuildContext context) {
    final ready = engine.status == EngineStatus.ready;
    return Material(
      color: AppColors.panel,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: SizedBox(
            width: double.infinity,
            height: 50,
            child: FilledButton.icon(
              key: const ValueKey('search-button'),
              onPressed: ready ? () => startSearchFlow(context) : null,
              icon: ready ? const Icon(Icons.search) : const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              label: Text(ready ? 'Search seeds' : engine.status == EngineStatus.failed ? 'Engine unavailable' : 'Starting engine…',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> startSearchFlow(BuildContext context) async {
  final scope = AppScope.of(context);
  final engine = scope.engine;
  final q = scope.state.query;
  if (q.filledWants.isEmpty && q.avoidBosses.isEmpty) {
    showSnack(context, 'Pick at least one joker, card, voucher or tag first');
    return;
  }
  if (q.mode == SeedMode.list && parseSeedList(q.listText).isEmpty) {
    showSnack(context, 'Paste some seeds into "My list" first');
    return;
  }
  List<String> errors;
  try {
    errors = await engine.validate(q.toEngineJson());
  } catch (e) {
    errors = ['$e'];
  }
  if (!context.mounted) return;
  if (errors.isNotEmpty) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Can't search yet"),
        content: Text(errors.join('\n')),
        actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('OK'))],
      ),
    );
    return;
  }
  final running = engine.run;
  if (running != null && running.active) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Replace the running search?'),
        content: const Text('A search is still running. Starting a new one stops it.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep it')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Start new')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
  }
  engine.startSearch(q);
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SearchPage()));
}

// ---------- wants ----------

class WantCard extends StatelessWidget {
  final int index;
  const WantCard({super.key, required this.index});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.watch(context);
    final state = scope.state;
    final info = scope.engine.info;
    final q = state.query;
    final w = q.wants[index];
    final items = [for (final n in w.any) info?.lookup(n)].whereType<CatalogItem>().toList();

    final notes = <Widget>[];
    final gated = items.where((i) => i.gated).map((i) => i.name).toList();
    if (gated.isNotEmpty) {
      final g = gated.join(', ');
      notes.add(Note(
        q.gated == 'realistic'
            ? '$g only shows up once you own the matching card (e.g. a Glass card for Glass Joker). It counts only after the seed offers a way to get one.'
            : q.gated == 'assume'
                ? '$g: assuming you already own the matching card.'
                : '$g is never found with "Gated jokers: Never".',
        icon: Icons.lock_outline,
        color: q.gated == 'never' ? AppColors.bad : AppColors.muted,
      ));
    }
    if (items.any((i) => i.kind == 'legendary')) {
      notes.add(const Note('Legendaries come from The Soul in Arcana or Spectral packs. Using it takes that pack\'s pick.'));
      if (w.edition != 'any') {
        notes.add(const Note('Editions of legendaries from The Soul aren\'t predicted, so they only match "Any" or "No edition".',
            icon: Icons.warning_amber_rounded, color: AppColors.accent));
      }
    }
    if (items.any((i) => i.kind == 'tag') && !q.lookTags) {
      notes.add(_FixNote('Skip tags are not being searched.', 'Turn on', () => state.update((q) => q.lookTags = true)));
    }
    if (items.any((i) => i.kind == 'voucher') && !q.lookVouchers) {
      notes.add(_FixNote('Vouchers are not being searched.', 'Turn on', () => state.update((q) => q.lookVouchers = true)));
    }
    if (items.any((i) => i.kind == 'spectral' && i.name != 'The Soul' && i.name != 'Black Hole') && q.deck != 'Ghost Deck') {
      notes.add(_FixNote('Spectral cards only show up in Spectral packs, unless you play the Ghost Deck.', 'Use Ghost', () => state.update((q) => q.deck = 'Ghost Deck')));
    }
    if (w.stickers != 'any' && !q.hasStickers) {
      notes.add(Note('Stickers only appear from Black Stake up, so the sticker filter does nothing on ${q.stake}.'));
    }
    if (items.any((i) => i.kind == 'joker' || i.kind == 'legendary') && !q.lookShop && !q.lookPacks) {
      notes.add(_FixNote('Neither shop cards nor packs are being searched.', 'Turn on', () => state.update((q) => q.lookShop = q.lookPacks = true)));
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('Want ${index + 1}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            Expanded(
              child: Row(children: [
                if (w.any.length > 1)
                  const Flexible(
                    child: Text('  ·  any one of these', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
                  ),
                if (w.required) const Padding(padding: EdgeInsets.only(left: 8), child: KindBadge('required', AppColors.accent)),
              ]),
            ),
            IconButton(
              key: ValueKey('remove-want-$index'),
              tooltip: 'Remove this want',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close, size: 20),
              onPressed: () => state.update((q) {
                q.wants.removeAt(index);
                if (q.wants.isEmpty) q.wants.add(Want());
              }),
            ),
          ]),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (var k = 0; k < w.any.length; k++) ...[
                if (k > 0) const Text('or', style: TextStyle(color: AppColors.muted, fontSize: 12)),
                InputChip(
                  avatar: Dot(colorForItem(info?.lookup(w.any[k]))),
                  label: Text(w.any[k]),
                  onDeleted: () => state.update((q) => q.wants[index].any.removeAt(k)),
                  deleteButtonTooltipMessage: 'Remove',
                  visualDensity: VisualDensity.compact,
                ),
              ],
              ActionChip(
                key: ValueKey('choose-$index'),
                avatar: Icon(w.any.isEmpty ? Icons.add_circle_outline : Icons.add, size: 18, color: AppColors.accent),
                label: Text(w.any.isEmpty ? 'Choose a joker, card, voucher or tag' : 'or…'),
                onPressed: () => _pick(context),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(children: [
              Row(children: [
                Expanded(
                  child: LabeledDropdown<String>(
                    label: 'Edition',
                    value: w.edition,
                    options: [for (final e in editions) (e, editionLabels[e]!)],
                    onChanged: (v) => state.update((q) => q.wants[index].edition = v),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: LabeledDropdown<int>(
                    label: 'By ante',
                    value: w.byAnte ?? 0,
                    options: [(0, 'Default (${q.maxAnte})'), for (var a = 1; a <= 12; a++) (a, '$a')],
                    onChanged: (v) => state.update((q) => q.wants[index].byAnte = v == 0 ? null : v),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: LabeledDropdown<int>(
                    label: 'Shop in that ante',
                    value: w.byShop ?? 0,
                    options: const [(0, 'Any shop'), (1, 'By shop 1'), (2, 'By shop 2'), (3, 'By shop 3')],
                    onChanged: (v) => state.update((q) => q.wants[index].byShop = v == 0 ? null : v),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: q.hasStickers
                      ? LabeledDropdown<String>(
                          key: ValueKey('stickers-$index'),
                          label: 'Stickers',
                          value: w.stickers,
                          options: [for (final s in stickerFilters) (s, stickerLabels[s]!)],
                          onChanged: (v) => state.update((q) => q.wants[index].stickers = v),
                        )
                      : Align(alignment: Alignment.centerLeft, child: _requiredChip(state, w)),
                ),
              ]),
              if (q.hasStickers) ...[
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerLeft, child: _requiredChip(state, w)),
              ],
            ]),
          ),
          Padding(padding: const EdgeInsets.only(right: 8), child: Column(children: notes)),
        ]),
      ),
    );
  }

  Widget _requiredChip(AppState state, Want w) => FilterChip(
        key: ValueKey('required-$index'),
        label: const Text('Required'),
        selected: w.required,
        tooltip: 'Must be found even if "Need at least" allows skipping some wants',
        onSelected: (v) => state.update((q) => q.wants[index].required = v),
      );

  Future<void> _pick(BuildContext context) async {
    final scope = AppScope.of(context);
    final info = scope.engine.info;
    if (info == null) {
      showSnack(context, 'The search engine is still starting');
      return;
    }
    final picked = await Navigator.of(context).push<List<String>>(MaterialPageRoute(
      builder: (_) => ItemPickerPage(items: info.items, initial: scope.state.query.wants[index].any, wantNumber: index + 1),
    ));
    if (picked == null) return;
    scope.state.update((q) {
      if (index < q.wants.length) q.wants[index].any = picked;
    });
  }
}

class _FixNote extends StatelessWidget {
  final String text, action;
  final VoidCallback onFix;
  const _FixNote(this.text, this.action, this.onFix);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(children: [
        const Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.accent),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5, color: AppColors.accent))),
        TextButton(onPressed: onFix, child: Text(action)),
      ]),
    );
  }
}

// ---------- deck & stake ----------

class RunCard extends StatelessWidget {
  const RunCard({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.watch(context);
    final state = scope.state;
    final q = state.query;
    final info = scope.engine.info;
    final decks = info?.decks ?? const [DeckInfo('Red Deck', '+1 discard every round', null)];
    final stakes = info?.stakes ?? const [StakeInfo('White Stake', 'Base difficulty')];
    final deck = decks.firstWhere((d) => d.name == q.deck, orElse: () => decks.first);
    final stake = stakes.firstWhere((s) => s.name == q.stake, orElse: () => stakes.first);
    final hands = info?.hands ?? const ['Pair'];
    final level = stakeLevel(q.stake);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          LabeledDropdown<String>(
            key: const ValueKey('deck'),
            label: 'Deck',
            value: deck.name,
            options: [for (final d in decks) (d.name, d.changes == null ? d.name : '${d.name}  ★')],
            onChanged: (v) => state.update((q) => q.deck = v),
          ),
          Note(deck.effect, icon: Icons.style_outlined),
          Note(
            deck.changes ?? 'Same shops, packs, vouchers and tags as the Red Deck.',
            icon: deck.changes == null ? Icons.check : Icons.auto_awesome,
            color: deck.changes == null ? AppColors.muted : AppColors.accent,
          ),
          if (q.deck == 'Nebula Deck') ...[
            const SizedBox(height: 12),
            LabeledDropdown<String>(
              key: const ValueKey('telescope-hand'),
              label: 'Your most played hand (Telescope)',
              value: hands.contains(q.telescopeHand) ? q.telescopeHand : hands.first,
              options: [for (final h in hands) (h, h)],
              onChanged: (v) => state.update((q) => q.telescopeHand = v),
            ),
          ],
          const SizedBox(height: 16),
          LabeledDropdown<String>(
            key: const ValueKey('stake'),
            label: 'Stake',
            value: stake.name,
            options: [for (final s in stakes) (s.name, s.name)],
            onChanged: (v) => state.update((q) => q.stake = v),
          ),
          Note(
            level >= 4
                ? 'Shop and Buffoon-pack jokers can be ${[if (level >= 4) 'Eternal', if (level >= 7) 'Perishable', if (level >= 8) 'Rental'].join(', ')}. '
                    'Set "Stickers" on a want to skip the ones you don\'t want.'
                : '${stake.effect}. No joker stickers below Black Stake.',
            icon: Icons.sell_outlined,
          ),
          if (q.deck != 'Red Deck' || q.stake != 'White Stake')
            const Note('balatrohq.com always shows Red Deck on White Stake, so its page will look different for these seeds.'),
        ]),
      ),
    );
  }
}

// ---------- rules ----------

class RulesCard extends StatelessWidget {
  const RulesCard({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.watch(context);
    final state = scope.state;
    final q = state.query;
    final n = q.filledWants.length;
    final info = scope.engine.info;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (n >= 2)
            SettingRow(
              label: 'Need at least',
              hint: 'of your $n wants',
              child: PlainDropdown<int>(
                key: const ValueKey('min-matches'),
                value: q.effectiveMin(),
                options: [for (var k = 1; k <= n; k++) (k, k == n ? 'All $n' : '$k of $n')],
                onChanged: (v) => state.update((q) => q.minMatches = v >= n ? null : v),
              ),
            ),
          SettingRow(
            label: 'Within ante',
            hint: 'default deadline for each want',
            child: PlainDropdown<int>(
              key: const ValueKey('max-ante'),
              value: q.maxAnte,
              options: [for (var a = 1; a <= 12; a++) (a, 'Ante $a')],
              onChanged: (v) => state.update((q) => q.maxAnte = v),
            ),
          ),
          SettingRow(
            label: 'Rerolls per shop',
            hint: 'how many you\'d do in every shop',
            child: PlainDropdown<int>(
              value: q.rerolls,
              options: [(0, 'None'), for (final r in [1, 2, 3, 4, 5, 6, 8, 10, 15, 20]) (r, '$r')],
              onChanged: (v) => state.update((q) => q.rerolls = v),
            ),
          ),
          SettingRow(
            label: 'Shop card slots',
            hint: q.deck == 'Zodiac Deck' ? 'Zodiac Deck starts with Overstock' : null,
            child: PlainDropdown<int>(
              value: q.effectiveSlots,
              options: [if (q.deck != 'Zodiac Deck') (2, '2 (normal)'), (3, '3 (Overstock)'), (4, '4 (Overstock+)')],
              onChanged: (v) => state.update((q) => q.shopSlots = v),
            ),
          ),
          const SizedBox(height: 8),
          const Text('Look in', style: TextStyle(fontSize: 14.5)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            FilterChip(label: const Text('Shop cards'), selected: q.lookShop, onSelected: (v) => state.update((q) => q.lookShop = v)),
            FilterChip(label: const Text('Booster packs'), selected: q.lookPacks, onSelected: (v) => state.update((q) => q.lookPacks = v)),
            FilterChip(label: const Text('Vouchers'), selected: q.lookVouchers, onSelected: (v) => state.update((q) => q.lookVouchers = v)),
            FilterChip(
                key: const ValueKey('look-tags'), label: const Text('Skip tags'), selected: q.lookTags, onSelected: (v) => state.update((q) => q.lookTags = v)),
          ]),
          const SizedBox(height: 16),
          LabeledDropdown<String>(
            label: 'Gated jokers (Glass, Steel, Stone, Lucky Cat, Golden Ticket, Cavendish)',
            value: q.gated,
            options: [for (final m in gatedModes) (m, gatedLabels[m]!)],
            onChanged: (v) => state.update((q) => q.gated = v),
          ),
          const SizedBox(height: 14),
          const Text('Avoid bosses', style: TextStyle(fontSize: 14.5)),
          Text('Reject seeds with these bosses up to ante ${q.maxAnte}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final b in q.avoidBosses)
              InputChip(
                label: Text(b),
                onDeleted: () => state.update((q) => q.avoidBosses.remove(b)),
                visualDensity: VisualDensity.compact,
              ),
            ActionChip(
              key: const ValueKey('add-boss'),
              avatar: const Icon(Icons.add, size: 18, color: AppColors.accent),
              label: const Text('Add boss'),
              onPressed: info == null ? null : () => _pickBoss(context, info),
            ),
          ]),
        ]),
      ),
    );
  }

  Future<void> _pickBoss(BuildContext context, EngineInfo info) async {
    final state = AppScope.of(context).state;
    final chosen = state.query.avoidBosses.map(itemKey).toSet();
    final list = info.bosses.where((b) => !chosen.contains(itemKey(b.name))).toList()
      ..sort((a, b) => a.showdown == b.showdown ? a.name.compareTo(b.name) : (a.showdown ? 1 : -1));
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppColors.panel,
      builder: (ctx) => SafeArea(
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.7,
          child: ListView(children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Avoid a boss', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            for (final b in list)
              ListTile(
                title: Row(children: [
                  Flexible(child: Text(b.name)),
                  if (b.showdown) const Padding(padding: EdgeInsets.only(left: 6), child: KindBadge('final boss', AppColors.rare)),
                  if (!b.showdown && b.minAnte > 1) Padding(padding: const EdgeInsets.only(left: 6), child: KindBadge('ante ${b.minAnte}+', AppColors.tag)),
                ]),
                subtitle: Text(b.effect, style: const TextStyle(color: AppColors.muted)),
                onTap: () => Navigator.of(ctx).pop(b.name),
              ),
          ]),
        ),
      ),
    );
    if (picked != null) state.update((q) => q.avoidBosses.add(picked));
  }
}

// ---------- seeds ----------

class SeedsCard extends StatefulWidget {
  const SeedsCard({super.key});

  @override
  State<SeedsCard> createState() => _SeedsCardState();
}

class _SeedsCardState extends State<SeedsCard> {
  late final TextEditingController _start, _count, _max, _list;

  @override
  void initState() {
    super.initState();
    final q = AppScope.of(context).state.query;
    _start = TextEditingController(text: '${q.start}');
    _count = TextEditingController(text: '${q.count}');
    _max = TextEditingController(text: '${q.maxResults}');
    _list = TextEditingController(text: q.listText);
  }

  @override
  void dispose() {
    _start.dispose();
    _count.dispose();
    _max.dispose();
    _list.dispose();
    super.dispose();
  }

  Widget _numField(TextEditingController c, String label, ValueChanged<int> onValue, {String? suffix, Key? key}) {
    return TextField(
      key: key,
      controller: c,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(9)],
      decoration: InputDecoration(labelText: label, suffixText: suffix, isDense: true, border: const OutlineInputBorder()),
      onChanged: (v) {
        final n = int.tryParse(v);
        if (n != null && n >= 1) onValue(n);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.watch(context);
    final state = scope.state;
    final q = state.query;
    final cpu = scope.engine.defaultThreads;
    final maxThreads = (scope.engine.info?.cpu ?? 8).clamp(4, 16);
    final listCount = q.mode == SeedMode.list ? parseSeedList(q.listText).length : 0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<SeedMode>(
              key: const ValueKey('seed-mode'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: SeedMode.numeric, label: Text('1, 2, 3…')),
                ButtonSegment(value: SeedMode.random, label: Text('Random')),
                ButtonSegment(value: SeedMode.list, label: Text('My list')),
              ],
              selected: {q.mode},
              onSelectionChanged: (s) => state.update((q) => q.mode = s.first),
            ),
          ),
          const SizedBox(height: 14),
          if (q.mode == SeedMode.numeric) ...[
            Row(children: [
              Expanded(child: _numField(_start, 'Start at', (n) => state.update((q) => q.start = n), key: const ValueKey('seed-start'))),
              const SizedBox(width: 10),
              Expanded(child: _numField(_count, 'How many', (n) => state.update((q) => q.count = n), key: const ValueKey('seed-count'))),
            ]),
            const Note('Results come back in seed order, so the first match is the lowest seed. A 0 is read as the letter O, like the game does (10 is 1O).'),
          ],
          if (q.mode == SeedMode.random) ...[
            _numField(_count, 'How many random seeds', (n) => state.update((q) => q.count = n), key: const ValueKey('seed-count')),
            const Note('Random 8-character seeds, like the ones the game makes.'),
          ],
          if (q.mode == SeedMode.list) ...[
            TextField(
              key: const ValueKey('seed-list'),
              controller: _list,
              minLines: 3,
              maxLines: 8,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(
                labelText: 'Seeds to check',
                hintText: 'Paste seeds separated by spaces, commas or new lines',
                border: const OutlineInputBorder(),
                helperText: '$listCount seed${listCount == 1 ? '' : 's'}',
              ),
              onChanged: (v) => state.update((q) => q.listText = v),
            ),
          ],
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: _numField(_max, 'Stop after', (n) => state.update((q) => q.maxResults = n), suffix: 'matches', key: const ValueKey('max-results'))),
            const SizedBox(width: 10),
            Expanded(
              child: LabeledDropdown<int>(
                label: 'Threads',
                value: q.threads,
                options: [(0, 'Auto ($cpu)'), for (var t = 1; t <= maxThreads; t++) (t, '$t')],
                onChanged: (v) => state.update((q) => q.threads = v),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}
