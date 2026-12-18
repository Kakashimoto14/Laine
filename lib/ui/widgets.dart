import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/copy.dart' show Tone;
import '../theme/laine_theme.dart';

/// Immediate (<100 ms) press feedback: a subtle 0.97 scale while the finger is down. Uses a
/// raw pointer listener, so it never competes with the child's own tap handling, and it
/// runs a finite tween only while pressed (no idle animation).
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.child, this.enabled = true, this.scale = 0.97});
  final Widget child;
  final bool enabled;
  final double scale;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: context.motion(120),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// A light selection tick for taps on tiles, chips, cards and dates.
void tapFeedback() => HapticFeedback.selectionClick();

/// Flat rounded card. Optional tone tint and ring.
class LaineCard extends StatelessWidget {
  const LaineCard(
      {super.key, required this.child, this.tone, this.ring = false, this.padding = const EdgeInsets.all(16), this.onTap, this.ringColor});
  final Widget child;
  final Tone? tone;
  final bool ring;
  final EdgeInsets padding;

  /// Makes the whole card one tap target (with an ink ripple).
  final VoidCallback? onTap;

  /// Ring color when [ring] is on (Rosewood by default).
  final Color? ringColor;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final t = tone;
    final radius = BorderRadius.circular(24);
    final decoration = BoxDecoration(
      color: t == null ? c.card : c.tintFor(t),
      borderRadius: radius,
      border: Border.all(color: ring ? (ringColor ?? c.rose) : c.line, width: ring ? 2 : 1),
    );
    if (onTap == null) {
      return Container(width: double.infinity, padding: padding, decoration: decoration, child: child);
    }
    return PressScale(
      scale: 0.985,
      child: Ink(
        decoration: decoration,
        child: InkWell(
          borderRadius: radius,
          onTap: () {
            tapFeedback();
            onTap!();
          },
          child: Container(width: double.infinity, padding: padding, child: child),
        ),
      ),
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
    this.leading,
    this.semanticsLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final PillKind kind;
  final bool big;
  final IconData? icon;

  /// A custom leading widget (for example a vector glyph), used instead of [icon].
  final Widget? leading;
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
        onTap: widget.onPressed == null
            ? null
            : () {
                tapFeedback();
                widget.onPressed!();
              },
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
            // Works both in bounded parents (the label wraps) and in a Row's unbounded slot.
            child: LayoutBuilder(builder: (context, box) {
              final text = Text(
                widget.label,
                textAlign: TextAlign.center,
                style: TextStyle(color: fg, fontSize: widget.big ? 17 : 15, fontWeight: FontWeight.w700),
              );
              return Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (widget.leading != null)
                    ...[widget.leading!, const SizedBox(width: 6)]
                  else if (widget.icon != null)
                    ...[Icon(widget.icon, size: 18, color: fg), const SizedBox(width: 6)],
                  if (box.hasBoundedWidth) Flexible(child: text) else text,
                ],
              );
            }),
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

/// Circular close button for sheet headers (48 × 48 tap target).
class SheetCloseButton extends StatelessWidget {
  const SheetCloseButton({super.key, this.onPressed});
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Semantics(
      button: true,
      label: 'Close',
      excludeSemantics: true,
      child: GestureDetector(
        key: const ValueKey('sheet-close'),
        behavior: HitTestBehavior.opaque,
        onTap: onPressed ?? () => Navigator.of(context).maybePop(),
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: c.card, shape: BoxShape.circle, border: Border.all(color: c.line)),
              child: Icon(Icons.close, size: 20, color: c.ink),
            ),
          ),
        ),
      ),
    );
  }
}

/// Solid sheet header: grab handle, title and a close button. Never translucent.
class SheetHeader extends StatelessWidget {
  const SheetHeader({super.key, required this.title, this.leading, this.bottom});
  final String title;
  final Widget? leading;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return Container(
      color: c.bg,
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 40,
          height: 5,
          decoration: BoxDecoration(color: c.line, borderRadius: BorderRadius.circular(999)),
        ),
        const SizedBox(height: 6),
        Row(children: [
          if (leading != null) Expanded(child: leading!) else
            Expanded(
              child: Semantics(
                header: true,
                child: Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: c.ink)),
              ),
            ),
          const SheetCloseButton(),
        ]),
        if (bottom != null) ...[const SizedBox(height: 8), bottom!],
      ]),
    );
  }
}

/// Opens a Laine bottom sheet: fully opaque canvas surface (alpha 1.0), solid header with a
/// close button, and enter/exit motion that respects reduced motion.
Future<T?> showLaineSheet<T>(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
  bool full = false,

  /// False when the content brings its own scrolling, usually a [StickyActions] layout
  /// whose primary buttons stay pinned above the fold.
  bool scroll = true,
}) =>
    showLaineRawSheet<T>(
      context,
      full: full,
      builder: (ctx) => Column(
        mainAxisSize: full ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetHeader(title: title),
          Divider(height: 1, thickness: 1, color: ctx.laine.line),
          Flexible(
            fit: full ? FlexFit.tight : FlexFit.loose,
            child: scroll
                ? SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(20, 16, 20, 24 + MediaQuery.viewPaddingOf(ctx).bottom),
                    child: builder(ctx),
                  )
                : builder(ctx),
          ),
        ],
      ),
    );

