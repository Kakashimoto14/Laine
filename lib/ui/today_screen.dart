import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/catalog.dart';
import '../engine/copy.dart';
import '../engine/dates.dart';
import '../engine/models.dart';
import '../engine/reminders.dart';
import '../engine/rhythm.dart';
import '../engine/rules.dart';
import '../engine/stories.dart';
import '../engine/visuals.dart';
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'ask_button.dart';
import 'ask_sheet.dart';
import 'check_in_sheet.dart';
import 'glyphs.dart';
import 'logger_sheet.dart';
import 'native.dart';
import 'pregnancy_tools.dart';
import 'partner_screens.dart' show PartnerTodayCard;
import 'sheets.dart';
import 'stories_view.dart';
import 'update_card.dart';
import 'visualizers.dart';
import 'visuals/anatomical_scrubber.dart';
import 'widgets.dart';
import 'yarn_dial.dart';
import 'yarn_face.dart';

/// The Today tab, most useful first: the dial (where she is in her cycle) and the one next
/// action, anything that needs attention (crisis help first), what is usual for her around now,
/// what today may feel like, then what to get ready.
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
      if (sel != todayDayNum && (!p.live || s.lossRecovery(todayDayNum))) Center(child: _BackToToday(today: todayDayNum)),
      if (p.live && !s.lossRecovery(todayDayNum)) _DialHero(model: model, sel: sel) else _Hero(model: model, sel: sel),
      ..._alerts(context, ref, model, sel),
      const PartnerTodayCard(),
      const UpdateCard(),
      if (s.mode != LifeMode.pregnant && s.lossSupportOn(todayDayNum)) const LossSupportCard(),
      if (p.live && sel <= todayDayNum && !s.lossRecovery(todayDayNum)) ?_usual(model, sel),
      if (!s.lossRecovery(todayDayNum)) _BodyToday(model: model, sel: sel, week: week),
      if (s.mode == LifeMode.pregnant && week != null) ..._pregnancyCards(context, week, todayDayNum, s.kicks),
      if (s.mode == LifeMode.pregnant && week != null) PregnancyToolsCard(week: week),
      if (s.mode == LifeMode.postpartum) _warnings(context, postpartumWarnings),
      if (_readyDue(model)) _GetReady(model: model),
      _Stories(model: model),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        child: Text(disclaimer(s.mode), style: TextStyle(fontSize: 13, height: 1.4, color: c.mute)),
      ),
    ];
    return ListView(
      key: const PageStorageKey('today-scroll'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, AskButton.clearance),
      children: [
        // These two are often empty, so they bring their own space when they show.
        for (final w in children)
          if (w is PartnerTodayCard || w is UpdateCard) w else ...[w, const SizedBox(height: 12)],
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

  List<Widget> _pregnancyCards(BuildContext context, int week, int today, Map<int, int> kicks) {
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
          const CardTitle('This stage', icon: Icons.child_friendly_outlined, tone: Tone.mauve),
          for (final n in stage.notes) _Bullet(n),
          const SizedBox(height: 8),
          PillButton(
            key: const ValueKey('prenatal-open'),
            label: 'Prenatal checklist',
            icon: Icons.checklist,
            kind: PillKind.line,
            onPressed: () => showPrenatalSheet(context, week),
          ),
        ]),
      ),
      if (kickCounterUnlocked(week)) _KickCounter(today: today, kicks: kicks),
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

    return LaineCard(
      key: const ValueKey('today-hero'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Column(key: const ValueKey('hero-text'), crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(h.eyebrow, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.inkFor(h.tone))),
          const SizedBox(height: 4),
          Semantics(
            header: true,
            child: Text.rich(
              TextSpan(text: h.head, children: [
                if (h.headSuffix != null)
                  TextSpan(text: h.headSuffix, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: c.mute)),
              ]),
              style: TextStyle(fontFamily: LaineType.display, fontSize: 30, height: 1.12, fontWeight: FontWeight.w700, color: c.ink),
            ),
          ),
          const SizedBox(height: 6),
          Text(h.sub, style: TextStyle(fontSize: 16, height: 1.4, color: c.mute)),
        ]),
        if (h.pregnancyWeek != null) ...[const SizedBox(height: 18), _PregnancyBar(week: h.pregnancyWeek!)],
        const SizedBox(height: 18),
        PillButton(label: h.ctaLabel, big: true, onPressed: () => _runCta(context, ref, h, model.today, sel)),
        _LoggedToday(model: model, day: sel > model.today ? model.today : sel),
        const SizedBox(height: 6),
      ]),
    );
  }

}

