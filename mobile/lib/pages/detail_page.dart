import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets/common.dart';

Future<void> showInspectDialog(BuildContext context) async {
  final scope = AppScope.of(context);
  final seed = await showDialog<String>(context: context, builder: (_) => const _InspectDialog());
  if (seed == null || seed.isEmpty || !context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SeedDetailPage(seed: seed, query: scope.state.query.toEngineJson())));
}

class _UpperCase extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) => newValue.copyWith(text: newValue.text.toUpperCase());
}

class _InspectDialog extends StatefulWidget {
  const _InspectDialog();
  @override
  State<_InspectDialog> createState() => _InspectDialogState();
}

class _InspectDialogState extends State<_InspectDialog> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _go() => Navigator.of(context).pop(_c.text.trim());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Inspect a seed'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(
          key: const ValueKey('inspect-field'),
          controller: _c,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
          enableSuggestions: false,
          style: mono.copyWith(fontSize: 20),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9]')), _UpperCase(), LengthLimitingTextInputFormatter(8)],
          decoration: const InputDecoration(hintText: 'e.g. 7974', border: OutlineInputBorder()),
          onSubmitted: (_) => _go(),
        ),
        const SizedBox(height: 8),
        const Text('Shows every shop, pack, voucher, tag and boss, and what your current wants would pick.',
            style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const ValueKey('inspect-go'), onPressed: _go, child: const Text('Inspect')),
      ],
    );
  }
}

/// Everything about one seed, ante by ante, with what the finder picked highlighted.
class SeedDetailPage extends StatefulWidget {
  final String seed;
  final Map<String, dynamic> query;
  const SeedDetailPage({super.key, required this.seed, required this.query});

  @override
  State<SeedDetailPage> createState() => _SeedDetailPageState();
}

class _SeedDetailPageState extends State<SeedDetailPage> {
  Future<Map<String, dynamic>>? _future;
  int _antes = 0;
  String? _seedShown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= _load();
  }

  Future<Map<String, dynamic>> _load() async {
    final d = await AppScope.of(context).engine.describe(widget.seed, widget.query, antes: _antes);
    if (mounted) setState(() => _seedShown = d['seed']?.toString());
    return d;
  }

  void _setAntes(int n) {
    setState(() {
      _antes = n;
      _future = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final seed = _seedShown ?? widget.seed.toUpperCase();
    return Scaffold(
      appBar: AppBar(
        title: Text(seed, style: mono.copyWith(fontSize: 20)),
        actions: [
          IconButton(tooltip: 'Copy seed', icon: const Icon(Icons.copy), onPressed: () => copyText(context, seed, 'seed $seed')),
          IconButton(tooltip: 'Open on balatrohq.com', icon: const Icon(Icons.open_in_new), onPressed: () => openSeedOnWeb(context, seed)),
          PopupMenuButton<int>(
            tooltip: 'How many antes',
            icon: const Icon(Icons.layers_outlined),
            onSelected: _setAntes,
            itemBuilder: (_) => [
              const PopupMenuItem(enabled: false, child: Text('Show antes up to…')),
              for (var a = 1; a <= 8; a++) PopupMenuItem(value: a, child: Text('Ante $a')),
            ],
          ),
        ],
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('${snap.error}', textAlign: TextAlign.center, style: const TextStyle(color: AppColors.bad)),
              ),
            );
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          return _DetailView(data: snap.data!);
        },
      ),
    );
  }
}

class _DetailView extends StatelessWidget {
  final Map<String, dynamic> data;
  const _DetailView({required this.data});

