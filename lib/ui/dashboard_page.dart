import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/bento_size.dart';
import '../models/settings.dart';
import '../platform_support.dart';
import '../services/easy_mode.dart';
import '../services/my_ip.dart';
import '../services/vpn_channel.dart';
import '../services/xray_config.dart';
import '../state/app_state.dart';
import 'about_page.dart';
import 'aether_settings_page.dart';
import 'bettbox_widgets.dart';
import 'cf_accounts_page.dart';
import 'chain_proxies_page.dart';
import 'config_view_page.dart';
import 'country_flag.dart';
import 'dashboard_tools.dart';
import 'engine_capabilities.dart';
import 'dns_page.dart';
import 'engine_page.dart';
import 'exit_locations_page.dart';
import 'expressive.dart';
import 'format.dart';
import 'fragments_page.dart';
import 'interface_settings_page.dart';
import 'log_page.dart';
import 'm3e_shapes.dart';
import 'mili_i18n.dart';
import 'region_picker.dart';
import 'staggered_bento_grid.dart';
import 'theme.dart';
import 'mili_toolbox_page.dart';
import 'windows_tunnel_page.dart';
import 'noises_page.dart';
import 'per_app_page.dart';
import 'routing_page.dart';
import 'settings_page.dart';
import 'tor_bridges_page.dart';
import 'update_sheet.dart';

/// The expressive Bento dashboard.
///
/// Cards are real modules, not static decoration: each one opens a working tool
/// or inspector. The edit mode adds widget-board wobble, drag-and-drop ordering
/// and 1x1 / 2x1 / 2x2 footprints persisted through DeviceSettings.
class ExpressiveDashboardTab extends StatefulWidget {
  final VoidCallback onOpenScanner;
  final VoidCallback onOpenSettings;
  final VoidCallback onManageNodes;

  const ExpressiveDashboardTab({
    super.key,
    required this.onOpenScanner,
    required this.onOpenSettings,
    required this.onManageNodes,
  });

  @override
  State<ExpressiveDashboardTab> createState() => _ExpressiveDashboardTabState();
}

class _ExpressiveDashboardTabState extends State<ExpressiveDashboardTab> {
  Timer? _ticker;
  final List<double> _speedHistory = List<double>.filled(24, 0, growable: true);
  int _chartRevision = 0;
  bool _editMode = false;

