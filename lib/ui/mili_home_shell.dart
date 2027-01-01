import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../desktop/command_palette.dart';
import '../desktop/desktop_frame.dart';
import '../models/settings.dart';
import '../models/ui_studio_prefs.dart';
import '../platform_support.dart';
import '../services/chain_proxy.dart';
import '../services/mili_panel_client.dart';
import '../services/build_flags.dart';
import '../services/vpn_channel.dart';
import '../services/xray_config.dart';
import '../state/app_state.dart';
import 'bettbox_widgets.dart';
import 'cf_accounts_page.dart';
import 'chain_proxies_page.dart';
import 'config_view_page.dart';
import 'country_flag.dart';
import 'dashboard_page.dart';
import 'circular_theme_reveal.dart';
import 'nodes_hub_tab.dart';
import 'engine_capabilities.dart';
import 'exit_locations_page.dart';
import 'expressive.dart';
import 'log_page.dart';
import 'mili_bettbox_settings.dart';
import 'mili_i18n.dart';
import 'mili_logo.dart';
import 'region_picker.dart';
import 'scanner_page.dart';
import 'theme.dart';
import 'tor_bridges_page.dart';
import 'update_sheet.dart';


/// Psiphon and Tor use one shared exit location; changing it asks for a reconnect.
Future<void> _pickExitRegion(BuildContext context, AppState state) async {
  final picked = await showExitRegionPicker(
    context,
    selected: state.device.exitRegion,
  );
  if (picked != null) state.setExitRegion(picked);
}

