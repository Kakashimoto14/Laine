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
Future<void> showArticle(BuildContext context, LibraryArticle a) => showLaineSheet<void>(
      context,
      title: a.branch.isEmpty ? 'Article' : a.branch,
      full: true,
      scroll: false,
      builder: (_) => ArticleReader(article: a),
    );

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

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final lib = ref.watch(askLibraryProvider);
    final states = ref.watch(sessionProvider.select((s) => s.snapshot?.articles ?? const <String, (bool, int)>{}));
    final all = lib.value?.articles ?? const <LibraryArticle>[];
    final branches = [for (final a in all) a.branch].toSet().where((b) => b.isNotEmpty).toList();
    var shown = searchLibrary(_q.text, all);
    if (_branch != null) shown = [for (final a in shown) if (a.branch == _branch) a];
    if (_saved) shown = [for (final a in shown) if (states[a.id]?.$1 ?? false) a];
    final read = all.where((a) => (states[a.id]?.$2 ?? 0) >= 2).length;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
        child: TextField(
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
            filled: true,
            fillColor: c.card,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide(color: c.line)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide(color: c.line)),
          ),
        ),
      ),
      SizedBox(
        height: 60,
        child: ListView(
          key: const ValueKey('library-filters'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          children: [
            LaineChip(
              key: const ValueKey('library-saved'),
              label: 'Saved',
              on: _saved,
              onTap: () => setState(() => _saved = !_saved),
            ),
            const SizedBox(width: 8),
            LaineChip(label: 'All', on: _branch == null, onTap: () => setState(() => _branch = null)),
            for (final b in branches) ...[
              const SizedBox(width: 8),
              LaineChip(key: ValueKey('library-branch-$b'), label: b, on: _branch == b, onTap: () => setState(() => _branch = _branch == b ? null : b)),
            ],
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
        child: Text(
          all.isEmpty ? 'Loading…' : '${shown.length} articles · $read of ${all.length} read',
          key: const ValueKey('library-count'),
          style: TextStyle(fontSize: 13, color: c.mute),
        ),
      ),
      Expanded(
        child: shown.isEmpty && all.isNotEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(_saved ? 'No saved articles yet.' : 'Nothing found. Try another word.',
                      key: const ValueKey('library-empty'), style: TextStyle(fontSize: 15, color: c.mute)),
                ),
              )
            : ListView.separated(
                key: const ValueKey('library-list'),
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                itemCount: shown.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: c.line),
                itemBuilder: (context, i) {
                  final a = shown[i];
                  final st = states[a.id];
                  return InkWell(
                    key: ValueKey('library-item-${a.id}'),
                    onTap: () {
                      tapFeedback();
                      showArticle(context, a);
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 56),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(a.title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: c.ink)),
                              const SizedBox(height: 2),
                              Text(a.branch, style: TextStyle(fontSize: 13, color: c.mute)),
                            ]),
                          ),
                          if ((st?.$2 ?? 0) >= 2)
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Icon(Icons.check_circle_outline, size: 20, color: c.sageInk, semanticLabel: 'Read'),
                            ),
                          if (st?.$1 ?? false)
                            Padding(
                              padding: const EdgeInsets.only(left: 8),
                              child: Icon(Icons.bookmark, size: 20, color: c.roseSolid, semanticLabel: 'Saved'),
                            ),
                        ]),
                      ),
                    ),
                  );
                },
              ),
      ),
    ]);
  }
}

/// One article: the answer, its points, sources, review status, related articles, a save
/// button, and reading progress (opened, then read once she reaches the end).
class ArticleReader extends ConsumerStatefulWidget {
  const ArticleReader({super.key, required this.article});
  final LibraryArticle article;

  @override
  ConsumerState<ArticleReader> createState() => _ArticleReaderState();
}

class _ArticleReaderState extends ConsumerState<ArticleReader> {
  final _scroll = ScrollController();
  late LibraryArticle _a = widget.article;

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
    final body = TextStyle(fontSize: 16, height: 1.5, color: c.ink);
    return SingleChildScrollView(
      key: ValueKey('article-${a.id}'),
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(a.title, style: TextStyle(fontSize: 22, height: 1.25, fontWeight: FontWeight.w800, color: c.ink)),
            ),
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
        const SizedBox(height: 10),
        Text(a.answer ?? a.body, style: body.copyWith(fontWeight: FontWeight.w600)),
        for (final p in a.points)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 9, right: 10),
                child: Container(width: 6, height: 6, decoration: BoxDecoration(color: c.sage, shape: BoxShape.circle)),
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
          const SizedBox(height: 20),
          Text('Related', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c.ink)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final r in related)
              LaineChip(key: ValueKey('article-related-${r.id}'), label: r.title, on: false, onTap: () => _open(r)),
          ]),
        ],
      ]),
    );
  }
}
