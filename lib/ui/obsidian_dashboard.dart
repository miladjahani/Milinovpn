import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/settings.dart';
import '../models/ui_studio_prefs.dart';
import '../services/vpn_channel.dart';
import '../services/xray_config.dart';
import '../state/app_state.dart';
import 'config_view_page.dart';
import 'country_flag.dart';
import 'engine_page.dart';
import 'format.dart';
import 'interface_settings_page.dart';
import 'mihomo_routes_page.dart';
import 'mili_i18n.dart';

/// Flagship Obsidian (اوبسیدین) & MiliGrid (میلی‌گرید) dashboard views,
/// completely localized and engineered natively for MiliConfig.
///
/// Every card maintains fixed outer geometry while its internal contents
/// dynamically adapt/scale via LayoutBuilder + FittedBox.
class MiliStudioDashboard extends StatefulWidget {
  final VoidCallback onOpenScanner;
  final VoidCallback onOpenSettings;
  final VoidCallback onManageNodes;

  const MiliStudioDashboard({
    super.key,
    required this.onOpenScanner,
    required this.onOpenSettings,
    required this.onManageNodes,
  });

  @override
  State<MiliStudioDashboard> createState() => _MiliStudioDashboardState();
}

class _MiliStudioDashboardState extends State<MiliStudioDashboard>
    with TickerProviderStateMixin {
  late final AnimationController _sceneCtrl;
  Timer? _speedTimer;
  final List<double> _downHistory = List<double>.filled(24, 0, growable: true);
  final List<double> _upHistory = List<double>.filled(24, 0, growable: true);
  bool _wasConnected = false;
  double _flashOpacity = 0;

  @override
  void initState() {
    super.initState();
    _sceneCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();
    _speedTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!mounted) return;
      final state = AppScope.read(context);
      _downHistory.add(state.downSpeed.toDouble());
      _upHistory.add(state.upSpeed.toDouble());
      if (_downHistory.length > 24) _downHistory.removeAt(0);
      if (_upHistory.length > 24) _upHistory.removeAt(0);
      if (state.isConnected || state.downSpeed > 0 || state.upSpeed > 0) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _sceneCtrl.dispose();
    _speedTimer?.cancel();
    super.dispose();
  }

  void _triggerHaptic(UiStudioPrefs prefs) {
    if (prefs.haptics) HapticFeedback.lightImpact();
  }

  void _checkArrivalFlash(AppState state, UiStudioPrefs prefs) {
    if (state.isConnected && !_wasConnected && prefs.arrivalFlash) {
      _flashOpacity = 0.45;
      Future<void>.delayed(const Duration(milliseconds: 220), () {
        if (mounted) setState(() => _flashOpacity = 0);
      });
    }
    _wasConnected = state.isConnected;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final prefs = state.uiStudio.value;
    _checkArrivalFlash(state, prefs);

    if (prefs.style == MiliUiStyle.miligrid) {
      return _buildMiliGrid(context, state, prefs);
    }
    return _buildObsidian(context, state, prefs);
  }

  // ---------------------------------------------------------------------------
  // OBSIDIAN THEME (اوبسیدین)
  // ---------------------------------------------------------------------------
  Widget _buildObsidian(
    BuildContext context,
    AppState state,
    UiStudioPrefs prefs,
  ) {
    final accent = prefs.accent.color;
    final ground = prefs.ground;
    final radius = prefs.cornerRadius;
    final connected = state.isConnected;
    final connecting = state.status == VpnStatus.connecting;
    final exitInfo = state.myIps?.primary ?? state.directIpInfo;
    final countryCode = (exitInfo?.country ?? '').toUpperCase();
    final boardText = connected
        ? (exitInfo?.city?.isNotEmpty == true
              ? exitInfo!.city!.toUpperCase()
              : (countryCode.isNotEmpty ? countryCode : 'CONNECTED'))
        : (connecting ? 'CONNECTING' : 'OFFLINE');
    final engineLabel = state.isConcord
        ? 'CONCORD'
        : (state.isMihomo ? 'MIHOMO' : 'XRAY');
    final activeNode = _activeNodeLabel(state);
    final tabular = prefs.tabularNumbers
        ? const [FontFeature.tabularFigures()]
        : null;

    return Stack(
      children: [
        Container(
          color: ground.bg,
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  MediaQuery.paddingOf(context).top + 64,
                  16,
                  112,
                ),
                sliver: SliverList.list(
                  children: [
                    // Top status bar + Studio shortcut
                    Row(
                      children: [
                        if (prefs.statusPill)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: ground.card,
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: (connected ? accent : Colors.white24)
                                    .withValues(alpha: 0.4),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: connected
                                        ? accent
                                        : (connecting
                                              ? Colors.amberAccent
                                              : Colors.white38),
                                  ),
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  connected
                                      ? MiliLocale.t('متصل · $engineLabel', 'ONLINE · $engineLabel')
                                      : (connecting
                                            ? MiliLocale.t('در حال اتصال…', 'CONNECTING…')
                                            : MiliLocale.t('آفلاین · $engineLabel', 'OFFLINE · $engineLabel')),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: connected ? accent : Colors.white70,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const Spacer(),
                        IconButton.filledTonal(
                          tooltip: MiliLocale.t('استودیو ظاهر', 'Appearance Studio'),
                          style: IconButton.styleFrom(
                            backgroundColor: ground.card,
                            foregroundColor: accent,
                          ),
                          onPressed: () {
                            _triggerHaptic(prefs);
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const InterfaceSettingsPage(),
                              ),
                            );
                          },
                          icon: const Icon(Symbols.palette_rounded, size: 19),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Hero visual scene (Dot-Matrix Flag / Globe / Tunnel / Aura / Minimal)
                    if (prefs.hero != ObsidianHero.minimal)
                      Container(
                        height: 146,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: ground.card,
                          borderRadius: BorderRadius.circular(radius),
                          border: Border.all(
                            color: (connected ? accent : Colors.white12)
                                .withValues(alpha: connected ? 0.35 : 0.14),
                          ),
                          boxShadow: prefs.glow
                              ? [
                                  BoxShadow(
                                    color: accent.withValues(
                                      alpha:
                                          (connected ? 0.22 : 0.08) *
                                          prefs.glowStrength,
                                    ),
                                    blurRadius: 32,
                                    spreadRadius: 1,
                                  ),
                                ]
                              : null,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: RepaintBoundary(
                          child: AnimatedBuilder(
                            animation: _sceneCtrl,
                            builder: (_, __) => CustomPaint(
                              painter: _ObsidianHeroPainter(
                                hero: prefs.hero,
                                phase:
                                    _sceneCtrl.value *
                                    prefs.motionSpeed.clamp(0.5, 2.0),
                                accent: accent,
                                connected: connected,
                                stars: prefs.stars,
                                countryCode: countryCode,
                                flagGlow: prefs.flagGlow,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (prefs.hero != ObsidianHero.minimal)
                      const SizedBox(height: 12),

                    // Connect Control (Pill / Ring / Slide)
                    _ObsidianConnectControl(
                      prefs: prefs,
                      connected: connected,
                      connecting: connecting,
                      accent: accent,
                      ground: ground,
                      onToggle: () {
                        _triggerHaptic(prefs);
                        state.toggle();
                      },
                    ),
                    if (state.error != null && state.error!.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF2B1215),
                          borderRadius: BorderRadius.circular(radius * 0.7),
                          border: Border.all(
                            color: Colors.redAccent.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          state.error!,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFFFB4AB),
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),

                    // Reorderable & toggleable Home Blocks
                    for (final block in prefs.visibleBlocks) ...[
                      _buildObsidianBlock(
                        context,
                        state,
                        prefs,
                        block,
                        boardText: boardText,
                        countryCode: countryCode,
                        activeNode: activeNode,
                        engineLabel: engineLabel,
                        tabular: tabular,
                      ),
                      const SizedBox(height: 12),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        // Arrival connect flash overlay
        if (prefs.arrivalFlash)
          IgnorePointer(
            child: AnimatedOpacity(
              opacity: _flashOpacity,
              duration: prefs.scaledDuration(280),
              child: Container(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [
                      accent.withValues(alpha: 0.45),
                      Colors.transparent,
                    ],
                    radius: 1.1,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildObsidianBlock(
    BuildContext context,
    AppState state,
    UiStudioPrefs prefs,
    ObsidianBlock block, {
    required String boardText,
    required String countryCode,
    required String activeNode,
    required String engineLabel,
    required List<FontFeature>? tabular,
  }) {
    final accent = prefs.accent.color;
    final ground = prefs.ground;
    final radius = prefs.cornerRadius;

    switch (block) {
      case ObsidianBlock.board:
        return _SpringTapCard(
          enabled: prefs.springPress,
          duration: prefs.scaledDuration(180),
          onTap: () {
            _triggerHaptic(prefs);
            widget.onManageNodes();
          },
          child: Container(
            height: 116,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: ground.card,
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: Colors.white12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      MiliLocale.t('تابلوی خروج', 'EXIT BOARD'),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                        color: accent.withValues(alpha: 0.85),
                      ),
                    ),
                    const Spacer(),
                    if (countryCode.isNotEmpty)
                      CountryFlagBadge.small(countryCode: countryCode),
                    const SizedBox(width: 6),
                    Text(
                      state.pingMs != null ? '${state.pingMs} ms' : '—',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Colors.white70,
                        fontFeatures: tabular,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                SizedBox(
                  height: 52,
                  width: double.infinity,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: prefs.board == ObsidianBoard.splitFlap
                        ? _SplitFlapDisplay(
                            text: boardText,
                            accent: accent,
                            duration: prefs.scaledDuration(320),
                          )
                        : Text(
                            boardText,
                            style: TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 2,
                              color: Colors.white,
                              fontFeatures: tabular,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        );

      case ObsidianBlock.speed:
        return Container(
          height: 132,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: ground.card,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: Colors.white12),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerStart,
                      child: Row(
                        children: [
                          Icon(Symbols.arrow_downward_rounded, size: 16, color: accent),
                          const SizedBox(width: 4),
                          Text(
                            '${formatBytes(state.downSpeed)}/s',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              fontFeatures: tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.centerEnd,
                      child: Row(
                        children: [
                          const Icon(Symbols.arrow_upward_rounded, size: 15, color: Colors.white60),
                          const SizedBox(width: 4),
                          Text(
                            '${formatBytes(state.upSpeed)}/s',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Colors.white70,
                              fontFeatures: tabular,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _SparklinePainter(
                      down: _downHistory,
                      up: _upHistory,
                      accent: accent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

      case ObsidianBlock.quick:
        final rowPad = switch (prefs.density) {
          ObsidianDensity.compact => 10.0,
          ObsidianDensity.normal => 13.0,
          ObsidianDensity.roomy => 16.0,
        };
        return Container(
          padding: EdgeInsets.all(rowPad),
          decoration: BoxDecoration(
            color: ground.card,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: Colors.white12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (prefs.rowFlag && countryCode.isNotEmpty) ...[
                    CountryFlagBadge.small(countryCode: countryCode),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          activeNode,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            if (prefs.rowProtocol)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: accent.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  engineLabel,
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: accent,
                                  ),
                                ),
                              ),
                            if (prefs.rowPing && state.pingMs != null) ...[
                              const SizedBox(width: 8),
                              Text(
                                '${state.pingMs} ms',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: Colors.white60,
                                  fontFeatures: tabular,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (prefs.rowSignal)
                    _SignalBars(
                      pingMs: state.pingMs,
                      connected: state.isConnected,
                      accent: accent,
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _ObsidianActionPill(
                    icon: Symbols.hub_rounded,
                    label: MiliLocale.t('نودها', 'Nodes'),
                    accent: accent,
                    bg: ground.cardElevated,
                    onTap: () {
                      _triggerHaptic(prefs);
                      widget.onManageNodes();
                    },
                  ),
                  _ObsidianActionPill(
                    icon: Symbols.memory_rounded,
                    label: MiliLocale.t('هسته', 'Engine'),
                    accent: accent,
                    bg: ground.cardElevated,
                    onTap: () {
                      _triggerHaptic(prefs);
                      Navigator.of(context).push(
                        MaterialPageRoute(builder: (_) => const EngineSettingsPage()),
                      );
                    },
                  ),
                  if (state.isClashLike)
                    _ObsidianActionPill(
                      icon: Symbols.alt_route_rounded,
                      label: MiliLocale.t('چندنوده همزمان', 'Multi-Node'),
                      accent: accent,
                      bg: ground.cardElevated,
                      onTap: () {
                        _triggerHaptic(prefs);
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const MihomoRoutesPage(),
                          ),
                        );
                      },
                    ),
                  _ObsidianActionPill(
                    icon: Symbols.ios_share_rounded,
                    label: MiliLocale.t('خروجی ساب', 'Export Sub'),
                    accent: accent,
                    bg: ground.cardElevated,
                    onTap: () {
                      _triggerHaptic(prefs);
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const ConfigViewPage(),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        );

      case ObsidianBlock.plan:
        return Row(
          children: [
            Expanded(
              child: _FixedMetricTile(
                height: 98,
                bg: ground.card,
                radius: radius,
                accent: accent,
                icon: Symbols.radar_rounded,
                title: MiliLocale.t('کلین آی‌پی', 'Clean IPs'),
                value: '${state.profile.vless.cleanIps.length}',
                tabular: tabular,
                onTap: () {
                  _triggerHaptic(prefs);
                  widget.onOpenScanner();
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _FixedMetricTile(
                height: 98,
                bg: ground.card,
                radius: radius,
                accent: accent,
                icon: Symbols.data_usage_rounded,
                title: MiliLocale.t('حجم نشست', 'Session'),
                value: formatBytes(state.totalDown + state.totalUp),
                tabular: tabular,
                onTap: () {
                  _triggerHaptic(prefs);
                  widget.onOpenSettings();
                },
              ),
            ),
          ],
        );
    }
  }

  // ---------------------------------------------------------------------------
  // MILIGRID THEME (میلی‌گرید — Modular Symmetric Grid)
  // ---------------------------------------------------------------------------
  Widget _buildMiliGrid(
    BuildContext context,
    AppState state,
    UiStudioPrefs prefs,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final accent = prefs.accent.color;
    final ground = prefs.ground;
    final connected = state.isConnected;
    final connecting = state.status == VpnStatus.connecting;
    final engineLabel = state.isConcord
        ? 'Concord'
        : (state.isMihomo ? 'Mihomo' : 'Xray');
    final radius = switch (prefs.gridCorners) {
      MiliGridCorners.leaf => BorderRadius.only(
        topLeft: Radius.circular(prefs.cornerRadius),
        bottomRight: Radius.circular(prefs.cornerRadius),
        topRight: Radius.circular(prefs.cornerRadius * 0.35),
        bottomLeft: Radius.circular(prefs.cornerRadius * 0.35),
      ),
      MiliGridCorners.round => BorderRadius.circular(prefs.cornerRadius),
      MiliGridCorners.soft => BorderRadius.circular(prefs.cornerRadius * 0.6),
    };
    final tabular = prefs.tabularNumbers
        ? const [FontFeature.tabularFigures()]
        : null;

    return Container(
      color: ground.bg,
      child: ListView(
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          16,
          MediaQuery.paddingOf(context).top + 64,
          16,
          112,
        ),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      MiliLocale.t('میلی‌گرید', 'MiliGrid'),
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      connected
                          ? MiliLocale.t('تونل فعال روی $engineLabel', 'Active on $engineLabel')
                          : MiliLocale.t('آماده اتصال · $engineLabel', 'Ready · $engineLabel'),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: connected ? accent : Colors.white60,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                style: IconButton.styleFrom(
                  backgroundColor: ground.card,
                  foregroundColor: accent,
                ),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const InterfaceSettingsPage(),
                  ),
                ),
                icon: const Icon(Symbols.palette_rounded, size: 19),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Primary Connect Module (Fixed height, dynamic content)
          _SpringTapCard(
            enabled: prefs.gridPlayfulTouch,
            duration: prefs.scaledDuration(180),
            onTap: () {
              _triggerHaptic(prefs);
              state.toggle();
            },
            child: Container(
              height: 136,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: connected ? accent.withValues(alpha: 0.16) : ground.card,
                borderRadius: radius,
                border: Border.all(
                  color: (connected ? accent : Colors.white12)
                      .withValues(alpha: connected ? 0.55 : 0.18),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (prefs.gridIndexes)
                        Text(
                          '01',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            color: accent,
                            fontFeatures: tabular,
                          ),
                        ),
                      const Spacer(),
                      Icon(
                        connected
                            ? Symbols.shield_with_heart_rounded
                            : Symbols.power_settings_new_rounded,
                        color: connected ? accent : Colors.white70,
                        size: 26,
                      ),
                    ],
                  ),
                  const Spacer(),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      connected
                          ? MiliLocale.t('متصل · برای قطع لمس کنید', 'CONNECTED · TAP TO STOP')
                          : (connecting
                                ? MiliLocale.t('در حال برقراری تونل…', 'CONNECTING…')
                                : MiliLocale.t('اتصال سریع', 'TAP TO CONNECT')),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _activeNodeLabel(state),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: Colors.white60),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Symmetric 2x2 Fixed-Geometry Grid (Contents scale dynamically inside)
          Row(
            children: [
              Expanded(
                child: _MiliGridTile(
                  indexLabel: prefs.gridIndexes ? '02' : null,
                  title: MiliLocale.t('سرعت دانلود', 'Download'),
                  value: '${formatBytes(state.downSpeed)}/s',
                  subtitle: '↑ ${formatBytes(state.upSpeed)}/s',
                  icon: Symbols.speed_rounded,
                  accent: accent,
                  bg: ground.card,
                  borderRadius: radius,
                  tabular: tabular,
                  onTap: widget.onOpenScanner,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiliGridTile(
                  indexLabel: prefs.gridIndexes ? '03' : null,
                  title: MiliLocale.t('هسته فعال', 'Core Engine'),
                  value: engineLabel,
                  subtitle: state.pingMs != null ? '${state.pingMs} ms' : MiliLocale.t('آماده', 'Ready'),
                  icon: Symbols.memory_rounded,
                  accent: accent,
                  bg: ground.card,
                  borderRadius: radius,
                  tabular: tabular,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const EngineSettingsPage()),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _MiliGridTile(
                  indexLabel: prefs.gridIndexes ? '04' : null,
                  title: MiliLocale.t('چندنوده همزمان', 'Multi-Node'),
                  value: '${state.mihomoRoutes.groups.where((g) => !g.isGlobal && g.enabled).length} ${MiliLocale.t('دسته', 'groups')}',
                  subtitle: MiliLocale.t('Concord و Mihomo', 'Concord & Mihomo'),
                  icon: Symbols.alt_route_rounded,
                  accent: accent,
                  bg: ground.card,
                  borderRadius: radius,
                  tabular: tabular,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const MihomoRoutesPage()),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _MiliGridTile(
                  indexLabel: prefs.gridIndexes ? '05' : null,
                  title: MiliLocale.t('خروجی ساب', 'Export Sub'),
                  value: MiliLocale.t('استاندارد', 'Universal'),
                  subtitle: 'URI · Base64 · Clash',
                  icon: Symbols.ios_share_rounded,
                  accent: scheme.primary,
                  bg: ground.card,
                  borderRadius: radius,
                  tabular: tabular,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ConfigViewPage()),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _activeNodeLabel(AppState state) {
    if (state.mode == ConnectionMode.node && state.nodeChain != null) {
      return state.nodeChain!.name;
    }
    if (state.mode == ConnectionMode.worker && state.selected != null) {
      final d = state.selected!.deployment;
      return d.customDomain ?? d.host;
    }
    return state.mode.label;
  }
}

// -----------------------------------------------------------------------------
// Interactive Connect Control (Pill / Ring / Slide)
// -----------------------------------------------------------------------------
class _ObsidianConnectControl extends StatefulWidget {
  final UiStudioPrefs prefs;
  final bool connected;
  final bool connecting;
  final Color accent;
  final ObsidianGround ground;
  final VoidCallback onToggle;

  const _ObsidianConnectControl({
    required this.prefs,
    required this.connected,
    required this.connecting,
    required this.accent,
    required this.ground,
    required this.onToggle,
  });

  @override
  State<_ObsidianConnectControl> createState() =>
      _ObsidianConnectControlState();
}

class _ObsidianConnectControlState extends State<_ObsidianConnectControl> {
  double _slide = 0;

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    final connected = widget.connected;
    final connecting = widget.connecting;
    final label = connected
        ? MiliLocale.t('قطع اتصال', 'DISCONNECT')
        : (connecting
              ? MiliLocale.t('در حال اتصال…', 'CONNECTING…')
              : MiliLocale.t('اتصال', 'CONNECT'));

    switch (widget.prefs.connectStyle) {
      case ObsidianConnectStyle.ring:
        return Center(
          child: _SpringTapCard(
            enabled: widget.prefs.springPress,
            duration: widget.prefs.scaledDuration(180),
            onTap: widget.onToggle,
            child: SizedBox(
              width: 146,
              height: 146,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  RepaintBoundary(
                    child: CustomPaint(
                      size: const Size(146, 146),
                      painter: _RadialGaugeRingPainter(
                        accent: accent,
                        active: connected || connecting,
                      ),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        connected
                            ? Symbols.stop_rounded
                            : Symbols.power_settings_new_rounded,
                        size: 34,
                        color: connected ? accent : Colors.white,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          color: connected ? accent : Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );

      case ObsidianConnectStyle.slide:
        return LayoutBuilder(
          builder: (context, c) {
            final maxDrag = (c.maxWidth - 62).clamp(40.0, 400.0);
            return Container(
              height: 60,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: widget.ground.card,
                borderRadius: BorderRadius.circular(99),
                border: Border.all(
                  color: (connected ? accent : Colors.white24)
                      .withValues(alpha: 0.45),
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Text(
                    connected
                        ? MiliLocale.t('برای قطع بکشید ←', 'SLIDE TO DISCONNECT →')
                        : MiliLocale.t('برای اتصال بکشید ←', 'SLIDE TO CONNECT →'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Colors.white60,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: GestureDetector(
                      onHorizontalDragUpdate: (d) {
                        setState(() {
                          _slide = (_slide + d.delta.dx).clamp(0.0, maxDrag);
                        });
                      },
                      onHorizontalDragEnd: (_) {
                        if (_slide > maxDrag * 0.65) {
                          widget.onToggle();
                        }
                        setState(() => _slide = 0);
                      },
                      onTap: widget.onToggle,
                      child: Transform.translate(
                        offset: Offset(_slide, 0),
                        child: Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: accent,
                          ),
                          child: Icon(
                            connected
                                ? Symbols.stop_rounded
                                : Symbols.power_settings_new_rounded,
                            color: Colors.black,
                            size: 24,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );

      case ObsidianConnectStyle.pill:
        return _SpringTapCard(
          enabled: widget.prefs.springPress,
          duration: widget.prefs.scaledDuration(180),
          onTap: widget.onToggle,
          child: AnimatedContainer(
            duration: widget.prefs.scaledDuration(260),
            height: 62,
            width: double.infinity,
            decoration: BoxDecoration(
              color: connected ? accent : widget.ground.cardElevated,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(
                color: accent.withValues(alpha: connected ? 0.9 : 0.45),
                width: 1.4,
              ),
              boxShadow: widget.prefs.glow
                  ? [
                      BoxShadow(
                        color: accent.withValues(
                          alpha:
                              (connected ? 0.34 : 0.12) *
                              widget.prefs.glowStrength,
                        ),
                        blurRadius: 24,
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (connecting)
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: connected ? Colors.black : accent,
                    ),
                  )
                else
                  Icon(
                    connected
                        ? Symbols.stop_circle_rounded
                        : Symbols.power_settings_new_rounded,
                    color: connected ? Colors.black : accent,
                    size: 24,
                  ),
                const SizedBox(width: 10),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                    color: connected ? Colors.black : Colors.white,
                  ),
                ),
              ],
            ),
          ),
        );
    }
  }
}

// -----------------------------------------------------------------------------
// Mechanical Split-Flap Exit Board (تابلوی خروج ورق‌خور)
// -----------------------------------------------------------------------------
class _SplitFlapDisplay extends StatelessWidget {
  final String text;
  final Color accent;
  final Duration duration;

  const _SplitFlapDisplay({
    required this.text,
    required this.accent,
    required this.duration,
  });

  @override
  Widget build(BuildContext context) {
    final chars = text.padRight(8).substring(0, math.min(text.length < 8 ? 8 : text.length, 12)).split('');
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < chars.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: AnimatedSwitcher(
                duration: duration,
                transitionBuilder: (child, anim) => ScaleTransition(
                  scale: Tween<double>(begin: 0.82, end: 1.0).animate(anim),
                  child: FadeTransition(opacity: anim, child: child),
                ),
                child: Container(
                  key: ValueKey('$i:${chars[i]}'),
                  width: 32,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFF14181F),
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Text(
                        chars[i],
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: chars[i].trim().isEmpty ? Colors.white24 : accent,
                        ),
                      ),
                      Container(
                        height: 1,
                        width: double.infinity,
                        color: Colors.black54,
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Hero CustomPainter (Dot-Matrix Waving Flag / Wireframe Globe / Warp Tunnel / Aura)
// -----------------------------------------------------------------------------
class _ObsidianHeroPainter extends CustomPainter {
  final ObsidianHero hero;
  final double phase;
  final Color accent;
  final bool connected;
  final bool stars;
  final String countryCode;
  final bool flagGlow;

  const _ObsidianHeroPainter({
    required this.hero,
    required this.phase,
    required this.accent,
    required this.connected,
    required this.stars,
    required this.countryCode,
    required this.flagGlow,
  });

  static List<Color> _flagTriplet(String code, Color fallback) => switch (code) {
    'DE' => const [Color(0xFF1B1E23), Color(0xFFDD0000), Color(0xFFFFCE00)],
    'NL' => const [Color(0xFFAE1C28), Color(0xFFF5F5F5), Color(0xFF21468B)],
    'FR' => const [Color(0xFF0055A4), Color(0xFFF5F5F5), Color(0xFFEF4135)],
    'PL' => const [Color(0xFFF5F5F5), Color(0xFFF5F5F5), Color(0xFFDC143C)],
    'FI' => const [Color(0xFFF5F5F5), Color(0xFF003580), Color(0xFFF5F5F5)],
    'US' => const [Color(0xFF3C3B6E), Color(0xFFB22234), Color(0xFFF5F5F5)],
    'GB' => const [Color(0xFF012169), Color(0xFFC8102E), Color(0xFFF5F5F5)],
    'SE' => const [Color(0xFF006AA7), Color(0xFFFECC00), Color(0xFF006AA7)],
    'IR' => const [Color(0xFF239F40), Color(0xFFF5F5F5), Color(0xFFDA0000)],
    _ => [fallback, fallback.withValues(alpha: 0.72), fallback.withValues(alpha: 0.45)],
  };

  @override
  void paint(Canvas canvas, Size size) {
    final t = phase * math.pi * 2;
    if (stars) {
      final starPaint = Paint()..color = Colors.white.withValues(alpha: 0.25);
      for (var i = 0; i < 28; i++) {
        final sx = ((i * 73.1 + phase * 18) % 1.0) * size.width;
        final sy = ((i * 41.7) % 1.0) * size.height;
        final r = (i % 3 == 0) ? 1.5 : 0.9;
        canvas.drawCircle(Offset(sx, sy), r, starPaint);
      }
    }

    switch (hero) {
      case ObsidianHero.dotFlag:
        final colors = _flagTriplet(countryCode, accent);
        const cols = 26;
        const rows = 10;
        final dx = size.width / (cols + 2);
        final dy = size.height / (rows + 2);
        for (var r = 0; r < rows; r++) {
          final band = (r * 3 ~/ rows).clamp(0, 2);
          final baseColor = connected || flagGlow ? colors[band] : Colors.white24;
          for (var c = 0; c < cols; c++) {
            final wave = math.sin(c * 0.42 - t) * (connected ? 4.2 : 1.8);
            final cx = (c + 1.5) * dx;
            final cy = (r + 1.5) * dy + wave;
            final alpha = (0.45 + 0.55 * (0.5 + 0.5 * math.cos(c * 0.35 - t))).clamp(0.2, 1.0);
            canvas.drawCircle(
              Offset(cx, cy),
              connected ? 2.6 : 2.0,
              Paint()..color = baseColor.withValues(alpha: alpha),
            );
          }
        }

      case ObsidianHero.globe:
        final center = Offset(size.width / 2, size.height / 2);
        final radius = math.min(size.width, size.height) * 0.40;
        final stroke = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = accent.withValues(alpha: connected ? 0.72 : 0.30);
        canvas.drawCircle(center, radius, stroke);
        for (var i = -2; i <= 2; i++) {
          final latY = center.dy + i * (radius * 0.36);
          final w = math.sqrt(math.max(0, radius * radius - (latY - center.dy) * (latY - center.dy)));
          canvas.drawOval(
            Rect.fromCenter(center: Offset(center.dx, latY), width: w * 2, height: w * 0.25),
            stroke,
          );
        }
        for (var i = 0; i < 6; i++) {
          final angle = t * 0.35 + i * math.pi / 6;
          final rx = (math.cos(angle).abs() * radius).clamp(4.0, radius);
          canvas.drawOval(
            Rect.fromCenter(center: center, width: rx * 2, height: radius * 2),
            stroke,
          );
        }

      case ObsidianHero.tunnel:
        final center = Offset(size.width / 2, size.height / 2);
        final maxR = math.max(size.width, size.height) * 0.55;
        for (var i = 0; i < 9; i++) {
          final progress = ((i / 9.0) + phase * (connected ? 1.4 : 0.4)) % 1.0;
          final r = progress * maxR;
          final paint = Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..color = accent.withValues(alpha: (1 - progress) * (connected ? 0.8 : 0.35));
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: center, width: r * 1.9, height: r * 0.9),
              Radius.circular(r * 0.22),
            ),
            paint,
          );
        }

      case ObsidianHero.aura:
      case ObsidianHero.minimal:
        final center = Offset(
          size.width * (0.5 + 0.14 * math.sin(t * 0.5)),
          size.height * 0.5,
        );
        final shader = RadialGradient(
          colors: [
            accent.withValues(alpha: connected ? 0.45 : 0.16),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: size.width * 0.55));
        canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
    }
  }

  @override
  bool shouldRepaint(covariant _ObsidianHeroPainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.connected != connected ||
      oldDelegate.hero != hero ||
      oldDelegate.accent != accent ||
      oldDelegate.countryCode != countryCode;
}

// -----------------------------------------------------------------------------
// Live Speed Sparkline Painter
// -----------------------------------------------------------------------------
class _SparklinePainter extends CustomPainter {
  final List<double> down;
  final List<double> up;
  final Color accent;

  const _SparklinePainter({
    required this.down,
    required this.up,
    required this.accent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final maxVal = math.max(
      1024.0,
      math.max(
        down.fold<double>(0, math.max),
        up.fold<double>(0, math.max),
      ),
    );
    _drawLine(canvas, size, up, maxVal, Colors.white38, fill: false);
    _drawLine(canvas, size, down, maxVal, accent, fill: true);
  }

  void _drawLine(
    Canvas canvas,
    Size size,
    List<double> pts,
    double maxVal,
    Color color, {
    required bool fill,
  }) {
    if (pts.length < 2) return;
    final path = Path();
    final step = size.width / (pts.length - 1);
    for (var i = 0; i < pts.length; i++) {
      final x = i * step;
      final y = size.height - (pts[i] / maxVal).clamp(0.0, 1.0) * (size.height - 6) - 3;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    if (fill) {
      final area = Path.from(path)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withValues(alpha: 0.28),
              color.withValues(alpha: 0.0),
            ],
          ).createShader(Offset.zero & size),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = fill ? 2.2 : 1.4
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) => true;
}

class _RadialGaugeRingPainter extends CustomPainter {
  final Color accent;
  final bool active;

  const _RadialGaugeRingPainter({required this.accent, required this.active});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = size.width / 2 - 4;
    final innerR = outerR - 10;
    const ticks = 60;
    for (var i = 0; i < ticks; i++) {
      final angle = (i / ticks) * math.pi * 2 - math.pi / 2;
      final p1 = Offset(
        center.dx + math.cos(angle) * innerR,
        center.dy + math.sin(angle) * innerR,
      );
      final p2 = Offset(
        center.dx + math.cos(angle) * outerR,
        center.dy + math.sin(angle) * outerR,
      );
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..strokeWidth = i % 5 == 0 ? 2.2 : 1.2
          ..strokeCap = StrokeCap.round
          ..color = active
              ? accent.withValues(alpha: i % 5 == 0 ? 0.95 : 0.45)
              : Colors.white24,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RadialGaugeRingPainter oldDelegate) =>
      oldDelegate.active != active || oldDelegate.accent != accent;
}

class _SignalBars extends StatelessWidget {
  final int? pingMs;
  final bool connected;
  final Color accent;

  const _SignalBars({
    required this.pingMs,
    required this.connected,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final bars = !connected
        ? 0
        : (pingMs == null || pingMs! <= 0)
            ? 2
            : (pingMs! < 180 ? 4 : (pingMs! < 350 ? 3 : 2));
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 4; i++)
          Container(
            width: 4,
            height: 6.0 + i * 4.0,
            margin: const EdgeInsets.symmetric(horizontal: 1.5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              color: i < bars ? accent : Colors.white12,
            ),
          ),
      ],
    );
  }
}

class _ObsidianActionPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color accent;
  final Color bg;
  final VoidCallback onTap;

  const _ObsidianActionPill({
    required this.icon,
    required this.label,
    required this.accent,
    required this.bg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: accent),
              const SizedBox(width: 5),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FixedMetricTile extends StatelessWidget {
  final double height;
  final Color bg;
  final double radius;
  final Color accent;
  final IconData icon;
  final String title;
  final String value;
  final List<FontFeature>? tabular;
  final VoidCallback onTap;

  const _FixedMetricTile({
    required this.height,
    required this.bg,
    required this.radius,
    required this.accent,
    required this.icon,
    required this.title,
    required this.value,
    required this.tabular,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: Container(
          height: height,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: Colors.white12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 16, color: accent),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.white60,
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  value,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    fontFeatures: tabular,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiliGridTile extends StatelessWidget {
  final String? indexLabel;
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final Color bg;
  final BorderRadius borderRadius;
  final List<FontFeature>? tabular;
  final VoidCallback onTap;

  const _MiliGridTile({
    required this.indexLabel,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.bg,
    required this.borderRadius,
    required this.tabular,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg,
      borderRadius: borderRadius,
      child: InkWell(
        borderRadius: borderRadius,
        onTap: onTap,
        child: Container(
          height: 132,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            border: Border.all(color: Colors.white12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 18, color: accent),
                  const Spacer(),
                  if (indexLabel != null)
                    Text(
                      indexLabel!,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w900,
                        color: accent.withValues(alpha: 0.75),
                        fontFeatures: tabular,
                      ),
                    ),
                ],
              ),
              const Spacer(),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  value,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                    fontFeatures: tabular,
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '$title · $subtitle',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10, color: Colors.white54),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpringTapCard extends StatefulWidget {
  final bool enabled;
  final Duration duration;
  final VoidCallback onTap;
  final Widget child;

  const _SpringTapCard({
    required this.enabled,
    required this.duration,
    required this.onTap,
    required this.child,
  });

  @override
  State<_SpringTapCard> createState() => _SpringTapCardState();
}

class _SpringTapCardState extends State<_SpringTapCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) {
        if (widget.enabled) setState(() => _pressed = true);
      },
      onTapUp: (_) {
        if (_pressed) setState(() => _pressed = false);
        widget.onTap();
      },
      onTapCancel: () {
        if (_pressed) setState(() => _pressed = false);
      },
      child: AnimatedScale(
        scale: _pressed ? 0.965 : 1.0,
        duration: widget.duration,
        curve: Curves.easeOutBack,
        child: widget.child,
      ),
    );
  }
}
