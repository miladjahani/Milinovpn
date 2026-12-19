import 'dart:convert';
import 'package:flutter/material.dart';

/// MiliConfig UI visual themes (rebranded & localized).
enum MiliUiStyle {
  /// Classic MiliConfig Bento dashboard.
  classic,

  /// Obsidian: cinematic dark studio UI with dot-matrix hero, split-flap exit board & custom motion.
  obsidian,

  /// MiliGrid: crisp symmetric modular grid UI with numbered tiles, live wave & playful spring touch.
  miligrid,
}

enum ObsidianAccent {
  lime(Color(0xFFC7F24E), 'لیمویی', 'Lime'),
  chalk(Color(0xFFF2F4F8), 'گچی', 'Chalk'),
  ice(Color(0xFF5CE1FF), 'یخی', 'Ice'),
  ember(Color(0xFFFF7A45), 'آتشین', 'Ember'),
  rose(Color(0xFFFF5C8A), 'رز', 'Rose'),
  violet(Color(0xFFA78BFA), 'بنفش', 'Violet'),
  mint(Color(0xFF34D399), 'نعنایی', 'Mint'),
  gold(Color(0xFFFBBF24), 'طلایی', 'Gold');

  final Color color;
  final String labelFa;
  final String labelEn;
  const ObsidianAccent(this.color, this.labelFa, this.labelEn);
}

enum ObsidianGround {
  pureBlack(Color(0xFF050709), Color(0xFF0E1318), Color(0xFF151C23), 'مشکی خالص', 'Pure Black'),
  carbon(Color(0xFF0C0F14), Color(0xFF151A22), Color(0xFF1D2430), 'کربنی', 'Carbon'),
  ink(Color(0xFF080C18), Color(0xFF11182C), Color(0xFF19233D), 'جوهری', 'Ink');

  final Color bg;
  final Color card;
  final Color cardElevated;
  final String labelFa;
  final String labelEn;
  const ObsidianGround(
    this.bg,
    this.card,
    this.cardElevated,
    this.labelFa,
    this.labelEn,
  );
}

enum ObsidianHero {
  dotFlag('پرچم نقطه‌ای', 'Dot Flag'),
  globe('کره زمین', 'Globe'),
  tunnel('تونل', 'Tunnel'),
  aura('درخشش', 'Aura'),
  minimal('ساده', 'Minimal');

  final String labelFa;
  final String labelEn;
  const ObsidianHero(this.labelFa, this.labelEn);
}

enum ObsidianBoard {
  splitFlap('ورق‌خور', 'Split-Flap'),
  clean('ساده', 'Clean');

  final String labelFa;
  final String labelEn;
  const ObsidianBoard(this.labelFa, this.labelEn);
}

enum ObsidianConnectStyle {
  pill('قرصی', 'Pill'),
  ring('حلقه', 'Ring'),
  slide('کشویی', 'Slide');

  final String labelFa;
  final String labelEn;
  const ObsidianConnectStyle(this.labelFa, this.labelEn);
}

enum ObsidianDensity {
  compact('فشرده', 'Compact'),
  normal('عادی', 'Normal'),
  roomy('جادار', 'Roomy');

  final String labelFa;
  final String labelEn;
  const ObsidianDensity(this.labelFa, this.labelEn);
}

enum ObsidianBlock {
  board('تابلوی خروج', 'Exit Board'),
  speed('سرعت زنده', 'Live Speed'),
  quick('اتصال سریع و نودها', 'Quick Connect'),
  plan('سهمیه و هسته', 'Quota & Core');

  final String labelFa;
  final String labelEn;
  const ObsidianBlock(this.labelFa, this.labelEn);
}

enum MiliGridCorners {
  leaf('برگی', 'Leaf'),
  round('گرد', 'Round'),
  soft('نرم', 'Soft');

  final String labelFa;
  final String labelEn;
  const MiliGridCorners(this.labelFa, this.labelEn);
}

