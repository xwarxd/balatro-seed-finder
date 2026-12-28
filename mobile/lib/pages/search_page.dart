import 'package:flutter/material.dart';

import '../engine.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'detail_page.dart';

/// Live progress and results of the current (or last) search. Leaving the page doesn't stop the search.
class SearchPage extends StatelessWidget {
  const SearchPage({super.key});

  @override
  Widget build(BuildContext context) {
    final engine = AppScope.of(context).engine;
    return ListenableBuilder(
      listenable: engine,
      builder: (context, _) {
        final run = engine.run;
        if (run == null) {
          return Scaffold(appBar: AppBar(title: const Text('Results')), body: const Center(child: Text('No search yet')));
        }
        return ListenableBuilder(
          listenable: run,
          builder: (context, _) => _RunView(run: run, engine: engine),
        );
      },
    );
  }
}

class _RunView extends StatelessWidget {
  final SearchRun run;
  final EngineApi engine;
  const _RunView({required this.run, required this.engine});

  @override
  Widget build(BuildContext context) {
    final results = run.visible;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Results'),
        actions: [
          if (results.isNotEmpty)
            IconButton(
              tooltip: 'Copy seeds',
              icon: const Icon(Icons.copy_all_outlined),
              onPressed: () => copyText(context, results.map((r) => r.seed).join('\n'), '${results.length} seed${results.length == 1 ? '' : 's'}'),
            ),
          if (results.isNotEmpty)
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'text') copyText(context, results.map((r) => r.toText()).join('\n\n'), 'results with details');
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 'text', child: Text('Copy results with details'))],
            ),
        ],
      ),
      body: ListView(
        key: const ValueKey('results-list'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _StatusCard(run: run),
          if (run.errors.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Card(
                color: AppColors.bad.withValues(alpha: 0.12),
                child: Padding(padding: const EdgeInsets.all(14), child: Text(run.errors.join('\n'), style: const TextStyle(color: AppColors.bad))),
              ),
            ),
          const SizedBox(height: 12),
          if (results.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
              child: Text(
                run.active
                    ? 'No matches yet…'
                    : run.status == RunStatus.error
                        ? ''
                        : 'No seeds matched.\nTry a later ante, a few rerolls, "Need at least" fewer wants, or more seeds.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.muted, height: 1.5),
              ),
            ),
          if (results.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(
                run.ordered ? 'Matches in seed order. Tap a seed to see its shops, long-press to copy it.' : 'Tap a seed to see its shops, long-press to copy it.',
                style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
              ),
            ),
          for (var i = 0; i < results.length; i++) ...[
            _ResultCard(rank: i + 1, result: results[i], run: run),
            const SizedBox(height: 8),
          ],
        ],
      ),
      bottomNavigationBar: run.active
          ? Material(
              color: AppColors.panel,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  child: SizedBox(
                    height: 48,
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      key: const ValueKey('stop-button'),
                      onPressed: run.stopping ? null : engine.stopSearch,
                      icon: const Icon(Icons.stop_circle_outlined),
                      label: Text(run.stopping ? 'Stopping…' : 'Stop search'),
                    ),
                  ),
                ),
              ),
            )
          : null,
    );
  }
}

class _StatusCard extends StatelessWidget {
  final SearchRun run;
  const _StatusCard({required this.run});

  @override
  Widget build(BuildContext context) {
    final p = run.progress;
    final q = run.query;
    final n = run.visible.length;
    final title = switch (run.status) {
      RunStatus.running => 'Searching…',
      RunStatus.done => 'Done',
      RunStatus.stopped => 'Stopped',
      RunStatus.error => 'Search failed',
    };
    final wants = run.labels.isNotEmpty ? run.labels : [for (final w in q.filledWants) w.any.join(' or ')];
    final need = run.minMatches > 0 && run.minMatches < wants.length ? '${run.minMatches} of ${wants.length}' : wants.length > 1 ? 'all of' : '';
    final lines = <String>[
      '${fmtInt(p.checked)} seeds checked${p.rate > 0 ? ' · ${fmtInt(p.rate)}/s' : ''}${run.threads > 0 ? ' · ${run.threads} threads' : ''}',
      if (p.mode == 'numeric' && p.frontier != null && p.frontier! > p.startIdx) 'Every seed ${fmtInt(p.startIdx)}–${fmtInt(p.frontier! - 1)} checked',
      '$n match${n == 1 ? '' : 'es'}${run.active ? ' so far' : ''} (stops at ${q.maxResults})',
      if (p.skipped > 0) '${fmtInt(p.skipped)} unreadable seed${p.skipped == 1 ? '' : 's'} skipped${run.skippedSeeds.isNotEmpty ? ': ${run.skippedSeeds.take(5).join(', ')}' : ''}',
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (run.active) const Padding(padding: EdgeInsets.only(right: 10), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
            Text(title, key: const ValueKey('run-status'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ]),
          const SizedBox(height: 6),
          Text(wants.isEmpty ? 'Any seed without the avoided bosses' : ['Looking for', if (need.isNotEmpty) need, wants.join(' · ')].join(' '),
              style: const TextStyle(color: AppColors.text, fontSize: 13.5)),
          Text(
            '${q.deck} · ${q.stake} · by ante ${q.maxAnte} · ${q.rerolls == 0 ? 'no rerolls' : '${q.rerolls} reroll${q.rerolls == 1 ? '' : 's'}/shop'} · gated: ${q.gated}'
            '${q.avoidBosses.isNotEmpty ? ' · avoiding ${q.avoidBosses.join(', ')}' : ''}',
            style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
          ),
          const SizedBox(height: 10),
          for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 2), child: Text(l, style: const TextStyle(fontSize: 13.5))),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: run.fraction, minHeight: 6),
          ),
        ]),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  final int rank;
  final MatchResult result;
  final SearchRun run;
  const _ResultCard({required this.rank, required this.result, required this.run});

  @override
  Widget build(BuildContext context) {
    final full = result.matched == result.total;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('result-${result.seed}'),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => SeedDetailPage(seed: result.seed, query: run.engineQuery))),
        onLongPress: () => copyText(context, result.seed, 'seed ${result.seed}'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text('$rank', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              const SizedBox(width: 10),
              Flexible(child: Text(result.seed, style: mono.copyWith(fontSize: 20))),
              const SizedBox(width: 10),
              KindBadge('${result.matched}/${result.total}', full ? AppColors.good : AppColors.accent),
              const Spacer(),
              IconButton(
                tooltip: 'Copy seed',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.copy, size: 18),
                onPressed: () => copyText(context, result.seed, 'seed ${result.seed}'),
              ),
              IconButton(
                tooltip: 'Open on balatrohq.com',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.open_in_new, size: 18),
                onPressed: () => openSeedOnWeb(context, result.seed),
              ),
            ]),
            const SizedBox(height: 4),
            for (final p in result.picks)
              Padding(
                padding: const EdgeInsets.only(top: 3, right: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.check, size: 15, color: AppColors.good)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: p.got, style: const TextStyle(fontWeight: FontWeight.w600)),
                      TextSpan(text: '  ${shortWhere(p.where)}', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                    ])),
                  ),
                ]),
              ),
            if (result.missing.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4, right: 8),
                child: Text('missing: ${result.missing.join(', ')}', style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
              ),
          ]),
        ),
      ),
    );
  }
}
