import 'package:material_ui/material_ui.dart';

import '../engine/copy.dart' show Tone;

/// Laine v2.4 design tokens ("Silk Rosewood & Champagne"). Dawn uses no pure black anywhere.
@immutable
class LaineColors extends ThemeExtension<LaineColors> {
  const LaineColors({
    required this.bg,
    required this.card,
    required this.surface,
    required this.ink,
    required this.mute,
    required this.line,
    required this.track,
    required this.rose,
    required this.roseSolid,
    required this.roseInk,
    required this.roseTint,
    required this.onRose,
    required this.sage,
    required this.sageSolid,
    required this.sageInk,
    required this.sageTint,
    required this.onSage,
    required this.peach,
    required this.peachInk,
    required this.peachTint,
    required this.mauve,
    required this.mauveInk,
    required this.mauveTint,
    required this.glow,
    required this.shadow,
    required this.softShadow,
  });

  final Color bg, card, surface, ink, mute, line, track;
  final Color rose, roseSolid, roseInk, roseTint, onRose;
  final Color sage, sageSolid, sageInk, sageTint, onSage;
  final Color peach, peachInk, peachTint;
  final Color mauve, mauveInk, mauveTint;
  final Color glow, shadow;

  /// Warm plum shadow at alpha 0.06 (Dawn) for light, resting surfaces such as keypad keys.
  final Color softShadow;

  static const dawn = LaineColors(
    bg: Color(0xFFFCF9F7),
    card: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    ink: Color(0xFF261D22),
    mute: Color(0xFF6E5E66),
    line: Color(0xFFEFE6E4),
    track: Color(0xFFF3EAE8),
    rose: Color(0xFFC9526B),
    roseSolid: Color(0xFFB9475F),
    roseInk: Color(0xFF9E334B),
    roseTint: Color(0xFFFDEFF2),
    onRose: Color(0xFFFFFFFF),
    sage: Color(0xFF3A8E83),
    sageSolid: Color(0xFF2C7A70),
    sageInk: Color(0xFF246B62),
    sageTint: Color(0xFFEBF6F4),
    onSage: Color(0xFFFFFFFF),
    peach: Color(0xFFC0703A),
    peachInk: Color(0xFF8F4F1E),
    peachTint: Color(0xFFFDF3EA),
    mauve: Color(0xFF8A5DA8),
    mauveInk: Color(0xFF623B7D),
    mauveTint: Color(0xFFF5EFFA),
    glow: Color(0xFFFBE3E8),
    shadow: Color(0x242D1920),
    softShadow: Color(0x0F2D1920),
  );

  static const dusk = LaineColors(
    bg: Color(0xFF151117),
    card: Color(0xFF1F1A23),
    surface: Color(0xFF19161D),
    ink: Color(0xFFF5EFF2),
    mute: Color(0xFFBBAEB6),
    line: Color(0xFF312936),
    track: Color(0xFF2B2430),
    rose: Color(0xFFE98AA0),
    roseSolid: Color(0xFFE98AA0),
    roseInk: Color(0xFFF4A9BA),
    roseTint: Color(0xFF3A2430),
    onRose: Color(0xFF1A0E14),
    sage: Color(0xFF6CC3B6),
    sageSolid: Color(0xFF6CC3B6),
    sageInk: Color(0xFF8AD6CA),
    sageTint: Color(0xFF1B302D),
    onSage: Color(0xFF0C1D1A),
    peach: Color(0xFFEBA77A),
    peachInk: Color(0xFFF2BE98),
    peachTint: Color(0xFF36271D),
    mauve: Color(0xFFBE9BDA),
    mauveInk: Color(0xFFD3B8EA),
    mauveTint: Color(0xFF2D2339),
    glow: Color(0xFF33202B),
    shadow: Color(0x80000000),
    softShadow: Color(0x1F000000),
  );

  Color inkFor(Tone t) => switch (t) {
        Tone.rose => roseInk,
        Tone.sage => sageInk,
        Tone.peach => peachInk,
        Tone.mauve => mauveInk,
      };

  Color tintFor(Tone t) => switch (t) {
        Tone.rose => roseTint,
        Tone.sage => sageTint,
        Tone.peach => peachTint,
        Tone.mauve => mauveTint,
      };

  /// Marker stroke on the Today arc (v2.4: rosewood solid for rose phases).
  Color markFor(Tone t) => t == Tone.rose ? roseSolid : inkFor(t);

  /// True when this palette is Dusk (dark theme).
  bool get isDusk => bg == dusk.bg;

  /// Accessible border color for text fields and interactive outlines: at least 3:1 on every
  /// Laine surface (see test/v090_design_test.dart).
  Color get inputBorder => isDusk ? const Color(0xFF80718C) : const Color(0xFF8E7E85);

  /// High-contrast fill & ink for predicted period pills in Calendar & WeekStrip.
  Color get predictedFill => isDusk ? const Color(0xFF4A2A38) : roseTint;
  Color get predictedInk => isDusk ? const Color(0xFFFFC2CF) : roseInk;

  /// Accessible (≥3.5:1) inactive progress segment color on tinted story surfaces.
  Color get storyTrack => isDusk ? const Color(0xFF9A8A9D) : const Color(0xFF8D7C84);

