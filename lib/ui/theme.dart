import 'dart:ui' show lerpDouble;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import '../models/theme_color.dart';
import '../models/ui_studio_prefs.dart';
import 'm3e_shapes.dart';

// MiliConfig v4.0 Design System — Studio-grade matte surfaces, Material 3
// Expressive Bento tonal cards, Air Minimal mode, organic M3E icon shapes,
// and full-app ThemeExtension propagation across every screen.

const kHeroRadius = 28.0;
const kCardRadius = 24.0;
const kSmallCardRadius = 16.0;
const kDialogRadius = 28.0;
const kMenuRadius = 18.0;
const kInputRadius = 16.0;

RoundedSuperellipseBorder roundedShape(
  double radius, {
  BorderSide side = BorderSide.none,
}) => RoundedSuperellipseBorder(
  borderRadius: BorderRadius.circular(radius),
  side: side,
);

const kFieldGap = 16.0;
const kRangeDashGap = 12.0;

/// Full-app design tokens attached to root [ThemeData] so every screen,
/// subpage, card, icon badge, node grid, and floating dock adapts cohesively.
class MiliDesignTheme extends ThemeExtension<MiliDesignTheme> {
  final MiliUiStyle style;
  final M3eIconShape iconShape;
  final MiliDockStyle dockStyle;
  final MiliDockIndicator dockIndicator;
  final double cardRadius;
  final bool pureBlack;
  final bool highContrastCards;
  final int nodeColumns;
  final bool showSpeedUnderConnect;
  final bool showTimerUnderConnect;
  final bool pingColoredWave;
  final bool dockBlur;
  final double dockBlurStrength;
  final bool dockLabels;
  final bool haptics;
  final double uiScale;
  final double animationSpeed;
  final Color pageBg;
  final Color cardBg;
  final Color insetBg;
  final Color cardBorder;

  // Curated matte tonal accents for Expressive Bento tiles (zero neon).
  final Color toneIndigo;
  final Color toneTeal;
  final Color tonePlum;
  final Color toneSage;
  final Color toneTerracotta;
  final Color toneSlate;

  const MiliDesignTheme({
    required this.style,
    required this.iconShape,
    required this.dockStyle,
    required this.dockIndicator,
    required this.cardRadius,
    required this.pureBlack,
    required this.highContrastCards,
    required this.nodeColumns,
    required this.showSpeedUnderConnect,
    required this.showTimerUnderConnect,
    required this.pingColoredWave,
    required this.dockBlur,
    required this.dockBlurStrength,
    required this.dockLabels,
    required this.haptics,
    required this.uiScale,
    required this.animationSpeed,
    required this.pageBg,
    required this.cardBg,
    required this.insetBg,
    required this.cardBorder,
    required this.toneIndigo,
    required this.toneTeal,
    required this.tonePlum,
    required this.toneSage,
    required this.toneTerracotta,
    required this.toneSlate,
  });

  bool get isStudio => style == MiliUiStyle.studio;
  bool get isExpressive => style == MiliUiStyle.expressive;
  bool get isAir => style == MiliUiStyle.air;

  /// Scales animation durations cleanly by the user's animationSpeed setting.
  Duration scaledDuration(int ms) {
    final factor = 1.0 / animationSpeed.clamp(0.5, 1.6);
    return Duration(milliseconds: (ms * factor).round().clamp(60, 900));
  }

  /// Soft matte tonal card fill for Expressive Bento cards.
  Color tonalSurface(Color tone, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final boost = highContrastCards ? 0.04 : 0.0;
    return Color.alphaBlend(
      tone.withValues(alpha: (isDark ? (pureBlack ? 0.15 : 0.19) : 0.13) + boost),
      cardBg,
    );
  }

  /// Crisp border for a tonal Expressive Bento card.
  Color tonalBorder(Color tone, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final alpha = highContrastCards
        ? (isDark ? 0.38 : 0.34)
        : (isDark ? 0.24 : 0.22);
    return tone.withValues(alpha: alpha);
  }

  static MiliDesignTheme of(BuildContext context) {
    final ext = Theme.of(context).extension<MiliDesignTheme>();
    if (ext != null) return ext;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return MiliDesignTheme.from(
      brightness: theme.brightness,
      scheme: scheme,
      studio: UiStudioPrefs.defaults,
    );
  }

