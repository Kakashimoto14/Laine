/// Ask Laine offline: keyword retrieval over the library bundled with the app
/// (`assets/ask/library.json`). Crisis phrases, in English or Filipino, always win first and
/// never depend on the library loading. Pure Dart.
library;

import 'dart:convert';

class LibraryArticle {
  const LibraryArticle(this.id, this.title, this.tags, this.body);
  final String id;
  final String title;
  final String tags;
  final String body;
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
          LibraryArticle(a['id'] as String, a['title'] as String, a['tags'] as String, a['body'] as String),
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

/// Answers [question] from [articles]: whole-word matches only, title words count 2, tag words 1;
/// results within half of the best score, at most 2.
AskResult ask(String question, List<LibraryArticle> articles) {
  if (isCrisisQuestion(question)) return const AskResult(crisis: true);
  final words = question.toLowerCase().split(_nonWord).where((w) => w.length > 2 && !askStopwords.contains(w)).toList();
  final scored = <(LibraryArticle, int)>[];
  for (final a in articles) {
    final title = a.title.toLowerCase().split(_nonWord).toSet();
    final tags = a.tags.toLowerCase().split(_nonWord).toSet();
    final score = words.fold<int>(0, (s, w) => s + (title.contains(w) ? 2 : 0) + (tags.contains(w) ? 1 : 0));
    if (score > 0) scored.add((a, score));
  }
  scored.sort((x, y) => y.$2.compareTo(x.$2));
  final top = scored.isEmpty ? 0 : scored.first.$2;
  final cut = top / 2 > 1 ? top / 2 : 1;
  return AskResult(results: scored.where((x) => x.$2 >= cut).take(2).map((x) => x.$1).toList());
}
