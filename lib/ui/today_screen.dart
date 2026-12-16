import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/copy.dart';
import '../engine/dates.dart';
import '../engine/models.dart';
import '../engine/predictor.dart';
import '../engine/rules.dart';
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'painters.dart';
import 'sheets.dart';
import 'widgets.dart';

const Map<LifeMode, String> _modePill = {
  LifeMode.pill: 'Pill mode',
  LifeMode.pregnant: 'Pregnancy',
  LifeMode.teen: 'First periods',
  LifeMode.postpartum: 'After birth',
  LifeMode.peri: 'Perimenopause',
  LifeMode.ttc: 'Trying to conceive',
};

const MethodChannel _dialer = MethodChannel('com.laine.app/dial');

/// Opens the phone's dialer with the number filled in. Needs no permission and no network.
Future<void> dial(String number) async {
  try {
    await _dialer.invokeMethod<void>('dial', number.replaceAll(' ', ''));
  } on PlatformException {
    // No dialer on this device; the number stays visible on screen.
  } on MissingPluginException {
    // Not on Android (tests, desktop).
  }
}

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(todayModelProvider);
    final int todayDayNum = ref.watch(todayProvider);
    final int? selected = ref.watch(sessionProvider.select((s) => s.selected));
    final int sel = selected ?? todayDayNum;
    final c = context.laine;
    ref.listen(sessionProvider.select((s) => s.toastSeq), (_, _) {
      final msg = ref.read(sessionProvider).toast;
      if (msg == null) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(milliseconds: 2400)));
    });
    if (model == null) return Scaffold(backgroundColor: c.bg);

    final s = model.snapshot;
    final today = model.today;
    final pill = _modePill[s.mode];
    final week = s.lmpDay != null ? pregnancyWeek(s.lmpDay!, sel) : null;

    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _Header(sel: sel, today: today),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 32 + MediaQuery.viewPaddingOf(context).bottom),
                children: [
                  if (pill != null)
                    Center(
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(color: c.roseTint, borderRadius: BorderRadius.circular(999)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.layers_outlined, size: 15, color: c.roseInk),
                          const SizedBox(width: 6),
                          Text(pill, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.roseInk)),
                        ]),
                      ),
                    ),
                  _WeekStrip(model: model, sel: sel),
                  const SizedBox(height: 8),
                  _Hero(model: model, sel: sel),
                  const SizedBox(height: 8),
                  ..._alerts(context, ref, model),
                  if (s.mode == LifeMode.pregnant && week != null) ..._pregnancyCards(context, week),
                  if (s.mode == LifeMode.postpartum) _warnings(context, postpartumWarnings),
                  _BodyToday(model: model, sel: sel, week: week),
                  const SizedBox(height: 16),
                  Text(
                    disclaimer(s.mode),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: c.mute),
                  ),
                ].expand((w) => [w, const SizedBox(height: 12)]).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _alerts(BuildContext context, WidgetRef ref, TodayModel m) {
    final p = m.prediction;
    final out = <Widget>[];
    final crisis = m.flags.where((f) => f.isCrisis).firstOrNull;
    if (crisis != null) out.add(const CrisisCard());
    final gap = p.skipped.firstOrNull;
    if (gap != null) {
      out.add(LaineCard(
        tone: Tone.peach,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CardTitle('Did you have a period around ${fmtRange(gap.from + 20, gap.to - 20)}?',
              icon: Icons.calendar_today_outlined, tone: Tone.peach),
          Text(
            'There is a ${gap.len}-day gap in your log. We left it out of your average so your predictions stay accurate.',
            style: const TextStyle(fontSize: 15, height: 1.45),
          ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            PillButton(
              label: 'Yes, add it',
              onPressed: () => ref.read(sessionProvider.notifier).addMissedStart(gap.from + gap.base.round()),
            ),
            PillButton(
              label: 'No, it was a long cycle',
              kind: PillKind.line,
              onPressed: () => ref.read(sessionProvider.notifier).confirmGap(gap.key),
            ),
          ]),
        ]),
      ));
    }
    if (p.beyondText != null) {
      out.add(LaineCard(
        tone: Tone.peach,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const CardTitle("Your period hasn't started yet", icon: Icons.calendar_today_outlined, tone: Tone.peach),
          Text(p.beyondText!, style: const TextStyle(fontSize: 15, height: 1.45)),
        ]),
      ));
    }
    for (final f in m.flags.where((f) => !f.isCrisis)) {
      out.add(_FlagCard(flag: f));
    }
    return out;
  }

  List<Widget> _pregnancyCards(BuildContext context, int week) {
    final c = context.laine;
    final stage = pregnancyStageFor(week);
    return [
      LaineCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CardTitle('This stage', icon: Icons.child_friendly_outlined, tone: Tone.mauve, sub: stage.title),
          for (final n in stage.notes) _Bullet(n),
        ]),
      ),
      if (kickCounterUnlocked(week))
        const _KickCounter()
      else
        LaineCard(
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: c.mauveTint, shape: BoxShape.circle),
              child: Icon(Icons.lock_outline, size: 19, color: c.mauveInk),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Kick counter · Unlocks around Week 28',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
                Text(
                  'Most people start to feel movements between weeks 16 and 25. Counting a daily pattern becomes useful later in pregnancy.',
                  style: TextStyle(fontSize: 13.5, color: c.mute),
                ),
              ]),
            ),
          ]),
        ),
      _warnings(context, pregnancyWarnings(week)),
    ];
  }

  Widget _warnings(BuildContext context, List<String> items) => LaineCard(
        tone: Tone.rose,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const CardTitle('Get care quickly if you notice', icon: Icons.error_outline),
          for (final n in items) _Bullet(n),
        ]),
      );
}