  @override
  void initState() {
    super.initState();
    QuickSettingsStore.load();
    var tickCount = 0;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      tickCount++;
      final state = AppScope.read(context);
      final speed = (state.downSpeed + state.upSpeed).toDouble();
      if (tickCount.isOdd) {
        _speedHistory.add(speed);
        if (_speedHistory.length > 24) _speedHistory.removeAt(0);
        _chartRevision++;
      }
      if (state.isConnected ||
          speed > 0 ||
          _speedHistory.any((value) => value > 0)) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String _modeName(ConnectionMode mode) => switch (mode) {
    ConnectionMode.worker => MiliLocale.t('ورکر', 'Worker'),
    ConnectionMode.warp => 'WARP',
    ConnectionMode.masque => 'MASQUE',
    ConnectionMode.serverless => MiliLocale.t('سرورلس', 'Serverless'),
    ConnectionMode.psiphon => MiliLocale.t('سایفون', 'Psiphon'),
    ConnectionMode.tor => MiliLocale.t('تور', 'Tor'),
    ConnectionMode.node => MiliLocale.t('نود مستقیم', 'Direct node'),
  };

  String _protocolLabel(String protocol) => switch (protocol) {
    'vless_xhttp' => 'XHTTP',
    'trojan_ws' => 'Trojan',
    'shadowsocks_ws' => 'SS',
    'mili_swarm' => 'Swarm',
    _ => 'VLESS',
  };

  String _exitLabel(AppState state) {
    if (state.isClashLike || state.isAether || state.mode == ConnectionMode.node) {
      return state.activeNodeTitle;
    }
    if (state.mode == ConnectionMode.worker && state.selected != null) {
      final deployment = state.selected!;
      return deployment.deployment.customDomain ?? deployment.deployment.host;
    }
    return switch (state.exitNode) {
      ExitNode.worker => MiliLocale.t('مستقیم', 'Direct'),
      ExitNode.chain => state.exitChain?.name ?? MiliLocale.t('زنجیره', 'Chain'),
      ExitNode.psiphon => 'Psiphon',
      ExitNode.tor => 'Tor',
      ExitNode.masque => 'MASQUE',
      ExitNode.warp => 'WARP',
    };
  }

  void _setSize(BuildContext context, AppState state, String id) {
    final scheme = Theme.of(context).colorScheme;
    final current = BentoSize.parse(state.device.dashboardSizes[id]);
    void save(BentoSize size) {
      final next = Map<String, String>.of(state.device.dashboardSizes)
        ..[id] = size.id;
      state.write('device.dashboard.sizes', next);
    }

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) {
        var columns = current.columns;
        var rows = current.rows;
        return StatefulBuilder(
          builder: (context, update) {
            final preview = BentoSize(columns, rows);
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      MiliLocale.t('اندازه کارت', 'Card size'),
                      style: Theme.of(context).textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      MiliLocale.t(
                        'چیدمان بنتو را دقیقاً مطابق سلیقه‌ات بساز؛ نیم‌بر و اندازه‌های اعشاری هم هست.',
                        'Shape the bento layout exactly the way you want; half steps and decimal sizes are here too.',
                      ),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 9,
                      runSpacing: 9,
                      children: [
                        for (final (size, label, ratio) in [
                          (const BentoSize(1, 1), MiliLocale.t('کوچک', 'Small'), '1 × 1'),
                          (const BentoSize(1, 2), MiliLocale.t('بلند', 'Tall'), '1 × 2'),
                          (const BentoSize(2, 1), MiliLocale.t('پهن', 'Wide'), '2 × 1'),
                          (const BentoSize(2, 2), MiliLocale.t('بزرگ', 'Large'), '2 × 2'),
                          (const BentoSize(2, 3), MiliLocale.t('قهرمان', 'Hero'), '2 × 3'),
                        ]) ...[
                          SizedBox(
                            width:
                                (MediaQuery.sizeOf(context).width - 36 - 27) /
                                3,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(18),
                              onTap: () {
                                save(size);
                                Navigator.of(context).pop();
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 220),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: current == size
                                      ? scheme.primaryContainer
                                      : scheme.surfaceContainerHigh,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: current == size
                                        ? scheme.primary
                                        : scheme.outlineVariant,
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    Container(
                                      height: 42,
                                      width: double.infinity,
                                      decoration: BoxDecoration(
                                        color: scheme.primary.withValues(
                                          alpha: current == size ? 0.20 : 0.08,
                                        ),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Center(
                                        child: Text(
                                          ratio,
                                          style: TextStyle(
                                            color: scheme.primary,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      label,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            MiliLocale.t('اندازه اعشاری', 'Decimal size'),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Text(
                          '${preview.id} · ${BentoSize.format(preview.columns)} × ${BentoSize.format(preview.rows)}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w900,
                            color: scheme.primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      MiliLocale.t(
                        'عرض (نیم‌بر × ۰٫۵)',
                        'Width (half steps × 0.5)',
                      ),
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Slider(
                      value: columns,
                      min: BentoSize.minColumns,
                      max: BentoSize.maxColumns,
                      divisions: 6,
                      label: BentoSize.format(columns),
                      onChanged: (value) => update(() => columns = value),
                    ),
                    Text(
                      MiliLocale.t('ارتفاع', 'Height'),
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Slider(
                      value: rows,
                      min: BentoSize.minRows,
                      max: BentoSize.maxRows,
                      divisions: 10,
                      label: BentoSize.format(rows),
                      onChanged: (value) => update(() => rows = value),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => update(() {
                              columns = BentoSize.presets.first.columns;
                              rows = BentoSize.presets.first.rows;
                            }),
                            child: Text(MiliLocale.t('بازنشانی', 'Reset')),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: FilledButton(
                            onPressed: () {
                              save(preview);
                              Navigator.of(context).pop();
                            },
                            child: Text(
                              MiliLocale.t('اعمال اندازه', 'Apply size'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _moveCard(AppState state, String from, String to) {
    if (from == to) return;
    final cards = List<String>.of(state.device.dashboardCards);
    if (!cards.contains(from) || !cards.contains(to)) return;
    cards.remove(from);
    cards.insert(cards.indexOf(to), from);
    HapticFeedback.mediumImpact();
    state.write('device.dashboard.cards', cards);
  }

  void _hideCard(AppState state, String id) {
    HapticFeedback.mediumImpact();
    final cards = List<String>.of(state.device.dashboardCards)..remove(id);
    state.write('device.dashboard.cards', cards);
  }

  void _addCard(AppState state, String id) {
    if (state.device.dashboardCards.contains(id)) return;
    HapticFeedback.selectionClick();
    state.write('device.dashboard.cards', [...state.device.dashboardCards, id]);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final connected = state.isConnected;
    final busy = state.isBusy;
    final failed =
        state.status == VpnStatus.disconnected && state.error != null;
    final cards = state.device.dashboardCards;
    final hidden = DeviceSettings.dashboardCardIds
        .where((id) => !cards.contains(id))
        .toList();

    return ListView(
      padding: EdgeInsets.fromLTRB(16, miliHomeTopInset(context) + 8, 16, 108),
      children: [
        const UpdateBanner(),
        if (state.needsReconnect)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            child: BentoSurface(
              highlight: true,
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  BentoIcon(Symbols.sync_rounded, filled: true),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      MiliLocale.t(
                        'تنظیمات تغییر کرده؛ برای اعمال دوباره وصل شوید.',
                        'Settings changed; reconnect to apply them.',
                      ),
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: state.isBusy ? null : state.reconnect,
                    child: Text(MiliLocale.t('اعمال', 'Apply')),
                  ),
                ],
              ),
            ),
          ),
        _DashboardHeading(
          editMode: _editMode,
          connected: connected,
          onEdit: () => setState(() => _editMode = !_editMode),
        ),
        if (_editMode) ...[
          _EditToolbar(
            onAdd: hidden.isEmpty
                ? null
                : () => _showCardsSheet(context, state),
            onReset: () {
              state.write(
                'device.dashboard.cards',
                DeviceSettings.defaultDashboardCards,
              );
              state.write(
                'device.dashboard.sizes',
                DeviceSettings.defaultDashboardSizes,
              );
            },
            onDone: () => setState(() => _editMode = false),
          ),
          const SizedBox(height: 12),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final design = MiliDesignTheme.of(context);
            final width = constraints.maxWidth;
            final half = (width - kBentoGap) / 2;

            // Keep the hero connection card as a flexible-height full-width
            // top block when it sits first and spans both columns, so dynamic
            // errors or slide-to-connect controls never clip.
            Widget? heroWidget;
            final gridCards = <String>[];
            for (var i = 0; i < cards.length; i++) {
              final id = cards[i];
              final bento = BentoSize.parse(state.device.dashboardSizes[id]);
              if (i == 0 && id == 'connection' && bento.columns > 1.25) {
                final heroCard = _buildCard(
                  context,
                  state,
                  id,
                  compact: false,
                  size: BentoSize(2.0, bento.rows),
                );
                heroWidget = _BentoEditSlot(
                  key: ValueKey(id),
                  id: id,
                  width: width,
                  editing: _editMode,
                  animate: state.motionEnabled.value,
                  onMove: (from) => _moveCard(state, from, id),
                  onResize: () => _setSize(context, state, id),
                  onHide: () => _hideCard(state, id),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: bento.minHeight),
                    child: heroCard,
                  ),
                );
              } else {
                gridCards.add(id);
              }
            }

            final staggeredItems = <MiliStaggeredBentoItem>[];
            for (final id in gridCards) {
              final bento = BentoSize.parse(state.device.dashboardSizes[id]);
              final spanCols = bento.columns <= 1.25 ? 1 : 2;
              final effectiveBento = BentoSize(spanCols.toDouble(), bento.rows);
              final cardWidth = spanCols == 1 ? half : width;
              final cardHeight = bento.minHeight;
              final cardWidget = _buildCard(
                context,
                state,
                id,
                compact: spanCols == 1,
                size: effectiveBento,
              );
              final framedChild = SizedBox(
                width: cardWidth,
                height: cardHeight,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(design.cardRadius),
                  child: cardWidget,
                ),
              );
              staggeredItems.add(
                MiliStaggeredBentoItem(
                  id: id,
                  spanCols: spanCols,
                  height: cardHeight,
                  child: _BentoEditSlot(
                    key: ValueKey(id),
                    id: id,
                    width: cardWidth,
                    editing: _editMode,
                    animate: state.motionEnabled.value,
                    onMove: (from) => _moveCard(state, from, id),
                    onResize: () => _setSize(context, state, id),
                    onHide: () => _hideCard(state, id),
                    child: framedChild,
                  ),
                ),
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (heroWidget != null) ...[
                  heroWidget,
                  if (staggeredItems.isNotEmpty) const SizedBox(height: kBentoGap),
                ],
                if (staggeredItems.isNotEmpty)
                  MiliStaggeredBentoGrid(
                    items: staggeredItems,
                    gap: kBentoGap,
                    animate: state.motionEnabled.value,
                  ),
                if (_editMode && hidden.isNotEmpty) ...[
                  const SizedBox(height: kBentoGap),
                  Wrap(
                    spacing: kBentoGap,
                    runSpacing: kBentoGap,
                    children: [
                      for (final id in hidden)
                        SizedBox(
                          width: half,
                          child: _HiddenCardSlot(
                            id: id,
                            onAdd: () => _addCard(state, id),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        _DashboardFooter(
          connected: connected,
          busy: busy,
          failed: failed,
          onManageNodes: widget.onManageNodes,
          onSettings: widget.onOpenSettings,
        ),
      ],
    );
  }

  Widget _buildCard(
    BuildContext context,
    AppState state,
    String id, {
    required bool compact,
    required BentoSize size,
  }) {
    return switch (id) {
      'connection' => _ConnectionCard(
        state: state,
        compact: compact,
        modeName: _modeName,
        protocolLabel: _protocolLabel,
        exitLabel: _exitLabel,
        onManageNodes: widget.onManageNodes,
      ),
      'speed' => _SpeedCard(
        state: state,
        compact: compact,
        history: _speedHistory,
        revision: _chartRevision,
      ),
      'quota' => _QuotaCard(state: state, compact: compact),
      'network' => _NetworkCard(state: state, compact: compact),
      'quick' => _QuickCard(state: state, compact: compact),
      'toolbox' => _ToolboxCard(
        state: state,
        compact: compact,
        size: size,
        onOpenScanner: widget.onOpenScanner,
      ),
      'engine' => _InfoCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        value: state.isAether
            ? 'Aether'
            : state.isConcord
            ? 'Concord'
            : (state.isMihomo ? 'Mihomo' : 'Xray'),
        detail: state.isAether
            ? 'MASQUE · ${state.device.aetherPreset.toUpperCase()}'
            : state.isConcord
            ? MiliLocale.t(
                '${state.concordSubscriptions.length} اشتراک · Rust',
                '${state.concordSubscriptions.length} subs · Rust',
              )
            : state.isMihomo
            ? MiliLocale.t(
                '${state.mihomoSubscriptions.length} اشتراک',
                '${state.mihomoSubscriptions.length} subscriptions',
              )
            : MiliLocale.t('Worker · WARP · MASQUE', 'Worker · WARP · MASQUE'),
        onTap: () => _openPage(const EngineSettingsPage()),
      ),
      'cleanIps' => _InfoCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        value: MiliLocale.t(
          '${state.vless.cleanIps.length} آی‌پی',
          '${state.vless.cleanIps.length} IPs',
        ),
        detail: state.vless.cleanIps.isEmpty
            ? MiliLocale.t('لیست خالی است', 'List is empty')
            : state.vless.cleanIps.take(2).join(' · '),
        onTap: widget.onOpenScanner,
      ),
      'proxyIps' => _InfoCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        value: MiliLocale.t(
          '${state.vless.proxyIps.length} آی‌پی',
          '${state.vless.proxyIps.length} IPs',
        ),
        detail: state.vless.proxyIps.isEmpty
            ? MiliLocale.t('پیش‌فرض ورکر', 'Worker default')
            : state.vless.proxyIps.take(2).join(' · '),
        onTap: () => _openPage(const SettingsPage()),
      ),
      'placement' => _InfoCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        value: switch (state.vless.placement) {
          'smart' => MiliLocale.t('هوشمند', 'Smart'),
          'targeted' => MiliLocale.t('منطقه‌ای', 'Targeted'),
          _ => MiliLocale.t('خودکار', 'Automatic'),
        },
        detail: state.vless.placement == 'targeted'
            ? state.vless.placementRegion
            : (state.device.deployment.isEmpty
                  ? MiliLocale.t('بدون استقرار', 'No deployment')
                  : state.device.deployment),
        wide: true,
        onTap: () => _openPage(const SettingsPage()),
      ),
      'dns' => _InfoCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        value: state.profile.general.localDns,
        detail: state.profile.general.enableFakeDns
            ? MiliLocale.t('DNS فیک روشن', 'Fake DNS on')
            : state.profile.general.antiSanctionDns,
        onTap: () => _openPage(const DnsPage()),
      ),
      'routing' => _InfoCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        value: MiliLocale.t(
          '${_activeRules(state)} قانون',
          '${_activeRules(state)} rules',
        ),
        detail: MiliLocale.t(
          '${state.profile.routing.bypass.domains.length + state.profile.routing.block.domains.length} سفارشی',
          '${state.profile.routing.bypass.domains.length + state.profile.routing.block.domains.length} custom',
        ),
        onTap: () => _openPage(const RoutingHubPage()),
      ),
      'fragments' => _InfoCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        value: MiliLocale.t(
          '${state.profile.fragments.length} قطعه',
          '${state.profile.fragments.length} pieces',
        ),
        detail: MiliLocale.t('تنظیم TCP', 'TCP tuning'),
        disabled: !EngineCapabilities.supportsDashboardCard(state.engine, 'fragments'),
        disabledBadge: EngineCapabilities.dashboardCardDisabledBadge(state.engine, 'fragments'),
        onTap: () => _openPage(const FragmentsPage(section: 'serverless.')),
      ),
      'noises' => _InfoCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        value: MiliLocale.t(
          '${state.profile.udpNoises.length} پروفایل',
          '${state.profile.udpNoises.length} profiles',
        ),
        detail: MiliLocale.t('تنظیم UDP', 'UDP tuning'),
        disabled: !EngineCapabilities.supportsDashboardCard(state.engine, 'noises'),
        disabledBadge: EngineCapabilities.dashboardCardDisabledBadge(state.engine, 'noises'),
        onTap: () => _openPage(const NoisesPage(section: 'serverless.')),
      ),
      'perApp' => _InfoCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        value: switch (state.device.perAppMode) {
          PerAppMode.include => MiliLocale.t('انتخابی', 'Selected'),
          PerAppMode.exclude => MiliLocale.t('استثنا', 'Excluded'),
          PerAppMode.off => MiliLocale.t('همه برنامه‌ها', 'All apps'),
        },
        detail: MiliLocale.t(
          '${state.device.perAppApps.length} برنامه',
          '${state.device.perAppApps.length} apps',
        ),
        onTap: () => _openPage(const PerAppPage()),
      ),
      'chains' => _InfoCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        value: MiliLocale.t(
          '${state.profile.chains.length} کانفیگ',
          '${state.profile.chains.length} configs',
        ),
        detail: MiliLocale.t('خروج زنجیره‌ای', 'Chained exit'),
        onTap: () => _openPage(const ChainProxiesPage()),
      ),
      'cloudflare' => _InfoCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        value: MiliLocale.t(
          '${state.cfAccounts.length} حساب',
          '${state.cfAccounts.length} accounts',
        ),
        detail: MiliLocale.t(
          '${state.deployments.length} استقرار',
          '${state.deployments.length} deployments',
        ),
        onTap: () => _openPage(const CfAccountsPage()),
      ),
      'tor' => _InfoCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        value: torBridges[state.device.torBridge] ?? 'Tor',
        detail: state.profile.tor.bridges.isEmpty
            ? MiliLocale.t('بریج سفارشی ندارید', 'No custom bridges')
            : MiliLocale.t(
                '${state.profile.tor.bridges.length} بریج',
                '${state.profile.tor.bridges.length} bridges',
              ),
        disabled: !EngineCapabilities.supportsDashboardCard(state.engine, 'tor'),
        disabledBadge: EngineCapabilities.dashboardCardDisabledBadge(state.engine, 'tor'),
        onTap: () => _openPage(const TorBridgesPage()),
      ),
      'appearance' => _InfoCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        value: state.device.themeColor,
        detail: '${state.device.themeMode} · ${state.device.fontFamily}',
        onTap: () => _openPage(const InterfaceSettingsPage()),
      ),
      'scanner' => _InfoCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        value: MiliLocale.t('کشوری', 'By country'),
        detail: MiliLocale.t('پینگ و Clean IP', 'Ping & Clean IP'),
        onTap: widget.onOpenScanner,
      ),
      'logs' => _ShortcutCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        detail: MiliLocale.t('مشاهده خروجی هسته', 'View core output'),
        onTap: () => _openPage(const LogPage()),
      ),
      'config' => _ShortcutCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        detail: MiliLocale.t('پیش‌نمایش JSON', 'Preview JSON'),
        onTap: () => _openPage(const ConfigViewPage()),
      ),
      'about' => _ShortcutCard(
        title: _cardMeta(id).$1,
        icon: _cardMeta(id).$2,
        detail: MiliLocale.t('نسخه و بروزرسانی', 'Version & updates'),
        onTap: () => _openPage(const AboutPage()),
      ),
      _ => const SizedBox.shrink(),
    };
  }

  int _activeRules(AppState state) {
    final routing = state.profile.routing;
    return routing.bypass.presets.values.where((v) => v).length +
        routing.sanctionBypass.presets.values.where((v) => v).length +
        routing.block.presets.values.where((v) => v).length;
  }

  void _openPage(Widget page) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  Future<void> _showCardsSheet(BuildContext context, AppState state) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _DashboardCardsSheet(state: state),
    );
  }
}

class _DashboardHeading extends StatelessWidget {
  final bool editMode;
  final bool connected;
  final VoidCallback onEdit;

