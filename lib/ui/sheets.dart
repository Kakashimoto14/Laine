import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/copy.dart';
import '../engine/dates.dart';
import '../engine/models.dart';
import '../engine/predictor.dart';
import '../engine/stats.dart';
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'widgets.dart';

// ---------------------------------------------------------------------------
// "How Laine calculated this"
// ---------------------------------------------------------------------------

Future<void> showWhySheet(BuildContext context) =>
    showLaineSheet<void>(context, title: 'How Laine calculated this', builder: (_) => const _WhyView());

class _WhyView extends ConsumerWidget {
  const _WhyView();

  static const _basis = [
    ('ACOG Committee Opinion 651 (2015)', 'The menstrual cycle is a vital sign; normal teen ranges.'),
    ('FIGO AUB System 1 (2018)', 'Adult cycles are usually 24 to 38 days.'),
    ('Bull et al., npj Digital Medicine (2019)', '600,000+ cycles: few are exactly 28 days, and ovulation day varies.'),
    ('Johnson et al., Human Reproduction Open (2020)', 'Ovulation day can vary by 10 days for the same cycle length.'),
    ('Li et al. (2022) and Duttweiler et al., SkipTrack (2025)', 'Models that account for missed logs, which Laine uses.'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(todayModelProvider);
    if (m == null || !m.prediction.live) return const SizedBox.shrink();
    final c = context.laine;
    final p = m.prediction;
    final next = p.next!;
    final lens = m.cycleLengths;
    final mean = lens.isEmpty ? p.typical.toDouble() : lens.reduce((a, b) => a + b) / lens.length;
    final skipped = p.skipped.map((g) => g.key).toSet();
    final gaps = gapsFrom(m.snapshot.starts).gaps;
    final shown = gaps.length > 8 ? gaps.sublist(gaps.length - 8) : gaps;
    final showCallout = p.signal == null && !p.pill && m.snapshot.mode != LifeMode.teen;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      LaineCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p.pill ? 'Next withdrawal bleed' : 'Next period',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.roseInk)),
          Text('Around ${fmtDay(next.mid)}',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.5, color: c.ink)),
          Text('80% window ${fmtRange(next.lo, next.hi)} · ${p.confidence.label} confidence',
              style: TextStyle(fontSize: 14, color: c.mute)),
          const SizedBox(height: 16),
          _RangeBar(lo: next.lo, hi: next.hi, mid: next.mid),
        ]),
      ),
      const SizedBox(height: 12),
      if (!p.pill) ...[
        LaineCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CardTitle('Your cycles',
                icon: Icons.insights_outlined, sub: lens.isEmpty ? 'No full cycles yet' : 'Each pill is one logged cycle'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final g in shown)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: skipped.contains(g.key) ? null : c.roseTint,
                    borderRadius: BorderRadius.circular(999),
                    border: skipped.contains(g.key) ? Border.all(color: c.peach, width: 1.5) : null,
                  ),
                  child: Text(
                    '${g.len}d${skipped.contains(g.key) ? ' (not counted)' : ''}',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: skipped.contains(g.key) ? c.peachInk : c.roseInk,
                    ),
                  ),
                ),
            ]),
            if (lens.isNotEmpty) ...[
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                    child: _Stat(
                        label: 'Your average',
                        value: '${mean.round()}d',
                        extra: ' ± ${sampleSd(lens).toStringAsFixed(1)}d')),
                const SizedBox(width: 12),
                Expanded(child: _Stat(label: 'Cycles used', value: '${lens.length}')),
              ]),
            ],
          ]),
        ),
        const SizedBox(height: 12),
      ],
      LaineCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const CardTitle('How the window was set', icon: Icons.info_outline),
          for (final r in p.reasons)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(padding: EdgeInsets.only(right: 8), child: Text('•', style: TextStyle(fontSize: 15))),
                Expanded(child: Text(calcReason(r), style: const TextStyle(fontSize: 15, height: 1.45))),
              ]),
            ),
        ]),
      ),
      if (showCallout) ...[
        const SizedBox(height: 12),
        LaineCard(
          tone: Tone.sage,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.thermostat_outlined, size: 20, color: c.sageInk),
            const SizedBox(width: 10),
            Expanded(
                child: Text(noSignalCallout, style: TextStyle(fontSize: 14.5, height: 1.45, color: c.ink))),
          ]),
        ),
      ],
      const SizedBox(height: 12),
      LaineCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const CardTitle('Medical basis', icon: Icons.menu_book_outlined, tone: Tone.sage),
          for (final (title, note) in _basis)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
                Text(note, style: TextStyle(fontSize: 13.5, color: c.mute)),
              ]),
            ),
          Text('Laine is not a method of birth control and does not diagnose.',
              style: TextStyle(fontSize: 12.5, color: c.mute)),
        ]),
      ),
    ]);
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, this.extra});
  final String label;
  final String value;
  final String? extra;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(fontSize: 13, color: c.mute)),
        Text.rich(TextSpan(
          text: value,
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: c.ink),
          children: [
            if (extra != null)
              TextSpan(text: extra, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.mute)),
          ],
        )),
      ]),
    );
  }
}

