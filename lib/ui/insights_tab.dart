import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/catalog.dart';
import '../engine/copy.dart';
import '../engine/dates.dart';
import '../engine/models.dart';
import '../engine/predictor.dart';
import '../engine/rules.dart';
import '../engine/stats.dart' show sampleSd;
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'flo_wizard.dart';
import 'glyphs.dart';
import 'pattern_check_sheet.dart';
import 'report_sheet.dart';
import 'symptom_history.dart';
import 'widgets.dart';

const Map<String, Tone> _patternTone = {
  'period': Tone.rose,
  'follicular': Tone.sage,
  'ovulation': Tone.sage,
  'luteal': Tone.peach,
  'premenstrual': Tone.peach,
};

/// Period lengths in days: consecutive bleeding days from each start.
List<int> periodLengths(List<int> starts, bool Function(int) isBleeding) => [
      for (final s in starts)
        () {
          var n = 0;
          while (isBleeding(s + n)) {
            n++;
          }
          return n;
        }(),
    ].where((n) => n > 0).toList();

class InsightsTab extends ConsumerWidget {
  const InsightsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final m = ref.watch(todayModelProvider);
    if (m == null) return const SizedBox.shrink();
    final p = m.prediction;
    final s = m.snapshot;

    final children = <Widget>[];
    if (!p.live) {
      children.add(LaineCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Insights return when cycle tracking resumes, or once you have logged a period.',
              style: TextStyle(fontSize: 15, height: 1.45, color: c.ink)),
        ]),
      ));
    } else {
      final gaps = gapsFrom(s.starts).gaps;
      final skipped = p.skipped.map((g) => g.key).toSet();
      final lens = m.cycleLengths;
      final plens = periodLengths(s.starts, s.isBleeding);
      final avgP = plens.isEmpty ? null : (plens.reduce((a, b) => a + b) / plens.length).round();
      final inRange = lens.length >= 2 && lens.every((l) => l >= 24 && l <= 38);
      final pats = patterns(s.logs.values.toList(), s.starts, p.typical);
      final pm = m.pmdd;
      // Until two full cycles exist, one warm progress card replaces the separate empty boxes,
      // and the summary never shows population defaults as if they were personal history.
      final learning = lens.length < 2;
      final avgC = lens.isEmpty ? null : (lens.reduce((a, b) => a + b) / lens.length).round();

      children.addAll([
        LaineCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CardTitle('Cycle health summary',
                icon: Icons.insights_outlined, sub: 'From ${lens.length} ${lens.length == 1 ? 'cycle' : 'cycles'} on this phone'),
            LayoutBuilder(builder: (context, box) {
              final large = MediaQuery.textScalerOf(context).scale(1) >= 1.35 || box.maxWidth < 300;
              final m1 = _Metric(
                  key: const ValueKey('avg-cycle'), label: 'Avg cycle', value: avgC == null ? '—' : '${avgC}d', tone: Tone.rose);
              final m2 = _Metric(label: 'Avg period', value: avgP == null ? '—' : '${avgP}d', tone: Tone.rose);
              final m3 = _Metric(
                label: 'Regularity',
                tone: Tone.sage,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (inRange) ...[Icon(Icons.check, size: 18, color: c.sageInk), const SizedBox(width: 2)],
                  Flexible(
                    child: Text(inRange ? 'In range' : (lens.length < 2 ? 'Learning' : 'Varies'),
                        key: const ValueKey('regularity'),
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.ink)),
                  ),
                ]),
              );
              if (large) {
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  IntrinsicHeight(
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(child: m1),
                      const SizedBox(width: 8),
                      Expanded(child: m2),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  m3,
                ]);
              }
              return IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: m1),
                  const SizedBox(width: 8),
                  Expanded(child: m2),
                  const SizedBox(width: 8),
                  Expanded(child: m3),
                ]),
              );
            }),
            if (!learning) ...[
              const SizedBox(height: 10),
              Text(
                inRange
                    ? 'Every logged cycle sits within the usual 24–38 day adult range.'
                    : 'Some cycles fall outside 24–38 days. That is common, and the doctor report notes it if it keeps happening.',
                style: TextStyle(fontSize: 14, color: c.mute),
              ),
            ],
          ]),
        ),
        if (learning) _RhythmProgress(cycles: lens.length),
        if (!learning) LaineCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const CardTitle('Cycle history', icon: Icons.calendar_month_outlined, sub: 'Shaded zone: usual adult range, 24–38 days'),
            if (gaps.isEmpty)
              Text('Log two periods to see your first cycle.', style: TextStyle(fontSize: 15, color: c.mute))
            else
              _CycleBars(gaps: gaps.length > 8 ? gaps.sublist(gaps.length - 8) : gaps, skipped: skipped),
            if (skipped.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('The dashed bar looks like a missed log and is not counted yet.',
                    style: TextStyle(fontSize: 13, color: c.mute)),
              ),
          ]),
        ),
        if (!learning) _CycleCompare(lens: lens, plens: plens),
        if (!learning || pats.isNotEmpty)
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(
              header: true,
              child: Text('Patterns found on this phone', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.ink)),
            ),
            const SizedBox(height: 4),
            Text(
              'From ${s.logs.length} logged days across ${lens.length} cycles. A pattern shows what tends to happen together, not what causes it.',
              key: const ValueKey('patterns-evidence'),
              style: TextStyle(fontSize: 13, height: 1.4, color: c.mute),
            ),
          ]),
        if (pats.isEmpty && !learning)
          LaineCard(
            child: Row(children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: c.sageTint, shape: BoxShape.circle),
                child: Icon(Icons.spa_outlined, size: 19, color: c.sageInk),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text('Keep logging your symptoms. Patterns appear once Laine sees recurring rhythms across cycles.',
                    style: TextStyle(fontSize: 15, height: 1.4, color: c.mute)),
              ),
            ]),
          )
        else
          for (final (i, x) in pats.indexed) _PatternCard(pattern: x, index: i),
        if (!learning || pm.ready) _MoodDiary(pm: pm),
        if (s.mode == LifeMode.peri) const _PeriScore(),
      ]);
    }
    if (s.logs.values.any((l) => l.symptoms.isNotEmpty)) {
      children.add(LaineCard(
        key: const ValueKey('insights-history'),
        onTap: () => showSymptomHistory(context),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: c.roseTint, shape: BoxShape.circle),
            child: Icon(Icons.timeline, size: 19, color: c.inkFor(Tone.rose)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Symptom history', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
              const SizedBox(height: 2),
              Text('Every symptom you logged: how often, how strong, and this cycle vs your usual',
                  style: TextStyle(fontSize: 14, color: c.mute)),
            ]),
          ),
          Icon(Icons.chevron_right, color: c.mute),
        ]),
      ));
    }
    children.add(LaineCard(
      key: const ValueKey('insights-pattern-check'),
      tone: Tone.sage,
      onTap: () => showPatternCheck(context),
      child: Row(children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: c.card, shape: BoxShape.circle),
          child: Icon(Icons.fact_check_outlined, size: 19, color: c.inkFor(Tone.sage)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Check your symptom patterns', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
            const SizedBox(height: 2),
            Text('PMOS (PCOS), endometriosis, PMDD and heavy-bleeding checks, pre-filled from your logs',
                style: TextStyle(fontSize: 14, color: c.mute)),
          ]),
        ),
        Icon(Icons.chevron_right, color: c.mute),
      ]),
    ));
    children.add(_ReportLauncher(onTap: () => showReportSheet(context)));

    return ListView(
      key: const PageStorageKey('insights-scroll'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
      children: [
        for (final w in children) ...[w, const SizedBox(height: 12)],
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({super.key, required this.label, required this.tone, this.value, this.child});
  final String label;
  final Tone tone;
  final String? value;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Container(
      constraints: const BoxConstraints(minHeight: 76),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.tintFor(tone), borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
        Text(label, maxLines: 2, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.inkFor(tone))),
        const SizedBox(height: 4),
        child ??
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value ?? '',
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: c.ink,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  )),
            ),
      ]),
    );
  }
}