  const _DashboardHeading({
    required this.editMode,
    required this.connected,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(4, 2, 2, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      editMode
                          ? MiliLocale.t('ویرایش چیدمان', 'Edit layout')
                          : MiliLocale.t('داشبورد', 'Dashboard'),
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(width: 8),
                    BentoTag(
                      connected
                          ? MiliLocale.t('زنده', 'Live')
                          : MiliLocale.t('آفلاین', 'Offline'),
                      icon: Symbols.circle,
                      filled: connected,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  editMode
                      ? MiliLocale.t(
                          'کارت‌ها را بکشید، اندازه را عوض کنید یا پنهان کنید',
                          'Drag cards, resize them or hide them',
                        )
                      : MiliLocale.t(
                          'ابزارهای واقعی، یک لمس با شما فاصله دارند',
                          'Real tools, one tap away',
                        ),
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (editMode)
            FilledButton.tonalIcon(
              onPressed: onEdit,
              icon: const Icon(Symbols.check_rounded, size: 17),
              label: Text(MiliLocale.t('ذخیره', 'Save')),
            )
          else
            Material(
              color: scheme.primaryContainer.withValues(alpha: 0.7),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: scheme.primary.withValues(alpha: 0.22)),
              ),
              child: IconButton(
                tooltip: MiliLocale.t('ویرایش داشبورد', 'Edit dashboard'),
                onPressed: onEdit,
                icon: Icon(
                  Symbols.dashboard_customize_rounded,
                  size: 21,
                  color: scheme.primary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _EditToolbar extends StatelessWidget {
  final VoidCallback? onAdd;
  final VoidCallback onReset;
  final VoidCallback onDone;

  const _EditToolbar({
    required this.onAdd,
    required this.onReset,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return BentoSurface(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          BentoIcon(
            Symbols.vibration_rounded,
            box: 34,
            size: 17,
            color: scheme.primary,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              MiliLocale.t(
                'برای جابه‌جایی، کارت را نگه دارید',
                'Hold a card to move it',
              ),
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: MiliLocale.t('افزودن یا حذف کارت', 'Add or remove cards'),
            onPressed: onAdd,
            icon: const Icon(Symbols.add_card_rounded, size: 20),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: MiliLocale.t('بازنشانی چیدمان', 'Reset layout'),
            onPressed: onReset,
            icon: const Icon(Symbols.restart_alt_rounded, size: 20),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: MiliLocale.t('پایان ویرایش', 'Finish editing'),
            onPressed: onDone,
            icon: const Icon(Symbols.check_circle_rounded, size: 21),
          ),
        ],
      ),
    );
  }
}

class _BentoEditSlot extends StatelessWidget {
  final String id;
  final double width;
  final bool editing;
  final bool animate;
  final ValueChanged<String> onMove;
  final VoidCallback onResize;
  final VoidCallback onHide;
  final Widget child;

  const _BentoEditSlot({
    super.key,
    required this.id,
    required this.width,
    required this.editing,
    required this.animate,
    required this.onMove,
    required this.onResize,
    required this.onHide,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (!editing) {
      return SizedBox(
        width: width,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.96, end: 1),
          duration: animate ? const Duration(milliseconds: 280) : Duration.zero,
          curve: Curves.easeOutBack,
          builder: (context, value, child) =>
              Transform.scale(scale: value, child: child),
          child: child,
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      child: DragTarget<String>(
        onWillAcceptWithDetails: (details) => details.data != id,
        onAcceptWithDetails: (details) => onMove(details.data),
        builder: (context, candidates, rejected) {
          final hovering = candidates.isNotEmpty;
          return LongPressDraggable<String>(
            data: id,
            hapticFeedbackOnStart: true,
            feedback: Material(
              color: Colors.transparent,
              child: SizedBox(
                width: width,
                child: Opacity(opacity: 0.94, child: child),
              ),
            ),
            childWhenDragging: Opacity(opacity: 0.22, child: child),
            child: _Wiggle(
              animate: animate,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.all(1.5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(kBentoRadius + 2),
                  border: Border.all(
                    color: hovering
                        ? scheme.primary
                        : scheme.primary.withValues(alpha: 0.30),
                    width: hovering ? 2 : 1,
                  ),
                ),
                child: Stack(
                  children: [
                    AbsorbPointer(child: child),
                    PositionedDirectional(
                      top: 5,
                      start: 5,
                      child: Material(
                        color: scheme.surfaceContainerHigh.withValues(
                          alpha: 0.94,
                        ),
                        shape: const CircleBorder(),
                        child: IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: MiliLocale.t('پنهان کردن کارت', 'Hide card'),
                          onPressed: onHide,
                          icon: Icon(
                            Symbols.visibility_off_rounded,
                            size: 17,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    PositionedDirectional(
                      top: 5,
                      end: 5,
                      child: Material(
                        color: scheme.primaryContainer.withValues(alpha: 0.96),
                        shape: const CircleBorder(),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Icon(
                            Symbols.drag_indicator_rounded,
                            size: 19,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                    ),
                    PositionedDirectional(
                      bottom: 7,
                      end: 7,
                      child: Material(
                        color: scheme.surfaceContainerHigh.withValues(
                          alpha: 0.96,
                        ),
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: onResize,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Symbols.aspect_ratio_rounded,
                                  size: 15,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  MiliLocale.t('اندازه', 'Resize'),
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: scheme.primary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Wiggle extends StatefulWidget {
  final Widget child;
  final bool animate;
  const _Wiggle({required this.child, required this.animate});

  @override
  State<_Wiggle> createState() => _WiggleState();
}

class _WiggleState extends State<_Wiggle> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _Wiggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.animate && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animate) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) => Transform.rotate(
        angle: math.sin(_controller.value * math.pi * 2) * 0.0028,
        child: child,
      ),
      child: widget.child,
    );
  }
}

class _HiddenCardSlot extends StatelessWidget {
  final String id;
  final VoidCallback onAdd;

  const _HiddenCardSlot({required this.id, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final meta = _cardMeta(id);
    return SizedBox(
      height: 122,
      child: InkWell(
        borderRadius: BorderRadius.circular(kBentoRadius),
        onTap: onAdd,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(kBentoRadius),
            border: Border.all(color: scheme.outlineVariant, width: 1),
            color: scheme.surfaceContainerLow.withValues(alpha: 0.45),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(meta.$2, size: 25, color: scheme.onSurfaceVariant),
              const SizedBox(height: 8),
              Text(
                meta.$1,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Symbols.add_rounded, size: 14, color: scheme.primary),
                  const SizedBox(width: 3),
                  Text(
                    MiliLocale.t('افزودن', 'Add'),
                    style: TextStyle(
                      fontSize: 9.5,
                      color: scheme.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

(String, IconData) _cardMeta(String id) => switch (id) {
  'connection' => (
    MiliLocale.t('هسته و اتصال', 'Core & connection'),
    Symbols.power_settings_new_rounded,
  ),
  'speed' => (
    MiliLocale.t('سرعت شبکه', 'Network speed'),
    Symbols.speed_rounded,
  ),
  'quota' => (
    MiliLocale.t('سهمیه ورکر', 'Worker quota'),
    Symbols.cloud_done_rounded,
  ),
  'network' => (
    MiliLocale.t('آی‌پی و DNS', 'IP & DNS'),
    Symbols.public_rounded,
  ),
  'quick' => (
    MiliLocale.t('تنظیمات سریع', 'Quick settings'),
    Symbols.bolt_rounded,
  ),
  'toolbox' => (
    MiliLocale.t('جعبه‌ابزار', 'Toolbox'),
    Symbols.construction_rounded,
  ),
  'engine' => (
    MiliLocale.t('هسته اتصال', 'Connection engine'),
    Symbols.memory_rounded,
  ),
  'cleanIps' => (
    MiliLocale.t('کلین آی‌پی', 'Clean IPs'),
    Symbols.verified_rounded,
  ),
  'proxyIps' => (
    MiliLocale.t('پروکسی آی‌پی', 'Proxy IPs'),
    Symbols.router_rounded,
  ),
  'placement' => (
    MiliLocale.t('پلیسمنت ورکر', 'Worker placement'),
    Symbols.public_rounded,
  ),
  'dns' => (MiliLocale.t('سرورهای DNS', 'DNS servers'), Symbols.dns_rounded),
  'routing' => (
    MiliLocale.t('مسیریابی و قوانین', 'Routing & rules'),
    Symbols.alt_route_rounded,
  ),
  'fragments' => (
    MiliLocale.t('فرگمنت TCP', 'TCP fragments'),
    Symbols.view_week_rounded,
  ),
  'noises' => (
    MiliLocale.t('مبهم‌سازی UDP', 'UDP obfuscation'),
    Symbols.graphic_eq_rounded,
  ),
  'perApp' => (
    MiliLocale.t('پروکسی هر برنامه', 'Per-app proxy'),
    Symbols.apps_rounded,
  ),
  'chains' => (
    MiliLocale.t('زنجیره پروکسی', 'Chain proxies'),
    Symbols.link_rounded,
  ),
  'cloudflare' => (
    MiliLocale.t('حساب‌های کلادفلر', 'Cloudflare accounts'),
    Symbols.cloud_rounded,
  ),
  'tor' => (
    MiliLocale.t('پل تور', 'Tor bridges'),
    Symbols.travel_explore_rounded,
  ),
  'appearance' => (
    MiliLocale.t('ظاهر و تم', 'Appearance'),
    Symbols.palette_rounded,
  ),
  'scanner' => (
    MiliLocale.t('اسکنر شبکه', 'Network scanner'),
    Symbols.radar_rounded,
  ),
  'logs' => (MiliLocale.t('لاگ زنده', 'Live logs'), Symbols.terminal_rounded),
  'config' => (
    MiliLocale.t('کانفیگ Xray', 'Xray config'),
    Symbols.data_object_rounded,
  ),
  'about' => (
    MiliLocale.t('درباره و بروزرسانی', 'About & updates'),
    Symbols.info_rounded,
  ),
  _ => (id, Symbols.dashboard_rounded),
};

class _DashboardCardFrame extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color? accent;
  final bool highlight;
  final bool disabled;
  final VoidCallback? onTap;
  final Widget child;
  final Widget? action;

  const _DashboardCardFrame({
    required this.title,
    required this.icon,
    required this.child,
    // ignore: unused_element_parameter
    this.accent,
    // ignore: unused_element_parameter
    this.highlight = false,
    this.disabled = false,
    this.onTap,
    this.action,
  });

  Color _expressiveTone(MiliDesignTheme design) {
    if (accent != null) return accent!;
    final tones = [
      design.toneIndigo,
      design.toneTeal,
      design.tonePlum,
      design.toneSage,
      design.toneTerracotta,
      design.toneSlate,
    ];
    return tones[title.hashCode.abs() % tones.length];
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);
    final tone = design.isExpressive ? _expressiveTone(design) : accent;
    final iconColor = design.isExpressive
        ? tone!
        : (highlight ? (accent ?? scheme.primary) : scheme.onSurfaceVariant);

    return BentoSurface(
      onTap: disabled ? null : onTap,
      highlight: highlight && !disabled,
      disabled: disabled,
      accent: tone,
      padding: const EdgeInsets.fromLTRB(15, 13, 15, 15),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (design.isExpressive && !disabled)
            PositionedDirectional(
              end: -10,
              bottom: -12,
              child: IgnorePointer(
                child: Transform.rotate(
                  angle: -0.18,
                  child: Icon(
                    icon,
                    size: 64,
                    color: tone!.withValues(alpha: 0.07),
                  ),
                ),
              ),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (design.isExpressive) ...[
                    M3eShapeBadge(
                      shape: design.iconShape,
                      size: 28,
                      backgroundColor: tone!.withValues(alpha: 0.16),
                      child: Icon(icon, size: 15, color: iconColor),
                    ),
                    const SizedBox(width: 8),
                  ] else ...[
                    Icon(icon, size: 16, color: iconColor),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (action != null) action!,
                ],
              ),
              const SizedBox(height: 11),
              child,
            ],
          ),
        ],
      ),
    );
  }
}

/// A compact data card for settings whose value is worth seeing on the board.
class _InfoCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final String value;
  final String detail;
  final VoidCallback onTap;
  final bool wide;
  final bool disabled;
  final String? disabledBadge;

  const _InfoCard({
    required this.title,
    required this.icon,
    required this.value,
    required this.detail,
    required this.onTap,
    this.wide = false,
    this.disabled = false,
    this.disabledBadge,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _DashboardCardFrame(
      title: title,
      icon: icon,
      disabled: disabled,
      onTap: disabled ? null : onTap,
      action: disabled && disabledBadge != null
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                disabledBadge!,
                style: TextStyle(
                  fontSize: 8.5,
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            )
          : Icon(
              Directionality.of(context) == TextDirection.rtl
                  ? Symbols.chevron_left_rounded
                  : Symbols.chevron_right_rounded,
              size: 17,
              color: scheme.onSurfaceVariant,
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: wide ? 20 : 17,
              height: 1.15,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.35,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            detail,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 9.5,
              height: 1.35,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// A compact one-tap destination card for pages that have no headline value.
class _ShortcutCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final String detail;
  final VoidCallback onTap;

  const _ShortcutCard({
    required this.title,
    required this.icon,
    required this.detail,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _DashboardCardFrame(
      title: title,
      icon: icon,
      onTap: onTap,
      action: Icon(
        Symbols.arrow_outward_rounded,
        size: 16,
        color: scheme.primary,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            detail,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              height: 1.4,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            MiliLocale.t('باز کردن', 'Open'),
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: scheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  final AppState state;
  final bool compact;
  final String Function(ConnectionMode) modeName;
  final String Function(String) protocolLabel;
  final String Function(AppState) exitLabel;
  final VoidCallback onManageNodes;

  const _ConnectionCard({
    required this.state,
    required this.compact,
    required this.modeName,
    required this.protocolLabel,
    required this.exitLabel,
    required this.onManageNodes,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final connected = state.isConnected;
    final busy = state.isBusy;
    final elapsed = state.connectedAt == null
        ? MiliLocale.t('آماده اتصال', 'Ready to connect')
        : formatDuration(DateTime.now().difference(state.connectedAt!));
    final mode = state.isAether
        ? 'Aether · ${state.device.aetherPreset.toUpperCase()}'
        : state.isConcord
        ? 'Concord · ${state.concordSubscriptions.length} ${MiliLocale.t('اشتراک', 'subs')}'
        : state.isMihomo
        ? 'Mihomo · ${state.mihomoSubscriptions.length} ${MiliLocale.t('اشتراک', 'subs')}'
        : state.mode == ConnectionMode.node
        ? '${state.activeCoreLabel} · ${state.activeNodeProtocol}'
        : state.mode == ConnectionMode.worker
        ? '${modeName(state.mode)} · ${protocolLabel(state.device.workerProtocol)}'
        : modeName(state.mode);
    void openEngine() => Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const EngineSettingsPage()));

    return BentoSurface(
      highlight: connected,
      accent: connected ? scheme.primary : null,
      onTap: state.isClashLike
          ? openEngine
          : () => openCoreStatusSheet(context, onManageNodes: onManageNodes),
      padding: const EdgeInsets.all(17),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              BentoIcon(
                connected
                    ? Symbols.verified_user_rounded
                    : Symbols.shield_rounded,
                filled: connected,
                box: 40,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      state.isAether
                          ? MiliLocale.t('هسته Aether', 'Aether core')
                          : state.isConcord
                          ? MiliLocale.t('هسته Concord', 'Concord core')
                          : state.isMihomo
                          ? MiliLocale.t('هسته Mihomo', 'Mihomo core')
                          : MiliLocale.t('هسته و اتصال', 'Core & connection'),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      connected
                          ? MiliLocale.t('محافظت فعال', 'Protection on')
                          : (state.status == VpnStatus.connecting
                                ? MiliLocale.t('در حال اتصال…', 'Connecting…')
                                : MiliLocale.t('آماده', 'Ready')),
                      style: TextStyle(
                        fontSize: 10,
                        color: connected
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: MiliLocale.t('وضعیت هسته', 'Core status'),
                onPressed: state.isClashLike
                    ? openEngine
                    : () => openCoreStatusSheet(
                        context,
                        onManageNodes: onManageNodes,
                      ),
                icon: const Icon(Symbols.memory_rounded, size: 21),
              ),
            ],
          ),
          SizedBox(height: compact ? 10 : 14),
          // The desktop builds carry everything except the tunnel; say so where the connect
          // button is, instead of failing when it is pressed.
          if (isDesktopPlatform) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: scheme.tertiary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: scheme.tertiary.withValues(alpha: 0.30),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Symbols.computer_rounded,
                    size: 17,
                    color: scheme.tertiary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      MiliLocale.t(
                        'ویندوز موتورهای خودش را دارد: Xray کارت MiliConfig را می‌سازد، Tor به‌صورت tor.exe نیتیو با پل‌ها اجرا می‌شود و Mihomo مانند NekoBox و Throne کارت MiliMihomo را می‌گیرد؛ تونل کل سیستم است و اگر کارتی ساخته نشود، پروکسی سیستم روشن می‌شود. «بررسی تونل ویندوز» دقیقاً می‌گوید کدام‌یک فعال است.',
                        'Windows runs its own engines: Xray creates the MiliConfig adapter, Tor runs as a native tor.exe with bridges, and Mihomo takes the MiliMihomo adapter the way NekoBox and Throne do. The result is a whole-system tunnel; if no adapter can be created, the system proxy is used. "Windows tunnel checks" says which one is active.',
                      ),
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.35,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (defaultTargetPlatform == TargetPlatform.windows)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: () => showWindowsTunnelPage(context),
                  icon: const Icon(Symbols.monitor_heart_rounded, size: 18),
                  label: Text(
                    MiliLocale.t('بررسی تونل ویندوز', 'Windows tunnel checks'),
                  ),
                ),
              ),
            const SizedBox(height: 12),
          ],
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      switch (state.status) {
                        VpnStatus.connected => MiliLocale.t(
                          'متصل',
                          'Connected',
                        ),
                        VpnStatus.connecting => MiliLocale.t(
                          'در حال اتصال',
                          'Connecting',
                        ),
                        VpnStatus.disconnecting => MiliLocale.t(
                          'در حال قطع',
                          'Disconnecting',
                        ),
                        VpnStatus.disconnected =>
                          state.error != null
                              ? MiliLocale.t('خطا', 'Failed')
                              : MiliLocale.t('متوقف', 'Stopped'),
                      },
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontSize: compact ? 23 : 29,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.8,
                        color: connected
                            ? scheme.primary
                            : (state.error != null
                                  ? scheme.error
                                  : scheme.onSurface),
                      ),
                    ),
                    Text(
                      connected
                          ? elapsed
                          : state.easyRunning
                          ? '${MiliLocale.t(state.easyStage.fa, state.easyStage.en)}${state.easyDetail.isEmpty ? '' : ' · ${state.easyDetail}'}'
                          : state.status == VpnStatus.connecting
                          ? MiliLocale.t(
                              'در حال برقراری تونل — برای لغو، دکمه اتصال را لمس کنید',
                              'Connecting — tap button to cancel',
                            )
                          : (state.error ??
                                MiliLocale.t(
                                  'برای اتصال، دکمه پخش را لمس کنید',
                                  'Tap play to start your tunnel',
                                )),
                      maxLines: state.error != null ? 8 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                        color: state.error != null
                            ? scheme.error
                            : scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              if (!(MiliDesignTheme.of(context).isExpressive && !compact && !isDesktopPlatform)) ...[
                const SizedBox(width: 10),
                _AnimatedConnectOrb(
                  connected: connected,
                  busy: busy,
                  compact: compact,
                  motionEnabled: state.device.motionEnabled,
                  onTap: () {
                    if (state.status == VpnStatus.disconnecting) return;
                    HapticFeedback.mediumImpact();
                    state.toggle();
                  },
                ),
              ],
            ],
          ),
          if (MiliDesignTheme.of(context).isExpressive && !compact && !isDesktopPlatform) ...[
            const SizedBox(height: 12),
            MiliSlideToConnectBar(
              connected: connected,
              busy: busy,
              canCancel: state.status == VpnStatus.connecting,
              pingMs: state.pingMs,
              onToggle: state.toggle,
            ),
          ],
          if (connected &&
              (MiliDesignTheme.of(context).showSpeedUnderConnect ||
                  MiliDesignTheme.of(context).showTimerUnderConnect)) ...[
            const SizedBox(height: 10),
            Builder(
              builder: (context) {
                final design = MiliDesignTheme.of(context);
                final ms = state.pingMs;
                final waveColor = !design.pingColoredWave || ms == null || ms <= 0
                    ? scheme.primary
                    : (ms < 500
                          ? const Color(0xFF34C77B)
                          : (ms < 1000
                                ? const Color(0xFFE8A838)
                                : const Color(0xFFE0645C)));
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                  decoration: BoxDecoration(
                    color: design.insetBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: design.cardBorder, width: 0.8),
                  ),
                  child: Row(
                    children: [
                      if (design.showSpeedUnderConnect) ...[
                        Icon(Symbols.arrow_downward_rounded, size: 13, color: waveColor),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            '${formatBytes(state.downSpeed)}/s',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: scheme.onSurface,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(Symbols.arrow_upward_rounded, size: 13, color: scheme.onSurfaceVariant),
                        const SizedBox(width: 2),
                        Flexible(
                          child: Text(
                            '${formatBytes(state.upSpeed)}/s',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurfaceVariant,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(width: 6),
                      Expanded(
                        child: M3eWavyLine(
                          color: waveColor.withValues(alpha: 0.65),
                          amplitude: 2.2,
                          wavelength: 18,
                          strokeWidth: 1.8,
                          height: 12,
                        ),
                      ),
                      if (design.showTimerUnderConnect) ...[
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            elapsed,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: waveColor,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ],
          const SizedBox(height: 12),
          Material(
            color: MiliDesignTheme.of(context).insetBg,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => _showQuickRouteSheet(
                context,
                state,
                onOpenNodesHub: onManageNodes,
              ),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(11, 9, 9, 9),
                child: Row(
                  children: [
                    Icon(Symbols.hub_rounded, size: 18, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            state.isAether
                                ? MiliLocale.t(
                                    'تنظیمات و پریست‌های Aether',
                                    'Aether presets & settings',
                                  )
                                : state.isClashLike
                                ? state.activeNodeTitle
                                : exitLabel(state),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            state.isClashLike
                                ? mode
                                : '$mode · ${state.pingMs == null ? MiliLocale.t('پینگ نشده', 'Not tested') : '${state.pingMs} ms'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 9.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    BentoTag(
                      state.isClashLike
                          ? MiliLocale.t('مدیریت', 'Manage')
                          : MiliLocale.t('تغییر نود', 'Change node'),
                      icon: Symbols.expand_more_rounded,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (!compact) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                BettboxChip(
                  icon: Symbols.vpn_lock_rounded,
                  label: state.device.appMode == AppMode.vpn
                      ? 'VPN'
                      : MiliLocale.t('پروکسی', 'Proxy'),
                  active: state.device.appMode == AppMode.vpn,
                  onTap: state.isBusy
                      ? null
                      : () => state.setAppMode(
                          state.device.appMode == AppMode.vpn
                              ? AppMode.proxy
                              : AppMode.vpn,
                        ),
                ),
                if (state.isClashLike)
                  BettboxChip(
                    icon: Symbols.alt_route_rounded,
                    label: state.multiNodeRoutingEnabled
                        ? MiliLocale.t('مسیر چندنوده: روشن', 'Multi-Node: ON')
                        : MiliLocale.t('مسیر چندنوده: خاموش', 'Multi-Node: OFF'),
                    active: state.multiNodeRoutingEnabled,
                    onTap: state.isBusy
                        ? null
                        : () => state.setMultiNodeRoutingEnabled(
                            !state.multiNodeRoutingEnabled,
                          ),
                  )
                else ...[
                  if (state.hasModeOption)
                    BettboxChip(
                      icon: Symbols.instant_mix_rounded,
                      label: '${MiliLocale.t('حالت', 'Mode')}: ${state.activeModeLabel}',
                      active: state.mode == ConnectionMode.serverless ||
                          state.mode == ConnectionMode.tor ||
                          state.isDpiVariantActive,
                      onTap: onManageNodes,
                    ),
                  BettboxChip(
                    icon: Symbols.exit_to_app_rounded,
                    label: state.mode == ConnectionMode.node
                        ? (state.selectedXraySubNode != null
                            ? MiliLocale.t('نود ساب', 'Sub node')
                            : MiliLocale.t('نود مستقیم', 'Direct node'))
                        : (state.mode == ConnectionMode.serverless &&
                              state.serverlessMode == ServerlessMode.dns)
                        ? MiliLocale.t('DNS مستقیم', 'Direct DNS')
                        : switch (state.exitNode) {
                            ExitNode.worker => MiliLocale.t('خروجی: مستقیم', 'Exit: Direct'),
                            ExitNode.chain => MiliLocale.t('خروجی: زنجیره', 'Exit: Chain'),
                            ExitNode.psiphon => 'Psiphon',
                            ExitNode.tor => 'Tor',
                            ExitNode.masque => 'MASQUE',
                            ExitNode.warp => 'WARP',
                          },
                    onTap: onManageNodes,
                  ),
                ],
                BettboxChip(
                  icon: Symbols.network_ping_rounded,
                  label: state.pinging
                      ? '…'
                      : (state.pingMs == null
                            ? MiliLocale.t('تست پینگ', 'Test ping')
                            : (state.pingMs! > 0
                                  ? '${state.pingMs} ms'
                                  : MiliLocale.t('تست مجدد', 'Retry ping'))),
                  active: state.pingMs != null && (state.pingMs ?? -1) > 0,
                  // A desktop build can measure the node itself before connecting, which
                  // is what this chip is for; Android needs the running tunnel.
                  onTap: state.pinging ? null : state.testPing,
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Easy mode is a button, not a setting: pressing it runs the smart engine,
            // which measures the routes, connects to the best one and verifies the exit.
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: busy || state.easyRunning || connected
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        state.easyConnect();
                      },
                icon: Icon(
                  state.easyRunning
                      ? Symbols.hourglass_top_rounded
                      : Symbols.auto_awesome_rounded,
                  size: 18,
                ),
                label: Text(
                  MiliLocale.t(
                    'اتصال هوشمند · حالت آسان',
                    'Smart connect · Easy mode',
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SpeedCard extends StatelessWidget {
  final AppState state;
  final bool compact;
  final List<double> history;
  final int revision;

  const _SpeedCard({
    required this.state,
    required this.compact,
    required this.history,
    required this.revision,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _DashboardCardFrame(
      title: MiliLocale.t('سرعت شبکه', 'Network speed'),
      icon: Symbols.speed_rounded,
      onTap: () => openSpeedTestSheet(context),
      action: Icon(
        Symbols.open_in_new_rounded,
        size: 15,
        color: scheme.onSurfaceVariant,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Symbols.arrow_downward_rounded,
                size: compact ? 15 : 18,
                color: scheme.primary,
              ),
              const SizedBox(width: 3),
              Flexible(
                child: Text(
                  '${formatBytes(state.downSpeed)}/s',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compact ? 18 : 23,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.5,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const Spacer(),
              Icon(
                Symbols.arrow_upward_rounded,
                size: 14,
                color: scheme.tertiary,
              ),
              const SizedBox(width: 2),
              Text(
                formatBytes(state.upSpeed),
                style: TextStyle(
                  fontSize: compact ? 9.5 : 11,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          SizedBox(height: compact ? 8 : 11),
          BettboxLineChart(
            values: List<double>.of(history),
            revision: revision,
            color: state.isConnected ? scheme.primary : scheme.tertiary,
            height: compact ? 34 : 54,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              BentoTag(
                state.isConnected
                    ? MiliLocale.t('تونل فعال', 'Tunnel live')
                    : MiliLocale.t('اتصال غیرفعال', 'Tunnel off'),
                icon: Symbols.circle,
                filled: state.isConnected,
              ),
              const Spacer(),
              Text(
                MiliLocale.t('تست کامل', 'Full test'),
                style: TextStyle(
                  fontSize: 9.5,
                  color: scheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuotaCard extends StatelessWidget {
  final AppState state;
  final bool compact;
  const _QuotaCard({required this.state, required this.compact});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final usage = state.usage;
    final total = usage?.total ?? 0;
    final ratio = (total / 100000).clamp(0.0, 1.0).toDouble();
    return _DashboardCardFrame(
      title: MiliLocale.t('سهمیه ورکر · ۲۴ ساعت', 'Worker quota · 24h'),
      icon: Symbols.cloud_done_rounded,
      onTap: () =>
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const CfAccountsPage())),
      action: IconButton(
        visualDensity: VisualDensity.compact,
        onPressed: state.loadingUsage ? null : state.refreshUsage,
        icon: state.loadingUsage
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Symbols.refresh_rounded, size: 17),
      ),
      child: usage == null
          ? Text(
              state.usageError ??
                  MiliLocale.t(
                    'برای دریافت آمار، بروزرسانی را لمس کنید',
                    'Tap refresh to load live quota',
                  ),
              style: TextStyle(
                fontSize: 11,
                color: state.usageError != null
                    ? scheme.error
                    : scheme.onSurfaceVariant,
              ),
            )
          : Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        formatCount(total),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: compact ? 19 : 24,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.5,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        MiliLocale.t(
                          'این ورکر: ${formatCount(usage.worker)}',
                          'Worker: ${formatCount(usage.worker)}',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 9.5,
                          color: scheme.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                PercentRingGauge(
                  value: ratio,
                  size: compact ? 50 : 58,
                  activeColor: ratio > 0.85 ? scheme.error : scheme.primary,
                  center: Text(
                    '${(ratio * 100).toStringAsFixed(0)}%',
                    style: TextStyle(
                      fontSize: compact ? 10 : 11,
                      fontWeight: FontWeight.w900,
                      color: ratio > 0.85 ? scheme.error : scheme.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _NetworkCard extends StatefulWidget {
  final AppState state;
  final bool compact;
  const _NetworkCard({required this.state, required this.compact});

  @override
  State<_NetworkCard> createState() => _NetworkCardState();
}

/// The exit IP is hidden by default (a glance at the dashboard should not leak
/// it); a double tap reveals it with a haptic tick, and another hides it again.
class _NetworkCardState extends State<_NetworkCard> {
  bool _revealed = false;
  bool _systemVpnActive = false;
  IpInfo? _directIp;
  bool _probingDirect = false;

  static const _maskedIp = '•••.•••.•••.•••';

  @override
  void initState() {
    super.initState();
    unawaited(_probeNetworkPresence());
  }

  @override
  void didUpdateWidget(covariant _NetworkCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.isConnected != widget.state.isConnected) {
      unawaited(_probeNetworkPresence());
    }
  }

  Future<void> _probeNetworkPresence() async {
    try {
      final ifaces = await NetworkInterface.list(
        includeLoopback: false,
        includeLinkLocal: false,
      );
      final hasTun = ifaces.any((i) {
        final n = i.name.toLowerCase();
        return n.startsWith('tun') ||
            n.startsWith('wg') ||
            n.startsWith('utun') ||
            n.startsWith('ppp') ||
            n.startsWith('ipsec');
      });
      if (mounted && hasTun != _systemVpnActive) {
        setState(() => _systemVpnActive = hasTun);
      }
    } catch (_) {}
    if (!_probingDirect && widget.state.myIps?.primary == null) {
      _probingDirect = true;
      try {
        final fetched = await fetchDirectIpInfo();
        if (mounted) setState(() => _directIp = fetched);
      } catch (_) {
      } finally {
        _probingDirect = false;
      }
    }
  }

  void _toggleReveal() {
    HapticFeedback.mediumImpact();
    setState(() => _revealed = !_revealed);
    if (_revealed && widget.state.myIps?.primary == null && _directIp == null) {
      unawaited(_probeNetworkPresence());
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final compact = widget.compact;
    final scheme = Theme.of(context).colorScheme;
    final ip = state.myIps?.primary ?? _directIp;
    final countryCode = ip?.country ?? '';
    final place = ip?.place ?? '';
    final network = ip?.network ?? '';
    final vpnDetected = state.isConnected || _systemVpnActive;

    return _DashboardCardFrame(
      title: MiliLocale.t('آی‌پی و DNS', 'IP & DNS'),
      icon: Symbols.public_rounded,
      onTap: () => openIpDnsSheet(context),
      action: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (state.pingMs != null && state.pingMs! > 0)
            GestureDetector(
              onTap: state.pinging ? null : state.testPing,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                margin: const EdgeInsetsDirectional.only(end: 4),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${state.pingMs} ms',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: scheme.primary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          if (vpnDetected)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              margin: const EdgeInsetsDirectional.only(end: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF34C77B).withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                state.isConnected
                    ? MiliLocale.t('تونل فعال', 'VPN On')
                    : MiliLocale.t('VPN سیستم', 'Sys VPN'),
                style: const TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF34C77B),
                ),
              ),
            ),
          GestureDetector(
            onTap: _toggleReveal,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Icon(
                _revealed
                    ? Symbols.visibility_off_rounded
                    : Symbols.visibility_rounded,
                size: 15,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: _toggleReveal,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CountryFlagBadge.medium(
                  countryCode: _revealed ? countryCode : '',
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _revealed
                            ? (ip?.ip ?? MiliLocale.t('در حال بررسی…', 'Checking…'))
                            : _maskedIp,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: compact ? 13 : 15,
                          fontWeight: FontWeight.w900,
                          letterSpacing: _revealed ? -0.2 : 1.4,
                          color: scheme.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _revealed
                            ? (place.isNotEmpty
                                  ? (network.isEmpty ? place : '$place · $network')
                                  : (vpnDetected
                                        ? MiliLocale.t('خروجی تونل فعال', 'Active VPN exit')
                                        : MiliLocale.t(
                                            'اتصال مستقیم',
                                            'Direct connection',
                                          )))
                            : MiliLocale.t(
                                'دوبار لمس برای نمایش آی‌پی',
                                'Double-tap to reveal IP',
                              ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 9.5, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (!compact) ...[
                  const SizedBox(width: 6),
                  FilledButton.tonalIcon(
                    onPressed: () => _showIpHealthCheckSheet(
                      context,
                      state,
                      vpnDetected: vpnDetected,
                      currentIp: ip,
                    ),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Symbols.verified_user_rounded, size: 14),
                    label: Text(
                      MiliLocale.t('سلامت IP', 'IP Health'),
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ],
            ),
            if (state.isConnected &&
                (state.runningEngine == 'mihomo' || state.runningEngine == 'concord') &&
                state.mihomoRouteIps.isNotEmpty) ...[
              const SizedBox(height: 7),
              for (final entry in state.mihomoRouteIps.entries)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: _RouteExitRow(
                    routeId: entry.key,
                    node: entry.value.node,
                    ip: entry.value.ip,
                    revealed: _revealed,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One Mihomo route's exit in the IP card: category, node and exit IP.
class _RouteExitRow extends StatelessWidget {
  final String routeId;
  final String? node;
  final IpInfo? ip;
  final bool revealed;

  const _RouteExitRow({
    required this.routeId,
    required this.node,
    required this.ip,
    required this.revealed,
  });

  static const _labels = <String, (String, String)>{
    'ai': ('هوش مصنوعی', 'AI'),
    'streaming': ('پخش ویدیو', 'Streaming'),
    'dev': ('توسعه', 'Dev'),
    'social': ('شبکه‌های اجتماعی', 'Social'),
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (fa, en) = _labels[routeId] ?? (routeId, routeId);
    final code = CountryFlagBadge.normalize(ip?.country);
    final trailing = revealed
        ? (code.isNotEmpty ? code : (ip?.ip ?? '—'))
        : (code.isNotEmpty ? code : '•••');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3.5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          CountryFlagBadge.small(countryCode: code),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              MiliLocale.t(fa, en),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                color: scheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Flexible(
            flex: 0,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 46),
              child: Text(
                trailing,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 8.5,
                  fontWeight: FontWeight.w800,
                  color: code.isNotEmpty
                      ? scheme.primary
                      : scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickCard extends StatelessWidget {
  final AppState state;
  final bool compact;
  const _QuickCard({required this.state, required this.compact});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<List<String>>(
      valueListenable: QuickSettingsStore.selected,
      builder: (context, ids, _) {
        final actions = ids
            .map(QuickSettingsStore.action)
            .whereType<QuickSettingAction>()
            .take(compact ? 3 : 5)
            .toList();
        return _DashboardCardFrame(
          title: MiliLocale.t('تنظیمات سریع', 'Quick settings'),
          icon: Symbols.bolt_rounded,
          action: IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: MiliLocale.t('شخصی‌سازی', 'Customize'),
            onPressed: () => openQuickSettingsSheet(context),
            icon: const Icon(Symbols.tune_rounded, size: 17),
          ),
          child: Column(
            children: [
              for (var i = 0; i < actions.length; i++) ...[
                _QuickRow(action: actions[i], state: state, compact: compact),
                if (i < actions.length - 1)
                  Divider(
                    height: 10,
                    color: scheme.outlineVariant.withValues(alpha: 0.45),
                  ),
              ],
              if (actions.isEmpty)
                Text(
                  MiliLocale.t(
                    'کنترل‌های دلخواه را اضافه کنید',
                    'Add your preferred controls',
                  ),
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _QuickRow extends StatelessWidget {
  final QuickSettingAction action;
  final AppState state;
  final bool compact;

  const _QuickRow({
    required this.action,
    required this.state,
    required this.compact,
  });

  bool get _value => switch (action.id) {
    'dpi' => state.isDpiVariantActive,
    'ipv6' => state.profile.general.enableIpv6,
    'fakedns' => state.readBool('general.enableFakeDns'),
    'mode' => state.device.appMode == AppMode.vpn,
    _ => true,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => runQuickSetting(context, action.id, state),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Icon(
              action.icon,
              size: compact ? 14 : 16,
              color: action.toggle && _value
                  ? scheme.primary
                  : scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                action.localizedTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: compact ? 9.8 : 10.8,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
            ),
            if (action.toggle)
              Container(
                width: 26,
                height: 15,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: _value
                      ? scheme.primary
                      : scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Align(
                  alignment: _value
                      ? AlignmentDirectional.centerEnd
                      : AlignmentDirectional.centerStart,
                  child: Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _value
                          ? scheme.onPrimary
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              Icon(
                Symbols.chevron_right_rounded,
                size: 14,
                color: scheme.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
  }
}

class _ToolboxCard extends StatelessWidget {
  final AppState state;
  final bool compact;

  /// The card's own footprint: a bigger card shows more tools, with larger
  /// icons and labels, so the toolbox always matches the space it has.
  final BentoSize size;
  final VoidCallback onOpenScanner;

  const _ToolboxCard({
    required this.state,
    required this.compact,
    required this.size,
    required this.onOpenScanner,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final List<(IconData, String, VoidCallback)> tools = [
      (
        Symbols.speed_rounded,
        MiliLocale.t('تست سرعت', 'Speed test'),
        () => openSpeedTestSheet(context),
      ),
      (
        Symbols.public_rounded,
        MiliLocale.t('آی‌پی و DNS', 'IP & DNS'),
        () => openIpDnsSheet(context),
      ),
      (
        Symbols.memory_rounded,
        MiliLocale.t('وضعیت هسته', 'Core status'),
        () => openCoreStatusSheet(context),
      ),
      (Symbols.radar_rounded, MiliLocale.t('اسکنر', 'Scanner'), onOpenScanner),
      (
        Symbols.dns_rounded,
        MiliLocale.t('DNS', 'DNS'),
        () =>
            Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const DnsPage())),
      ),
      (
        Symbols.alt_route_rounded,
        MiliLocale.t('مسیریابی', 'Routing'),
        () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const RoutingHubPage())),
      ),
      (
        Symbols.article_rounded,
        MiliLocale.t('لاگ زنده', 'Live logs'),
        () =>
            Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const LogPage())),
      ),
      (
        Symbols.apps_rounded,
        MiliLocale.t('همه ابزارها', 'All tools'),
        () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const MiliToolboxPage())),
      ),
    ];
    final visible = tools.take(size.toolSlots).toList();
    // Half-width cards stack two tiles per row; wider ones use four.
    final columns = size.columns <= 1 ? 2 : 4;
    final iconSize = size.toolIconSize;
    final labelSize = size.toolLabelSize;
    return _DashboardCardFrame(
      title: MiliLocale.t('جعبه‌ابزار', 'Toolbox'),
      icon: Symbols.construction_rounded,
      onTap: () =>
          Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const MiliToolboxPage())),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 7.0;
              final itemWidth =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (var i = 0; i < visible.length; i++)
                    SizedBox(
                      width: itemWidth,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: visible[i].$3,
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: compact ? 5 : 8,
                            vertical: compact ? 9 : 11,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh.withValues(
                              alpha: 0.54,
                            ),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: scheme.outlineVariant.withValues(
                                alpha: 0.55,
                              ),
                            ),
                          ),
                          child: Column(
                            children: [
                              Icon(
                                visible[i].$1,
                                size: iconSize,
                                color: i == 0
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                visible[i].$2,
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: labelSize,
                                  height: 1.15,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              BentoTag(
                state.isConnected
                    ? MiliLocale.t('اتصال سالم', 'Link healthy')
                    : MiliLocale.t('اتصال قطع', 'Link offline'),
                icon: Symbols.circle,
                filled: state.isConnected,
              ),
              const Spacer(),
              Text(
                MiliLocale.t('همه ابزارها', 'All tools'),
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: scheme.primary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DashboardFooter extends StatelessWidget {
  final bool connected;
  final bool busy;
  final bool failed;
  final VoidCallback onManageNodes;
  final VoidCallback onSettings;

  const _DashboardFooter({
    required this.connected,
    required this.busy,
    required this.failed,
    required this.onManageNodes,
    required this.onSettings,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return BentoSurface(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: failed
                  ? scheme.error
                  : connected
                  ? scheme.primary
                  : scheme.outline,
              boxShadow: connected
                  ? [
                      BoxShadow(
                        color: scheme.primary.withValues(alpha: 0.45),
                        blurRadius: 8,
                      ),
                    ]
                  : null,
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              busy
                  ? MiliLocale.t('در حال اعمال تغییرات…', 'Applying changes…')
                  : connected
                  ? MiliLocale.t(
                      'اتصال پایدار · داده زنده',
                      'Stable link · live data',
                    )
                  : MiliLocale.t(
                      'برای شروع اتصال، دکمه قدرت را لمس کنید',
                      'Tap power to start your tunnel',
                    ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 9.8, color: scheme.onSurfaceVariant),
            ),
          ),
          TextButton.icon(
            onPressed: onManageNodes,
            icon: const Icon(Symbols.hub_rounded, size: 16),
            label: Text(MiliLocale.t('نودها', 'Nodes')),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: onSettings,
            icon: const Icon(Symbols.settings_rounded, size: 19),
          ),
        ],
      ),
    );
  }
}

class _DashboardCardsSheet extends StatelessWidget {
  final AppState state;
  const _DashboardCardsSheet({required this.state});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              MiliLocale.t('کارت‌های داشبورد', 'Dashboard cards'),
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 4),
            Text(
              MiliLocale.t(
                'هر تنظیم و ابزار می‌تواند کارت داشبورد شود؛ برای چیدمان، کارت‌ها را در حالت ویرایش بکشید.',
                'Any setting or tool can become a dashboard card; drag cards in edit mode to arrange them.',
              ),
              style: TextStyle(
                fontSize: 11,
                height: 1.45,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            for (final id in DeviceSettings.dashboardCardIds)
              if (id != 'config' || state.exportUnlocked.value)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: BentoSurface(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      BentoIcon(
                        _cardMeta(id).$2,
                        box: 34,
                        size: 17,
                        color: state.device.dashboardCards.contains(id)
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _cardMeta(id).$1,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                      ),
                      Switch(
                        value: state.device.dashboardCards.contains(id),
                        onChanged: (on) {
                          final next = List<String>.of(
                            state.device.dashboardCards,
                          );
                          if (on) {
                            if (!next.contains(id)) next.add(id);
                          } else {
                            next.remove(id);
                          }
                          state.write('device.dashboard.cards', next);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: () {
                  state.write(
                    'device.dashboard.cards',
                    DeviceSettings.defaultDashboardCards,
                  );
                  state.write(
                    'device.dashboard.sizes',
                    DeviceSettings.defaultDashboardSizes,
                  );
                  Navigator.of(context).pop();
                },
                icon: const Icon(Symbols.restart_alt_rounded, size: 18),
                label: Text(
                  MiliLocale.t(
                    'بازگردانی چیدمان پیش‌فرض',
                    'Restore default layout',
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// Living, tactile connect orb inspired by ZedSecure & FlClash.
/// Emits a gentle breathing radar halo when connected and springs on press.
class _AnimatedConnectOrb extends StatefulWidget {
  final bool connected;
  final bool busy;
  final bool compact;
  final bool motionEnabled;
  final VoidCallback onTap;

  const _AnimatedConnectOrb({
    required this.connected,
    required this.busy,
    required this.compact,
    required this.motionEnabled,
    required this.onTap,
  });

  @override
  State<_AnimatedConnectOrb> createState() => _AnimatedConnectOrbState();
}

class _AnimatedConnectOrbState extends State<_AnimatedConnectOrb>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  bool _pressed = false;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant _AnimatedConnectOrb old) {
    super.didUpdateWidget(old);
    if (old.connected != widget.connected ||
        old.motionEnabled != widget.motionEnabled) {
      _syncPulse();
    }
  }

  void _syncPulse() {
    if (widget.connected && widget.motionEnabled) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) ?? !widget.motionEnabled;
    final w = widget.compact ? 58.0 : 68.0;
    final h = widget.compact ? 52.0 : 58.0;

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.92 : 1.0,
        duration: Duration(milliseconds: _pressed ? 90 : 220),
        curve: _pressed ? Curves.easeOut : Curves.easeOutBack,
        child: SizedBox(
          width: w + 12,
          height: h + 12,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (widget.connected && !reduceMotion)
                RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _pulse,
                    builder: (_, _) {
                      final t = _pulse.value;
                      return Container(
                        width: w + 12 * t,
                        height: h + 12 * t,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20 + 6 * t),
                          border: Border.all(
                            color: scheme.primary.withValues(
                              alpha: (1.0 - t) * 0.45,
                            ),
                            width: 1.6,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutBack,
                width: w,
                height: h,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(widget.connected ? 20 : 18),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: widget.connected
                        ? [
                            scheme.primary,
                            Color.alphaBlend(
                              scheme.tertiary.withValues(alpha: 0.58),
                              scheme.primary,
                            ),
                          ]
                        : [
                            scheme.primary.withValues(alpha: 0.24),
                            scheme.primary.withValues(alpha: 0.10),
                          ],
                  ),
                  border: Border.all(
                    color: scheme.primary.withValues(
                      alpha: widget.connected ? 0.72 : 0.34,
                    ),
                    width: 1.15,
                  ),
                  boxShadow: widget.connected
                      ? [
                          BoxShadow(
                            color: scheme.primary.withValues(alpha: 0.34),
                            blurRadius: 22,
                            spreadRadius: -2,
                          ),
                        ]
                      : null,
                ),
                child: Center(
                  child: widget.busy
                      ? SizedBox(
                          width: 21,
                          height: 21,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: widget.connected
                                ? scheme.onPrimary
                                : scheme.primary,
                          ),
                        )
                      : AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          transitionBuilder: (child, anim) =>
                              ScaleTransition(scale: anim, child: child),
                          child: Icon(
                            widget.connected
                                ? Symbols.stop_rounded
                                : Symbols.play_arrow_rounded,
                            key: ValueKey(widget.connected),
                            size: widget.compact ? 29 : 34,
                            color: widget.connected
                                ? scheme.onPrimary
                                : scheme.primary,
                          ),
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


/// 1-tap compact Quick Route, Mode, Protocol & Exit picker opened right from
/// the Dashboard Connection card so switching Worker/WARP/MASQUE/Psiphon/Tor/Chain
/// takes a single tap.
Future<void> _showQuickRouteSheet(
  BuildContext context,
  AppState state, {
  required VoidCallback onOpenNodesHub,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (sheetCtx) => StatefulBuilder(
    builder: (ctx, setSheetState) {
      final scheme = Theme.of(ctx).colorScheme;
      final design = MiliDesignTheme.of(ctx);

      Widget pill({
        required String label,
        required IconData icon,
        required bool selected,
        required VoidCallback onTap,
      }) => Material(
        color: selected
            ? scheme.primary.withValues(alpha: 0.16)
            : design.insetBg,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            if (design.haptics) HapticFeedback.selectionClick();
            onTap();
            setSheetState(() {});
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected
                    ? scheme.primary.withValues(alpha: 0.55)
                    : design.cardBorder,
                width: selected ? 1.2 : 0.9,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 15,
                  color: selected ? scheme.primary : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: selected ? scheme.primary : scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      MiliLocale.t('انتخاب سریع مسیر و خروجی', 'Quick route & exit'),
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      onOpenNodesHub();
                    },
                    icon: const Icon(Symbols.hub_rounded, size: 16),
                    label: Text(MiliLocale.t('همه نودها', 'All nodes')),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                MiliLocale.t('هسته اتصال', 'Core engine'),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (id, label, icon) in const [
                    ('xray', 'Xray', Symbols.bolt_rounded),
                    ('concord', 'Concord', Symbols.memory_rounded),
                    ('mihomo', 'Mihomo', Symbols.hub_rounded),
                    ('aether', 'Aether', Symbols.auto_awesome_rounded),
                  ])
                    pill(
                      label: label,
                      icon: icon,
                      selected: state.engine == id,
                      onTap: () {
                        unawaited(state.setEngine(id));
                        setSheetState(() {});
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                MiliLocale.t(
                  'حالت اتصال ${EngineCapabilities.displayName(state.engine)}',
                  '${EngineCapabilities.displayName(state.engine)} connection mode',
                ),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              if (state.engine == 'aether')
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (presetId, label, icon) in [
                      ('smart', MiliLocale.t('هوشمند', 'Smart'), Symbols.auto_awesome_rounded),
                      ('h3_turbo', 'H3 QUIC', Symbols.speed_rounded),
                      ('stealth', MiliLocale.t('ضدفیلتر H2', 'Stealth H2'), Symbols.shield_rounded),
                      ('double_hop', MiliLocale.t('دوپله Gool', 'Double-Hop'), Symbols.hub_rounded),
                      ('worker_hybrid', MiliLocale.t('ورکر ترکیبی', 'Worker Hybrid'), Symbols.cloud_sync_rounded),
                    ])
                      pill(
                        label: label,
                        icon: icon,
                        selected: state.device.aetherPreset == presetId,
                        onTap: () {
                          unawaited(state.updateDevice('aether.preset', presetId));
                          setSheetState(() {});
                        },
                      ),
                    pill(
                      label: MiliLocale.t('تنظیمات Aether', 'Aether settings'),
                      icon: Symbols.tune_rounded,
                      selected: false,
                      onTap: () {
                        Navigator.of(context).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const AetherSettingsPage()),
                        );
                      },
                    ),
                  ],
                )
              else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (EngineCapabilities.supportsMode(
                    state.engine,
                    ConnectionMode.worker,
                    isAndroid: !isDesktopPlatform,
                  )) ...[
                    pill(
                      label: state.engine == 'xray'
                          ? 'Worker'
                          : MiliLocale.t('Multi · Worker', 'Multi · Worker'),
                      icon: Symbols.cloud_rounded,
                      selected: state.device.connectionType == 'worker' &&
                          state.selected?.deployment.type != WorkerType.pages,
                      onTap: () {
                        state.selectDeploymentType(WorkerType.workers);
                        state.write('device.connection.type', 'worker');
                        setSheetState(() {});
                      },
                    ),
                    pill(
                      label: state.engine == 'xray'
                          ? 'Pages'
                          : MiliLocale.t('Multi · Pages', 'Multi · Pages'),
                      icon: Symbols.web_rounded,
                      selected: state.device.connectionType == 'worker' &&
                          state.selected?.deployment.type == WorkerType.pages,
                      onTap: () {
                        final ok = state.selectDeploymentType(WorkerType.pages);
                        state.write('device.connection.type', 'worker');
                        if (!ok && context.mounted) {
                          ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
                            SnackBar(
                              content: Text(
                                MiliLocale.t(
                                  'هنوز دپلویمنت Pages نساخته‌اید؛ از ویزارد Cloudflare یک Pages مستقر کنید.',
                                  'No Pages deployment found yet; deploy one in Cloudflare Wizard.',
                                ),
                              ),
                            ),
                          );
                        }
                        setSheetState(() {});
                      },
                    ),
                  ],
                  for (final (mode, id, label, icon) in const [
                    (ConnectionMode.warp, 'warp', 'WARP', Symbols.shield_rounded),
                    (ConnectionMode.masque, 'masque', 'MASQUE', Symbols.security_rounded),
                    (ConnectionMode.node, 'node', 'Node', Symbols.dns_rounded),
                    (ConnectionMode.serverless, 'serverless', 'Serverless', Symbols.layers_rounded),
                    (ConnectionMode.tor, 'tor', 'Tor', Symbols.public_rounded),
                  ])
                    if (EngineCapabilities.supportsMode(
                      state.engine,
                      mode,
                      isAndroid: !isDesktopPlatform,
                    ))
                      pill(
                        label: label,
                        icon: icon,
                        selected: state.device.connectionType == id,
                        onTap: () {
                          state.write('device.connection.type', id);
                          setSheetState(() {});
                        },
                      ),
                ],
              ),
              if (state.engine == 'concord' || state.engine == 'mihomo') ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: state.multiNodeRoutingEnabled
                        ? scheme.primary.withValues(alpha: 0.08)
                        : design.insetBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: state.multiNodeRoutingEnabled
                          ? scheme.primary.withValues(alpha: 0.28)
                          : design.cardBorder,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Symbols.alt_route_rounded,
                        size: 16,
                        color: state.multiNodeRoutingEnabled
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          state.multiNodeRoutingEnabled
                              ? MiliLocale.t(
                                  'مسیر چندنوده فعال است — هر دسته (AI، مدیا، شبکه) نود مستقل دارد.',
                                  'Multi-node routing is ON — each category routes through its own node.',
                                )
                              : MiliLocale.t(
                                  'مسیر چندنوده خاموش است — کل ترافیک از نود سراسری عبور می‌کند.',
                                  'Multi-node routing is OFF — all traffic uses the global node.',
                                ),
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurface.withValues(alpha: 0.85),
                          ),
                        ),
                      ),
                      Switch.adaptive(
                        value: state.multiNodeRoutingEnabled,
                        onChanged: state.isBusy
                            ? null
                            : (v) async {
                                await state.setMultiNodeRoutingEnabled(v);
                                setSheetState(() {});
                              },
                      ),
                    ],
                  ),
                ),
              ],
                if (EngineCapabilities.supportsWorkerProtocolSection(
                  state.engine,
                  state.device,
                )) ...[
                  const SizedBox(height: 14),
                  Text(
                    MiliLocale.t('پروتکل ورکر', 'Worker protocol'),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (id, label) in const [
                        ('vless_ws', 'VLESS WS'),
                        ('vless_xhttp', 'VLESS XHTTP'),
                        ('trojan_ws', 'Trojan WS'),
                        ('shadowsocks_ws', 'Shadowsocks'),
                        ('mili_swarm', 'MiLi-Swarm'),
                      ])
                        Builder(
                          builder: (_) {
                            final protoOk = EngineCapabilities.supportsWorkerProtocol(
                              state.engine,
                              id,
                            );
                            final badge = EngineCapabilities.workerProtocolDisabledBadge(
                              state.engine,
                              id,
                            );
                            return Opacity(
                              opacity: protoOk ? 1.0 : 0.42,
                              child: pill(
                                label: protoOk ? label : '$label ($badge)',
                                icon: Symbols.lan_rounded,
                                selected: protoOk && state.device.workerProtocol == id,
                                onTap: () {
                                  if (!protoOk) {
                                    ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          MiliLocale.t(
                                            'پروتکل $label در هسته ${EngineCapabilities.displayName(state.engine)} پشتیبانی نمی‌شود ($badge).',
                                            '$label is not supported on ${EngineCapabilities.displayName(state.engine)} ($badge).',
                                          ),
                                        ),
                                      ),
                                    );
                                    return;
                                  }
                                  state.write('device.connection.workerProtocol', id);
                                  setSheetState(() {});
                                },
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ],
                if (!state.isClashLike && state.mode == ConnectionMode.node) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                  decoration: BoxDecoration(
                    color: design.insetBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: design.cardBorder),
                  ),
                  child: Row(
                    children: [
                      Icon(Symbols.dns_rounded, size: 16, color: scheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          state.nodeChain != null
                              ? MiliLocale.t(
                                  'نود ورودی فعال: ${state.nodeChain!.name}',
                                  'Active entry node: ${state.nodeChain!.name}',
                                )
                              : MiliLocale.t(
                                  'هنوز نودی انتخاب نشده — از تب نودها یک نود انتخاب کنید.',
                                  'No node selected yet — pick one from the Nodes tab.',
                                ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface.withValues(alpha: 0.88),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      TextButton(
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          onOpenNodesHub();
                        },
                        child: Text(MiliLocale.t('انتخاب نود', 'Pick node')),
                      ),
                    ],
                  ),
                ),
                ],
                if (!state.isClashLike && state.hasModeOption) ...[
                  const SizedBox(height: 14),
                  Text(
                    switch (state.mode) {
                      ConnectionMode.serverless => MiliLocale.t(
                        'حالت سرورلس (Serverless Mode)',
                        'Serverless mode',
                      ),
                      ConnectionMode.tor => MiliLocale.t(
                        'پل تور (Tor Bridge)',
                        'Tor bridge mode',
                      ),
                      ConnectionMode.masque => MiliLocale.t(
                        'حالت MASQUE (Mode)',
                        'MASQUE mode',
                      ),
                      ConnectionMode.warp => MiliLocale.t(
                        'حالت WARP (Mode)',
                        'WARP mode',
                      ),
                      _ => MiliLocale.t(
                        'حالت اتصال (Connection Mode)',
                        'Connection mode',
                      ),
                    },
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (state.mode == ConnectionMode.serverless)
                        for (final (sm, label, icon) in const [
                          (ServerlessMode.dns, 'DNS', Symbols.dns_rounded),
                          (ServerlessMode.packet, 'Packet', Symbols.splitscreen_rounded),
                          (
                            ServerlessMode.domainFronting,
                            'Domain Fronting',
                            Symbols.cloud_sync_rounded,
                          ),
                        ])
                          pill(
                            label: label,
                            icon: icon,
                            selected: state.serverlessMode == sm,
                            onTap: () {
                              state.setServerlessMode(sm);
                              setSheetState(() {});
                            },
                          )
                      else if (state.mode == ConnectionMode.masque)
                        for (final mv in MasqueVariant.values)
                          pill(
                            label: mv.label(state.profile.masque.transport == 'h3'),
                            icon: mv == MasqueVariant.normal
                                ? Symbols.bolt_rounded
                                : Symbols.splitscreen_rounded,
                            selected: state.masqueVariant == mv,
                            onTap: () {
                              state.setMasqueVariant(mv);
                              setSheetState(() {});
                            },
                          )
                      else if (state.mode == ConnectionMode.tor)
                        for (final entry in torBridges.entries)
                          pill(
                            label: entry.key == 'custom' && state.profile.tor.bridges.isNotEmpty
                                ? '${entry.value} (${state.profile.tor.bridges.length})'
                                : entry.value,
                            icon: entry.key == 'direct'
                                ? Symbols.public_rounded
                                : Symbols.hub_rounded,
                            selected: state.device.torBridge == entry.key,
                            onTap: () {
                              state.setTorBridge(entry.key);
                              setSheetState(() {});
                            },
                          )
                      else
                        for (final v in ConnectionVariant.of(state.mode).where(
                          (v) => !isDesktopPlatform || v != ConnectionVariant.browserDialer,
                        ))
                          pill(
                            label: v.label(state.mode),
                            icon: switch (v) {
                              ConnectionVariant.normal => Symbols.bolt_rounded,
                              ConnectionVariant.fragment => Symbols.splitscreen_rounded,
                              ConnectionVariant.obfuscated => Symbols.graphic_eq_rounded,
                              ConnectionVariant.browserDialer => Symbols.web_rounded,
                            },
                            selected: state.variant == v,
                            onTap: () {
                              state.setVariant(v);
                              setSheetState(() {});
                            },
                          ),
                    ],
                  ),
                  if (state.mode == ConnectionMode.masque) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (tr, label) in const [
                          ('h2', 'TCP · HTTP/2'),
                          ('h3', 'UDP · HTTP/3'),
                        ])
                          pill(
                            label: label,
                            icon: tr == 'h3'
                                ? Symbols.speed_rounded
                                : Symbols.lan_rounded,
                            selected: state.profile.masque.transport == tr,
                            onTap: () {
                              state.write('masque.transport', tr);
                              setSheetState(() {});
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      state.profile.masque.transport == 'h3'
                          ? MiliLocale.t(
                              'پریست‌های مبهم‌سازی MASQUE H3',
                              'MASQUE H3 obfuscation presets',
                            )
                          : MiliLocale.t(
                              'پریست‌های فرگمنت MASQUE H2',
                              'MASQUE H2 fragment presets',
                            ),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (presetId, label, icon) in state.profile.masque.transport == 'h3'
                            ? [
                                ('h3_light', MiliLocale.t('سبک H3', 'H3 Light'), Symbols.bolt_rounded),
                                ('h3_stun', MiliLocale.t('STUN H3', 'H3 STUN'), Symbols.graphic_eq_rounded),
                                ('h3_heavy', MiliLocale.t('سنگین H3', 'H3 Heavy'), Symbols.shield_rounded),
                              ]
                            : [
                                ('h2_fast', MiliLocale.t('سریع H2', 'H2 Fast'), Symbols.bolt_rounded),
                                ('h2_mci', MiliLocale.t('همراه/ایرانسل', 'MCI / Irancell'), Symbols.waves_rounded),
                                ('h2_strict', MiliLocale.t('فیلتر شدید', 'Strict DPI'), Symbols.shield_rounded),
                                ('h2_fronted', MiliLocale.t('فرانتینگ گوگل', 'Google Front'), Symbols.cloud_sync_rounded),
                              ])
                          pill(
                            label: label,
                            icon: icon,
                            selected: false,
                            onTap: () {
                              state.applyMasquePreset(presetId);
                              setSheetState(() {});
                            },
                          ),
                      ],
                    ),
                  ] else if (state.mode == ConnectionMode.warp) ...[
                    const SizedBox(height: 10),
                    Text(
                      MiliLocale.t(
                        'پریست‌های مبهم‌سازی WARP (تک‌کلیک)',
                        'WARP 1-tap obfuscation presets',
                      ),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (presetId, label, icon) in [
                          ('standard', MiliLocale.t('استاندارد', 'Standard'), Symbols.bolt_rounded),
                          ('irancell', MiliLocale.t('ایرانسل/موبایل', 'Mobile / Irancell'), Symbols.waves_rounded),
                          ('heavy_dpi', MiliLocale.t('STUN + سنگین', 'STUN + Heavy'), Symbols.shield_rounded),
                          ('stealth_burst', MiliLocale.t('پالس مخفی', 'Stealth Burst'), Symbols.graphic_eq_rounded),
                        ])
                          pill(
                            label: label,
                            icon: icon,
                            selected: false,
                            onTap: () {
                              state.applyWarpObfuscationPreset(presetId);
                              setSheetState(() {});
                            },
                          ),
                      ],
                    ),
                  ],
                ],
                if (!state.isClashLike &&
                    !(state.mode == ConnectionMode.serverless &&
                        state.serverlessMode == ServerlessMode.dns)) ...[
                const SizedBox(height: 14),
                Text(
                  MiliLocale.t('خروجی و زنجیره (Exit / Chain)', 'Exit & chain'),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    pill(
                      label: state.engine == 'aether'
                          ? MiliLocale.t('مستقیم (Aether)', 'Direct (Aether)')
                          : MiliLocale.t('مستقیم', 'Direct'),
                      icon: Symbols.arrow_forward_rounded,
                      selected: state.exitNode == ExitNode.worker,
                      onTap: () {
                        state.setExitNode(ExitNode.worker);
                        setSheetState(() {});
                      },
                    ),
                    pill(
                      label: MiliLocale.t('زنجیره پروکسی', 'Chain Proxy'),
                      icon: Symbols.link_rounded,
                      selected: state.exitNode == ExitNode.chain,
                      onTap: () {
                        state.setExitNode(ExitNode.chain);
                        setSheetState(() {});
                      },
                    ),
                    pill(
                      label: 'Psiphon',
                      icon: Symbols.vpn_lock_rounded,
                      selected: state.exitNode == ExitNode.psiphon,
                      onTap: () {
                        state.setExitNode(ExitNode.psiphon);
                        setSheetState(() {});
                      },
                    ),
                    pill(
                      label: 'Tor',
                      icon: Symbols.public_rounded,
                      selected: state.exitNode == ExitNode.tor,
                      onTap: () {
                        state.setExitNode(ExitNode.tor);
                        setSheetState(() {});
                      },
                    ),
                    if (state.mode == ConnectionMode.serverless &&
                        state.serverlessMode != ServerlessMode.dns) ...[
                      pill(
                        label: 'MASQUE',
                        icon: Symbols.shield_rounded,
                        selected: state.exitNode == ExitNode.masque,
                        onTap: () {
                          state.setExitNode(ExitNode.masque);
                          setSheetState(() {});
                        },
                      ),
                      pill(
                        label: 'WARP',
                        icon: Symbols.bolt_rounded,
                        selected: state.exitNode == ExitNode.warp,
                        onTap: () {
                          state.setExitNode(ExitNode.warp);
                          setSheetState(() {});
                        },
                      ),
                    ],
                    if (state.exitNode == ExitNode.psiphon ||
                        state.exitNode == ExitNode.tor ||
                        state.device.connectionType == 'tor' ||
                        (state.engine == 'aether' &&
                            (state.device.aetherPreset == 'double_hop' ||
                                state.device.aetherPreset == 'worker_hybrid')))
                      pill(
                        label: '${MiliLocale.t('کشور خروج', 'Exit country')}: ${exitRegionLabel(state.device.exitRegion)}',
                        icon: Symbols.flag_rounded,
                        selected: state.device.exitRegion.isNotEmpty,
                        onTap: () async {
                          final picked = await showExitRegionPicker(
                            ctx,
                            selected: state.device.exitRegion,
                          );
                          if (picked != null) {
                            state.setExitRegion(picked);
                            setSheetState(() {});
                          }
                        },
                      ),
                    pill(
                      label: MiliLocale.t('پروتون / مکان‌ها', 'Proton / Exits'),
                      icon: Symbols.travel_explore_rounded,
                      selected: false,
                      onTap: () {
                        Navigator.of(ctx).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const ExitLocationsPage(),
                          ),
                        );
                      },
                    ),
                  ],
                ),
                if (state.exitNode == ExitNode.chain && state.exitChainChoices.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    MiliLocale.t('انتخاب نود زنجیره خروجی', 'Select exit chain node'),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      for (final c in state.exitChainChoices.take(12))
                        pill(
                          label: c.name.isEmpty ? c.id : c.name,
                          icon: Symbols.dns_rounded,
                          selected: state.exitChain?.id == c.id,
                          onTap: () { state.setExitChain(c); setSheetState(() {}); },
                        ),
                    ],
                  ),
                ],
                ],
            ],
          ),
        ),
      );
    },
  ),
);

/// Inline IP Health, Tunnel & DNS Leak Check sheet triggered from the IP & DNS card.
Future<void> _showIpHealthCheckSheet(
  BuildContext context,
  AppState state, {
  required bool vpnDetected,
  required IpInfo? currentIp,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  useSafeArea: true,
  builder: (sheetCtx) => _IpHealthCheckContent(
    state: state,
    initialVpnDetected: vpnDetected,
    initialIp: currentIp,
  ),
);

class _IpHealthCheckContent extends StatefulWidget {
  final AppState state;
  final bool initialVpnDetected;
  final IpInfo? initialIp;

  const _IpHealthCheckContent({
    required this.state,
    required this.initialVpnDetected,
    required this.initialIp,
  });

  @override
  State<_IpHealthCheckContent> createState() => _IpHealthCheckContentState();
}

class _IpHealthCheckContentState extends State<_IpHealthCheckContent> {
  bool _running = true;
  IpInfo? _ip;
  int? _httpsMs;
  bool _dnsOk = false;
  bool _vpnActive = false;

  @override
  void initState() {
    super.initState();
    _ip = widget.initialIp;
    _vpnActive = widget.initialVpnDetected;
    unawaited(_runCheck());
  }

  Future<void> _runCheck() async {
    setState(() => _running = true);
    try {
      final port = widget.state.isConnected ? widget.state.activeProxyPort : null;
      if (port != null) {
        final fetched = await fetchMyIps(proxyPort: port);
        if (fetched.primary != null) _ip = fetched.primary;
      } else {
        final direct = await fetchDirectIpInfo();
        if (direct != null) _ip = direct;
      }
    } catch (_) {}

    try {
      final sw = Stopwatch()..start();
      final res = await InternetAddress.lookup('cloudflare.com')
          .timeout(const Duration(seconds: 4));
      sw.stop();
      _dnsOk = res.isNotEmpty;
      _httpsMs = sw.elapsedMilliseconds;
    } catch (_) {
      _dnsOk = false;
    }

    if (mounted) setState(() => _running = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);
    final isClean = _ip != null && _dnsOk;
    final statusColor = _running
        ? scheme.primary
        : (isClean ? const Color(0xFF34C77B) : const Color(0xFFE8A838));

    Widget row(String k, String v, Color color) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              k,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
          Text(
            v,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Symbols.verified_user_rounded, color: statusColor, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    MiliLocale.t('تست سلامت و امنیت IP', 'IP Health & Security Check'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                if (_running)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  IconButton(
                    onPressed: _runCheck,
                    icon: const Icon(Symbols.refresh_rounded, size: 19),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: design.insetBg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: design.cardBorder),
              ),
              child: Column(
                children: [
                  row(
                    MiliLocale.t('وضعیت تونل VPN', 'VPN Tunnel'),
                    _vpnActive
                        ? MiliLocale.t('محافظت‌شده (فعال)', 'Protected (Active)')
                        : MiliLocale.t('اتصال مستقیم', 'Direct'),
                    _vpnActive ? const Color(0xFF34C77B) : scheme.onSurface,
                  ),
                  row(
                    MiliLocale.t('آی‌پی خروجی', 'Exit IP'),
                    _ip?.ip ?? '—',
                    scheme.onSurface,
                  ),
                  row(
                    MiliLocale.t('موقعیت و شبکه', 'Location & ASN'),
                    (_ip?.place.isNotEmpty ?? false)
                        ? '${_ip!.place}${(_ip!.network ?? '').isEmpty ? '' : ' · ${_ip!.network}'}'
                        : '—',
                    scheme.onSurface,
                  ),
                  row(
                    MiliLocale.t('سلامت DNS', 'DNS Resolution'),
                    _running
                        ? MiliLocale.t('در حال تست…', 'Testing…')
                        : (_dnsOk
                              ? MiliLocale.t('سالم (${_httpsMs ?? 0} ms)', 'Healthy (${_httpsMs ?? 0} ms)')
                              : MiliLocale.t('ناپایدار', 'Unreachable')),
                    _dnsOk ? const Color(0xFF34C77B) : scheme.error,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
