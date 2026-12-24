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
import '../engine/track_record.dart';
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'ask_button.dart';
import 'flo_wizard.dart';
import 'glyphs.dart';
import 'pattern_check_sheet.dart';
import 'report_sheet.dart';
import 'sheets.dart' show LinkRow;
import 'symptom_history.dart';
import 'widgets.dart';
import 'yarn_face.dart';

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
          Text(
              p.steady
                  ? 'Cycle averages are off on ${p.method.phrase}, because bleeding on it does not follow a monthly cycle. Your symptom history and doctor report below keep working.'
                  : 'Insights return when cycle tracking resumes, or once you have logged a period.',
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
            CardTitle(cycleHeadline(lens),
                sub: 'From ${lens.length} ${lens.length == 1 ? 'cycle' : 'cycles'} on this phone'),
            LayoutBuilder(builder: (context, box) {
              final large = MediaQuery.textScalerOf(context).scale(1) >= 1.35 || box.maxWidth < 300;
              final m1 = _Metric(key: const ValueKey('avg-cycle'), label: 'Average cycle', value: avgC == null ? '—' : '$avgC', unit: avgC == null ? null : 'days');
              final m2 = _Metric(label: 'Average period', value: avgP == null ? '—' : '$avgP', unit: avgP == null ? null : 'days');
              final m3 = _Metric(
                label: 'Regularity',
                value: inRange ? 'In range' : (lens.length < 2 ? 'Learning' : 'Varies'),
                valueKey: const ValueKey('regularity'),
                small: true,
              );
              if (large) {
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final (i, m) in [m1, m2, m3].indexed) ...[if (i > 0) const SizedBox(height: 12), m],
                ]);
              }
              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final (i, m) in [m1, m2, m3].indexed) ...[if (i > 0) const SizedBox(width: 12), Expanded(child: m)],
              ]);
            }),
            if (!learning) ...[
              const SizedBox(height: 14),
              Divider(height: 1, thickness: 1, color: c.line),
              const SizedBox(height: 14),
              _CycleCompare(lens: lens, plens: plens),
            ],
            if (!learning && !inRange) ...[
              Text(
                'Some cycles fall outside 24–38 days. That is common, and the doctor report notes it if it keeps happening.',
                style: TextStyle(fontSize: 14, color: c.mute),
              ),
            ],
          ]),
        ),
        if (learning) _RhythmProgress(cycles: lens.length),
        if (!learning) LaineCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const CardTitle('Cycle history', sub: 'Each thread is one cycle. It starts with your period.'),
            if (gaps.isEmpty)
              Text('Log two periods to see your first cycle.', style: TextStyle(fontSize: 15, color: c.mute))
            else
              _CycleBars(gaps: gaps.length > 6 ? gaps.sublist(gaps.length - 6) : gaps, skipped: skipped, isBleeding: s.isBleeding),
            if (skipped.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('The dashed bar looks like a missed log and is not counted yet.',
                    style: TextStyle(fontSize: 13, color: c.mute)),
              ),
          ]),
        ),
        if (m.record.ready) _TrackRecordCard(record: m.record),
        if (!learning || pats.isNotEmpty)
          PageHeading(
            'What keeps coming back',
            sub: 'From ${s.logs.length} logged days across ${lens.length} cycles. A pattern shows what tends to happen together, not what causes it.',
            subKey: const ValueKey('patterns-evidence'),
          ),
        if (pats.isEmpty && !learning)
          LaineCard(
            child: Text('Keep logging your symptoms. Patterns appear once Laine sees recurring rhythms across cycles.',
                style: TextStyle(fontSize: 15, height: 1.4, color: c.mute)),
          )
        else if (pats.isNotEmpty)
          ListPanel(inset: 62, children: [for (final (i, x) in pats.indexed) _PatternRow(pattern: x, index: i)]),
        if (!learning || pm.ready) _MoodDiary(pm: pm),
        if (s.mode == LifeMode.peri) const _PeriScore(),
      ]);
    }
    children.addAll([
      const PageHeading('Look closer'),
      ListPanel(children: [
        if (s.logs.values.any((l) => l.symptoms.isNotEmpty))
          LinkRow(
            key: const ValueKey('insights-history'),
            icon: Icons.timeline,
            title: 'Symptom history',
            sub: 'How often, how strong, and this cycle against your usual',
            onTap: () => showSymptomHistory(context),
          ),
        LinkRow(
          key: const ValueKey('insights-pattern-check'),
          icon: Icons.fact_check_outlined,
          tone: Tone.sage,
          title: 'Check your symptom patterns',
          sub: 'PMOS (PCOS), endometriosis, PMDD and heavy bleeding, filled in from your logs',
          onTap: () => showPatternCheck(context),
        ),
        LinkRow(
          key: const ValueKey('report-launcher'),
          icon: Icons.description_outlined,
          tone: Tone.mauve,
          title: 'One-page OB-GYN report',
          sub: 'Cycles, symptoms and questions to ask. Copy it or save a PDF.',
          onTap: () => showReportSheet(context),
        ),
      ]),
    ]);

    return ListView(
      key: const PageStorageKey('insights-scroll'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, AskButton.clearance),
      children: [
        for (final w in children) ...[w, const SizedBox(height: 12)],
      ],
    );
  }
}

