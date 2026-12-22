import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/catalog.dart';
import '../engine/copy.dart';
import '../engine/dates.dart';
import '../engine/models.dart';
import '../engine/predictor.dart';
import '../engine/rules.dart';
import '../engine/stories.dart';
import '../engine/visuals.dart';
import '../state/session.dart';
import '../state/ui_state.dart';
import '../theme/laine_theme.dart';
import 'ask_sheet.dart';
import 'check_in_sheet.dart';
import 'companion.dart';
import 'glyphs.dart';
import 'logger_sheet.dart';
import 'native.dart';
import 'painters.dart';
import 'pregnancy_tools.dart';
import 'partner_screens.dart' show PartnerTodayCard;
import 'sheets.dart';
import 'stories_view.dart';
import 'update_card.dart';
import 'visualizers.dart';
import 'visuals/anatomical_scrubber.dart';
import 'widgets.dart';

/// The Today tab: week strip, hero, alerts (crisis help first), body card, life-stage cards,
/// "My daily insights" and the footer disclaimer.
class TodayTab extends ConsumerWidget {
  const TodayTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final model = ref.watch(todayModelProvider);
    final int todayDayNum = ref.watch(todayProvider);
    final int? selected = ref.watch(sessionProvider.select((s) => s.selected));
    final int sel = selected ?? todayDayNum;
    final c = context.laine;
    if (model == null) return const SizedBox.shrink();

    final s = model.snapshot;
    final p = model.prediction;
    final week = s.mode == LifeMode.pregnant && s.lmpDay != null ? pregnancyWeek(s.lmpDay!, todayDayNum) : null;

    final children = <Widget>[
      if (sel != todayDayNum)
        Center(
          child: ActionChip(
            key: const ValueKey('back-to-today'),
            avatar: Icon(Icons.today_outlined, size: 16, color: c.roseInk),
            label: Text('Back to Today', style: TextStyle(fontWeight: FontWeight.w700, color: c.roseInk)),
            backgroundColor: c.roseTint,
            side: BorderSide.none,
            shape: const StadiumBorder(),
            onPressed: () => ref.read(sessionProvider.notifier).select(todayDayNum),
          ),
        ),
      if (p.live) _WeekStrip(model: model, sel: sel),
      _Hero(model: model, sel: sel),
      ..._alerts(context, ref, model, sel),
      const PartnerTodayCard(),
      const UpdateCard(),
      if (s.mode != LifeMode.pregnant && s.lossSupportOn(todayDayNum)) const LossSupportCard(),
      if (!s.lossRecovery(todayDayNum)) _BodyToday(model: model, sel: sel, week: week),
      if (s.mode == LifeMode.pregnant && week != null) ..._pregnancyCards(context, week),
      if (s.mode == LifeMode.pregnant && week != null) PregnancyToolsCard(week: week),
      if (s.mode == LifeMode.postpartum) _warnings(context, postpartumWarnings),
      _DailyInsights(model: model, week: week),
      Text(
        disclaimer(s.mode),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13, color: c.mute),
      ),
    ];
    return ListView(
      key: const PageStorageKey('today-scroll'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
      children: [
        for (final w in children) ...[w, const SizedBox(height: 12)],
      ],
    );
  }

  /// Alerts for the selected date only (never today's banners while viewing another day).
  List<Widget> _alerts(BuildContext context, WidgetRef ref, TodayModel m, int sel) {
    final p = m.prediction;
    final out = <Widget>[];
    final recovering = m.snapshot.lossRecovery(m.today);
    final flags = [
      for (final f in flagsOn(m, sel > m.today ? m.today : sel))
        if (!recovering || f.isCrisis) f,
    ];
    final onToday = sel == m.today;
    final crisis = flags.where((f) => f.isCrisis).firstOrNull;
    if (crisis != null) out.add(const CrisisCard());
    final gap = onToday && !recovering ? p.skipped.firstOrNull : null;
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
    if (onToday && !recovering && p.beyondText != null && !isLongGap(p.cycleDay, p.typical)) {
      out.add(LaineCard(
        tone: Tone.peach,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const CardTitle("Your period hasn't started yet", icon: Icons.calendar_today_outlined, tone: Tone.peach),
          Text(p.beyondText!, style: const TextStyle(fontSize: 15, height: 1.45)),
        ]),
      ));
    }
    for (final f in flags.where((f) => !f.isCrisis)) {
      out.add(_FlagCard(flag: f));
    }
    return out;
  }

  List<Widget> _pregnancyCards(BuildContext context, int week) {
    final c = context.laine;
    final stage = pregnancyStageFor(week);
    final baby = fetalWeek(week.clamp(4, 40));
    return [
      if (week >= 4)
        LaineCard(
          key: const ValueKey('baby-card'),
          tone: Tone.mauve,
          onTap: () => showBabyVisualizer(context, week: week),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Week ${baby.week} · Size of ${baby.article} ${baby.fruit}',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.ink)),
                const SizedBox(height: 2),
                Text('${baby.lengthLabel} · ${baby.weightLabel}', style: TextStyle(fontSize: 14, color: c.mute)),
                const SizedBox(height: 6),
                Text('Watch baby grow ›', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.mauveInk)),
              ]),
            ),
            SizedBox(
              width: 84,
              height: 84,
              child: ExcludeSemantics(child: CustomPaint(painter: BabyVisualPainter(week: week.toDouble(), colors: c))),
            ),
          ]),
        ),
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
                  style: TextStyle(fontSize: 14, color: c.mute),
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
// Week strip
// ---------------------------------------------------------------------------

