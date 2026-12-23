import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Ranglar logotipdan olingan.
abstract final class Brand {
  static const red = Color(0xFF990611);
  static const maroon = Color(0xFF3F0000);
  static const flame = Color(0xFFFE2827);
  static const cream = Color(0xFFF9F4CF);
  static const paper = Color(0xFFFBF6EA);
  static const gold = Color(0xFFB98A3A);
  static const line = Color(0xFFEDE3CF);
  static const sand = Color(0xFFF0E9D6);
  static const ink = Color(0xFF241313);
  static const muted = Color(0xFF7A6660);
  static const green = Color(0xFF1E7B4A);
  static const amber = Color(0xFFB86A00);
  static const blue = Color(0xFF1F5F9E);
}

/// Sarlavhalar uchun bezakli shrift. Faqat yirik yozuvda ishlatiladi.
TextStyle display(double size, {Color color = Brand.ink, double height = 1.1}) =>
    TextStyle(fontFamily: 'packages/baxa_core/Yeseva', fontSize: size, color: color, height: height);

const softShadow = [BoxShadow(color: Color(0x14401A10), blurRadius: 24, offset: Offset(0, 8)), BoxShadow(color: Color(0x0A401A10), blurRadius: 4, offset: Offset(0, 1))];

ThemeData baxaTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Brand.red).copyWith(
    primary: Brand.red,
    onPrimary: Colors.white,
    primaryContainer: const Color(0xFFFBE3DD),
    onPrimaryContainer: Brand.maroon,
    secondary: Brand.maroon,
    onSecondary: Brand.cream,
    surface: Brand.paper,
    onSurface: Brand.ink,
    onSurfaceVariant: Brand.muted,
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: Colors.white,
    surfaceContainer: Colors.white,
    surfaceContainerHigh: Colors.white,
    surfaceContainerHighest: Brand.sand,
    outline: const Color(0xFFCDBFB0),
    outlineVariant: const Color(0xFFE8DECB),
  );
  final base = ThemeData(colorScheme: scheme, useMaterial3: true, fontFamily: 'packages/baxa_core/Inter');
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  const buttonText = TextStyle(fontFamily: 'packages/baxa_core/Inter', fontSize: 16, fontWeight: FontWeight.w700);
  return base.copyWith(
    scaffoldBackgroundColor: Brand.paper,
    appBarTheme: const AppBarTheme(
      backgroundColor: Brand.maroon,
      foregroundColor: Brand.cream,
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      titleTextStyle: TextStyle(fontFamily: 'packages/baxa_core/Inter', fontSize: 19, fontWeight: FontWeight.w700, color: Brand.cream),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(48, 52), padding: const EdgeInsets.symmetric(horizontal: 18), shape: shape, textStyle: buttonText),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48), padding: const EdgeInsets.symmetric(horizontal: 14), shape: shape, textStyle: buttonText.copyWith(fontSize: 15), side: BorderSide(color: scheme.outline)),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(textStyle: buttonText.copyWith(fontSize: 15))),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: scheme.outline)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: scheme.outline)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Brand.red, width: 2)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: scheme.primaryContainer,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontFamily: 'packages/baxa_core/Inter',
          fontSize: 12,
          fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: s.contains(WidgetState.selected) ? Brand.red : Brand.muted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(color: s.contains(WidgetState.selected) ? Brand.red : Brand.muted)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Brand.paper, showDragHandle: true),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Brand.ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: Colors.white,
      selectedColor: Brand.red,
      side: BorderSide(color: scheme.outlineVariant),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
  );
}