enum MiliGridConnectStyle {
  slide('کشویی', 'Slide'),
  button('دکمه', 'Button'),
  rail('ریل', 'Rail');

  final String labelFa;
  final String labelEn;
  const MiliGridConnectStyle(this.labelFa, this.labelEn);
}

/// Complete persisted UI customization preferences for MiliConfig Studio.
class UiStudioPrefs {
  final MiliUiStyle style;
  final ObsidianAccent accent;
  final ObsidianGround ground;
  final double cornerRadius;
  final bool glow;
  final double glowStrength;
  final bool flagGlow;
  final ObsidianHero hero;
  final bool stars;
  final bool arrivalFlash;
  final ObsidianBoard board;
  final ObsidianConnectStyle connectStyle;
  final double motionSpeed;
  final bool springPress;
  final bool tilt3d;
  final bool rollingNumbers;
  final bool dockBlur;
  final double dockBlurStrength;
  final bool dockLabels;
  final bool dockAutoHide;
  final bool statusPill;
  final List<ObsidianBlock> blocks;
  final Set<ObsidianBlock> hiddenBlocks;
  final bool rowFlag;
  final bool rowSignal;
  final bool rowPing;
  final bool rowProtocol;
  final ObsidianDensity density;
  final bool tabularNumbers;
  final bool haptics;
  final MiliGridCorners gridCorners;
  final MiliGridConnectStyle gridConnectStyle;
  final bool gridWave;
  final bool gridIndexes;
  final bool gridPlayfulTouch;

  const UiStudioPrefs({
    this.style = MiliUiStyle.classic,
    this.accent = ObsidianAccent.lime,
    this.ground = ObsidianGround.pureBlack,
    this.cornerRadius = 24.0,
    this.glow = true,
    this.glowStrength = 0.6,
    this.flagGlow = true,
    this.hero = ObsidianHero.dotFlag,
    this.stars = true,
    this.arrivalFlash = true,
    this.board = ObsidianBoard.splitFlap,
    this.connectStyle = ObsidianConnectStyle.pill,
    this.motionSpeed = 1.0,
    this.springPress = true,
    this.tilt3d = true,
    this.rollingNumbers = true,
    this.dockBlur = true,
    this.dockBlurStrength = 0.55,
    this.dockLabels = true,
    this.dockAutoHide = false,
    this.statusPill = true,
    this.blocks = ObsidianBlock.values,
    this.hiddenBlocks = const {},
    this.rowFlag = true,
    this.rowSignal = true,
    this.rowPing = true,
    this.rowProtocol = true,
    this.density = ObsidianDensity.normal,
    this.tabularNumbers = true,
    this.haptics = true,
    this.gridCorners = MiliGridCorners.leaf,
    this.gridConnectStyle = MiliGridConnectStyle.slide,
    this.gridWave = true,
    this.gridIndexes = true,
    this.gridPlayfulTouch = true,
  });

  static const defaults = UiStudioPrefs();

  List<ObsidianBlock> get orderedBlocks {
    final seen = <ObsidianBlock>{};
    final out = <ObsidianBlock>[];
    for (final b in blocks) {
      if (seen.add(b)) out.add(b);
    }
    for (final b in ObsidianBlock.values) {
      if (seen.add(b)) out.add(b);
    }
    return out;
  }

  List<ObsidianBlock> get visibleBlocks => [
    for (final b in orderedBlocks)
      if (!hiddenBlocks.contains(b)) b,
  ];

  Duration scaledDuration(int baseMs) {
    final ms = (baseMs / motionSpeed.clamp(0.5, 2.0)).round();
    return Duration(milliseconds: ms.clamp(40, 2000));
  }

