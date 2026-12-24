import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../engine/copy.dart';
import '../engine/log_feedback.dart';
import '../engine/models.dart';
import '../engine/rules.dart' show Flag, RulesInput, pregnancyWeek, redFlags;
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'ask_sheet.dart';
import 'companion.dart';
import 'today_screen.dart' show CrisisCard;
import 'widgets.dart';

/// Red flags as of [day]: today's flags, or for another date only what was logged up to it.
List<Flag> flagsOn(TodayModel m, int day) {
  if (day == m.today) return m.flags;
  final s = m.snapshot;
  final p = m.prediction;
  final pastStarts = [for (final x in s.starts) if (x <= day) x];
  final monthsSinceLast = pastStarts.isEmpty ? 0 : math.max(0, (day - pastStarts.last) ~/ 30);
  return redFlags(RulesInput(
    today: day,
    mode: s.mode,
    logs: s.logs.values.where((l) => l.day <= day).toList(),
    intimacy: s.showIntimacy ? s.intimacy.where((x) => x.day <= day).toList() : const [],
    pills: s.pills.where((x) => x.day <= day).toList(),
    fertile: p.fertile,
    prediction: p,
    cycleLengths: m.cycleLengths,
    monthsSinceLastPeriod: monthsSinceLast,
  ));
}

/// The Laine Check-In for [day], or null when nothing meaningful was logged.
CheckIn? checkInFor(TodayModel m, int day) {
  final s = m.snapshot;
  final log = s.logs[day];
  final intim = s.showIntimacy ? s.intimacyOn(day).lastOrNull : null;
  if (log == null && intim == null) return null;
  final p = m.prediction;
  final phase = p.live && !p.pill ? uiPhase(day: day, starts: s.starts, isBleeding: s.isBleeding, p: p) : null;
  final flags = flagsOn(m, day);
  return buildCheckIn(CheckInInput(
    log: log ?? DayLog(day: day),
    intimacy: intim,
    mode: s.mode,
    phase: phase,
    pregnancyWeek: s.mode == LifeMode.pregnant && s.lmpDay != null ? pregnancyWeek(s.lmpDay!, day) : null,
    history: s.logs,
    starts: s.starts,
    flags: flags,
    method: s.method,
  ));
}

Future<void> showCheckInSheet(BuildContext context, CheckIn check) => showLaineSheet<void>(
      context,
      title: 'Laine Check-In',
      scroll: false,
      builder: (_) => CheckInView(check: check),
    );

class CheckInView extends StatelessWidget {
  const CheckInView({super.key, required this.check});
  final CheckIn check;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final body = TextStyle(fontSize: 15, height: 1.5, color: c.ink);
    final stackActions = MediaQuery.textScalerOf(context).scale(1) >= 1.5;
    Widget section(String title, IconData icon, Tone tone, Widget child, {Key? key}) => Padding(
          key: key,
          padding: const EdgeInsets.only(bottom: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CardTitle(title, icon: icon, tone: tone),
            child,
          ]),
        );

    final askBtn = PillButton(
      key: const ValueKey('checkin-ask'),
      label: 'Ask Laine about this',
      kind: PillKind.line,
      onPressed: () {
        final nav = Navigator.of(context);
        final ctx = nav.context;
        nav.pop();
        showAskSheet(ctx, query: check.askQuery);
      },
    );
    final doneBtn = PillButton(
      key: const ValueKey('checkin-done'),
      label: 'Done',
      onPressed: () => Navigator.of(context).pop(),
    );

    return StickyActions(
      actions: stackActions
          ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              doneBtn,
              const SizedBox(height: 8),
              askBtn,
            ])
          : Row(children: [
              Expanded(child: askBtn),
              const SizedBox(width: 10),
              Expanded(child: doneBtn),
            ]),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(children: [
            LaineCompanion(
              key: const ValueKey('checkin-companion'),
              mood: check.alerts.isEmpty ? CompanionMood.happy : CompanionMood.concerned,
              size: 60,
              // A small happy hop for a finished log; no bounce when something needs care.
              greet: check.alerts.isEmpty,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                check.alerts.isEmpty
                    ? 'Thanks for logging. Here is what your body may be telling you.'
                    : 'Thanks for telling me. A few things are worth a closer look.',
                style: TextStyle(fontSize: 15, height: 1.4, fontWeight: FontWeight.w600, color: c.ink),
              ),
            ),
          ]),
        ),
        // Crisis help is always first; other doctor checks come right after it.
        for (final a in check.alerts)
          Padding(
            key: ValueKey('checkin-alert-${a.id}'),
            padding: const EdgeInsets.only(bottom: 12),
            child: a.crisis
                ? const CrisisCard()
                : LaineCard(
                    tone: Tone.rose,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const CardTitle('Worth checking with a doctor', icon: Icons.medical_services_outlined),
                      Text(a.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
                      Text(a.body, style: body),
                      if (a.inReport)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text('Saved to your OB-GYN report', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.roseInk)),
                        ),
                    ]),
                  ),
          ),
        section('Why you might feel this way', Icons.eco_outlined, Tone.sage, Text(check.why, key: const ValueKey('checkin-why'), style: body)),
        if (check.pattern != null)
          section('Your personal pattern', Icons.insights_outlined, Tone.mauve,
              Text(check.pattern!, key: const ValueKey('checkin-pattern'), style: body)),
        section(
          'Helpful right now',
          Icons.lightbulb_outline,
          Tone.peach,
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final t in check.tips)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 8, right: 10),
                    child: Container(width: 6, height: 6, decoration: BoxDecoration(color: c.isDusk ? c.peach : c.peachInk, shape: BoxShape.circle)),
                  ),
                  Expanded(child: Text(t, style: body)),
                ]),
              ),
          ]),
          key: const ValueKey('checkin-tips'),
        ),
        Text(checkInFooter, textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.mute)),
      ]),
    );
  }
}
