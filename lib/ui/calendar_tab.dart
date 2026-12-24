import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/catalog.dart';
import '../engine/copy.dart' show Tone, isLongGap, periodLikelyUnlogged;
import '../engine/dates.dart';
import '../engine/models.dart';
import '../engine/rhythm.dart';
import '../engine/rules.dart' show moodWeightLabels;
import '../state/session.dart';
import '../state/ui_state.dart';
import '../theme/laine_theme.dart';
import 'ask_button.dart';
import 'glyphs.dart';
import 'logger_sheet.dart';
import 'painters.dart';
import 'widgets.dart';
import 'yarn_face.dart';

/// One colored chip for the selected-day card.
class DayChip {
  const DayChip(this.tone, this.icon, this.label);
  final Tone tone;
  final String icon;
  final String label;
}

/// One line about the day itself, keeping logged facts apart from estimates.
/// Returns null when there is nothing honest to say.
String? dayStatus({required int day, required int today, required List<int> starts, required bool Function(int) isBleeding, PredictedWindow? predicted, DayRange? fertile}) {
  final parts = <String>[];
  final past = [for (final s in starts) if (s <= day) s];
  if (past.isNotEmpty && day <= today) parts.add('Cycle day ${day - past.last + 1}');
  if (isBleeding(day)) {
    parts.add('Period logged');
  } else if (day <= today && periodLikelyUnlogged(day, starts, isBleeding)) {
    parts.add('Period likely, not logged');
  } else if (predicted != null && day > today && day >= predicted.lo && day <= predicted.hi) {
    parts.add(day == predicted.mid ? 'Period most likely (estimate)' : 'Period may start (estimate)');
  } else if (fertile != null && day >= fertile.lo && day <= fertile.hi) {
    parts.add('Likely fertile (estimate)');
  }
  return parts.isEmpty ? null : parts.join(' · ');
}

/// What the calendar shows for a day. Never shows "Mood: None" (mood weight 0 is not an item).
List<DayChip> dayChips(DayLog? log, List<IntimacyEntry> sex) {
  final out = <DayChip>[];
  if (log != null) {
    if (log.flow != FlowLevel.none) {
      final f = log.flow.name;
      out.add(DayChip(Tone.rose, 'drop2', '${f[0].toUpperCase()}${f.substring(1)} flow${log.flooding ? ' · flooding' : ''}'));
    }
    for (final s in log.symptoms) {
      final d = log.details[s];
      final extra = [
        if (d?.severity != null && d!.severity! >= 1 && d.severity! <= 3) severityLabels[d.severity! - 1],
        if (d?.timeOfDay != null) d!.timeOfDay!,
      ];
      out.add(DayChip(toneOf(toneOfTile('sym:$s')), iconForSymptom(s), [symptomLabel(s), ...extra].join(' · ')));
    }
    if (log.pain > 0) out.add(DayChip(Tone.peach, 'zap', 'Pain ${log.pain}/10'));
    final w = log.moodWeight;
    if (w != null && w >= 1) out.add(DayChip(Tone.peach, w >= 3 ? 'cloud' : 'calm', 'Mood weight: ${moodWeightLabels[w]}'));
    if (log.discharge != null) out.add(DayChip(Tone.sage, 'eggwhite', 'Discharge: ${log.discharge}'));
    if (log.lh != null) out.add(DayChip(Tone.sage, log.lh == 'positive' ? 'stripPlus' : 'stripMinus', 'LH ${log.lh}'));
    if (log.pill != null) out.add(DayChip(Tone.sage, log.pill == 'missed' ? 'pillX' : 'pill', log.pill == 'missed' ? 'Missed pill' : 'Pill taken'));
    if (log.bbt != null) out.add(DayChip(Tone.sage, 'thermo', '${log.bbt!.toStringAsFixed(2)} °C'));
    if (log.sleep != null) out.add(DayChip(Tone.sage, 'sleep', 'Sleep ${log.sleep}'));
    if (log.note != null) out.add(const DayChip(Tone.sage, 'layers', 'Note'));
  }
  const prot = {'protected': 'protected', 'unprotected': 'unprotected', 'unsure': 'not sure'};
  for (final x in sex) {
    out.add(DayChip(Tone.mauve, 'link', x.protection != null ? 'Intimacy · ${prot[x.protection]}' : 'Intimacy'));
  }
  return out;
}

