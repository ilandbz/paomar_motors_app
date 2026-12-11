import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Paleta oficial de Paomar Motor's E.I.R.L.
class PaomarColors {
  PaomarColors._();

  // Identidad corporativa
  static const Color primaryDark = Color(0xFF0F294A); // Azul Marino Corporativo
  static const Color primaryAction = Color(0xFF1D5FA7); // Azul Royal Mecánico
  static const Color steelBorder = Color(0xFF64748B); // Gris Acero Metálico
  static const Color steelMuted = Color(0xFF94A3B8);

  // Modo Oscuro de Taller (predeterminado en taller/almacén)
  static const Color darkBackground = Color(0xFF0B1320);
  static const Color darkSurface = Color(0xFF131F33);
  static const Color darkSurfaceElevated = Color(0xFF1A2A44);
  static const Color darkBorder = Color(0xFF233554);

  // Modo Claro de Mostrador
  static const Color lightBackground = Color(0xFFF8FAFC);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightBorder = Color(0xFFCBD5E1);

  // Semántica estricta de estados
  static const Color success = Color(0xFF10B981); // Aceptado SUNAT / Stock Óptimo
  static const Color warning = Color(0xFFF59E0B); // Stock Bajo / OT en Proceso
  static const Color error = Color(0xFFEF4444); // Rechazado SUNAT / Stock Agotado
}

/// Controlador del modo de tema: Oscuro (Taller/Almacén) por defecto.
final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.dark);

class AppTheme {
  AppTheme._();

  static ThemeData get darkWorkshopTheme {
    const colorScheme = ColorScheme.dark(
      primary: PaomarColors.primaryAction,
      onPrimary: Colors.white,
      secondary: PaomarColors.primaryDark,
      onSecondary: Colors.white,
      surface: PaomarColors.darkSurface,
      onSurface: Color(0xFFF1F5F9),
      error: PaomarColors.error,
      onError: Colors.white,
      outline: PaomarColors.darkBorder,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: PaomarColors.darkBackground,
      appBarTheme: const AppBarTheme(
        backgroundColor: PaomarColors.primaryDark,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: PaomarColors.darkSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: PaomarColors.darkBorder, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: PaomarColors.darkSurfaceElevated,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: PaomarColors.darkBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: PaomarColors.darkBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: PaomarColors.primaryAction, width: 1.8),
        ),
        labelStyle: const TextStyle(color: PaomarColors.steelMuted),
        hintStyle: const TextStyle(color: PaomarColors.steelBorder),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: PaomarColors.primaryAction,
          foregroundColor: Colors.white,
          minimumSize: const Size(double.infinity, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: PaomarColors.steelBorder),
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: PaomarColors.darkSurface,
        indicatorColor: PaomarColors.primaryAction.withValues(alpha: 0.25),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            );
          }
          return const TextStyle(color: PaomarColors.steelMuted, fontSize: 12);
        }),
      ),
      dividerTheme: const DividerThemeData(
        color: PaomarColors.darkBorder,
        thickness: 1,
      ),
    );
  }

  static ThemeData get lightCounterTheme {
    const colorScheme = ColorScheme.light(
      primary: PaomarColors.primaryAction,
      onPrimary: Colors.white,
      secondary: PaomarColors.primaryDark,
      onSecondary: Colors.white,
      surface: PaomarColors.lightSurface,
      onSurface: PaomarColors.primaryDark,
      error: PaomarColors.error,
      onError: Colors.white,
      outline: PaomarColors.lightBorder,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: PaomarColors.lightBackground,
      appBarTheme: const AppBarTheme(
        backgroundColor: PaomarColors.primaryDark,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: PaomarColors.lightSurface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: PaomarColors.lightBorder, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: PaomarColors.lightSurface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: PaomarColors.lightBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: PaomarColors.lightBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: PaomarColors.primaryAction, width: 1.8),
        ),
        labelStyle: const TextStyle(color: PaomarColors.steelBorder),
        hintStyle: const TextStyle(color: PaomarColors.steelMuted),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: PaomarColors.primaryAction,
          foregroundColor: Colors.white,
          minimumSize: const Size(double.infinity, 52),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: PaomarColors.primaryDark,
          side: const BorderSide(color: PaomarColors.lightBorder),
          minimumSize: const Size(0, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: PaomarColors.lightSurface,
        indicatorColor: PaomarColors.primaryAction.withValues(alpha: 0.14),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(
              color: PaomarColors.primaryDark,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            );
          }
          return const TextStyle(color: PaomarColors.steelBorder, fontSize: 12);
        }),
      ),
      dividerTheme: const DividerThemeData(
        color: PaomarColors.lightBorder,
        thickness: 1,
      ),
    );
  }
}