  factory MiliDesignTheme.from({
    required Brightness brightness,
    required ColorScheme scheme,
    required UiStudioPrefs studio,
  }) {
    final isDark = brightness == Brightness.dark;
    final pure = isDark && studio.pureBlack;
    final pageBg = pure ? Colors.black : scheme.surface;
    final hc = studio.highContrastCards;
    final cardBg = pure
        ? (hc ? const Color(0xFF12161E) : const Color(0xFF0E1117))
        : (isDark
              ? (studio.style == MiliUiStyle.air
                    ? const Color(0xFF161B24)
                    : (hc ? const Color(0xFF191F29) : scheme.surfaceContainer))
              : (studio.style == MiliUiStyle.air
                    ? const Color(0xFFFAFBFD)
                    : Colors.white));
    final insetBg = pure
        ? (hc ? const Color(0xFF1B212D) : const Color(0xFF161B23))
        : (isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLow);
    final cardBorder = pure
        ? (hc ? const Color(0xFF2E3748) : const Color(0xFF232935))
        : scheme.outlineVariant.withValues(
            alpha: hc
                ? (isDark ? 0.90 : 0.95)
                : (studio.style == MiliUiStyle.air
                      ? (isDark ? 0.48 : 0.65)
                      : (isDark ? 0.72 : 0.85)),
          );

    return MiliDesignTheme(
      style: studio.style,
      iconShape: studio.iconShape,
      dockStyle: studio.dockStyle,
      dockIndicator: studio.dockIndicator,
      cardRadius: studio.cornerRadius,
      pureBlack: pure,
      highContrastCards: hc,
      nodeColumns: studio.effectiveNodeColumns,
      showSpeedUnderConnect: studio.showSpeedUnderConnect,
      showTimerUnderConnect: studio.showTimerUnderConnect,
      pingColoredWave: studio.pingColoredWave,
      dockBlur: studio.dockBlur,
      dockBlurStrength: studio.dockBlurStrength,
      dockLabels: studio.dockLabels,
      haptics: studio.haptics,
      uiScale: studio.uiScale,
      animationSpeed: studio.animationSpeed,
      pageBg: pageBg,
      cardBg: cardBg,
      insetBg: insetBg,
      cardBorder: cardBorder,
      toneIndigo: isDark ? const Color(0xFF7B9DFF) : const Color(0xFF4262C5),
      toneTeal: isDark ? const Color(0xFF56C9B8) : const Color(0xFF1A8A7B),
      tonePlum: isDark ? const Color(0xFFC290F0) : const Color(0xFF7D4AB8),
      toneSage: isDark ? const Color(0xFF7BC48B) : const Color(0xFF2E8547),
      toneTerracotta: isDark ? const Color(0xFFE69978) : const Color(0xFFC45B32),
      toneSlate: isDark ? const Color(0xFF8EA1B8) : const Color(0xFF4E6075),
    );
  }

  @override
  MiliDesignTheme copyWith({
    MiliUiStyle? style,
    M3eIconShape? iconShape,
    MiliDockStyle? dockStyle,
    MiliDockIndicator? dockIndicator,
    double? cardRadius,
    bool? pureBlack,
    bool? highContrastCards,
    int? nodeColumns,
    bool? showSpeedUnderConnect,
    bool? showTimerUnderConnect,
    bool? pingColoredWave,
    bool? dockBlur,
    double? dockBlurStrength,
    bool? dockLabels,
    bool? haptics,
    double? uiScale,
    double? animationSpeed,
    Color? pageBg,
    Color? cardBg,
    Color? insetBg,
    Color? cardBorder,
    Color? toneIndigo,
    Color? toneTeal,
    Color? tonePlum,
    Color? toneSage,
    Color? toneTerracotta,
    Color? toneSlate,
  }) => MiliDesignTheme(
    style: style ?? this.style,
    iconShape: iconShape ?? this.iconShape,
    dockStyle: dockStyle ?? this.dockStyle,
    dockIndicator: dockIndicator ?? this.dockIndicator,
    cardRadius: cardRadius ?? this.cardRadius,
    pureBlack: pureBlack ?? this.pureBlack,
    highContrastCards: highContrastCards ?? this.highContrastCards,
    nodeColumns: nodeColumns ?? this.nodeColumns,
    showSpeedUnderConnect: showSpeedUnderConnect ?? this.showSpeedUnderConnect,
    showTimerUnderConnect: showTimerUnderConnect ?? this.showTimerUnderConnect,
    pingColoredWave: pingColoredWave ?? this.pingColoredWave,
    dockBlur: dockBlur ?? this.dockBlur,
    dockBlurStrength: dockBlurStrength ?? this.dockBlurStrength,
    dockLabels: dockLabels ?? this.dockLabels,
    haptics: haptics ?? this.haptics,
    uiScale: uiScale ?? this.uiScale,
    animationSpeed: animationSpeed ?? this.animationSpeed,
    pageBg: pageBg ?? this.pageBg,
    cardBg: cardBg ?? this.cardBg,
    insetBg: insetBg ?? this.insetBg,
    cardBorder: cardBorder ?? this.cardBorder,
    toneIndigo: toneIndigo ?? this.toneIndigo,
    toneTeal: toneTeal ?? this.toneTeal,
    tonePlum: tonePlum ?? this.tonePlum,
    toneSage: toneSage ?? this.toneSage,
    toneTerracotta: toneTerracotta ?? this.toneTerracotta,
    toneSlate: toneSlate ?? this.toneSlate,
  );

