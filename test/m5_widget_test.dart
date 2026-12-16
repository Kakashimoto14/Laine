// Milestone 5 widget tests: hero geometry, date sync, Back to Today, long gaps, the WebP
// scrubber, Daily Stories, the Pattern Check, pregnancy tools, loss support and custom tags.
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/engine/catalog.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/pattern_check.dart';
import 'package:laine/state/session.dart';
import 'package:laine/theme/laine_theme.dart';
import 'package:laine/ui/ask_sheet.dart';
import 'package:laine/ui/logger_sheet.dart';
import 'package:laine/ui/pattern_check_sheet.dart';
import 'package:laine/ui/pregnancy_tools.dart';
import 'package:laine/ui/visualizers.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

class M5Session extends FakeSession {
  M5Session(super.initial);
  final List<String> tags = [];
  final List<(DateTime, DateTime)> contractions = [];
  final List<(PatternKind, Map<String, bool>)> checks = [];

  @override
  Future<void> addTag(String name) async => tags.add(name);

  @override
  Future<void> addContraction(DateTime start, DateTime end) async => contractions.add((start, end));

  @override
  Future<void> savePatternCheck(PatternKind kind, Map<String, bool> answers) async => checks.add((kind, {...answers}));
}

Future<M5Session> pumpWith(WidgetTester tester, VaultSnapshot snap, Widget Function(BuildContext) child,
    {double width = 390, double height = 1600}) async {
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = Size(width * 3, height * 3);
  addTearDown(tester.view.reset);
  final fake = M5Session(unlocked(snap));
  await tester.pumpWidget(ProviderScope(
    overrides: [
      todayProvider.overrideWithValue(today),
      sessionProvider.overrideWith(() => fake),
    ],
    child: MaterialApp(
      theme: LaineTheme.of(dusk: false),
      home: Scaffold(body: Builder(builder: (context) => SingleChildScrollView(padding: const EdgeInsets.all(16), child: child(context)))),
    ),
  ));
  await tester.pump();
  return fake;
}

/// Distance from a point to a rectangle (0 inside).
double _distToRect(Offset p, Rect r) {
  final dx = math.max(math.max(r.left - p.dx, 0.0), p.dx - r.right);
  final dy = math.max(math.max(r.top - p.dy, 0.0), p.dy - r.bottom);
  return math.sqrt(dx * dx + dy * dy);
}

