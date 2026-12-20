import 'package:flutter/material.dart';

// ─────────────────────────────────────────────────────────────────────────────
// CaptionCraft "Night Set" design system.
//
// A grading-suite palette: deep indigo ink instead of flat black, layered
// surfaces that read like lit panels in a dark room, and one signature colour,
// Marquee gold, reserved for what is live: the playhead, the selection, the
// primary action. Every other hue is a track colour, so the timeline reads at
// a glance: indigo video, mint audio, rose captions, violet titles, sky
// overlays, orchid effects.
// ─────────────────────────────────────────────────────────────────────────────

// ─── Base ink & surfaces (darkest → lightest) ───
const Color kSurfaceSunken = Color(0xFF070912);
const Color kBackground = Color(0xFF0B0E1A);
const Color kSurface = Color(0xFF111527);
const Color kSurfaceElevated = Color(0xFF181D33);
const Color kSurfaceHigh = Color(0xFF20263F);
const Color kSurfaceOverlay = Color(0xFF29304D);

// ─── Signature & companion ───
/// Marquee gold: playhead, selection, primary actions.
const Color kAccent = Color(0xFFFFC83D);

/// Lumen periwinkle: secondary emphasis, identity and progress.
const Color kAccentSecondary = Color(0xFFA79BFF);

/// Ink that sits on Marquee gold (about 13:1 contrast).
const Color kOnAccent = Color(0xFF1B1405);
const Color kAccentDeep = Color(0xFFE0A41C);
const Color kAccentContainer = Color(0xFF3A2E0C);
const Color kOnAccentContainer = Color(0xFFFFE6A6);

/// Karaoke "reached word" colour burned into captions. This is content, not
/// chrome: previews and exports keep the colour creators have already
/// published with, independent of the interface palette.
const Color kKaraokeHighlight = Color(0xFFFF7548);

// ─── Text ───
const Color kTextPrimary = Color(0xFFEEF0F8);
const Color kTextSecondary = Color(0xFFA3A9C4);
const Color kTextTertiary = Color(0xFF7E85A4);

// ─── Lines ───
const Color kBorder = Color(0xFF262C47);
const Color kBorderStrong = Color(0xFF363E61);

/// A faint top-edge light that makes raised panels read as lit glass.
const Color kHighlightEdge = Color(0x14FFFFFF);

// ─── Semantic ───
const Color kSuccess = Color(0xFF4FDB9C);
const Color kWarning = Color(0xFFFFA04D);
const Color kError = Color(0xFFFF5F75);
const Color kInfo = Color(0xFF66B8FF);

// ─── Track colours (stroke, fill) ───
const Color kTrackVideo = Color(0xFF7D93FF);
const Color kTrackVideoFill = Color(0xFF1D2858);
const Color kTrackAudio = Color(0xFF41D9B4);
const Color kTrackAudioFill = Color(0xFF0E3638);
const Color kTrackCaption = Color(0xFFFF89AC);
const Color kTrackCaptionFill = Color(0xFF451D34);
const Color kTrackText = Color(0xFFB79FFF);
const Color kTrackTextFill = Color(0xFF2C2256);
const Color kTrackOverlay = Color(0xFF5DC4FF);
const Color kTrackOverlayFill = Color(0xFF113350);
const Color kTrackEffect = Color(0xFFEE8CFF);
const Color kTrackEffectFill = Color(0xFF3E1C47);

// ─── Type ───
const String kFontFamily = 'Inter';
const String kDisplayFontFamily = 'Montserrat';
const String kMonoFontFamily = 'Space Mono';

// ─── Shape ───
const double kRadiusXSmall = 5;
const double kRadiusSmall = 8;
const double kRadiusMedium = 11;
const double kRadiusLarge = 16;
const double kRadiusXLarge = 22;
const double kRadiusSheet = 24;

/// Spacing scale (4-pt grid).
class AppSpace {
  AppSpace._();

  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
}

/// Motion tokens. Interface motion answers an action; nothing loops.
class AppMotion {
  AppMotion._();

