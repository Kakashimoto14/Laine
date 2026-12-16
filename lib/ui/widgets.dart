import 'package:material_ui/material_ui.dart';

import '../engine/copy.dart' show Tone;
import '../theme/laine_theme.dart';

/// Flat rounded card. Optional tone tint and ring.
class LaineCard extends StatelessWidget {
  const LaineCard({super.key, required this.child, this.tone, this.ring = false, this.padding = const EdgeInsets.all(16)});
  final Widget child;
  final Tone? tone;
  final bool ring;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final t = tone;
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: t == null ? c.card : c.tintFor(t),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: ring ? c.rose : c.line, width: ring ? 2 : 1),
      ),
      child: child,
    );
  }
}

class CardTitle extends StatelessWidget {
  const CardTitle(this.text, {super.key, this.icon, this.tone = Tone.rose, this.sub});
  final String text;
  final IconData? icon;
  final Tone tone;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(color: c.card, shape: BoxShape.circle),
              child: Icon(icon, size: 18, color: c.inkFor(tone)),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: c.ink, height: 1.25)),
                if (sub != null) Text(sub!, style: TextStyle(fontSize: 13.5, color: c.mute)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum PillKind { solid, line, sage }

/// Pill-shaped button with a 48 px minimum height and a short press-scale (Transform only).
class PillButton extends StatefulWidget {
  const PillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.kind = PillKind.solid,
    this.big = false,
    this.icon,
    this.semanticsLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final PillKind kind;
  final bool big;
  final IconData? icon;
  final String? semanticsLabel;

  @override
  State<PillButton> createState() => _PillButtonState();
}

class _PillButtonState extends State<PillButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final (bg, fg, border) = switch (widget.kind) {
      PillKind.solid => (c.roseSolid, c.onRose, c.roseSolid),
      PillKind.sage => (c.sageSolid, c.onSage, c.sageSolid),
      PillKind.line => (c.card, c.ink, c.line),
    };
    return Semantics(
      button: true,
      label: widget.semanticsLabel ?? widget.label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: context.motion(180),
          curve: Curves.easeOut,
          child: Container(
            constraints: BoxConstraints(minHeight: widget.big ? 52 : 48),
            padding: EdgeInsets.symmetric(horizontal: widget.big ? 36 : 20, vertical: 10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: border),
              boxShadow: widget.big && widget.kind == PillKind.solid
                  ? [BoxShadow(color: c.shadow, blurRadius: 14, offset: const Offset(0, 4))]
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.icon != null) ...[Icon(widget.icon, size: 18, color: fg), const SizedBox(width: 6)],
                Flexible(
                  child: Text(
                    widget.label,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: fg, fontSize: widget.big ? 17 : 15, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A 48 × 48 round icon button.
class RoundIconButton extends StatelessWidget {
  const RoundIconButton({super.key, required this.icon, required this.label, required this.onPressed, this.color});
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: InkResponse(
          onTap: onPressed,
          radius: 24,
          child: SizedBox(width: 48, height: 48, child: Icon(icon, size: 22, color: color ?? context.laine.ink)),
        ),
      );
}

/// Opens a Laine bottom sheet whose enter/exit respects reduced motion.
Future<T?> showLaineSheet<T>(BuildContext context, {required String title, required WidgetBuilder builder}) {
  final reduce = MediaQuery.disableAnimationsOf(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    sheetAnimationStyle: reduce
        ? AnimationStyle.noAnimation
        : const AnimationStyle(duration: Duration(milliseconds: 240), reverseDuration: Duration(milliseconds: 200)),
    builder: (ctx) {
      final c = ctx.laine;
      return ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.88),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.viewPaddingOf(ctx).bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(title, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: c.ink)),
              ),
              const SizedBox(height: 14),
              builder(ctx),
            ],
          ),
        ),
      );
    },
  );
}