  @override
  Widget build(BuildContext context) {
    final settings = Map<String, dynamic>.from(data['settings'] as Map? ?? const {});
    final ev = data['evaluation'] is Map ? Map<String, dynamic>.from(data['evaluation'] as Map) : null;
    final antes = [for (final a in (data['antes'] as List? ?? const [])) Map<String, dynamic>.from(a as Map)];
    final gates = [for (final g in (data['gates'] as List? ?? const [])) Map<String, dynamic>.from(g as Map)];
    final rerolls = settings['rerolls'] ?? 0;
    final deckChanges = data['deck'] is Map ? (data['deck'] as Map)['changes']?.toString() : null;

    return ListView(
      key: const ValueKey('detail-list'),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 28),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              '${settings['deck'] ?? 'Red Deck'}${settings['telescopeHand'] != null ? ' (most played: ${settings['telescopeHand']})' : ''} · ${settings['stake'] ?? 'White Stake'}',
              key: const ValueKey('detail-run'),
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
            ),
            Text(
              'No skips · ${rerolls == 0 ? 'no rerolls' : '$rerolls reroll${rerolls == 1 ? '' : 's'}/shop'} · ${settings['shopSlots'] ?? 2} card slots · gated jokers: ${settings['gated'] ?? 'realistic'}',
              style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
            ),
            if (deckChanges != null) Note(deckChanges, icon: Icons.auto_awesome, color: AppColors.accent),
            if ((settings['deck'] ?? 'Red Deck') != 'Red Deck' || (settings['stake'] ?? 'White Stake') != 'White Stake')
              const Note('balatrohq.com always shows Red Deck on White Stake, so its page will differ.'),
          ]),
        ),
        if (ev != null) _EvaluationCard(ev: ev),
        if (ev != null) const SizedBox(height: 12),
        for (final a in antes) ...[
          _AnteCard(ante: a),
          const SizedBox(height: 12),
        ],
        if (gates.isNotEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Earliest way to unlock gated jokers', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                for (final g in gates)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: '${g['label']}: ', style: const TextStyle(fontWeight: FontWeight.w600)),
                      TextSpan(text: '${g['how']}', style: const TextStyle(color: AppColors.muted)),
                    ])),
                  ),
              ]),
            ),
          ),
        const SizedBox(height: 12),
        const _Legend(),
      ],
    );
  }
}

class _EvaluationCard extends StatelessWidget {
  final Map<String, dynamic> ev;
  const _EvaluationCard({required this.ev});

  @override
  Widget build(BuildContext context) {
    final pass = ev['pass'] == true;
    final picks = [for (final p in (ev['picks'] as List? ?? const [])) Pick.fromJson(Map<String, dynamic>.from(p as Map))];
    final missing = [for (final m in (ev['missing'] as List? ?? const [])) m.toString()];
    final notes = [for (final m in (ev['notes'] as List? ?? const [])) m.toString()];
    final bossFail = ev['bossFail']?.toString();
    return Card(
      color: (pass ? AppColors.good : AppColors.accent).withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(pass ? Icons.check_circle : Icons.info_outline, color: pass ? AppColors.good : AppColors.accent),
            const SizedBox(width: 8),
            Expanded(
              child: Text('${ev['matched']}/${ev['total']} wants${pass ? '' : ' (not a match for your rules)'}',
                  key: const ValueKey('eval-title'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
          ]),
          if (bossFail != null) Note('Rejected: boss $bossFail', icon: Icons.block, color: AppColors.bad),
          for (final p in picks)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.check, size: 16, color: AppColors.good)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: p.got, style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (p.want != p.got) TextSpan(text: '  for "${p.want}"', style: const TextStyle(color: AppColors.muted)),
                    TextSpan(text: '\n${p.where}', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                  ])),
                ),
              ]),
            ),
          for (final m in missing) Note('Not found: $m', icon: Icons.close, color: AppColors.muted),
          for (final n in notes) Note(n, icon: Icons.lock_outline),
        ]),
      ),
    );
  }
}

class _AnteCard extends StatelessWidget {
  final Map<String, dynamic> ante;
  const _AnteCard({required this.ante});

