import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/ask.dart';
import '../engine/copy.dart' show Tone;
import '../state/session.dart';
import '../theme/laine_theme.dart';
import 'ask_sheet.dart' show askLibraryProvider;
import 'widgets.dart';

/// The health library: search, categories, saved articles and reading progress.
Future<void> showLibrary(BuildContext context) => showLaineSheet<void>(
      context,
      title: 'Health library',
      full: true,
      scroll: false,
      builder: (_) => const LibraryView(),
    );

/// Opens one article in the reader.
Future<void> showArticle(BuildContext context, LibraryArticle a, {bool filipino = false}) => showLaineSheet<void>(
      context,
      title: a.branch.isEmpty ? 'Article' : a.branch,
      full: true,
      scroll: false,
      builder: (_) => ArticleReader(article: a, filipino: filipino),
    );

/// A calm icon per library category (used in browse tiles and the reader eyebrow).
IconData branchIcon(String b) => switch (b) {
      'Cycle basics' => Icons.autorenew,
      'Puberty and first periods' => Icons.spa_outlined,
      'Bleeding and flow' => Icons.water_drop_outlined,
      'Pain' => Icons.healing_outlined,
      'Mood and PMDD' => Icons.cloud_outlined,
      'Sex and intimacy' => Icons.favorite_border,
      'Contraception' => Icons.shield_outlined,
      'STIs and vaginal health' => Icons.health_and_safety_outlined,
      'Fertility' => Icons.eco_outlined,
      'Pregnancy' => Icons.child_friendly_outlined,
      'Postpartum' => Icons.bedtime_outlined,
      'Conditions' => Icons.monitor_heart_outlined,
      'Perimenopause and menopause' => Icons.wb_twilight_outlined,
      _ => Icons.menu_book_outlined,
    };

Tone branchTone(String b) => switch (b) {
      'Cycle basics' || 'Fertility' || 'Pregnancy' => Tone.sage,
      'Pain' || 'Bleeding and flow' || 'Puberty and first periods' => Tone.rose,
      'Mood and PMDD' || 'Postpartum' || 'Perimenopause and menopause' => Tone.mauve,
      _ => Tone.peach,
    };

/// Source organizations as one short line ("AAFP · ACOG"), or a clear note when missing.
String sourceLine(LibraryArticle a) =>
    a.sources.isEmpty ? 'Sources being added' : {for (final s in a.sources) s.org}.join(' · ');

class LibraryView extends ConsumerStatefulWidget {
  const LibraryView({super.key});