class _WeekStrip extends ConsumerWidget {
  const _WeekStrip({required this.model, required this.sel});
  final TodayModel model;
  final int sel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = model.snapshot;
    final p = model.prediction;
    final monday = mondayOf(sel);
    final sex = s.showIntimacy ? s.intimacy.map((x) => x.day).toSet() : <int>{};
    final sym = s.logs.values.where((l) => l.symptoms.isNotEmpty || (l.moodWeight ?? 0) >= 1).map((l) => l.day).toSet();
    final showFertile = s.mode != LifeMode.teen;
    final fertile = showFertile ? p.fertile : null;
    final ovPeak = p.ovulation?.hi;
    void select(int d) => ref.read(sessionProvider.notifier).select(d);

    // Chevrons are fixed 36 × 48 targets; the 7 days share the remaining width equally,
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        if (v > 240) {
          tapFeedback();
          select(sel - 7);
        } else if (v < -240) {
          tapFeedback();
          select(sel + 7);
        }
      },
      child: Row(children: [
        _Chevron(key: const ValueKey('week-prev'), icon: Icons.chevron_left, label: 'Previous week', onTap: () => select(sel - 7)),
        for (var i = 0; i < 7; i++)
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 44),
                child: _DayCell(
                  key: ValueKey('week-day-$i'),
                  day: monday + i,
                  selected: monday + i == sel,
                  isToday: monday + i == model.today,
                  logged: s.isBleeding(monday + i),
                  predicted: p.next != null && p.next!.contains(monday + i) && monday + i >= model.today && !s.isBleeding(monday + i),
                  fertile: !s.isBleeding(monday + i) && (fertile?.contains(monday + i) ?? false),
                  peak: monday + i == ovPeak,
                  intimacy: sex.contains(monday + i),
                  symptoms: sym.contains(monday + i),
                  onTap: () => select(monday + i),
                ),
              ),
            ),
          ),
        _Chevron(key: const ValueKey('week-next'), icon: Icons.chevron_right, label: 'Next week', onTap: () => select(sel + 7)),
      ]),
    );
  }
}

