import 'package:material_ui/material_ui.dart';

import '../engine/copy.dart' show Tone;

/// Laine v4 design tokens: plain white, raspberry for the one main action, lilac for likely
/// fertile days, coral and honey for the yarn friends. Dawn uses no pure black anywhere.
/// (The `sage` slot holds lilac and `mauve` holds plum; the names are kept from earlier versions.)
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
    bg: Color(0xFFFFFFFF),
    card: Color(0xFFFFF5F7),
    surface: Color(0xFFFFFAFB),
    ink: Color(0xFF3B1235),
    mute: Color(0xFF75526D),
    line: Color(0xFFF3DDE5),
    track: Color(0xFFF8E6EC),
    rose: Color(0xFFE11D5B),
    roseSolid: Color(0xFFD91652),
    roseInk: Color(0xFFB80F43),
    roseTint: Color(0xFFFFE1E9),
    onRose: Color(0xFFFFFFFF),
    sage: Color(0xFF7C5AE0),
    sageSolid: Color(0xFF6B45C0),
    sageInk: Color(0xFF5B37B0),
    sageTint: Color(0xFFEFE8FF),
    onSage: Color(0xFFFFFFFF),
    peach: Color(0xFFCC5530),
    peachInk: Color(0xFF94391A),
    peachTint: Color(0xFFFFEAE1),
    mauve: Color(0xFFA13E92),
    mauveInk: Color(0xFF7A2A6E),
    mauveTint: Color(0xFFFBE6F6),
    glow: Color(0xFFFFE9EF),
    shadow: Color(0x2E3B1235),
    softShadow: Color(0x0F2D1920),
  );

  static const dusk = LaineColors(
    bg: Color(0xFF17101A),
    card: Color(0xFF221826),
    surface: Color(0xFF1C141F),
    ink: Color(0xFFFBF0F5),
    mute: Color(0xFFC7AEBF),
    line: Color(0xFF3A2A3F),
    track: Color(0xFF33253A),
    rose: Color(0xFFFF8FAE),
    roseSolid: Color(0xFFFF8FAE),
    roseInk: Color(0xFFFFB0C5),
    roseTint: Color(0xFF44212F),
    onRose: Color(0xFF2A0A18),
    sage: Color(0xFFB9A3FF),
    sageSolid: Color(0xFFB9A3FF),
    sageInk: Color(0xFFCDBDFF),
    sageTint: Color(0xFF2E2548),
    onSage: Color(0xFF160C30),
    peach: Color(0xFFFFB08F),
    peachInk: Color(0xFFFFC7AE),
    peachTint: Color(0xFF40271C),
    mauve: Color(0xFFE9A0DC),
    mauveInk: Color(0xFFF2BCE8),
    mauveTint: Color(0xFF3C2038),
    glow: Color(0xFF33203A),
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

  /// True when this palette is Dusk (dark theme).
  bool get isDusk => bg == dusk.bg;

  /// Accessible border color for text fields and interactive outlines: at least 3:1 on every
  /// Laine surface (see test/v090_design_test.dart).
  Color get inputBorder => isDusk ? const Color(0xFF957A93) : const Color(0xFFA5688A);

  /// The Today dial: thread on ordinary days, on likely fertile days, and the liquid's two layers.
  Color get thread => isDusk ? const Color(0xFFF08E75) : const Color(0xFFFFA08B);
  Color get threadFertile => isDusk ? const Color(0xFFB9A3FF) : const Color(0xFFA78BFA);
  (Color, Color) liquid(Tone t) => switch (t) {
        Tone.rose => isDusk ? (const Color(0xFF5A2A3C), const Color(0xFF74334B)) : (const Color(0xFFFFD0DB), const Color(0xFFFFB3C6)),
        Tone.sage => isDusk ? (const Color(0xFF3A2E63), const Color(0xFF4A3B80)) : (const Color(0xFFE6DBFF), const Color(0xFFCFBDFF)),
        _ => isDusk ? (const Color(0xFF4F3026), const Color(0xFF693E30)) : (const Color(0xFFFFE3D3), const Color(0xFFFFCBB2)),
      };

  /// High-contrast fill & ink for predicted period pills in Calendar & WeekStrip.
  Color get predictedFill => isDusk ? const Color(0xFF4A2A38) : bg;
  Color get predictedInk => isDusk ? const Color(0xFFFFC2CF) : roseInk;

  /// Accessible (≥3.5:1) inactive progress segment color on tinted story surfaces.
  Color get storyTrack => isDusk ? const Color(0xFF9A8A9D) : const Color(0xFF8D6A7F);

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
  static const String family = 'Figtree';

  /// Headings, the dial and buttons.
  static const String display = 'Gabarito';

  static const List<double> steps = [13, 14, 15, 16, 17, 18, 20, 22, 24, 26, 28, 30, 32, 40, 44];
}

