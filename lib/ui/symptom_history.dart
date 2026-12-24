import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/catalog.dart';
import '../engine/copy.dart' show Tone;
import '../engine/dates.dart';
import '../engine/models.dart';
import '../engine/symptoms.dart';
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'glyphs.dart';
import 'widgets.dart';

/// Every symptom she has logged, searchable, most frequent first. Tapping one shows its
/// history: episodes, how strong, usual time and a cycle-to-cycle comparison.
Future<void> showSymptomHistory(BuildContext context) => showLaineSheet<void>(
      context,
      title: 'Symptom history',
      full: true,
      scroll: false,
      builder: (_) => const SymptomHistoryView(),
    );

class SymptomHistoryView extends ConsumerStatefulWidget {
  const SymptomHistoryView({super.key});

  @override
  ConsumerState<SymptomHistoryView> createState() => _SymptomHistoryViewState();
}

class _SymptomHistoryViewState extends ConsumerState<SymptomHistoryView> {
  final _q = TextEditingController();
  String? _open;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final snap = ref.watch(sessionProvider.select((s) => s.snapshot));
    final today = ref.watch(todayProvider);
    if (snap == null) return const SizedBox.shrink();
    if (_open != null) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) setState(() => _open = null);
        },
        child: _SymptomDetailView(
          summary: summarizeSymptom(_open!, snap.logs, snap.starts, today: today),
          onBack: () => setState(() => _open = null),
        ),
      );
    }
    final list = loggedSymptoms(snap.logs, query: _q.text);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
        child: TextField(
          enableIMEPersonalizedLearning: false,
          key: const ValueKey('history-search'),
          controller: _q,
          onChanged: (_) => setState(() {}),
          cursorOpacityAnimates: false,
          style: TextStyle(fontSize: 15, color: c.ink),
          decoration: InputDecoration(
            hintText: 'Find a symptom',
            hintStyle: TextStyle(color: c.mute),
            prefixIcon: Icon(Icons.search, color: c.mute),
            suffixIcon: _q.text.isEmpty
                ? null
                : IconButton(
                    key: const ValueKey('history-search-clear'),
                    tooltip: 'Clear search',
                    onPressed: () => setState(_q.clear),
                    icon: Icon(Icons.close, color: c.mute),
                  ),
            filled: true,
            fillColor: c.card,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(LaineRadius.panel), borderSide: BorderSide(color: c.inputBorder)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(LaineRadius.panel), borderSide: BorderSide(color: c.inputBorder)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(LaineRadius.panel), borderSide: BorderSide(color: c.roseSolid, width: 1.8)),
          ),
        ),
      ),
      Expanded(
        child: list.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(_q.text.isEmpty ? Icons.spa_outlined : Icons.search_off_outlined, size: 36, color: c.mute),
                    const SizedBox(height: 10),
                    Text(
                      _q.text.isEmpty ? 'Symptoms you log will appear here.' : 'No logged symptom matches that.',
                      key: const ValueKey('history-empty'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, color: c.mute),
                    ),
                  ]),
                ),
              )
            : ListView.separated(
                key: const ValueKey('history-list'),
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                itemCount: list.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: c.line),
                itemBuilder: (context, i) {
                  final (code, n) = list[i];
                  return Semantics(
                    button: true,
                    label: '${symptomLabel(code)}, logged $n ${n == 1 ? 'day' : 'days'}',
                    excludeSemantics: true,
                    onTap: () {
                      tapFeedback();
                      setState(() => _open = code);
                    },
                    child: PressScale(
                      scale: 0.99,
                      child: InkWell(
                        key: ValueKey('history-item-$code'),
                        onTap: () {
                          tapFeedback();
                          setState(() => _open = code);
                        },
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 56),
                          child: Row(children: [
                            CatalogIcon(iconForSymptom(code), size: 20, color: c.sageInk),
                            const SizedBox(width: 12),
                            Expanded(child: Text(symptomLabel(code), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.ink))),
                            Text('$n ${n == 1 ? 'day' : 'days'}',
                                style: TextStyle(fontSize: 14, color: c.mute, fontFeatures: const [FontFeature.tabularFigures()])),
                            Icon(Icons.chevron_right, color: c.mute),
                          ]),
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    ]);
  }
}