class _Bullet extends StatelessWidget {
  const _Bullet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 1, right: 8), child: Text('•', style: TextStyle(fontSize: 15))),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 15, height: 1.4))),
        ]),
      );
}

// ---------------------------------------------------------------------------
// Header: identity (left) · title (center) · lock and ⋯ More (right)
// ---------------------------------------------------------------------------

class _Header extends ConsumerWidget {
  const _Header({required this.sel, required this.today});
  final int sel;
  final int today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final title = sel == today ? 'Today · ${fmtDay(today)}' : '${weekdayShort(sel)} · ${fmtDay(sel)}';
    return Container(
      decoration: BoxDecoration(color: c.bg, border: Border(bottom: BorderSide(color: c.line))),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Semantics(
              button: true,
              label: 'More options',
              excludeSemantics: true,
              child: GestureDetector(
                onTap: () => showMoreSheet(context),
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: Center(
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(color: c.roseTint, shape: BoxShape.circle),
                      alignment: Alignment.center,
                      child: LaineMark(color: c.rose, size: 24),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Semantics(
          header: true,
          child: Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
        ),
        Expanded(
          child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            RoundIconButton(
              icon: Icons.lock_outline,
              label: 'Hide and lock the app',
              onPressed: () => ref.read(sessionProvider.notifier).lock(),
            ),
            RoundIconButton(icon: Icons.more_horiz, label: 'More options', onPressed: () => showMoreSheet(context)),
          ]),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// Week strip
// ---------------------------------------------------------------------------

class _WeekStrip extends ConsumerWidget {
  const _WeekStrip({required this.model, required this.sel});
  final TodayModel model;
  final int sel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final s = model.snapshot;
    final p = model.prediction;
    final monday = mondayOf(sel);
    final sex = s.showIntimacy ? s.intimacy.map((x) => x.day).toSet() : <int>{};
    final sym = s.logs.values.where((l) => l.symptoms.isNotEmpty || (l.moodWeight ?? 0) >= 1).map((l) => l.day).toSet();
    final showFertile = s.mode != LifeMode.teen;
    final fertile = showFertile ? p.fertile : null;
    final ovPeak = p.ovulation?.hi;
    void select(int d) => ref.read(sessionProvider.notifier).select(d);

    return Row(children: [
      SizedBox(
        width: 32,
        child: RoundIconButton(icon: Icons.chevron_left, label: 'Previous week', onPressed: () => select(sel - 7), color: c.mute),
      ),
      Expanded(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            for (var i = 0; i < 7; i++)
              _DayCell(
                day: monday + i,
                selected: monday + i == sel,
                isToday: monday + i == model.today,
                logged: s.isBleeding(monday + i),
                predicted: p.next != null &&
                    p.next!.contains(monday + i) &&
                    monday + i >= model.today &&
                    !s.isBleeding(monday + i),
                fertile: fertile?.contains(monday + i) ?? false,
                peak: monday + i == ovPeak,
                intimacy: sex.contains(monday + i),
                symptoms: sym.contains(monday + i),
                onTap: () => select(monday + i),
              ),
          ],
        ),
      ),
      SizedBox(
        width: 32,
        child: RoundIconButton(icon: Icons.chevron_right, label: 'Next week', onPressed: () => select(sel + 7), color: c.mute),
      ),
    ]);
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.selected,
    required this.isToday,
    required this.logged,
    required this.predicted,
    required this.fertile,
    required this.peak,
    required this.intimacy,
    required this.symptoms,
    required this.onTap,
  });