  @override
  MiliDesignTheme lerp(covariant ThemeExtension<MiliDesignTheme>? other, double t) {
    if (other is! MiliDesignTheme) return this;
    return MiliDesignTheme(
      style: t < 0.5 ? style : other.style,
      iconShape: t < 0.5 ? iconShape : other.iconShape,
      dockStyle: t < 0.5 ? dockStyle : other.dockStyle,
      dockIndicator: t < 0.5 ? dockIndicator : other.dockIndicator,
      cardRadius: lerpDouble(cardRadius, other.cardRadius, t) ?? cardRadius,
      pureBlack: t < 0.5 ? pureBlack : other.pureBlack,
      highContrastCards:
          t < 0.5 ? highContrastCards : other.highContrastCards,
      nodeColumns: t < 0.5 ? nodeColumns : other.nodeColumns,
      showSpeedUnderConnect:
          t < 0.5 ? showSpeedUnderConnect : other.showSpeedUnderConnect,
      showTimerUnderConnect:
          t < 0.5 ? showTimerUnderConnect : other.showTimerUnderConnect,
      pingColoredWave: t < 0.5 ? pingColoredWave : other.pingColoredWave,
      dockBlur: t < 0.5 ? dockBlur : other.dockBlur,
      dockBlurStrength:
          lerpDouble(dockBlurStrength, other.dockBlurStrength, t) ??
          dockBlurStrength,
      dockLabels: t < 0.5 ? dockLabels : other.dockLabels,
      haptics: t < 0.5 ? haptics : other.haptics,
      uiScale: lerpDouble(uiScale, other.uiScale, t) ?? uiScale,
      animationSpeed:
          lerpDouble(animationSpeed, other.animationSpeed, t) ?? animationSpeed,
      pageBg: Color.lerp(pageBg, other.pageBg, t) ?? pageBg,
      cardBg: Color.lerp(cardBg, other.cardBg, t) ?? cardBg,
      insetBg: Color.lerp(insetBg, other.insetBg, t) ?? insetBg,
      cardBorder: Color.lerp(cardBorder, other.cardBorder, t) ?? cardBorder,
      toneIndigo: Color.lerp(toneIndigo, other.toneIndigo, t) ?? toneIndigo,
      toneTeal: Color.lerp(toneTeal, other.toneTeal, t) ?? toneTeal,
      tonePlum: Color.lerp(tonePlum, other.tonePlum, t) ?? tonePlum,
      toneSage: Color.lerp(toneSage, other.toneSage, t) ?? toneSage,
      toneTerracotta:
          Color.lerp(toneTerracotta, other.toneTerracotta, t) ?? toneTerracotta,
      toneSlate: Color.lerp(toneSlate, other.toneSlate, t) ?? toneSlate,
    );
  }
}

/// Used when the app-wide motion switch is off.
class _NoPageTransitionsBuilder extends PageTransitionsBuilder {
  const _NoPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

/// Smooth RTL-aware horizontal parallax slide + fade page transition.
class _ExpressiveSlidePageTransitionsBuilder extends PageTransitionsBuilder {
  const _ExpressiveSlidePageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final enterBegin = Offset(isRtl ? -0.14 : 0.14, 0);
    final exitEnd = Offset(isRtl ? 0.08 : -0.08, 0);

