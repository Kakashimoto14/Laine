import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/copy.dart';
import '../engine/dates.dart';
import '../engine/models.dart';
import '../engine/predictor.dart';
import '../engine/rules.dart' show pregnancyWeek;
import '../engine/stats.dart';
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'ask_sheet.dart';
import 'report_sheet.dart';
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
    final showCallout = !p.pill && m.snapshot.mode != LifeMode.teen;
    final signalText = switch (p.signal) {
      'bbt' => 'Your temperature rise confirmed ovulation, which tightened both windows.',
      'lh' => 'A positive LH test narrowed your fertile window.',
      'mucus' => 'Egg-white discharge narrowed your fertile window.',
      _ => noSignalCallout,
    };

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
                child: Text(signalText, style: TextStyle(fontSize: 15, height: 1.45, color: c.ink))),
          ]),
        ),
      ],
      const SizedBox(height: 12),
      LaineCard(
        key: const ValueKey('why-changes'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const CardTitle('Why the estimate moves', icon: Icons.sync_alt),
          for (final line in whyEstimateMoves(m.snapshot.mode, cycles: lens.length))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Padding(padding: EdgeInsets.only(right: 8), child: Text('•', style: TextStyle(fontSize: 15))),
                Expanded(child: Text(line, style: const TextStyle(fontSize: 15, height: 1.45))),
              ]),
            ),
        ]),
      ),
      if (!p.pill && m.snapshot.mode != LifeMode.teen) ...[
        const SizedBox(height: 12),
        LaineCard(
          key: const ValueKey('why-not-contraception'),
          tone: Tone.peach,
          child: Text('Fertile-window and ovulation estimates are not birth control. Ovulation can happen earlier or later than predicted.',
              style: TextStyle(fontSize: 15, height: 1.45, fontWeight: FontWeight.w600, color: c.ink)),
        ),
      ],
      const SizedBox(height: 12),
      Text(
        'Laine uses a Bayesian model of your cycle lengths that learns from your own history, starting from a '
        'population average. It runs only on this phone. Confidence is High when the window is 5 days or less, '
        'Medium up to 9 days, otherwise Low.',
        style: TextStyle(fontSize: 13, height: 1.45, color: c.mute),
      ),
      const SizedBox(height: 12),
      LaineCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const CardTitle('Medical basis', icon: Icons.menu_book_outlined, tone: Tone.sage),
          for (final (title, note) in _basis)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
                Text(note, style: TextStyle(fontSize: 14, color: c.mute)),
              ]),
            ),
          Text('Laine is not a method of birth control and does not diagnose.',
              style: TextStyle(fontSize: 13, color: c.mute)),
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
        const SizedBox(height: 2),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Flexible(child: Text(fmtDay(a), style: TextStyle(fontSize: 13, color: c.mute))),
          const SizedBox(width: 8),
          Flexible(child: Text(fmtDay(b), textAlign: TextAlign.right, style: TextStyle(fontSize: 13, color: c.mute))),
        ]),
        const SizedBox(height: 4),
        Text(
          '8 in 10 chance inside the window',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.roseInk),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// ⋯ More
// ---------------------------------------------------------------------------

Future<void> showMoreSheet(BuildContext context) =>
    showLaineSheet<void>(context, title: 'More', builder: (_) => const _MoreView());