  UiStudioPrefs copyWith({
    MiliUiStyle? style,
    ObsidianAccent? accent,
    ObsidianGround? ground,
    double? cornerRadius,
    bool? glow,
    double? glowStrength,
    bool? flagGlow,
    ObsidianHero? hero,
    bool? stars,
    bool? arrivalFlash,
    ObsidianBoard? board,
    ObsidianConnectStyle? connectStyle,
    double? motionSpeed,
    bool? springPress,
    bool? tilt3d,
    bool? rollingNumbers,
    bool? dockBlur,
    double? dockBlurStrength,
    bool? dockLabels,
    bool? dockAutoHide,
    bool? statusPill,
    List<ObsidianBlock>? blocks,
    Set<ObsidianBlock>? hiddenBlocks,
    bool? rowFlag,
    bool? rowSignal,
    bool? rowPing,
    bool? rowProtocol,
    ObsidianDensity? density,
    bool? tabularNumbers,
    bool? haptics,
    MiliGridCorners? gridCorners,
    MiliGridConnectStyle? gridConnectStyle,
    bool? gridWave,
    bool? gridIndexes,
    bool? gridPlayfulTouch,
  }) => UiStudioPrefs(
    style: style ?? this.style,
    accent: accent ?? this.accent,
    ground: ground ?? this.ground,
    cornerRadius: (cornerRadius ?? this.cornerRadius).clamp(6.0, 36.0),
    glow: glow ?? this.glow,
    glowStrength: (glowStrength ?? this.glowStrength).clamp(0.0, 1.0),
    flagGlow: flagGlow ?? this.flagGlow,
    hero: hero ?? this.hero,
    stars: stars ?? this.stars,
    arrivalFlash: arrivalFlash ?? this.arrivalFlash,
    board: board ?? this.board,
    connectStyle: connectStyle ?? this.connectStyle,
    motionSpeed: (motionSpeed ?? this.motionSpeed).clamp(0.5, 2.0),
    springPress: springPress ?? this.springPress,
    tilt3d: tilt3d ?? this.tilt3d,
    rollingNumbers: rollingNumbers ?? this.rollingNumbers,
    dockBlur: dockBlur ?? this.dockBlur,
    dockBlurStrength: (dockBlurStrength ?? this.dockBlurStrength).clamp(0.0, 1.0),
    dockLabels: dockLabels ?? this.dockLabels,
    dockAutoHide: dockAutoHide ?? this.dockAutoHide,
    statusPill: statusPill ?? this.statusPill,
    blocks: blocks ?? this.blocks,
    hiddenBlocks: hiddenBlocks ?? this.hiddenBlocks,
    rowFlag: rowFlag ?? this.rowFlag,
    rowSignal: rowSignal ?? this.rowSignal,
    rowPing: rowPing ?? this.rowPing,
    rowProtocol: rowProtocol ?? this.rowProtocol,
    density: density ?? this.density,
    tabularNumbers: tabularNumbers ?? this.tabularNumbers,
    haptics: haptics ?? this.haptics,
    gridCorners: gridCorners ?? this.gridCorners,
    gridConnectStyle: gridConnectStyle ?? this.gridConnectStyle,
    gridWave: gridWave ?? this.gridWave,
    gridIndexes: gridIndexes ?? this.gridIndexes,
    gridPlayfulTouch: gridPlayfulTouch ?? this.gridPlayfulTouch,
  );

  Map<String, dynamic> toJson() => {
    'style': style.name,
    'accent': accent.name,
    'ground': ground.name,
    'cornerRadius': cornerRadius,
    'glow': glow,
    'glowStrength': glowStrength,
    'flagGlow': flagGlow,
    'hero': hero.name,
    'stars': stars,
    'arrivalFlash': arrivalFlash,
    'board': board.name,
    'connectStyle': connectStyle.name,
    'motionSpeed': motionSpeed,
    'springPress': springPress,
    'tilt3d': tilt3d,
    'rollingNumbers': rollingNumbers,
    'dockBlur': dockBlur,
    'dockBlurStrength': dockBlurStrength,
    'dockLabels': dockLabels,
    'dockAutoHide': dockAutoHide,
    'statusPill': statusPill,
    'blocks': [for (final b in orderedBlocks) b.name],
    'hiddenBlocks': [for (final b in hiddenBlocks) b.name],
    'rowFlag': rowFlag,
    'rowSignal': rowSignal,
    'rowPing': rowPing,
    'rowProtocol': rowProtocol,
    'density': density.name,
    'tabularNumbers': tabularNumbers,
    'haptics': haptics,
    'gridCorners': gridCorners.name,
    'gridConnectStyle': gridConnectStyle.name,
    'gridWave': gridWave,
    'gridIndexes': gridIndexes,
    'gridPlayfulTouch': gridPlayfulTouch,
  };