/// The 80% window on a short timeline, 3 days of context either side.
class _RangeBar extends StatelessWidget {
  const _RangeBar({required this.lo, required this.hi, required this.mid});
  final int lo, hi, mid;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final a = lo - 3, b = hi + 3;
    final span = (b - a).toDouble();
    return Semantics(
      label: '8 in 10 chance it starts between ${fmtRange(lo, hi)}',
      child: Column(children: [
        SizedBox(
          height: 40,
          child: LayoutBuilder(builder: (context, box) {
            double x(num d) => (d - a) / span * box.maxWidth;
            return Stack(children: [
              Positioned(
                left: 0,
                right: 0,
                top: 16,
                height: 8,
                child: DecoratedBox(
                    decoration: BoxDecoration(color: c.track, borderRadius: BorderRadius.circular(999))),
              ),
              Positioned(
                left: x(lo),
                width: x(hi + 1) - x(lo),
                top: 10,
                height: 20,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.roseTint,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: c.rose),
                  ),
                ),
              ),
              Positioned(
                left: x(mid + 0.5) - 1.5,
                width: 3,
                top: 4,
                height: 32,
                child: DecoratedBox(
                    decoration: BoxDecoration(color: c.roseSolid, borderRadius: BorderRadius.circular(2))),
              ),
            ]);
          }),
        ),
        Row(children: [
          Text(fmtDay(a), style: TextStyle(fontSize: 12.5, color: c.mute)),
          Expanded(
            child: Text('8 in 10 chance inside the window',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.roseInk)),
          ),
          Text(fmtDay(b), style: TextStyle(fontSize: 12.5, color: c.mute)),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// ⋯ More
// ---------------------------------------------------------------------------

Future<void> showMoreSheet(BuildContext context) =>
    showLaineSheet<void>(context, title: 'More', builder: (_) => const _MoreView());

const List<(LifeMode, String, String)> _stages = [
  (LifeMode.cycling, 'Tracking my cycle', 'Periods, symptoms and fertile days'),
  (LifeMode.teen, 'First periods', 'Wider ranges, no late alerts'),
  (LifeMode.pill, 'On the pill', 'Withdrawal bleeds, no fertile window'),
  (LifeMode.ttc, 'Trying to conceive', 'Fertile window first'),
  (LifeMode.pregnant, 'Pregnant', 'Week by week, forecasting paused'),
  (LifeMode.postpartum, 'After birth', 'Recovery, predictions paused'),
  (LifeMode.peri, 'Perimenopause', 'Changing cycles, no late alerts'),
];

class _MoreView extends ConsumerWidget {
  const _MoreView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final session = ref.watch(sessionProvider);
    final notifier = ref.read(sessionProvider.notifier);
    final mode = session.snapshot?.mode ?? LifeMode.cycling;

    Widget sectionLabel(String t) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(t, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      sectionLabel('Theme'),
      Row(children: [
        Expanded(
            child: _Choice(
                label: 'Dawn', icon: Icons.wb_sunny_outlined, on: !session.dusk, onTap: () => notifier.setDusk(false))),
        const SizedBox(width: 8),
        Expanded(
            child: _Choice(
                label: 'Dusk', icon: Icons.nightlight_outlined, on: session.dusk, onTap: () => notifier.setDusk(true))),
      ]),
      const SizedBox(height: 20),
      sectionLabel('Life stage'),
      for (final (m, title, sub) in _stages)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _Row(
            title: title,
            sub: sub,
            on: m == mode,
            onTap: () {
              notifier.setLifeStage(m);
              Navigator.of(context).pop();
            },
          ),
        ),
      const SizedBox(height: 12),
      sectionLabel('Sample history'),
      Text('Replaces cycle data in this space with six steady sample cycles, to see predictions in action.',
          style: TextStyle(fontSize: 13, color: c.mute)),
      const SizedBox(height: 8),
      _Row(
        title: 'Load sample history',
        sub: 'Six cycles from 27 to 31 days',
        onTap: () {
          notifier.loadSampleHistory();
          Navigator.of(context).pop();
        },
      ),
      const SizedBox(height: 20),
      LaineCard(
        tone: Tone.sage,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.lock_outline, size: 20, color: c.sageInk),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Everything stays on this phone in an encrypted vault. Laine has no internet permission, no account, no ads and no analytics. It locks whenever you leave the app.',
              style: TextStyle(fontSize: 14, height: 1.45, color: c.ink),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 16),
      _Row(
        title: 'Lock now',
        sub: 'Hide everything until you enter your PIN',
        onTap: () {
          Navigator.of(context).pop();
          notifier.lock();
        },
      ),
      const SizedBox(height: 8),
      _Row(
        title: 'Delete everything',
        sub: 'Erases both vaults, your PINs and keys',
        danger: true,
        onTap: () async {
          final nav = Navigator.of(context);
          final ok = await _confirmDelete(context);
          if (ok == true) {
            nav.pop();
            await notifier.deleteEverything();
          }
        },
      ),
    ]);
  }
}