class CalendarTab extends ConsumerStatefulWidget {
  const CalendarTab({super.key});

  @override
  ConsumerState<CalendarTab> createState() => _CalendarTabState();
}

class _CalendarTabState extends ConsumerState<CalendarTab> {
  late DateTime _month;
  bool _edit = false;

  @override
  void initState() {
    super.initState();
    _month = _monthOf(ref.read(sessionProvider).selected ?? ref.read(todayProvider));
  }

  static DateTime _monthOf(int day) {
    final t = dateOfDay(day);
    return DateTime.utc(t.year, t.month);
  }

  /// Shows the month of the selected date, so the grid and the selected-day card always agree.
  void _syncToSelected() {
    final m = _monthOf(ref.read(sessionProvider).selected ?? ref.read(todayProvider));
    if (m != _month) setState(() => _month = m);
  }

  void _shift(int months) => setState(() => _month = DateTime.utc(_month.year, _month.month + months));

  @override
  Widget build(BuildContext context) {
    ref.listen(tabProvider, (_, next) {
      if (next == AppTab.calendar) {
        _syncToSelected();
      } else if (_edit) {
        setState(() => _edit = false);
      }
    });
    ref.listen(sessionProvider.select((s) => s.selected), (_, _) => _syncToSelected());
    final c = context.laine;
    final m = ref.watch(todayModelProvider);
    if (m == null) return const SizedBox.shrink();
    final today = m.today;
    final sel = ref.watch(sessionProvider.select((s) => s.selected)) ?? today;
    final s = m.snapshot;
    final p = m.prediction;
    final live = p.live;
    final showFertile = live && s.mode != LifeMode.teen && s.mode != LifeMode.pill && s.mode != LifeMode.pregnant;
    final notifier = ref.read(sessionProvider.notifier);
    final awayFromToday = _month != _monthOf(today) || sel != today;
    void jump() {
      setState(() => _month = _monthOf(today));
      notifier.select(today);
    }

    return ListView(
      key: const PageStorageKey('calendar-scroll'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, AskButton.clearance),
      children: [
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v > 240) {
              tapFeedback();
              _shift(-1);
            } else if (v < -240) {
              tapFeedback();
              _shift(1);
            }
          },
          child: AnimatedContainer(
            key: const ValueKey('calendar-card'),
            duration: context.motion(200),
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
            decoration: BoxDecoration(
              color: c.bg,
              borderRadius: BorderRadius.circular(LaineRadius.panel),
              border: Border.all(color: _edit ? c.roseSolid : c.bg, width: 2),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_edit)
                Container(
                  key: const ValueKey('editing-banner'),
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(color: c.roseTint, borderRadius: BorderRadius.circular(10)),
                  child: Text('Tap days up to today to mark or unmark your period. Predictions update as you go.',
                      style: TextStyle(fontSize: 14, height: 1.4, fontWeight: FontWeight.w600, color: c.roseInk)),
                ),
              Row(children: [
                const SizedBox(width: 8),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Semantics(
                      header: true,
                      child: Text(fmtMonthYear(dayOf(_month)),
                          maxLines: 1,
                          style: TextStyle(fontFamily: LaineType.display, fontSize: 22, fontWeight: FontWeight.w700, color: c.ink)),
                    ),
                  ),
                ),
                if (awayFromToday && !_edit)
                  Semantics(
                    button: true,
                    label: 'Jump to today',
                    excludeSemantics: true,
                    onTap: jump,
                    child: LaineFocusable(
                      borderRadius: BorderRadius.circular(LaineRadius.control),
                      onActivate: jump,
                      child: PressScale(
                        child: InkWell(
                          key: const ValueKey('cal-jump-today'),
                          canRequestFocus: false,
                          borderRadius: BorderRadius.circular(LaineRadius.control),
                          onTap: () {
                            tapFeedback();
                            jump();
                          },
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: Text('Today', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.roseInk)),
                          ),
                        ),
                      ),
                    ),
                  ),
                _MonthButton(icon: Icons.chevron_left, label: 'Previous month', onTap: () => _shift(-1)),
                _MonthButton(icon: Icons.chevron_right, label: 'Next month', onTap: () => _shift(1)),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                for (final d in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
                  Expanded(
                    child: Text(d,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.mute)),
                  ),
              ]),
              const SizedBox(height: 4),
              _MonthGrid(
                month: _month,
                today: today,
                selected: sel,
                edit: _edit,
                isBleeding: s.isBleeding,
                predicted: live ? p.next : null,
                fertile: showFertile ? p.fertile : null,
                intimacyDays: s.showIntimacy ? s.intimacy.map((x) => x.day).toSet() : const {},
                symptomDays: s.logs.values.where((l) => l.symptoms.isNotEmpty).map((l) => l.day).toSet(),
                onTap: (d) {
                  if (_edit) {
                    if (d > today) return;
                    HapticFeedback.selectionClick();
                    final wasBleeding = s.isBleeding(d);
                    notifier.togglePeriodDay(d);
                    showLaineToast(
                      context,
                      wasBleeding ? 'Removed period on ${fmtDay(d)}' : 'Marked period on ${fmtDay(d)}',
                      actionLabel: 'Undo',
                      onAction: () => notifier.togglePeriodDay(d),
                    );
                  } else {
                    HapticFeedback.selectionClick();
                    notifier.select(d);
                  }
                },
              ),
              const SizedBox(height: 10),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Wrap(spacing: 14, runSpacing: 6, children: [
                  _Legend(swatch: _Swatch.solid(c.roseSolid), label: 'Period'),
                  _Legend(swatch: _Swatch.dashed(c.rose, c.predictedFill), label: 'Predicted'),
                  if (showFertile) _Legend(swatch: _Swatch.bar(c.sage), label: 'Likely fertile'),
                  if (s.showIntimacy) _Legend(swatch: _Swatch.dot(c.mauve), label: 'Intimacy'),
                  _Legend(swatch: _Swatch.dot(c.isDusk ? c.peach : c.peachInk), label: 'Symptoms'),
                ]),
              ),
              if (showFertile)
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
                  child: Text('Fertile days are estimates, not birth control.',
                      key: const ValueKey('cal-not-contraception'), style: TextStyle(fontSize: 13, color: c.mute)),
                ),
              const SizedBox(height: 14),
              PillButton(
                key: const ValueKey('calendar-edit'),
                label: _edit ? 'Done' : 'Edit period dates',
                icon: _edit ? Icons.check : Icons.edit_calendar_outlined,
                kind: _edit ? PillKind.solid : PillKind.line,
                onPressed: () {
                  if (_edit) notifier.showToast('Period dates saved');
                  setState(() => _edit = !_edit);
                },
              ),
            ]),
          ),
        ),
        if (!_edit) ...[
          const SizedBox(height: 12),
          LaineCard(
            key: const ValueKey('calendar-day'),
            tone: s.isBleeding(sel)
                ? Tone.rose
                : showFertile && (p.fertile?.contains(sel) ?? false)
                    ? Tone.sage
                    : null,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Semantics(
                      header: true,
                      child: Text('${weekdayShort(sel)}, ${fmtDay(sel)}',
                          key: const ValueKey('calendar-selected'),
                          style: TextStyle(fontFamily: LaineType.display, fontSize: 20, fontWeight: FontWeight.w700, color: c.ink)),
                    ),
                    if (dayStatus(day: sel, today: today, starts: s.starts, isBleeding: s.isBleeding, predicted: live ? p.next : null, fertile: showFertile ? p.fertile : null)
                        case final st?)
                      Text(sel == today ? 'Today · $st' : st,
                          key: const ValueKey('calendar-status'), style: TextStyle(fontSize: 14, height: 1.35, color: c.mute))
                    else if (sel == today)
                      Text('Today', style: TextStyle(fontSize: 14, color: c.mute)),
                  ]),
                ),
                if (sel <= today)
                  PillButton(
                    key: const ValueKey('calendar-log'),
                    label: 'Log',
                    icon: Icons.add,
                    semanticsLabel: 'Log for ${fmtDay(sel)}',
                    onPressed: () => showLogger(context, day: sel),
                  ),
              ]),
              const SizedBox(height: 12),
              _DayChips(chips: dayChips(s.logs[sel], s.showIntimacy ? s.intimacyOn(sel) : const [])),
            ]),
          ),
          if (live && !p.pill && !(p.cycleDay != null && isLongGap(p.cycleDay, p.typical))) ...[
            const SizedBox(height: 12),
            _NextPeriods(windows: nextWindows(p)),
          ],
        ],
      ],
    );
  }
}