class _Chevron extends StatelessWidget {
  const _Chevron({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: LaineFocusable(
          onActivate: onTap,
          child: PressScale(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                tapFeedback();
                onTap();
              },
              child: SizedBox(width: 40, height: 48, child: Icon(icon, size: 22, color: context.laine.mute)),
            ),
          ),
        ),
      );
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    super.key,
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
    final numColor = logged
        ? (selected ? c.roseInk : c.onRose)
        : predicted
            ? (selected ? c.onRose : c.predictedInk)
            : (selected ? c.onRose : c.ink);
    Widget number = Text(
      '${dayOfMonth(day)}',
      maxLines: 1,
      softWrap: false,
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
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: logged
            ? (selected ? c.onRose : c.roseSolid)
            : predicted
                ? (selected ? c.onRose.withValues(alpha: 0.18) : c.predictedFill)
                : null,
      ),
      // Large system text must shrink the date to fit the circle, never cut "15" down to "1".
      child: FittedBox(fit: BoxFit.scaleDown, child: number),
    );
    if (predicted) {
      number = CustomPaint(foregroundPainter: DashedCirclePainter(selected ? c.onRose : c.rose, strokeWidth: 1.5), child: number);
    }
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: LaineFocusable(
        onActivate: onTap,
        child: PressScale(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              tapFeedback();
              onTap();
            },
            child: AnimatedContainer(
              duration: context.motion(200),
              width: double.infinity,
              constraints: const BoxConstraints(minHeight: 84),
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: selected ? c.roseSolid : c.roseSolid.withValues(alpha: 0),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                // Two letters in a 40 dp column: capped at 130% so all seven stay the same size, on one
                // line, with space between them. The full date is spoken and shown in the title.
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: Text(
                    weekdayShort(day).substring(0, 2),
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: selected ? c.onRose : (isToday ? c.roseInk : c.mute),
                    ),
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
    final h = heroFor(
        mode: s.mode,
        p: p,
        day: sel,
        starts: s.starts,
        isBleeding: s.isBleeding,
        lmpDay: s.lmpDay,
        lossDay: s.lossRecovery(model.today) ? s.lossDay : null);
    final showArc = p.live;
    final headStyle = TextStyle(fontSize: 32, height: 1.06, fontWeight: FontWeight.w800, letterSpacing: -0.96, color: c.ink);
    final eyebrow = Text(h.eyebrow,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.inkFor(h.tone)));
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
          showLogger(context, day: sel > model.today ? model.today : sel, focus: LogCategory.flow);
        case HeroCta.logSymptoms:
          showLogger(context, day: sel > model.today ? model.today : sel);
      }
    }

    // The phase glow is an ellipse that fades to fully transparent inside the hero's bounds,
    // so no rectangular edge ever shows against the canvas.
    return CustomPaint(
      painter: HeroGlowPainter(c.tintFor(h.tone)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 8, 0, 20),
        child: Column(children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340),
              child: showArc
                  ? AspectRatio(
                      // Arc grid 320 × 172 (center 160,160, radius 140) plus room below the
                      // baseline, so the text never touches the arc tips or the day marker.
                      aspectRatio: 320 / 200,
                      child: LayoutBuilder(builder: (context, box) {
                        final k = box.maxWidth / 320;
                        return Stack(children: [
                          Positioned(
                            key: const ValueKey('hero-arc'),
                            left: 0,
                            top: 0,
                            width: box.maxWidth,
                            height: 172 * k,
                            child: _arc(c, p, h.tone),
                          ),
                          // Width = arc diameter (280) − 64; top corners stay inside the marker's path.
                          Positioned(
                            key: const ValueKey('hero-text'),
                            left: 52 * k,
                            top: 100 * k,
                            width: 216 * k,
                            height: 96 * k,
                            child: Column(children: [
                              SizedBox(height: 22 * k, child: FittedBox(fit: BoxFit.scaleDown, child: eyebrow)),
                              SizedBox(height: 4 * k),
                              Expanded(child: FittedBox(fit: BoxFit.scaleDown, child: head)),
                            ]),
                          ),
                        ]);
                      }),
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
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: c.mute)),
            ),
          if (showArc && !p.pill && p.next != null && sel <= p.next!.hi) ...[
            const SizedBox(height: 12),
            _RangeStrip(lo: p.next!.lo, mid: p.next!.mid, hi: p.next!.hi, today: sel),
          ],
          if (showArc) ...[
            const SizedBox(height: 8),
            _TrustPill(label: trustLabel(p, model.cycleLengths.length), onTap: () => showWhySheet(context)),
          ],
          const SizedBox(height: 16),
          PillButton(label: h.ctaLabel, big: true, onPressed: onCta),
          _LoggedToday(model: model, day: sel > model.today ? model.today : sel),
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
      ArcSegment(next.lo - anchor + 1, next.hi - anchor + 1, c.rose.withValues(alpha: c.isDusk ? 0.5 : 0.42)),
      // Only the first day logged: show the likely rest of the period as a soft band, so a
      // lone one-day stub under the marker does not read as a strange pin shape (device, v0.7.1).
      if (logged == 1) ArcSegment(2, 5, c.rose.withValues(alpha: c.isDusk ? 0.55 : 0.45)),
      ArcSegment(1, bleedLen, c.rose, roundCap: true),
    ];
    return CustomPaint(
      painter: HeroArcPainter(
        length: len,
        segments: segs,
        markerFraction: (sel - anchor + 0.5) / len,
        track: c.isDusk ? c.inputBorder.withValues(alpha: 0.48) : c.inputBorder.withValues(alpha: 0.28),
        markerStroke: c.markFor(tone),
        markerFill: c.card,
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
                    fontSize: 13,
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

/// Makes the prediction's uncertainty visible: a soft band from the earliest to the latest
/// likely start, with the most likely day marked. Words carry the same meaning for screen readers.
class _RangeStrip extends StatelessWidget {
  const _RangeStrip({required this.lo, required this.mid, required this.hi, required this.today});
  final int lo, mid, hi, today;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final span = math.max(1, hi - lo);
    final f = ((mid - lo) / span).clamp(0.0, 1.0);
    final label = TextStyle(fontSize: 13, color: c.mute);
    final strong = TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.roseInk);
    return Semantics(
      key: const ValueKey('hero-range'),
      label: 'Period likely between ${fmtDay(lo)} and ${fmtDay(hi)}. Most likely ${fmtDay(mid)}.',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 300),
        child: Column(children: [
          LayoutBuilder(builder: (context, box) {
            final w = box.maxWidth;
            return SizedBox(
              height: 14,
              child: Stack(clipBehavior: Clip.none, children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 4,
                  height: 6,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(999),
                      gradient: LinearGradient(colors: [c.roseTint, c.rose.withValues(alpha: 0.55), c.roseTint]),
                    ),
                  ),
                ),
                Positioned(
                  left: (w * f - 7).clamp(0.0, w - 14),
                  top: 0,
                  width: 14,
                  height: 14,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.roseSolid,
                      shape: BoxShape.circle,
                      border: Border.all(color: c.card, width: 2),
                    ),
                  ),
                ),
              ]),
            );
          }),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Text('Earliest\n${fmtDay(lo)}', style: label)),
            Expanded(child: Text('Most likely\n${fmtDay(mid)}', textAlign: TextAlign.center, style: strong)),
            Expanded(child: Text('Latest\n${fmtDay(hi)}', textAlign: TextAlign.right, style: label)),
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
      label: '$label. See how Laine calculated this',
      excludeSemantics: true,
      onTap: onTap,
      child: LaineFocusable(
        onActivate: onTap,
        child: PressScale(
          child: GestureDetector(
            onTap: () {
              tapFeedback();
              onTap();
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: c.line)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.shield_outlined, size: 15, color: c.sageInk),
                const SizedBox(width: 8),
                Flexible(
                  child: Text.rich(
                    TextSpan(text: label, children: [
                      TextSpan(text: ' · See how', style: TextStyle(fontWeight: FontWeight.w600, color: c.roseInk)),
                    ]),
                    key: const ValueKey('trust-pill'),
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(Icons.chevron_right, size: 16, color: c.mute),
              ]),
            ),
          ),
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
            icon: Icons.touch_app_outlined,
            tone: Tone.mauve,
            sub: "A calm way to notice your baby's usual pattern, from about week 28"),
        Semantics(
          liveRegion: true,
          child: Text.rich(TextSpan(
            text: '$_kicks',
            style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: c.ink, fontFeatures: const [FontFeature.tabularFigures()]),
            children: [
              TextSpan(text: '  movements', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: c.mute)),
            ],
          )),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          PillButton(label: 'I felt a movement', icon: Icons.add, onPressed: () => setState(() => _kicks++)),
          PillButton(label: 'Reset', kind: PillKind.line, onPressed: _kicks > 0 ? () => setState(() => _kicks = 0) : null),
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