void _runCta(BuildContext context, WidgetRef ref, HeroCopy h, int today, int sel) {
  final day = sel > today ? today : sel;
  switch (h.cta) {
    case HeroCta.logPeriod:
    case HeroCta.logBleed:
      ref.read(sessionProvider.notifier).logPeriod();
    case HeroCta.editPeriod:
      showLogger(context, day: day, focus: LogCategory.flow);
    case HeroCta.logSymptoms:
      showLogger(context, day: day);
  }
}

class _BackToToday extends ConsumerWidget {
  const _BackToToday({required this.today});
  final int today;

  @override
  Widget build(BuildContext context, WidgetRef ref) => PillButton(
        key: const ValueKey('back-to-today'),
        label: 'Back to today',
        kind: PillKind.line,
        onPressed: () => ref.read(sessionProvider.notifier).select(today),
      );
}

/// While Laine can predict: the yarn dial with the answer in the middle, the dates under it in
/// words, then the one main action.
class _DialHero extends ConsumerWidget {
  const _DialHero({required this.model, required this.sel});
  final TodayModel model;
  final int sel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final s = model.snapshot;
    final p = model.prediction;
    final anchor = p.anchor!;
    final next = p.next!;
    final h = heroFor(mode: s.mode, p: p, day: sel, starts: s.starts, isBleeding: s.isBleeding);
    final bleeding = s.isBleeding(sel);
    // Far past a normal cycle there is nothing to count down to: words only, no ring.
    final longGap = (h.phase?.longGap ?? false) && !bleeding;
    final words = longGap ? DialWords(h.eyebrow, h.head, h.sub) : dialWords(h: h, p: p, day: sel, bleeding: bleeding);
    void select(int d) => ref.read(sessionProvider.notifier).select(d);

    final length = [next.hi - anchor + 1, (p.cycleDay ?? 1) + 1, 21].reduce(math.max);
    final at = sel - anchor + 1;
    var bled = 0;
    while (s.isBleeding(anchor + bled)) {
      bled++;
    }
    final f = !p.pill && s.mode != LifeMode.teen ? p.fertile : null;
    // Only the part of the window that is on this ring, and never on top of the period.
    final lo = f == null ? 0 : math.max(f.lo - anchor + 1, bled + 1), hi = f == null ? 0 : math.min(f.hi - anchor + 1, length);
    final fertile = f != null && lo <= hi ? (lo, hi) : null;
    final bleedDay = h.phase?.bleedDay;
    final level = bleeding && bleedDay != null
        ? math.max(0.3, 0.86 - 0.09 * (bleedDay - 1))
        : sel < anchor
            ? 0.2
            : (0.14 + 0.7 * (sel - anchor) / math.max(1, next.mid - anchor)).clamp(0.14, 0.84);
    final tone = bleeding || sel >= next.lo ? Tone.rose : (fertile != null && f!.contains(sel) ? Tone.sage : Tone.peach);
    final range = [
      '${p.pill ? p.method.cycleName : 'Period'} started ${fmtDay(anchor)}.',
      if (fertile != null) 'Likely fertile ${fmtRange(f!.lo, f.hi)}, an estimate.',
      if (sel <= next.hi) '${p.pill ? 'Bleed' : 'Period'} likely between ${fmtDay(next.lo)} and ${fmtDay(next.hi)}. Most likely ${fmtDay(next.mid)}.',
    ].join(' ');
    // At large text sizes the words go above the dial, full size, instead of shrinking to fit in it.
    final roomy = MediaQuery.textScalerOf(context).scale(1) >= 1.4;
    final inside = !longGap && !roomy;
    final text = Column(
      key: const ValueKey('hero-text'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(words.top, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: c.ink)),
        Text(words.big,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontFamily: LaineType.display, fontSize: longGap ? 30 : 44, height: 1.12, fontWeight: FontWeight.w800, letterSpacing: -0.8, color: c.ink)),
        const SizedBox(height: 2),
        Text(words.sub, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w500, color: c.ink)),
      ],
    );

    return Column(key: const ValueKey('today-hero'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!inside) Padding(padding: const EdgeInsets.fromLTRB(8, 12, 8, 12), child: Semantics(header: true, child: text)),
      if (!longGap)
        YarnDial(
          key: const ValueKey('yarn-dial'),
          length: length,
          day: at >= 1 && at <= length ? at : null,
          bled: p.pill ? bled : math.max(1, bled),
          fertile: fertile,
          expected: (next.lo - anchor + 1, next.hi - anchor + 1),
          level: level,
          tone: tone,
          label: 'Your cycle',
          value: '${weekdayShort(sel)}, ${fmtDay(sel)}. ${words.spoken}',
          onDay: (d) => select(anchor + d - 1),
          child: inside ? text : null,
        ),
      Row(children: [
        _DayStep(key: const ValueKey('dial-prev'), icon: Icons.chevron_left, label: 'Previous day', onTap: () => select(sel - 1)),
        Expanded(
          child: Center(
            child: sel != model.today
                ? _BackToToday(today: model.today)
                : Text(longGap ? 'Look at another day' : 'Drag the yarn to any day',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: c.mute)),
          ),
        ),
        _DayStep(key: const ValueKey('dial-next'), icon: Icons.chevron_right, label: 'Next day', onTap: () => select(sel + 1)),
      ]),
      if (!longGap) ...[
        const SizedBox(height: 8),
        Semantics(
          key: const ValueKey('hero-range'),
          label: range,
          excludeSemantics: true,
          child: Wrap(alignment: WrapAlignment.center, spacing: 16, runSpacing: 6, children: [
            _DialKey(color: p.pill ? c.thread : c.roseSolid, text: '${p.pill && p.method == HormonalMethod.pill ? 'Pack started' : 'Started'} ${fmtDay(anchor)}'),
            if (fertile != null) _DialKey(color: c.sage, text: 'Fertile ${fmtRange(f!.lo, f.hi)}'),
            if (sel <= next.hi) _DialKey(color: c.rose, ring: true, text: 'Expected ${fmtRange(next.lo, next.hi)}'),
          ]),
        ),
      ],
      if (p.pill)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text('Fertile-window forecasts are off while you use hormonal birth control.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.4, color: c.mute)),
        ),
      const SizedBox(height: 16),
      PillButton(key: const ValueKey('hero-cta'), label: h.ctaLabel, big: true, onPressed: () => _runCta(context, ref, h, model.today, sel)),
      _LoggedToday(model: model, day: sel > model.today ? model.today : sel),
      _TrustRow(label: trustLabel(p, model.cycleLengths.length), onTap: () => showWhySheet(context)),
    ]);
  }
}