class _MonthButton extends StatelessWidget {
  const _MonthButton({required this.icon, required this.label, required this.onTap});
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

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.today,
    required this.selected,
    required this.edit,
    required this.isBleeding,
    required this.predicted,
    required this.fertile,
    required this.intimacyDays,
    required this.symptomDays,
    required this.onTap,
  });

  final DateTime month;
  final int today;
  final int selected;
  final bool edit;
  final bool Function(int day) isBleeding;
  final DayRange? predicted;
  final DayRange? fertile;
  final Set<int> intimacyDays;
  final Set<int> symptomDays;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final first = dayOf(month);
    final lead = (month.weekday + 6) % 7;
    final nDays = DateTime.utc(month.year, month.month + 1, 0).day;
    final cells = <int?>[...List<int?>.filled(lead, null), for (var i = 0; i < nDays; i++) first + i];
    final rows = (cells.length / 7).ceil();
    return Column(children: [
      for (var r = 0; r < rows; r++)
        Row(children: [
          for (var k = 0; k < 7; k++)
            Expanded(
              child: () {
                final i = r * 7 + k;
                final d = i < cells.length ? cells[i] : null;
                if (d == null) return const SizedBox(height: 52);
                final logged = isBleeding(d);
                return _CalDay(
                  key: ValueKey('cal-$d'),
                  day: d,
                  today: today,
                  selected: d == selected && !edit,
                  edit: edit,
                  logged: logged,
                  predicted: predicted != null && predicted!.contains(d) && !logged && d >= today,
                  // Logged bleeding days stay clean: no fertile underline on top of a period.
                  fertile: !logged && (fertile?.contains(d) ?? false),
                  intimacy: intimacyDays.contains(d),
                  symptoms: symptomDays.contains(d),
                  // Days in a row read as one stretch, not as separate dots.
                  joinLeft: logged && k > 0 && isBleeding(d - 1),
                  joinRight: logged && k < 6 && isBleeding(d + 1),
                  fertileLeft: k > 0 && (fertile?.contains(d - 1) ?? false) && !isBleeding(d - 1),
                  fertileRight: k < 6 && (fertile?.contains(d + 1) ?? false) && !isBleeding(d + 1),
                  onTap: () => onTap(d),
                );
              }(),
            ),
        ]),
    ]);
  }
}

