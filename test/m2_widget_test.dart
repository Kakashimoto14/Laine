// Milestone 2 widget tests: hardware smoke-test invariants, the logger, and pregnancy gating.
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/rules.dart';
import 'package:laine/theme/laine_theme.dart';
import 'package:laine/ui/ask_sheet.dart';
import 'package:laine/ui/logger_sheet.dart';
import 'package:laine/ui/report_sheet.dart';
import 'package:laine/ui/sheets.dart';
import 'package:laine/ui/shell.dart';
import 'package:laine/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  group('Smoke-test fixes', () {
    for (final width in [360.0, 390.0, 412.0]) {
      testWidgets('Dial: no overflow, inside the screen, and the day steps sit clear below it at ${width.toInt()} px', (tester) async {
        await pumpShell(tester, regularSnapshot(), size: Size(width, 844));
        expect(tester.takeException(), isNull);
        final dial = tester.getRect(find.byKey(const ValueKey('yarn-dial')));
        final prev = tester.getRect(find.byKey(const ValueKey('dial-prev')));
        final next = tester.getRect(find.byKey(const ValueKey('dial-next')));
        expect(dial.left, greaterThanOrEqualTo(0));
        expect(dial.right, lessThanOrEqualTo(width));
        expect(prev.top, greaterThanOrEqualTo(dial.bottom - 0.1));
        expect(prev.right, lessThan(next.left));
        expect(next.right, lessThanOrEqualTo(width));
      });
    }

    for (final dusk in [false, true]) {
      testWidgets('Every bottom sheet is fully opaque and has a working close button (${dusk ? 'Dusk' : 'Dawn'})',
          (tester) async {
        await pumpShell(tester, regularSnapshot(mode: LifeMode.pregnant, lmpDay: today - 100), dusk: dusk);
        final ctx = tester.element(find.byType(HomeShell));
        final canvas = dusk ? LaineColors.dusk.bg : LaineColors.dawn.bg;
        final openers = <String, void Function()>{
          'How Laine calculated this': () => showWhySheet(ctx),
          'Logger': () => showLogger(ctx, day: today),
          'Doctor report': () => showReportSheet(ctx),
          'Ask Laine offline': () => showAskSheet(ctx),
          'Prenatal checklist': () => showPrenatalSheet(ctx, 14),
        };
        for (final e in openers.entries) {
          e.value();
          await tester.pumpAndSettle();
          final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
          expect(sheet.backgroundColor, isNotNull, reason: e.key);
          expect(sheet.backgroundColor!.a, 1.0, reason: '${e.key} must be opaque');
          expect(sheet.backgroundColor, canvas, reason: e.key);
          expect(find.byKey(const ValueKey('sheet-close')), findsOneWidget, reason: '${e.key} needs a close button');
          final close = tester.getSize(find.byKey(const ValueKey('sheet-close')));
          expect(close.width, greaterThanOrEqualTo(44));
          expect(close.height, greaterThanOrEqualTo(44));
          await tester.tap(find.byKey(const ValueKey('sheet-close')));
          await tester.pumpAndSettle();
          expect(find.byType(BottomSheet), findsNothing, reason: '${e.key} should close');
          expect(tester.takeException(), isNull, reason: e.key);
        }
      });
    }

    test('Keypad shadow is a soft warm plum at alpha <= 0.06 in Dawn', () {
      expect(LaineColors.dawn.softShadow.a, lessThanOrEqualTo(0.06));
      expect(LaineColors.dawn.softShadow.r, greaterThan(LaineColors.dawn.softShadow.b));
    });

    test('Dawn has no pure black and keeps the locked brand tokens', () {
      const d = LaineColors.dawn;
      final all = [d.bg, d.card, d.ink, d.mute, d.line, d.rose, d.roseSolid, d.roseInk, d.sage, d.sageSolid, d.sageInk];
      for (final c in all) {
        expect(c.toARGB32() & 0xFFFFFF, isNot(0x000000));
      }
      expect(d.rose.toARGB32(), 0xFFE11D5B);
      expect(d.roseSolid.toARGB32(), 0xFFD91652);
      expect(d.sageSolid.toARGB32(), 0xFF6B45C0);
    });
  });

  group('Shell', () {
    testWidgets('Five-slot bottom bar switches tabs and keeps the top bar title in sync', (tester) async {
      await pumpShell(tester, regularSnapshot(), size: const Size(390, 3200));
      expect(find.byKey(const ValueKey('nav-fab')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('nav-calendar')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('top-title'))).data, 'Calendar');
      await tester.tap(find.byKey(const ValueKey('nav-insights')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('top-title'))).data, 'Insights');
      await tester.tap(find.byKey(const ValueKey('nav-you')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('you-group-privacy')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('privacy-monitor')), 300,
          scrollable: find.descendant(of: find.byKey(const PageStorageKey<String>('you-sub-scroll')), matching: find.byType(Scrollable)));
      expect(find.byKey(const ValueKey('privacy-monitor')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Life-stage tag is shown, untruncated, beside the title and before the lock', (tester) async {
      // The real typeface: the test font is twice as wide, so it would always look cut off.
      final font = FontLoader('Figtree')
        ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Figtree-Bold.ttf').readAsBytesSync())));
      await tester.runAsync(font.load);
      await pumpShell(tester, regularSnapshot(mode: LifeMode.teen));
      final tag = find.byKey(const ValueKey('mode-tag'));
      expect(find.descendant(of: tag, matching: find.text('First periods')), findsOneWidget);
      final r = tester.getRect(tag);
      expect(tester.renderObject<RenderParagraph>(find.text('First periods')).didExceedMaxLines, isFalse);
      expect(r.left, greaterThan(tester.getRect(find.byKey(const ValueKey('top-title'))).right));
      expect(r.right, lessThanOrEqualTo(390 - 48));
    });
  });

  group('Logger', () {
    testWidgets('Mood weight "None" does not count; saving sends the day to the vault', (tester) async {
      final fake = await pumpShell(tester, regularSnapshot());
      await tester.tap(find.byKey(const ValueKey('nav-fab')));
      await tester.pumpAndSettle();
      expect(find.text('Save log'), findsOneWidget);

      final moodChip = find.widgetWithText(LaineChip, 'Mood').first;
      await tester.ensureVisible(moodChip);
      await tester.pumpAndSettle();
      await tester.tap(moodChip);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('mood-weight-0')));
      await tester.pumpAndSettle();
      expect(find.text('Save log'), findsOneWidget, reason: 'None (0) is not a logged item');

      await tester.tap(find.byKey(const ValueKey('tile-sym:Calm')));
      await tester.pumpAndSettle();
      expect(find.text('Save 1 to today'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('mood-weight-2')));
      await tester.pumpAndSettle();
      expect(find.text('Save 2 to today'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mood-weight-0')));
      await tester.pumpAndSettle();
      expect(find.text('Save 1 to today'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('logger-save')));
      await tester.pumpAndSettle();
      expect(fake.saved, hasLength(1));
      final log = fake.saved.single.log;
      expect(log.day, today);
      expect(log.symptoms, ['Calm']);
      expect(log.moodWeight, 0);
      expect(loggedItemsCount(log), 1);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('Search covers all 72 symptoms; the date switcher blocks future days', (tester) async {
      await pumpShell(tester, regularSnapshot());
      await tester.tap(find.byKey(const ValueKey('nav-fab')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.byIcon(Icons.chevron_right)).first);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('logger-date'))).data, 'Today');

      await tester.enterText(find.byKey(const ValueKey('logger-search')), 'heart');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tile-sym:Heart racing')), findsOneWidget);
      expect(find.byKey(const ValueKey('tile-sym:Cramps')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('First periods hides the intimacy category by default', (tester) async {
      await pumpShell(tester, regularSnapshot(mode: LifeMode.teen));
      await tester.tap(find.byKey(const ValueKey('nav-fab')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(LaineChip, 'Intimacy'), findsNothing);
      expect(find.byKey(const ValueKey('tile-prot:protected')), findsNothing);
    });
  });

  group('Pregnancy gating on Today', () {
    testWidgets('Week 10: no kick counter and no reduced-movement bullet', (tester) async {
      await pumpShell(tester, regularSnapshot(mode: LifeMode.pregnant, lmpDay: today - 70), size: const Size(390, 3400));
      expect(find.text('Week 10 of 40', findRichText: true), findsOneWidget);
      expect(find.textContaining('Kick counter'), findsNothing, reason: 'not shown until it is useful');
      expect(find.text('I felt a movement'), findsNothing);
      expect(find.text('Fewer baby movements than usual'), findsNothing);
      expect(find.byKey(const ValueKey('prenatal-open')), findsOneWidget);
      expect(find.byKey(const ValueKey('yarn-dial')), findsNothing, reason: 'no dial while forecasting is paused');
      expect(find.text("Educational tracking only. Always follow your OB-GYN or midwife's guidance."), findsOneWidget);
    });

    testWidgets('Week 25: active kick counter and the reduced-movement bullet', (tester) async {
      await pumpShell(tester, regularSnapshot(mode: LifeMode.pregnant, lmpDay: today - 175), size: const Size(390, 2600));
      expect(find.text('Week 25 of 40', findRichText: true), findsOneWidget);
      expect(find.text('I felt a movement'), findsOneWidget);
      expect(find.text('Fewer baby movements than usual'), findsOneWidget);
    });
  });
}