  final int day;
  final bool selected, isToday, logged, predicted, fertile, peak, intimacy, symptoms;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final label = '${weekdayShort(day)} ${fmtDay(day)}'
        '${logged ? ', period logged' : predicted ? ', period predicted' : fertile ? ', likely fertile' : ''}'
        '${intimacy ? ', intimacy logged' : ''}';
    final numColor = logged ? (selected ? c.roseInk : c.onRose) : predicted ? c.roseInk : (selected ? c.onRose : c.ink);
    Widget number = Text(
      '${dayOfMonth(day)}',
      style: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: numColor,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    number = Container(
      width: 32,
      height: 32,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: logged ? (selected ? c.onRose : c.roseSolid) : predicted ? c.roseTint : null,
      ),
      child: number,
    );
    if (predicted) {
      number = CustomPaint(foregroundPainter: _DashedRing(c.rose), child: number);
    }
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: context.motion(200),
          width: 44,
          constraints: const BoxConstraints(minHeight: 84),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: selected ? c.roseSolid : const Color(0x00FFFFFF),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
              weekdayShort(day).substring(0, 2),
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: selected ? c.onRose : (isToday ? c.roseInk : c.mute),
              ),
            ),
            const SizedBox(height: 4),
            number,
            const SizedBox(height: 4),
            SizedBox(
              height: 8,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (fertile)
                  Container(
                    width: peak ? 12 : 8,
                    height: 3,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(
                        color: selected ? c.onRose : c.sage, borderRadius: BorderRadius.circular(2)),
                  ),
                if (intimacy) _dot(selected ? c.onRose : c.mauve),
                if (symptoms && !fertile) _dot(selected ? c.onRose : c.peach),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _dot(Color color) => Container(
        width: 4,
        height: 4,
        margin: const EdgeInsets.symmetric(horizontal: 1),
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
}

class _DashedRing extends CustomPainter {
  const _DashedRing(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final rect = Offset.zero & size;
    const dashes = 12;
    const sweep = 2 * math.pi / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(rect.deflate(0.75), i * sweep, sweep * 0.55, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedRing oldDelegate) => oldDelegate.color != color;
}

// ---------------------------------------------------------------------------
// Hero
// ---------------------------------------------------------------------------

class _Hero extends ConsumerWidget {
  const _Hero({required this.model, required this.sel});
  final TodayModel model;
  final int sel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final s = model.snapshot;
    final p = model.prediction;
    final h = heroFor(mode: s.mode, p: p, day: sel, starts: s.starts, isBleeding: s.isBleeding, lmpDay: s.lmpDay);
    final showArc = p.live;
    final headStyle = TextStyle(fontSize: 32, height: 1.06, fontWeight: FontWeight.w800, letterSpacing: -0.96, color: c.ink);
    final eyebrow = Text(h.eyebrow,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.inkFor(h.tone)));
    final head = Text.rich(
      TextSpan(text: h.head, children: [
        if (h.headSuffix != null)
          TextSpan(text: h.headSuffix, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: c.mute)),
      ]),
      textAlign: TextAlign.center,
      style: headStyle,
    );

    void onCta() {
      switch (h.cta) {
        case HeroCta.logPeriod:
        case HeroCta.logBleed:
          ref.read(sessionProvider.notifier).logPeriod();
        case HeroCta.editPeriod:
        case HeroCta.logSymptoms:
          showDaySheet(context, sel > model.today ? model.today : sel);
      }
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.4),
          radius: 0.85,
          colors: [c.tintFor(h.tone), c.bg],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 20),
        child: Column(children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: showArc
                  ? AspectRatio(
                      aspectRatio: 320 / 172,
                      child: Stack(children: [
                        Positioned.fill(child: _arc(c, p, h.tone)),
                        Positioned(
                          left: 24,
                          right: 24,
                          bottom: 0,
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            eyebrow,
                            const SizedBox(height: 4),
                            head,
                          ]),
                        ),
                      ]),
                    )
                  : Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Column(children: [
                        if (h.pregnancyWeek != null) _PregnancyBar(week: h.pregnancyWeek!),
                        eyebrow,
                        const SizedBox(height: 4),
                        head,
                      ]),
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Text(h.sub, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: c.mute)),
          if (p.pill)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Fertile-window forecasts are off while you use hormonal birth control.',
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: c.mute)),
            ),
          if (showArc) ...[
            const SizedBox(height: 8),
            _TrustPill(label: trustLabel(p, model.cycleLengths.length), onTap: () => showWhySheet(context)),
          ],
          const SizedBox(height: 16),
          PillButton(label: h.ctaLabel, big: true, onPressed: onCta),
        ]),
      ),
    );
  }

  Widget _arc(LaineColors c, Prediction p, Tone tone) {
    final snap = model.snapshot;
    final anchor = p.anchor!;
    final next = p.next!;
    final len = [next.hi - anchor + 1, (p.cycleDay ?? 1) + 1, 21].reduce(math.max);
    final logged = snap.logs.values.where((l) => l.day >= anchor && l.bleeding).length;
    final bleedLen = math.max(1, logged == 0 ? 5 : logged);
    final segs = <ArcSegment>[
      if (snap.mode != LifeMode.teen && p.fertile != null)
        ArcSegment(p.fertile!.lo - anchor + 1, p.fertile!.hi - anchor + 1, c.sage),
      ArcSegment(next.lo - anchor + 1, next.hi - anchor + 1, c.rose.withValues(alpha: 0.35)),
      ArcSegment(1, bleedLen, c.rose, roundCap: true),
    ];
    return CustomPaint(
      painter: HeroArcPainter(
        length: len,
        segments: segs,
        markerFraction: (sel - anchor + 0.5) / len,
        track: c.track,
        markerStroke: c.markFor(tone),
      ),
    );
  }
}

