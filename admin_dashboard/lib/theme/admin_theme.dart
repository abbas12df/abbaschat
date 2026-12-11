import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Bespoke Enterprise Design System for Nisaba Command & Security Console.
/// Crafted with an Obsidian-Slate palette, 1px hairline borders, and
/// IBM Plex Sans Arabic + JetBrains Mono tabular typography.
class AdminColors {
  AdminColors._();

  // Layered Obsidian Surfaces (Zero Material 3 green-grey tint)
  static const Color canvas = Color(0xFF060911);
  static const Color sidebar = Color(0xFF080D18);
  static const Color header = Color(0xFF080D18);
  static const Color surface = Color(0xFF0C1322);
  static const Color surfaceElevated = Color(0xFF111A2E);
  static const Color surfaceHover = Color(0xFF16223B);
  static const Color surfaceInput = Color(0xFF090F1C);

  // Architectural Hairline Borders
  static const Color border = Color(0xFF1A263D);
  static const Color borderStrong = Color(0xFF263859);
  static const Color divider = Color(0xFF152033);

  // Text Hierarchy
  static const Color textPrimary = Color(0xFFF1F5F9);
  static const Color textSecondary = Color(0xFF94A3B8);
  static const Color textMuted = Color(0xFF64748B);

  // Restrained Semantic Accents
  static const Color primary = Color(0xFF0EA5E9); // Precision Sapphire
  static const Color primaryBright = Color(0xFF38BDF8); // Sky Highlight
  static const Color cyan = Color(0xFF06B6D4);
  static const Color emerald = Color(0xFF10B981); // Verified / Healthy
  static const Color amber = Color(0xFFF59E0B); // Warning / Attention
  static const Color crimson = Color(0xFFEF4444); // Critical / Lockdown
  static const Color rose = Color(0xFFF43F5E);
  static const Color violet = Color(0xFF8B5CF6);
}

class AdminTheme {
  AdminTheme._();

  static bool get _isFlutterTest {
    if (kIsWeb) return false;
    try {
      return Platform.environment.containsKey('FLUTTER_TEST');
    } catch (_) {
      return false;
    }
  }

  static TextStyle sans({
    double fontSize = 13.5,
    FontWeight fontWeight = FontWeight.w400,
    Color color = AdminColors.textPrimary,
    double? height,
    double? letterSpacing,
  }) {
    final base = TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );
    if (_isFlutterTest) return base;
    return GoogleFonts.ibmPlexSansArabic(textStyle: base);
  }

  static TextStyle mono({
    double fontSize = 12,
    FontWeight fontWeight = FontWeight.w500,
    Color color = AdminColors.textSecondary,
    double? letterSpacing,
  }) {
    final base = TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    if (_isFlutterTest) {
      return base.copyWith(fontFamily: 'Consolas');
    }
    return GoogleFonts.jetBrainsMono(textStyle: base);
  }

  static ThemeData darkTheme() {
    final baseDark = ThemeData.dark(useMaterial3: true);
    final textTheme = _isFlutterTest
        ? baseDark.textTheme
        : GoogleFonts.ibmPlexSansArabicTextTheme(baseDark.textTheme);

    return baseDark.copyWith(
      scaffoldBackgroundColor: AdminColors.canvas,
      canvasColor: AdminColors.sidebar,
      dividerColor: AdminColors.divider,
      splashFactory: InkSparkle.splashFactory,
      colorScheme: const ColorScheme.dark(
        primary: AdminColors.primaryBright,
        onPrimary: Color(0xFF04101F),
        secondary: AdminColors.emerald,
        onSecondary: Color(0xFF031710),
        error: AdminColors.crimson,
        onError: Colors.white,
        surface: AdminColors.surface,
        onSurface: AdminColors.textPrimary,
        surfaceContainerHighest: AdminColors.surfaceElevated,
        outline: AdminColors.border,
      ),
      textTheme: textTheme.apply(
        bodyColor: AdminColors.textPrimary,
        displayColor: AdminColors.textPrimary,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AdminColors.header,
        foregroundColor: AdminColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: sans(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: AdminColors.textPrimary,
        ),
      ),
      cardTheme: CardThemeData(
        color: AdminColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AdminColors.border, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AdminColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 16,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AdminColors.borderStrong, width: 1),
        ),
        titleTextStyle: sans(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: AdminColors.textPrimary,
        ),
        contentTextStyle: sans(
          fontSize: 13.5,
          color: AdminColors.textSecondary,
          height: 1.55,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AdminColors.surfaceInput,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        hintStyle: sans(fontSize: 13, color: AdminColors.textMuted),
        labelStyle: sans(fontSize: 13, color: AdminColors.textSecondary),
        floatingLabelStyle: sans(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: AdminColors.primaryBright,
        ),
        prefixIconColor: AdminColors.textMuted,
        suffixIconColor: AdminColors.textMuted,
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AdminColors.border, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(
            color: AdminColors.primaryBright,
            width: 1.4,
          ),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AdminColors.crimson, width: 1),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: AdminColors.crimson, width: 1.4),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AdminColors.surfaceElevated,
        contentTextStyle: sans(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: AdminColors.textPrimary,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: AdminColors.borderStrong),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AdminColors.divider,
        thickness: 1,
        space: 1,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AdminColors.surfaceElevated,
        selectedColor: AdminColors.primary.withValues(alpha: 0.18),
        side: const BorderSide(color: AdminColors.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        labelStyle: sans(fontSize: 12, color: AdminColors.textSecondary),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.white;
          }
          return AdminColors.textSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return AdminColors.primary;
          }
          return AdminColors.surfaceInput;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.transparent;
          }
          return AdminColors.borderStrong;
        }),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AdminColors.primary,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: sans(fontSize: 13, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AdminColors.textPrimary,
          side: const BorderSide(color: AdminColors.borderStrong),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: sans(fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: const Color(0xFF162238),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AdminColors.borderStrong),
        ),
        textStyle: sans(fontSize: 11.5, color: AdminColors.textPrimary),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.all(
          AdminColors.borderStrong.withValues(alpha: 0.7),
        ),
        radius: const Radius.circular(6),
        thickness: WidgetStateProperty.all(6),
      ),
    );
  }
}