/// Shows the first sentence of an explainer with a "More" toggle, so the card stays short.
/// Safety copy (anything that says to see a doctor or get help) is always shown in full.
class _ShortText extends StatefulWidget {
  const _ShortText(this.text);
  final String text;

  @override
  State<_ShortText> createState() => _ShortTextState();
}

class _ShortTextState extends State<_ShortText> {
  bool _open = false;

  static (String, String) split(String text) {
    final safety = RegExp(r'doctor|care team|midwife|hospital|trusted adult|today if|urgent', caseSensitive: false);
    if (safety.hasMatch(text)) return (text, '');
    final i = text.indexOf('. ');
    if (i < 0 || i > text.length - 20) return (text, '');
    return (text.substring(0, i + 1), text.substring(i + 2));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final (lead, rest) = split(widget.text);
    final style = TextStyle(fontSize: 15, height: 1.45, color: c.ink);
    if (rest.isEmpty) return Text(lead, style: style);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AnimatedSize(
        duration: context.motion(200),
        alignment: Alignment.topLeft,
        child: Text(_open ? widget.text : lead, style: style),
      ),
      Semantics(
        button: true,
        expanded: _open,
        child: InkWell(
          key: const ValueKey('body-more'),
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            tapFeedback();
            setState(() => _open = !_open);
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(_open ? 'Less' : 'More about today',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.roseInk)),
              Icon(_open ? Icons.expand_less : Icons.expand_more, size: 20, color: c.roseInk),
            ]),
          ),
        ),
      ),
    ]);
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
          Expanded(
            child: Text(bodyCardTitle(s.mode), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.ink)),
          ),
        ]),
        const SizedBox(height: 8),
        _ShortText(
          bodyToday(mode: s.mode, needsData: p.needsData, phase: u?.phase, bleedDay: u?.bleedDay, week: week, longGap: u?.longGap ?? false),
        ),
        if (p.live && (u != null || p.pill) && !(u?.longGap ?? false)) ...[
          const SizedBox(height: 12),
          () {
            final len = math.max(21, p.typical);
            final mode = p.pill
                ? CycleVisualMode.pill
                : s.mode == LifeMode.teen
                    ? CycleVisualMode.teen
                    : CycleVisualMode.cycle;
            final cd = (p.pill ? (sel - (p.anchor ?? sel)) % 28 + 1 : (u?.cycleDay ?? 1)).clamp(1, p.pill ? 28 : len);
            final length = p.pill ? 28 : len;
            final frame = cycleFrameFor(cd.toDouble(), length, mode: mode).round();
            // A sleek teaser tile; the full immersive visual opens in its own sheet.
            return Material(
              color: c.surface,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                key: const ValueKey('watch-cycle'),
                borderRadius: BorderRadius.circular(18),
                onTap: () => showCycleVisualizer(context, day: cd, length: length, mode: mode),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: c.line)),
                  child: Row(children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        width: 56,
                        height: 56,
                        child: Image.asset(cycleKeyframes[frame], fit: BoxFit.cover, cacheWidth: 168,
                            errorBuilder: (_, _, _) => ColoredBox(color: c.roseTint)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      // Title and day on separate lines, so "Day 2" never breaks apart.
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('See inside your cycle', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.roseInk)),
                        const SizedBox(height: 2),
                        Text('Cycle day\u00A0$cd', style: TextStyle(fontSize: 14, color: c.mute)),
                      ]),
                    ),
                    Icon(Icons.chevron_right, color: c.mute),
                  ]),
                ),
              ),
            );
          }(),
        ],
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// "My daily insights": horizontal, snap-scrolling cards
// ---------------------------------------------------------------------------