/// One number and what it is. No box of its own: the panel around it is enough.
class _Metric extends StatelessWidget {
  const _Metric({super.key, required this.label, required this.value, this.unit, this.valueKey, this.small = false});
  final String label, value;
  final String? unit;
  final Key? valueKey;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return MergeSemantics(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          height: MediaQuery.textScalerOf(context).scale(38),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.bottomLeft,
            child: Text.rich(
              TextSpan(text: value, children: [
                if (unit != null) TextSpan(text: ' $unit', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: 0, color: c.mute)),
              ]),
              key: valueKey,
              maxLines: 1,
              style: TextStyle(
                fontFamily: LaineType.display,
                fontSize: small ? 18 : 30,
                height: 1.2,
                fontWeight: FontWeight.w800,
                letterSpacing: small ? -0.2 : -0.8,
                color: c.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: TextStyle(fontSize: 13, color: c.mute)),
      ]),
    );
  }
}

/// The answer first, in words.
String cycleHeadline(List<int> lens) {
  if (lens.length < 3) return 'Your cycle so far';
  final sd = sampleSd(lens);
  return sd <= 2.5 ? 'Your cycles are steady' : (sd <= 5 ? 'Your cycles vary a little' : 'Your cycles vary a lot');
}

/// "1 day early", "on the day": how a period landed against the most likely date.
String landedWords(int off) => off == 0 ? 'on the day' : '${off.abs()} ${off.abs() == 1 ? 'day' : 'days'} ${off < 0 ? 'early' : 'late'}';

/// Laine's own marks. Each past cycle is predicted again with only what was logged before it, so
/// she can judge for herself how far to trust the next date.
class _TrackRecordCard extends StatelessWidget {
  const _TrackRecordCard({required this.record});
  final TrackRecord record;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final rows = record.rows;
    final big = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    final num = TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink);
    // One scale for every row, wide enough for the widest range and the furthest miss.
    final span = [
      for (final r in rows) ...[r.window.mid - r.window.lo, r.window.hi - r.window.mid, math.min(r.off.abs(), 14)],
    ].reduce(math.max) + 1;
    return LaineCard(
      key: const ValueKey('track-record'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CardTitle('How close Laine was', sub: 'Each past period, predicted from only what you had logged before it.'),
        Text.rich(
          TextSpan(text: '${record.close} of ${rows.length}', children: [
            TextSpan(
                text: '  within 2 days of the date',
                style: TextStyle(fontFamily: LaineType.family, fontSize: 15, fontWeight: FontWeight.w500, letterSpacing: 0, color: c.mute)),
          ]),
          key: const ValueKey('track-close'),
          style: TextStyle(fontFamily: LaineType.display, fontSize: 30, height: 1.2, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: c.ink),
        ),
        const SizedBox(height: 10),
        for (final r in rows)
          Semantics(
            container: true,
            label: '${fmtDay(r.actual)}: ${landedWords(r.off)}${r.inRange ? '' : ', outside the range'}. Predicted ${fmtRange(r.window.lo, r.window.hi)}.',
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: big
                  ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('${fmtDay(r.actual)}: ${landedWords(r.off)}', style: num),
                      SizedBox(height: 28, child: CustomPaint(painter: _LandedPainter(r, span, c))),
                    ])
                  : Row(children: [
                      SizedBox(width: 60, child: Text(fmtDay(r.actual), style: TextStyle(fontSize: 13, color: c.mute))),
                      Expanded(child: SizedBox(height: 28, child: CustomPaint(painter: _LandedPainter(r, span, c)))),
                      const SizedBox(width: 10),
                      SizedBox(width: 92, child: Text(landedWords(r.off), textAlign: TextAlign.right, style: num)),
                    ]),
            ),
          ),
        const SizedBox(height: 8),
        Text(
          'Band: the range Laine gave. Line: its most likely date. Yarn: when your period came. '
          '${record.inRange} of ${rows.length} landed inside the range.',
          style: TextStyle(fontSize: 13, height: 1.4, color: c.mute),
        ),
      ]),
    );
  }
}