class _MoreView extends ConsumerWidget {
  const _MoreView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final session = ref.watch(sessionProvider);
    final notifier = ref.read(sessionProvider.notifier);
    final pregnant = session.snapshot?.mode == LifeMode.pregnant;
    final lmp = session.snapshot?.lmpDay;
    final today = ref.watch(todayProvider);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionLabel('Theme'),
      ThemeChoice(dusk: session.dusk, onChanged: notifier.setDusk),
      const SizedBox(height: 20),
      SectionLabel('Quick links'),
      LinkRow(
        icon: Icons.description_outlined,
        title: 'One-page OB-GYN report',
        sub: 'Copy or save a clean summary for your doctor',
        onTap: () {
          Navigator.of(context).pop();
          showReportSheet(context);
        },
      ),
      LinkRow(
        icon: Icons.chat_bubble_outline,
        tone: Tone.sage,
        title: 'Ask Laine offline',
        sub: 'Built-in library, no internet needed',
        onTap: () {
          Navigator.of(context).pop();
          showAskSheet(context);
        },
      ),
      if (pregnant && lmp != null)
        LinkRow(
          icon: Icons.checklist,
          tone: Tone.mauve,
          title: 'Prenatal checklist',
          sub: 'Visits, tests and this week',
          onTap: () {
            Navigator.of(context).pop();
            showPrenatalSheet(context, pregnancyWeek(lmp, today));
          },
        ),
      if (kDebugMode) ...[
        const SizedBox(height: 20),
        SectionLabel('Sample history (debug only)'),
        Text('Replaces cycle data in this space with six steady sample cycles, to see predictions in action.',
            style: TextStyle(fontSize: 13, color: c.mute)),
        const SizedBox(height: 8),
        LinkRow(
          icon: Icons.insights_outlined,
          tone: Tone.peach,
          title: 'Load sample history',
          sub: 'Six cycles from 27 to 31 days',
          onTap: () {
            notifier.loadSampleHistory();
            Navigator.of(context).pop();
          },
        ),
      ],
      const SizedBox(height: 12),
      LinkRow(
        icon: Icons.lock_outline,
        title: 'Lock now',
        sub: 'Hide everything until you enter your PIN',
        onTap: () {
          Navigator.of(context).pop();
          notifier.lock();
        },
      ),
    ]);
  }
}

/// Asks before erasing everything. Returns true when confirmed.
Future<bool?> confirmDeleteEverything(BuildContext context) => showLaineSheet<bool>(
      context,
      title: 'Delete everything?',
      builder: (ctx) {
        final c = ctx.laine;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            'This permanently erases all entries and encryption keys stored on this phone. It cannot be undone.',
            style: TextStyle(fontSize: 15, height: 1.45, color: c.ink),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: PillButton(
              key: const ValueKey('confirm-delete'),
              label: 'Delete everything',
              onPressed: () => Navigator.of(ctx).pop(true),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: PillButton(label: 'Keep my data', kind: PillKind.line, onPressed: () => Navigator.of(ctx).pop(false)),
          ),
        ]);
      },
    );

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: context.laine.ink)),
      );
}

/// Dawn / Dusk switch.
class ThemeChoice extends StatelessWidget {
  const ThemeChoice({super.key, required this.dusk, required this.onChanged});
  final bool dusk;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: _Choice(label: 'Dawn', icon: Icons.wb_sunny_outlined, on: !dusk, onTap: () => onChanged(false))),
        const SizedBox(width: 8),
        Expanded(child: _Choice(label: 'Dusk', icon: Icons.nightlight_outlined, on: dusk, onTap: () => onChanged(true))),
      ]);
}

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
      onTap: onTap,
      child: LaineFocusable(
        borderRadius: BorderRadius.circular(16),
        onActivate: onTap,
        child: PressScale(
          child: GestureDetector(
            key: ValueKey('theme-$label'),
            behavior: HitTestBehavior.opaque,
            onTap: () {
              tapFeedback();
              onTap();
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: on ? c.roseTint : c.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: on ? c.rose : c.line),
              ),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 18, color: on ? c.roseInk : c.ink),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: on ? c.roseInk : c.ink),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// A row with a tinted icon, title, subtitle and chevron (56 px minimum height).