void main() {
  group('Hero: zero overlap', () {
    for (final w in [360.0, 390.0, 412.0]) {
      testWidgets('At $w px the marker never touches the text', (tester) async {
        await pumpShell(tester, regularSnapshot(endOffset: 12), size: Size(w, 1400));
        expect(tester.takeException(), isNull);
        final arc = tester.getRect(find.byKey(const ValueKey('hero-arc')));
        final text = tester.getRect(find.byKey(const ValueKey('hero-text')));
        final k = arc.width / 320;
        final center = Offset(arc.left + 160 * k, arc.top + 160 * k);
        final markerR = (9 + 3.5 / 2) * k;
        for (var i = 0; i <= 180; i++) {
          final a = math.pi + math.pi * i / 180;
          final m = center + Offset(math.cos(a), math.sin(a)) * (140 * k);
          expect(_distToRect(m, text), greaterThan(markerR), reason: 'angle step $i at $w px');
        }
        expect(find.textContaining('Period around'), findsOneWidget);
      });
    }
  });

  group('Date sync', () {
    testWidgets('Back to Today appears off today and returns to today', (tester) async {
      final fake = await pumpShell(tester, regularSnapshot(), size: const Size(390, 1600));
      expect(find.byKey(const ValueKey('back-to-today')), findsNothing);
      fake.select(today - 3);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('back-to-today')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('back-to-today')));
      await tester.pumpAndSettle();
      expect(fake.state.selected, today);
      expect(find.byKey(const ValueKey('back-to-today')), findsNothing);
    });

    testWidgets('The Calendar opens on the selected month', (tester) async {
      final fake = await pumpShell(tester, regularSnapshot(), size: const Size(390, 1600));
      final past = today - 62;
      fake.select(past);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-calendar')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('cal-$past'), skipOffstage: false), findsOneWidget);
    });

    testWidgets('A long gap shows "Long cycle gap", never an old window', (tester) async {
      await pumpShell(tester, regularSnapshot(endOffset: 80), size: const Size(390, 1600));
      expect(find.text('Long cycle gap · Day 81'), findsOneWidget);
      expect(find.text('Missed logging a period, or having a late cycle?'), findsWidgets);
      expect(find.textContaining('Window was'), findsNothing);
      expect(find.byKey(const ValueKey('watch-cycle')), findsNothing);
    });
  });

  group('3D WebP scrubber', () {
    testWidgets('Cycle scrubber: frames, a tappable pin and no idle animation', (tester) async {
      await pumpWith(tester, regularSnapshot(), (_) => const CycleVisualizer(initialDay: 1, length: 28));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('cycle-scrubber')), findsOneWidget);
      expect(find.byKey(const ValueKey('scrubber-frame')), findsOneWidget);
      expect(find.byKey(const ValueKey('scrubber-a')), findsOneWidget);
      expect(find.byKey(const ValueKey('cycle-canvas')), findsOneWidget);
      expect(find.text('Tap a pin to learn what is happening'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('callout-shedding')));
      await tester.pump();
      expect(find.byKey(const ValueKey('callout-text')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Pregnancy falls back to the curled silhouette until renders are added', (tester) async {
      await pumpWith(tester, regularSnapshot(), (_) => const BabyVisualizer(initialWeek: 20));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('baby-canvas')), findsOneWidget);
      expect(find.byKey(const ValueKey('baby-scrubber')), findsNothing);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  group('Daily Insight Stories', () {
    testWidgets('Tap to advance, segmented progress, back, and Ask Laine on the last slide', (tester) async {
      await pumpShell(tester, regularSnapshot(endOffset: 0), size: const Size(390, 2400));
      expect(find.byKey(const ValueKey('stories-row')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('story-phase-0')));
      await tester.pumpAndSettle();
      expect(find.text('Day by day'), findsOneWidget);
      expect(find.byKey(const ValueKey('story-seg-0-on')), findsOneWidget);
      expect(find.byKey(const ValueKey('story-seg-1-off')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('story-next')));
      await tester.pumpAndSettle();
      expect(find.text('Easing cramps'), findsOneWidget);
      expect(find.byKey(const ValueKey('story-seg-1-on')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('story-back')));
      await tester.pumpAndSettle();
      expect(find.text('Day by day'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const ValueKey('story-next')));
        await tester.pumpAndSettle();
      }
      expect(find.byKey(const ValueKey('story-ask')), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'stories never advance on their own');
      await tester.tap(find.byKey(const ValueKey('story-ask')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('story-ask')), findsNothing);
      expect(find.text('period cramps'), findsOneWidget, reason: 'Ask Laine opens with the story topic');
    });
  });

  group('Guided Symptom Pattern Check', () {
    testWidgets('Ask Laine offers "Check your symptom patterns"', (tester) async {
      await pumpWith(
        tester,
        regularSnapshot(),
        (context) => TextButton(onPressed: () => showAskSheet(context), child: const Text('ask')),
        height: 1400,
      );
      await tester.tap(find.text('ask'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-pattern-check')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('chat-pattern-check')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pattern-kind-pcos')), findsOneWidget);
    });

    testWidgets('Pre-filled from logs, non-diagnostic, saved for the report', (tester) async {
      final base = regularSnapshot();
      final logs = {
        ...base.logs,
        for (var d = today - 6; d <= today - 3; d++) d: DayLog(day: d, flow: FlowLevel.heavy, flooding: true, symptoms: const ['Clots']),
      };
      final snap = VaultSnapshot(starts: base.starts, logs: logs);
      final fake = await pumpWith(tester, snap, (_) => const PatternCheckFlow());
      await tester.tap(find.byKey(const ValueKey('pattern-kind-heavy')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pattern-prefill-flooding')), findsOneWidget);
      expect(find.byKey(const ValueKey('pattern-prefill-clots')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('pattern-finish')));
      await tester.tap(find.byKey(const ValueKey('pattern-finish')));
      await tester.pumpAndSettle();
      expect(fake.checks.single.$1, PatternKind.heavy);
      expect(fake.checks.single.$2['flooding'], isTrue);
      expect(find.text('Patterns worth discussing with an OB-GYN'), findsOneWidget);
      expect(find.textContaining('You have'), findsNothing);
      expect(find.text('Questions for your doctor'), findsOneWidget);
    });
  });

  group('Pregnancy parity and loss support', () {
    testWidgets('Contraction timer: Start, Stop, saved; no timer left running', (tester) async {
      var now = DateTime(2026, 12, 16, 10);
      final fake = await pumpWith(tester, regularSnapshot(mode: LifeMode.pregnant, lmpDay: today - 250),
          (_) => ContractionTimer(clock: () => now));
      expect(find.text('Ready'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('contraction-toggle-button')));
      await tester.pump();
      expect(find.text('Stop'), findsOneWidget);
      now = now.add(const Duration(seconds: 62));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('1m 02s'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('contraction-toggle-button')));
      await tester.pump();
      expect(fake.contractions.single.$2.difference(fake.contractions.single.$1), const Duration(seconds: 62));
      expect(find.text('Ready'), findsOneWidget);
      expect(find.byKey(const ValueKey('contraction-guidance')), findsOneWidget);
    });

    testWidgets('Week 35 shows the timer; week 20 offers a toggle and the weight log', (tester) async {
      await pumpWith(tester, regularSnapshot(), (_) => const PregnancyToolsCard(week: 35));
      expect(find.byKey(const ValueKey('contraction-open')), findsOneWidget);
      expect(find.byKey(const ValueKey('weight-log')), findsOneWidget);
      await pumpWith(tester, regularSnapshot(), (_) => const PregnancyToolsCard(week: 20));
      expect(find.byKey(const ValueKey('contraction-open')), findsNothing);
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('contraction-toggle')), matching: find.byType(Switch)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('contraction-open')), findsOneWidget);
    });

    testWidgets('Pregnancy Today shows the tools; You → Health offers born and loss', (tester) async {
      await pumpShell(tester, regularSnapshot(mode: LifeMode.pregnant, lmpDay: today - 245), size: const Size(390, 3200));
      expect(find.byKey(const ValueKey('pregnancy-tools'), skipOffstage: false), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('nav-you')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('you-group-health')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('baby-born'), skipOffstage: false), findsOneWidget);
      expect(find.byKey(const ValueKey('pregnancy-loss'), skipOffstage: false), findsOneWidget);
    });

    testWidgets('After a loss: gentle hero, support card, helplines, no baby or late content', (tester) async {
      final base = regularSnapshot(endOffset: 200);
      final snap = VaultSnapshot(starts: base.starts, logs: base.logs, lossDay: today - 10);
      await pumpShell(tester, snap, size: const Size(390, 2600));
      expect(find.text('Go gently'), findsOneWidget);
      expect(find.byKey(const ValueKey('loss-support')), findsOneWidget);
      expect(find.text('Call 1553'), findsOneWidget);
      expect(find.textContaining('Long cycle gap'), findsNothing);
      expect(find.byKey(const ValueKey('baby-card')), findsNothing);
      expect(find.byKey(const ValueKey('story-stage-0')), findsOneWidget);
    });
  });

  group('Custom tags', () {
    testWidgets('My tags show in the logger and new tags can be added', (tester) async {
      final base = regularSnapshot();
      final snap = VaultSnapshot(starts: base.starts, logs: base.logs, customTags: const ['Coffee']);
      final fake = await pumpWith(
        tester,
        snap,
        (context) => TextButton(
          onPressed: () => showLogger(context, day: today, focus: LogCategory.sym),
          child: const Text('open'),
        ),
        height: 2400,
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.textContaining('My tags'), findsOneWidget);
      expect(find.text('Coffee'), findsWidgets);
      await tester.enterText(find.byKey(const ValueKey('logger-tag-input')), 'Long run');
      await tester.tap(find.byKey(const ValueKey('logger-tag-add')));
      await tester.pumpAndSettle();
      expect(fake.tags, ['Long run']);
    });
  });
}