    final primaryCurve = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final secondaryCurve = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    return SlideTransition(
      position: Tween<Offset>(begin: Offset.zero, end: exitEnd)
          .animate(secondaryCurve),
      child: FadeTransition(
        opacity: Tween<double>(begin: 0.0, end: 1.0).animate(
          CurvedAnimation(
            parent: animation,
            curve: const Interval(0.0, 0.72, curve: Curves.easeOut),
          ),
        ),
        child: SlideTransition(
          position: Tween<Offset>(begin: enterBegin, end: Offset.zero)
              .animate(primaryCurve),
          child: child,
        ),
      ),
    );
  }
}

PageTransitionsTheme _pageTransitionsFor(String style, bool motionEnabled) {
  final builder = !motionEnabled
      ? const _NoPageTransitionsBuilder()
      : switch (style) {
          'zoom' => const ZoomPageTransitionsBuilder(),
          'slide' => const CupertinoPageTransitionsBuilder(),
          _ => const _ExpressiveSlidePageTransitionsBuilder(),
        };
  return PageTransitionsTheme(
    builders: {for (final platform in TargetPlatform.values) platform: builder},
  );
}

ThemeData buildTheme(
  Brightness brightness,
  ThemeColor color, {
  String fontFamily = 'OpenSans',
  String pageTransition = 'fade',
  bool motionEnabled = true,
  UiStudioPrefs studio = UiStudioPrefs.defaults,
}) {
  final isDark = brightness == Brightness.dark;
  final pureBlack = isDark && studio.pureBlack;
  final baseScheme = ColorScheme.fromSeed(
    seedColor: color.seed,
    brightness: brightness,
  );

  final neutralDark = pureBlack
      ? Colors.black
      : Color.alphaBlend(
          color.seed.withValues(alpha: studio.style == MiliUiStyle.air ? 0.012 : 0.025),
          const Color(0xFF101318),
        );
  final darkCardBase = pureBlack
      ? const Color(0xFF0E1117)
      : (studio.style == MiliUiStyle.air
            ? const Color(0xFF161A22)
            : color.darkCard);
  final darkSurfaceLow = pureBlack
      ? const Color(0xFF090B10)
      : color.darkSurface;

  final scheme = isDark
      ? baseScheme.copyWith(
          primary: color.seed,
          onPrimary: const Color(0xFF0A1016),
          primaryContainer: Color.alphaBlend(
            color.seed.withValues(alpha: 0.20),
            darkCardBase,
          ),
          onPrimaryContainer: const Color(0xFFF3F6FB),
          secondary: color.accent,
          onSecondary: const Color(0xFF0A1016),
          secondaryContainer: Color.alphaBlend(
            color.accent.withValues(alpha: 0.15),
            darkCardBase,
          ),
          onSecondaryContainer: const Color(0xFFE7ECF4),
          tertiary: Color.alphaBlend(
            color.accent.withValues(alpha: 0.58),
            color.seed.withValues(alpha: 0.42),
          ),
          surface: neutralDark,
          surfaceContainerLowest: pureBlack
              ? Colors.black
              : Color.alphaBlend(
                  Colors.black.withValues(alpha: 0.22),
                  neutralDark,
                ),
          surfaceContainerLow: darkSurfaceLow,
          surfaceContainer: darkCardBase,
          surfaceContainerHigh: pureBlack
              ? const Color(0xFF161B23)
              : Color.alphaBlend(
                  color.seed.withValues(alpha: 0.04),
                  const Color(0xFF232934),
                ),
          surfaceContainerHighest: pureBlack
              ? const Color(0xFF1E242E)
              : Color.alphaBlend(
                  color.seed.withValues(alpha: 0.05),
                  const Color(0xFF2B323F),
                ),
          onSurface: const Color(0xFFF3F5F9),
          onSurfaceVariant: const Color(0xFFA7B1BF),
          outline: pureBlack ? const Color(0xFF333B49) : const Color(0xFF414A58),
          outlineVariant:
              pureBlack ? const Color(0xFF222833) : const Color(0xFF2A313D),
        )
      : baseScheme.copyWith(
          primary: color.seed,
          onPrimary: Colors.white,
          secondary: color.accent,
          tertiary: Color.alphaBlend(
            color.seed.withValues(alpha: 0.55),
            color.accent.withValues(alpha: 0.45),
          ),
          surface: studio.style == MiliUiStyle.air
              ? const Color(0xFFF7F8FA)
              : const Color(0xFFF4F6FA),
          surfaceContainerLowest: Colors.white,
          surfaceContainerLow: const Color(0xFFEFF2F7),
          surfaceContainer: Colors.white,
          surfaceContainerHigh: Color.alphaBlend(
            color.seed.withValues(alpha: 0.03),
            const Color(0xFFE9EEF5),
          ),
          surfaceContainerHighest: Color.alphaBlend(
            color.seed.withValues(alpha: 0.04),
            const Color(0xFFDFE6F0),
          ),
          onSurface: const Color(0xFF141820),
          onSurfaceVariant: const Color(0xFF5B6676),
          outline: const Color(0xFFC4CDDA),
          outlineVariant: const Color(0xFFE0E6EF),
        );

  final design = MiliDesignTheme.from(
    brightness: brightness,
    scheme: scheme,
    studio: studio,
  );
  final radius = studio.cornerRadius;

  final inputDecoration = InputDecorationTheme(
    filled: true,
    fillColor: isDark
        ? (pureBlack ? const Color(0xFF13171F) : const Color(0xFF222732))
        : const Color(0xFFEDF1F7),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(kInputRadius),
      borderSide: BorderSide(color: scheme.outlineVariant),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(kInputRadius),
      borderSide: BorderSide(color: scheme.outlineVariant),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(kInputRadius),
      borderSide: BorderSide(color: scheme.primary, width: 1.5),
    ),
  );

  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    fontFamily: fontFamily == 'system' ? null : fontFamily,
    scaffoldBackgroundColor: design.pageBg,
    pageTransitionsTheme: _pageTransitionsFor(pageTransition, motionEnabled),
    extensions: [design],
    appBarTheme: AppBarTheme(
      backgroundColor: design.pageBg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: 60,
      centerTitle: false,
      foregroundColor: scheme.onSurface,
      titleTextStyle: TextStyle(
        color: scheme.onSurface,
        fontSize: 19,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.25,
        fontFamily: fontFamily == 'system' ? null : fontFamily,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? scheme.onPrimary
            : scheme.onSurfaceVariant,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? scheme.primary
            : scheme.surfaceContainerHighest,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? scheme.primary
            : scheme.outlineVariant,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(roundedShape(14)),
        side: WidgetStatePropertyAll(
          BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.8)),
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
        ),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primaryContainer,
      foregroundColor: scheme.onPrimaryContainer,
      elevation: 0,
      shape: roundedShape(20),
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 20),
    ),
    cardTheme: CardThemeData(
      shape: roundedShape(
        radius,
        side: BorderSide(color: design.cardBorder, width: 0.9),
      ),
      color: design.cardBg,
      elevation: 0,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: design.cardBg,
      shape: roundedShape(
        kDialogRadius,
        side: BorderSide(color: design.cardBorder, width: 1),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: design.cardBg,
      modalBackgroundColor: design.cardBg,
      surfaceTintColor: Colors.transparent,
      modalBarrierColor: Colors.black.withValues(alpha: 0.56),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: design.insetBg,
      shape: roundedShape(
        kMenuRadius,
        side: BorderSide(color: design.cardBorder, width: 0.9),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: roundedShape(kInputRadius),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
        minimumSize: const Size(44, 42),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: roundedShape(13),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: roundedShape(kInputRadius),
        side: BorderSide(color: scheme.outline),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: design.insetBg,
      selectedColor: scheme.primaryContainer,
      shape: roundedShape(12),
      side: BorderSide(color: design.cardBorder),
    ),
    inputDecorationTheme: inputDecoration,
    dropdownMenuTheme: DropdownMenuThemeData(
      inputDecorationTheme: inputDecoration,
    ),
    dividerTheme: DividerThemeData(
      color: design.cardBorder,
      thickness: 0.75,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: isDark ? const Color(0xFF222833) : const Color(0xFF1A1F29),
      contentTextStyle: const TextStyle(color: Color(0xFFF2F4F8)),
      shape: roundedShape(14),
    ),
  );
}
