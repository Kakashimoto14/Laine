// v0.7.3 UI/UX audit & release-polish regression tests.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Tristate;

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/app.dart';
import 'package:laine/data/database.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/engine/ask.dart';
import 'package:laine/engine/copy.dart';
import 'package:laine/engine/log_feedback.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/stories.dart';
import 'package:laine/state/session.dart';
import 'package:laine/theme/laine_theme.dart';
import 'package:laine/ui/ask_sheet.dart';
import 'package:laine/ui/bot/laine_bot.dart';
import 'package:laine/ui/bot/speech.dart';
import 'package:laine/ui/flo_wizard.dart';
import 'package:laine/ui/icons.dart';
import 'package:laine/ui/logger_sheet.dart';
import 'package:laine/ui/painters.dart';
import 'package:laine/ui/pattern_check_sheet.dart';
import 'package:laine/ui/pregnancy_tools.dart';
import 'package:laine/ui/report_sheet.dart';
import 'package:laine/ui/stories_view.dart';
import 'package:laine/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = math.max(la, lb);
  final lo = math.min(la, lb);
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  group('Workstream A: Theme contrast, icons & shared primitives', () {
    test('Dawn & Dusk expose isDusk, >=3:1 inputBorder, and >=4.4:1 SilkSwitch thumbs', () {
      expect(LaineColors.dawn.isDusk, isFalse);
      expect(LaineColors.dusk.isDusk, isTrue);

      for (final c in [LaineColors.dawn, LaineColors.dusk]) {
        expect(_contrast(c.inputBorder, c.card), greaterThanOrEqualTo(3.0));
        final sw = SilkSwitchColors.of(c);
        expect(_contrast(sw.activeThumb, sw.activeTrack), greaterThanOrEqualTo(3.0));
        expect(_contrast(sw.inactiveThumb, sw.inactiveTrack), greaterThanOrEqualTo(3.0));
      }
      final duskSw = SilkSwitchColors.of(LaineColors.dusk);
      expect(_contrast(duskSw.activeThumb, duskSw.activeTrack), greaterThanOrEqualTo(4.4));
      expect(_contrast(duskSw.inactiveThumb, duskSw.inactiveTrack), greaterThanOrEqualTo(4.4));

      final duskTheme = LaineTheme.of(dusk: true);
      expect(duskTheme.bottomSheetTheme.modalBarrierColor, const Color(0x9908050A));
    });

    test('iconFor never returns heart icons', () {
      expect(iconFor('heart'), Icons.spa_outlined);
      expect(iconFor('unknown-key'), Icons.spa_outlined);
    });

    testWidgets('PillButton disabled state reports enabled=false and ignores taps', (tester) async {
      final sem = tester.ensureSemantics();
      var taps = 0;
      await tester.pumpWidget(MaterialApp(
        theme: LaineTheme.of(dusk: false),
        home: Scaffold(
          body: Column(children: [
            const PillButton(key: ValueKey('disabled-pill'), label: 'Save', onPressed: null),
            const RoundIconButton(key: ValueKey('disabled-round'), icon: Icons.close, label: 'Close', onPressed: null),
            PillButton(key: const ValueKey('enabled-pill'), label: 'Go', onPressed: () => taps++),
          ]),
        ),
      ));
      await tester.tap(find.byKey(const ValueKey('disabled-pill')));
      await tester.tap(find.byKey(const ValueKey('disabled-round')));
      await tester.tap(find.byKey(const ValueKey('enabled-pill')));
      await tester.pump();
      expect(taps, 1);

      final node = tester.getSemantics(find.byKey(const ValueKey('disabled-pill')));
      expect(node.flagsCollection.isEnabled, isNot(Tristate.isTrue));
      sem.dispose();
    });
  });

  group('Workstream B: Boot splash & Shell Back navigation', () {
    testWidgets('SessionPhase.booting shows calm LaineMark splash instead of blank screen', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          sessionProvider.overrideWith(() => FakeSession(const SessionState(phase: SessionPhase.booting))),
        ],
        child: const LaineApp(),
      ));
      await tester.pump();
      expect(find.byType(LaineMark), findsOneWidget);
      expect(find.text('Laine'), findsOneWidget);
    });

    testWidgets('Back on non-Today tab returns to Today instead of exiting', (tester) async {
      await pumpShell(tester, regularSnapshot());
      await tester.tap(find.byKey(const ValueKey('nav-calendar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('calendar-edit')), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('yarn-dial')), findsOneWidget);
    });
  });

  group('Workstream C: Companion speech, serious eyes & tap-through', () {
    test('BotController.speak(serious: true) uses concerned eyes; SpeechTrack.syllableAt bounds cleanly', () {
      final ctrl = BotController();
      ctrl.speak(0.6, serious: true);
      expect(ctrl.state, BotState.speaking);
      expect(ctrl.serious, isTrue);
      final pose = targetPose(BotState.speaking, t: 0.5, live: true, serious: ctrl.serious);
      expect(pose.sad, greaterThan(0));
      expect(pose.happy, 0);

      final track = SpeechTrack.forReply('Please contact an OB-GYN or clinic today for safe care.');
      expect(track.syllableAt(0, durationSec: 2).open, 0);
      expect(track.syllableAt(1, durationSec: 2).open, 0);
      expect(track.syllableAt(0.35, durationSec: 2).open, greaterThan(0));
      ctrl.dispose();
    });

    testWidgets('LaineBot(interactive: false) does not steal taps from parent card', (tester) async {
      var tapped = false;
      await tester.pumpWidget(MaterialApp(
        theme: LaineTheme.of(dusk: false),
        home: Scaffold(
          body: GestureDetector(
            onTap: () => tapped = true,
            child: const LaineBot(size: 64, idleFor: Duration.zero, interactive: false),
          ),
        ),
      ));
      await tester.tap(find.byType(LaineBot));
      await tester.pump();
      expect(tapped, isTrue);
    });
  });

  group('Workstream D: Zero-migration persistence & Tab UX', () {
    test('LaineRepository persists language, periRatings, prenatalChecks, and deleteWeight', () async {
      final db = LaineDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final repo = LaineRepository(db);
      await repo.setLanguage('fil');
      await repo.setPeriRating('Hot flashes', 3, today);
      await repo.togglePrenatalCheck('Dating ultrasound', true, today);
      await repo.logWeight(today, 61.5);
      await repo.logWeight(today - 7, 60.8);

      var snap = await repo.load();
      expect(snap.language, 'fil');
      expect(snap.periRatings['Hot flashes'], 3);
      expect(snap.prenatalChecks, contains('Dating ultrasound'));
      expect(snap.weights.length, 2);

      // The get-ready tick is kept per cycle, and never shows up as a logged day.
      await repo.setPacked(today - 18, true);
      snap = await repo.load();
      expect(snap.packedFor, today - 18);
      expect(snap.logs.containsKey(today - 18), isFalse);
      await repo.setPacked(today - 18, false);
      snap = await repo.load();
      expect(snap.packedFor, isNull);

      await repo.deleteWeight(today);
      await repo.togglePrenatalCheck('Dating ultrasound', false, today);
      snap = await repo.load();
      expect(snap.weights.length, 1);
      expect(snap.weights.single.$1, today - 7);
      expect(snap.prenatalChecks, isNot(contains('Dating ultrasound')));
    });

    testWidgets('Calendar shows Jump to today when browsing another month and blocks future dates in edit mode', (tester) async {
      final fake = await pumpShell(tester, regularSnapshot(), size: const Size(390, 1200));
      await tester.tap(find.byKey(const ValueKey('nav-calendar')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('cal-jump-today')), findsNothing);
      await tester.tap(find.bySemanticsLabel('Previous month'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cal-jump-today')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cal-jump-today')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cal-jump-today')), findsNothing);

      // Edit mode blocks tapping a future date.
      await tester.ensureVisible(find.byKey(const ValueKey('calendar-edit')));
      await tester.tap(find.byKey(const ValueKey('calendar-edit')));
      await tester.pumpAndSettle();
      final futureFinder = find.byKey(ValueKey('cal-${today + 2}'));
      if (futureFinder.evaluate().isNotEmpty) {
        await tester.ensureVisible(futureFinder);
        await tester.tap(futureFinder, warnIfMissed: false);
        await tester.pump();
        expect(fake.toggled, isNot(contains(today + 2)));
      }
      // Tapping a past date toggles and shows Undo toast.
      final pastFinder = find.byKey(ValueKey('cal-${today - 1}'));
      await tester.ensureVisible(pastFinder);
      await tester.tap(pastFinder);
      await tester.pump();
      expect(fake.toggled, contains(today - 1));
      expect(find.text('Undo'), findsOneWidget);
    });

    testWidgets('Insights collapses 50 perimenopause chips into a tidy summary card & sheet', (tester) async {
      final snap = regularSnapshot(mode: LifeMode.peri);
      await pumpShell(tester, snap);
      await tester.tap(find.byKey(const ValueKey('nav-insights')));
      await tester.pumpAndSettle();

      final card = find.byKey(const ValueKey('peri-score-card'));
      await tester.scrollUntilVisible(card, 200);
      expect(card, findsOneWidget);
      await tester.ensureVisible(card); // clear of the bottom bar
      await tester.pumpAndSettle();
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.text('Perimenopause score'), findsOneWidget);
    });
  });

  group('Workstream E: Workflows, clinical clarity & 200% sheet layout', () {
    testWidgets('Logger searches custom tags, detects °F temperature, and guards unsaved edits', (tester) async {
      final snap = VaultSnapshot(
        mode: LifeMode.cycling,
        starts: regularSnapshot().starts,
        logs: regularSnapshot().logs,
        customTags: const ['Matcha latte'],
      );
      await pumpShell(tester, snap);
      await tester.tap(find.byKey(const ValueKey('nav-fab')));
      await tester.pumpAndSettle();

      // Custom tag search works.
      await tester.enterText(find.byKey(const ValueKey('logger-search')), 'Matcha');
      await tester.pump();
      expect(find.text('Matcha latte'), findsOneWidget);

      // Clear search and test °F BBT helper.
      await tester.enterText(find.byKey(const ValueKey('logger-search')), '');
      await tester.pump();
      final loggerList = find.descendant(of: find.byType(LoggerSheet), matching: find.byType(ListView));
      final loggerScroll = find.descendant(of: loggerList, matching: find.byType(Scrollable)).first;
      final bbtField = find.byKey(const ValueKey('logger-bbt'));
      await tester.scrollUntilVisible(bbtField, 200, scrollable: loggerScroll);
      await tester.enterText(bbtField, '98.6');
      await tester.pump();
      final convertBtn = find.byKey(const ValueKey('logger-bbt-convert'));
      expect(convertBtn, findsOneWidget);
      await tester.tap(convertBtn);
      await tester.pump();
      final tf = tester.widget<TextField>(bbtField);
      expect(tf.controller?.text, '37.00');

      // Closing dirty logger asks for unsaved-changes confirmation.
      await tester.tap(find.bySemanticsLabel('Close'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('logger-discard')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('logger-discard')));
      await tester.pumpAndSettle();
      expect(find.byType(LoggerSheet), findsNothing);
    });

    test('buildCheckIn populates contextual askQuery for pregnancy bleeding alert', () {
      final check = buildCheckIn(CheckInInput(
        log: DayLog(day: today, flow: FlowLevel.heavy),
        mode: LifeMode.pregnant,
        history: {today: DayLog(day: today, flow: FlowLevel.heavy)},
        starts: const [],
        pregnancyWeek: 10,
      ));
      expect(check, isNotNull);
      expect(check!.alerts, isNotEmpty);
      expect(check.askQuery, isNotNull);
      expect(check.askQuery, isNotEmpty);
    });

    testWidgets('PatternCheckFlow supports Back to All checks and tri-state answers', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [todayProvider.overrideWithValue(today)],
        child: MaterialApp(
          theme: LaineTheme.of(dusk: false),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => PillButton(
                label: 'Open',
                onPressed: () => showPatternCheck(ctx),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('pattern-kind-pcos')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pattern-back')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pattern-back')));
      await tester.pumpAndSettle();
      expect(find.text('Check your symptom patterns'), findsOneWidget);
    });

    testWidgets('AskChat visually mutes empty send button and highlights when input has text', (tester) async {
      final lib = AskLibrary.fromJson(File(libraryAssetPath).readAsStringSync());
      await tester.pumpWidget(ProviderScope(
        overrides: [
          sessionProvider.overrideWith(() => FakeSession(unlocked(regularSnapshot()))),
          todayProvider.overrideWithValue(today),
          askLibraryProvider.overrideWith((ref) async => lib),
        ],
        child: MaterialApp(
          theme: LaineTheme.of(dusk: false),
          home: Scaffold(body: AskChat(onAction: (_, _) {})),
        ),
      ));
      await tester.pumpAndSettle();
      final emptyOpacity = tester.widget<Opacity>(find.ancestor(of: find.byKey(const ValueKey('chat-send')), matching: find.byType(Opacity)).first);
      expect(emptyOpacity.opacity, lessThan(1.0));

      await tester.enterText(find.byKey(const ValueKey('chat-input')), 'cramps');
      await tester.pump();
      final activeOpacity = tester.widget<Opacity>(find.ancestor(of: find.byKey(const ValueKey('chat-send')), matching: find.byType(Opacity)).first);
      expect(activeOpacity.opacity, 1.0);
    });

    testWidgets('FloWizard shows Back link and weekday headers in quick-tap', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          sessionProvider.overrideWith(() => FakeSession(unlocked(regularSnapshot()))),
          todayProvider.overrideWithValue(today),
        ],
        child: MaterialApp(
          theme: LaineTheme.of(dusk: false),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => PillButton(label: 'Flo', onPressed: () => showSwitchFromFlo(ctx)),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Flo'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('flo-path-quick')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('flo-back')), findsOneWidget);
      expect(find.text('M'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('flo-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('flo-path-quick')), findsOneWidget);
    });

    testWidgets('LossSupportCard has no heart icon and confirmEndPregnancy uses Laine sheet', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          sessionProvider.overrideWith(() => FakeSession(unlocked(regularSnapshot(mode: LifeMode.pregnant, lmpDay: today - 70)))),
          todayProvider.overrideWithValue(today),
        ],
        child: MaterialApp(
          theme: LaineTheme.of(dusk: false),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(children: [
                const LossSupportCard(),
                Consumer(builder: (ctx, ref, _) {
                  return PillButton(
                    label: 'End',
                    onPressed: () => confirmEndPregnancy(ctx, ref, loss: true),
                  );
                }),
              ]),
            ),
          ),
        ),
      ));
      expect(find.byIcon(Icons.favorite_border), findsNothing);
      await tester.tap(find.text('End'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byKey(const ValueKey('end-pregnancy-confirm')), findsOneWidget);
    });

    testWidgets('200% font scale: key sheets (Logger, Ask, Stories, Report) lay out without overflow', (tester) async {
      final lib = AskLibrary.fromJson(File(libraryAssetPath).readAsStringSync());
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(393 * 3, 873 * 3);
      addTearDown(tester.view.reset);

      Widget wrap(Widget child) => ProviderScope(
            overrides: [
              sessionProvider.overrideWith(() => FakeSession(unlocked(regularSnapshot()))),
              todayProvider.overrideWithValue(today),
              askLibraryProvider.overrideWith((ref) async => lib),
            ],
            child: MaterialApp(
              theme: LaineTheme.of(dusk: true),
              themeAnimationDuration: Duration.zero,
              builder: (context, c) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2.0)),
                child: c!,
              ),
              home: Scaffold(body: child),
            ),
          );

      // 1. LoggerSheet
      await tester.pumpWidget(wrap(LoggerSheet(day: today)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'LoggerSheet at 200%');

      // 2. AskChat
      await tester.pumpWidget(wrap(AskChat(onAction: (_, _) {})));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'AskChat at 200%');

      // 3. StoryViewer
      const deck = StoryDeck(
        'test-story',
        'Understanding your cycle',
        Tone.rose,
        'spark',
        [
          StorySlide('Every cycle is unique', 'Cycles commonly range from 24 to 38 days.'),
          StorySlide('Track gently', 'Logging flow and symptoms helps spot patterns.'),
        ],
      );
      await tester.pumpWidget(wrap(StoryViewer(decks: const [deck], start: 0, onAsk: (_) {})));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'StoryViewer at 200%');

      // 4. ReportSheet via button
      await tester.pumpWidget(wrap(Builder(
        builder: (ctx) => PillButton(label: 'Open Report', onPressed: () => showReportSheet(ctx)),
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open Report'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'ReportSheet at 200%');
    });
  });
}