  static const Duration instant = Duration(milliseconds: 90);
  static const Duration fast = Duration(milliseconds: 140);
  static const Duration base = Duration(milliseconds: 200);
  static const Duration slow = Duration(milliseconds: 300);
  static const Duration emphasized = Duration(milliseconds: 420);

  static const Curve standard = Curves.easeOutCubic;
  static const Curve emphasizedCurve = Cubic(0.2, 0, 0, 1);
  static const Curve exit = Curves.easeInCubic;
  static const Curve spring = Curves.easeOutBack;
}

/// Elevation recipes: soft ink shadows.
class AppShadows {
  AppShadows._();

  static const List<BoxShadow> raised = [
    BoxShadow(color: Color(0x52000008), blurRadius: 18, offset: Offset(0, 8)),
  ];

  static const List<BoxShadow> floating = [
    BoxShadow(color: Color(0x73000008), blurRadius: 36, offset: Offset(0, 18)),
    BoxShadow(color: Color(0x33000008), blurRadius: 6, offset: Offset(0, 2)),
  ];

  static List<BoxShadow> accentGlow([double strength = 1]) => [
    BoxShadow(
      color: kAccent.withValues(alpha: 0.26 * strength),
      blurRadius: 22 * strength,
      offset: Offset(0, 8 * strength),
    ),
  ];
}

/// Shared gradients for lit panels and the signature gold.
class AppDecor {
  AppDecor._();

  static const LinearGradient panelSheen = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF161B31), kSurface],
    stops: [0, 0.6],
  );

  static const LinearGradient accentSweep = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFFFFDA6B), kAccent, kAccentDeep],
    stops: [0, 0.45, 1],
  );

  static const BorderSide focusRing = BorderSide(color: kAccent, width: 1.6);
}

class AppTheme {
  AppTheme._();

  static const TextStyle _display = TextStyle(
    fontFamily: kDisplayFontFamily,
    fontWeight: FontWeight.w800,
    color: kTextPrimary,
  );