  @override
  LaineColors copyWith() => this;

  @override
  LaineColors lerp(LaineColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return LaineColors(
      bg: l(bg, other.bg),
      card: l(card, other.card),
      surface: l(surface, other.surface),
      ink: l(ink, other.ink),
      mute: l(mute, other.mute),
      line: l(line, other.line),
      track: l(track, other.track),
      rose: l(rose, other.rose),
      roseSolid: l(roseSolid, other.roseSolid),
      roseInk: l(roseInk, other.roseInk),
      roseTint: l(roseTint, other.roseTint),
      onRose: l(onRose, other.onRose),
      sage: l(sage, other.sage),
      sageSolid: l(sageSolid, other.sageSolid),
      sageInk: l(sageInk, other.sageInk),
      sageTint: l(sageTint, other.sageTint),
      onSage: l(onSage, other.onSage),
      peach: l(peach, other.peach),
      peachInk: l(peachInk, other.peachInk),
      peachTint: l(peachTint, other.peachTint),
      mauve: l(mauve, other.mauve),
      mauveInk: l(mauveInk, other.mauveInk),
      mauveTint: l(mauveTint, other.mauveTint),
      glow: l(glow, other.glow),
      shadow: l(shadow, other.shadow),
      softShadow: l(softShadow, other.softShadow),
    );
  }
}

extension LaineColorsX on BuildContext {
  LaineColors get laine => Theme.of(this).extension<LaineColors>() ?? LaineColors.dawn;

  /// 220 ms, or zero when the system asks for reduced motion.
  Duration motion([int ms = 220]) =>
      MediaQuery.disableAnimationsOf(this) ? Duration.zero : Duration(milliseconds: ms < 180 ? 180 : (ms > 260 ? 260 : ms));
}

/// The whole type scale: nothing under 13, and no half steps, so text stays readable and
/// levels stay distinct. A test keeps every `fontSize` in lib/ui on this list.
abstract final class LaineType {
  static const List<double> steps = [13, 14, 15, 16, 17, 18, 20, 22, 24, 26, 28, 30, 32, 40, 44];
}

class LaineTheme {
  static ThemeData of({required bool dusk}) {
    final c = dusk ? LaineColors.dusk : LaineColors.dawn;
    final scheme = ColorScheme(
      brightness: dusk ? Brightness.dark : Brightness.light,
      primary: c.roseSolid,
      onPrimary: c.onRose,
      secondary: c.sageSolid,
      onSecondary: c.onSage,
      error: c.roseInk,
      onError: c.onRose,
      surface: c.card,
      onSurface: c.ink,
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.bg,
      // Calm, silk press feedback without Material ripple clutter.
      splashFactory: NoSplash.splashFactory,
      highlightColor: c.ink.withValues(alpha: dusk ? 0.08 : 0.05),
      focusColor: c.roseSolid.withValues(alpha: 0.14),
      dividerColor: c.line,
      extensions: [c],
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(bodyColor: c.ink, displayColor: c.ink),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.card,
        hintStyle: TextStyle(color: c.mute),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: c.inputBorder)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: c.inputBorder)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: c.roseSolid, width: 1.8)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        // Fully opaque canvas (alpha 1.0): nothing behind a sheet ever shows through.
        backgroundColor: c.bg,
        modalBackgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: dusk ? const Color(0x9908050A) : const Color(0x66261D22),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        showDragHandle: false,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.ink,
        contentTextStyle: TextStyle(color: c.bg, fontSize: 15, fontWeight: FontWeight.w600),
        actionTextColor: dusk ? c.roseSolid : const Color(0xFFFFB5C5),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }
}

/// Active mood tile fill (Dawn / Dusk) and its icon color: contrast 9:1 or better.
const Color honeyApricotDawn = Color(0xFFF2B880);
const Color honeyApricotDusk = Color(0xFFEBA77A);
const Color espressoPlum = Color(0xFF261D22);

/// Silk Rosewood switch colors: borderless pill track, high-contrast thumb (>=4.4:1 in
/// both active and inactive states across Dawn and Dusk).
class SilkSwitchColors {
  const SilkSwitchColors._(this.activeTrack, this.inactiveTrack, this.activeThumb, this.inactiveThumb);
  final Color activeTrack;
  final Color inactiveTrack;
  final Color activeThumb;
  final Color inactiveThumb;

  Color get thumb => activeThumb;

  static SilkSwitchColors of(LaineColors c) => c.isDusk
      ? const SilkSwitchColors._(Color(0xFFE98AA0), Color(0xFF7E6875), Color(0xFF1A0E14), Color(0xFFF5EFF2))
      : const SilkSwitchColors._(Color(0xFFB9475F), Color(0xFFA1838F), Color(0xFFFFFFFF), Color(0xFFFFFFFF));
}

/// A text field decoration with no border and no fill, for fields that sit inside a container
/// that already draws its own outline. `InputDecoration.collapsed` alone still picks up the
/// theme's enabled and focused outlines, which drew a second border inside the box.
InputDecoration bareInput({required String hintText, required Color hintColor}) => InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(color: hintColor),
      isCollapsed: true,
      filled: false,
      contentPadding: EdgeInsets.zero,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      disabledBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
    );
