import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/ask.dart';
import '../engine/copy.dart' show Tone;
import '../theme/laine_theme.dart';
import 'today_screen.dart' show CrisisCard;
import 'widgets.dart';

/// The library bundled with the app. Loaded from the APK's assets, never from the network.
final askLibraryProvider = FutureProvider<AskLibrary>(
  (ref) async => AskLibrary.fromJson(await rootBundle.loadString(libraryAssetPath)),
);

Future<void> showAskSheet(BuildContext context) =>
    showLaineSheet<void>(context, title: 'Ask Laine offline', full: true, builder: (_) => const AskView());

class AskView extends ConsumerStatefulWidget {
  const AskView({super.key});

  @override
  ConsumerState<AskView> createState() => _AskViewState();
}

class _AskViewState extends ConsumerState<AskView> {
  final _q = TextEditingController();
  AskResult? _answer;

  static const _suggestions = ['period is late', 'missed pill', 'pain during sex', 'PMS or PMDD'];

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _ask(List<LibraryArticle> articles, [String? text]) {
    if (text != null) _q.text = text;
    final q = _q.text.trim();
    if (q.isEmpty) return;
    setState(() => _answer = ask(q, articles));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final lib = ref.watch(askLibraryProvider);
    final articles = lib.value?.articles ?? const <LibraryArticle>[];
    final status = lib.value?.status ?? libraryReviewStatus;
    final a = _answer;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Answers come only from the library built into this phone. Nothing you type leaves it.',
          style: TextStyle(fontSize: 14, color: c.mute)),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(999), border: Border.all(color: c.line)),
            child: Row(children: [
              Icon(Icons.search, size: 18, color: c.mute),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  key: const ValueKey('ask-input'),
                  controller: _q,
                  cursorOpacityAnimates: false,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _ask(articles),
                  style: TextStyle(fontSize: 16, color: c.ink),
                  decoration: InputDecoration.collapsed(hintText: 'How heavy is too heavy?', hintStyle: TextStyle(color: c.mute)),
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        PillButton(key: const ValueKey('ask-go'), label: 'Ask', onPressed: () => _ask(articles)),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final s in _suggestions) LaineChip(label: s, on: false, onTap: () => _ask(articles, s)),
      ]),
      const SizedBox(height: 14),
      if (a != null && a.crisis) ...[const CrisisCard(), const SizedBox(height: 12)],
      if (a != null && !a.crisis && a.results.isEmpty)
        LaineCard(
          child: Text(
            "That isn't in the library yet. A doctor or pharmacist is the best next step for this question.",
            style: TextStyle(fontSize: 15, height: 1.45, color: c.ink),
          ),
        ),
      if (a != null && !a.crisis)
        for (final r in a.results) ...[
          LaineCard(
            key: ValueKey('ask-result-${r.id}'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CardTitle(r.title, icon: Icons.description_outlined),
              Text(r.body, style: TextStyle(fontSize: 15, height: 1.45, color: c.ink)),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: c.peachTint, borderRadius: BorderRadius.circular(999)),
                child: Text(status, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.peachInk)),
              ),
            ]),
          ),
          const SizedBox(height: 12),
        ],
      LaineCard(
        tone: Tone.sage,
        child: const LaineSwitchRow(
          label: 'Smarter answers online',
          hint: 'Off. This version of Laine has no internet permission, so every answer comes from the library on '
              'this phone. If an online option is ever added, it will stay off unless you turn it on.',
          value: false,
        ),
      ),
      const SizedBox(height: 10),
      Text('${articles.length} articles on this phone. Laine does not diagnose.', style: TextStyle(fontSize: 13, color: c.mute)),
    ]);
  }
}
