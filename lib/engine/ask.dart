/// Ask Laine offline: keyword retrieval over the library bundled with the app
/// (`assets/ask/library.json`). Crisis phrases, in English or Filipino, always win first and
/// never depend on the library loading. Pure Dart.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'models.dart' show LifeMode;

/// Where an article's facts come from. Only organizations and pages that were actually
/// consulted are listed; an article without any is marked as needing sources.
class ArticleSource {
  const ArticleSource(this.org, this.title, [this.url]);
  final String org;
  final String title;
  final String? url;
}

/// Content review state. No article claims OB-GYN review until one has happened and is
/// recorded in the library file (see docs/CONTENT_REVIEW.md).
enum ReviewStatus { needsSources, sourcesLinked, clinicallyReviewed }

ReviewStatus reviewStatusFrom(String? s) => switch (s) {
      'clinically-reviewed' => ReviewStatus.clinicallyReviewed,
      'sources-linked' => ReviewStatus.sourcesLinked,
      _ => ReviewStatus.needsSources,
    };

class LibraryArticle {
  const LibraryArticle(this.id, this.title, this.tags, this.body,
      {this.answer,
      this.points = const [],
      this.branch = '',
      this.sources = const [],
      this.review = ReviewStatus.needsSources,
      this.checked,
      this.reviewer,
      this.filipino});
  final String id;

  /// Filipino draft translation, if any. Always shown labelled as a draft: no
  /// Filipino-speaking clinician has reviewed it yet.
  final FilipinoDraft? filipino;

  /// One of the 13 library categories.
  final String branch;
  final List<ArticleSource> sources;
  final ReviewStatus review;

  /// When the sources were last checked (YYYY-MM).
  final String? checked;

  /// Name of the reviewing clinician, recorded only after a real review.
  final String? reviewer;

  /// One plain line about the article's review state, for the reader.
  String get reviewLine => switch (review) {
        ReviewStatus.clinicallyReviewed => 'Reviewed by ${reviewer ?? 'an OB-GYN'}${checked == null ? '' : ' · ${monthLabel(checked!)}'}',
        ReviewStatus.sourcesLinked => 'Sources checked${checked == null ? '' : ' ${monthLabel(checked!)}'} · Not yet reviewed by an OB-GYN',
        ReviewStatus.needsSources => 'Sources being added · Not yet reviewed by an OB-GYN',
      };
  final String title;
  final String tags;

  /// The whole answer as one paragraph (used for search, the PDF and screen readers).
  final String body;

  /// Bottom line first (1–2 sentences), then 2–3 short bullets: built for 5-second scanning.
  final String? answer;
  final List<String> points;

  /// Words in the full answer (target 35–65).
  int get words => body.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
}

/// A Filipino rendering of one article. [reviewed] stays false until a qualified
/// Filipino-speaking clinician signs it off; the app labels unreviewed text as a draft.
class FilipinoDraft {
  const FilipinoDraft(this.title, this.answer, this.points, {this.reviewed = false});
  final String title;
  final String answer;
  final List<String> points;
  final bool reviewed;

  String get label => reviewed ? 'Filipino' : 'Filipino · draft translation, not yet clinically reviewed';
}

class AskLibrary {
  const AskLibrary(this.status, this.articles);
  final String status;
  final List<LibraryArticle> articles;

