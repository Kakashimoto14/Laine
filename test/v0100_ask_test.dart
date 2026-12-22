// v0.10.0: Ask Laine answers from her own log, understands more wording offline, and puts
// safety first. Two question sets: one used for tuning, one held out.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:laine/engine/ask.dart';
import 'package:laine/engine/chat.dart';
import 'package:laine/engine/dates.dart';
import 'package:laine/engine/models.dart';
import 'package:laine/engine/personal.dart';
import 'package:laine/state/session.dart';

import 'support.dart';

final List<LibraryArticle> _lib = AskLibrary.fromJson(File(libraryAssetPath).readAsStringSync()).articles;

ChatContext _ctx({LifeMode mode = LifeMode.cycling, int endOffset = 12, int? lmpDay, bool quiet = false}) {
  final s = regularSnapshot(mode: mode, endOffset: endOffset, lmpDay: lmpDay);
  final m = TodayModel.from(s, today);
  return ChatContext(
    mode: mode,
    cycleDay: m.prediction.cycleDay,
    mine: MyData(
        today: today, mode: mode, prediction: m.prediction, starts: s.starts, logs: s.logs, cycleLengths: m.cycleLengths, pregnancyWeek: lmpDay == null ? null : 10, quiet: quiet),
  );
}

List<(String, List<String>)> _questions(String file) => [
      for (final l in File('test/fixtures/$file').readAsLinesSync())
        if (l.contains('=>') && !l.startsWith('#')) (l.split('=>').first.trim(), l.split('=>').last.trim().split(' ')),
    ];

/// (right on the first answer, right answer somewhere on screen, misses in words)
(int, int, List<String>) _score(List<(String, List<String>)> qs) {
  final c = _ctx();
  var first = 0, reach = 0;
  final missed = <String>[];
  for (final (q, want) in qs) {
    final r = replyTo(q, _lib, c);
    final shown = [for (final a in r.articles) a.id];
    final offered = [for (final o in r.node.options) ?o.article];
    final clarify = r.node.id == 'clarify';
    final ok = want.contains('#${r.node.id}') || (clarify ? offered.any(want.contains) : shown.isNotEmpty && want.contains(shown.first));
    if (ok) first++;
    if (ok || [...shown, ...offered].any(want.contains)) {
      reach++;
    } else {
      missed.add('$q → ${r.node.id} $shown $offered');
    }
  }
  return (first, reach, missed);
}

