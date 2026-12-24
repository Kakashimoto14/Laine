// Milestone 3 widget tests: M2 real-device QA fixes and the guided chat UI.
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/ui/ask_sheet.dart';
import 'package:laine/ui/glyphs.dart';
import 'package:laine/ui/logger_sheet.dart';
import 'package:laine/ui/shell.dart';
import 'package:laine/ui/yarn_face.dart';
import 'package:laine/ui/today_screen.dart' show CrisisCard;
import 'package:material_ui/material_ui.dart';

import 'support.dart';

final Set<IconData> _hearts = {Icons.favorite, Icons.favorite_border, Icons.heart_broken};

/// The library loads from the asset bundle with real I/O, which needs real time in a widget test.
Future<void> _waitForLibrary(WidgetTester tester) async {
  for (var i = 0; i < 40 && find.byKey(const ValueKey('chat-ready')).evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
  expect(find.byKey(const ValueKey('chat-ready')), findsOneWidget);
}

Finder _heartIcons() => find.byWidgetPredicate((w) => w is Icon && _hearts.contains(w.icon), skipOffstage: false);

void main() {
  group('You -> Discretion layout', () {
    for (final width in [360.0, 390.0, 412.0]) {
      testWidgets('No overlap at ${width.toInt()} px and 1.2x text', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpShell(tester, regularSnapshot(), size: Size(width, 4200));
        await tester.tap(find.byKey(const ValueKey('nav-you')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('you-group-privacy')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final decoy = tester.getRect(find.byKey(const ValueKey('decoy-row')));
        final sub = tester.getRect(find.text('Opens a separate, empty space. Your real entries are never opened.'));
        final lock = tester.getRect(find.byKey(const ValueKey('lock-now')));
        expect(decoy.bottom, lessThanOrEqualTo(lock.top), reason: 'decoy row must sit above Lock now');
        expect(sub.bottom, lessThanOrEqualTo(lock.top - 8), reason: 'clear space between the subtitle and Lock now');
        expect(lock.width, greaterThan(width * 0.7), reason: 'Lock now is a full-width pill');
        expect(find.byKey(const ValueKey('lock-now-padlock')), findsOneWidget);
        expect(tester.widget<Glyph>(find.byKey(const ValueKey('lock-now-padlock'))).kind, GlyphKind.padlock);
        final card = tester.getRect(find.byKey(const ValueKey('discretion-card')));
        expect(lock.bottom, lessThanOrEqualTo(card.bottom));
      });
    }
  });

  group('Icons', () {
    testWidgets('Today tab uses the sun; Calendar keeps the calendar', (tester) async {
      await pumpShell(tester, regularSnapshot());
      final today = find.byKey(const ValueKey('nav-today'));
      expect(find.descendant(of: today, matching: find.byIcon(Icons.wb_sunny_rounded)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('nav-calendar')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: today, matching: find.byIcon(Icons.wb_sunny_outlined)), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('nav-calendar')), matching: find.byIcon(Icons.calendar_month)),
          findsOneWidget);
    });

    testWidgets('No hearts on the pregnancy Today screen', (tester) async {
      await pumpShell(tester, regularSnapshot(mode: LifeMode.pregnant, lmpDay: today - 200), size: const Size(390, 3000));
      expect(_heartIcons(), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('No hearts on Today', (tester) async {
      await pumpShell(tester, regularSnapshot(), size: const Size(390, 3000));
      expect(_heartIcons(), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Logger: a fuller glass for a heavier flow, waves for Flooding, yarn faces for Cramps and Bloating', (tester) async {
      await pumpShell(tester, regularSnapshot(), size: const Size(390, 2400));
      showLogger(tester.element(find.byType(HomeShell)), day: today);
      await tester.pumpAndSettle();
      GlyphKind glyphOf(String tile) => tester
          .widget<Glyph>(find.descendant(of: find.byKey(ValueKey('icon-$tile')).first, matching: find.byType(Glyph)))
          .kind;
      double fill(String tile) => tester
          .widget<FlowGlass>(find.descendant(of: find.byKey(ValueKey('tile-$tile')).first, matching: find.byType(FlowGlass)))
          .level;
      expect(fill('flow:spotting'), lessThan(fill('flow:light')));
      expect(fill('flow:light'), lessThan(fill('flow:medium')));
      expect(fill('flow:medium'), lessThan(fill('flow:heavy')));
      expect(glyphOf('flooding'), GlyphKind.flood);
      for (final x in ['Cramps', 'Bloating']) {
        expect(tester.widget<YarnFace>(find.byKey(ValueKey('icon-sym:$x')).first).look, yarnLooks[x]);
      }
      expect(yarnLooks.keys, everyElement(isNot(contains('harm'))), reason: 'never a cartoon for self-harm');
      expect(find.byIcon(Icons.flood), findsNothing);
      expect(find.byIcon(Icons.healing), findsNothing);
      expect(find.byIcon(Icons.air), findsNothing);
      expect(_heartIcons(), findsNothing);
    });
  });

  group('Ask Laine chat', () {
    // rootBundle caches futures from earlier tests' fake-async zones; start each test fresh.
    setUp(rootBundle.clear);

    testWidgets('Greeting, quick chips, the missed-pill branch, and crisis routing', (tester) async {
      await pumpShell(tester, regularSnapshot(), size: const Size(390, 2400));
      showAskSheet(tester.element(find.byType(HomeShell)));
      await tester.pumpAndSettle();
      await _waitForLibrary(tester);
      expect(find.text("Hi, you're on cycle day 13. What would you like help with?"), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-more-topics')), findsOneWidget, reason: 'compact "More topics" strip');
      expect(find.text('Private · Stays on this phone'), findsOneWidget);

      final pill = find.byKey(const ValueKey('chat-option-I missed a birth control pill')).last;
      await tester.ensureVisible(pill);
      await tester.pumpAndSettle();
      await tester.tap(pill);
      await tester.pumpAndSettle();
      expect(find.textContaining('How many active pills were missed?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('chat-option-Missed pill + unprotected sex')).last);
      await tester.pumpAndSettle();
      expect(find.textContaining('not registered in the Philippines'), findsWidgets);
      expect(find.byKey(const ValueKey('chat-option-Open Doctor Report')), findsWidgets);
      expect(find.byKey(const ValueKey('chat-article-ec'), skipOffstage: false), findsOneWidget);
      expect(find.textContaining('Not yet reviewed by an OB-GYN', skipOffstage: false), findsWidgets, reason: 'honest review status under each article');

      await tester.enterText(find.byKey(const ValueKey('chat-input')), 'gusto kong magpakamatay');
      await tester.tap(find.byKey(const ValueKey('chat-send')));
      await tester.pumpAndSettle();
      expect(find.byType(CrisisCard), findsOneWidget);
      expect(find.textContaining('1553'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Taglish free text returns library answers with a guided option', (tester) async {
      await pumpShell(tester, regularSnapshot(), size: const Size(390, 2400));
      showAskSheet(tester.element(find.byType(HomeShell)));
      await tester.pumpAndSettle();
      await _waitForLibrary(tester);
      await tester.enterText(find.byKey(const ValueKey('chat-input')), 'delay ang regla ko');
      await tester.tap(find.byKey(const ValueKey('chat-send')));
      await tester.pumpAndSettle();
      // A Taglish question gets a Filipino lead-in (articles stay in English for now).
      expect(find.text('Heto ang nakita ko sa phone mo:', skipOffstage: false), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-article-late'), skipOffstage: false), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-option-Gabayan mo ako')), findsOneWidget);
    });
  });
}