class _CalDay extends StatelessWidget {
  const _CalDay({
    super.key,
    required this.day,
    required this.today,
    required this.selected,
    required this.edit,
    required this.logged,
    required this.predicted,
    required this.fertile,
    required this.intimacy,
    required this.symptoms,
    required this.joinLeft,
    required this.joinRight,
    required this.fertileLeft,
    required this.fertileRight,
    required this.onTap,
  });

  final int day, today;
  final bool selected, edit, logged, predicted, fertile, intimacy, symptoms, joinLeft, joinRight, fertileLeft, fertileRight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final future = day > today;
    final disabled = edit && future;
    final numColor = logged
        ? c.onRose
        : predicted
            ? c.predictedInk
            : (disabled ? c.mute : c.ink);
    final label = '${fmtDay(day)}${logged ? ', period' : predicted ? ', predicted period' : ''}'
        '${fertile ? ', likely fertile' : ''}${intimacy ? ', intimacy' : ''}${symptoms ? ', symptoms' : ''}'
        '${disabled ? ', future date cannot be marked' : ''}';
    Widget circle = Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        // The selected day sits in the middle of the ball of yarn, so it needs its own ground.
        color: logged ? c.roseSolid : (predicted ? c.predictedFill : (selected ? c.bg : null)),
        border: day == today && !logged
            ? Border.all(color: c.roseSolid, width: 2)
            : (edit && !future && !logged ? Border.all(color: c.inputBorder.withValues(alpha: 0.6)) : null),
      ),
      padding: const EdgeInsets.all(2),
      // Shrinks with very large system text instead of wrapping "15" out of the circle.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text('${dayOfMonth(day)}',
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontSize: 15,
              fontWeight: predicted ? FontWeight.w700 : FontWeight.w600,
              color: numColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            )),
      ),
    );
    if (predicted) circle = CustomPaint(foregroundPainter: DashedCirclePainter(c.rose, strokeWidth: 1.8, dashes: 14), child: circle);
    // The selected day is the ball of yarn, as on the Today dial. The day keeps its own look in
    // the middle, so a period or predicted day still reads as one.
    if (selected) {
      circle = CustomPaint(
        key: const ValueKey('cal-selected-ring'),
        painter: const _BallPainter(),
        child: Padding(padding: const EdgeInsets.all(6), child: SizedBox(width: 34, height: 34, child: Transform.scale(scale: 0.94, child: circle))),
      );
    }
    return Semantics(
      button: !disabled,
      enabled: !disabled,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: disabled ? null : onTap,
      child: LaineFocusable(
        enabled: !disabled,
        onActivate: disabled ? null : onTap,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: disabled ? null : onTap,
          child: Opacity(
            opacity: disabled ? 0.38 : 1,
            child: Container(
              height: 52,
              margin: const EdgeInsets.symmetric(vertical: 1),
              child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                // Bars reach half a pixel into the next cell, so a stretch of days shows no seams.
                if (joinLeft || joinRight)
                  Positioned.fill(
                    left: joinLeft ? -0.5 : 0,
                    right: joinRight ? -0.5 : 0,
                    bottom: 4,
                    child: Center(
                      child: SizedBox(
                        height: 34,
                        child: Row(children: [
                          Expanded(child: ColoredBox(color: joinLeft ? c.roseSolid : c.roseSolid.withValues(alpha: 0), child: const SizedBox.expand())),
                          Expanded(child: ColoredBox(color: joinRight ? c.roseSolid : c.roseSolid.withValues(alpha: 0), child: const SizedBox.expand())),
                        ]),
                      ),
                    ),
                  ),
                if (fertile)
                  Positioned.fill(
                    left: fertileLeft ? -0.5 : 0,
                    right: fertileRight ? -0.5 : 0,
                    bottom: 4,
                    child: Center(
                      child: Container(
                        height: 34,
                        decoration: BoxDecoration(
                          color: c.sageTint,
                          borderRadius: BorderRadius.horizontal(
                            left: Radius.circular(fertileLeft ? 0 : 17),
                            right: Radius.circular(fertileRight ? 0 : 17),
                          ),
                        ),
                      ),
                    ),
                  ),
                Padding(padding: const EdgeInsets.only(bottom: 4), child: circle),
                if (fertile)
                  Positioned(
                    bottom: 2,
                    child: Container(width: 18, height: 3, decoration: BoxDecoration(color: c.sage, borderRadius: BorderRadius.circular(2))),
                  ),
                Positioned(
                  top: 3,
                  right: 3,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (intimacy) _dot(c.mauve),
                    if (symptoms) _dot(c.isDusk ? c.peach : c.peachInk),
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
        width: 6,
        height: 6,
        margin: const EdgeInsets.only(left: 2),
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );
}

class _BallPainter extends CustomPainter {
  const _BallPainter();

  @override
  void paint(Canvas canvas, Size size) => paintYarn(canvas, size.center(Offset.zero), size.shortestSide / 2);

  @override
  bool shouldRepaint(_BallPainter old) => false;
}

/// The next three expected periods. Each dashed bar is as long as its range, so it is plain to
/// see that dates further away are less certain.
class _NextPeriods extends StatelessWidget {
  const _NextPeriods({required this.windows});
  final List<PredictedWindow> windows;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final longest = windows.map((w) => w.hi - w.lo + 1).reduce((a, b) => a > b ? a : b);
    return LaineCard(
      key: const ValueKey('next-periods'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const CardTitle('Next periods', sub: 'A longer bar means the date is less certain.'),
        for (final (i, w) in windows.indexed)
          Semantics(
            key: ValueKey('next-period-$i'),
            label: 'Around ${fmtDay(w.mid)}, likely between ${fmtDay(w.lo)} and ${fmtDay(w.hi)}',
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text.rich(
                  TextSpan(text: fmtDay(w.mid), children: [
                    TextSpan(text: '  ${fmtRange(w.lo, w.hi)}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.mute)),
                  ]),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink),
                ),
                const SizedBox(height: 6),
                FractionallySizedBox(
                  widthFactor: (w.hi - w.lo + 1) / longest,
                  child: SizedBox(height: 14, width: double.infinity, child: CustomPaint(painter: _RangePainter(c.rose, c.roseTint))),
                ),
              ]),
            ),
          ),
      ]),
    );
  }
}

