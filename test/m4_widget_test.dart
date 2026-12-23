// Milestone 4 widget tests: Today/Calendar/Insights QA fixes, Check-In, Ask typing reveal,
// visualizers, You navigation, Partner dashboard, onboarding and the Flo wizard.
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/app.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/engine/copy.dart';
import 'package:laine/engine/log_feedback.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/partner.dart';
import 'package:laine/engine/visuals.dart';
import 'package:laine/state/partner_state.dart';
import 'package:laine/state/session.dart';
import 'package:laine/theme/laine_theme.dart';
import 'package:laine/ui/ask_sheet.dart';
import 'package:laine/ui/check_in_sheet.dart';
import 'package:laine/ui/partner_screens.dart';
import 'package:laine/ui/report_sheet.dart';
import 'package:laine/ui/shell.dart';
import 'package:laine/ui/today_screen.dart' show CrisisCard;
import 'package:laine/ui/visualizers.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

VaultSnapshot bleeding(int days, {Map<int, DayLog> extra = const {}}) {
  final base = regularSnapshot();
  final start = today - days + 1;
  final logs = {for (final e in base.logs.entries) if (e.key < start - 10) e.key: e.value};
  for (var d = start; d <= today; d++) {
    logs[d] = DayLog(day: d, flow: FlowLevel.medium);
  }
  logs.addAll(extra);
  return VaultSnapshot(starts: [...base.starts.where((s) => s < start - 10), start], logs: logs);
}

final Set<IconData> _hearts = {Icons.favorite, Icons.favorite_border, Icons.heart_broken, Icons.volunteer_activism};
Finder _heartIcons() => find.byWidgetPredicate((w) => w is Icon && _hearts.contains(w.icon), skipOffstage: false);

Future<void> pumpBox(WidgetTester tester, Widget child, {double width = 390, double height = 1600, bool reduceMotion = false}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = Size(width * 3, height * 3);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      todayProvider.overrideWithValue(today),
      sessionProvider.overrideWith(() => FakeSession(unlocked(regularSnapshot()))),
    ],
    child: MaterialApp(
      theme: LaineTheme.of(dusk: false),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
          child: Scaffold(body: SingleChildScrollView(padding: const EdgeInsets.all(16), child: child)),
        ),
      ),
    ),
  ));
}

class FakeViewer extends PartnerViewerNotifier {
  FakeViewer(this.initial);
  final PartnerViewerState initial;
  @override
  PartnerViewerState build() => initial;
  @override
  Future<void> refresh() async {}
  @override
  Future<void> toggleCheck(int index, int t) async {
    final next = {...state.checked};
    if (!next.remove(index)) next.add(index);
    state = state.copyWith(checked: next, checkDay: t);
  }
}