class _CycleBars extends StatelessWidget {
  const _CycleBars({required this.gaps, required this.skipped});
  final List<Gap> gaps;
  final Set<String> skipped;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final max = math.max(46, gaps.map((g) => g.len).reduce(math.max)).toDouble();
    final big = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    return Column(children: [
      for (final g in gaps)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Semantics(
            label: '${fmtDay(g.from)}: ${g.len} days${skipped.contains(g.key) ? ', looks like a missed log' : ''}',
            excludeSemantics: true,
            child: big
                ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(child: Text(fmtDay(g.from), style: TextStyle(fontSize: 13, color: c.mute))),
                      Text('${g.len}d${skipped.contains(g.key) ? '?' : ''}',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: skipped.contains(g.key) ? c.peachInk : c.ink,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          )),
                    ]),
                    const SizedBox(height: 4),
                    _bar(c, g, max),
                  ])
                : Row(children: [
                    SizedBox(
                        width: 60,
                        child: Text(fmtDay(g.from), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.mute))),
                    Expanded(child: _bar(c, g, max)),
                    SizedBox(
                      width: 48,
                      child: Text('${g.len}d${skipped.contains(g.key) ? '?' : ''}',
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: skipped.contains(g.key) ? c.peachInk : c.ink,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          )),
                    ),
                  ]),
          ),
        ),
    ]);
  }

  Widget _bar(LaineColors c, Gap g, double max) => LayoutBuilder(builder: (context, box) {
        final w = box.maxWidth;
        final skip = skipped.contains(g.key);
        return ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 24,
            child: Stack(children: [
              Positioned.fill(child: ColoredBox(color: c.track)),
              Positioned(
                left: 24 / max * w,
                width: 14 / max * w,
                top: 0,
                bottom: 0,
                child: ColoredBox(color: c.sage.withValues(alpha: c.isDusk ? 0.28 : 0.22)),
              ),
              Positioned(
                left: 0,
                top: 4,
                bottom: 4,
                width: math.max(10.0, (g.len / max * w).clamp(10.0, w)),
                child: skip
                    ? CustomPaint(painter: _DashedBar(c.peachInk))
                    : DecoratedBox(decoration: BoxDecoration(color: c.rose, borderRadius: BorderRadius.circular(999))),
              ),
            ]),
          ),
        );
      });
}

