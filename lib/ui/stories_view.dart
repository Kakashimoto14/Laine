import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/stories.dart';
import '../theme/laine_theme.dart';
import 'icons.dart';

/// Story tiles at the top of "My daily insights". Tapping one opens the full-screen viewer.
class StoriesRow extends StatelessWidget {
  const StoriesRow({super.key, required this.decks, required this.onAsk});
  final List<StoryDeck> decks;

  /// Opens Ask Laine seeded with a deck's topic.
  final ValueChanged<String?> onAsk;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return SizedBox(
      height: 78 + MediaQuery.textScalerOf(context).scale(34),
      child: ListView.separated(
        key: const ValueKey('stories-row'),
        scrollDirection: Axis.horizontal,
        itemCount: decks.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final d = decks[i];
          return Semantics(
            button: true,
            label: 'Story: ${d.title}, ${d.slides.length} slides',
            excludeSemantics: true,
            child: GestureDetector(
              key: ValueKey('story-${d.id}-$i'),
              onTap: () => showStoryViewer(context, decks, i, onAsk: onAsk),
              child: SizedBox(
                width: 78,
                child: Column(children: [
                  Container(
                    width: 64,
                    height: 64,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c.roseSolid, width: 2.5)),
                    child: Container(
                      decoration: BoxDecoration(shape: BoxShape.circle, color: c.tintFor(d.tone)),
                      child: Icon(iconFor(d.icon), size: 26, color: c.inkFor(d.tone)),
                    ),
                  ),
                  const SizedBox(height: 6),
                  // Two lines so labels like "Sleep & cycle" are never cut off.
                  Text(d.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, height: 1.2, fontWeight: FontWeight.w600, color: c.ink)),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }
}

Future<void> showStoryViewer(BuildContext context, List<StoryDeck> decks, int start, {required ValueChanged<String?> onAsk}) =>
    Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200),
      reverseTransitionDuration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200),
      pageBuilder: (_, _, _) => StoryViewer(decks: decks, start: start, onAsk: onAsk),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
    ));

/// Full-screen, tap-to-advance story viewer: segmented progress, left/right tap zones,
/// a 200 ms fade between slides. Never advances on its own and never loops.
class StoryViewer extends StatefulWidget {
  const StoryViewer({super.key, required this.decks, required this.start, required this.onAsk});
  final List<StoryDeck> decks;
  final int start;
  final ValueChanged<String?> onAsk;

  @override
  State<StoryViewer> createState() => _StoryViewerState();
}

class _StoryViewerState extends State<StoryViewer> {
  late int _deck = widget.start;
  int _slide = 0;

  StoryDeck get _d => widget.decks[_deck];
  bool get _last => _slide == _d.slides.length - 1;

  void _next() {
    HapticFeedback.selectionClick();
    if (!_last) {
      setState(() => _slide++);
    } else if (_deck < widget.decks.length - 1) {
      setState(() {
        _deck++;
        _slide = 0;
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  void _back() {
    HapticFeedback.selectionClick();
    if (_slide > 0) {
      setState(() => _slide--);
    } else if (_deck > 0) {
      setState(() {
        _deck--;
        _slide = widget.decks[_deck].slides.length - 1;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final d = _d;
    final s = d.slides[_slide];
    final reduce = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      backgroundColor: c.tintFor(d.tone),
      body: SafeArea(
        child: Stack(children: [
          Positioned.fill(
            child: Row(children: [
              Expanded(
                child: GestureDetector(
                  key: const ValueKey('story-back'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _back,
                  child: Semantics(button: true, label: 'Previous', child: const SizedBox.expand()),
                ),
              ),
              Expanded(
                flex: 2,
                child: GestureDetector(
                  key: const ValueKey('story-next'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _next,
                  child: Semantics(button: true, label: 'Next', child: const SizedBox.expand()),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
            child: Row(children: [
              Expanded(
                child: Row(key: const ValueKey('story-progress'), children: [
                  for (var i = 0; i < d.slides.length; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    Expanded(
                      child: Container(
                        key: ValueKey('story-seg-$i-${i <= _slide ? 'on' : 'off'}'),
                        height: 4,
                        decoration: BoxDecoration(
                          color: i <= _slide ? c.roseSolid : c.line,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  ],
                ]),
              ),
              IconButton(
                key: const ValueKey('story-close'),
                tooltip: 'Close',
                icon: Icon(Icons.close, color: c.ink),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ]),
          ),
          Positioned(
            left: 24,
            right: 24,
            top: 72,
            child: IgnorePointer(
              child: Text(d.title.toUpperCase(),
                  style: TextStyle(fontSize: 13, letterSpacing: 1.2, fontWeight: FontWeight.w700, color: c.inkFor(d.tone))),
            ),
          ),
          Align(
            alignment: const Alignment(0, -0.1),
            child: IgnorePointer(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: AnimatedSwitcher(
                  duration: reduce ? Duration.zero : const Duration(milliseconds: 200),
                  child: Column(
                    key: ValueKey('story-slide-$_deck-$_slide'),
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.title, style: TextStyle(fontSize: 28, height: 1.15, fontWeight: FontWeight.w800, color: c.ink)),
                      const SizedBox(height: 14),
                      Text(s.body, style: TextStyle(fontSize: 18, height: 1.45, color: c.ink)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_last)
            Positioned(
              left: 24,
              right: 24,
              bottom: 24,
              child: FilledButton.icon(
                key: const ValueKey('story-ask'),
                style: FilledButton.styleFrom(
                  backgroundColor: c.roseSolid,
                  foregroundColor: c.onRose,
                  minimumSize: const Size.fromHeight(52),
                  shape: const StadiumBorder(),
                ),
                icon: const Icon(Icons.chat_bubble_outline),
                label: const Text('Ask Laine more', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                onPressed: () {
                  final q = d.askQuery;
                  Navigator.of(context).pop();
                  widget.onAsk(q);
                },
              ),
            ),
        ]),
      ),
    );
  }
}