  @override
  ConsumerState<LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends ConsumerState<LibraryView> {
  final _q = TextEditingController();
  String? _branch;
  bool _saved = false;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _openBranch(String? b) => setState(() {
        _branch = b;
        _saved = false;
      });

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final lib = ref.watch(askLibraryProvider);
    final states = ref.watch(sessionProvider.select((s) => s.snapshot?.articles ?? const <String, (bool, int)>{}));
    final all = lib.value?.articles ?? const <LibraryArticle>[];
    final branches = <String>[];
    for (final a in all) {
      if (a.branch.isNotEmpty && !branches.contains(a.branch)) branches.add(a.branch);
    }
    final query = _q.text.trim();
    final browsing = query.isEmpty && _branch == null && !_saved;
    var shown = searchLibrary(query, all);
    if (_branch != null) shown = [for (final a in shown) if (a.branch == _branch) a];
    if (_saved) shown = [for (final a in shown) if (states[a.id]?.$1 ?? false) a];
    int prog(LibraryArticle a) => states[a.id]?.$2 ?? 0;
    final read = all.where((a) => prog(a) >= 2).length;
    final savedCount = all.where((a) => states[a.id]?.$1 ?? false).length;

    Widget body;
    if (all.isEmpty) {
      body = Center(child: Text('Loading…', style: TextStyle(fontSize: 15, color: c.mute)));
    } else if (browsing) {
      final started = all.where((a) => prog(a) == 1).toList();
      // "Start here" picks an unread article that has sources; "Continue reading" is hers.
      final featured = started.isNotEmpty
          ? started.first
          : all.firstWhere((a) => prog(a) == 0 && a.sources.isNotEmpty, orElse: () => all.first);
      body = ListView(
        key: const ValueKey('library-browse'),
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        children: [
          _Featured(article: featured, resume: started.isNotEmpty, onTap: () => showArticle(context, featured)),
          const SizedBox(height: 20),
          Semantics(header: true, child: Text('Topics', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.ink))),
          const SizedBox(height: 10),
          // Two tiles per row, equal height within a row, so a two-line topic name does not
          // leave its neighbour short (seen on device, v0.7.1).
          for (var i = 0; i < branches.length; i += 2)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final b in [branches[i], if (i + 1 < branches.length) branches[i + 1]]) ...[
                    if (b != branches[i]) const SizedBox(width: 10),
                    Expanded(
                      child: _TopicTile(
                        key: ValueKey('library-branch-$b'),
                        branch: b,
                        total: all.where((a) => a.branch == b).length,
                        read: all.where((a) => a.branch == b && prog(a) >= 2).length,
                        onTap: () => _openBranch(b),
                      ),
                    ),
                  ],
                  if (i + 1 >= branches.length) ...[const SizedBox(width: 10), const Expanded(child: SizedBox())],
                ]),
              ),
            ),
        ],
      );
    } else if (shown.isEmpty) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_saved ? 'No saved articles yet. Tap the bookmark in any article to keep it here.' : 'Nothing found. Try another word, in English or Taglish.',
              key: const ValueKey('library-empty'), textAlign: TextAlign.center, style: TextStyle(fontSize: 15, height: 1.4, color: c.mute)),
        ),
      );
    } else {
      body = ListView.separated(
        key: const ValueKey('library-list'),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        itemCount: shown.length,
        separatorBuilder: (_, _) => Divider(height: 1, color: c.line),
        itemBuilder: (context, i) {
          final a = shown[i];
          return _ArticleRow(
            article: a,
            showBranch: _branch == null,
            read: prog(a) >= 2,
            saved: states[a.id]?.$1 ?? false,
            onTap: () => showArticle(context, a),
          );
        },
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
        child: TextField(
          enableIMEPersonalizedLearning: false,
          key: const ValueKey('library-search'),
          controller: _q,
          onChanged: (_) => setState(() {}),
          textInputAction: TextInputAction.search,
          cursorOpacityAnimates: false,
          style: TextStyle(fontSize: 15, color: c.ink),
          decoration: InputDecoration(
            hintText: 'Search in English or Taglish',
            hintStyle: TextStyle(color: c.mute),
            prefixIcon: Icon(Icons.search, color: c.mute),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () => setState(_q.clear),
                    icon: Icon(Icons.close, color: c.mute),
                  ),
            filled: true,
            fillColor: c.card,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide(color: c.line)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide(color: c.line)),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 8),
        child: Row(children: [
          if (_branch != null) ...[
            LaineChip(key: const ValueKey('library-back'), label: '‹ All topics', on: false, onTap: () => _openBranch(null)),
            const SizedBox(width: 8),
          ],
          LaineChip(
            key: const ValueKey('library-saved'),
            label: savedCount > 0 ? 'Saved · $savedCount' : 'Saved',
            on: _saved,
            onTap: () => setState(() => _saved = !_saved),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              all.isEmpty
                  ? ''
                  : browsing
                      ? '${all.length} articles · $read read'
                      : '${shown.length} of ${all.length} articles',
              key: const ValueKey('library-count'),
              textAlign: TextAlign.right,
              maxLines: 2,
              style: TextStyle(fontSize: 13, color: c.mute),
            ),
          ),
        ]),
      ),
      if (_branch != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
          child: Semantics(
            header: true,
            child: Text(_branch!, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c.ink)),
          ),
        ),
      Expanded(child: body),
    ]);
  }
}

class _Featured extends StatelessWidget {
  const _Featured({required this.article, required this.resume, required this.onTap});
  final LibraryArticle article;
  final bool resume;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final a = article;
    final tone = branchTone(a.branch);
    final lead = (a.answer ?? a.body).split(RegExp(r'(?<=\.)\s')).first;
    return LaineCard(
      key: const ValueKey('library-featured'),
      tone: tone,
      onTap: () {
        tapFeedback();
        onTap();
      },
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(branchIcon(a.branch), size: 16, color: c.inkFor(tone)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(resume ? 'Continue reading · ${a.branch}' : 'Start here · ${a.branch}',
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.inkFor(tone))),
          ),
        ]),
        const SizedBox(height: 8),
        Text(a.title, style: TextStyle(fontSize: 20, height: 1.25, fontWeight: FontWeight.w800, color: c.ink)),
        const SizedBox(height: 6),
        Text(lead, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.45, color: c.ink)),
        const SizedBox(height: 10),
        _Meta(article: a),
      ]),
    );
  }
}