/// Dashed amber outline for a suspected skipped log.
class _DashedBar extends CustomPainter {
  const _DashedBar(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final r = RRect.fromRectAndRadius((Offset.zero & size).deflate(1), Radius.circular(size.height / 2));
    final path = Path()..addRRect(r);
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, math.min(d + 6, metric.length)), paint);
        d += 10;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBar oldDelegate) => oldDelegate.color != color;
}

/// Cycle to cycle: the latest cycle and period against her own usual, with how much her
/// cycles vary. Needs at least 3 cycles to say anything about variation.
class _CycleCompare extends StatelessWidget {
  const _CycleCompare({required this.lens, required this.plens});
  final List<int> lens;
  final List<int> plens;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final big = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    int avg(List<int> xs) => (xs.reduce((a, b) => a + b) / xs.length).round();
    String diff(int last, int usual) => last == usual ? 'same as usual' : '${(last - usual).abs()} d ${last > usual ? 'longer' : 'shorter'} than usual';
    final sd = lens.length >= 3 ? sampleSd(lens) : null;
    final rows = <(String, String, String)>[
      ('Last cycle', '${lens.last} d', lens.length >= 2 ? diff(lens.last, avg(lens.sublist(0, lens.length - 1))) : ''),
      if (plens.isNotEmpty) ('Last period', '${plens.last} d', plens.length >= 2 ? diff(plens.last, avg(plens.sublist(0, plens.length - 1))) : ''),
      if (sd != null) ('Variation', '± ${sd.toStringAsFixed(1)} d', sd <= 2 ? 'very steady' : sd <= 4 ? 'a little variation' : 'varies a lot'),
    ];
    return LaineCard(
      key: const ValueKey('cycle-compare'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CardTitle('Cycle to cycle', icon: Icons.compare_arrows),
        for (final (label, value, note) in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: big
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(label, style: TextStyle(fontSize: 14, color: c.mute))),
                      Text(value,
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700, color: c.ink, fontFeatures: const [FontFeature.tabularFigures()])),
                    ]),
                    if (note.isNotEmpty) Text(note, style: TextStyle(fontSize: 14, color: c.mute)),
                  ])
                : Row(children: [
                    SizedBox(width: 96, child: Text(label, style: TextStyle(fontSize: 14, color: c.mute))),
                    Text(value,
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700, color: c.ink, fontFeatures: const [FontFeature.tabularFigures()])),
                    const SizedBox(width: 8),
                    Expanded(child: Text(note, style: TextStyle(fontSize: 14, color: c.mute))),
                  ]),
          ),
        Text(
          sd == null ? 'Variation appears after 3 cycles.' : 'Based on ${lens.length} cycles you logged.',
          style: TextStyle(fontSize: 13, color: c.mute),
        ),
      ]),
    );
  }
}