  static WidgetStateProperty<Color?> _overlayFor(Color base) =>
      WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.pressed)) {
          return base.withValues(alpha: 0.16);
        }
        if (states.contains(WidgetState.hovered)) {
          return base.withValues(alpha: 0.08);
        }
        if (states.contains(WidgetState.focused)) {
          return base.withValues(alpha: 0.12);
        }
        return null;
      });

  static ThemeData get darkTheme {
    final baseTextTheme = ThemeData.dark(useMaterial3: true).textTheme
        .apply(
          fontFamily: kFontFamily,
          bodyColor: kTextPrimary,
          displayColor: kTextPrimary,
        )
        .copyWith(
          displayLarge: _display.copyWith(
            fontSize: 50,
            height: 1.0,
            letterSpacing: -1.6,
          ),
          displayMedium: _display.copyWith(
            fontSize: 38,
            height: 1.04,
            letterSpacing: -1.1,
          ),
          headlineLarge: _display.copyWith(
            fontSize: 30,
            height: 1.1,
            letterSpacing: -0.7,
          ),
          headlineMedium: _display.copyWith(
            fontSize: 24,
            height: 1.15,
            letterSpacing: -0.45,
          ),
          titleLarge: const TextStyle(
            fontFamily: kFontFamily,
            fontSize: 19,
            height: 1.2,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
          ),
          titleMedium: const TextStyle(
            fontFamily: kFontFamily,
            fontSize: 15,
            height: 1.25,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.1,
          ),
          bodyLarge: const TextStyle(
            fontFamily: kFontFamily,
            fontSize: 15,
            height: 1.45,
            fontWeight: FontWeight.w400,
          ),
          bodyMedium: const TextStyle(
            fontFamily: kFontFamily,
            fontSize: 13,
            height: 1.4,
            fontWeight: FontWeight.w400,
          ),
          bodySmall: const TextStyle(
            fontFamily: kFontFamily,
            color: kTextSecondary,
            fontSize: 11.5,
            height: 1.35,
            fontWeight: FontWeight.w400,
          ),
          labelLarge: const TextStyle(
            fontFamily: kFontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.05,
          ),
          labelMedium: const TextStyle(
            fontFamily: kFontFamily,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
          labelSmall: const TextStyle(
            fontFamily: kFontFamily,
            color: kTextSecondary,
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.45,
          ),
        );

    final scheme =
        ColorScheme.fromSeed(
          seedColor: kAccent,
          brightness: Brightness.dark,
          surface: kSurface,
          error: kError,
        ).copyWith(
          primary: kAccent,
          onPrimary: kOnAccent,
          primaryContainer: kAccentContainer,
          onPrimaryContainer: kOnAccentContainer,
          secondary: kAccentSecondary,
          onSecondary: const Color(0xFF15113A),
          secondaryContainer: const Color(0xFF2A2557),
          onSecondaryContainer: const Color(0xFFE2DDFF),
          tertiary: kTrackAudio,
          onTertiary: const Color(0xFF032420),
          surface: kSurface,
          onSurface: kTextPrimary,
          onSurfaceVariant: kTextSecondary,
          surfaceContainerLowest: kSurfaceSunken,
          surfaceContainerLow: kSurface,
          surfaceContainer: kSurfaceElevated,
          surfaceContainerHigh: kSurfaceHigh,
          surfaceContainerHighest: kSurfaceOverlay,
          outline: kBorderStrong,
          outlineVariant: kBorder,
          scrim: const Color(0xFF03040A),
          inverseSurface: kTextPrimary,
          onInverseSurface: kBackground,
        );

    final focusedSide = WidgetStateProperty.resolveWith<BorderSide?>(
      (states) =>
          states.contains(WidgetState.focused) ? AppDecor.focusRing : null,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: kFontFamily,
      scaffoldBackgroundColor: kBackground,
      canvasColor: kSurface,
      primaryColor: kAccent,
      colorScheme: scheme,
      textTheme: baseTextTheme,
      splashFactory: InkRipple.splashFactory,
      splashColor: kAccent.withValues(alpha: 0.08),
      highlightColor: Colors.white.withValues(alpha: 0.03),
      hoverColor: const Color(0xFF8C9BFF).withValues(alpha: 0.06),
      focusColor: kAccent.withValues(alpha: 0.14),
      visualDensity: const VisualDensity(horizontal: -0.25, vertical: -0.25),
      appBarTheme: const AppBarTheme(
        backgroundColor: kBackground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: 60,
        titleTextStyle: TextStyle(
          fontFamily: kFontFamily,
          color: kTextPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.25,
        ),
        iconTheme: IconThemeData(color: kTextPrimary),
        actionsIconTheme: IconThemeData(color: kTextPrimary),
      ),
      cardTheme: CardThemeData(
        color: kSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kRadiusLarge),
          side: const BorderSide(color: kBorder),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: kSurfaceElevated,
        hoverColor: kSurfaceHigh.withValues(alpha: 0.6),
        hintStyle: const TextStyle(
          fontFamily: kFontFamily,
          color: kTextTertiary,
          fontSize: 14,
        ),
        labelStyle: const TextStyle(
          fontFamily: kFontFamily,
          color: kTextSecondary,
          fontSize: 13,
        ),
        floatingLabelStyle: const TextStyle(
          fontFamily: kFontFamily,
          color: kAccent,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        prefixIconColor: WidgetStateColor.resolveWith(
          (states) =>
              states.contains(WidgetState.focused) ? kAccent : kTextSecondary,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 15,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(kRadiusMedium),
          borderSide: const BorderSide(color: kBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(kRadiusMedium),
          borderSide: const BorderSide(color: kBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(kRadiusMedium),
          borderSide: const BorderSide(color: kAccent, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(kRadiusMedium),
          borderSide: const BorderSide(color: kError),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(kRadiusMedium),
          borderSide: const BorderSide(color: kError, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: kAccent,
          foregroundColor: kOnAccent,
          disabledBackgroundColor: kSurfaceHigh,
          disabledForegroundColor: kTextTertiary,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(kRadiusMedium),
          ),
          minimumSize: const Size(48, 46),
          animationDuration: AppMotion.fast,
          textStyle: const TextStyle(
            fontFamily: kFontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ).copyWith(overlayColor: _overlayFor(kOnAccent), side: focusedSide),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: kAccent,
          foregroundColor: kOnAccent,
          disabledBackgroundColor: kSurfaceHigh,
          disabledForegroundColor: kTextTertiary,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(kRadiusMedium),
          ),
          minimumSize: const Size(48, 44),
          animationDuration: AppMotion.fast,
          textStyle: const TextStyle(
            fontFamily: kFontFamily,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.05,
          ),
        ).copyWith(overlayColor: _overlayFor(kOnAccent)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style:
            OutlinedButton.styleFrom(
              foregroundColor: kTextPrimary,
              backgroundColor: kSurfaceElevated.withValues(alpha: 0.4),
              disabledForegroundColor: kTextTertiary,
              side: const BorderSide(color: kBorderStrong),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(kRadiusMedium),
              ),
              minimumSize: const Size(48, 44),
              animationDuration: AppMotion.fast,
              textStyle: const TextStyle(
                fontFamily: kFontFamily,
                fontWeight: FontWeight.w600,
              ),
            ).copyWith(
              overlayColor: _overlayFor(kTextPrimary),
              side: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.focused)
                    ? AppDecor.focusRing
                    : states.contains(WidgetState.hovered)
                    ? const BorderSide(color: Color(0xFF4A5380))
                    : states.contains(WidgetState.disabled)
                    ? const BorderSide(color: kBorder)
                    : const BorderSide(color: kBorderStrong),
              ),
            ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: kAccent,
          disabledForegroundColor: kTextTertiary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(kRadiusSmall),
          ),
          minimumSize: const Size(40, 40),
          animationDuration: AppMotion.fast,
          textStyle: const TextStyle(
            fontFamily: kFontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ).copyWith(overlayColor: _overlayFor(kAccent)),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: kTextPrimary,
          backgroundColor: Colors.transparent,
          disabledForegroundColor: kTextTertiary.withValues(alpha: 0.6),
          highlightColor: kAccent.withValues(alpha: 0.12),
          animationDuration: AppMotion.fast,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(kRadiusSmall),
          ),
        ).copyWith(side: focusedSide),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? kAccent.withValues(alpha: 0.16)
                : Colors.transparent,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? kTextSecondary.withValues(alpha: 0.5)
                : states.contains(WidgetState.selected)
                ? kAccent
                : kTextPrimary,
          ),
          overlayColor: _overlayFor(kAccent),
          side: const WidgetStatePropertyAll(BorderSide(color: kBorderStrong)),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(
              fontFamily: kFontFamily,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: kSurfaceElevated,
        selectedColor: kAccent.withValues(alpha: 0.16),
        disabledColor: kSurfaceElevated.withValues(alpha: 0.5),
        checkmarkColor: kAccent,
        side: const BorderSide(color: kBorder),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kRadiusSmall),
        ),
        labelStyle: const TextStyle(
          fontFamily: kFontFamily,
          color: kTextSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: const TextStyle(
          fontFamily: kFontFamily,
          color: kAccent,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: kAccent,
        inactiveTrackColor: kBorderStrong,
        thumbColor: kAccent,
        overlayColor: kAccent.withValues(alpha: 0.14),
        valueIndicatorColor: kSurfaceOverlay,
        valueIndicatorTextStyle: const TextStyle(
          fontFamily: kFontFamily,
          color: kTextPrimary,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
        trackHeight: 3.5,
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 7,
          elevation: 2,
          pressedElevation: 4,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 15),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? kOnAccent
              : kTextSecondary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? kAccent : kSurfaceHigh,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? kAccent : kBorderStrong,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        visualDensity: VisualDensity.compact,
        side: const BorderSide(color: kBorderStrong, width: 1.4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? kAccent : null,
        ),
        checkColor: const WidgetStatePropertyAll(kOnAccent),
      ),
      radioTheme: RadioThemeData(
        visualDensity: VisualDensity.compact,
        fillColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? kAccent : kTextTertiary,
        ),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: kTextSecondary,
        textColor: kTextPrimary,
        selectedColor: kAccent,
        selectedTileColor: Color(0x1AFFC83D),
        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        minTileHeight: 48,
        minLeadingWidth: 28,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(kRadiusMedium)),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        indicator: const UnderlineTabIndicator(
          borderSide: BorderSide(color: kAccent, width: 2.5),
          borderRadius: BorderRadius.vertical(top: Radius.circular(3)),
        ),
        dividerColor: kBorder,
        labelColor: kTextPrimary,
        unselectedLabelColor: kTextSecondary,
        indicatorSize: TabBarIndicatorSize.label,
        overlayColor: _overlayFor(kAccent),
        labelStyle: const TextStyle(
          fontFamily: kFontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: kFontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 66,
        elevation: 0,
        backgroundColor: kSurface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: kAccent.withValues(alpha: 0.16),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? kAccent
                : kTextSecondary,
            size: 21,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: kFontFamily,
            color: states.contains(WidgetState.selected)
                ? kTextPrimary
                : kTextSecondary,
            fontSize: 10,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w600,
          ),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: kAccent,
        foregroundColor: kOnAccent,
        elevation: 6,
        focusElevation: 6,
        hoverElevation: 8,
        highlightElevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(18)),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.dragged)
              ? kTextTertiary
              : states.contains(WidgetState.hovered)
              ? kBorderStrong
              : kBorder,
        ),
        radius: const Radius.circular(99),
        thickness: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.hovered) ? 6 : 4,
        ),
        crossAxisMargin: 3,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: kSurface,
        modalBackgroundColor: Colors.transparent,
        modalBarrierColor: Color(0x9903040A),
        surfaceTintColor: Colors.transparent,
        showDragHandle: false,
        dragHandleColor: kBorderStrong,
        elevation: 0,
        modalElevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(kRadiusSheet),
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: kSurfaceOverlay,
        contentTextStyle: const TextStyle(
          fontFamily: kFontFamily,
          color: kTextPrimary,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        actionTextColor: kAccent,
        elevation: 14,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kRadiusMedium),
          side: const BorderSide(color: kBorderStrong),
        ),
        behavior: SnackBarBehavior.floating,
      ),
      dividerTheme: const DividerThemeData(color: kBorder, thickness: 1),
      dialogTheme: DialogThemeData(
        backgroundColor: kSurface,
        surfaceTintColor: Colors.transparent,
        barrierColor: const Color(0xA603040A),
        elevation: 24,
        shadowColor: const Color(0xFF000008),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kRadiusXLarge),
          side: const BorderSide(color: kBorderStrong),
        ),
        titleTextStyle: const TextStyle(
          fontFamily: kFontFamily,
          color: kTextPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
        contentTextStyle: const TextStyle(
          fontFamily: kFontFamily,
          color: kTextSecondary,
          fontSize: 13,
          height: 1.45,
        ),
        actionsPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: kSurfaceHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 16,
        shadowColor: const Color(0xFF000008),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kRadiusMedium),
          side: const BorderSide(color: kBorderStrong),
        ),
        textStyle: const TextStyle(
          fontFamily: kFontFamily,
          color: kTextPrimary,
          fontSize: 13,
        ),
        labelTextStyle: const WidgetStatePropertyAll(
          TextStyle(fontFamily: kFontFamily, color: kTextPrimary, fontSize: 13),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: kSurfaceOverlay,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: kBorderStrong),
          boxShadow: AppShadows.raised,
        ),
        textStyle: const TextStyle(
          fontFamily: kFontFamily,
          color: kTextPrimary,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
        waitDuration: const Duration(milliseconds: 450),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: kAccent,
        linearTrackColor: kBorder,
        circularTrackColor: kBorder,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: kAccent,
        selectionColor: kAccent.withValues(alpha: 0.3),
        selectionHandleColor: kAccent,
      ),
      badgeTheme: const BadgeThemeData(
        backgroundColor: kAccent,
        textColor: kOnAccent,
      ),
    );
  }
}