  @override
  Widget build(BuildContext context) {
    final boss = ante['boss'] is Map ? Map<String, dynamic>.from(ante['boss'] as Map) : null;
    final tags = [for (final t in (ante['tags'] as List? ?? const [])) Map<String, dynamic>.from(t as Map)];
    final visits = [for (final v in (ante['visits'] as List? ?? const [])) Map<String, dynamic>.from(v as Map)];
    final info = AppScope.of(context).engine.info;
    final voucher = ante['voucher']?.toString() ?? '?';
    final bonus = ante['bonusTag'] is Map ? Map<String, dynamic>.from(ante['bonusTag'] as Map) : null;
    return Card(
      key: ValueKey('ante-${ante['ante']}'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Ante ${ante['ante']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            _InfoPill(
              label: 'Boss',
              value: boss?['name']?.toString() ?? '?',
              color: ante['bossAvoided'] == true ? AppColors.bad : AppColors.rare,
              bad: ante['bossAvoided'] == true,
              detail: boss?['effect']?.toString(),
            ),
            _InfoPill(
              label: 'Voucher',
              value: voucher,
              color: AppColors.voucher,
              picked: ante['voucherPicked'] != null,
              wanted: ante['voucherWanted'] == true,
              detail: info?.lookup(voucher)?.effect,
            ),
            for (var i = 0; i < tags.length; i++)
              _InfoPill(
                label: i == 0 ? 'Small tag' : 'Big tag',
                value: tags[i]['name']?.toString() ?? '?',
                color: AppColors.tag,
                picked: tags[i]['picked'] != null,
                wanted: tags[i]['wanted'] == true,
                detail: 'Get it by skipping the ${i == 0 ? 'Small' : 'Big'} Blind of ante ${ante['ante']}.',
              ),
            if (bonus != null)
              _InfoPill(
                label: 'Free',
                value: bonus['name']?.toString() ?? '?',
                color: AppColors.tag,
                picked: bonus['picked'] != null,
                wanted: bonus['wanted'] == true,
                detail: 'From the ${bonus['from']}: you get it after the Boss Blind of ante ${(ante['ante'] as num) - 1}.',
              ),
          ]),
          for (final v in visits) _VisitSection(visit: v),
        ]),
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  final String label, value;
  final Color color;
  final bool picked, wanted, bad;
  final String? detail;
  const _InfoPill({required this.label, required this.value, required this.color, this.picked = false, this.wanted = false, this.bad = false, this.detail});

  @override
  Widget build(BuildContext context) {
    final border = picked ? AppColors.good : wanted ? AppColors.good.withValues(alpha: 0.6) : bad ? AppColors.bad : AppColors.line;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: detail == null || detail!.isEmpty
          ? null
          : () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                backgroundColor: AppColors.panel,
                builder: (ctx) => SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(label, style: const TextStyle(color: AppColors.muted)),
                      Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      Text(detail!),
                    ]),
                  ),
                ),
              ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: bad ? AppColors.bad.withValues(alpha: 0.15) : picked ? AppColors.good.withValues(alpha: 0.15) : AppColors.panel2,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: border, width: picked ? 1.6 : 1),
        ),
        child: Text.rich(TextSpan(children: [
          TextSpan(text: '$label  ', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
          TextSpan(text: value, style: TextStyle(color: bad ? AppColors.bad : AppColors.text, fontSize: 13, fontWeight: FontWeight.w600)),
          if (picked) const TextSpan(text: '  ✓', style: TextStyle(color: AppColors.good, fontWeight: FontWeight.w700)),
        ])),
      ),
    );
  }
}

class _VisitSection extends StatelessWidget {
  final Map<String, dynamic> visit;
  const _VisitSection({required this.visit});

