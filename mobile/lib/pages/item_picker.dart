import 'package:flutter/material.dart';

import '../models.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Full-screen catalog search. Returns the selected names (in the order picked), or null on back.
class ItemPickerPage extends StatefulWidget {
  final List<CatalogItem> items;
  final List<String> initial;
  final int wantNumber;
  const ItemPickerPage({super.key, required this.items, required this.initial, required this.wantNumber});

  @override
  State<ItemPickerPage> createState() => _ItemPickerPageState();
}

class _Filter {
  final String label;
  final bool Function(CatalogItem) test;
  const _Filter(this.label, this.test);
}

final _filters = <_Filter>[
  _Filter('All', (_) => true),
  _Filter('Jokers', (i) => i.kind == 'joker'),
  _Filter('Legendary', (i) => i.kind == 'legendary'),
  _Filter('Tarot', (i) => i.kind == 'tarot'),
  _Filter('Planet', (i) => i.kind == 'planet'),
  _Filter('Spectral', (i) => i.kind == 'spectral'),
  _Filter('Vouchers', (i) => i.kind == 'voucher'),
  _Filter('Skip tags', (i) => i.kind == 'tag'),
];

class _ItemPickerPageState extends State<ItemPickerPage> {
  final _search = TextEditingController();
  late final List<String> _selected = [...widget.initial];
  int _filter = 0;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _isSelected(CatalogItem it) => _selected.any((n) => itemKey(n) == it.key);

  void _toggle(CatalogItem it) {
    setState(() {
      if (_isSelected(it)) {
        _selected.removeWhere((n) => itemKey(n) == it.key);
      } else {
        _selected.add(it.name);
      }
    });
  }

  /// Rows to show: group headers (String) and items, or a flat ranked list while searching.
  List<Object> _rows() {
    final k = itemKey(_search.text);
    final f = _filters[_filter].test;
    var list = widget.items.where(f).toList();
    if (k.isNotEmpty) {
      list = list.where((it) => it.key.contains(k) || itemKey(it.effect).contains(k)).toList();
      int rank(CatalogItem it) => it.key.startsWith(k) ? 0 : it.key.contains(k) ? 1 : 2;
      list.sort((a, b) {
        final r = rank(a) - rank(b);
        return r != 0 ? r : a.name.compareTo(b.name);
      });
      return list;
    }
    final rows = <Object>[];
    String? group;
    for (final it in list) {
      if (it.group != group) {
        group = it.group;
        rows.add(group);
      }
      rows.add(it);
    }
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows();
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _search,
          autofocus: widget.initial.isEmpty,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search want ${widget.wantNumber}…',
            border: InputBorder.none,
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(_search.clear),
                  ),
          ),
          onChanged: (_) => setState(() {}),
        ),
      ),
      body: Column(children: [
        SizedBox(
          height: 48,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            itemCount: _filters.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, i) => ChoiceChip(
              label: Text(_filters[i].label),
              selected: _filter == i,
              onSelected: (_) => setState(() => _filter = i),
              visualDensity: VisualDensity.compact,
            ),
          ),
        ),
        const Divider(),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('Nothing matches', style: TextStyle(color: AppColors.muted)))
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final r = rows[i];
                    if (r is String) {
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                        child: Text(r.toUpperCase(),
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1, color: AppColors.muted)),
                      );
                    }
                    final it = r as CatalogItem;
                    final sel = _isSelected(it);
                    final c = colorForItem(it);
                    return ListTile(
                      key: ValueKey('pick-${it.key}'),
                      dense: true,
                      leading: Dot(c, size: 12),
                      minLeadingWidth: 12,
                      title: Row(children: [
                        Flexible(child: Text(it.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                        const SizedBox(width: 6),
                        KindBadge(kindLabel(it), c),
                        if (it.gated) ...[
                          const SizedBox(width: 4),
                          const Tooltip(message: 'Needs a matching card first', child: Icon(Icons.lock_outline, size: 14, color: AppColors.accent)),
                        ],
                      ]),
                      subtitle: it.effect.isEmpty
                          ? null
                          : Text(it.effect, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                      trailing: Icon(sel ? Icons.check_circle : Icons.radio_button_unchecked, color: sel ? AppColors.good : AppColors.line),
                      onTap: () => _toggle(it),
                    );
                  },
                ),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(children: [
            Expanded(
              child: Text(
                _selected.isEmpty ? 'Tap items to add them' : _selected.join(' or '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppColors.muted),
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.icon(
              key: const ValueKey('picker-done'),
              onPressed: () => Navigator.of(context).pop(_selected),
              icon: const Icon(Icons.check),
              label: Text(_selected.isEmpty ? 'Done' : 'Use ${_selected.length}'),
            ),
          ]),
        ),
      ),
    );
  }
}
