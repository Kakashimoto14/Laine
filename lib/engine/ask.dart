/// Ask Laine offline: keyword retrieval over the library bundled with the app
/// (`assets/ask/library.json`). Crisis phrases, in English or Filipino, always win first and
/// never depend on the library loading. Pure Dart.
library;

import 'dart:convert';
import 'dart:math' as math;

class LibraryArticle {
  const LibraryArticle(this.id, this.title, this.tags, this.body, {this.answer, this.points = const []});
  final String id;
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
          ),
      ],
    );
  }
}

const String libraryAssetPath = 'assets/ask/library.json';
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
  final words = question.toLowerCase().split(_nonWord).where((w) => w.length > 2 && !askStopwords.contains(w)).toList();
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
