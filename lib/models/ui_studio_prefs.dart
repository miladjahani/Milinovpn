import 'dart:convert';

import '../ui/m3e_shapes.dart';

/// Full-app architectural visual themes — applied cohesively across Dashboard,
/// Nodes, Scanner, Settings, every subpage, dialogs, and the floating dock.
enum MiliUiStyle {
  /// Mili Studio: matte architectural surfaces, 2D staggered bento dashboard,
  /// crisp grouped settings & floating dock (FlClash + Bettbox).
  studio('میلی استودیو', 'Mili Studio', 'مات، دقیق و ماژولار'),

  /// Expressive Bento: rich tonal color-coded cards across Dashboard & Settings,
  /// organic M3E icon badges, contextual watermarks & slide-to-connect bar.
  expressive('بنتو اکسپرسیو', 'Expressive Bento', 'کارت‌های رنگی و اشکال M3E'),

  /// Air Minimal: calm monochrome/pastel matte surfaces with generous whitespace.
  air('ایر مینیمال', 'Air Minimal', 'مینیمال، آرام و یکدست');

  final String labelFa;
  final String labelEn;
  final String descFa;
  const MiliUiStyle(this.labelFa, this.labelEn, this.descFa);
}

/// Bottom navigation dock architectural style.
enum MiliDockStyle {
  /// FlClash-inspired crisp floating bar with snappy sliding indicator.
  flclash('فلاش کلش', 'FlClash'),

  /// Rounded floating capsule pill bar.
  capsule('کپسول شناور', 'Capsule'),

  /// Full-width minimal edge-to-edge dock.
  minimal('مینیمال تخت', 'Minimal');

  final String labelFa;
  final String labelEn;
  const MiliDockStyle(this.labelFa, this.labelEn);
}

/// Active tab indicator geometry inside the bottom dock.
enum MiliDockIndicator {
  pill('کپسولی', 'Pill'),
  squircle('مربع نرم', 'Squircle'),
  dot('نقطه زیرین', 'Dot'),
  underline('خط زیرین', 'Underline');

  final String labelFa;
  final String labelEn;
  const MiliDockIndicator(this.labelFa, this.labelEn);
}

/// Complete persisted UI design preferences applied across the entire app.
class UiStudioPrefs {
  final MiliUiStyle style;
  final M3eIconShape iconShape;
  final MiliDockStyle dockStyle;
  final MiliDockIndicator dockIndicator;
  final bool pureBlack;
  final bool highContrastCards;
  final double cornerRadius;
  final double uiScale;
  final double animationSpeed;
  final bool multiColumnNodes;
  final int nodeColumns;
  final bool showSpeedUnderConnect;
  final bool showTimerUnderConnect;
  final bool pingColoredWave;
  final bool dockBlur;
  final double dockBlurStrength;
  final bool dockLabels;
  final bool haptics;

  const UiStudioPrefs({
    this.style = MiliUiStyle.expressive,
    this.iconShape = M3eIconShape.squircle,
    this.dockStyle = MiliDockStyle.flclash,
    this.dockIndicator = MiliDockIndicator.pill,
    this.pureBlack = true,
    this.highContrastCards = true,
    this.cornerRadius = 26.0,
    this.uiScale = 0.90,
    this.animationSpeed = 1.0,
    this.multiColumnNodes = true,
    this.nodeColumns = 2,
    this.showSpeedUnderConnect = true,
    this.showTimerUnderConnect = true,
    this.pingColoredWave = true,
    this.dockBlur = false,
    this.dockBlurStrength = 0.45,
    this.dockLabels = true,
    this.haptics = true,
  });

  static const defaults = UiStudioPrefs();

  /// Effective number of columns in compact node grids (1, 2, or 3).
  int get effectiveNodeColumns =>
      multiColumnNodes ? nodeColumns.clamp(2, 3) : 1;