/// Sources and review state in one quiet line; never implies a review that did not happen.
class _Meta extends StatelessWidget {
  const _Meta({required this.article});
  final LibraryArticle article;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final reviewed = article.review == ReviewStatus.clinicallyReviewed;
    final has = article.sources.isNotEmpty;
    final icon = reviewed
        ? Icons.verified_outlined
        : (has ? Icons.menu_book_outlined : Icons.pending_outlined);
    return Row(children: [
      Icon(icon, size: 15, color: has ? c.sageInk : c.mute),
      const SizedBox(width: 5),
      Expanded(
        child: Text(sourceLine(article),
            maxLines: 1, overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: has ? c.sageInk : c.mute)),
      ),
    ]);
  }
}

class _TopicTile extends StatelessWidget {
  const _TopicTile({super.key, required this.branch, required this.total, required this.read, required this.onTap});
  final String branch;
  final int total, read;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final tone = branchTone(branch);
    return Semantics(
      button: true,
      label: '$branch, $total articles, $read read',
      excludeSemantics: true,
      child: Material(
        color: c.card,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () {
            tapFeedback();
            onTap();
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 112),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), border: Border.all(color: c.line)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: c.tintFor(tone), borderRadius: BorderRadius.circular(12)),
                child: Icon(branchIcon(branch), size: 18, color: c.inkFor(tone)),
              ),
              const SizedBox(height: 10),
              Text(branch, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14.5, height: 1.25, fontWeight: FontWeight.w700, color: c.ink)),
              const SizedBox(height: 4),
              Text(read == 0 ? '$total articles' : '$read of $total read', style: TextStyle(fontSize: 12.5, color: c.mute)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _ArticleRow extends StatelessWidget {
  const _ArticleRow({required this.article, required this.showBranch, required this.read, required this.saved, required this.onTap});
  final LibraryArticle article;
  final bool showBranch, read, saved;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final a = article;
    return InkWell(
      key: ValueKey('library-item-${a.id}'),
      onTap: () {
        tapFeedback();
        onTap();
      },
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (showBranch)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(a.branch, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.inkFor(branchTone(a.branch)))),
                  ),
                Text(a.title, style: TextStyle(fontSize: 16, height: 1.3, fontWeight: FontWeight.w700, color: c.ink)),
                const SizedBox(height: 6),
                _Meta(article: a),
              ]),
            ),
            if (read)
              Padding(
                padding: const EdgeInsets.only(left: 8, top: 2),
                child: Icon(Icons.check_circle_outline, size: 20, color: c.sageInk, semanticLabel: 'Read'),
              ),
            if (saved)
              Padding(
                padding: const EdgeInsets.only(left: 8, top: 2),
                child: Icon(Icons.bookmark, size: 20, color: c.roseSolid, semanticLabel: 'Saved'),
              ),
          ]),
        ),
      ),
    );
  }
}

/// One article: the answer, its points, sources, review status, related articles, a save
/// button, and reading progress (opened, then read once she reaches the end).
class ArticleReader extends ConsumerStatefulWidget {
  const ArticleReader({super.key, required this.article, this.filipino = false});
  final LibraryArticle article;

  /// Open in Filipino (the draft translation) when the article has one.
  final bool filipino;

  @override
  ConsumerState<ArticleReader> createState() => _ArticleReaderState();
}