class _InsightCardData {
  const _InsightCardData(this.key, this.tone, this.icon, this.title, this.text, this.onTap, {this.glyph});
  final String key;
  final Tone tone;
  final IconData icon;

  /// Custom vector glyph, drawn instead of [icon] (the "Connected" rings for intimacy).
  final GlyphKind? glyph;
  final String title;
  final String text;
  final VoidCallback onTap;
}

class _DailyInsights extends ConsumerStatefulWidget {
  const _DailyInsights({required this.model, required this.week});
  final TodayModel model;
  final int? week;

  @override
  ConsumerState<_DailyInsights> createState() => _DailyInsightsState();
}

class _DailyInsightsState extends ConsumerState<_DailyInsights> {
  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final m = widget.model;
    final s = m.snapshot;
    final todayLog = s.logs[m.today];
    final n = todayLog == null ? 0 : loggedItemsCount(todayLog);
    final lens = m.prediction.live ? m.cycleLengths : const <int>[];
    final lo = lens.isEmpty ? 0 : lens.reduce(math.min);
    final hi = lens.isEmpty ? 0 : lens.reduce(math.max);
    final regular = lens.length >= 3 && lo >= 24 && hi <= 38 && hi - lo <= 7;
    final reg = lens.length < 2 ? 'Log 2 cycles to see' : '${regular ? 'Normal' : 'Varies'} · $lo–${hi}d';
    final p = m.prediction;
    final phase = p.live && !p.pill && !p.needsData
        ? uiPhase(day: m.today, starts: s.starts, isBleeding: s.isBleeding, p: p).phase
        : null;
    final recent = [
      for (var d = m.today; d > m.today - 3; d--) ...?s.logs[d]?.symptoms,
    ];
    final decks = storyDecksFor(mode: s.mode, phase: phase, recentSymptoms: recent, lossSupport: s.lossSupportOn(m.today));
    final cards = <_InsightCardData>[
      _InsightCardData('log', Tone.peach, Icons.add, "Log today's symptoms", n > 0 ? '$n logged today' : 'Takes 5 seconds',
          () => showLogger(context, day: m.today)),
      if (s.showIntimacy)
        _InsightCardData('sex', Tone.mauve, Icons.link, 'Intimacy & Connection', 'Private and locked',
            () => showLogger(context, day: m.today, focus: LogCategory.sex),
            glyph: GlyphKind.rings),
      if (s.mode == LifeMode.pregnant)
        _InsightCardData('pre', Tone.sage, Icons.checklist, 'Prenatal checklist', 'Visits, tests and this week',
            () => showPrenatalSheet(context, widget.week ?? 0))
      else
        _InsightCardData('reg', Tone.sage, Icons.insights_outlined, 'Cycle regularity', reg,
            () => ref.read(tabProvider.notifier).go(AppTab.insights)),
      _InsightCardData('ask', Tone.rose, Icons.chat_bubble_outline, 'Ask Laine offline', 'Built-in health library',
          () => showAskSheet(context)),
    ];
    final recovering = s.lossRecovery(m.today);
    final w = widget.week;
    final hour = DateTime.now().hour;
    final night = hour >= 23 || hour < 5;
    final mood = recovering
        ? CompanionMood.caring
        : night
            ? CompanionMood.sleeping
            : CompanionMood.calm;
    final hello = recovering
        ? "I'm here whenever you need me."
        : night
            ? "It's late. Rest well, I'm here if you need me."
        : s.mode == LifeMode.pregnant && w != null
            ? 'Week $w. Ask me about this week.'
            : switch (phase) {
                UiPhase.period => 'Go easy today. Need cramp tips?',
                UiPhase.follicular => 'Energy is rising. Ask me anything.',
                UiPhase.fertile => 'Fertile days are near. Questions?',
                UiPhase.luteal || UiPhase.premenstrual => 'PMS days may come soon. I can help.',
                _ => 'Ask me anything. It stays on your phone.',
              };
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      LaineCard(
        key: const ValueKey('today-companion'),
        tone: Tone.rose,
        onTap: () => showAskSheet(context),
        padding: const EdgeInsets.fromLTRB(12, 10, 16, 10),
        child: Row(children: [
          // Greets once when Today opens, then rests; non-interactive so tapping anywhere on the card opens Ask Laine.
          LaineCompanion(
            mood: mood,
            size: 64,
            greet: !recovering && !night,
            idleFor: night ? Duration.zero : const Duration(milliseconds: 1600),
            interactive: false,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Laine', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.roseInk)),
              const SizedBox(height: 2),
              Text(hello, style: TextStyle(fontSize: 16, height: 1.3, fontWeight: FontWeight.w600, color: c.ink)),
            ]),
          ),
          Icon(Icons.chevron_right, color: c.mute),
        ]),
      ),
      const SizedBox(height: 16),
      Semantics(
        header: true,
        child: Text('My daily insights', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.ink)),
      ),
      const SizedBox(height: 10),
      StoriesRow(decks: decks, onAsk: (q) => showAskSheet(context, query: q)),
      const SizedBox(height: 10),
      // Two columns: every quick action is visible at once, nothing hides off-screen.
      LayoutBuilder(builder: (context, box) {
        final w = (box.maxWidth - 12) / 2;
        final h = 66 + MediaQuery.textScalerOf(context).scale(66);
        return Wrap(
          key: const ValueKey('daily-insights'),
          spacing: 12,
          runSpacing: 12,
          children: [for (final d in cards) SizedBox(height: h, child: _InsightCard(data: d, width: w))],
        );
      }),
    ]);
  }
}