/// What a mark on the dial means, with its dates.
class _DialKey extends StatelessWidget {
  const _DialKey({required this.color, required this.text, this.ring = false});
  final Color color;
  final String text;
  final bool ring;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 11,
          height: 11,
          decoration: BoxDecoration(shape: BoxShape.circle, color: ring ? null : color, border: ring ? Border.all(color: color, width: 2) : null),
        ),
        const SizedBox(width: 6),
        Flexible(child: Text(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: context.laine.ink))),
      ]);
}

class _DayStep extends StatelessWidget {
  const _DayStep({super.key, required this.icon, required this.label, required this.onTap});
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
              child: SizedBox(width: 48, height: 48, child: Icon(icon, size: 24, color: context.laine.ink)),
            ),
          ),
        ),
      );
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
        padding: EdgeInsets.zero,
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
                        heightFactor: 1,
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

/// What the prediction rests on, as one quiet line that opens the full explanation.
class _TrustRow extends StatelessWidget {
  const _TrustRow({required this.label, required this.onTap});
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
            behavior: HitTestBehavior.opaque,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(children: [
                Icon(Icons.verified_user_outlined, size: 18, color: c.sageInk),
                const SizedBox(width: 8),
                // "See how" follows the words, clear of the corner where Laine floats.
                Flexible(
                  child: Text(label,
                      key: const ValueKey('trust-pill'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.mute)),
                ),
                const SizedBox(width: 10),
                Text('See how', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.roseInk)),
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

/// Movements today, saved as she taps, with the last days beside it so a change stands out.
/// There is no target number: what matters is her baby's own usual pattern.
class _KickCounter extends ConsumerWidget {
  const _KickCounter({required this.today, required this.kicks});
  final int today;
  final Map<int, int> kicks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final n = kicks[today] ?? 0;
    final before = [
      for (var d = today - 6; d < today; d++)
        if (kicks[d] != null) (d, kicks[d]!),
    ];
    void set(int count) => ref.read(sessionProvider.notifier).setKicks(today, count);
    return LaineCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CardTitle('Kick counter',
            icon: Icons.touch_app_outlined,
            tone: Tone.mauve,
            sub: "A calm way to notice your baby's usual pattern, from about week 28"),
        Semantics(
          liveRegion: true,
          child: Text.rich(TextSpan(
            text: '$n',
            style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: c.ink, fontFeatures: const [FontFeature.tabularFigures()]),
            children: [
              TextSpan(
                  text: n == 1 ? '  movement today' : '  movements today',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: c.mute)),
            ],
          )),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          PillButton(key: const ValueKey('kick-add'), label: 'I felt a movement', icon: Icons.add, onPressed: () => set(n + 1)),
          PillButton(key: const ValueKey('kick-undo'), label: 'Undo', kind: PillKind.line, onPressed: n > 0 ? () => set(n - 1) : null),
        ]),
        if (before.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('Last days', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: c.ink)),
          const SizedBox(height: 4),
          Wrap(key: const ValueKey('kick-days'), spacing: 16, runSpacing: 4, children: [
            for (final (d, k) in before) Text('${fmtDay(d)}: $k', style: TextStyle(fontSize: 14, color: c.mute)),
          ]),
        ],
        const SizedBox(height: 10),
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
              Flexible(
                child: Text(_open ? 'Less' : 'More about today',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.roseInk)),
              ),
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
    final h = p.live && !p.pill
        ? heroFor(mode: s.mode, p: p, day: sel, starts: s.starts, isBleeding: s.isBleeding)
        : null;
    return LaineCard(
      key: const ValueKey('body-card'),
      tone: tone,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CardTitle(p.live && sel != model.today ? 'What to expect on ${fmtDay(sel)}' : bodyCardTitle(s.mode),
            sub: (u?.longGap ?? false) ? null : h?.eyebrow),
        _ShortText(
          bodyToday(mode: s.mode, needsData: p.needsData, phase: u?.phase, bleedDay: u?.bleedDay, week: week, longGap: u?.longGap ?? false, method: p.method),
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
              color: c.bg,
              borderRadius: BorderRadius.circular(LaineRadius.control),
              child: InkWell(
                key: const ValueKey('watch-cycle'),
                borderRadius: BorderRadius.circular(LaineRadius.control),
                onTap: () => showCycleVisualizer(context, day: cd, length: length, mode: mode),
                child: Container(
                  padding: const EdgeInsets.all(10),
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
                        Text('What changes, day by day', style: TextStyle(fontSize: 14, color: c.mute)),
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
// Laine, and short stories picked for today
// ---------------------------------------------------------------------------

UiPhase? _phaseToday(TodayModel m) {
  final p = m.prediction;
  return p.live && !p.pill && !p.needsData
      ? uiPhase(day: m.today, starts: m.snapshot.starts, isBleeding: m.snapshot.isBleeding, p: p).phase
      : null;
}

/// Null until at least two earlier cycles agree on something around this day.
Widget? _usual(TodayModel m, int sel) {
  final list = usualAround(logs: m.snapshot.logs, starts: m.snapshot.starts, day: sel);
  return list.isEmpty ? null : _UsualNow(model: m, day: sel, list: list);
}

/// What she tends to log around this point of her cycle, each one tap to save for the day.
class _UsualNow extends ConsumerWidget {
  const _UsualNow({required this.model, required this.day, required this.list});
  final TodayModel model;
  final int day;
  final List<UsualSymptom> list;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.laine;
    final s = model.snapshot;
    final when = day == model.today ? 'today' : fmtDay(day);
    return Column(key: const ValueKey('usual-now'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageHeading('Usual for you around now', sub: 'Feeling it $when? Tap to save it.'),
      const SizedBox(height: 10),
      LayoutBuilder(builder: (context, box) {
        final cols = MediaQuery.textScalerOf(context).scale(1) >= 1.4 ? 2 : 4;
        return Wrap(runSpacing: 10, children: [
          for (final x in list)
            SizedBox(
              width: box.maxWidth / cols,
              child: () {
                final tile = tileById['sym:${x.code}'] ?? LogTile('sym:${x.code}', symptomLabel(x.code), 'tag');
                final on = s.logs[day]?.symptoms.contains(x.code) ?? false;
                void toggle() {
                  tapFeedback();
                  final draft = draftFrom(s.logs[day], s.showIntimacy ? s.intimacyOn(day).lastOrNull : null).toggle(tile);
                  ref.read(sessionProvider.notifier).saveDay(entryFrom(draft, day, allowIntimacy: s.showIntimacy));
                }

                final look = yarnLooks[x.code];
                return Semantics(
                  button: true,
                  toggled: on,
                  label: '${tile.label}, in ${x.hits} of your last ${x.cycles} cycles',
                  excludeSemantics: true,
                  onTap: toggle,
                  child: LaineFocusable(
                    borderRadius: BorderRadius.circular(16),
                    onActivate: toggle,
                    child: PressScale(
                      child: GestureDetector(
                        key: ValueKey('usual-${x.code}'),
                        behavior: HitTestBehavior.opaque,
                        onTap: toggle,
                        child: Column(children: [
                          TileFace(
                            on: on,
                            tint: look == null ? c.tintFor(Tone.sage) : null,
                            child: look == null ? CatalogIcon(iconForSymptom(x.code), size: 24, color: c.sageInk) : YarnFace(look, size: 56),
                          ),
                          const SizedBox(height: 6),
                          Text(tile.label,
                              textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w600, color: c.ink)),
                          Text('${x.hits} of ${x.cycles}', style: TextStyle(fontSize: 13, color: c.mute)),
                        ]),
                      ),
                    ),
                  ),
                );
              }(),
            ),
        ]);
      }),
    ]);
  }
}

/// In the two weeks before the expected window, on a normal cycle only.
bool _readyDue(TodayModel m) {
  final p = m.prediction;
  final next = p.next;
  if (!p.live || p.pill || next == null || m.snapshot.lossSupportOn(m.today)) return false;
  return m.today >= next.lo - 14 && m.today <= next.hi && !m.snapshot.isBleeding(m.today);
}

/// Two things worth doing before a period, and nothing else.
class _GetReady extends ConsumerWidget {
  const _GetReady({required this.model});
  final TodayModel model;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = model.prediction;
    final anchor = p.anchor!;
    final r = model.snapshot.reminders[ReminderKind.period] ?? defaultReminders()[ReminderKind.period]!;
    final n = ref.read(sessionProvider.notifier);
    final packed = model.snapshot.packedFor == anchor;
    // Only offer a reminder that can still arrive.
    final canRemind = model.today < p.next!.lo - 2;
    return LaineCard(
      key: const ValueKey('get-ready'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CardTitle('Get ready for ${fmtDay(p.next!.mid)}'),
        _CheckRow(key: const ValueKey('ready-pads'), label: 'Pack pads', on: packed, onTap: () => n.setPacked(anchor, !packed)),
        if (canRemind)
          _CheckRow(
            key: const ValueKey('ready-reminder'),
            label: 'Remind me 2 days before',
            on: r.enabled,
            onTap: () => n.setReminder(r.copyWith(enabled: !r.enabled)),
          ),
      ]),
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({super.key, required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Semantics(
      checked: on,
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: LaineFocusable(
        borderRadius: BorderRadius.circular(12),
        onActivate: onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            tapFeedback();
            onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(children: [
              AnimatedContainer(
                duration: context.motion(180),
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on ? c.roseSolid : c.bg,
                  border: Border.all(color: on ? c.roseSolid : c.inputBorder, width: 2),
                ),
                child: on ? Icon(Icons.check, size: 16, color: c.onRose) : null,
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: c.ink))),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Stories extends StatelessWidget {
  const _Stories({required this.model});
  final TodayModel model;

  @override
  Widget build(BuildContext context) {
    final m = model;
    final s = m.snapshot;
    final recent = [
      for (var d = m.today; d > m.today - 3; d--) ...?s.logs[d]?.symptoms,
    ];
    final decks = storyDecksFor(mode: s.mode, phase: _phaseToday(m), recentSymptoms: recent, lossSupport: s.lossSupportOn(m.today));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const PageHeading('Short reads for today'),
      const SizedBox(height: 10),
      StoriesRow(decks: decks, onAsk: (q) => showAskSheet(context, query: q)),
    ]);
  }
}

/// Under the main button: what is already logged for the day, and the check-in that follows from it.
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
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (tiles.isNotEmpty)
          SingleChildScrollView(
            key: const ValueKey('logged-today'),
            scrollDirection: Axis.horizontal,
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
                    decoration: BoxDecoration(color: c.tintFor(tone), borderRadius: BorderRadius.circular(10)),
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
                    child: Row(children: [
                      Icon(check.hasCrisis ? Icons.support_outlined : Icons.auto_awesome_outlined, size: 18, color: c.roseInk),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text("Today's check-in", style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.roseInk)),
                      ),
                      Icon(Icons.chevron_right, size: 20, color: c.mute),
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