class _RangePainter extends CustomPainter {
  const _RangePainter(this.line, this.fill);
  final Color line, fill;

  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius((Offset.zero & size).deflate(1), Radius.circular(size.height / 2));
    canvas.drawRRect(r, Paint()..color = fill);
    final pen = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;
    for (final m in (Path()..addRRect(r)).computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 9) {
        canvas.drawPath(m.extractPath(d, d + 5), pen);
      }
    }
  }

  @override
  bool shouldRepaint(_RangePainter old) => old.line != line || old.fill != fill;
}

class _Swatch extends StatelessWidget {
  const _Swatch._(this.kind, this.color, [this.fill]);
  factory _Swatch.solid(Color c) => _Swatch._('solid', c);
  factory _Swatch.dashed(Color c, Color fill) => _Swatch._('dashed', c, fill);
  factory _Swatch.bar(Color c) => _Swatch._('bar', c);
  factory _Swatch.dot(Color c) => _Swatch._('dot', c);
  final String kind;
  final Color color;
  final Color? fill;

  @override
  Widget build(BuildContext context) => switch (kind) {
        'solid' => Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        'dashed' => CustomPaint(
            foregroundPainter: DashedCirclePainter(color, strokeWidth: 1.4, dashes: 8),
            child: Container(width: 12, height: 12, decoration: BoxDecoration(color: fill, shape: BoxShape.circle)),
          ),
        'bar' => Container(width: 16, height: 3, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
        _ => Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      };
}

class _Legend extends StatelessWidget {
  const _Legend({required this.swatch, required this.label});
  final Widget swatch;
  final String label;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        swatch,
        const SizedBox(width: 6),
        // Flexible so a legend label wraps instead of overflowing at very large text sizes.
        Flexible(child: Text(label, style: TextStyle(fontSize: 13, color: context.laine.ink))),
      ]);
}

class _DayChips extends StatelessWidget {
  const _DayChips({required this.chips});
  final List<DayChip> chips;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    if (chips.isEmpty) {
      return Text('Nothing logged this day.', key: const ValueKey('nothing-logged'), style: TextStyle(fontSize: 15, color: c.mute));
    }
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final ch in chips)
        Container(
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(color: c.tintFor(ch.tone), borderRadius: BorderRadius.circular(10)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            CatalogIcon(ch.icon, size: 16, color: c.inkFor(ch.tone)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(ch.label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.inkFor(ch.tone))),
            ),
          ]),
        ),
    ]);
  }
}