class _InsightCard extends StatelessWidget {
  const _InsightCard({required this.data, required this.width});
  final _InsightCardData data;
  final double width;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Semantics(
      button: true,
      label: '${data.title}. ${data.text}',
      excludeSemantics: true,
      onTap: data.onTap,
      child: LaineFocusable(
        borderRadius: BorderRadius.circular(20),
        onActivate: data.onTap,
        child: PressScale(
          scale: 0.98,
          child: GestureDetector(
            key: ValueKey('insight-${data.key}'),
            onTap: () {
              tapFeedback();
              data.onTap();
            },
            child: Container(
              width: width,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: c.tintFor(data.tone),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: c.line),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(16)),
                  child: data.glyph != null
                      ? Center(child: Glyph(data.glyph!, key: ValueKey('glyph-${data.key}'), size: 22, color: c.inkFor(data.tone)))
                      : Icon(data.icon, size: 21, color: c.inkFor(data.tone)),
                ),
                const Spacer(),
                Text(data.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.2, color: c.ink)),
                const SizedBox(height: 2),
                Text(data.text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.inkFor(data.tone))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Under the hero CTA: colored "Logged today" chips and the "Today's check-in" pill.
class _LoggedToday extends StatelessWidget {
  const _LoggedToday({required this.model, required this.day});
  final TodayModel model;
  final int day;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final s = model.snapshot;
    final draft = draftFrom(s.logs[day], s.showIntimacy ? s.intimacyOn(day).lastOrNull : null);
    final tiles = [for (final id in draft.picked) if (tileById[id] != null && id != 'selfharm') tileById[id]!];
    final check = checkInFor(model, day);
    if (tiles.isEmpty && check == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(children: [
        if (tiles.isNotEmpty)
          SingleChildScrollView(
            key: const ValueKey('logged-today'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              for (var i = 0; i < tiles.length; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                () {
                  final t = tiles[i];
                  final tone = toneOf(toneOfTile(t.id));
                  return Container(
                    constraints: const BoxConstraints(minHeight: 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: c.tintFor(tone), borderRadius: BorderRadius.circular(999)),
                    child: Text(t.label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.inkFor(tone))),
                  );
                }(),
              ],
            ]),
          ),
        if (check != null) ...[
          const SizedBox(height: 8),
          Semantics(
            button: true,
            child: LaineFocusable(
              onActivate: () => showCheckInSheet(context, check),
              child: PressScale(
                child: InkWell(
                  key: const ValueKey('todays-checkin'),
                  canRequestFocus: false,
                  borderRadius: BorderRadius.circular(999),
                  onTap: () {
                    tapFeedback();
                    showCheckInSheet(context, check);
                  },
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: c.line)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(check.hasCrisis ? Icons.support_outlined : Icons.auto_awesome_outlined, size: 16, color: c.roseInk),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text("Today's check-in", style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.roseInk)),
                      ),
                      const SizedBox(width: 2),
                      Icon(Icons.chevron_right, size: 16, color: c.mute),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}