class _LandedPainter extends CustomPainter {
  const _LandedPainter(this.row, this.span, this.colors);
  final PastPrediction row;
  final int span;
  final LaineColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    const r = 9.0;
    final y = size.height / 2, unit = (size.width / 2 - r - 2) / span;
    double x(int day) => size.width / 2 + (day - row.window.mid).clamp(-span, span) * unit;
    canvas.drawLine(
        Offset(r, y),
        Offset(size.width - r, y),
        Paint()
          ..color = colors.line
          ..strokeWidth = 2);
    canvas.drawLine(
        Offset(x(row.window.lo), y),
        Offset(x(row.window.hi), y),
        Paint()
          ..color = colors.thread
          ..strokeWidth = 11
          ..strokeCap = StrokeCap.round);
    canvas.drawLine(
        Offset(x(row.window.mid), y - 11),
        Offset(x(row.window.mid), y + 11),
        Paint()
          ..color = colors.ink
          ..strokeWidth = 2);
    final at = Offset(x(row.actual), y);
    canvas.drawCircle(at, r + 2, Paint()..color = colors.card);
    paintYarn(canvas, at, r);
  }

  @override
  bool shouldRepaint(_LandedPainter old) => old.row != row || old.span != span || old.colors != colors;
}

class _CycleBars extends StatelessWidget {
  const _CycleBars({required this.gaps, required this.skipped, required this.isBleeding});
  final List<Gap> gaps;
  final bool Function(int day) isBleeding;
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
        var bled = 0;
        while (bled < g.len && isBleeding(g.from + bled)) {
          bled++;
        }
        final barW = math.max(10.0, (g.len / max * w).clamp(10.0, w));
        // The whole thread, ending in its ball of yarn. A likely missed log stays a dashed outline.
        return SizedBox(
          height: 30,
          child: Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: barW,
              height: skip ? 16 : 30,
              child: CustomPaint(painter: skip ? _DashedBar(c.peachInk) : _ThreadPainter(period: bled / max * w, colors: c)),
            ),
          ),
        );
      });
}

class _ThreadPainter extends CustomPainter {
  const _ThreadPainter({required this.period, required this.colors});
  final double period;
  final LaineColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    const r = 12.0;
    final y = size.height / 2, end = math.max(r, size.width - r);
    void run(double a, double b, Color color) => canvas.drawLine(
        Offset(a, y),
        Offset(b, y),
        Paint()
          ..color = color
          ..strokeWidth = 11
          ..strokeCap = StrokeCap.round);
    run(5.5, end, colors.thread);
    if (period > 0) run(5.5, math.min(end, math.max(6, period - 5.5)), colors.roseSolid);
    canvas.drawCircle(Offset(end, y), r + 2.5, Paint()..color = colors.card);
    paintYarn(canvas, Offset(end, y), r);
  }

  @override
  bool shouldRepaint(_ThreadPainter old) => old.period != period || old.colors != colors;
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
    return Column(
      key: const ValueKey('cycle-compare'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
        if (sd == null) Text('Variation appears after 3 cycles.', style: TextStyle(fontSize: 13, color: c.mute)),
      ],
    );
  }
}

class _PatternRow extends StatelessWidget {
  const _PatternRow({required this.pattern, required this.index});
  final SymptomPattern pattern;
  final int index;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final tone = _patternTone[pattern.phase] ?? Tone.sage;
    final e = explainPattern(pattern.symptom, pattern.phase, index);
    return Padding(
      key: ValueKey('pattern-${pattern.symptom}'),
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (yarnLooks[pattern.symptom] case final look?)
          YarnFace(look, size: 48)
        else
          SizedBox(width: 48, height: 48, child: Center(child: CatalogIcon(iconForSymptom(pattern.symptom), size: 26, color: c.inkFor(tone)))),
        const SizedBox(width: 14),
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
        CardTitle('Getting to know your rhythm', sub: '$cycles of 2 cycles logged'),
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
            style: TextStyle(fontFamily: LaineType.display, fontSize: 22, fontWeight: FontWeight.w700, color: c.ink, fontFeatures: const [FontFeature.tabularFigures()])),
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
        Icon(Icons.whatshot, size: 22, color: c.peachInk),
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