/// Node selection, protocols, ping testing and the subscription importer are
/// no longer a separate tab: they open from the dashboard's main core card.
Future<void> _showNodeManager(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  backgroundColor: Colors.transparent,
  barrierColor: Colors.black.withValues(alpha: 0.52),
  builder: (context) {
    final scheme = Theme.of(context).colorScheme;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.90,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      builder: (context, controller) => ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
        child: Material(
          color: scheme.surface,
          child: Column(
            children: [
              const SizedBox(height: 8),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.outlineVariant,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(18, 8, 8, 8),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(15),
                        border: Border.all(
                          color: scheme.primary.withValues(alpha: 0.22),
                        ),
                      ),
                      child: Icon(
                        Symbols.hub_rounded,
                        color: scheme.primary,
                        fill: 1,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            MiliLocale.t('هسته و اتصال', 'Core & connection'),
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w900),
                          ),
                          Text(
                            MiliLocale.t(
                              'انتخاب، تست پینگ و مدیریت نودها',
                              'Select, ping-test and manage nodes',
                            ),
                            style: TextStyle(
                              fontSize: 10.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Symbols.close_rounded),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _BettboxNodesTab(
                  embedded: true,
                  scrollController: controller,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  },
);

/// MiliConfig v2.0.0 — Full Bettbox Architecture:
/// 1) Dashboard: StartButton Hero, Live non-freezing Bezier Speed Chart,
///    Daily Cloudflare Worker Requests Quota, Network Detection, Traffic Usage, Quick Options
/// 2) Nodes (Proxies): Bettbox-style 2-column grid for Worker Deployments,
///    Protocols (VLESS WS / XHTTP / Trojan / SS), Built-in Cores (WARP/MASQUE/Psiphon/Tor),
///    Chain Proxies, and Panel Sync
/// 3) Scanner: live TCP probing, Clean IP/Proxy actions and deep tunnel scans.
/// 4) Settings: the expressive central settings directory.
/// Nodes live inside the Core & Connection card instead of a separate tab.
class MiliHomeShell extends StatefulWidget {
  const MiliHomeShell({super.key});

  @override
  State<MiliHomeShell> createState() => _MiliHomeShellState();
}

class _MiliHomeShellState extends State<MiliHomeShell> {
  int _tab = 0;
  int _logoTapCount = 0;
  DateTime? _lastLogoTap;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(AppScope.read(context).checkForUpdate(silent: true));
    });
  }

  void _selectTab(int index) {
    if (index == _tab) return;
    setState(() => _tab = index);
  }

  void _onBrandTap() {
    final now = DateTime.now();
    if (_lastLogoTap == null ||
        now.difference(_lastLogoTap!) > const Duration(milliseconds: 2800)) {
      _logoTapCount = 1;
    } else {
      _logoTapCount++;
    }
    _lastLogoTap = now;
    if (_logoTapCount >= 10) {
      _logoTapCount = 0;
      final state = AppScope.read(context);
      state.unlockExport();
      if (state.uiStudio.value.haptics) {
        HapticFeedback.mediumImpact();
      }
      ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          content: Text(
            MiliLocale.t(
              'خروجی نودها و کانفیگ‌ها فعال شد',
              'Node & config export unlocked',
            ),
          ),
        ),
      );
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const ConfigViewPage()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isLight = theme.brightness == Brightness.light;
    // Desktop windows get the tab rail beside the pages; narrow ones keep the phone layout.
    final wide =
        isDesktopPlatform && MediaQuery.sizeOf(context).width >= 960;
    final navItems = <({IconData icon, String label})>[
      (
        icon: Symbols.space_dashboard_rounded,
        label: MiliLocale.t('داشبورد', 'Dashboard'),
      ),
      (
        icon: Symbols.hub_rounded,
        label: MiliLocale.t('نودها', 'Nodes'),
      ),
      (
        icon: Symbols.radar_rounded,
        label: MiliLocale.t('اسکنر', 'Scanner'),
      ),
      (
        icon: Symbols.tune_rounded,
        label: MiliLocale.t('تنظیمات', 'Settings'),
      ),
    ];

    return ValueListenableBuilder<String>(
      valueListenable: MiliLocale.code,
      builder: (context, _, __) => ValueListenableBuilder<UiStudioPrefs>(
        valueListenable: AppScope.of(context).uiStudio,
        builder: (context, studio, ___) => CallbackShortcuts(
        bindings: {
          if (isDesktopPlatform) ...{
            const SingleActivator(LogicalKeyboardKey.digit1, control: true): () =>
                _selectTab(0),
            const SingleActivator(LogicalKeyboardKey.digit2, control: true): () =>
                _selectTab(1),
            const SingleActivator(LogicalKeyboardKey.digit3, control: true): () =>
                _selectTab(2),
            const SingleActivator(LogicalKeyboardKey.digit4, control: true): () =>
                _selectTab(3),
            const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
                _openPalette(context),
          },
        },
        child: PopScope(
        canPop: _tab == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _tab != 0) _selectTab(0);
        },
        child: Scaffold(
        extendBody: true,
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          toolbarHeight: kMiliHomeHeaderHeight,
          // Keep the header completely transparent: no background, scrim or
          // gradient. Only the title and actions float over the page.
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          shadowColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          systemOverlayStyle: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarDividerColor: Colors.transparent,
            statusBarIconBrightness: isLight
                ? Brightness.dark
                : Brightness.light,
            systemNavigationBarIconBrightness: isLight
                ? Brightness.dark
                : Brightness.light,
          ),
          titleSpacing: 16,
          title: GestureDetector(
            onTap: _onBrandTap,
            behavior: HitTestBehavior.opaque,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const MiliShieldLogo(size: 26),
                const SizedBox(width: 9),
                Flexible(
                  child: Text(
                    'MiliConfig',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                      letterSpacing: 0.2,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            Builder(
              builder: (btnCtx) => IconButton(
                tooltip: isLight
                    ? MiliLocale.t('حالت تاریک', 'Dark mode')
                    : MiliLocale.t('حالت روشن', 'Light mode'),
                icon: Icon(
                  isLight ? Symbols.dark_mode_rounded : Symbols.light_mode_rounded,
                  size: 20,
                  color: scheme.onSurface,
                ),
                onPressed: () {
                  final appState = AppScope.read(btnCtx);
                  if (studio.haptics) HapticFeedback.selectionClick();
                  final nextMode = isLight ? ThemeMode.dark : ThemeMode.light;
                  final reveal = CircularThemeReveal.of(btnCtx);
                  if (reveal != null) {
                    unawaited(
                      reveal.toggleFromContext(
                        btnCtx,
                        onToggle: () => appState.setThemeMode(nextMode),
                      ),
                    );
                  } else {
                    appState.setThemeMode(nextMode);
                  }
                },
              ),
            ),
            if (AppScope.of(context).availableUpdate != null)
              IconButton(
                tooltip: MiliLocale.t('بروزرسانی آماده است', 'Update available'),
                icon: Badge(
                  backgroundColor: scheme.primary,
                  child: Icon(Symbols.system_update_rounded, size: 21),
                ),
                onPressed: () => showUpdateSheet(
                  context,
                  AppScope.of(context).availableUpdate!,
                ),
              ),
            const SizedBox(width: 6),
          ],
        ),
        body: DesktopFrame(
          wide: wide,
          selectedIndex: _tab,
          onSelect: _selectTab,
          items: navItems,
          child: LayoutBuilder(
          builder: (context, constraints) {
            final state = AppScope.of(context);
            final design = MiliDesignTheme.of(context);
            final width = constraints.maxWidth > 920
                ? 920.0
                : constraints.maxWidth;
            final topInset = miliHomeTopInset(context);
            return Stack(
              children: [
                Positioned.fill(
                  child: state.meshBackground.value && !design.pureBlack && !design.isAir
                      ? BentoBackground(
                          accent: scheme.primary,
                          secondary: scheme.secondary,
                          tertiary: scheme.tertiary,
                          connected: state.isConnected,
                          busy: state.isBusy,
                          failed:
                              state.status == VpnStatus.disconnected &&
                              state.error != null,
                          isLight: isLight,
                        )
                      : ColoredBox(color: design.pageBg),
                ),
                Positioned.fill(
                  child: Center(
                    child: SizedBox(
                      width: width,
                      height: constraints.maxHeight,
                      child: IndexedStack(
                        index: _tab,
                        children: [
                          RepaintBoundary(
                            child: ExpressiveDashboardTab(
                              onOpenScanner: () => _selectTab(2),
                              onOpenSettings: () => _selectTab(3),
                              onManageNodes: () => _selectTab(1),
                            ),
                          ),
                          RepaintBoundary(
                            child: NodesHubTab(
                              onOpenSettings: () => _selectTab(3),
                            ),
                          ),
                          const RepaintBoundary(
                            child: ExpressiveScannerTab(),
                          ),
                          const RepaintBoundary(
                            child: MiliBettboxSettingsTab(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: topInset + 10,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            design.pageBg,
                            design.pageBg.withValues(alpha: 0.85),
                            design.pageBg.withValues(alpha: 0),
                          ],
                          stops: const [0.0, 0.62, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 86,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            design.pageBg.withValues(alpha: 0),
                            design.pageBg.withValues(alpha: 0.90),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        ),
        bottomNavigationBar: wide
            ? null
            : BettboxFloatingNavBar(
                selectedIndex: _tab,
                onChanged: _selectTab,
                items: navItems,
                showLabels: studio.dockLabels,
                blurEnabled: studio.dockBlur,
                blurSigma: 8 + studio.dockBlurStrength * 22,
                haptics: studio.haptics,
                dockStyle: studio.dockStyle,
                indicatorStyle: studio.dockIndicator,
                animationSpeed: studio.animationSpeed,
                surfaceOverride: MiliDesignTheme.of(context).pureBlack
                    ? (studio.highContrastCards
                          ? const Color(0xFF12161E)
                          : const Color(0xFF0E1117))
                    : null,
                cornerRadius: studio.cornerRadius.clamp(18.0, 34.0),
              ),
        ),
        ),
      ),
      ),
    );
  }

  /// Ctrl+K: the desktop command palette over the pages, nodes, exit and updates.
  void _openPalette(BuildContext context) {
    final state = AppScope.read(context);
    void goTab(int i) {
      if (!mounted) return;
      _selectTab(i);
    }

    unawaited(
      showCommandPalette(context, [
        PaletteAction(
          icon: Symbols.space_dashboard_rounded,
          label: MiliLocale.t('داشبورد', 'Dashboard'),
          hint: 'Ctrl+1',
          run: () => goTab(0),
        ),
        PaletteAction(
          icon: Symbols.hub_rounded,
          label: MiliLocale.t('نودها', 'Nodes'),
          hint: 'Ctrl+2',
          run: () => goTab(1),
        ),
        PaletteAction(
          icon: Symbols.radar_rounded,
          label: MiliLocale.t('اسکنر', 'Scanner'),
          hint: 'Ctrl+3',
          run: () => goTab(2),
        ),
        PaletteAction(
          icon: Symbols.tune_rounded,
          label: MiliLocale.t('تنظیمات', 'Settings'),
          hint: 'Ctrl+4',
          run: () => goTab(3),
        ),
        PaletteAction(
          icon: Symbols.hub_rounded,
          label: MiliLocale.t('مدیریت نودها', 'Manage nodes'),
          run: () => _showNodeManager(context),
        ),
        PaletteAction(
          icon: Symbols.public_rounded,
          label: MiliLocale.t('تغییر خروجی', 'Change exit location'),
          run: () => _pickExitRegion(context, state),
        ),
        PaletteAction(
          icon: Symbols.receipt_long_rounded,
          label: MiliLocale.t('گزارش‌ها', 'Logs'),
          run: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const LogPage()),
          ),
        ),
        if (!kFdroidBuild)
          PaletteAction(
            icon: Symbols.system_update_rounded,
            label: MiliLocale.t('بررسی بروزرسانی', 'Check for updates'),
            run: () => unawaited(state.checkForUpdate()),
          ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------
// TAB 1: Bettbox Dashboard (StartButton, Live Chart, Daily Worker Requests,
// Network Detection, Traffic Usage, Quick Options)
// ---------------------------------------------------------------------------

class _BettboxNodesTab extends StatefulWidget {
  final bool embedded;
  final ScrollController? scrollController;

  const _BettboxNodesTab({
    this.embedded = false,
    this.scrollController,
  });

  @override
  State<_BettboxNodesTab> createState() => _BettboxNodesTabState();
}

class _BettboxNodesTabState extends State<_BettboxNodesTab> {
  final _subUrlCtrl = TextEditingController();
  final _client = MiliPanelClient();
  bool _syncing = false;
  String? _syncMsg;

  @override
  void dispose() {
    _subUrlCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final deployments = state.deployments;
    final selectedDep = state.selected;
    final chains = state.profile.chains;
    final protonNode = state.nodeChain?.name.startsWith('Proton · ') ?? false;

    return ListView(
      controller: widget.scrollController,
      padding: EdgeInsets.fromLTRB(
        16,
        widget.embedded ? 4 : 6,
        16,
        widget.embedded ? 28 : 102,
      ),
      children: [
        // 1. Cloudflare Worker & Pages Nodes
        BettboxTileCard(
          title: MiliLocale.t('نودهای ورکر کلادفلر', 'Cloudflare Worker Nodes'),
          icon: Symbols.cloud_rounded,
          actions: [
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const CfAccountsPage()),
              ),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              icon: const Icon(Symbols.add_rounded, size: 16),
              label: Text(MiliLocale.t('مدیریت', 'Manage')),
            ),
          ],
          child: deployments.isEmpty
              ? Text(
                  MiliLocale.t(
                    'هنوز ورکر کلادفلر نصب نشده است. از دکمه مدیریت برای استقرار استفاده کنید.',
                    'No Cloudflare worker deployed yet. Tap Manage to deploy.',
                  ),
                  style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
                )
              : GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 1.95,
                  ),
                  itemCount: deployments.length,
                  itemBuilder: (context, i) {
                    final item = deployments[i];
                    final isSelected = selectedDep != null &&
                        AppState.deploymentKey(selectedDep.account, selectedDep.deployment) ==
                            AppState.deploymentKey(item.account, item.deployment) &&
                        state.mode == ConnectionMode.worker;
                    final isPages = item.deployment.type == WorkerType.pages;
                    return _NodeCard(
                      title: isPages ? 'Pages Node' : 'Worker Node',
                      subtitle: item.deployment.customDomain ?? item.deployment.host,
                      badge: isPages ? 'PAGES' : 'WORKER',
                      selected: isSelected,
                      onTap: () {
                        state.selectDeployment(item.account, item.deployment);
                        state.setMode(ConnectionMode.worker);
                      },
                    );
                  },
                ),
        ),
        const SizedBox(height: 12),

        // 2. Worker Protocol Selector Nodes (VLESS WS, VLESS XHTTP, Trojan WS, Shadowsocks WS)
        BettboxTileCard(
          title: MiliLocale.t(
            'پروتکل‌های نود ورکر',
            'Worker Protocol Nodes',
          ),
          icon: Symbols.hub_rounded,
          child: GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.2,
            children: [
              for (final p in const [
                ('vless_ws', 'VLESS · WS', 'WebSocket + TLS'),
                ('vless_xhttp', 'VLESS · XHTTP', 'HTTP/2 Stream'),
                ('trojan_ws', 'Trojan · WS', 'SHA-224 + TLS'),
                ('shadowsocks_ws', 'Shadowsocks', 'SS + WS + TLS'),
                ('mili_swarm', 'MiLi-Swarm', 'XHTTP + 0-RTT Anti-DPI'),
              ])
                _NodeCard(
                  title: p.$2,
                  subtitle: p.$3,
                  badge: 'CORE',
                  selected: state.mode == ConnectionMode.worker &&
                      state.device.workerProtocol == p.$1,
                  onTap: () {
                    state.write('device.connection.workerProtocol', p.$1);
                    state.setMode(ConnectionMode.worker);
                  },
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 3. Built-in Direct Core Nodes (WARP, MASQUE, Serverless, Psiphon, Tor, Proton)
        BettboxTileCard(
          title: MiliLocale.t('نودهای داخلی بدون نیاز به ورکر', 'Built-in Core Nodes'),
          icon: Symbols.shield_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GridView.count(
                shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 2.2,
            children: [
              for (final m in [
                (
                  ConnectionMode.warp,
                  'WARP',
                  state.device.warpVariant == 'obfuscated'
                      ? 'WireGuard · Obfuscated'
                      : 'WireGuard UDP',
                ),
                (
                  ConnectionMode.masque,
                  'MASQUE',
                  '${state.profile.masque.transport.toUpperCase()} · ${state.masqueVariant.label(state.profile.masque.transport == 'h3')}',
                ),
                (ConnectionMode.serverless, 'Serverless', state.serverlessMode.label),
                (ConnectionMode.psiphon, 'Psiphon', 'Built-in Tunnel'),
                (
                  ConnectionMode.tor,
                  'Tor',
                  torBridges[state.device.torBridge] ?? 'Onion Routing',
                ),
              ])
                Builder(
                  builder: (_) {
                    final supported = EngineCapabilities.supportsMode(
                      state.engine,
                      m.$1,
                      isAndroid: VpnChannel.isSupported,
                    );
                    return _NodeCard(
                      title: m.$2,
                      subtitle: m.$3,
                      badge: EngineCapabilities.modeDisabledBadge(
                            state.engine,
                            m.$1,
                            isAndroid: VpnChannel.isSupported,
                          ) ??
                          'DIRECT',
                      selected: supported && state.mode == m.$1,
                      disabled: !supported,
                      onTap: supported ? () => state.setMode(m.$1) : null,
                    );
                  },
                ),
              // Proton is WireGuard too, so it lives here next to WARP; its
              // locations are picked (and used) on the Proton tab.
              _NodeCard(
                title: 'Proton VPN',
                subtitle: protonNode
                    ? state.nodeChain!.name
                    : MiliLocale.t(
                        'انتخاب لوکیشن پروتون',
                        'Choose a Proton location',
                      ),
                badge: 'DIRECT',
                selected: state.mode == ConnectionMode.node && protonNode,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const ExitLocationsPage(initialTab: 1),
                  ),
                ),
              ),
            ],
          ),
            ],
          ),
        ),
        if (state.hasModeOption) ...[
          const SizedBox(height: 12),
          _ConnectionModeCard(state: state),
        ],
        const SizedBox(height: 12),
        _ExitPathCard(state: state),
        const SizedBox(height: 12),

        // 4. Unified ultra-fast virtualized Node & Chain selector + Subscription Import.
        // Replaces the two eager shrinkWrap GridViews so 80-500+ nodes scroll at
        // 60 FPS with zero device heating, real TCP ping testing, and vector flags.
        _FastNodeManagerCard(
          state: state,
          chains: chains,
          subUrlCtrl: _subUrlCtrl,
          syncing: _syncing,
          syncMsg: _syncMsg,
          onImportSub: _importSub,
        ),
      ],
    );
  }

  Future<void> _importSub() async {
    setState(() {
      _syncing = true;
      _syncMsg = null;
    });
    try {
      final links = await _client.fetchSubscriptionLinks(_subUrlCtrl.text);
      if (!mounted) return;
      if (links.isNotEmpty) {
        final chains = parseChainProxies(links.join('\n'));
        AppScope.read(context).addChains(chains);
        setState(() => _syncMsg = 'Imported ${chains.length} node(s).');
      } else {
        setState(() => _syncMsg = 'No supported proxy links found.');
      }
    } catch (e) {
      if (mounted) setState(() => _syncMsg = '$e');
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }
}

class _NodeCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final String badge;
  final bool selected;
  final bool disabled;
  final VoidCallback? onTap;

  const _NodeCard({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.selected,
    this.disabled = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Opacity(
      opacity: disabled ? 0.44 : 1.0,
      child: Material(
        color: selected && !disabled
            ? scheme.primaryContainer
            : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: disabled || onTap == null
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  onTap!();
                },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
              width: selected ? 1.4 : 0.8,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(6),
                      color: selected
                          ? scheme.primary.withValues(alpha: 0.22)
                          : scheme.surfaceContainer,
                    ),
                    child: Text(
                      badge,
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: selected ? scheme.primary : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const Spacer(),
                  if (selected)
                    Icon(Symbols.check_circle_rounded, size: 16, color: scheme.primary),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }
}

/// Unified Mode / Variant / Bridge selector for Worker, WARP, MASQUE, Serverless,
/// and Tor — giving direct 1-tap control over every backend mode (matching BPB-VPN
/// with Milinovpn's upgraded multi-hop exits).
class _ConnectionModeCard extends StatelessWidget {
  final AppState state;
  const _ConnectionModeCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mode = state.mode;
    final busy = state.isBusy;

    final title = switch (mode) {
      ConnectionMode.serverless => MiliLocale.t('حالت سرورلس (Mode)', 'Serverless mode'),
      ConnectionMode.tor => MiliLocale.t('پل تور (Tor Bridge)', 'Tor bridge'),
      ConnectionMode.masque => MiliLocale.t('حالت MASQUE (Mode)', 'MASQUE mode'),
      ConnectionMode.warp => MiliLocale.t('حالت WARP (Mode)', 'WARP mode'),
      _ => MiliLocale.t('حالت اتصال Worker (Mode)', 'Worker mode'),
    };

    Widget selector;
    String description;

    if (mode == ConnectionMode.serverless) {
      final current = state.serverlessMode;
      selector = SizedBox(
        width: double.infinity,
        child: SegmentedButton<ServerlessMode>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: ServerlessMode.dns, label: Text('DNS')),
            ButtonSegment(value: ServerlessMode.packet, label: Text('Packet')),
            ButtonSegment(value: ServerlessMode.domainFronting, label: Text('Fronting')),
          ],
          selected: {current},
          onSelectionChanged: busy
              ? null
              : (s) {
                  if (s.isNotEmpty) state.setServerlessMode(s.first);
                },
        ),
      );
      description = switch (current) {
        ServerlessMode.dns => MiliLocale.t(
          'حالت DNS: رمزنگاری و Fake-SNI H2C DNS موازی (بدون دستکاری پکت و بدون مسیر خروج جداگانه).',
          'DNS mode: encrypted & parallel Fake-SNI H2C DNS (direct traffic, no separate exit path).',
        ),
        ServerlessMode.packet => MiliLocale.t(
          'حالت Packet: فرگمنت TCP + نویز UDP + FakeDNS؛ قابل ترکیب با مستقیم، Psiphon، Tor، MASQUE، WARP و Proton.',
          'Packet mode: TCP Fragment + UDP Noise + FakeDNS; chains with Direct, Psiphon, Tor, MASQUE, WARP & Proton.',
        ),
        ServerlessMode.domainFronting => MiliLocale.t(
          'حالت Domain Fronting: عبور از نت‌های شدید و نزدیک به نت ملی پشت CDNها؛ قابل ترکیب با هر ۶ خروجی.',
          'Domain Fronting: CDN-fronted TLS for strict DPI networks; supports all 6 exit hops.',
        ),
      };
    } else if (mode == ConnectionMode.masque) {
      final h3 = state.profile.masque.transport == 'h3';
      final current = state.masqueVariant;
      final presets = h3
          ? [
              ('h3_light', MiliLocale.t('QUIC سبک', 'QUIC Light')),
              ('h3_stun', MiliLocale.t('شبیه‌سازی STUN', 'STUN Mimic')),
              ('h3_heavy', MiliLocale.t('نویز سنگین UDP', 'Heavy QUIC')),
            ]
          : [
              ('h2_fast', MiliLocale.t('سریع (20-60B)', 'Fast (20-60B)')),
              ('h2_mci', MiliLocale.t('همراه/مخابرات (10-30B)', 'MCI/TCI (10-30B)')),
              ('h2_strict', MiliLocale.t('شدید (1-5B)', 'Strict (1-5B)')),
              ('h2_fronted', MiliLocale.t('فرانت گوگل + فرگمنت', 'Front SNI + Frag')),
            ];
      selector = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: SegmentedButton<MasqueVariant>(
                  showSelectedIcon: false,
                  segments: [
                    const ButtonSegment(value: MasqueVariant.normal, label: Text('Normal')),
                    ButtonSegment(
                      value: MasqueVariant.obfuscated,
                      label: Text(MasqueVariant.obfuscated.label(h3)),
                    ),
                  ],
                  selected: {current},
                  onSelectionChanged: busy
                      ? null
                      : (s) {
                          if (s.isNotEmpty) state.setMasqueVariant(s.first);
                        },
                ),
              ),
              const SizedBox(width: 8),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'h2', label: Text('H2')),
                  ButtonSegment(value: 'h3', label: Text('H3')),
                ],
                selected: {h3 ? 'h3' : 'h2'},
                onSelectionChanged: busy
                    ? null
                    : (s) {
                        if (s.isNotEmpty) state.write('masque.transport', s.first);
                      },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (id, label) in presets)
                ActionChip(
                  avatar: const Icon(Symbols.tune_rounded, size: 16),
                  label: Text(label, style: const TextStyle(fontSize: 12)),
                  onPressed: busy
                      ? null
                      : () {
                          state.applyMasquePreset(id);
                          ScaffoldMessenger.of(context)
                            ..hideCurrentSnackBar()
                            ..showSnackBar(
                              SnackBar(
                                duration: const Duration(seconds: 2),
                                content: Text(
                                  MiliLocale.t(
                                    'پریست MASQUE اعمال شد: $label',
                                    'Applied MASQUE preset: $label',
                                  ),
                                ),
                              ),
                            );
                        },
                ),
            ],
          ),
        ],
      );
      description = current == MasqueVariant.normal
          ? MiliLocale.t(
              'حالت Normal: اتصال استاندارد MASQUE بدون فرگمنت یا نویز اضافه.',
              'Normal mode: standard MASQUE connection without extra fragmentation or UDP noise.',
            )
          : (h3
                ? MiliLocale.t(
                    'حالت Obfuscated (H3): افزودن نویز UDP روی بسته‌های QUIC برای عبور از فیلترینگ UDP.',
                    'Obfuscated mode (H3): adds UDP noise to QUIC packets to bypass UDP filtering.',
                  )
                : MiliLocale.t(
                    'حالت Fragment (H2): تکه‌تکه کردن TCP ClientHello برای عبور از DPI روی H2.',
                    'Fragment mode (H2): splits TCP ClientHello packets to bypass DPI on H2.',
                  ));
    } else if (mode == ConnectionMode.tor) {
      final current = state.device.torBridge;
      final customCount = state.profile.tor.bridges.length;
      selector = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in torBridges.entries)
                ChoiceChip(
                  label: Text(
                    entry.key == 'custom' && customCount > 0
                        ? '${entry.value} ($customCount)'
                        : entry.value,
                  ),
                  selected: current == entry.key,
                  onSelected: busy ? null : (_) => state.setTorBridge(entry.key),
                ),
            ],
          ),
          if (current == 'custom') ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const TorBridgesPage()),
              ),
              icon: const Icon(Symbols.download_rounded, size: 18),
              label: Text(
                customCount == 0
                    ? MiliLocale.t('دریافت یا افزودن پل دستی Tor', 'Get or add custom Tor bridges')
                    : MiliLocale.t('مدیریت پل‌های دستی ($customCount)', 'Manage custom bridges ($customCount)'),
              ),
            ),
          ],
        ],
      );
      description = switch (current) {
        'snowflake-amp' => MiliLocale.t(
          'Snowflake AMP: اتصال از طریق کش Google AMP (مناسب نت‌های محدود با دسترسی گوگل).',
          'Snowflake AMP: brokers through Google AMP cache (ideal on restricted networks).',
        ),
        'snowflake' => MiliLocale.t(
          'Snowflake: پل WebRTC توزیع‌شده برای دور زدن مسدودسازی مستقیم Tor.',
          'Snowflake: WebRTC pluggable transport for bypassing direct Tor blocks.',
        ),
        'obfs4' => MiliLocale.t(
          'obfs4: ترافیک تصادفی‌سازی‌شده برای پنهان‌سازی امضای Tor از DPI.',
          'obfs4: obfuscated transport hiding Tor traffic signatures from DPI.',
        ),
        'meek' => MiliLocale.t(
          'meek: Domain Fronting روی Azure/Fastly (کندتر ولی بسیار مقاوم در فیلترینگ شدید).',
          'meek: CDN domain fronting over Azure/Fastly (slower but resilient under heavy censorship).',
        ),
        'direct' => MiliLocale.t(
          'Direct: اتصال مستقیم به شبکه Tor بدون پل (برای شبکه‌های بدون فیلتر).',
          'Direct: connect directly to Tor relays without bridges.',
        ),
        _ => MiliLocale.t(
          'Custom bridges: استفاده از پل‌های اختصاصی دریافت‌شده از Tor Project.',
          'Custom bridges: uses your installed bridges from Tor Project.',
        ),
      };
    } else {
      final variants = ConnectionVariant.of(mode)
          .where((v) => VpnChannel.isSupported || v != ConnectionVariant.browserDialer)
          .toList();
      final current = variants.contains(state.variant)
          ? state.variant
          : variants.first;
      final warpPresets = [
        ('standard', MiliLocale.t('متعادل (همراه/مخابرات)', 'Balanced (MCI/TCI)')),
        ('irancell', MiliLocale.t('ایرانسل (سبک)', 'Irancell (Light)')),
        ('heavy_dpi', MiliLocale.t('ضد DPI شدید (STUN)', 'Heavy DPI (STUN)')),
        ('stealth_burst', MiliLocale.t('ضد تراتلینگ (Burst)', 'Stealth Burst')),
      ];
      selector = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<ConnectionVariant>(
              showSelectedIcon: false,
              segments: [
                for (final v in variants)
                  ButtonSegment(
                    value: v,
                    label: Text(
                      v == ConnectionVariant.browserDialer ? 'Browser' : v.label(mode),
                    ),
                  ),
              ],
              selected: {current},
              onSelectionChanged: busy
                  ? null
                  : (s) {
                      if (s.isNotEmpty) state.setVariant(s.first);
                    },
            ),
          ),
          if (mode == ConnectionMode.warp) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (id, label) in warpPresets)
                  ActionChip(
                    avatar: const Icon(Symbols.graphic_eq_rounded, size: 16),
                    label: Text(label, style: const TextStyle(fontSize: 12)),
                    onPressed: busy
                        ? null
                        : () {
                            state.applyWarpObfuscationPreset(id);
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                SnackBar(
                                  duration: const Duration(seconds: 2),
                                  content: Text(
                                    MiliLocale.t(
                                      'پریست مبهم‌سازی WARP اعمال شد: $label',
                                      'Applied WARP preset: $label',
                                    ),
                                  ),
                                ),
                              );
                          },
                  ),
              ],
            ),
          ],
        ],
      );
      description = switch (current) {
        ConnectionVariant.normal => MiliLocale.t(
          'حالت Normal: اتصال استاندارد و سریع بدون دستکاری اضافه.',
          'Normal mode: fast standard connection without extra obfuscation.',
        ),
        ConnectionVariant.fragment => MiliLocale.t(
          'حالت Fragment: تکه‌تکه کردن بسته‌های TLS ClientHello برای عبور از فیلترینگ SNI/DPI.',
          'Fragment mode: splits TLS ClientHello packets to bypass SNI/DPI filtering.',
        ),
        ConnectionVariant.obfuscated => MiliLocale.t(
          'حالت Obfuscated: ارسال نویز UDP قبل از ترافیک WireGuard WARP برای عبور از فیلترینگ UDP.',
          'Obfuscated mode: sends UDP noise before WARP WireGuard packets to bypass UDP filtering.',
        ),
        ConnectionVariant.browserDialer => MiliLocale.t(
          'حالت Browser Dialer: برقراری WebSocket از طریق WebView واقعی اندروید (اثر انگشت TLS واقعی مرورگر).',
          'Browser Dialer: opens WebSockets via real Android WebView for genuine browser TLS fingerprint.',
        ),
      };
    }

    return BettboxTileCard(
      title: title,
      icon: Symbols.instant_mix_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          selector,
          const SizedBox(height: 8),
          Text(
            description,
            style: TextStyle(
              fontSize: 12,
              color: scheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

/// Where the current connection leaves the tunnel. Worker, WARP, MASQUE
/// and Serverless can be combined with Psiphon, Tor or a chain proxy; the
/// Psiphon and Tor types are exits themselves and only need a region.
class _ExitPathCard extends StatelessWidget {
  final AppState state;
  const _ExitPathCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mode = state.mode;
    final exit = state.exitNode;
    final busy = state.isBusy;
    final fixedExit =
        mode == ConnectionMode.psiphon || mode == ConnectionMode.tor;
    final serverlessDns =
        mode == ConnectionMode.serverless &&
        state.serverlessMode == ServerlessMode.dns;
    final choices = switch (mode) {
      ConnectionMode.psiphon || ConnectionMode.tor =>
        const <ExitNode>[],
      ConnectionMode.serverless => serverlessDns
          ? const <ExitNode>[]
          : [
              ExitNode.worker,
              ExitNode.psiphon,
              ExitNode.tor,
              ExitNode.masque,
              ExitNode.warp,
              if (state.exitChainChoices.isNotEmpty) ExitNode.chain,
            ],
      _ => [
          ExitNode.worker,
          if (state.exitChainChoices.isNotEmpty) ExitNode.chain,
          ExitNode.psiphon,
          ExitNode.tor,
        ],
    };
    final regionExit = exit == ExitNode.psiphon || exit == ExitNode.tor;

    String label(ExitNode node) => switch (node) {
      ExitNode.worker => MiliLocale.t('مستقیم', 'Direct'),
      ExitNode.chain => MiliLocale.t('زنجیره پروکسی', 'Chain proxy'),
      ExitNode.psiphon => 'Psiphon',
      ExitNode.tor => 'Tor',
      ExitNode.masque => 'MASQUE',
      ExitNode.warp => 'WARP',
    };

    IconData icon(ExitNode node) => switch (node) {
      ExitNode.worker => Symbols.vpn_lock_rounded,
      ExitNode.chain => Symbols.link_rounded,
      ExitNode.psiphon => Symbols.hub_rounded,
      ExitNode.tor => Symbols.travel_explore_rounded,
      ExitNode.masque => Symbols.shield_rounded,
      ExitNode.warp => Symbols.bolt_rounded,
    };

    return BettboxTileCard(
      title: MiliLocale.t('مسیر خروج', 'Exit path'),
      icon: Symbols.alt_route_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            fixedExit
                ? MiliLocale.t(
                    'این نوع اتصال همیشه از ${label(exit)} خارج می‌شود. لوکیشن را جدا انتخاب کنید.',
                    'This connection type always exits through ${label(exit)}. Pick its region below.',
                  )
                : serverlessDns
                ? MiliLocale.t(
                    'حالت DNS مستقیم است و مسیر خروج جداگانه ندارد.',
                    'DNS mode is direct and has no separate exit path.',
                  )
                : mode == ConnectionMode.node
                ? MiliLocale.t(
                    'نود ورودی: ${state.nodeChain?.name ?? '—'} — می‌توانید آن را مستقیم یا در زنجیره با نود دیگر، پروتون، Psiphon یا Tor اجرا کنید.',
                    'Entry node: ${state.nodeChain?.name ?? '—'} — run directly or chain with another node, Proton, Psiphon, or Tor.',
                  )
                : MiliLocale.t(
                    'اتصال فعلی را با Psiphon، Tor یا زنجیره پروکسی ترکیب کنید. TCP و UDP تا حد امکان از مسیر انتخاب‌شده عبور می‌کنند.',
                    'Combine the current connection with Psiphon, Tor or a chain proxy. TCP and UDP follow the selected path where supported.',
                  ),
            style: TextStyle(
              fontSize: 10.5,
              height: 1.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (choices.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final node in choices)
                  BettboxChip(
                    icon: icon(node),
                    label: label(node),
                    active: exit == node,
                    onTap: busy
                        ? null
                        : () => state.setExitNode(node),
                  ),
              ],
            ),
          ],
          if (exit == ExitNode.chain && state.exitChainChoices.isNotEmpty) ...[
            const SizedBox(height: 9),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                for (final chain in state.exitChainChoices)
                  BettboxChip(
                    icon: Symbols.link_rounded,
                    label: chain.name,
                    active: state.exitChain?.id == chain.id,
                    onTap: busy ? null : () => state.setExitChain(chain),
                  ),
              ],
            ),
          ],
          if (regionExit) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(
                  Symbols.location_on_rounded,
                  size: 17,
                  color: scheme.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    MiliLocale.t('لوکیشن خروجی', 'Exit location'),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                BettboxChip(
                  icon: Symbols.public_rounded,
                  label: exitRegionLabel(state.device.exitRegion),
                  active: true,
                  onTap: busy ? null : () => _pickExitRegion(context, state),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Legacy scanner implementation (replaced by ExpressiveScannerTab).
// ---------------------------------------------------------------------------

class _FastNodeManagerCard extends StatefulWidget {
  final AppState state;
  final List<ChainProxy> chains;
  final TextEditingController subUrlCtrl;
  final bool syncing;
  final String? syncMsg;
  final VoidCallback onImportSub;

  const _FastNodeManagerCard({
    required this.state,
    required this.chains,
    required this.subUrlCtrl,
    required this.syncing,
    required this.syncMsg,
    required this.onImportSub,
  });

  @override
  State<_FastNodeManagerCard> createState() => _FastNodeManagerCardState();
}

class _FastNodeManagerCardState extends State<_FastNodeManagerCard> {
  final _searchCtrl = TextEditingController();
  bool _chainMode = false;
  bool _sortByPing = false;
  bool _pinging = false;
  int _pingDone = 0;
  int _pingTotal = 0;
  String _query = '';
  final Map<String, int> _pings = {}; // id -> ms (-1 = unreachable)

  @override
  void initState() {
    super.initState();
    _chainMode = widget.state.mode != ConnectionMode.node &&
        widget.state.exitNode == ExitNode.chain;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<int> _probeTcp(ChainProxy c) async {
    final info = ChainInfo.of(c.link);
    if (info == null) return -1;
    final host = info.uri.server.trim();
    final port = info.uri.port > 0 ? info.uri.port : 443;
    if (host.isEmpty) return -1;
    final sw = Stopwatch()..start();
    try {
      final sock = await Socket.connect(
        host,
        port,
        timeout: const Duration(milliseconds: 2200),
      );
      sw.stop();
      sock.destroy();
      return sw.elapsedMilliseconds.clamp(1, 9999);
    } on SocketException catch (e) {
      sw.stop();
      // UDP protocols (WireGuard/Hysteria2) often reply TCP RST on connect -> host is reachable.
      final msg = e.message.toLowerCase();
      final code = e.osError?.errorCode;
      if (info.isUdp &&
          (msg.contains('refused') ||
              code == 111 ||
              code == 61 ||
              code == 10061)) {
        return sw.elapsedMilliseconds.clamp(1, 9999);
      }
      return -1;
    } catch (_) {
      return -1;
    }
  }

  Future<void> _pingAll() async {
    if (_pinging || widget.chains.isEmpty) return;
    final targets = _filteredChains();
    if (targets.isEmpty) return;
    setState(() {
      _pinging = true;
      _pingDone = 0;
      _pingTotal = targets.length;
    });

    var cursor = 0;
    const concurrency = 12;

    Future<void> worker() async {
      while (mounted) {
        final idx = cursor++;
        if (idx >= targets.length) return;
        final c = targets[idx];
        final ms = await _probeTcp(c);
        if (!mounted) return;
        setState(() {
          _pings[c.id] = ms;
          _pingDone++;
        });
      }
    }

    await Future.wait(
      List.generate(math.min(concurrency, targets.length), (_) => worker()),
    );
    if (!mounted) return;
    setState(() {
      _pinging = false;
      _sortByPing = true;
    });
  }

  List<ChainProxy> _filteredChains() {
    final q = _query.trim().toLowerCase();
    final list = widget.chains.where((c) {
      if (q.isEmpty) return true;
      final clean = CountryFlagBadge.stripFlagEmojis(c.name).toLowerCase();
      final proto = (ChainInfo.of(c.link)?.protocol ?? '').toLowerCase();
      return clean.contains(q) || proto.contains(q);
    }).toList();

    if (_sortByPing && _pings.isNotEmpty) {
      list.sort((a, b) {
        final ap = _pings[a.id];
        final bp = _pings[b.id];
        final aOk = ap != null && ap > 0;
        final bOk = bp != null && bp > 0;
        if (aOk && bOk) return ap.compareTo(bp);
        if (aOk) return -1;
        if (bOk) return 1;
        return a.name.compareTo(b.name);
      });
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = widget.state;
    final visible = _filteredChains();
    final listHeight = visible.isEmpty
        ? 0.0
        : (visible.length * 60.0).clamp(64.0, 310.0);

    return BettboxTileCard(
      title: MiliLocale.t(
        'نودها و ساب‌لینک (${widget.chains.length})',
        'Nodes & Subscriptions (${widget.chains.length})',
      ),
      icon: Symbols.rocket_launch_rounded,
      actions: [
        TextButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const ChainProxiesPage()),
          ),
          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
          icon: const Icon(Symbols.add_rounded, size: 16),
          label: Text(MiliLocale.t('افزودن', 'Add')),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.chains.isNotEmpty) ...[
            // Mode segmented toggle: Direct Node vs Chain Exit (eliminates duplicate 2x list!)
            Row(
              children: [
                Expanded(
                  child: _ModePillButton(
                    label: MiliLocale.t('نود مستقیم (Node)', 'Direct Node'),
                    selected: !_chainMode,
                    onTap: () => setState(() => _chainMode = false),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _ModePillButton(
                    label: MiliLocale.t('خروجی زنجیره (Chain)', 'Chain Exit'),
                    selected: _chainMode,
                    onTap: () => setState(() => _chainMode = true),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Search + Ping Test + Sort row
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 9,
                      ),
                      prefixIcon: const Icon(Symbols.search_rounded, size: 17),
                      hintText: MiliLocale.t('جستجوی نود…', 'Filter nodes…'),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                const SizedBox(width: 6),
                FilledButton.tonalIcon(
                  onPressed: _pinging ? null : _pingAll,
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  icon: _pinging
                      ? const SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Symbols.speed_rounded, size: 15),
                  label: Text(
                    _pinging
                        ? '$_pingDone/$_pingTotal'
                        : MiliLocale.t('تست پینگ', 'Ping'),
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                if (_pings.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: MiliLocale.t('مرتب‌سازی سریع‌ترین', 'Sort fastest'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _sortByPing = !_sortByPing),
                    icon: Icon(
                      Symbols.sort_rounded,
                      size: 18,
                      color: _sortByPing ? scheme.primary : scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            // Virtualized bounded ListView.builder (only ~5 rows built at a time -> 60 FPS, zero heat)
            if (visible.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Center(
                  child: Text(
                    MiliLocale.t('نودی با این جستجو پیدا نشد.', 'No matching nodes.'),
                    style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                  ),
                ),
              )
            else
              RepaintBoundary(
                child: SizedBox(
                  height: listHeight,
                  child: ListView.builder(
                    itemCount: visible.length,
                    itemExtent: 60,
                    cacheExtent: 180,
                    itemBuilder: (context, index) {
                      final c = visible[index];
                      final info = ChainInfo.of(c.link);
                      final proto = info?.protocol ?? 'Proxy';
                      final country = CountryFlagBadge.guessFromText(c.name);
                      final displayName = CountryFlagBadge.stripFlagEmojis(c.name);
                      final selected = _chainMode
                          ? (state.exitNode == ExitNode.chain &&
                              state.exitChain?.id == c.id)
                          : (state.mode == ConnectionMode.node &&
                              state.nodeChain?.id == c.id);
                      final pingMs = _pings[c.id];

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () {
                            if (_chainMode) {
                              state.setExitChain(c);
                              state.setExitNode(ExitNode.chain);
                            } else {
                              state.setNode(c);
                              state.setMode(ConnectionMode.node);
                            }
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? scheme.primary.withValues(alpha: 0.14)
                                  : scheme.surfaceContainerHighest
                                      .withValues(alpha: 0.42),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: selected
                                    ? scheme.primary
                                    : scheme.outlineVariant
                                        .withValues(alpha: 0.45),
                                width: selected ? 1.3 : 0.85,
                              ),
                            ),
                            child: Row(
                              children: [
                                CountryFlagBadge.small(
                                  countryCode: country,
                                  showMonogramForUnknown: false,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        displayName.isEmpty ? c.name : displayName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: selected
                                              ? FontWeight.w800
                                              : FontWeight.w600,
                                          color: selected
                                              ? scheme.primary
                                              : scheme.onSurface,
                                        ),
                                      ),
                                      const SizedBox(height: 1),
                                      Text(
                                        '$proto · ${_chainMode ? 'CHAIN' : 'NODE'}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 10,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (pingMs != null) ...[
                                  const SizedBox(width: 6),
                                  _NodePingBadge(ms: pingMs),
                                ],
                                if (selected) ...[
                                  const SizedBox(width: 6),
                                  Icon(
                                    Symbols.check_circle_rounded,
                                    size: 17,
                                    color: scheme.primary,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            const SizedBox(height: 10),
          ],
          // Subscription import row
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: widget.subUrlCtrl,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: MiliLocale.t(
                      'لینک ساب‌لینک پنل میلی…',
                      'Paste Mili subscription URL…',
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: widget.syncing ? null : widget.onImportSub,
                child: widget.syncing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(MiliLocale.t('ورود', 'Import')),
              ),
            ],
          ),
          if (widget.syncMsg != null) ...[
            const SizedBox(height: 6),
            Text(
              widget.syncMsg!,
              style: TextStyle(fontSize: 12, color: scheme.primary),
            ),
          ],
        ],
      ),
    );
  }
}

class _ModePillButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ModePillButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? scheme.primary.withValues(alpha: 0.16)
              : scheme.surfaceContainerHighest.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: selected
                ? scheme.primary
                : scheme.outlineVariant.withValues(alpha: 0.45),
            width: selected ? 1.25 : 0.85,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _NodePingBadge extends StatelessWidget {
  final int ms;
  const _NodePingBadge({required this.ms});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (ms <= 0) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: scheme.error.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          '—',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            color: scheme.error,
          ),
        ),
      );
    }
    final color = ms < 500
        ? const Color(0xFF34C77B)
        : (ms < 1000 ? const Color(0xFFE8A838) : scheme.error);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        '$ms ms',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }
}
