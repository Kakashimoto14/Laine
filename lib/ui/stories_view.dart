import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/stories.dart';
import '../theme/laine_theme.dart';
import 'icons.dart';
import 'widgets.dart';

/// Story tiles at the top of "My daily insights". Tapping one opens the full-screen viewer.
class StoriesRow extends StatelessWidget {
  const StoriesRow({super.key, required this.decks, required this.onAsk});
  final List<StoryDeck> decks;

  /// Opens Ask Laine seeded with a deck's topic.
  final ValueChanged<String?> onAsk;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final tileW = scale >= 1.5 ? 96.0 : 78.0;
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
            onTap: () => showStoryViewer(context, decks, i, onAsk: onAsk),
            child: LaineFocusable(
              borderRadius: BorderRadius.circular(16),
              onActivate: () => showStoryViewer(context, decks, i, onAsk: onAsk),
              child: PressScale(
                child: GestureDetector(
                  key: ValueKey('story-${d.id}-$i'),
                  onTap: () {
                    tapFeedback();
                    showStoryViewer(context, decks, i, onAsk: onAsk);
                  },
                  child: SizedBox(
                    width: tileW,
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
                          style: TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w600, color: c.ink)),
                    ]),
                  ),
                ),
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

/// Full-screen, tap-and-swipe story viewer: segmented progress, scrollable body for 200%
/// system text, left/right tap zones + horizontal swipe, and TalkBack live announcements.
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
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragEnd: (details) {
            final v = details.primaryVelocity ?? 0;
            if (v < -240) {
              _next();
            } else if (v > 240) {
              _back();
            }
          },
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Header: progress bar + close button (focused first in TalkBack).
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
              child: Row(children: [
                Expanded(
                  child: Semantics(
                    label: '${d.title}, slide ${_slide + 1} of ${d.slides.length}',
                    child: Row(key: const ValueKey('story-progress'), children: [
                      for (var i = 0; i < d.slides.length; i++) ...[
                        if (i > 0) const SizedBox(width: 4),
                        Expanded(
                          child: Container(
                            key: ValueKey('story-seg-$i-${i <= _slide ? 'on' : 'off'}'),
                            height: 4,
                            decoration: BoxDecoration(
                              color: i <= _slide ? c.roseSolid : c.storyTrack.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ],
                    ]),
                  ),
                ),
                IconButton(
                  key: const ValueKey('story-close'),
                  tooltip: 'Close',
                  icon: Icon(Icons.close, color: c.ink),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ]),
            ),
            // Scrollable content area with left/right translucent tap zones above it so
            // both tapping to advance and vertical scrolling at 200% text scale work seamlessly.
            Expanded(
              child: Stack(children: [
                Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(28, 16, 28, 24),
                    child: Semantics(
                      liveRegion: true,
                      child: AnimatedSwitcher(
                        duration: reduce ? Duration.zero : const Duration(milliseconds: 200),
                        child: Column(
                          key: ValueKey('story-slide-$_deck-$_slide'),
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(d.title.toUpperCase(),
                                style: TextStyle(fontSize: 13, letterSpacing: 1.2, fontWeight: FontWeight.w700, color: c.inkFor(d.tone))),
                            const SizedBox(height: 12),
                            Text(s.title, style: TextStyle(fontSize: 28, height: 1.15, fontWeight: FontWeight.w800, color: c.ink)),
                            const SizedBox(height: 14),
                            Text(s.body, style: TextStyle(fontSize: 18, height: 1.45, color: c.ink)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Row(children: [
                    Expanded(
                      child: GestureDetector(
                        key: const ValueKey('story-back'),
                        behavior: HitTestBehavior.translucent,
                        onTap: _back,
                        child: Semantics(button: true, label: 'Previous slide', child: const SizedBox.expand()),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: GestureDetector(
                        key: const ValueKey('story-next'),
                        behavior: HitTestBehavior.translucent,
                        onTap: _next,
                        child: Semantics(button: true, label: 'Next slide', child: const SizedBox.expand()),
                      ),
                    ),
                  ]),
                ),
              ]),
            ),
            if (_last)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                child: PillButton(
                  key: const ValueKey('story-ask'),
                  label: 'Ask Laine more',
                  icon: Icons.chat_bubble_outline,
                  big: true,
                  onPressed: () {
                    final q = d.askQuery;
                    Navigator.of(context).pop();
                    widget.onAsk(q);
                  },
                ),
              ),
          ]),
        ),
      ),
    );
  }
}
