import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../engine/visuals.dart';
import '../../theme/laine_theme.dart';
import '../widgets.dart';

/// The 6 verified cycle renders (640 × 640 WebP, under 90 KB each).
const List<String> cycleKeyframes = [
  'assets/visuals/cycle/01_period.webp',
  'assets/visuals/cycle/02_early_follicular.webp',
  'assets/visuals/cycle/03_late_follicular.webp',
  'assets/visuals/cycle/04_ovulation.webp',
  'assets/visuals/cycle/05_early_luteal.webp',
  'assets/visuals/cycle/06_late_luteal.webp',
];

/// Drop-in pregnancy renders (see assets/visuals/README.md), by week.
const Map<int, String> pregnancyKeyframes = {
  4: 'assets/visuals/pregnancy/w04.webp',
  6: 'assets/visuals/pregnancy/w06.webp',
  8: 'assets/visuals/pregnancy/w08.webp',
  10: 'assets/visuals/pregnancy/w10.webp',
  12: 'assets/visuals/pregnancy/w12.webp',
  16: 'assets/visuals/pregnancy/w16.webp',
  20: 'assets/visuals/pregnancy/w20.webp',
  24: 'assets/visuals/pregnancy/w24.webp',
  30: 'assets/visuals/pregnancy/w30.webp',
  40: 'assets/visuals/pregnancy/w40.webp',
};

/// The pregnancy renders actually bundled in this build (empty until they are added).
final pregnancyFramesProvider = FutureProvider<List<(int, String)>>((ref) async {
  try {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final have = manifest.listAssets().toSet();
    return [for (final e in pregnancyKeyframes.entries) if (have.contains(e.value)) (e.key, e.value)];
  } catch (_) {
    return const [];
  }
});

/// Continuous keyframe position (0 … frames-1) for a pregnancy week, from the bundled weeks.
double pregnancyFrameFor(double week, List<int> weeks) {
  if (weeks.isEmpty || week <= weeks.first) return 0;
  for (var i = 0; i + 1 < weeks.length; i++) {
    if (week <= weeks[i + 1]) return i + (week - weeks[i]) / (weeks[i + 1] - weeks[i]);
  }
  return weeks.length - 1.0;
}

/// The frame color behind the renders (their own dark plum), used for the vignette.
const Color _frameBg = Color(0xFF26161E);

/// 3D keyframe scrubber: cross-fades the two nearest renders by [position] with GPU Opacity,
/// a gentle breathing scale (at most 2%), a soft rounded frame and a radial edge vignette.
/// It never animates by itself: [position] comes from a slider or a finite Play run. Only the
/// current and adjacent frames are decoded, so memory stays low on 3 GB phones.
class AnatomicalScrubber extends StatefulWidget {
  const AnatomicalScrubber({super.key, required this.frames, required this.position, this.callouts = const [], this.fallback});

  final List<String> frames;
  final double position;

  /// Callout pins for each frame (shown for the nearest frame).
  final List<List<VisualCallout>> callouts;

  /// Painted when a frame cannot be loaded.
  final Widget? fallback;

  @override
  State<AnatomicalScrubber> createState() => _AnatomicalScrubberState();
}

class _AnatomicalScrubberState extends State<AnatomicalScrubber> {
  int _cached = -1;
  String? _open;

  int get _base => widget.position.floor().clamp(0, widget.frames.length - 1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _precache();
  }

  @override
  void didUpdateWidget(AnatomicalScrubber old) {
    super.didUpdateWidget(old);
    if (_base != _cached) _precache();
    final near = widget.position.round().clamp(0, widget.frames.length - 1);
    if (old.position.round() != near) _open = null;
  }

  /// Decodes only the current and adjacent keyframes.
  void _precache() {
    _cached = _base;
    for (final i in [_base - 1, _base, _base + 1, _base + 2]) {
      if (i < 0 || i >= widget.frames.length) continue;
      precacheImage(_provider(widget.frames[i]), context, onError: (_, _) {});
    }
  }

  ImageProvider _provider(String asset) => ResizeImage(AssetImage(asset), width: 640, height: 640, policy: ResizeImagePolicy.fit);

  Widget _frame(String asset) => Image(
        image: _provider(asset),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => widget.fallback ?? const ColoredBox(color: _frameBg),
      );

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final n = widget.frames.length;
    final pos = widget.position.clamp(0.0, n - 1.0);
    final a = pos.floor().clamp(0, n - 1);
    final b = math.min(a + 1, n - 1);
    final t = pos - a;
    // Gentle "breathing" between keyframes: 1.00 → 1.02 → 1.00 (disabled under reduced motion).
    final scale = reduce ? 1.0 : 1 + 0.02 * math.sin(t * math.pi);
    final near = pos.round();
    final pins = near < widget.callouts.length ? widget.callouts[near] : const <VisualCallout>[];
    final open = pins.where((p) => p.id == _open).firstOrNull;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AspectRatio(
        aspectRatio: 1,
        child: ClipRRect(
          key: const ValueKey('scrubber-frame'),
          borderRadius: BorderRadius.circular(28),
          child: LayoutBuilder(builder: (context, box) {
            return Stack(fit: StackFit.expand, children: [
              const ColoredBox(color: _frameBg),
              Transform.scale(
                scale: scale,
                child: Stack(fit: StackFit.expand, children: [
                  Opacity(key: const ValueKey('scrubber-a'), opacity: 1 - t, child: _frame(widget.frames[a])),
                  if (b != a && t > 0) Opacity(key: const ValueKey('scrubber-b'), opacity: t, child: _frame(widget.frames[b])),
                ]),
              ),
              // Radial vignette that softens the edges into the frame.
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      radius: 0.78,
                      colors: [_frameBg.withValues(alpha: 0), _frameBg.withValues(alpha: 0.0), _frameBg.withValues(alpha: 0.85)],
                      stops: const [0, 0.72, 1],
                    ),
                  ),
                ),
              ),
              for (final p in pins)
                () {
                  final selected = _open == p.id;
                  void togglePin() {
                    tapFeedback();
                    setState(() => _open = selected ? null : p.id);
                  }

                  return Positioned(
                    left: (p.x * box.maxWidth - 24).clamp(0.0, math.max(0.0, box.maxWidth - 48)),
                    top: (p.y * box.maxHeight - 24).clamp(0.0, math.max(0.0, box.maxHeight - 48)),
                    child: Semantics(
                      button: true,
                      selected: selected,
                      label: p.label,
                      excludeSemantics: true,
                      onTap: togglePin,
                      child: LaineFocusable(
                        onActivate: togglePin,
                        child: PressScale(
                          child: GestureDetector(
                            key: ValueKey('callout-${p.id}'),
                            behavior: HitTestBehavior.opaque,
                            onTap: togglePin,
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: Center(
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: selected ? c.roseSolid : c.card,
                                    border: Border.all(color: c.roseSolid, width: 2.5),
                                  ),
                                  child: Icon(
                                    selected ? Icons.close : Icons.add,
                                    size: 13,
                                    color: selected ? c.onRose : c.roseSolid,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }(),
            ]);
          }),
        ),
      ),
      if (open != null)
        Semantics(
          liveRegion: true,
          child: Container(
            key: const ValueKey('callout-text'),
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: c.line)),
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: '${open.label}: ', style: TextStyle(fontWeight: FontWeight.w700, color: c.ink)),
                TextSpan(text: open.text, style: TextStyle(color: c.ink)),
              ]),
              style: const TextStyle(fontSize: 15, height: 1.45),
            ),
          ),
        )
      else if (pins.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Tap a pin to learn what is happening', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.mute)),
        ),
    ]);
  }
}