  @override
  Widget build(BuildContext context) {
    final slots = [for (final s in (visit['slots'] as List? ?? const [])) Map<String, dynamic>.from(s as Map)];
    final packs = [for (final p in (visit['packs'] as List? ?? const [])) Map<String, dynamic>.from(p as Map)];
    final byReroll = <int, List<Map<String, dynamic>>>{};
    for (final s in slots) {
      byReroll.putIfAbsent((s['reroll'] as num?)?.toInt() ?? 0, () => []).add(s);
    }
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('Shop ${visit['visit']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
          const SizedBox(width: 8),
          Expanded(child: Text('${visit['label']}', style: const TextStyle(color: AppColors.muted, fontSize: 12.5))),
        ]),
        const SizedBox(height: 6),
        for (final e in byReroll.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 62,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(e.key == 0 ? 'cards' : 'reroll ${e.key}', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                ),
              ),
              Expanded(
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final s in e.value)
                    ItemPill(
                      item: s['item'] is Map ? Map<String, dynamic>.from(s['item'] as Map) : null,
                      pickedFor: [for (final w in (s['picked'] as List? ?? const [])) w.toString()],
                    ),
                ]),
              ),
            ]),
          ),
        for (final p in packs) _PackBox(pack: p),
      ]),
    );
  }
}

class _PackBox extends StatelessWidget {
  final Map<String, dynamic> pack;
  const _PackBox({required this.pack});

  @override
  Widget build(BuildContext context) {
    final picked = [for (final w in (pack['picked'] as List? ?? const [])) w.toString()];
    final items = [for (final it in (pack['items'] as List? ?? const [])) it is Map ? Map<String, dynamic>.from(it) : null];
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(10, 7, 10, 9),
      decoration: BoxDecoration(
        color: picked.isNotEmpty ? AppColors.good.withValues(alpha: 0.07) : AppColors.bg.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: picked.isNotEmpty ? AppColors.good : AppColors.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.inventory_2_outlined, size: 14, color: AppColors.muted),
          const SizedBox(width: 6),
          Expanded(child: Text('${pack['label']}', style: const TextStyle(color: AppColors.muted, fontSize: 12.5))),
          if (picked.isNotEmpty)
            Flexible(
              child: Text('✓ take ${picked.join(', ')}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.good, fontSize: 12, fontWeight: FontWeight.w600)),
            ),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final it in items) ItemPill(item: it, pickedFor: const [])]),
      ]),
    );
  }
}

const _stickerColors = {
  'Eternal': Color(0xFFC9A2F0),
  'Perishable': Color(0xFF8FB8DE),
  'Rental': Color(0xFFE0B84F),
};

const _stickerHelp = {
  'Eternal': "Eternal: can't be sold or destroyed",
  'Perishable': 'Perishable: debuffed after 5 rounds',
  'Rental': 'Rental: costs \$1 to buy, then \$3 at the end of every round',
};

const _editionColors = {
  'Foil': Color(0xFF8FB8DE),
  'Holographic': Color(0xFFE57C9A),
  'Polychrome': Color(0xFFC9A2F0),
  'Negative': Color(0xFFB0B4BC),
};

/// One card in a shop slot or pack.
class ItemPill extends StatelessWidget {
  final Map<String, dynamic>? item;
  final List<String> pickedFor;
  const ItemPill({super.key, required this.item, required this.pickedFor});

