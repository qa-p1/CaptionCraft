import 'package:flutter/material.dart';
import 'app_theme.dart';

/// Type scale for the Night Set system.
///
/// Montserrat carries display moments (screen titles, the home hero): wide,
/// geometric and title-card heavy. Inter carries every working surface, and
/// Space Mono is kept for timecode, where fixed-width digits stop jitter
/// during playback.
class AppTextStyles {
  AppTextStyles._();

  // ─── Display ───
  static TextStyle get display => const TextStyle(
    fontFamily: kDisplayFontFamily,
    fontSize: 44,
    height: 1.0,
    fontWeight: FontWeight.w800,
    color: kTextPrimary,
    letterSpacing: -1.4,
  );

  // ─── Headings ───
  static TextStyle get heading1 => const TextStyle(
    fontFamily: kDisplayFontFamily,
    fontSize: 30,
    height: 1.08,
    fontWeight: FontWeight.w800,
    color: kTextPrimary,
    letterSpacing: -0.8,
  );

  static TextStyle get heading2 => const TextStyle(
    fontFamily: kDisplayFontFamily,
    fontSize: 23,
    height: 1.12,
    fontWeight: FontWeight.w800,
    color: kTextPrimary,
    letterSpacing: -0.5,
  );

  static TextStyle get heading3 => const TextStyle(
    fontSize: 19,
    height: 1.2,
    fontWeight: FontWeight.w700,
    color: kTextPrimary,
    letterSpacing: -0.3,
  );

  // ─── Body ───
  static TextStyle get bodyLarge => const TextStyle(
    fontSize: 15,
    height: 1.45,
    fontWeight: FontWeight.w400,
    color: kTextPrimary,
  );

  static TextStyle get bodyMedium => const TextStyle(
    fontSize: 13,
    height: 1.4,
    fontWeight: FontWeight.w400,
    color: kTextPrimary,
  );

  static TextStyle get bodySmall => const TextStyle(
    fontSize: 11.5,
    height: 1.35,
    fontWeight: FontWeight.w400,
    color: kTextSecondary,
  );

  // ─── Labels ───
  static TextStyle get label => const TextStyle(
    fontSize: 9.5,
    fontWeight: FontWeight.w700,
    color: kTextTertiary,
    letterSpacing: 0.8,
  );

  static TextStyle get button => const TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
    color: kOnAccent,
  );

  // ─── Monospace (for timecodes) ───
  static TextStyle get timecode => const TextStyle(
    fontFamily: kMonoFontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w400,
    color: kTextPrimary,
  );

  static TextStyle get timecodeSmall => const TextStyle(
    fontFamily: kMonoFontFamily,
    fontSize: 10.5,
    fontWeight: FontWeight.w400,
    color: kTextSecondary,
  );
}