/// Scrolling content with its primary actions pinned in a bottom bar (SafeArea plus a top
/// hairline), so Save, Done or Continue is never hidden below a long scroll. When the
/// height is unbounded (embedded in another scroll view) it lays out as a plain column.
class StickyActions extends StatelessWidget {
  const StickyActions({super.key, required this.body, this.actions, this.padding = const EdgeInsets.fromLTRB(20, 16, 20, 20)});
  final Widget body;
  final Widget? actions;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final a = actions;
    return LayoutBuilder(builder: (context, box) {
      if (!box.hasBoundedHeight) {
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: padding, child: body),
          if (a != null) ActionBar(child: a),
        ]);
      }
      // Short content keeps the sheet short; in a full-height sheet the bar sits at the bottom.
      return Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
        Flexible(child: SingleChildScrollView(padding: padding, child: body)),
        if (a != null) ActionBar(child: a),
      ]);
    });
  }
}

/// The pinned bottom bar used by [StickyActions] and full screens.
class ActionBar extends StatelessWidget {
  const ActionBar({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return DecoratedBox(
      key: const ValueKey('action-bar'),
      decoration: BoxDecoration(color: c.bg, border: Border(top: BorderSide(color: c.line))),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 12),
        child: Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 0), child: child),
      ),
    );
  }
}

/// Lower-level sheet: the builder supplies the whole layout (used by the logger).
Future<T?> showLaineRawSheet<T>(BuildContext context, {required WidgetBuilder builder, bool full = false}) {
  final reduce = MediaQuery.disableAnimationsOf(context);
  final c = context.laine;
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: c.bg,
    showDragHandle: false,
    clipBehavior: Clip.antiAlias,
    sheetAnimationStyle: reduce
        ? AnimationStyle.noAnimation
        : const AnimationStyle(duration: Duration(milliseconds: 240), reverseDuration: Duration(milliseconds: 200)),
    builder: (ctx) {
      final h = MediaQuery.sizeOf(ctx).height;
      final body = Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: builder(ctx),
      );
      return full
          ? SizedBox(height: h * 0.94, child: body)
          : ConstrainedBox(constraints: BoxConstraints(maxHeight: h * 0.9), child: body);
    },
  );
}

/// Pill-shaped toggle chip (44 px minimum height).
class LaineChip extends StatelessWidget {
  const LaineChip({super.key, required this.label, required this.on, required this.onTap, this.tone});
  final String label;
  final bool on;
  final VoidCallback onTap;
  final Tone? tone;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    final t = tone ?? Tone.rose;
    final solid = switch (t) {
      Tone.rose => c.roseSolid,
      Tone.sage => c.sageSolid,
      Tone.peach => c.peachInk,
      Tone.mauve => c.mauveInk,
    };
    final onColor = switch (t) {
      Tone.rose => c.onRose,
      Tone.sage => c.onSage,
      _ => c.bg,
    };
    return Semantics(
      button: true,
      selected: on,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          tapFeedback();
          onTap();
        },
        child: PressScale(
          child: AnimatedContainer(
          duration: context.motion(180),
          // Vertical padding (not alignment) keeps the label centred at the 48 dp minimum
          // without making the chip stretch inside a Wrap.
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            color: on ? solid : c.card,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: on ? solid : c.line),
          ),
          child: Text(label,
              maxLines: 2,
              softWrap: true,
              style: TextStyle(fontSize: 14.5, height: 1.3, fontWeight: FontWeight.w600, color: on ? onColor : c.ink)),
          ),
        ),
      ),
    );
  }
}

/// A labeled switch row with an optional hint (48 px minimum height).
class LaineSwitchRow extends StatelessWidget {
  const LaineSwitchRow({super.key, required this.label, this.hint, required this.value, this.onChanged});
  final String label;
  final String? hint;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.laine;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
              if (hint != null) Text(hint!, style: TextStyle(fontSize: 13, color: c.mute, height: 1.35)),
            ]),
          ),
          const SizedBox(width: 12),
          SilkSwitch(value: value, onChanged: onChanged),
        ]),
      ),
    );
  }
}

/// Sleek, borderless Silk Rosewood pill switch: Rosewood track when on, soft plum when off,
/// crisp porcelain thumb, no dark outline.
class SilkSwitch extends StatelessWidget {
  const SilkSwitch({super.key, required this.value, this.onChanged});
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final k = SilkSwitchColors.of(context.laine);
    return Switch(
      value: value,
      onChanged: onChanged == null
          ? null
          : (v) {
              tapFeedback();
              onChanged!(v);
            },
      thumbColor: WidgetStatePropertyAll(k.thumb),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? k.activeTrack : k.inactiveTrack),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      trackOutlineWidth: const WidgetStatePropertyAll(0),
    );
  }
}