class _ArticleReaderState extends ConsumerState<ArticleReader> {
  final _scroll = ScrollController();
  late LibraryArticle _a = widget.article;
  late bool _fil = widget.filipino;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_checkEnd);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(sessionProvider.notifier).markArticle(_a.id, 1);
      _checkEnd();
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _checkEnd() {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    if (p.maxScrollExtent - p.pixels < 24) ref.read(sessionProvider.notifier).markArticle(_a.id, 2);
  }

  void _open(LibraryArticle a) {
    setState(() => _a = a);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    ref.read(sessionProvider.notifier).markArticle(a.id, 1);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkEnd());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final a = _a;
    final saved = ref.watch(sessionProvider.select((s) => s.snapshot?.articles[a.id]?.$1 ?? false));
    final all = ref.watch(askLibraryProvider).value?.articles ?? const <LibraryArticle>[];
    final related = relatedArticles(a, all);
    final body = TextStyle(fontSize: 16, height: 1.55, color: c.ink);
    final tone = branchTone(a.branch);
    final tl = a.filipino;
    final fil = _fil && tl != null;
    final title = fil ? tl.title : a.title;
    final answer = fil ? tl.answer : (a.answer ?? a.body);
    final points = fil ? tl.points : a.points;
    return SingleChildScrollView(
      key: ValueKey('article-${a.id}'),
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(branchIcon(a.branch), size: 16, color: c.inkFor(tone)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(a.branch, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.inkFor(tone))),
          ),
          IconButton(
            key: const ValueKey('article-save'),
            tooltip: saved ? 'Remove from saved' : 'Save',
            onPressed: () {
              tapFeedback();
              ref.read(sessionProvider.notifier).setBookmark(a.id, !saved);
            },
            icon: Icon(saved ? Icons.bookmark : Icons.bookmark_outline, color: c.roseSolid),
          ),
        ]),
        if (tl != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              LaineChip(key: const ValueKey('article-lang-en'), label: 'English', on: !fil, onTap: () => setState(() => _fil = false)),
              const SizedBox(width: 8),
              LaineChip(key: const ValueKey('article-lang-fil'), label: 'Filipino', on: fil, onTap: () => setState(() => _fil = true)),
            ]),
          ),
        Semantics(
          header: true,
          child: Text(title, style: TextStyle(fontSize: 24, height: 1.25, fontWeight: FontWeight.w800, color: c.ink)),
        ),
        // A translation that no clinician has checked must never look like the reviewed text.
        if (fil)
          Padding(
            key: const ValueKey('article-tl-draft'),
            padding: const EdgeInsets.only(top: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.translate, size: 15, color: c.mute),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                    tl.reviewed ? 'Filipino' : 'Draft translation, not yet reviewed by a Filipino-speaking clinician. The English is the source text.',
                    style: TextStyle(fontSize: 12.5, height: 1.35, color: c.mute)),
              ),
            ]),
          ),
        const SizedBox(height: 8),
        _Meta(article: a),
        const SizedBox(height: 16),
        // The bottom line first, set apart so it can be read in five seconds.
        Container(
          key: const ValueKey('article-answer'),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: c.tintFor(tone),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(fil ? 'Sa madaling salita' : 'In short', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.inkFor(tone))),
            const SizedBox(height: 4),
            Text(answer, style: body.copyWith(fontWeight: FontWeight.w600)),
          ]),
        ),
        if (points.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text(fil ? 'Mabuting malaman' : 'Good to know', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
        ],
        for (final p in points)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 9, right: 12),
                child: Container(width: 6, height: 6, decoration: BoxDecoration(color: c.inkFor(tone), shape: BoxShape.circle)),
              ),
              Expanded(child: Text(p, style: body)),
            ]),
          ),
        const SizedBox(height: 20),
        LaineCard(
          key: const ValueKey('article-sources'),
          tone: Tone.sage,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Sources', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.ink)),
            const SizedBox(height: 6),
            if (a.sources.isEmpty)
              Text('Sources are still being added for this article.', style: TextStyle(fontSize: 14, color: c.ink))
            else
              for (final s in a.sources)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(
                      child: Text.rich(
                        TextSpan(children: [
                          TextSpan(text: '${s.org} · ', style: const TextStyle(fontWeight: FontWeight.w700)),
                          TextSpan(text: s.title),
                        ]),
                        style: TextStyle(fontSize: 14, height: 1.4, color: c.ink),
                      ),
                    ),
                    if (s.url != null)
                      IconButton(
                        tooltip: 'Copy link',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: s.url!));
                          ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Link copied')));
                        },
                        icon: Icon(Icons.link, size: 20, color: c.sageInk),
                      ),
                  ]),
                ),
            const SizedBox(height: 4),
            Text(a.reviewLine, key: const ValueKey('article-review'), style: TextStyle(fontSize: 13, color: c.sageInk)),
          ]),
        ),
        const SizedBox(height: 12),
        Text('Educational only. Laine does not diagnose. For anything that worries you, see a doctor, midwife or pharmacist.',
            style: TextStyle(fontSize: 13, height: 1.4, color: c.mute)),
        if (related.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text('Related', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: c.ink)),
          const SizedBox(height: 4),
          for (final r in related)
            InkWell(
              key: ValueKey('article-related-${r.id}'),
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                tapFeedback();
                _open(r);
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(children: [
                  Icon(branchIcon(r.branch), size: 18, color: c.inkFor(branchTone(r.branch))),
                  const SizedBox(width: 10),
                  Expanded(child: Text(r.title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink))),
                  Icon(Icons.chevron_right, color: c.mute),
                ]),
              ),
            ),
        ],
      ]),
    );
  }
}
