// v0.12.0: the yarn dial, Laine floating on every page, one-tap usual symptoms, "same as
// yesterday", the get-ready list and the next three periods.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:laine/engine/copy.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/rhythm.dart';
import 'package:laine/data/repository.dart' show VaultSnapshot;
import 'package:laine/state/session.dart';
import 'package:laine/ui/logger_sheet.dart';
import 'package:laine/ui/shell.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

VaultSnapshot _withPms({int endOffset = 12}) {
  final base = regularSnapshot(endOffset: endOffset);
  final logs = {...base.logs};
  // Bloating on cycle day 13 of the last four full cycles, and Acne once.
  final past = base.starts.sublist(0, base.starts.length - 1);
  for (final s in past.sublist(past.length - 4)) {
    logs[s + 12] = DayLog(day: s + 12, symptoms: const ['Bloating']);
  }
  logs[past.last + 12] = DayLog(day: past.last + 12, symptoms: const ['Bloating', 'Acne']);
  return VaultSnapshot(mode: base.mode, starts: base.starts, logs: logs);
}

void main() {
  group('Usual around now', () {
    test('counts earlier cycles only, needs two, and says out of how many', () {
      final s = _withPms();
      final list = usualAround(logs: s.logs, starts: s.starts, day: today);
      expect([for (final x in list) x.code], ['Bloating'], reason: 'Acne came once');
      expect(list.single.hits, 4);
      expect(list.single.cycles, 6);
    });

    test('says nothing with one cycle or none', () {
      expect(usualAround(logs: const {}, starts: const [], day: today), isEmpty);
      expect(usualAround(logs: const {}, starts: [today - 3], day: today), isEmpty);
    });

    testWidgets('one tap saves it for the day and keeps what is already logged', (tester) async {
      final fake = await pumpShell(tester, _withPms(), size: const Size(390, 2600));
      await tester.tap(find.byKey(const ValueKey('usual-Bloating')));
      await tester.pumpAndSettle();
      expect(fake.saved.single.log.day, today);
      expect(fake.saved.single.log.symptoms, ['Bloating']);
    });
  });

  group('Next periods', () {
    test('three windows a typical cycle apart, each at least as wide as the last', () {
      final p = TodayModel.from(regularSnapshot(), today).prediction;
      final w = nextWindows(p);
      expect(w, hasLength(3));
      expect(w.first.mid, p.next!.mid);
      expect((w.first.lo, w.first.hi), (p.next!.lo, p.next!.hi));
      for (var i = 1; i < 3; i++) {
        expect(w[i].mid - w[i - 1].mid, p.typical);
        expect(w[i].hi - w[i].lo, greaterThan(w[i - 1].hi - w[i - 1].lo));
      }
    });

    test('nothing while pregnant', () {
      final p = TodayModel.from(regularSnapshot(mode: LifeMode.pregnant, lmpDay: today - 70), today).prediction;
      expect(nextWindows(p), isEmpty);
    });
  });

  group('Dial words', () {
    DialWords words(int day, {int endOffset = 12}) {
      final s = regularSnapshot(endOffset: endOffset);
      final p = TodayModel.from(s, today).prediction;
      final h = heroFor(mode: s.mode, p: p, day: day, starts: s.starts, isBleeding: s.isBleeding);
      return dialWords(h: h, p: p, day: day, bleeding: s.isBleeding(day));
    }

    test('count down, any day, late, bleeding and earlier cycles each read right', () {
      final p = TodayModel.from(regularSnapshot(), today).prediction;
      expect(words(today).top, 'Period in');
      expect(words(today).big, '${p.next!.mid - today} days');
      expect(words(p.next!.lo).big, 'Any day');
      expect(words(p.next!.hi + 1).big, '1 day');
      expect(words(p.next!.hi + 1).top, 'Later than expected');
      expect(words(p.anchor! + 1).big, 'Day 2');
      expect(words(p.anchor! - 5).top, 'Cycle day', reason: 'never a countdown on a past cycle');
    });
  });

  testWidgets('on the pill, the first day of a pack is never called a period', (tester) async {
    final sem = tester.ensureSemantics();
    await pumpShell(tester, VaultSnapshot(mode: LifeMode.pill, starts: [today - 40], packStart: today - 5));
    final n = tester.getSemantics(find.byKey(const ValueKey('hero-range')));
    expect(n.label, contains('Pill pack started'));
    expect(n.label, isNot(contains('Period')));
    sem.dispose();
  });

  group('Yarn dial', () {
    Offset onRing(Rect r, double turn) =>
        r.center + Offset(math.sin(turn * 2 * math.pi), -math.cos(turn * 2 * math.pi)) * (r.width * 0.418);

    testWidgets('dragging the ball changes the day; Back to today returns', (tester) async {
      final fake = await pumpShell(tester, regularSnapshot());
      final box = tester.getRect(find.byKey(const ValueKey('yarn-dial')));
      final m = TodayModel.from(regularSnapshot(), today);
      final size = math.min(340.0, box.width);
      final r = Rect.fromCenter(center: box.center, width: size, height: size);
      final length = m.prediction.next!.hi - m.prediction.anchor! + 1;
      final g = await tester.startGesture(onRing(r, 12.5 / length));
      await tester.pump(const Duration(milliseconds: 20));
      for (var i = 1; i <= 8; i++) {
        await g.moveTo(onRing(r, (12.5 + i / 2) / length));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await tester.pumpAndSettle();
      expect(fake.state.selected, today + 4);
      await tester.tap(find.byKey(const ValueKey('back-to-today')));
      await tester.pumpAndSettle();
      expect(fake.state.selected, today);
    });

    testWidgets('a drag that starts off the ball scrolls the page instead', (tester) async {
      final fake = await pumpShell(tester, regularSnapshot());
      final before = tester.getRect(find.byKey(const ValueKey('yarn-dial')));
      await tester.drag(find.byKey(const ValueKey('hero-text')), const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(const ValueKey('yarn-dial'))).top, lessThan(before.top));
      expect(fake.state.selected, today);
    });

    testWidgets('the day steps do the same without a drag', (tester) async {
      final fake = await pumpShell(tester, regularSnapshot());
      await tester.ensureVisible(find.byKey(const ValueKey('dial-prev')));
      await tester.tap(find.byKey(const ValueKey('dial-prev')));
      await tester.pumpAndSettle();
      expect(fake.state.selected, today - 1);
    });

    testWidgets('it is spoken as a slider with the day and the answer', (tester) async {
      final sem = tester.ensureSemantics();
      await pumpShell(tester, regularSnapshot());
      final n = tester.getSemantics(find.byKey(const ValueKey('yarn-dial')));
      expect(n.value, contains('Period in'));
      sem.dispose();
    });

    testWidgets('the liquid comes to rest', (tester) async {
      await pumpShell(tester, regularSnapshot());
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
    });
  });

  group('Laine, always in reach', () {
    testWidgets('on every tab, above the bar and clear of the last line', (tester) async {
      await pumpShell(tester, regularSnapshot());
      for (final tab in ['nav-today', 'nav-calendar', 'nav-insights', 'nav-you']) {
        await tester.tap(find.byKey(ValueKey(tab)));
        await tester.pumpAndSettle();
        final r = tester.getRect(find.byKey(const ValueKey('ask-fab')));
        expect(r.right, greaterThan(390 - 32), reason: tab);
        expect(r.bottom, lessThan(tester.getRect(find.byKey(const ValueKey('nav-fab'))).top + 1), reason: tab);
      }
      await tester.tap(find.byKey(const ValueKey('ask-fab')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-companion')), findsOneWidget);
    });

    testWidgets('she looks up again later, then is still', (tester) async {
      await pumpShell(tester, regularSnapshot());
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 13));
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
    });
  });

  group('Same as yesterday', () {
    testWidgets('fills an empty log in one tap, and hides once something is picked', (tester) async {
      final base = regularSnapshot();
      final snap = VaultSnapshot(mode: base.mode, starts: base.starts, logs: {
        ...base.logs,
        today - 1: DayLog(day: today - 1, symptoms: const ['Headache', 'Bloating'], selfHarm: true, pill: 'taken'),
      });
      final fake = await pumpShell(tester, snap, size: const Size(390, 1600));
      showLogger(tester.element(find.byType(HomeShell)), day: today);
      await tester.pumpAndSettle();
      expect(find.text('Same as yesterday: Headache, Bloating'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('logger-same')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('logger-same')), findsNothing);
      expect(find.text('Save 2 to today'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('logger-save')));
      await tester.pumpAndSettle();
      final log = fake.saved.single.log;
      expect(log.symptoms, unorderedEquals(['Headache', 'Bloating']));
      expect(log.selfHarm, isFalse);
      expect(log.pill, isNull);
    });
  });

  group('Get ready', () {
    testWidgets('shows in the two weeks before, ticks, and unticks with the next cycle', (tester) async {
      final fake = await pumpShell(tester, regularSnapshot(endOffset: 18), size: const Size(390, 2600));
      await tester.tap(find.byKey(const ValueKey('ready-pads')));
      await tester.pumpAndSettle();
      expect(fake.packed.single, (today - 18, true));
    });

    testWidgets('never during a period or after a loss', (tester) async {
      await pumpShell(tester, regularSnapshot(endOffset: 2), size: const Size(390, 2600));
      expect(find.byKey(const ValueKey('get-ready')), findsNothing);
    });
  });
}
