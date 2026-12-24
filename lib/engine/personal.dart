/// Ask Laine's personal answers: questions about her own data ("when is my next period?",
/// "how often do I get cramps?") answered from what she logged on this phone. Pure Dart.
/// Everything here is counted or already predicted elsewhere; nothing is guessed, and no
/// condition is ever named.
library;

import 'catalog.dart' show allTiles, symptomLabel;
import 'copy.dart' show UiPhase, lifeStageName;
import 'dates.dart';
import 'models.dart';
import 'predictor.dart';
import 'symptoms.dart';

/// Her own data, as Ask Laine may use it.
class MyData {
  const MyData({
    required this.today,
    required this.mode,
    required this.prediction,
    this.starts = const [],
    this.logs = const {},
    this.cycleLengths = const [],
    this.phase,
    this.pregnancyWeek,
    this.quiet = false,
  });
  final int today;
  final LifeMode mode;
  final Prediction prediction;
  final List<int> starts;
  final Map<int, DayLog> logs;
  final List<int> cycleLengths;
  final UiPhase? phase;
  final int? pregnancyWeek;

  /// Recovering after a loss: no forecasts and no "late" talk.
  final bool quiet;

  bool get forecasts => prediction.live && !quiet;
}

class PersonalAnswer {
  const PersonalAnswer(this.id, this.text, {this.points = const [], this.articles = const []});
  final String id;
  final String text;
  final List<String> points;

  /// Library articles that explain more, by id.
  final List<String> articles;
}

RegExp _re(String s) => RegExp(s, caseSensitive: false);

const _p = r'(period|regla|mens|dalaw|menstruation)';
// Words that make it a different question ("when will my first period come?", "when should I
// worry about my period?"), which the library answers.
final _notHerNext = _re(r'\b(first|unang?|last|huli\w*|nakaraan\w*|after|pagkatapos|back|return|babalik|baby|birth|breastfeed\w*|test|worry|doctor|doktor|heavy|malakas|pain\w*|masakit|cramps?|late|delay\w*|missed|pregnan\w*|buntis|normal|stop|end|over|titigil|matatapos)\b');
final _notHerFertile = _re(r'\b(why|bakit|pain\w*|masakit|spotting|bleed\w*|test|kit|signs?|cramps?)\b');
final _me = _re(r'\b(i|my|me|ko|ako)\b');
final _next = _re('\\b(next|susunod)\\b.*\\b$_p\\b|\\b(when|kailan|kelan)\\b.*\\b(my|will|is|ang|yung|ako|ko)\\b.*\\b$_p\\b|\\b$_p\\b.*\\b(due|expected|darating|kailan|kelan)\\b');
final _last = _re('\\b(when|kailan|kelan|what)\\b.*\\b(last|huli\\w*|nakaraan\\w*)\\b.*\\b$_p\\b');
final _day = _re(r"\b(cycle day|day of my cycle|what day am i|(what|which|anong|ano ang) (cycle )?phase|phase am i|araw (na )?(ng|sa) cycle|nasaan (na )?ako sa cycle)\b");
final _fertile = _re(r'\b(am i|when am i|my|kailan ako|kelan ako|fertile (ba )?ako|ako)\b.*\b(fertile|ovulat\w*|obulasyon)\b|\b(fertile|ovulation) (window|days?) ko\b|\bfertile ba ako\b');
final _length = _re(r'\b(how (long|regular|many days)|average|gaano (kahaba|katagal)|regular)\b.*\b(my|ko|ako)\b.*\b(cycle|cycles|period|periods|regla|mens)\b|\b(my|ko)\b.*\b(cycle|cycles)\b.*\b(regular|long|average|length|normal)\b|\bregular ba (ang )?(regla|mens|cycle)\b');
final _know = _re(r'\bwhat do you know about me\b|\bwhat (data|information) do you (have|use)\b|\bano ang alam mo (tungkol )?sa akin\b');
final _logged = _re(r'\bwhat did i log\b|\bwhat have i logged\b|\bano ang (na-?log|nilog) ko\b');
final _history = _re(r'\bhow (often|many (times|days))\b|\bwhen did i last\b|\blast time\b|\bdo i (always|usually|often|keep)\b|\bdid i (log|have|get)\b|\bhow long do my\b|\bmy \w+( \w+)? history\b|\bgaano (ako )?kadalas\b|\bkailan (ako )?huling\b|\bilang beses\b|\blagi ba ako\b');