class _SymptomDetailView extends StatelessWidget {
  const _SymptomDetailView({required this.summary, required this.onBack});
  final SymptomSummary summary;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final s = summary;
    final rated = s.severity.fold<int>(0, (a, b) => a + b);
    final avg = s.avgEpisodeDays;
    final recent = s.episodes.reversed.take(6).toList();
    final body = TextStyle(fontSize: 15, height: 1.45, color: c.ink);
    final big = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    return ListView(
      key: ValueKey('history-detail-${s.code}'),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: LaineChip(key: const ValueKey('history-back'), label: '‹ All symptoms', on: false, onTap: onBack),
        ),
        const SizedBox(height: 12),
        Semantics(header: true, child: Text(s.label, style: TextStyle(fontFamily: LaineType.display, fontSize: 22, fontWeight: FontWeight.w700, color: c.ink))),
        if (symptomDescriptions[s.code] case final d?)
          Padding(padding: const EdgeInsets.only(top: 4), child: Text(d, style: TextStyle(fontSize: 14, color: c.mute))),
        const SizedBox(height: 14),
        LaineCard(
          tone: Tone.sage,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Logged on ${s.totalDays} ${s.totalDays == 1 ? 'day' : 'days'}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
            const SizedBox(height: 4),
            Text(s.comparison(), key: const ValueKey('history-compare'), style: body),
            if (avg != null) ...[
              const SizedBox(height: 4),
              Text('Usually lasts ${avg.toStringAsFixed(avg == avg.roundToDouble() ? 0 : 1)} ${avg == 1 ? 'day' : 'days'} at a time.', style: body),
            ],
            if (s.commonTime != null) ...[
              const SizedBox(height: 4),
              Text('Most often in the ${s.commonTime}.', style: body),
            ],
          ]),
        ),
        const SizedBox(height: 12),
        if (rated > 0)
          LaineCard(
            key: const ValueKey('history-severity'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('How strong', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
              const SizedBox(height: 8),
              for (final (i, l) in severityLabels.indexed)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: big
                      ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Row(children: [
                            Expanded(child: Text(l, style: TextStyle(fontSize: 14, color: c.ink))),
                            Text('${s.severity[i]}',
                                style: TextStyle(fontSize: 14, color: c.mute, fontFeatures: const [FontFeature.tabularFigures()])),
                          ]),
                          const SizedBox(height: 4),
                          Semantics(
                            label: '$l: ${s.severity[i]} of $rated days',
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: s.severity[i] / rated,
                                minHeight: 8,
                                backgroundColor: c.track,
                                color: i == 2 ? c.roseSolid : c.sage,
                              ),
                            ),
                          ),
                        ])
                      : Row(children: [
                          SizedBox(width: 82, child: Text(l, style: TextStyle(fontSize: 14, color: c.ink))),
                          Expanded(
                            child: Semantics(
                              label: '$l: ${s.severity[i]} of $rated days',
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: s.severity[i] / rated,
                                  minHeight: 8,
                                  backgroundColor: c.track,
                                  color: i == 2 ? c.roseSolid : c.sage,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 36,
                            child: Text('${s.severity[i]}',
                                textAlign: TextAlign.right,
                                style: TextStyle(fontSize: 14, color: c.mute, fontFeatures: const [FontFeature.tabularFigures()])),
                          ),
                        ]),
                ),
              Text('From the $rated ${rated == 1 ? 'day' : 'days'} you rated.', style: TextStyle(fontSize: 13, color: c.mute)),
            ]),
          ),
        if (rated > 0) const SizedBox(height: 12),
        if (recent.isNotEmpty)
          LaineCard(
            key: const ValueKey('history-episodes'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Recent episodes', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
              const SizedBox(height: 6),
              for (final e in recent)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: big
                      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(e.days == 1 ? fmtDay(e.start) : fmtRange(e.start, e.end),
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
                          Text(
                            [
                              '${e.days} ${e.days == 1 ? 'day' : 'days'}',
                              if (e.maxSeverity != null) severityLabels[e.maxSeverity! - 1],
                              if (e.ongoing) 'ongoing',
                            ].join(' · '),
                            style: TextStyle(fontSize: 14, color: c.mute),
                          ),
                        ])
                      : Row(children: [
                          Expanded(
                            child: Text(e.days == 1 ? fmtDay(e.start) : fmtRange(e.start, e.end),
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              [
                                '${e.days} ${e.days == 1 ? 'day' : 'days'}',
                                if (e.maxSeverity != null) severityLabels[e.maxSeverity! - 1],
                                if (e.ongoing) 'ongoing',
                              ].join(' · '),
                              textAlign: TextAlign.right,
                              style: TextStyle(fontSize: 14, color: c.mute),
                            ),
                          ),
                        ]),
                ),
            ]),
          ),
        const SizedBox(height: 12),
        Text('This shows what you logged. It is not a diagnosis. If a symptom is new, getting worse or worrying you, see a doctor.',
            style: TextStyle(fontSize: 13, height: 1.4, color: c.mute)),
      ],
    );
  }
}
