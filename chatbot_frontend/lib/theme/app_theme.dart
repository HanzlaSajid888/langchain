import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTheme {
  static const Color navyDark = Color(0xFF0F1E36);
  static const Color navyMedium = Color(0xFF1E3354);
  static const Color goldAccent = Color(0xFFF5C77E);
  static const Color crimsonAccent = Color(0xFF842029);
  static const Color creamBg = Color(0xFFFAF9F7);
  static const Color borderSubtle = Color(0xFFE2DDD3);

  static ThemeData get lightTheme {
    return ThemeData(
      scaffoldBackgroundColor: creamBg,
      primaryColor: navyDark,
      fontFamily: GoogleFonts.sourceSans3().fontFamily,
      appBarTheme: const AppBarTheme(
        backgroundColor: navyDark,
        elevation: 0,
        centerTitle: false,
      ),
      textTheme: TextTheme(
        headlineMedium: GoogleFonts.merriweather(
          color: navyDark,
          fontWeight: FontWeight.bold,
          fontSize: 22,
        ),
        titleLarge: GoogleFonts.merriweather(
          color: navyDark,
          fontWeight: FontWeight.w700,
          fontSize: 18,
        ),
        bodyMedium: const TextStyle(color: Color(0xFF1A1A1A), fontSize: 14),
      ),
    );
  }
}