class LinkRow extends StatelessWidget {
  const LinkRow({
    super.key,
    required this.icon,
    required this.title,
    required this.sub,
    required this.onTap,
    this.tone = Tone.rose,
    this.danger = false,
  });
  final IconData icon;
  final String title;
  final String sub;
  final VoidCallback onTap;
  final Tone tone;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Semantics(
      button: true,
      label: '$title. $sub',
      excludeSemantics: true,
      onTap: onTap,
      child: LaineFocusable(
        borderRadius: BorderRadius.circular(14),
        onActivate: onTap,
        child: PressScale(
          scale: 0.985,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              tapFeedback();
              onTap();
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: c.tintFor(tone), shape: BoxShape.circle),
                    child: Icon(icon, size: 20, color: c.inkFor(tone)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(title,
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: danger ? c.roseInk : c.ink)),
                      Text(sub, style: TextStyle(fontSize: 13, color: c.mute)),
                    ]),
                  ),
                  Icon(Icons.chevron_right, size: 18, color: c.mute),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Prenatal checklist
// ---------------------------------------------------------------------------

const List<(String, List<String>)> prenatalChecklist = [
  ('First trimester', [
    'First prenatal visit and blood tests',
    'Start or continue folic acid as advised',
    'Dating ultrasound',
    'Ask about vaccines recommended in pregnancy',
  ]),
  ('Second trimester', [
    'Anomaly (detailed) ultrasound, around weeks 18–22',
    'Glucose screening test if advised',
    'Regular blood pressure and weight checks',
  ]),
  ('Third trimester', [
    'Notice your baby’s usual movement pattern from about week 28',
    'Plan where you will give birth and how to get there',
    'Pack a hospital bag',
    'Learn the signs of labor',
  ]),
];

Future<void> showPrenatalSheet(BuildContext context, int week) =>
    showLaineSheet<void>(context, title: 'Prenatal checklist', full: true, builder: (_) => _PrenatalView(week: week));

class _PrenatalView extends ConsumerStatefulWidget {
  const _PrenatalView({required this.week});
  final int week;

  @override
  ConsumerState<_PrenatalView> createState() => _PrenatalViewState();
}

class _PrenatalViewState extends ConsumerState<_PrenatalView> {
  final Set<String> _localDone = {};

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final snap = ref.watch(sessionProvider.select((s) => s.snapshot));
    final done = snap?.prenatalChecks ?? _localDone;
    final w = widget.week;
    final current = w <= 13 ? 0 : (w <= 27 ? 1 : 2);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('You are in week $w. A general checklist; your OB-GYN or midwife may plan things differently.',
          style: TextStyle(fontSize: 14, color: c.mute)),
      const SizedBox(height: 12),
      for (final (i, (title, items)) in prenatalChecklist.indexed) ...[
        LaineCard(
          tone: i == current ? Tone.mauve : null,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Semantics(header: true, child: Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink))),
            const SizedBox(height: 4),
            for (final it in items)
              () {
                final checked = done.contains(it);
                void toggle() {
                  tapFeedback();
                  if (snap != null) {
                    ref.read(sessionProvider.notifier).togglePrenatalCheck(it, !checked);
                  } else {
                    setState(() {
                      if (!_localDone.remove(it)) _localDone.add(it);
                    });
                  }
                }

                return Semantics(
                  checked: checked,
                  button: true,
                  label: it,
                  excludeSemantics: true,
                  onTap: toggle,
                  child: LaineFocusable(
                    borderRadius: BorderRadius.circular(12),
                    onActivate: toggle,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: toggle,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(children: [
                            Icon(checked ? Icons.check_box : Icons.check_box_outline_blank, size: 24, color: c.mauveInk),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                it,
                                style: TextStyle(
                                  fontSize: 15,
                                  color: checked ? c.mute : c.ink,
                                  decoration: checked ? TextDecoration.lineThrough : null,
                                  decorationColor: c.mute,
                                ),
                              ),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  ),
                );
              }(),
          ]),
        ),
        const SizedBox(height: 12),
      ],
      Text(disclaimer(LifeMode.pregnant), style: TextStyle(fontSize: 13, color: c.mute)),
    ]);
  }
}