Future<bool?> _confirmDelete(BuildContext context) => showLaineSheet<bool>(
      context,
      title: 'Delete everything?',
      builder: (ctx) {
        final c = ctx.laine;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            'This permanently erases every entry on this phone, including any decoy space, and removes your PINs and encryption keys. It cannot be undone.',
            style: TextStyle(fontSize: 15, height: 1.45, color: c.ink),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: PillButton(label: 'Delete everything', onPressed: () => Navigator.of(ctx).pop(true)),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: PillButton(label: 'Keep my data', kind: PillKind.line, onPressed: () => Navigator.of(ctx).pop(false)),
          ),
        ]);
      },
    );

class _Choice extends StatelessWidget {
  const _Choice({required this.label, required this.icon, required this.on, required this.onTap});
  final String label;
  final IconData icon;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 48,
          decoration: BoxDecoration(
            color: on ? c.roseTint : c.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: on ? c.rose : c.line),
          ),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 18, color: on ? c.roseInk : c.ink),
            const SizedBox(width: 8),
            Text(label,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: on ? c.roseInk : c.ink)),
          ]),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.title, required this.sub, required this.onTap, this.on = false, this.danger = false});
  final String title;
  final String sub;
  final VoidCallback onTap;
  final bool on;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Semantics(
      button: true,
      selected: on,
      label: '$title. $sub',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: on ? c.roseTint : c.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: on ? c.rose : c.line),
          ),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: danger ? c.roseInk : c.ink)),
                Text(sub, style: TextStyle(fontSize: 13, color: c.mute)),
              ]),
            ),
            if (on) Icon(Icons.check, size: 20, color: c.roseInk),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Day sheet: bleeding for one day
// ---------------------------------------------------------------------------

Future<void> showDaySheet(BuildContext context, int day) =>
    showLaineSheet<void>(context, title: 'Bleeding on ${fmtDay(day)}', builder: (_) => _DayView(day: day));

class _DayView extends ConsumerWidget {
  const _DayView({required this.day});
  final int day;

  static const _labels = {
    FlowLevel.none: 'None',
    FlowLevel.spotting: 'Spotting',
    FlowLevel.light: 'Light',
    FlowLevel.medium: 'Medium',
    FlowLevel.heavy: 'Heavy',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final snap = ref.watch(sessionProvider.select((s) => s.snapshot));
    final current = snap?.logs[day]?.flow ?? FlowLevel.none;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final f in FlowLevel.values)
          _FlowChip(
            label: _labels[f]!,
            on: f == current,
            onTap: () {
              ref.read(sessionProvider.notifier).setFlow(day, f);
              Navigator.of(context).pop();
            },
          ),
      ]),
      const SizedBox(height: 14),
      Text(
        'Spotting is logged but does not start a new cycle. Predictions update as soon as you save.',
        style: TextStyle(fontSize: 13.5, color: c.mute),
      ),
    ]);
  }
}

class _FlowChip extends StatelessWidget {
  const _FlowChip({required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 64),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? c.roseSolid : c.card,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: on ? c.roseSolid : c.line),
          ),
          child: Text(label,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: on ? c.onRose : c.ink)),
        ),
      ),
    );
  }
}