/// Answers [question] from [d] when it is about her own data; otherwise null. [read] is the
/// same question with Filipino words already read as English (see normalizeTaglish).
PersonalAnswer? personalAnswer(String question, String read, MyData d, {bool fil = false}) {
  final q = question.toLowerCase();
  if (_know.hasMatch(q)) return _whatIKnow(d, fil);
  if (_logged.hasMatch(q)) return _loggedToday(d, fil);
  if (_history.hasMatch(q) && _me.hasMatch(q)) {
    final code = symptomIn('$q $read');
    if (code != null) return _symptom(code, d, fil);
  }
  if (_last.hasMatch(q)) return _lastPeriod(d, fil);
  if (_day.hasMatch(q)) return _cycleDay(d, fil);
  if (_length.hasMatch(q)) return _cycleLength(d, fil);
  if (_fertile.hasMatch(q) && !_notHerFertile.hasMatch(q)) return _fertileDays(d, fil);
  if (_next.hasMatch(q) && !_notHerNext.hasMatch(q)) return _nextPeriod(d, fil);
  return null;
}

/// One line that connects a library answer to her own log, or null when there is nothing
/// useful to say.
String? personalLead(String articleId, MyData d, {bool fil = false}) {
  if (d.mode == LifeMode.pregnant || d.quiet) return null;
  final code = const {
    'cramps': 'Cramps',
    'schoolpain': 'Cramps',
    'severepain': 'Cramps',
    'pelvic': 'Pelvic pain',
    'anemia': 'Fatigue',
    'pms': 'Mood swings',
  }[articleId];
  if (code != null) {
    final s = summarizeSymptom(code, d.logs, d.starts, today: d.today);
    if (s.totalDays < 2 || s.lastDay == null) return null;
    final name = s.label.toLowerCase();
    return fil
        ? 'Sa log mo: ${s.totalDays} araw na may $name, huli noong ${fmtDay(s.lastDay!)}.'
        : 'From your log: $name on ${s.totalDays} days, last on ${fmtDay(s.lastDay!)}.';
  }
  final p = d.prediction;
  switch (articleId) {
    case 'late' when d.forecasts && !p.pill && p.next != null:
      if (p.beyondText != null) return p.beyondText;
      if (d.today >= p.next!.lo) {
        return fil
            ? 'Sa tantiya ni Laine, inaasahan ito sa pagitan ng ${fmtDay(p.next!.lo)} at ${fmtDay(p.next!.hi)}, kaya pasok ka pa.'
            : "By your own pattern it's expected between ${fmtDay(p.next!.lo)} and ${fmtDay(p.next!.hi)}, so you're still inside that window.";
      }
      return fil
          ? 'Sa tantiya ni Laine, sa pagitan pa ito ng ${fmtDay(p.next!.lo)} at ${fmtDay(p.next!.hi)}.'
          : "By your own pattern it isn't due yet: it's expected between ${fmtDay(p.next!.lo)} and ${fmtDay(p.next!.hi)}.";
    case 'cycle' || 'irregular' || 'teencycle' when d.cycleLengths.length >= 2:
      return _lengthLine(d, fil);
  }
  return null;
}

/// The logger symptom named in [text], longest name first, or null.
String? symptomIn(String text) {
  final t = text.toLowerCase();
  final codes = [
    for (final tile in allTiles)
      if (tile.id.startsWith('sym:')) tile.id.substring(4),
  ]..sort((a, b) => b.length.compareTo(a.length));
  for (final c in codes) {
    final name = symptomLabel(c).toLowerCase();
    final stem = name.endsWith('s') && name.length > 4 ? name.substring(0, name.length - 1) : name;
    if (RegExp('\\b${RegExp.escape(stem)}').hasMatch(t)) return c;
  }
  return null;
}