class _PregnancyBar extends StatelessWidget {
  const _PregnancyBar({required this.week});
  final int week;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final w = math.max(0, math.min(40, week));
    const trims = [('1st', 0, 13), ('2nd', 13, 27), ('3rd', 27, 40)];
    return Semantics(
      label: 'Week $w of 40',
      child: Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(children: [
          Row(children: [
            for (final (i, t) in trims.indexed) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                flex: t.$3 - t.$2,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: SizedBox(
                    height: 8,
                    child: Stack(children: [
                      Positioned.fill(child: ColoredBox(color: c.track)),
                      FractionallySizedBox(
                        widthFactor: math.max(0.0, math.min(1.0, (w - t.$2) / (t.$3 - t.$2))),
                        child: ColoredBox(color: c.roseSolid),
                      ),
                    ]),
                  ),
                ),
              ),
            ],
          ]),
          const SizedBox(height: 6),
          Row(children: [
            for (final (i, t) in trims.indexed) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                flex: t.$3 - t.$2,
                child: Text(
                  '${t.$1} trimester',
                  textAlign: i == 0 ? TextAlign.left : (i == 2 ? TextAlign.right : TextAlign.center),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: week <= t.$3 && week > t.$2 ? FontWeight.w700 : FontWeight.w500,
                    color: week <= t.$3 && week > t.$2 ? c.roseInk : c.mute,
                  ),
                ),
              ),
            ],
          ]),
        ]),
      ),
    );
  }
}

class _TrustPill extends StatelessWidget {
  const _TrustPill({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Semantics(
      button: true,
      label: '$label. Why this window?',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: c.line)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.shield_outlined, size: 15, color: c.sageInk),
            const SizedBox(width: 8),
            Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.ink)),
              Text('Why this window?', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: c.roseInk)),
            ]),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right, size: 16, color: c.mute),
          ]),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Alerts