class _PatternCard extends StatelessWidget {
  const _PatternCard({required this.pattern, required this.index});
  final SymptomPattern pattern;
  final int index;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final tone = _patternTone[pattern.phase] ?? Tone.sage;
    final e = explainPattern(pattern.symptom, pattern.phase, index);
    return LaineCard(
      key: ValueKey('pattern-${pattern.symptom}'),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(color: c.tintFor(tone), borderRadius: BorderRadius.circular(16)),
          child: Center(child: CatalogIcon(iconForSymptom(pattern.symptom), size: 24, color: c.inkFor(tone))),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(
              TextSpan(text: '${symptomLabel(pattern.symptom)} ', children: [
                TextSpan(text: e.lead, style: TextStyle(fontWeight: FontWeight.w600, color: c.mute)),
              ]),
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink),
            ),
            const SizedBox(height: 4),
            Text(e.why, style: TextStyle(fontSize: 15, height: 1.45, color: c.ink)),
            const SizedBox(height: 6),
            Text('${pattern.lift.toStringAsFixed(1)}× your usual rate · logged ${pattern.count} times',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.inkFor(tone))),
          ]),
        ),
      ]),
    );
  }
}

/// The single "Getting to know your rhythm" card shown until two full cycles are logged.
class _RhythmProgress extends StatelessWidget {
  const _RhythmProgress({required this.cycles});
  final int cycles;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return LaineCard(
      key: const ValueKey('rhythm-progress'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CardTitle('Getting to know your rhythm', icon: Icons.spa_outlined, sub: '$cycles of 2 cycles logged'),
        Semantics(
          label: '$cycles of 2 cycles logged',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: cycles / 2,
              minHeight: 8,
              backgroundColor: c.roseTint,
              valueColor: AlwaysStoppedAnimation(c.rose),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Your cycle history, patterns and mood comparison appear here after two full cycles. Keep logging, or bring your past periods with you.',
          style: TextStyle(fontSize: 15, height: 1.45, color: c.ink),
        ),
        const SizedBox(height: 12),
        PillButton(
          key: const ValueKey('insights-flo'),
          label: 'Coming from Flo? Import past periods',
          kind: PillKind.line,
          onPressed: () => showSwitchFromFlo(context),
        ),
      ]),
    );
  }
}

class _MoodDiary extends StatelessWidget {
  const _MoodDiary({required this.pm});
  final PmddSummary pm;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final more = math.max(1, 2 - pm.cycles);
    return LaineCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CardTitle('Mood before and after your period',
            icon: Icons.cloud_outlined,
            tone: Tone.peach,
            sub: 'Doctors often ask for a daily mood diary over 2 cycles before talking about PMDD'),
        if (!pm.ready)
          Text('Rate your mood daily for $more more ${more == 1 ? 'cycle' : 'cycles'} to see a comparison.',
              style: TextStyle(fontSize: 15, color: c.mute))
        else ...[
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(child: _MoodBar(label: 'Before period', value: pm.pre ?? 0, color: c.isDusk ? c.peach : c.peachInk)),
            const SizedBox(width: 16),
            Expanded(child: _MoodBar(label: 'After period', value: pm.fol ?? 0, color: c.sage)),
          ]),
          const SizedBox(height: 10),
          Center(child: Text('Average mood weight, 0 none to 4 very heavy', style: TextStyle(fontSize: 13, color: c.mute))),
          const SizedBox(height: 8),
          Text(
            pm.notable
                ? 'Your mood has felt noticeably heavier before your period across more than one cycle. That pattern is worth sharing with a doctor, and it is in your report.'
                : 'Your mood looks fairly steady across your cycle.',
            key: const ValueKey('pmdd-text'),
            style: TextStyle(fontSize: 15, height: 1.45, color: c.ink),
          ),
        ],
      ]),
    );
  }
}