/// The library article about a method with no monthly bleed.
String methodArticle(HormonalMethod m) => switch (m) {
      HormonalMethod.iud => 'iud',
      HormonalMethod.implant => 'implant',
      HormonalMethod.shot => 'shot',
      _ => 'pill',
    };

/// Why there is no forecast, in words, or null when there is one.
PersonalAnswer? _noForecast(String id, MyData d, bool fil) {
  if (d.forecasts) return null;
  if (d.prediction.needsData) {
    return PersonalAnswer(id, fil ? 'I-log muna ang huli mong regla para makapagsimula akong magtantiya.' : 'Log your last period first, and I can start predicting from day one.');
  }
  if (d.prediction.steady) {
    final phrase = d.prediction.method.phrase;
    return PersonalAnswer(
        id,
        fil
            ? 'Hindi ako nagtatantiya ng regla habang gumagamit ka ng hormonal birth control na walang buwanang pagdurugo.'
            : 'I do not guess period dates while you are on $phrase, because bleeding on it does not follow a monthly cycle.',
        articles: [methodArticle(d.prediction.method)]);
  }
  return PersonalAnswer(
      id,
      fil
          ? 'Naka-pause ang tantiya ng regla sa life stage mo ngayon (${lifeStageName(d.mode)}).'
          : 'Period predictions are paused right now${d.quiet ? ' while you recover' : ' in your life stage (${lifeStageName(d.mode)})'}.');
}

PersonalAnswer _nextPeriod(MyData d, bool fil) {
  final none = _noForecast('my-next', d, fil);
  if (none != null) return none;
  final p = d.prediction;
  final n = p.next;
  if (p.beyondText != null || n == null) {
    return PersonalAnswer('my-next', p.beyondText ?? (fil ? 'Wala pa akong sapat na tala.' : "I don't have enough to go on yet."), articles: const ['late']);
  }
  final basis = d.cycleLengths.length < 2
      ? (fil ? 'Natututo pa ako. Mas eksakto ito pagkatapos ng 2 buong cycle.' : "I'm still learning your rhythm. This sharpens after 2 full cycles.")
      : (fil ? 'Batay sa ${d.cycleLengths.length} cycle na nilog mo.' : 'Based on ${d.cycleLengths.length} cycles you logged.');
  final open = d.today >= n.lo;
  return PersonalAnswer(
    'my-next',
    fil
        ? (open ? 'Puwede na itong dumating anumang araw, hanggang ${fmtDay(n.hi)}.' : 'Malamang bandang ${fmtDay(n.mid)}.')
        : (open ? 'It could start any day now, up to ${fmtDay(n.hi)}.' : 'Most likely around ${fmtDay(n.mid)}.'),
    points: [
      if (!open) fil ? 'Puwede mula ${fmtDay(n.lo)} hanggang ${fmtDay(n.hi)}.' : 'It could start anywhere from ${fmtDay(n.lo)} to ${fmtDay(n.hi)}.',
      if (!p.pill) basis,
      fil ? 'Tantiya lang ito, hindi pangako.' : 'This is an estimate, not a promise.',
    ],
  );
}

PersonalAnswer _lastPeriod(MyData d, bool fil) {
  final past = [for (final s in d.starts) if (s <= d.today) s]..sort();
  if (past.isEmpty) {
    return PersonalAnswer('my-last', fil ? 'Wala ka pang nalo-log na regla.' : "You haven't logged a period yet.");
  }
  final s = past.last;
  var end = s;
  while (d.logs[end + 1]?.bleeding ?? false) {
    end++;
  }
  final days = end - s + 1;
  if (end >= d.today) {
    return PersonalAnswer('my-last', fil ? 'May regla ka ngayon: nagsimula noong ${fmtDay(s)}, ika-$days araw.' : "You're on it now: it started ${fmtDay(s)}, and today is day $days.");
  }
  return PersonalAnswer(
      'my-last',
      fil
          ? 'Nagsimula ang huli mong regla noong ${fmtDay(s)} at tumagal nang $days araw.'
          : 'Your last period started ${fmtDay(s)} and lasted $days ${days == 1 ? 'day' : 'days'}.',
      points: [fil ? '${d.today - s} araw na ang nakalipas mula nang magsimula ito.' : 'That was ${d.today - s} days ago.']);
}

