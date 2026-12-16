/// Modulo: undefined
///
/// Le implementazioni specifiche della piattaforma restano isolate; i componenti condivisi
/// utilizzano queste interfacce senza conoscere i dettagli del dispositivo o del renderer.


import 'package:flutter/material.dart';

/// Sistema di identità visiva editoriale ispirato alle identità ufficiali dei musei:
/// - MANN (museoarcheologiconapoli.it): Rosso Pompeiano + alabastro caldo
/// - Gallerie degli Uffizi: oro mediceo e tonalità di pietra chiara.
class MuseumTheme {
  static const Color mannAccent = Color(0xFF9B2B23); // Rosso Pompeiano
  static const Color uffiziAccent = Color(0xFF8F6D2E); // Oro Mediceo Uffizi

  static const Color ink = Color(0xFF161514);
  static const Color mutedInk = Color(0xFF66635E);
  static const Color border = Color(0xFFE5E1D8);

  static const RoundedRectangleBorder sheetShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  );

  static BoxDecoration card({
    double radius = 12,
    Color color = Colors.white,
    Color borderColor = border,
    double borderWidth = 1,
  }) => BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: borderColor, width: borderWidth),
  );

  static Widget sheetHandle() => Center(
    child: Container(
      width: 38,
      height: 4,
      decoration: BoxDecoration(
        color: const Color(0xFFD6D3CB),
        borderRadius: BorderRadius.circular(2),
      ),
    ),
  );

  static Color accentFor(bool isUffizi) => isUffizi ? uffiziAccent : mannAccent;

  static Color canvasFor(bool isUffizi) =>
      isUffizi ? const Color(0xFFF8F7F4) : const Color(0xFFF6F4EF);

  static TextStyle serifTitle({
    double size = 20,
    FontWeight weight = FontWeight.w700,
    Color color = ink,
  }) => TextStyle(
    fontFamily: 'Georgia',
    fontFamilyFallback: const ['serif'],
    fontSize: size,
    fontWeight: weight,
    letterSpacing: -0.3,
    height: 1.2,
    color: color,
  );

  static ThemeData buildTheme({required bool isUffizi}) {
    final accent = accentFor(isUffizi);
    final canvas = canvasFor(isUffizi);

    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      primary: accent,
      secondary: const Color(0xFF1F5C4E),
      surface: canvas,
      brightness: Brightness.light,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: canvas,
      appBarTheme: AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: serifTitle(size: 19, weight: FontWeight.w700),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: border, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: accent, width: 1.3),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: accent,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          side: const BorderSide(color: border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: Colors.white,
        selectedColor: ink,
        secondarySelectedColor: ink,
        labelStyle: const TextStyle(fontSize: 12.5, color: ink),
        secondaryLabelStyle: const TextStyle(
          fontSize: 12.5,
          color: Colors.white,
        ),
        side: const BorderSide(color: border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      dividerTheme: const DividerThemeData(color: border, thickness: 1),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: ink,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}
