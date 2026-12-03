import 'package:flutter/material.dart';

import '../models/flood_level.dart';

/// Official JPS flood-stage indicator colours.
///
/// These are functional tokens, not brand colours: use them ONLY to show a
/// flood stage, and never change or approximate the values. Text never takes
/// a stage colour; it sits on the colour (see [LevelStyle.foreground]) or next
/// to a [StageSwatch].
class JpsStage {
  static const bahaya = Color(0xFFC00F0C);
  static const amaran = Color(0xFFDE6408);
  static const waspada = Color(0xFFF4E119);
  static const normal = Color(0xFF28C6E4);

  /// Dark text on Amaran, Waspada and Normal (4.9:1, 13:1, 8.5:1).
  /// White on these fails WCAG AA (3.5:1, 1.3:1, 2.0:1).
  static const onLight = Color(0xFF1A1A1A);

  /// White text on Bahaya (6.3:1).
  static const onDark = Colors.white;

  // Soft backgrounds for content that belongs to a stage (status card body,
  // current threshold row). Text on them: [onTintDanger] / [onTint], at least
  // 11.6:1. The indicator colours above stay the only stage signal; a tint is
  // never shown without a swatch, icon and word.
  static const bahayaTint = Color(0xFFF7E2E2);
  static const amaranTint = Color(0xFFFBECE1);
  static const waspadaTint = Color(0xFFFEFBE3);
  static const normalTint = Color(0xFFE5F8FC);
  static const onTintDanger = Color(0xFF102C40);
  static const onTint = Color(0xFF17212B);
}

/// Stage colour, readable text colour and icon. Every stage is shown with
/// colour AND an icon AND a word, so the app still works without colour.
class LevelStyle {
  const LevelStyle(this.background, this.foreground, this.icon, this.tint, this.onTint);

  /// The JPS indicator colour.
  final Color background;

  /// Text and icons on [background].
  final Color foreground;
  final IconData icon;

  /// Soft background for stage-related content, and its text colour.
  final Color tint;
  final Color onTint;

  static LevelStyle of(FloodLevel l) => switch (l) {
        FloodLevel.normal => const LevelStyle(JpsStage.normal, JpsStage.onLight, Icons.check_circle_rounded,
            JpsStage.normalTint, JpsStage.onTint),
        FloodLevel.alert => const LevelStyle(JpsStage.waspada, JpsStage.onLight,
            Icons.notifications_active_rounded, JpsStage.waspadaTint, JpsStage.onTint),
        FloodLevel.warning => const LevelStyle(JpsStage.amaran, JpsStage.onLight, Icons.warning_rounded,
            JpsStage.amaranTint, JpsStage.onTint),
        FloodLevel.danger => const LevelStyle(JpsStage.bahaya, JpsStage.onDark, Icons.dangerous_rounded,
            JpsStage.bahayaTint, JpsStage.onTintDanger),
      };
}

/// Spacing scale (dp). Use these instead of ad-hoc numbers.
class Space {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 24.0;
}

/// Corner radii: three sizes only.
class Radii {
  static const sm = 4.0; // badges, swatches
  static const md = 8.0; // buttons, notes, inputs
  static const lg = 12.0; // sections, sheets
}

class AppTheme {
  // Brand (FloodSense, not flood stages)
  static const navy = Color(0xFF102C40);
  static const teal = Color(0xFF248B78); // large elements only (4.2:1 on white)
  static const tealText = Color(0xFF1D7464); // teal for text and small icons (5.6:1)

  // Neutrals
  static const ink = navy; // body text, 14.4:1 on white
  static const inkSoft = Color(0xFF4F5D69); // secondary text, 6.2:1 on the background
  static const background = Color(0xFFF3F5F6);
  static const surface = Colors.white;
  static const divider = Color(0xFFDDE3E7);
  static const border = Color(0xFFC9D2D8);
  static const note = Color(0xFFE9EDF0); // neutral note fill

  /// Kept for older call sites: the primary action colour.
  static const primary = navy;

  /// Predicted line in charts: dashed teal, distinct from the solid navy
  /// observed line and from every stage colour.
  static const forecast = teal;

  /// Demo mode: a colour no flood stage uses, so it is never mistaken for one.
  static const demo = Color(0xFF4A148C);
  static const demoTint = Color(0xFFEDE7F6);

  /// True when text is scaled enough that side-by-side rows should stack.
  static bool largeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) >= 13;

  static ThemeData build() {
    final scheme = ColorScheme.fromSeed(
      seedColor: navy,
      primary: navy,
      onPrimary: Colors.white,
      secondary: teal,
      surface: surface,
      onSurface: ink,
    );
    const minTap = Size(64, 52); // larger than the 48dp minimum
    final buttonShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.md));
    const buttonText = TextStyle(fontSize: 17, fontWeight: FontWeight.w600);
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      dividerTheme: const DividerThemeData(color: divider, thickness: 1, space: 1),
      // Larger base sizes than Material defaults, for older users; weights
      // stay at 400-600 so emphasis means something.
      textTheme: const TextTheme(
        displaySmall: TextStyle(fontSize: 40, fontWeight: FontWeight.w700, color: ink, height: 1.1),
        headlineMedium: TextStyle(fontSize: 28, fontWeight: FontWeight.w600, color: ink),
        headlineSmall: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, color: ink, height: 1.2),
        titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: ink),
        titleMedium: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: ink),
        titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: inkSoft, letterSpacing: 0.4),
        bodyLarge: TextStyle(fontSize: 18, height: 1.4, color: ink),
        bodyMedium: TextStyle(fontSize: 16, height: 1.4, color: ink),
        bodySmall: TextStyle(fontSize: 14, height: 1.35, color: inkSoft),
        labelLarge: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        surfaceTintColor: Colors.transparent,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: ink),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Radii.lg),
          side: const BorderSide(color: divider),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: navy,
          foregroundColor: Colors.white,
          minimumSize: minTap,
          textStyle: buttonText,
          shape: buttonShape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: navy,
          minimumSize: minTap,
          textStyle: buttonText,
          side: const BorderSide(color: border, width: 1.5),
          shape: buttonShape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: tealText,
          minimumSize: const Size(0, 48),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          shape: buttonShape,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          minimumSize: const Size(0, 52),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          selectedBackgroundColor: const Color(0xFFD7EBE6),
          selectedForegroundColor: navy,
          side: const BorderSide(color: border),
          shape: buttonShape,
        ),
      ),
      switchTheme: SwitchThemeData(
        materialTapTargetSize: MaterialTapTargetSize.padded,
        thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? Colors.white : inkSoft),
        trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? teal : note),
        trackOutlineColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? teal : inkSoft),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(Radii.lg))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.lg)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: const Color(0xFFD7EBE6), // light teal
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
              fontSize: 14,
              fontWeight: states.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
              color: ink,
            )),
        iconTheme: WidgetStateProperty.all(const IconThemeData(size: 26, color: ink)),
      ),
    );
  }
}
