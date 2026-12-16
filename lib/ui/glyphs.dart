import 'package:material_ui/material_ui.dart';

import 'icons.dart';

/// Hand-drawn vector glyphs on a 24 × 24 grid, for icons where a stock symbol reads wrong
/// (flow levels, flooding, cramps, bloating, the "Connected" rings and the padlock).
/// Laine never uses heart symbols.
enum GlyphKind { dropLight, dropMedium, dropHeavy, flood, cramp, bloat, rings, padlock }

const Map<String, GlyphKind> _customByKey = {
  'drop': GlyphKind.dropLight,
  'drop2': GlyphKind.dropMedium,
  'drop3': GlyphKind.dropHeavy,
  'flood': GlyphKind.flood,
  'cramp': GlyphKind.cramp,
  'bloat': GlyphKind.bloat,
  'link': GlyphKind.rings,
  'padlock': GlyphKind.padlock,
};

/// The custom glyph used for a catalogue icon key, or null when a stock vector icon is used.
GlyphKind? customGlyphFor(String key) => _customByKey[key];

/// Draws a catalogue icon: a custom glyph when one exists, otherwise the stock vector icon.
class CatalogIcon extends StatelessWidget {
  const CatalogIcon(this.iconKey, {super.key, this.size = 24, required this.color});
  final String iconKey;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final g = customGlyphFor(iconKey);
    if (g == null) return Icon(iconFor(iconKey), size: size, color: color);
    return Glyph(g, size: size, color: color);
  }
}

class Glyph extends StatelessWidget {
  const Glyph(this.kind, {super.key, this.size = 24, required this.color});
  final GlyphKind kind;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: CustomPaint(size: Size.square(size), painter: GlyphPainter(kind, color)),
      );
}

class GlyphPainter extends CustomPainter {
  const GlyphPainter(this.kind, this.color);
  final GlyphKind kind;
  final Color color;

  /// A drop whose tip is at ([cx], [top]) and whose round base has radius [r].
  static Path drop({double cx = 12, double top = 3, double r = 6}) {
    final k = r / 6;
    final baseY = top + 11 * k; // centre height of the round base
    return Path()
      ..moveTo(cx, top)
      ..cubicTo(cx + r * 0.5, top + 4 * k, cx + r, top + 7.5 * k, cx + r, baseY)
      ..arcToPoint(Offset(cx - r, baseY), radius: Radius.circular(r), clockwise: true)
      ..cubicTo(cx - r, top + 7.5 * k, cx - r * 0.5, top + 4 * k, cx, top)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = color;

    switch (kind) {
      case GlyphKind.dropLight:
        // Thin outline only.
        canvas.drawPath(drop(), stroke..strokeWidth = 1.5);
      case GlyphKind.dropMedium:
        // Outline with the lower half filled.
        final d = drop();
        canvas.save();
        canvas.clipRect(const Rect.fromLTWH(0, 12.5, 24, 12));
        canvas.drawPath(d, fill);
        canvas.restore();
        canvas.drawPath(d, stroke);
      case GlyphKind.dropHeavy:
        // Fully solid.
        final d = drop(top: 2, r: 6.3);
        canvas.drawPath(d, fill);
        canvas.drawPath(d, stroke);
      case GlyphKind.flood:
        // A small solid drop above two calm waves: overflowing flow.
        canvas.drawPath(drop(cx: 12, top: 1.5, r: 3.4), fill);
        for (final y in [15.5, 20.0]) {
          final w = Path()
            ..moveTo(3, y)
            ..cubicTo(5, y - 2, 7, y - 2, 9, y)
            ..cubicTo(11, y + 2, 13, y + 2, 15, y)
            ..cubicTo(17, y - 2, 19, y - 2, 21, y);
          canvas.drawPath(w, stroke);
        }
      case GlyphKind.cramp:
        // Lower belly (soft circle) with a gentle wave: calm, not clinical.
        canvas.drawCircle(const Offset(12, 12.5), 8, stroke);
        final w = Path()
          ..moveTo(7, 13.5)
          ..cubicTo(8.5, 11, 10, 11, 11.2, 13.5)
          ..cubicTo(12.4, 16, 13.9, 16, 15.2, 13.5)
          ..cubicTo(15.9, 12.2, 16.5, 11.7, 17, 11.6);
        canvas.drawPath(w, stroke);
      case GlyphKind.bloat:
        // A rounded, softly expanded shape with small outward marks.
        canvas.drawOval(const Rect.fromLTWH(4.5, 7.5, 15, 11), stroke);
        canvas.drawLine(const Offset(1.8, 13), const Offset(2.8, 13), stroke);
        canvas.drawLine(const Offset(21.2, 13), const Offset(22.2, 13), stroke);
        canvas.drawLine(const Offset(12, 3.8), const Offset(12, 4.8), stroke);
      case GlyphKind.rings:
        // Two interlocking rings.
        canvas.drawCircle(const Offset(9, 12), 5, stroke);
        canvas.drawCircle(const Offset(15, 12), 5, stroke);
      case GlyphKind.padlock:
        final shackle = Path()
          ..moveTo(8, 10.5)
          ..lineTo(8, 8)
          ..arcToPoint(const Offset(16, 8), radius: const Radius.circular(4))
          ..lineTo(16, 10.5);
        canvas.drawPath(shackle, stroke);
        canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(5, 10.5, 14, 10), const Radius.circular(2.5)), stroke);
        canvas.drawCircle(const Offset(12, 15.2), 1.3, fill);
        canvas.drawLine(const Offset(12, 15.6), const Offset(12, 17.6), stroke);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(GlyphPainter oldDelegate) => oldDelegate.kind != kind || oldDelegate.color != color;
}