PersonalAnswer _cycleDay(MyData d, bool fil) {
  if (d.mode == LifeMode.pregnant && d.pregnancyWeek != null) {
    return PersonalAnswer('my-day', fil ? 'Nasa ika-${d.pregnancyWeek} linggo ka ng pagbubuntis.' : "You're in week ${d.pregnancyWeek} of pregnancy.");
  }
  final none = _noForecast('my-day', d, fil);
  if (none != null) return none;
  final cd = d.prediction.cycleDay;
  if (d.prediction.pill) return PersonalAnswer('my-day', fil ? 'Nasa ika-$cd araw ka ng ${d.prediction.method.cycleName.toLowerCase()} mo.' : "You're on day $cd of your ${d.prediction.method.cycleName.toLowerCase()}.");
  final phase = switch (d.phase) {
    UiPhase.period => 'your period',
    UiPhase.follicular => 'the follicular phase, the days before ovulation',
    UiPhase.fertile => d.mode == LifeMode.teen ? 'the middle of your cycle' : 'your likely fertile window',
    UiPhase.luteal => 'the luteal phase, after ovulation',
    UiPhase.premenstrual => 'the late luteal phase, the days before a period',
    _ => null,
  };
  return PersonalAnswer(
    'my-day',
    fil ? 'Nasa cycle day $cd ka.' : "You're on cycle day $cd.",
    points: [if (phase != null) fil ? 'Malamang: $phase.' : 'Likely $phase.'],
    articles: const ['phases'],
  );
}

String _lengthLine(MyData d, bool fil) {
  final l = d.cycleLengths;
  final avg = (l.reduce((a, b) => a + b) / l.length).round();
  final lo = l.reduce((a, b) => a < b ? a : b), hi = l.reduce((a, b) => a > b ? a : b);
  return fil
      ? 'Sa huling ${l.length} cycle mo, ang average ay $avg araw (mula $lo hanggang $hi).'
      : 'Your last ${l.length} cycles averaged $avg days, ranging from $lo to $hi.';
}

PersonalAnswer _cycleLength(MyData d, bool fil) {
  final l = d.cycleLengths;
  if (l.length < 2) {
    return PersonalAnswer('my-cycle', fil ? 'Kailangan ko ng 2 buong cycle para masagot ito.' : 'I need 2 full cycles to answer that. Keep logging when each period starts.', articles: const ['cycle']);
  }
  // The usual ranges are the ones in the sourced "cycle" and "teencycle" articles.
  final teen = d.mode == LifeMode.teen;
  final lo = teen ? 21 : 24, hi = teen ? 45 : 38;
  final inside = l.every((x) => x >= lo && x <= hi);
  return PersonalAnswer(
    'my-cycle',
    _lengthLine(d, fil),
    points: [
      if (inside)
        fil ? 'Lahat ay pasok sa karaniwang $lo–$hi araw.' : 'All of them fall in the usual $lo to $hi days.'
      else
        fil ? 'May ilan na labas sa karaniwang $lo–$hi araw. Banggitin ito sa doktor kung umuulit.' : 'Some fall outside the usual $lo to $hi days. Mention it to a doctor if it keeps happening.',
    ],
    articles: [teen ? 'teencycle' : 'cycle'],
  );
}

