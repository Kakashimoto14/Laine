// v0.5.1: quick-tap periods (taps on days 1–4 mean one 4-day period, never 1–8), import
// hardening, pinned primary actions at 360×740 and 390×844, the companion, and guards.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/app.dart';
import 'package:laine/data/flo_importer.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/engine/copy.dart' show PhaseInfo, UiPhase;
import 'package:laine/engine/dates.dart';
import 'package:laine/engine/log_feedback.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/pattern_check.dart';
import 'package:laine/state/session.dart';
import 'package:laine/theme/laine_theme.dart';
import 'package:laine/ui/ask_sheet.dart';
import 'package:laine/ui/check_in_sheet.dart';
import 'package:laine/ui/companion.dart';
import 'package:laine/ui/flo_wizard.dart';
import 'package:laine/ui/pattern_check_sheet.dart';
import 'package:laine/ui/pregnancy_tools.dart';
import 'package:laine/ui/report_sheet.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

Future<void> pumpLauncher(WidgetTester tester, Size size, void Function(BuildContext) open, {VaultSnapshot? snap}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = size * 3;
  addTearDown(tester.view.reset);
  // A fresh tree each time, so no sheet from an earlier launch is still open.
  await tester.pumpWidget(const SizedBox());
  await tester.pumpWidget(ProviderScope(
    overrides: [
      todayProvider.overrideWithValue(today),
      sessionProvider.overrideWith(() => FakeSession(unlocked(snap ?? regularSnapshot()))),
    ],
    child: MaterialApp(
      theme: LaineTheme.of(dusk: false),
      home: Scaffold(body: Builder(builder: (context) => Center(child: TextButton(onPressed: () => open(context), child: const Text('open'))))),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// The CTA is fully on screen with no scrolling, and sits in the pinned action bar.
void expectAboveFold(WidgetTester tester, String key, Size size) {
  final f = find.byKey(ValueKey(key));
  expect(f, findsOneWidget, reason: key);
  final r = tester.getRect(f);
  expect(r.top, greaterThanOrEqualTo(0), reason: '$key at $size');
  expect(r.bottom, lessThanOrEqualTo(size.height), reason: '$key at $size');
  expect(find.ancestor(of: f, matching: find.byKey(const ValueKey('action-bar'))), findsOneWidget, reason: '$key is pinned');
}

void main() {
  group('Quick-tap periods', () {
    test('Tapping days 1, 2, 3 and 4 is one 4-day period (the 1–8 bug)', () {
      final d1 = today - 40;
      final p = quickTapPeriods([d1, d1 + 1, d1 + 2, d1 + 3], 5, today: today);
      expect(p.map((r) => [r.lo, r.hi]), [
        [d1, d1 + 3],
      ]);
      final plan = quickTapImport([d1, d1 + 1, d1 + 2, d1 + 3], 5, today: today);
      expect(plan.periods, hasLength(1));
      expect([for (var d = d1; d <= d1 + 3; d++) plan.days.containsKey(d)], everyElement(isTrue));
      expect(plan.days.containsKey(d1 + 4), isFalse);
      expect(plan.days.containsKey(d1 + 7), isFalse);
    });

    test('A lone tap fills her usual length; first + last day sets an exact length', () {
      final d = today - 70;
      expect(quickTapPeriods([d], 6).single.hi, d + 5);
      expect(quickTapPeriods([d, d + 6], 4).single.hi, d + 6);
      expect(quickTapPeriods([d, d + 2], 5).single.hi, d + 2, reason: 'a nearby tap is the same period');
      final three = quickTapPeriods([today - 60, today - 32, today - 32, today - 4], 5, today: today);
      expect(three.map((r) => r.lo), [today - 60, today - 32, today - 4]);
      expect(three.last.hi, today, reason: 'never fills past today');
      expect(quickTapPeriods([today + 3], 5, today: today), isEmpty, reason: 'future taps are ignored');
    });

    test('Gentle warnings for impossible-looking cycles and long periods', () {
      final w = quickTapWarnings(quickTapPeriods([today - 40, today - 28], 5));
      expect(w.single, contains('only 12 days apart'));
      expect(quickTapWarnings(quickTapPeriods([today - 40, today - 31], 5)).single, contains('10 days long'));
      expect(quickTapWarnings(quickTapPeriods([today - 60, today - 32], 5)), isEmpty);
    });

    test('Flo file records that are really one period are joined', () {
      String d(int day) => dateOfDay(day).toIso8601String().substring(0, 10);
      final s = today - 50;
      final json = jsonEncode({
        'operationalData': {
          'cycles': [
            {'period_start_date': d(s), 'period_end_date': d(s + 2)},
            {'period_start_date': d(s + 3), 'period_end_date': d(s + 5)},
            {'period_start_date': d(s + 29), 'period_end_date': d(s + 33)},
            {'period_start_date': d(s + 31), 'period_end_date': d(s + 35)},
          ],
        },
      });
      final p = parseFloExport(json, today: today);
      expect(p.periods.map((r) => [r.lo, r.hi]), [
        [s, s + 5],
        [s + 29, s + 35],
      ]);
      expect(p.skipped, containsPair('split_period_joined', 2));
    });
  });

  group('Pinned primary actions (above the fold)', () {
    for (final size in const [Size(360, 740), Size(390, 844)]) {
      testWidgets('Flo quick-tap, pattern check, report, weight and check-in at $size', (tester) async {
        await pumpLauncher(tester, size, (c) => showSwitchFromFlo(c));
        await tester.tap(find.byKey(const ValueKey('flo-path-quick')));
        await tester.pumpAndSettle();
        expectAboveFold(tester, 'flo-quick-save', size);

        await pumpLauncher(tester, size, (c) => showPatternCheck(c, kind: PatternKind.endo));
        expectAboveFold(tester, 'pattern-finish', size);

        await pumpLauncher(tester, size, showReportSheet);
        expectAboveFold(tester, 'report-pdf', size);
        expectAboveFold(tester, 'report-save', size);

        await pumpLauncher(tester, size, showWeightSheet);
        expectAboveFold(tester, 'weight-save', size);

        final check = buildCheckIn(CheckInInput(
          log: DayLog(day: today, flow: FlowLevel.heavy, symptoms: const ['Cramps', 'Fatigue', 'Bloating', 'Headache']),
          mode: LifeMode.cycling,
          phase: const PhaseInfo(UiPhase.period, 1),
        ))!;
        await pumpLauncher(tester, size, (c) => showCheckInSheet(c, check));
        expectAboveFold(tester, 'checkin-done', size);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Onboarding keeps Continue pinned at $size', (tester) async {
        tester.view.devicePixelRatio = 3;
        tester.view.physicalSize = size * 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(ProviderScope(
          overrides: [
            sessionProvider.overrideWith(() => FakeSession(const SessionState(phase: SessionPhase.setup))),
            todayProvider.overrideWithValue(today),
          ],
          child: const LaineApp(),
        ));
        await tester.pumpAndSettle();
        expectAboveFold(tester, 'onboarding-track', size);
        expect(find.byKey(const ValueKey('companion-happy')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('onboarding-track')));
        await tester.pumpAndSettle();
        expectAboveFold(tester, 'onboarding-next', size);
        await tester.tap(find.byKey(const ValueKey('onboarding-next')));
        await tester.pumpAndSettle();
        expectAboveFold(tester, 'onboarding-continue', size);
        expect(tester.binding.hasScheduledFrame, isFalse);
      });
    }

    testWidgets('Quick-tap preview: four taps show one 4-day period, nothing on day 5+', (tester) async {
      await pumpLauncher(tester, const Size(390, 844), (c) => showSwitchFromFlo(c));
      await tester.tap(find.byKey(const ValueKey('flo-path-quick')));
      await tester.pumpAndSettle();
      final d1 = dayOf(DateTime.utc(dateOfDay(today).year, dateOfDay(today).month, 1)) - 20;
      Finder cellOf(int d) => find.byWidgetPredicate((w) {
            final k = w.key;
            return k is ValueKey<String> && (k.value == 'flo-day-$d' || k.value.startsWith('flo-day-$d-'));
          });
      final sheetScroll = find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable)).first;
      for (var d = d1; d < d1 + 4; d++) {
        final cell = cellOf(d);
        await tester.scrollUntilVisible(cell, 200, scrollable: sheetScroll);
        await tester.tap(cell);
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('1 period: '), findsOneWidget);
      expect(find.textContaining('(4d)'), findsOneWidget);
      expect(find.byKey(ValueKey('flo-day-${d1 + 4}')), findsOneWidget, reason: 'day 5 stays unmarked');
      expect(find.byKey(ValueKey('flo-day-${d1 + 4}-fill')), findsNothing);
      expect(find.byKey(const ValueKey('flo-quick-warning')), findsNothing);
    });
  });

  group('Companion and tap feedback', () {
    testWidgets('Ask Laine shows the companion; it settles and stays still', (tester) async {
      await pumpLauncher(tester, const Size(390, 844), (c) => showAskSheet(c));
      expect(find.byKey(const ValueKey('companion-curious')), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('Every companion mood paints', (tester) async {
      tester.view.devicePixelRatio = 3;
      tester.view.physicalSize = const Size(400 * 3, 300 * 3);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: LaineTheme.of(dusk: true),
        home: Scaffold(body: Wrap(children: [for (final m in CompanionMood.values) LaineCompanion(mood: m, size: 80)])),
      ));
      await tester.pumpAndSettle();
      for (final m in CompanionMood.values) {
        expect(find.byKey(ValueKey('companion-${m.name}')), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('Guards', () {
    test('No infinite animations and no network code outside the two allowed files', () {
      final dart = Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'));
      for (final f in dart) {
        final src = f.readAsStringSync();
        expect(src.contains('.repeat('), isFalse, reason: f.path);
        expect(RegExp(r'HttpClient|Socket\.connect|package:http/').hasMatch(src), isFalse, reason: f.path);
      }
      final kotlin = Directory('android/app/src/main').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.kt'));
      for (final f in kotlin) {
        final name = f.uri.pathSegments.last;
        if (name == 'AppUpdater.kt' || name == 'PartnerRelay.kt') continue;
        expect(RegExp(r'HttpURLConnection|URL\(|OkHttp|Socket\(').hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
      }
      final pubspec = File('pubspec.yaml').readAsStringSync();
      for (final banned in ['http:', 'dio:', 'firebase', 'google_mobile_ads', 'analytics', 'lottie']) {
        expect(pubspec.contains(RegExp('^\\s+$banned', multiLine: true)), isFalse, reason: banned);
      }
    });

    test('Adaptive launcher icon and splash use the new monogram; the disguise stays Notes', () {
      final adaptive = File('android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml').readAsStringSync();
      expect(adaptive, contains('ic_launcher_foreground'));
      expect(adaptive, contains('monochrome'));
      expect(File('android/app/src/main/res/drawable/launch_background.xml').readAsStringSync(), contains('ic_laine_splash'));
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('@mipmap/ic_notes'));
    });
  });
}
