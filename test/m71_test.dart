// v0.7.1: fixes for problems seen on a real Redmi Note 14 Pro 5G (HyperOS 3).
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:laine/data/repository.dart';
import 'package:laine/engine/ask.dart';
import 'package:laine/engine/chat.dart';
import 'package:laine/engine/copy.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/state/session.dart';
import 'package:laine/ui/calendar_tab.dart';
import 'package:laine/ui/library_screen.dart';
import 'package:laine/ui/shell.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

/// Period started yesterday and only that first day was logged (what the device showed).
VaultSnapshot oneDayLogged() {
  final s = regularSnapshot(endOffset: 1);
  return VaultSnapshot(mode: s.mode, starts: s.starts, logs: {for (final e in s.logs.entries) if (e.key < today) e.key: e.value});
}

Future<void> waitFor(WidgetTester tester, Finder f) async {
  for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
  }
  expect(f, findsWidgets);
}

void main() {
  setUp(rootBundle.clear);

  group('Ask Laine: small talk and vague questions (device: "hi" got "see a doctor")', () {
    const ctx = ChatContext(mode: LifeMode.cycling);

    test('Greetings, thanks, help and goodbyes get a social reply', () {
      expect(smallTalkOf('hi'), SmallTalk.greet);
      expect(smallTalkOf('Hello Laine!'), SmallTalk.greet);
      expect(smallTalkOf('kumusta po'), SmallTalk.greet);
      expect(smallTalkOf('salamat po'), SmallTalk.thanks);
      expect(smallTalkOf('what can you do?'), SmallTalk.help);
      expect(smallTalkOf('bye'), SmallTalk.bye);
      expect(smallTalkOf('hi my period is late'), isNull, reason: 'a real question is answered as one');
      final r = replyTo('hi', const [], ctx);
      expect(r.node.id, 'greet');
      expect(r.node.text, isNot(contains('doctor')));
      expect(r.node.options, isNotEmpty);
      expect(replyTo('kumusta', const [], ctx).node.text, contains('Ako si Laine'));
    });

    test('"Why is my period like that?" asks what changed instead of guessing', () {
      expect(isVaguePeriodQuestion('whys ganon ang regla ko?'), isTrue);
      expect(isVaguePeriodQuestion('is my period normal'), isTrue);
      expect(isVaguePeriodQuestion('my period is late'), isFalse);
      expect(isVaguePeriodQuestion('heavy period with clots'), isFalse);
      final r = replyTo('whys ganon ang regla ko?', const [], ctx);
      expect(r.node.id, 'clarify-period');
      expect(r.node.text, contains('regla'));
      expect([for (final o in r.node.options) o.article ?? o.next], containsAll(['late', 'heavy', 'cramps', 'color', 'irregular']));
    });

    test('Crisis help still comes before everything', () {
      expect(replyTo('hi i want to die', const [], ctx).node.crisis, isTrue);
    });

    test('A miss suggests other words before a professional', () {
      final r = replyTo('quantum physics', const [LibraryArticle('a', 'Cramps', 'cramps', 'x')], ctx);
      expect(r.node.id, 'none');
      expect(r.node.text, startsWith("I couldn't find that"));
    });
  });

  group('Today: a period day that is not logged yet (device: "Period · Day 2" + "Period around Jan 18")', () {
    test('Estimated period days say so, and the headline names the NEXT period', () {
      final s = oneDayLogged();
      final m = TodayModel.from(s, today);
      final h = heroFor(mode: s.mode, p: m.prediction, day: today, starts: s.starts, isBleeding: s.isBleeding);
      expect(h.eyebrow, 'Period · Day 2 (estimated)');
      expect(h.head, startsWith('Next period\naround '));
      expect(h.sub, "Still bleeding? Log today's flow");
    });

    test('Once two or more days are logged and then stop, the period has ended', () {
      bool b(int d) => d >= 100 && d <= 102;
      expect(periodLikelyUnlogged(104, [100], b), isFalse);
      expect(periodLikelyUnlogged(101, [100], (d) => d == 100), isTrue);
      expect(periodLikelyUnlogged(106, [100], (d) => d == 100), isFalse, reason: 'only days 2 to 5');
      expect(dayStatus(day: 101, today: 101, starts: [100], isBleeding: (d) => d == 100), 'Cycle day 2 · Period likely, not logged');
    });

    testWidgets('Today renders that state without overflow, in Dawn and Dusk', (tester) async {
      for (final dusk in [false, true]) {
        await pumpShell(tester, oneDayLogged(), size: const Size(393, 2200), dusk: dusk);
        expect(find.textContaining('(estimated)'), findsOneWidget);
        expect(find.text('Cycle day\u00A02'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('Library: topic tiles in a row share one height (device: uneven tiles)', () {
    testWidgets('A two-line topic name does not leave its neighbour short', (tester) async {
      await pumpShell(tester, regularSnapshot(), size: const Size(393, 2400));
      showLibrary(tester.element(find.byType(HomeShell)));
      await waitFor(tester, find.byKey(const ValueKey('library-featured')));
      final a = tester.getRect(find.byKey(const ValueKey('library-branch-Cycle basics')));
      final b = tester.getRect(find.byKey(const ValueKey('library-branch-Puberty and first periods')));
      expect(a.top, b.top);
      expect(a.height, b.height);
      expect(tester.takeException(), isNull);
    });
  });
}