PersonalAnswer? _fertileDays(MyData d, bool fil) {
  if (d.mode == LifeMode.teen) return null; // the library explains ovulation instead
  final none = _noForecast('my-fertile', d, fil);
  if (none != null) return none;
  final f = d.prediction.fertile;
  if (d.prediction.pill || f == null) {
    return PersonalAnswer('my-fertile', fil ? 'Naka-off ang fertile window habang gumagamit ka ng hormonal birth control.' : 'Fertile-window forecasts are off while you use hormonal birth control.', articles: const ['pill']);
  }
  final now = f.contains(d.today);
  return PersonalAnswer(
    'my-fertile',
    fil
        ? (now ? 'Malamang fertile ka ngayon, hanggang ${fmtDay(f.hi)}.' : 'Tantiyang fertile days: ${fmtRange(f.lo, f.hi)}.')
        : (now ? "You're likely in your fertile window now, until ${fmtDay(f.hi)}." : 'Your likely fertile days: ${fmtRange(f.lo, f.hi)}.'),
    points: [fil ? 'Tantiya lang ito. Huwag gamitin bilang birth control.' : 'This is an estimate. Never use it as birth control.'],
    articles: const ['ovulation'],
  );
}

PersonalAnswer _symptom(String code, MyData d, bool fil) {
  final s = summarizeSymptom(code, d.logs, d.starts, today: d.today);
  final name = s.label.toLowerCase();
  if (s.totalDays == 0) {
    return PersonalAnswer('my-symptom', fil ? 'Wala ka pang nalo-log na $name.' : "You haven't logged $name yet.",
        points: [fil ? 'I-log ito kapag nangyari para makita ko ang pattern.' : 'Log it when it happens and I can show you the pattern.']);
  }
  final byPhase = <String, int>{};
  for (final e in d.logs.entries) {
    if (!e.value.symptoms.contains(code)) continue;
    final ph = phaseOf(e.key, d.starts, d.prediction.typical);
    if (ph != null) byPhase[ph] = (byPhase[ph] ?? 0) + 1;
  }
  String? when;
  if (s.totalDays >= 3 && byPhase.isNotEmpty) {
    final top = byPhase.entries.reduce((a, b) => b.value > a.value ? b : a);
    if (top.value / s.totalDays >= 0.6) {
      when = switch (top.key) {
        'period' => 'Mostly during your period.',
        'premenstrual' => 'Mostly in the week before your period.',
        'luteal' => 'Mostly after ovulation.',
        'ovulation' => 'Mostly around mid-cycle.',
        _ => 'Mostly in the days after your period.',
      };
    }
  }
  return PersonalAnswer(
    'my-symptom',
    fil
        ? 'Nag-log ka ng $name sa ${s.totalDays} araw, huli noong ${fmtDay(s.lastDay!)}.'
        : 'You logged $name on ${s.totalDays} ${s.totalDays == 1 ? 'day' : 'days'}, most recently ${fmtDay(s.lastDay!)}.',
    points: [
      if (s.completed.length >= 2) s.comparison(),
      ?when,
    ],
  );
}

PersonalAnswer _loggedToday(MyData d, bool fil) {
  final l = d.logs[d.today];
  final items = [
    if (l != null && l.flow != FlowLevel.none) '${l.flow.name} flow',
    // Self-harm notes are never read back in chat.
    for (final s in l?.symptoms ?? const <String>[]) symptomLabel(s).toLowerCase(),
  ];
  if (items.isEmpty) return PersonalAnswer('my-log', fil ? 'Wala ka pang nalo-log ngayong araw.' : "You haven't logged anything today.");
  return PersonalAnswer('my-log', fil ? 'Ngayong araw: ${items.join(', ')}.' : 'Today you logged: ${items.join(', ')}.');
}

PersonalAnswer _whatIKnow(MyData d, bool fil) {
  final top = loggedSymptoms(d.logs).take(3).map((e) => symptomLabel(e.$1).toLowerCase()).join(', ');
  return PersonalAnswer(
    'my-data',
    fil ? 'Ang nilog mo lang dito, at hindi ito umaalis sa phone mo.' : 'Only what you logged here, and it never leaves this phone through me.',
    points: [
      'Life stage: ${lifeStageName(d.mode)}',
      '${d.starts.length} period ${d.starts.length == 1 ? 'start' : 'starts'} and ${d.logs.length} logged ${d.logs.length == 1 ? 'day' : 'days'}',
      if (top.isNotEmpty) 'Most logged: $top',
      fil ? 'Hindi ko sine-save ang mga tanong mo.' : "I don't save your questions.",
    ],
  );
}