  static AskLibrary fromJson(String source) {
    final m = jsonDecode(source) as Map<String, dynamic>;
    final list = (m['articles'] as List<dynamic>).cast<Map<String, dynamic>>();
    return AskLibrary(
      m['status'] as String? ?? libraryReviewStatus,
      [
        for (final a in list)
          LibraryArticle(
            a['id'] as String,
            a['title'] as String,
            a['tags'] as String,
            a['body'] as String,
            answer: a['answer'] as String?,
            points: [for (final x in (a['points'] as List<dynamic>? ?? const [])) x as String],
            branch: a['branch'] as String? ?? '',
            sources: [
              for (final x in (a['sources'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>())
                ArticleSource(x['org'] as String, x['title'] as String, x['url'] as String?),
            ],
            review: reviewStatusFrom(a['review'] as String?),
            checked: a['checked'] as String?,
            reviewer: a['reviewer'] as String?,
            filipino: switch (a['tl']) {
              final Map<String, dynamic> t => FilipinoDraft(
                  t['title'] as String,
                  t['answer'] as String,
                  [for (final x in (t['points'] as List<dynamic>? ?? const [])) x as String],
                  reviewed: t['status'] == 'reviewed',
                ),
              _ => null,
            },
          ),
      ],
    );
  }
}

const String libraryAssetPath = 'assets/ask/library.json';

/// "2026-12" → "Dec 2026".
String monthLabel(String ym) {
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final p = ym.split('-');
  final i = p.length == 2 ? int.tryParse(p[1]) : null;
  return i == null || i < 1 || i > 12 ? ym : '${m[i - 1]} ${p[0]}';
}

/// Up to [n] related articles: same category first, then shared tags.
List<LibraryArticle> relatedArticles(LibraryArticle a, List<LibraryArticle> all, {int n = 3}) {
  final tags = a.tags.toLowerCase().split(' ').where((w) => w.length > 3).toSet();
  int score(LibraryArticle b) => (b.branch == a.branch ? 3 : 0) + b.tags.toLowerCase().split(' ').where(tags.contains).length;
  final others = [for (final b in all) if (b.id != a.id && score(b) > 0) b]..sort((x, y) => score(y).compareTo(score(x)));
  return others.take(n).toList();
}

/// Library search: the Ask ranking first, then any title or tag containing the text.
List<LibraryArticle> searchLibrary(String query, List<LibraryArticle> all) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return all;
  final ranked = ask(query, all).results;
  final rest = [
    for (final a in all)
      if (!ranked.contains(a) && ('${a.title} ${a.tags} ${a.branch}'.toLowerCase().contains(q) || normalizeTaglish(q) != q && ask(q, [a]).results.isNotEmpty)) a,
  ];
  return [...ranked, ...rest];
}
const String libraryReviewStatus = 'Draft · Pending OB-GYN review';

/// Crisis phrases (English and Filipino). Kept in code so crisis help never depends on an asset.
const List<String> crisisTerms = [
  'suicid', 'kill myself', 'kill my self', 'end my life', 'end it all', 'want to die', //
  'self harm', 'self-harm', 'cutting myself', 'overdose', 'hurt myself',
  'magpakamatay', 'saktan ang sarili', 'saktan sarili', 'ayoko na mabuhay', 'ayoko nang mabuhay',
  'gusto ko na mamatay', 'gusto kong mamatay', 'laslas',
];

/// Generic words that never count on their own, so "my period is late" matches only "late".
const Set<String> askStopwords = {
  'period', 'periods', 'the', 'and', 'what', 'how', 'why', 'when', 'does', 'did', 'can', 'for', 'with', //
  'are', 'was', 'have', 'has', 'had', 'you', 'your', 'not', 'now', 'this', 'that', 'its', 'about', 'any',
  'get', 'got', 'should', 'there', 'from', 'like', 'feel', 'feeling', 'normal', 'help', 'just', 'too',
  'very', 'really', 'mine', 'myself', 'been', 'being', 'will', 'would', 'could', 'into', 'than', 'then',
  // Common Filipino function words so queries like "hindi ako makatulog" never mis-match tags.
  'hindi', 'ako', 'habang', 'nang', 'lang', 'naman', 'ang', 'mga', 'yung', 'yong', 'kasi', 'para',
};

/// 2-letter clinical abbreviations kept during tokenization.
const Set<String> _shortMedicalTerms = {'lh', 'ec', 'bv'};

/// Filipino and Taglish phrases, read as their English meaning before searching, so
/// "masakit ang puson ko", "delay ako" or "may lumalabas na puti" find the right article.
/// Phrases are matched first (longest first), then single words.
const Map<String, String> taglishPhrases = {
  'sakit ng puson': 'cramps pain',
  'masakit ang puson': 'cramps pain',
  'masakit puson': 'cramps pain',
  'sumasakit ang puson': 'cramps pain',
  'sakit ng ulo': 'headache pain',
  'masakit ang ulo': 'headache pain',
  'hindi pa dumarating': 'late',
  'hindi dumating': 'late',
  'wala pa ang regla': 'late',
  'wala pa akong regla': 'late',
  'unang regla': 'first period',
  'may lumalabas': 'discharge',
  'puting lumalabas': 'discharge',
  'malakas ang regla': 'heavy bleeding',
  'malakas ang dugo': 'heavy bleeding',
  'buo buong dugo': 'clots',
  'masakit umihi': 'uti burning pee',
  'mahapdi umihi': 'uti burning pee',
  'pagkatapos manganak': 'postpartum after birth',
  'pagkatapos ng sex': 'after sex',
  'nakalimutan ko ang pills': 'missed pill',
  'nakalimutan uminom': 'missed pill',
  'gustong mabuntis': 'trying conceive',
  'gusto magka baby': 'trying conceive',
  'gustong magkaanak': 'trying conceive',
  'plan b': 'emergency contraception ec',
  'morning after': 'emergency contraception ec',
  'hot flash': 'hot flashes',
};

const Map<String, String> taglishWords = {
  'regla': 'period', 'mens': 'period', 'menstruation': 'period', 'dalaw': 'period', 'reglá': 'period', //
  'puson': 'cramps', 'balakang': 'pain', 'masakit': 'pain', 'sumasakit': 'pain', 'kirot': 'pain', 'sakit': 'pain',
  'ulo': 'headache',
  'delay': 'late', 'delayed': 'late', 'atrasado': 'late', 'late': 'late',
  'dugo': 'bleeding', 'duguin': 'bleeding', 'patak': 'spotting', 'mantsa': 'spotting',
  'buo': 'clots', 'buong': 'clots',
  'buntis': 'pregnancy pregnant', 'nabuntis': 'pregnancy pregnant', 'pagbubuntis': 'pregnancy pregnant', 'nagbubuntis': 'pregnancy pregnant',
  'nakunan': 'miscarriage loss', 'kunan': 'miscarriage loss',
  'yuzpe': 'emergency contraception ec',
  'panganganak': 'birth', 'nanganak': 'birth', 'manganak': 'birth', 'sanggol': 'baby', 'bata': 'baby',
  'sipa': 'kicks', 'gumagalaw': 'movement',
  'pills': 'pill', 'tableta': 'pill', 'nakalimutan': 'missed', 'kontraseptibo': 'contraception', 'condom': 'condom',
  'lumalabas': 'discharge', 'puti': 'discharge', 'amoy': 'smell', 'mabaho': 'smell', 'kati': 'itching', 'makati': 'itching',
  'ihi': 'pee', 'umihi': 'pee', 'mahapdi': 'burning',
  'lungkot': 'sad', 'malungkot': 'sad', 'iyak': 'sad', 'umiiyak': 'sad', 'galit': 'angry', 'iritable': 'irritable',
  'kaba': 'anxious', 'nerbiyos': 'anxious', 'pagod': 'tired', 'napapagod': 'tired', 'hilo': 'dizzy', 'nahihilo': 'dizzy',
  'tigyawat': 'acne', 'pimples': 'acne', 'buhok': 'hair', 'timbang': 'weight', 'tumaba': 'weight',
  'bukol': 'fibroids', 'myoma': 'fibroids', 'nagme-menopause': 'menopause', 'menopos': 'menopause',
  'pawis': 'sweats', 'pinagpapawisan': 'sweats', 'init': 'hot',
  'makipagtalik': 'sex', 'nakipagtalik': 'sex', 'pagtatalik': 'sex', 'talik': 'sex',
  'regular': 'regular', 'iregular': 'irregular', 'pabago': 'irregular', 'pabagu': 'irregular',
  'itlog': 'egg', 'fertile': 'fertile', 'obulasyon': 'ovulation',
  'dalaga': 'teen', 'dalagita': 'teen',
};

/// Adds the English meaning of any Filipino or Taglish phrase or word in [question].
String normalizeTaglish(String question) {
  var q = ' ${question.toLowerCase()} ';
  final extra = <String>[];
  final phrases = taglishPhrases.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
  for (final ph in phrases) {
    if (q.contains(' $ph ') || q.contains(ph)) {
      extra.add(taglishPhrases[ph]!);
      q = q.replaceAll(ph, ' ');
    }
  }
  for (final w in q.split(RegExp(r'[^a-zà-ž0-9-]+'))) {
    final e = taglishWords[w] ?? _stemmed(w);
    if (e != null && e != w) extra.add(e);
  }
  return extra.isEmpty ? question : '$question ${extra.join(' ')}';
}

/// Filipino verb and noun forms reduced to a root that [taglishWords] knows:
/// "nagdudugo" → dugo, "sumakit" → sakit, "pinapawisan" → pawis, "nahihilo" → hilo.
/// Returns the English meaning, or null. Conservative: a root must be at least 3 letters.
String? _stemmed(String w) {
  if (w.length < 5) return null;
  final seen = <String>{};
  final queue = [w.replaceAll('-', '')];
  const prefixes = ['nakaka', 'naka', 'nagpa', 'magpa', 'nag', 'mag', 'pag', 'ipa', 'ma', 'na', 'pa', 'pi'];
  const suffixes = ['han', 'hin', 'an', 'in'];
  while (queue.isNotEmpty) {
    final x = queue.removeLast();
    if (x.length < 3 || !seen.add(x)) continue;
    final hit = taglishWords[x];
    if (hit != null && x != w) return hit;
    if (seen.length > 40) break;
    for (final p in prefixes) {
      if (x.startsWith(p) && x.length - p.length >= 3) queue.add(x.substring(p.length));
    }
    for (final s in suffixes) {
      if (x.endsWith(s) && x.length - s.length >= 3) queue.add(x.substring(0, x.length - s.length));
    }
    // Infix -um- / -in- after the first consonant: sumakit → sakit, pinawisan → pawisan.
    if (x.length > 4 && (x.substring(1, 3) == 'um' || x.substring(1, 3) == 'in')) queue.add(x[0] + x.substring(3));
    // Reduplicated first syllable: dudugo → dugo, hihilo → hilo.
    if (x.length > 4 && x.substring(0, 2) == x.substring(2, 4)) queue.add(x.substring(2));
    if (x.length > 4 && x[0] == x[2] && 'aeiou'.contains(x[1]) && x[1] == x[3]) queue.add(x.substring(2));
  }
  return null;
}

/// Edit distance with adjacent swaps counted as one edit (so "cramsp" is 1 from "cramps").
/// Returns [cap] + 1 as soon as the distance must exceed [cap].
int _distance(String a, String b, int cap) {
  if ((a.length - b.length).abs() > cap) return cap + 1;
  var before = List<int>.filled(b.length + 1, 0);
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    var best = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      var d = math.min(math.min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + cost);
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) d = math.min(d, before[j - 2] + 1);
      cur[j] = d;
      best = math.min(best, d);
    }
    if (best > cap) return cap + 1;
    before = prev;
    prev = cur;
  }
  return prev[b.length];
}