// ---------------------------------------------------------------------------

/// Crisis support. Always the first card on Today when shown.
class CrisisCard extends StatelessWidget {
  const CrisisCard({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Semantics(
      liveRegion: true,
      child: LaineCard(
        tone: Tone.rose,
        ring: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const CardTitle(Crisis.title, icon: Icons.support_outlined),
          const Text(Crisis.body, style: TextStyle(fontSize: 15, height: 1.45)),
          const SizedBox(height: 12),
          for (final line in Crisis.lines) ...[
            Text(line.name, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final n in line.numbers)
                PillButton(label: 'Call $n', semanticsLabel: 'Call $n', onPressed: () => dial(n)),
            ]),
            const SizedBox(height: 12),
          ],
        ]),
      ),
    );
  }
}

class _FlagCard extends StatelessWidget {
  const _FlagCard({required this.flag});
  final Flag flag;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final tone = flag.level == FlagLevel.doctor ? Tone.rose : (flag.id == 'ec' ? Tone.mauve : Tone.sage);
    final icon = flag.id == 'ec'
        ? Icons.shield_outlined
        : flag.level == FlagLevel.doctor
            ? Icons.description_outlined
            : Icons.info_outline;
    final hours = flag.hoursLeft;
    return LaineCard(
      tone: tone,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CardTitle(flag.title, icon: icon, tone: tone),
        Text(flag.body, style: const TextStyle(fontSize: 15, height: 1.45)),
        if (hours != null && hours > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'About ${hours.round()} hours remain in the 5-day window. No rush to panic, just a reason to call today.',
              style: TextStyle(fontSize: 13, color: c.mute),
            ),
          ),
        if (flag.report)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Added to your doctor report.', style: TextStyle(fontSize: 13, color: c.mute)),
          ),
      ]),
    );
  }
}

class _KickCounter extends StatefulWidget {
  const _KickCounter();

  @override
  State<_KickCounter> createState() => _KickCounterState();
}

class _KickCounterState extends State<_KickCounter> {
  int _kicks = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return LaineCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CardTitle('Kick counter',
            icon: Icons.favorite_border,
            tone: Tone.mauve,
            sub: "A calm way to notice your baby's usual pattern, from about week 28"),
        Semantics(
          liveRegion: true,
          child: Text.rich(TextSpan(
            text: '$_kicks',
            style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: c.ink),
            children: [
              TextSpan(text: '  movements', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: c.mute)),
            ],
          )),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          PillButton(label: 'I felt a movement', icon: Icons.add, onPressed: () => setState(() => _kicks++)),
          PillButton(label: 'Reset', kind: PillKind.line, onPressed: () => setState(() => _kicks = 0)),
        ]),
        const SizedBox(height: 8),
        Text(
          'If you notice fewer movements than usual, contact your midwife or hospital the same day.',
          style: TextStyle(fontSize: 13, color: c.mute),
        ),
      ]),
    );
  }
}

class _BodyToday extends StatelessWidget {
  const _BodyToday({required this.model, required this.sel, required this.week});
  final TodayModel model;
  final int sel;
  final int? week;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final s = model.snapshot;
    final p = model.prediction;
    final u = p.live && !p.pill ? uiPhase(day: sel, starts: s.starts, isBleeding: s.isBleeding, p: p) : null;
    final tone = p.pill || p.needsData
        ? Tone.rose
        : p.paused
            ? Tone.mauve
            : phaseTone[u?.phase] ?? Tone.rose;
    return LaineCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(color: c.tintFor(tone), shape: BoxShape.circle),
            child: Icon(Icons.eco_outlined, size: 17, color: c.inkFor(tone)),
          ),
          const SizedBox(width: 8),
          Text(bodyCardTitle(s.mode), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.ink)),
        ]),
        const SizedBox(height: 8),
        Text(
          bodyToday(mode: s.mode, needsData: p.needsData, phase: u?.phase, bleedDay: u?.bleedDay, week: week),
          style: TextStyle(fontSize: 15, height: 1.5, color: c.ink),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: c.sageTint, borderRadius: BorderRadius.circular(999)),
          child: Text('Cycle science · Offline',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.sageInk)),
        ),
      ]),
    );
  }
}