void main() {
  group('M3 QA fixes on screen', () {
    testWidgets('Today on day 9 of bleeding: no tapering copy, no repeated day, no "Cycle science" badge', (tester) async {
      await pumpShell(tester, bleeding(9), size: const Size(390, 2600));
      expect(find.text('Day 9 of bleeding'), findsOneWidget);
      expect(find.text('A longer period'), findsOneWidget);
      expect(find.text(prolongedBleedCopy), findsOneWidget);
      expect(find.textContaining('usually eases'), findsNothing);
      expect(find.textContaining('Period · Day'), findsNothing);
      expect(find.text('Cycle science · Offline'), findsNothing);
      expect(find.textContaining('See how'), findsOneWidget);
      expect(find.byKey(const ValueKey('watch-cycle')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('No "Likely fertile" underline on days with logged bleeding (week strip and calendar)', (tester) async {
      final handle = tester.ensureSemantics();
      final base = regularSnapshot();
      final fertile = TodayModel.from(base, today).prediction.fertile!;
      final spot = fertile.lo + 1;
      final snap = VaultSnapshot(starts: base.starts, logs: {...base.logs, spot: DayLog(day: spot, flow: FlowLevel.medium)});
      final model = TodayModel.from(snap, today);
      expect(model.prediction.fertile!.contains(spot), isTrue);
      await pumpShell(tester, snap);
      String label(int d) => tester.getSemantics(find.byKey(ValueKey('cal-$d'))).label;
      await tester.tap(find.byKey(const ValueKey('nav-calendar')));
      await tester.pumpAndSettle();
      expect(label(spot), isNot(contains('likely fertile')));
      expect(label(spot), contains(', period'));
      final other = model.prediction.fertile!.hi;
      if (other != spot && !snap.isBleeding(other) && find.byKey(ValueKey('cal-$other')).evaluate().isNotEmpty) {
        expect(label(other), contains('likely fertile'));
      }
      handle.dispose();
    });

    testWidgets('Insights with 0 complete cycles: "—", "Learning" and one warm progress card', (tester) async {
      final snap = VaultSnapshot(starts: [today - 5], logs: {for (var d = today - 5; d < today - 1; d++) d: DayLog(day: d, flow: FlowLevel.medium)});
      await pumpShell(tester, snap, size: const Size(390, 2400));
      await tester.tap(find.byKey(const ValueKey('nav-insights')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const ValueKey('avg-cycle')), matching: find.text('—')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('avg-cycle')), matching: find.textContaining('29d')), findsNothing);
      expect(tester.widget<Text>(find.byKey(const ValueKey('regularity'))).textSpan!.toPlainText(), 'Learning');
      expect(find.byKey(const ValueKey('rhythm-progress')), findsOneWidget);
      expect(find.text('0 of 2 cycles logged'), findsOneWidget);
      expect(find.text('Log two periods to see your first cycle.'), findsNothing);
      expect(find.text('Keep logging. Patterns appear after a few cycles.'), findsNothing);
      expect(find.textContaining('Rate your mood daily'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('insights-flo')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('flo-path-quick')), findsOneWidget);
      expect(find.byKey(const ValueKey('flo-path-file')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Doctor report: Share PDF, Save PDF and Copy text, with the short footer', (tester) async {
      await pumpShell(tester, regularSnapshot(), size: const Size(390, 2400));
      showReportSheet(tester.element(find.byType(HomeShell)));
      await tester.pumpAndSettle();
      expect(find.text('Share PDF'), findsOneWidget);
      expect(find.text('Save PDF'), findsOneWidget);
      expect(find.text('Copy text'), findsOneWidget);
      expect(find.text('Save / Share PDF'), findsNothing);
      expect(find.text('Save to Files'), findsNothing);
      expect(find.text('Created privately on your phone.'), findsOneWidget);
    });
  });

  group('Laine Check-In', () {
    testWidgets('Today shows logged chips and a "Today\'s check-in" pill that opens the readout', (tester) async {
      final base = regularSnapshot(endOffset: 25);
      final snap = VaultSnapshot(starts: base.starts, logs: {...base.logs, today: DayLog(day: today, symptoms: const ['Bloating', 'Irritable'])});
      await pumpShell(tester, snap, size: const Size(390, 2400));
      expect(find.byKey(const ValueKey('logged-today')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('logged-today')), matching: find.text('Bloating')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('todays-checkin')));
      await tester.pumpAndSettle();
      expect(find.text('Why you might feel this way'), findsOneWidget);
      expect(find.text('Helpful right now'), findsOneWidget);
      expect(find.text(checkInFooter), findsOneWidget);
      expect(find.byKey(const ValueKey('checkin-ask')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('checkin-done')));
      await tester.pumpAndSettle();
      expect(find.text('Why you might feel this way'), findsNothing);
    });

    testWidgets('Crisis help is the first thing in the check-in', (tester) async {
      final check = buildCheckIn(CheckInInput(
        log: DayLog(day: today, selfHarm: true, flooding: true, flow: FlowLevel.heavy),
        mode: LifeMode.cycling,
      ))!;
      await pumpBox(tester, CheckInView(check: check), width: 360);
      final crisis = tester.getRect(find.byType(CrisisCard));
      final flood = tester.getRect(find.byKey(const ValueKey('checkin-alert-flooding')));
      final why = tester.getRect(find.byKey(const ValueKey('checkin-why')));
      expect(crisis.top, lessThan(flood.top));
      expect(flood.bottom, lessThanOrEqualTo(why.top));
      expect(find.text('Saved to your OB-GYN report'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Ask Laine typing reveal', () {
    setUp(rootBundle.clear);

    Future<void> open(WidgetTester tester) async {
      await pumpShell(tester, regularSnapshot(), size: const Size(390, 2400));
      showAskSheet(tester.element(find.byType(HomeShell)));
      await tester.pumpAndSettle();
      for (var i = 0; i < 40 && find.byKey(const ValueKey('chat-ready')).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
    }

    testWidgets('Header, 4–5 starter chips, a compact More topics strip, and answered chips collapse', (tester) async {
      await open(tester);
      expect(find.text('Private · Stays on this phone'), findsOneWidget);
      final greeting = find.byKey(const ValueKey('bot-0'));
      final chips = find.descendant(of: greeting, matching: find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('chat-option-')));
      final inStrip = find.descendant(of: find.byKey(const ValueKey('chat-more-topics')), matching: find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('chat-option-')));
      final starters = chips.evaluate().length - inStrip.evaluate().length;
      expect(starters, inInclusiveRange(4, 5));
      await tester.ensureVisible(find.byKey(const ValueKey('chat-option-I missed a birth control pill')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('chat-option-I missed a birth control pill')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-more-topics')), findsNothing, reason: 'old choices collapse');
      expect(find.byKey(const ValueKey('chat-option-My period is late')), findsNothing);
      expect(find.byKey(const ValueKey('chat-option-1 pill')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('chat-option-1 pill')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-option-1 pill')), findsNothing);
      expect(find.byKey(const ValueKey('chat-option-I also had unprotected sex')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('The reveal is finite: it runs, completes within ~850 ms and stops; tapping finishes it', (tester) async {
      await open(tester);
      await tester.ensureVisible(find.byKey(const ValueKey('chat-option-I missed a birth control pill')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('chat-option-I missed a birth control pill')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.hasRunningAnimations, isTrue);
      expect(find.textContaining('How many active pills were missed?'), findsNothing, reason: 'still typing');
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('How many active pills were missed?'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse, reason: 'no idle animation once typed');

      await tester.tap(find.byKey(const ValueKey('chat-option-2 or more pills')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      await tester.tap(find.byKey(const ValueKey('bot-4')), warnIfMissed: false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.textContaining('Missing 2 or more pills can lower your protection'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('Reduced motion and Crisis Help render instantly', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await open(tester);
      await tester.ensureVisible(find.byKey(const ValueKey('chat-option-I missed a birth control pill')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('chat-option-I missed a birth control pill')));
      await tester.pump();
      expect(find.textContaining('How many active pills were missed?'), findsOneWidget);
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('chat-input')), 'gusto kong saktan ang sarili');
      await tester.tap(find.byKey(const ValueKey('chat-send')));
      await tester.pump();
      expect(find.byType(CrisisCard), findsOneWidget, reason: 'no typing delay for crisis help');
      await tester.pumpAndSettle();
    });
  });

  group('Visualizers', () {
    for (final width in [360.0, 412.0]) {
      testWidgets('See your cycle paints without overflow at ${width.toInt()} px and 1.2x text', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpBox(tester, const CycleVisualizer(initialDay: 3, length: 28), width: width);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.textContaining('Day 3 ·'), findsOneWidget);
        expect(tester.hasRunningAnimations, isFalse, reason: 'idle until Play');
        await tester.drag(find.byKey(const ValueKey('cycle-slider')), const Offset(120, 0));
        await tester.pumpAndSettle();
        expect(find.textContaining('Day 3 ·'), findsNothing, reason: 'scrubber moves the picture');
        await tester.tap(find.byKey(const ValueKey('cycle-play')));
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.hasRunningAnimations, isTrue);
        await tester.pump(const Duration(seconds: 8));
        await tester.pumpAndSettle();
        expect(tester.hasRunningAnimations, isFalse, reason: 'stops cleanly at the end');
        expect(find.textContaining('Day 28 ·'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('How baby looks now: weeks 4–40, scrub and a finite Play growth', (tester) async {
      await pumpBox(tester, const BabyVisualizer(initialWeek: 10), width: 360);
      await tester.pumpAndSettle();
      expect(find.text('Week 10 · Size of a calamansi'), findsOneWidget);
      expect(find.textContaining('Educational guide only'), findsOneWidget);
      await tester.drag(find.byKey(const ValueKey('baby-slider')), const Offset(-400, 0));
      await tester.pumpAndSettle();
      expect(find.text('Week 4 · Size of a poppy seed'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('baby-play')));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.text('Week 40 · Size of a watermelon'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Reduced motion hides Play; painters render for every week', (tester) async {
      await pumpBox(tester, const BabyVisualizer(initialWeek: 20), reduceMotion: true);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('baby-play')), findsNothing);
      for (var w = 4; w <= 40; w += 4) {
        await pumpBox(tester, SizedBox(width: 200, height: 200, child: CustomPaint(painter: BabyVisualPainter(week: w.toDouble(), colors: LaineColors.dawn))));
        expect(tester.takeException(), isNull, reason: 'week $w');
      }
      expect(fetalWeek(10).fruit, 'calamansi');
    });

    testWidgets('Pregnancy Today shows the baby card that opens the visualizer', (tester) async {
      await pumpShell(tester, regularSnapshot(mode: LifeMode.pregnant, lmpDay: today - 70), size: const Size(390, 2600));
      expect(find.text('Week 10 · Size of a calamansi'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('baby-card')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('baby-canvas')), findsOneWidget);
      expect(_heartIcons(), findsNothing);
    });
  });

  group('Decluttered You tab', () {
    testWidgets('Four grouped rows open dedicated sub-screens', (tester) async {
      await pumpShell(tester, regularSnapshot(), size: const Size(390, 2400));
      await tester.tap(find.byKey(const ValueKey('nav-you')));
      await tester.pumpAndSettle();
      for (final k in ['you-group-health', 'you-group-partner', 'you-group-privacy', 'you-group-data']) {
        expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
      }
      expect(find.byKey(const ValueKey('discretion-card')), findsNothing, reason: 'no giant scroll wall');
      final expected = {
        'you-group-health': ['stage-cycling', 'condition-pcos'],
        'you-group-partner': ['partner-card', 'reminders-card'],
        'you-group-privacy': ['discretion-card', 'privacy-monitor', 'delete-everything'],
        'you-group-data': ['switch-from-flo-card', 'backup-card', 'updates-card'],
      };
      for (final e in expected.entries) {
        await tester.tap(find.byKey(ValueKey(e.key)));
        await tester.pumpAndSettle();
        for (final k in e.value) {
          expect(find.byKey(ValueKey(k)), findsOneWidget, reason: '${e.key} → $k');
        }
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('Privacy monitor: partner sync off and 0 bytes while unlinked', (tester) async {
      await pumpShell(tester, regularSnapshot(), size: const Size(390, 2400));
      await tester.tap(find.byKey(const ValueKey('nav-you')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('you-group-privacy')));
      await tester.pumpAndSettle();
      expect(find.text('Never (0 bytes)'), findsOneWidget);
      expect(find.text('Partner sync'), findsOneWidget);
      expect(find.text('Off'), findsWidgets);
    });

    testWidgets('Partner Mode without relay keys offers a full local preview', (tester) async {
      await pumpShell(tester, regularSnapshot(), size: const Size(390, 2400));
      await tester.tap(find.byKey(const ValueKey('nav-you')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('you-group-partner')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('partner-not-configured')), findsOneWidget);
      expect(find.byKey(const ValueKey('partner-link')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('partner-preview')));
      await tester.pumpAndSettle();
      expect(find.text('Partner View · Preview'), findsOneWidget);
      expect(find.byKey(const ValueKey('partner-hero')), findsOneWidget);
      expect(find.byKey(const ValueKey('partner-why')), findsOneWidget);
      expect(find.textContaining('nothing was sent'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Partner dashboard', () {
    for (final width in [360.0, 412.0]) {
      testWidgets('Live dashboard renders at ${width.toInt()} px and 1.2x text, with care banner and checklist', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final s = regularSnapshot(endOffset: 25);
        final m = TodayModel.from(s, today);
        final payload = buildPartnerPayload(
          PartnerSource(
            mode: LifeMode.cycling,
            today: today,
            prediction: m.prediction,
            starts: s.starts,
            isBleeding: s.isBleeding,
            todayLog: DayLog(day: today, symptoms: const ['Cramps', 'Irritable']),
            careSignal: CareSignal.comfortFood,
          ),
          const PartnerScopes(),
        );
        final view = PartnerView.fromPayload(payload);
        tester.view.devicePixelRatio = 3;
        tester.view.physicalSize = Size(width * 3, 2600 * 3);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(ProviderScope(
          overrides: [
            todayProvider.overrideWithValue(today),
            partnerViewerProvider.overrideWith(() => FakeViewer(PartnerViewerState(loaded: true, linked: true, view: view, syncedAt: DateTime(2026, 12, 16, 9)))),
          ],
          child: MaterialApp(theme: LaineTheme.of(dusk: false), home: const PartnerHome()),
        ));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Late luteal'), findsOneWidget);
        expect(find.text('She shared: Craving comfort food'), findsOneWidget);
        expect(find.text('Why she might feel this way today'), findsOneWidget);
        expect(find.textContaining('not about you'), findsOneWidget);
        for (var i = 0; i < 3; i++) {
          expect(find.byKey(ValueKey('partner-support-$i')), findsOneWidget);
        }
        expect(find.byKey(const ValueKey('partner-coming')), findsOneWidget);
        expect(find.textContaining('Next period window starts'), findsOneWidget);
        expect(find.byKey(const ValueKey('partner-remind')), findsOneWidget);
        expect(find.byKey(const ValueKey('partner-guides')), findsOneWidget);
        expect(_heartIcons(), findsNothing);
        await tester.tap(find.byKey(const ValueKey('partner-support-0')));
        await tester.pumpAndSettle();
        expect(find.descendant(of: find.byKey(const ValueKey('partner-support-0')), matching: find.byIcon(Icons.check_circle)), findsOneWidget);
      });
    }

    testWidgets('Code entry screen for a partner who is not linked yet', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          todayProvider.overrideWithValue(today),
          partnerViewerProvider.overrideWith(() => FakeViewer(const PartnerViewerState(loaded: true))),
        ],
        child: MaterialApp(theme: LaineTheme.of(dusk: false), home: const PartnerHome()),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('partner-code-input')), findsOneWidget);
      expect(find.byKey(const ValueKey('partner-claim')), findsOneWidget);
      expect(find.text("Enter your partner's invite code"), findsOneWidget);
    });

    testWidgets('Linked partner sees her Care Signal strip on Today', (tester) async {
      await pumpBox(tester, const CareSignalStrip());
      final strip = find.descendant(of: find.byKey(const ValueKey('care-strip')), matching: find.byType(Scrollable));
      for (final c in CareSignal.values) {
        await tester.scrollUntilVisible(find.byKey(ValueKey('care-${c.name}')), 120, scrollable: strip);
        expect(find.byKey(ValueKey('care-${c.name}')), findsOneWidget, reason: c.label);
      }
    });
  });

  group('First run', () {
    testWidgets('Welcome → life stage → history → PIN, or "I\'m a partner"', (tester) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          sessionProvider.overrideWith(() => FakeSession(const SessionState(phase: SessionPhase.setup))),
          todayProvider.overrideWithValue(today),
        ],
        child: const LaineApp(),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Private by design. Stored only on this phone.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('onboarding-track')));
      await tester.pumpAndSettle();
      expect(find.text('Step 2 of 4'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('onboarding-stage-ttc')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('onboarding-next')));
      await tester.pumpAndSettle();
      expect(find.text('Add your history'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('onboarding-flo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('flo-path-quick')));
      await tester.pumpAndSettle();
      final day = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value == 'flo-day-${today - 3}');
      await tester.ensureVisible(day);
      await tester.tap(day);
      await tester.pumpAndSettle();
      expect(find.textContaining('1 period: '), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('flo-quick-save')));
      await tester.tap(find.byKey(const ValueKey('flo-quick-save')));
      await tester.pumpAndSettle();
      expect(find.text('History ready'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('onboarding-continue')));
      await tester.pumpAndSettle();
      expect(find.text('Create a 6-digit PIN'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('setup-back')));
      await tester.pumpAndSettle();
      expect(find.text('Add your history'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('onboarding-back')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('onboarding-back')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('onboarding-partner')));
      await tester.pumpAndSettle();
      // Partner-only mode now sets a PIN before entering the invite code.
      expect(find.text('Create a 6-digit PIN'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('setup-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('onboarding-track')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