/// Corner radii. Panels are softest, controls a step tighter, small tiles tighter still.
abstract final class LaineRadius {
  static const double panel = 22;
  static const double button = 28;
  static const double control = 14;
  static const double tile = 18;
}

class LaineTheme {
  /// Material's default letter spacing makes small text look loose; Laine sets its own.
  static TextTheme _tight(TextTheme t) {
    TextStyle? z(TextStyle? s) => s?.copyWith(letterSpacing: 0);
    return TextTheme(
      displayLarge: z(t.displayLarge), displayMedium: z(t.displayMedium), displaySmall: z(t.displaySmall), //
      headlineLarge: z(t.headlineLarge), headlineMedium: z(t.headlineMedium), headlineSmall: z(t.headlineSmall),
      titleLarge: z(t.titleLarge), titleMedium: z(t.titleMedium), titleSmall: z(t.titleSmall),
      bodyLarge: z(t.bodyLarge), bodyMedium: z(t.bodyMedium), bodySmall: z(t.bodySmall),
      labelLarge: z(t.labelLarge), labelMedium: z(t.labelMedium), labelSmall: z(t.labelSmall),
    );
  }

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
      fontFamily: LaineType.family,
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
      textTheme: _tight(base.textTheme.apply(bodyColor: c.ink, displayColor: c.ink)),
      appBarTheme: AppBarThemeData(
        backgroundColor: c.bg,
        foregroundColor: c.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 4,
        titleTextStyle: TextStyle(fontFamily: LaineType.display, fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -0.2, color: c.ink),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.card,
        hintStyle: TextStyle(color: c.mute),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(LaineRadius.control), borderSide: BorderSide(color: c.inputBorder)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(LaineRadius.control), borderSide: BorderSide(color: c.inputBorder)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(LaineRadius.control), borderSide: BorderSide(color: c.roseSolid, width: 1.8)),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        // Fully opaque canvas (alpha 1.0): nothing behind a sheet ever shows through.
        backgroundColor: c.bg,
        modalBackgroundColor: c.bg,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: dusk ? const Color(0x9908050A) : const Color(0x663B1235),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        showDragHandle: false,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.ink,
        contentTextStyle: TextStyle(color: c.bg, fontSize: 15, fontWeight: FontWeight.w600),
        actionTextColor: dusk ? c.roseSolid : const Color(0xFFFFB5C5),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(LaineRadius.control)),
      ),
    );
  }
}

/// Active mood tile fill (Dawn / Dusk) and its icon color: contrast 9:1 or better.
const Color honeyApricotDawn = Color(0xFFF2B880);
const Color honeyApricotDusk = Color(0xFFEBA77A);
const Color espressoPlum = Color(0xFF3B1235);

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
      ? const SilkSwitchColors._(Color(0xFFFF8FAE), Color(0xFF7E6875), Color(0xFF2A0A18), Color(0xFFF5EFF2))
      : const SilkSwitchColors._(Color(0xFFD91652), Color(0xFFA1838F), Color(0xFFFFFFFF), Color(0xFFFFFFFF));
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
