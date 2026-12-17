/// Ask Laine offline: keyword retrieval over the library bundled with the app
/// (`assets/ask/library.json`). Crisis phrases, in English or Filipino, always win first and
/// never depend on the library loading. Pure Dart.
library;

import 'dart:convert';
import 'dart:math' as math;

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
      {this.answer, this.points = const [], this.branch = '', this.sources = const [], this.review = ReviewStatus.needsSources, this.checked, this.reviewer});
  final String id;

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
  'kill myself', 'suicide', 'end my life', 'self harm', 'self-harm', 'hurt myself', 'want to die', //
  'magpakamatay', 'saktan ang sarili', 'ayoko nang mabuhay',
];

/// Generic words that never count on their own, so "my period is late" matches only "late".
const Set<String> askStopwords = {
  'period', 'periods', 'the', 'and', 'what', 'how', 'why', 'when', 'does', 'did', 'can', 'for', 'with', //
  'are', 'was', 'have', 'has', 'had', 'you', 'your', 'not', 'now', 'this', 'that', 'its', 'about', 'any',
  'get', 'got', 'should', 'there', 'from', 'like', 'feel', 'feeling', 'normal', 'help', 'just', 'too',
  'very', 'really', 'mine', 'myself', 'been', 'being', 'will', 'would', 'could', 'into', 'than', 'then',
};

/// Filipino and Taglish phrases, read as their English meaning before searching, so
/// "masakit ang puson ko", "delay ako" or "may lumalabas na puti" find the right article.
/// Phrases are matched first (longest first), then single words.
const Map<String, String> taglishPhrases = {
  'sakit ng puson': 'cramps pain',
  'masakit ang puson': 'cramps pain',
  'masakit puson': 'cramps pain',
  'sumasakit ang puson': 'cramps pain',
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
  'hot flash': 'hot flashes',
};

const Map<String, String> taglishWords = {
  'regla': 'period', 'mens': 'period', 'menstruation': 'period', 'dalaw': 'period', 'reglá': 'period', //
  'puson': 'cramps', 'balakang': 'pain', 'masakit': 'pain', 'sumasakit': 'pain', 'kirot': 'pain', 'sakit': 'pain',
  'delay': 'late', 'delayed': 'late', 'atrasado': 'late', 'late': 'late',
  'dugo': 'bleeding', 'duguin': 'bleeding', 'patak': 'spotting', 'mantsa': 'spotting',
  'buo': 'clots', 'buong': 'clots',
  'buntis': 'pregnant', 'nabuntis': 'pregnant', 'pagbubuntis': 'pregnancy', 'nagbubuntis': 'pregnant',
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
    final e = taglishWords[w];
    if (e != null && e != w) extra.add(e);
  }
  return extra.isEmpty ? question : '$question ${extra.join(' ')}';
}

/// True when the question reads as Filipino or Taglish (used to greet in kind).
bool looksFilipino(String question) {
  const markers = {'ang', 'ng', 'ko', 'ako', 'mo', 'ba', 'po', 'na', 'pa', 'kasi', 'bakit', 'paano', 'ano', 'sa', 'may', 'wala', 'hindi', 'lang', 'naman'};
  final words = question.toLowerCase().split(RegExp(r'[^a-z]+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return false;
  final hits = words.where(markers.contains).length + words.where(taglishWords.containsKey).length;
  return hits >= 2 || hits / words.length >= 0.34;
}

class AskResult {
  const AskResult({this.crisis = false, this.results = const []});
  final bool crisis;
  final List<LibraryArticle> results;
}

final RegExp _nonWord = RegExp(r'[^a-z0-9]+');

bool isCrisisQuestion(String question) {
  final text = question.toLowerCase();
  return crisisTerms.any(text.contains);
}

/// Answers [question] from [articles]: whole-word matches only. A title match counts 2 and a
/// tag match 1, each weighted by how rare the word is across the library (so "delay" or
/// "puson" outweigh common words). Results within half of the best score, at most 2.
AskResult ask(String question, List<LibraryArticle> articles) {
  if (isCrisisQuestion(question)) return const AskResult(crisis: true);
  final words = normalizeTaglish(question).toLowerCase().split(_nonWord).where((w) => w.length > 2 && !askStopwords.contains(w)).toList();
  if (words.isEmpty || articles.isEmpty) return const AskResult();
  final titles = [for (final a in articles) a.title.toLowerCase().split(_nonWord).toSet()];
  final tags = [for (final a in articles) a.tags.toLowerCase().split(_nonWord).toSet()];
  double weight(String w) {
    var df = 0;
    for (var i = 0; i < articles.length; i++) {
      if (titles[i].contains(w) || tags[i].contains(w)) df++;
    }
    return df == 0 ? 0 : 1 + math.log(articles.length / df);
  }

  final idf = {for (final w in words.toSet()) w: weight(w)};
  final scored = <(LibraryArticle, double)>[];
  for (var i = 0; i < articles.length; i++) {
    final score = words.fold<double>(
        0, (s, w) => s + ((titles[i].contains(w) ? 2 : 0) + (tags[i].contains(w) ? 1 : 0)) * idf[w]!);
    if (score > 0) scored.add((articles[i], score));
  }
  scored.sort((x, y) => y.$2.compareTo(x.$2));
  final top = scored.isEmpty ? 0.0 : scored.first.$2;
  return AskResult(results: scored.where((x) => x.$2 >= top / 2).take(2).map((x) => x.$1).toList());
}