  UiStudioPrefs copyWith({
    MiliUiStyle? style,
    M3eIconShape? iconShape,
    MiliDockStyle? dockStyle,
    MiliDockIndicator? dockIndicator,
    bool? pureBlack,
    bool? highContrastCards,
    double? cornerRadius,
    double? uiScale,
    double? animationSpeed,
    bool? multiColumnNodes,
    int? nodeColumns,
    bool? showSpeedUnderConnect,
    bool? showTimerUnderConnect,
    bool? pingColoredWave,
    bool? dockBlur,
    double? dockBlurStrength,
    bool? dockLabels,
    bool? haptics,
  }) => UiStudioPrefs(
    style: style ?? this.style,
    iconShape: iconShape ?? this.iconShape,
    dockStyle: dockStyle ?? this.dockStyle,
    dockIndicator: dockIndicator ?? this.dockIndicator,
    pureBlack: pureBlack ?? this.pureBlack,
    highContrastCards: highContrastCards ?? this.highContrastCards,
    cornerRadius: (cornerRadius ?? this.cornerRadius).clamp(14.0, 30.0),
    uiScale: (uiScale ?? this.uiScale).clamp(0.85, 1.15),
    animationSpeed: (animationSpeed ?? this.animationSpeed).clamp(0.5, 1.6),
    multiColumnNodes: multiColumnNodes ?? this.multiColumnNodes,
    nodeColumns: (nodeColumns ?? this.nodeColumns).clamp(2, 3),
    showSpeedUnderConnect:
        showSpeedUnderConnect ?? this.showSpeedUnderConnect,
    showTimerUnderConnect:
        showTimerUnderConnect ?? this.showTimerUnderConnect,
    pingColoredWave: pingColoredWave ?? this.pingColoredWave,
    dockBlur: dockBlur ?? this.dockBlur,
    dockBlurStrength: (dockBlurStrength ?? this.dockBlurStrength).clamp(0.1, 1.0),
    dockLabels: dockLabels ?? this.dockLabels,
    haptics: haptics ?? this.haptics,
  );

  Map<String, dynamic> toJson() => {
    'style': style.name,
    'iconShape': iconShape.name,
    'dockStyle': dockStyle.name,
    'dockIndicator': dockIndicator.name,
    'pureBlack': pureBlack,
    'highContrastCards': highContrastCards,
    'cornerRadius': cornerRadius,
    'uiScale': uiScale,
    'animationSpeed': animationSpeed,
    'multiColumnNodes': multiColumnNodes,
    'nodeColumns': nodeColumns,
    'showSpeedUnderConnect': showSpeedUnderConnect,
    'showTimerUnderConnect': showTimerUnderConnect,
    'pingColoredWave': pingColoredWave,
    'dockBlur': dockBlur,
    'dockBlurStrength': dockBlurStrength,
    'dockLabels': dockLabels,
    'haptics': haptics,
  };

  String encode() => jsonEncode(toJson());

  static MiliUiStyle _parseStyle(String? raw) {
    if (raw == 'miligrid') return MiliUiStyle.expressive;
    if (raw == 'obsidian') return MiliUiStyle.air;
    if (raw == 'classic') return MiliUiStyle.studio;
    for (final v in MiliUiStyle.values) {
      if (v.name == raw) return v;
    }
    return MiliUiStyle.expressive;
  }

  static M3eIconShape _parseShape(String? raw) {
    for (final v in M3eIconShape.values) {
      if (v.name == raw) return v;
    }
    return M3eIconShape.squircle;
  }

  static MiliDockStyle _parseDockStyle(String? raw) {
    for (final v in MiliDockStyle.values) {
      if (v.name == raw) return v;
    }
    return MiliDockStyle.flclash;
  }

  static MiliDockIndicator _parseDockIndicator(String? raw) {
    for (final v in MiliDockIndicator.values) {
      if (v.name == raw) return v;
    }
    return MiliDockIndicator.pill;
  }

  static UiStudioPrefs decode(String? raw) {
    if (raw == null || raw.isEmpty) return defaults;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return defaults;
      final j = Map<String, dynamic>.from(decoded);
      return UiStudioPrefs(
        style: _parseStyle(j['style']?.toString()),
        iconShape: _parseShape(j['iconShape']?.toString()),
        dockStyle: _parseDockStyle(j['dockStyle']?.toString()),
        dockIndicator: _parseDockIndicator(j['dockIndicator']?.toString()),
        pureBlack: j['pureBlack'] as bool? ?? true,
        highContrastCards: j['highContrastCards'] as bool? ?? true,
        cornerRadius:
            ((j['cornerRadius'] as num?)?.toDouble() ?? 26.0).clamp(14.0, 30.0),
        uiScale: ((j['uiScale'] as num?)?.toDouble() ?? 0.90).clamp(0.85, 1.15),
        animationSpeed:
            ((j['animationSpeed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 1.6),
        multiColumnNodes: j['multiColumnNodes'] as bool? ?? true,
        nodeColumns: ((j['nodeColumns'] as num?)?.toInt() ?? 2).clamp(2, 3),
        showSpeedUnderConnect: j['showSpeedUnderConnect'] as bool? ?? true,
        showTimerUnderConnect: j['showTimerUnderConnect'] as bool? ?? true,
        pingColoredWave: j['pingColoredWave'] as bool? ?? true,
        dockBlur: j['dockBlur'] as bool? ?? false,
        dockBlurStrength:
            ((j['dockBlurStrength'] as num?)?.toDouble() ?? 0.45).clamp(0.1, 1.0),
        dockLabels: j['dockLabels'] as bool? ?? true,
        haptics: j['haptics'] as bool? ?? true,
      );
    } catch (_) {
      return defaults;
    }
  }
}
