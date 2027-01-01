import 'package:flutter/material.dart';

/// Colour themes + font choices for ChabiBook (KharchaBook-style
/// appearance picker, trimmed to what suits a password manager).
/// Fonts are Android system families only — the app has no internet
/// permission, so no downloaded fonts.
class ChabiColorTheme {
  const ChabiColorTheme(this.id, this.label, this.seed);
  final String id;
  final String label;
  final Color seed;
}

const List<ChabiColorTheme> chabiColorThemes = [
  ChabiColorTheme('teal', 'Chabi Teal', Color(0xFF0D4754)),
  ChabiColorTheme('indigo', 'Royal Indigo', Color(0xFF3D4FB8)),
  ChabiColorTheme('emerald', 'Emerald', Color(0xFF0E7A4F)),
  ChabiColorTheme('amber', 'Sunset Amber', Color(0xFFB25E09)),
  ChabiColorTheme('rose', 'Rose', Color(0xFFB23A5E)),
  ChabiColorTheme('slate', 'Slate Mono', Color(0xFF455A64)),
];

ChabiColorTheme colorThemeById(String id) => chabiColorThemes.firstWhere(
      (t) => t.id == id,
      orElse: () => chabiColorThemes.first,
    );

class ChabiFont {
  const ChabiFont(this.id, this.label, this.family);
  final String id;
  final String label;

  /// Android system font family name, null = phone default.
  final String? family;
}

const List<ChabiFont> chabiFonts = [
  ChabiFont('default', 'Default', null),
  ChabiFont('serif', 'Serif', 'serif'),
  ChabiFont('condensed', 'Condensed', 'sans-serif-condensed'),
  ChabiFont('light', 'Light', 'sans-serif-light'),
  ChabiFont('mono', 'Monospace', 'monospace'),
];

ChabiFont fontById(String id) =>
    chabiFonts.firstWhere((f) => f.id == id, orElse: () => chabiFonts.first);

ThemeData buildChabiTheme({
  required String colorThemeId,
  required String fontId,
  required Brightness brightness,
}) {
  final seed = colorThemeById(colorThemeId).seed;
  final family = fontById(fontId).family;
  final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness);
  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: family,
  );
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: family,
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: scheme.onSurface,
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.6)),
      ),
      margin: EdgeInsets.zero,
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      filled: true,
      fillColor: scheme.surfaceContainerLowest,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: TextStyle(
          fontFamily: family,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: TextStyle(
          fontFamily: family,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 2),
    ),
  );
}