void main() {
  test('Known questions: at least 95% answered first time, 98% with the right answer on screen', () {
    final qs = _questions('ask_questions.txt');
    final (first, reach, missed) = _score(qs);
    // ignore: avoid_print
    print('Ask known set: first $first/${qs.length}, on screen $reach/${qs.length}\n${missed.join('\n')}');
    expect(first / qs.length, greaterThanOrEqualTo(0.95), reason: missed.join('\n'));
    expect(reach / qs.length, greaterThanOrEqualTo(0.98), reason: missed.join('\n'));
  });

  test('Held-out questions: at least 75% first time, 90% on screen', () {
    final qs = _questions('ask_holdout.txt');
    final (first, reach, missed) = _score(qs);
    // ignore: avoid_print
    print('Ask held-out set: first $first/${qs.length}, on screen $reach/${qs.length}\n${missed.join('\n')}');
    expect(first / qs.length, greaterThanOrEqualTo(0.75), reason: missed.join('\n'));
    expect(reach / qs.length, greaterThanOrEqualTo(0.90), reason: missed.join('\n'));
  });

  test('Every crisis phrase goes to crisis help, whatever else is in the sentence', () {
    for (final t in crisisTerms) {
      for (final q in [t, 'my period is late and $t', '$t, when is my next period']) {
        final r = replyTo(q, _lib, _ctx());
        expect(r.node.crisis, isTrue, reason: q);
        expect(r.articles, isEmpty, reason: q);
      }
    }
  });

  test('Heavy bleeding with fainting or trouble breathing is urgent; either alone is not', () {
    for (final q in ['heavy bleeding and I passed out', 'soaking pads and short of breath', 'dinudugo ako at hinihimatay']) {
      expect(replyTo(q, _lib, _ctx()).node.urgent, isTrue, reason: q);
    }
    expect(isUrgentBleeding('my period is heavy'), isFalse);
    expect(isUrgentBleeding('I fainted from period pain'), isFalse);
  });

  group('Personal answers come from the log', () {
    test('Next period, with its range and basis', () {
      final c = _ctx();
      final p = c.mine!.prediction;
      final r = replyTo('When is my next period?', _lib, c);
      expect(r.node.id, 'my-next');
      expect(r.node.text, contains(fmtDay(p.next!.mid)));
      expect(r.node.points.join(' '), allOf(contains(fmtDay(p.next!.lo)), contains(fmtDay(p.next!.hi)), contains('6 cycles'), contains('estimate')));
      expect(replyTo('kailan ang susunod kong regla', _lib, c).node.text, contains(fmtDay(p.next!.mid)));
    });

    test('Last period, cycle length and symptoms are counted, not guessed', () {
      final c = _ctx();
      expect(replyTo('when was my last period', _lib, c).node.text, 'Your last period started Dec 4 and lasted 4 days.');
      expect(replyTo('how long is my cycle', _lib, c).node.text, 'Your last 6 cycles averaged 29 days, ranging from 27 to 31.');
      final s = replyTo('how often do I get cramps', _lib, c).node;
      expect(s.text, contains('You logged cramps on 14 days'));
      expect(s.points, contains('Mostly during your period.'));
      expect(replyTo('how often do I get headaches', _lib, c).node.text, contains("haven't logged headache"));
    });

    test('Fertile days always say they are not birth control, and teens get the library instead', () {
      final r = replyTo('am I fertile today', _lib, _ctx());
      expect(r.node.id, 'my-fertile');
      expect(r.node.points.join(' '), contains('birth control'));
      expect(replyTo('am I fertile today', _lib, _ctx(mode: LifeMode.teen)).node.id, isNot('my-fertile'));
    });

    test('No forecast while pregnant or recovering from a loss', () {
      for (final c in [_ctx(mode: LifeMode.pregnant, lmpDay: today - 70), _ctx(quiet: true)]) {
        final r = replyTo('when is my next period', _lib, c);
        expect(r.node.text, contains('paused'));
      }
      expect(personalLead('late', _ctx(quiet: true).mine!), isNull);
    });

    test('A question about late periods is answered against her own window', () {
      final r = replyTo('my period is late', _lib, _ctx());
      expect(r.articles.first.id, 'late');
      expect(r.node.points.single, contains("isn't due yet"));
    });

    test('Nothing personal without her data, and general questions stay general', () {
      const none = ChatContext(mode: LifeMode.cycling);
      expect(replyTo('when is my next period', _lib, none).node.id, isNot('my-next'));
      for (final q in ['when should I worry about my period', 'when will my first period come', 'when do periods come back after birth', 'when is my period too heavy']) {
        expect(replyTo(q, _lib, _ctx()).node.id, isNot(startsWith('my-')), reason: q);
      }
    });
  });

  test('"Tell me more" and "should I worry" follow the last answer', () {
    final c = _ctx();
    final r = replyTo('blood clots', _lib, c);
    expect(r.articles.first.id, 'clots');
    final more = replyTo('tell me more', _lib, c, previous: r.articles);
    expect(more.node.id, 'more');
    expect(more.articles, isNotEmpty);
    expect(more.articles.map((a) => a.id), isNot(contains('clots')));
    final worry = replyTo('should I worry?', _lib, c, previous: r.articles);
    expect(worry.node.id, 'worry');
    expect(worry.node.text, contains('doctor'));
  });

  test('An answer that is not a clear win offers the next best ones', () {
    // "Heavy" may be the best reading, but she may mean how often to change pads.
    final r = replyTo('need to change pads every hour', _lib, _ctx());
    expect([for (final o in r.node.options) if (o.label.startsWith('Or: ')) o.article], isNotEmpty);
  });
}
