import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

BoxDecoration metricCardDecoration({
  required Color background,
  required bool isDark,
  required Color shadowColor,
}) => BoxDecoration(
  color: background,
  borderRadius: BorderRadius.circular(12),
  border: Border.all(
    color: isDark ? const Color(0xFF2A362F) : Colors.transparent,
  ),
  boxShadow: [
    BoxShadow(color: shadowColor, blurRadius: 2, offset: const Offset(0, 1)),
  ],
);

TextStyle metricCardLabelStyle({required bool isDark, required Color color}) =>
    GoogleFonts.plusJakartaSans(
      fontSize: 11,
      fontWeight: isDark ? FontWeight.w600 : FontWeight.w700,
      color: color,
      letterSpacing: 0.6,
    );