  String encode() => jsonEncode(toJson());

  static T _enumByName<T extends Enum>(List<T> values, Object? raw, T fallback) {
    final name = '$raw';
    for (final v in values) {
      if (v.name == name) return v;
    }
    return fallback;
  }

  static UiStudioPrefs decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return defaults;
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return defaults;
      final j = Map<String, dynamic>.from(map);
      final blocksRaw = (j['blocks'] as List? ?? const [])
          .map((e) => _enumByName(ObsidianBlock.values, e, ObsidianBlock.board))
          .toList();
      final hiddenRaw = (j['hiddenBlocks'] as List? ?? const [])
          .map((e) => _enumByName(ObsidianBlock.values, e, ObsidianBlock.plan))
          .toSet();
      return UiStudioPrefs(
        style: _enumByName(MiliUiStyle.values, j['style'], MiliUiStyle.classic),
        accent: _enumByName(ObsidianAccent.values, j['accent'], ObsidianAccent.lime),
        ground: _enumByName(ObsidianGround.values, j['ground'], ObsidianGround.pureBlack),
        cornerRadius: ((j['cornerRadius'] as num?)?.toDouble() ?? 24.0).clamp(6.0, 36.0),
        glow: j['glow'] != false,
        glowStrength: ((j['glowStrength'] as num?)?.toDouble() ?? 0.6).clamp(0.0, 1.0),
        flagGlow: j['flagGlow'] != false,
        hero: _enumByName(ObsidianHero.values, j['hero'], ObsidianHero.dotFlag),
        stars: j['stars'] != false,
        arrivalFlash: j['arrivalFlash'] != false,
        board: _enumByName(ObsidianBoard.values, j['board'], ObsidianBoard.splitFlap),
        connectStyle: _enumByName(
          ObsidianConnectStyle.values,
          j['connectStyle'],
          ObsidianConnectStyle.pill,
        ),
        motionSpeed: ((j['motionSpeed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0),
        springPress: j['springPress'] != false,
        tilt3d: j['tilt3d'] != false,
        rollingNumbers: j['rollingNumbers'] != false,
        dockBlur: j['dockBlur'] != false,
        dockBlurStrength: ((j['dockBlurStrength'] as num?)?.toDouble() ?? 0.55).clamp(0.0, 1.0),
        dockLabels: j['dockLabels'] != false,
        dockAutoHide: j['dockAutoHide'] == true,
        statusPill: j['statusPill'] != false,
        blocks: blocksRaw.isEmpty ? ObsidianBlock.values : blocksRaw,
        hiddenBlocks: hiddenRaw,
        rowFlag: j['rowFlag'] != false,
        rowSignal: j['rowSignal'] != false,
        rowPing: j['rowPing'] != false,
        rowProtocol: j['rowProtocol'] != false,
        density: _enumByName(ObsidianDensity.values, j['density'], ObsidianDensity.normal),
        tabularNumbers: j['tabularNumbers'] != false,
        haptics: j['haptics'] != false,
        gridCorners: _enumByName(MiliGridCorners.values, j['gridCorners'], MiliGridCorners.leaf),
        gridConnectStyle: _enumByName(
          MiliGridConnectStyle.values,
          j['gridConnectStyle'],
          MiliGridConnectStyle.slide,
        ),
        gridWave: j['gridWave'] != false,
        gridIndexes: j['gridIndexes'] != false,
        gridPlayfulTouch: j['gridPlayfulTouch'] != false,
      );
    } catch (_) {
      return defaults;
    }
  }
}