class _MoodBar extends StatelessWidget {
  const _MoodBar({required this.label, required this.value, required this.color});
  final String label;
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final f = math.max(0.06, math.min(1.0, value / 4));
    return Semantics(
      label: '$label: ${value.toStringAsFixed(1)} of 4',
      excludeSemantics: true,
      child: Column(children: [
        Text(value.toStringAsFixed(1),
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: c.ink, fontFeatures: const [FontFeature.tabularFigures()])),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: Container(
            width: 48,
            height: 112,
            color: c.track,
            alignment: Alignment.bottomCenter,
            child: FractionallySizedBox(heightFactor: f, widthFactor: 1, child: ColoredBox(color: color)),
          ),
        ),
        const SizedBox(height: 6),
        Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: c.ink)),
      ]),
    );
  }
}

/// Compact summary card for Perimenopause score; opens a calm dedicated sheet so 50 chips
/// never bloat the Insights tab, and persists ratings in the encrypted vault.
class _PeriScore extends ConsumerWidget {
  const _PeriScore();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final ratings = ref.watch(sessionProvider.select((s) => s.periRatings));
    final score = periScore(ratings);
    final rated = ratings.values.where((v) => v > 0).length;
    return LaineCard(
      key: const ValueKey('peri-score-card'),
      onTap: () => _showPeriScoreSheet(context),
      child: Row(children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: c.peachTint, shape: BoxShape.circle),
          child: Icon(Icons.whatshot, size: 20, color: c.peachInk),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Perimenopause score: $score/40',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink, fontFeatures: const [FontFeature.tabularFigures()])),
            const SizedBox(height: 2),
            Text(
              rated == 0 ? 'Tap to rate 10 symptoms (0–4) · saved in your vault' : '$rated symptoms rated · tap to update',
              style: TextStyle(fontSize: 14, color: c.mute),
            ),
          ]),
        ),
        Icon(Icons.chevron_right, color: c.mute),
      ]),
    );
  }

  void _showPeriScoreSheet(BuildContext context) => showLaineSheet<void>(
        context,
        title: 'Perimenopause score',
        full: true,
        scroll: false,
        builder: (_) => const _PeriScoreSheet(),
      );
}

class _PeriScoreSheet extends ConsumerWidget {
  const _PeriScoreSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final ratings = ref.watch(sessionProvider.select((s) => s.periRatings));
    final notifier = ref.read(sessionProvider.notifier);
    return StickyActions(
      body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Score: ${periScore(ratings)}/40 · Last 30 days (0 none to 4 severe). Saved privately in your vault; a tracking score, not a diagnosis.',
            style: TextStyle(fontSize: 14, height: 1.45, color: c.mute)),
        const SizedBox(height: 16),
        for (final item in periItems) ...[
          Text(item, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var v = 0; v <= 4; v++)
              LaineChip(
                key: ValueKey('peri-$item-$v'),
                label: '$v',
                tone: Tone.peach,
                on: (ratings[item] ?? 0) == v,
                onTap: () => notifier.setPeriRating(item, v),
              ),
          ]),
          const SizedBox(height: 14),
        ],
      ]),
      actions: PillButton(label: 'Done', big: true, onPressed: () => Navigator.of(context).pop()),
    );
  }
}

class _ReportLauncher extends StatelessWidget {
  const _ReportLauncher({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Semantics(
      button: true,
      label: 'One-page OB-GYN report. Cycles, symptoms and questions to ask, ready to copy or save as PDF',
      excludeSemantics: true,
      onTap: onTap,
      child: LaineFocusable(
        borderRadius: BorderRadius.circular(24),
        onActivate: onTap,
        child: PressScale(
          scale: 0.985,
          child: GestureDetector(
            key: const ValueKey('report-launcher'),
            onTap: () {
              tapFeedback();
              onTap();
            },
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: c.roseSolid, borderRadius: BorderRadius.circular(24)),
              child: Row(children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(color: c.onRose.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(16)),
                  child: Icon(Icons.description_outlined, size: 24, color: c.onRose),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('One-page OB-GYN report', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.onRose)),
                    Text('Cycles, symptoms and questions to ask, ready to copy or save as PDF',
                        style: TextStyle(fontSize: 14, color: c.onRose)),
                  ]),
                ),
                Icon(Icons.chevron_right, size: 20, color: c.onRose),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