  @override
  Widget build(BuildContext context) {
    final it = item;
    if (it == null) return const Text('?');
    final info = AppScope.of(context).engine.info;
    final name = it['name']?.toString() ?? '?';
    final spawn = it['spawn']?.toString();
    final kind = it['kind']?.toString() ?? '';
    final cat = info?.lookup(spawn ?? name);
    final color = kind == 'card' ? AppColors.card : spawn != null ? AppColors.legendary : colorForItem(cat);
    final edition = (spawn != null ? it['spawnEdition'] : it['edition'])?.toString();
    final picked = pickedFor.isNotEmpty;
    final wanted = it['wanted'] == true;
    final gated = it['gatedBy'] != null || it['wouldBe'] != null;
    final stickers = [for (final s in (it['stickers'] as List? ?? const [])) s.toString()];
    final label = spawn != null ? 'The Soul → $spawn' : name;
    final border = picked ? AppColors.good : wanted ? AppColors.good.withValues(alpha: 0.65) : gated ? AppColors.accent : AppColors.line;

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _showDetails(context, it, cat, label, color, edition),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: picked ? AppColors.good.withValues(alpha: 0.16) : AppColors.panel2,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border, width: picked ? 1.8 : 1),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Dot(color, size: 8),
          const SizedBox(width: 6),
          Flexible(child: Text(label, style: TextStyle(fontSize: 13, fontWeight: wanted || picked ? FontWeight.w700 : FontWeight.w500))),
          if (edition != null) ...[
            const SizedBox(width: 5),
            KindBadge(edition == 'Holographic' ? 'Holo' : edition == 'Polychrome' ? 'Poly' : edition, _editionColors[edition] ?? AppColors.tag),
          ],
          for (final st in stickers) ...[const SizedBox(width: 4), KindBadge(st == 'Perishable' ? 'Perish' : st, _stickerColors[st] ?? AppColors.tag)],
          if (gated) ...[const SizedBox(width: 4), const Icon(Icons.lock_outline, size: 12, color: AppColors.accent)],
          if (picked) ...[const SizedBox(width: 4), const Icon(Icons.check, size: 14, color: AppColors.good)],
        ]),
      ),
    );
  }

  void _showDetails(BuildContext context, Map<String, dynamic> it, CatalogItem? cat, String label, Color color, String? edition) {
    final orig = it['orig'] is Map ? (it['orig'] as Map)['name']?.toString() : null;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppColors.panel,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Dot(color, size: 12),
              const SizedBox(width: 8),
              Expanded(child: Text(label, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
            ]),
            const SizedBox(height: 6),
            Wrap(spacing: 6, children: [
              if (cat != null) KindBadge(kindLabel(cat), color),
              if (it['kind'] == 'card') const KindBadge('playing card', AppColors.card),
              if (edition != null) KindBadge(edition, _editionColors[edition] ?? AppColors.tag),
            ]),
            if (cat != null && cat.effect.isNotEmpty) ...[const SizedBox(height: 10), Text(cat.effect)],
            for (final st in (it['stickers'] as List? ?? const [])) Note(_stickerHelp['$st'] ?? '$st', icon: Icons.sell_outlined, color: _stickerColors['$st'] ?? AppColors.muted),
            if (it['note'] != null) Note('${it['note']}', icon: Icons.lock_outline, color: AppColors.accent),
            if (orig != null) Note('If you don\'t own that card yet, this slot is $orig instead.'),
            if (pickedFor.isNotEmpty) Note('The finder picked this for: ${pickedFor.join(', ')}', icon: Icons.check, color: AppColors.good),
          ]),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    Widget box(Color border, {Color? fill, double w = 1}) => Container(
          width: 18,
          height: 12,
          decoration: BoxDecoration(color: fill ?? AppColors.panel2, borderRadius: BorderRadius.circular(3), border: Border.all(color: border, width: w)),
        );
    Widget row(Widget b, String t) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [b, const SizedBox(width: 8), Expanded(child: Text(t, style: const TextStyle(color: AppColors.muted, fontSize: 12.5)))]),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        row(box(AppColors.good, fill: AppColors.good.withValues(alpha: 0.16), w: 1.8), 'Picked by the finder for one of your wants'),
        row(box(AppColors.good.withValues(alpha: 0.65)), 'Another copy of something you want'),
        row(box(AppColors.accent), 'Depends on owning a gated card. The website never shows gated jokers, so it may show a different card here.'),
        row(const Icon(Icons.touch_app_outlined, size: 16, color: AppColors.muted), 'Tap any card for its effect'),
      ]),
    );
  }
}