/// The closest library word for a misspelling ("cramsp" → cramps, "ovualtion" → ovulation),
/// or null. Only for words of 5+ letters: 1 edit up to 7 letters, 2 edits from 8.
String? closestWord(String w, Set<String> vocab) {
  if (w.length < 5 || vocab.contains(w)) return null;
  final cap = w.length >= 8 ? 2 : 1;
  String? best;
  var bestD = cap + 1;
  for (final v in vocab) {
    if (v.length < 4 || (cap == 1 && v[0] != w[0])) continue;
    final d = _distance(w, v, cap);
    if (d < bestD) {
      best = v;
      bestD = d;
    }
  }
  return best;
}

/// True when the question reads as Filipino or Taglish (used to greet in kind).
bool looksFilipino(String question) {
  const markers = {'ang', 'ng', 'ko', 'ako', 'mo', 'ba', 'po', 'na', 'pa', 'kasi', 'bakit', 'paano', 'ano', 'sa', 'may', 'wala', 'hindi', 'lang', 'naman', 'ayoko', 'gusto', 'saktan', 'magpakamatay'};
  final words = question.toLowerCase().split(RegExp(r'[^a-z]+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return false;
  final hits = words.where(markers.contains).length + words.where(taglishWords.containsKey).length;
  return hits >= 2 || hits / words.length >= 0.34;
}

class AskResult {
  const AskResult({this.crisis = false, this.results = const [], this.ambiguous = false, this.corrected = const {}});
  final bool crisis;
  final List<LibraryArticle> results;

  /// A short question that fits two different topics about equally well. The chat asks
  /// which one she means instead of guessing.
  final bool ambiguous;

  /// Misspelled words read as library words ("cramsp" → "cramps"), shown to her.
  final Map<String, String> corrected;
}

final RegExp _nonWord = RegExp(r'[^a-z0-9]+');

bool isCrisisQuestion(String question) {
  final text = question.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  return crisisTerms.any(text.contains);
}

const Set<String> _pregContextWords = {'pregnant', 'pregnancy'};
const Set<String> _pregUrgentWords = {'bleeding', 'spotting', 'pain', 'cramps', 'headache', 'fever', 'dizzy', 'swelling', 'vision', 'shoulder'};

/// Answers [question] from [articles]: whole-word matches only. A title match counts 2 and a
/// tag match 1, each weighted by how rare the word is across the library (so "delay" or
/// "puson" outweigh common words). Results within half of the best score, at most 2.
/// When [mode] is [LifeMode.pregnant] or the query combines pregnancy + warning symptoms,
/// urgent pregnancy warning articles (`pregwarn` / `ectopic`) are prioritized.
AskResult ask(String question, List<LibraryArticle> articles, {LifeMode? mode}) {
  if (isCrisisQuestion(question)) return const AskResult(crisis: true);
  final raw = normalizeTaglish(question)
      .toLowerCase()
      .split(_nonWord)
      .where((w) => (w.length > 2 || _shortMedicalTerms.contains(w)) && !askStopwords.contains(w))
      .toList();
  if (raw.isEmpty || articles.isEmpty) return const AskResult();
  final titles = [for (final a in articles) a.title.toLowerCase().split(_nonWord).toSet()];
  final tags = [for (final a in articles) a.tags.toLowerCase().split(_nonWord).toSet()];
  final vocab = {for (final t in titles) ...t, for (final t in tags) ...t}..removeAll(askStopwords);
  final corrected = <String, String>{};
  final words = <String>[];
  for (final w in raw) {
    final fix = vocab.contains(w) ? null : closestWord(w, vocab);
    if (fix != null) corrected[w] = fix;
    words.add(fix ?? w);
  }
  double weight(String w) {
    var df = 0;
    for (var i = 0; i < articles.length; i++) {
      if (titles[i].contains(w) || tags[i].contains(w)) df++;
    }
    return df == 0 ? 0 : 1 + math.log(articles.length / df);
  }

  final wordSet = words.toSet();
  final pregWarningContext =
      (mode == LifeMode.pregnant || wordSet.any(_pregContextWords.contains)) && wordSet.any(_pregUrgentWords.contains);
  final idf = {for (final w in wordSet) w: weight(w)};
  final scored = <(LibraryArticle, double)>[];
  for (var i = 0; i < articles.length; i++) {
    var score = words.fold<double>(
        0, (s, w) => s + ((titles[i].contains(w) ? 2 : 0) + (tags[i].contains(w) ? 1 : 0)) * idf[w]!);
    if (pregWarningContext) {
      if (articles[i].id == 'pregwarn') score += 12.0;
      if (articles[i].id == 'ectopic' && (wordSet.contains('pain') || wordSet.contains('ectopic') || wordSet.contains('shoulder'))) {
        score += 10.0;
      }
    }
    if (score > 0) scored.add((articles[i], score));
  }
  scored.sort((x, y) => y.$2.compareTo(x.$2));
  final top = scored.isEmpty ? 0.0 : scored.first.$2;
  final results = scored.where((x) => x.$2 >= top / 2).take(2).toList();
  // Ambiguous: one or two content words, two near-equal answers from different topics.
  final ambiguous = !pregWarningContext &&
      results.length == 2 &&
      wordSet.length <= 2 &&
      results[1].$2 >= results[0].$2 * 0.85 &&
      results[0].$1.branch != results[1].$1.branch;
  return AskResult(results: results.map((x) => x.$1).toList(), ambiguous: ambiguous, corrected: corrected);
}
