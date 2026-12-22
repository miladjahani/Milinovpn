import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/mihomo_profile.dart';
import '../models/settings.dart';
import '../services/mihomo_controller.dart';
import '../services/vpn_channel.dart';
import '../services/xray_config.dart';
import '../state/app_state.dart';
import 'cf_accounts_page.dart';
import 'chain_proxies_page.dart';
import 'concord_page.dart';
import 'country_flag.dart';
import 'engine_capabilities.dart';
import 'exit_locations_page.dart';
import 'expressive.dart';
import 'm3e_shapes.dart';
import 'mihomo_page.dart';
import 'mihomo_routes_page.dart';
import 'mili_i18n.dart';
import 'region_picker.dart';
import 'theme.dart';

/// Infers a 2-letter ISO country code from a node name (e.g. `DE-10`, `US-7`,
/// `FI-1`, `Germany`, `Netherlands`) for crisp vector [CountryFlagBadge] display.
({String host, int port})? _chainEndpoint(String link) {
  final trimmed = link.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri != null && uri.host.isNotEmpty) {
    return (host: uri.host, port: uri.hasPort && uri.port > 0 ? uri.port : 443);
  }
  final ep = RegExp(r'Endpoint\s*=\s*\[?([^\]:\s]+)\]?:(\d+)', caseSensitive: false)
      .firstMatch(trimmed);
  if (ep != null) {
    final p = int.tryParse(ep.group(2) ?? '') ?? 51820;
    return (host: ep.group(1)!, port: p);
  }
  return null;
}

String _chainProtocol(String link) {
  final trimmed = link.trim().toLowerCase();
  if (trimmed.startsWith('vless://')) return 'VLESS';
  if (trimmed.startsWith('vmess://')) return 'VMESS';
  if (trimmed.startsWith('trojan://')) return 'TROJAN';
  if (trimmed.startsWith('ss://')) return 'SS';
  if (trimmed.startsWith('socks')) return 'SOCKS';
  if (trimmed.startsWith('http')) return 'HTTP';
  if (trimmed.contains('[interface]')) return 'WG';
  return 'PROXY';
}

String? inferCountryFromNodeName(String raw) {
  final upper = raw.toUpperCase();
  const known = {
    'DE', 'US', 'NL', 'FI', 'GB', 'UK', 'FR', 'JP', 'SG', 'TR', 'SE', 'CA',
    'CH', 'AE', 'HK', 'KR', 'AU', 'IT', 'ES', 'PL', 'AT', 'BE', 'NO', 'DK',
    'IE', 'CZ', 'RO', 'BG', 'RU', 'UA', 'IN', 'BR', 'MX', 'TW', 'IR',
  };
  final tokenMatch = RegExp(r'(?:^|[\s\-_|#\[\(])([A-Z]{2})(?:$|[\s\-_|\d#\]\)])')
      .firstMatch(upper);
  if (tokenMatch != null) {
    var code = tokenMatch.group(1)!;
    if (code == 'UK') code = 'GB';
    if (known.contains(code)) return code;
  }
  const names = {
    'GERMANY': 'DE',
    'FRANKFURT': 'DE',
    'UNITED STATES': 'US',
    'AMERICA': 'US',
    'NETHERLANDS': 'NL',
    'AMSTERDAM': 'NL',
    'FINLAND': 'FI',
    'HELSINKI': 'FI',
    'LONDON': 'GB',
    'BRITAIN': 'GB',
    'FRANCE': 'FR',
    'PARIS': 'FR',
    'JAPAN': 'JP',
    'TOKYO': 'JP',
    'SINGAPORE': 'SG',
    'TURKEY': 'TR',
    'ISTANBUL': 'TR',
    'SWEDEN': 'SE',
    'CANADA': 'CA',
    'SWITZERLAND': 'CH',
    'ZURICH': 'CH',
    'DUBAI': 'AE',
    'HONG KONG': 'HK',
    'KOREA': 'KR',
    'AUSTRALIA': 'AU',
  };
  for (final entry in names.entries) {
    if (upper.contains(entry.key)) return entry.value;
  }
  return null;
}

/// Unified compact framed node card used across Nodes Hub, Chain Proxies,
/// and Multi-Node Category Routing pickers (supports 1, 2, or 3 columns).
class CompactNodeCard extends StatelessWidget {
  final String title;
  final String protocol;
  final String? countryCode;
  final int? pingMs;
  final bool selected;
  final bool testing;
  final bool dense;
  final VoidCallback? onTap;
  final VoidCallback? onPingTap;
  final VoidCallback? onLongPress;

  const CompactNodeCard({
    super.key,
    required this.title,
    required this.protocol,
    this.countryCode,
    this.pingMs,
    this.selected = false,
    this.testing = false,
    this.dense = false,
    this.onTap,
    this.onPingTap,
    this.onLongPress,
  });

  Color _pingColor(ColorScheme scheme) {
    if (pingMs == null || pingMs! <= 0) return scheme.onSurfaceVariant;
    if (pingMs! < 250) return const Color(0xFF2EAD68);
    if (pingMs! < 550) return const Color(0xFFD9952B);
    return const Color(0xFFD95850);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final design = MiliDesignTheme.of(context);
    final isLight = theme.brightness == Brightness.light;
    final radius = (design.cardRadius - 8).clamp(12.0, 20.0);
    final pingCol = _pingColor(scheme);
    final code = countryCode ?? inferCountryFromNodeName(title);

    final bg = selected
        ? Color.alphaBlend(
            scheme.primary.withValues(alpha: isLight ? 0.12 : 0.20),
            design.cardBg,
          )
        : (design.isExpressive
              ? Color.alphaBlend(
                  scheme.primary.withValues(alpha: isLight ? 0.03 : 0.05),
                  design.cardBg,
                )
              : design.cardBg);

    final borderCol = selected
        ? scheme.primary.withValues(alpha: isLight ? 0.65 : 0.72)
        : design.cardBorder;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: borderCol,
          width: selected ? 1.45 : 0.85,
        ),
        boxShadow: isLight && !design.isAir
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.035),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: onTap == null
              ? null
              : () {
                  if (design.haptics) HapticFeedback.selectionClick();
                  onTap!();
                },
          onLongPress: onLongPress,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: dense ? 9 : 11,
              vertical: dense ? 8 : 10,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    CountryFlagBadge.small(countryCode: code),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: dense ? 11 : 12,
                          fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                          color: selected ? scheme.primary : scheme.onSurface,
                        ),
                      ),
                    ),
                    if (selected) ...[
                      const SizedBox(width: 4),
                      Icon(
                        Symbols.check_circle_rounded,
                        size: dense ? 13 : 15,
                        color: scheme.primary,
                        fill: 1,
                      ),
                    ],
                  ],
                ),
                SizedBox(height: dense ? 6 : 8),
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: design.insetBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          protocol,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: dense ? 9 : 9.5,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (testing)
                      SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: scheme.primary,
                        ),
                      )
                    else if (pingMs != null && pingMs! > 0)
                      GestureDetector(
                        onTap: onPingTap,
                        child: Text(
                          '$pingMs ms',
                          style: TextStyle(
                            fontSize: dense ? 9.5 : 10.5,
                            fontWeight: FontWeight.w800,
                            color: pingCol,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      )
                    else
                      GestureDetector(
                        onTap: onPingTap,
                        child: Icon(
                          Symbols.bolt_rounded,
                          size: dense ? 15 : 16,
                          color: scheme.onSurfaceVariant.withValues(alpha: 0.78),
                        ),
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

/// First-class Nodes Hub tab giving fast 1-tap access to every node across
/// Xray (Workers + Chain Proxies), Concord, and Mihomo cores.
class NodesHubTab extends StatefulWidget {
  final VoidCallback? onOpenSettings;
  const NodesHubTab({super.key, this.onOpenSettings});

  @override
  State<NodesHubTab> createState() => _NodesHubTabState();
}

class _NodesHubTabState extends State<NodesHubTab> {
  final TextEditingController _search = TextEditingController();
  String _query = '';
  String _xrayFilter = 'all'; // all | workers | chains
  List<MihomoGroupInfo> _groups = const [];
  String? _selectedGroup;
  bool _loadingGroups = false;
  bool _testingAll = false;
  final Map<String, int> _xrayPings = {};
  final Set<String> _pingingXray = {};
  final Map<String, int> _clashPings = {};
  final Set<String> _pingingClash = {};

  Future<int?> _tcpPingHost(String host, int port) async {
    if (host.trim().isEmpty) return null;
    final sw = Stopwatch()..start();
    try {
      final sock = await Socket.connect(
        host.trim(),
        port,
        timeout: const Duration(seconds: 3),
      );
      sw.stop();
      sock.destroy();
      return sw.elapsedMilliseconds.clamp(1, 9999);
    } catch (_) {
      return null;
    }
  }

  Future<void> _pingXrayKey(String id, String host, int port) async {
    if (_pingingXray.contains(id)) return;
    setState(() => _pingingXray.add(id));
    final ms = await _tcpPingHost(host, port);
    if (!mounted) return;
    setState(() {
      _pingingXray.remove(id);
      if (ms != null) _xrayPings[id] = ms;
    });
  }

  Future<void> _pingAllXrayNodes(AppState state) async {
    if (_testingAll) return;
    setState(() => _testingAll = true);
    try {
      if (state.isConnected) {
        unawaited(state.testPing());
      }
      final cleanIp = state.profile.vless.cleanIps.isNotEmpty
          ? state.profile.vless.cleanIps.first.trim()
          : '';
      final targets = <({String id, String host, int port})>[
        for (final d in state.deployments)
          (
            id: AppState.deploymentKey(d.account, d.deployment),
            host: cleanIp.isNotEmpty
                ? cleanIp
                : (d.deployment.customDomain ?? d.deployment.host),
            port: 443,
          ),
        for (final c in state.profile.chains)
          if (_chainEndpoint(c.link) case final ep?)
            (id: c.id, host: ep.host, port: ep.port),
      ];
      // Batch in groups of 6 for fast, non-blocking parallel probing.
      for (int i = 0; i < targets.length; i += 6) {
        final slice = targets.sublist(
          i,
          (i + 6) > targets.length ? targets.length : (i + 6),
        );
        await Future.wait([
          for (final t in slice) _pingXrayKey(t.id, t.host, t.port),
        ]);
      }
    } finally {
      if (mounted) setState(() => _testingAll = false);
    }
  }
  String? _lastLoadedEngine;
  bool _lastConnected = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadClashGroups({bool silent = false}) async {
    if (!mounted) return;
    final state = AppScope.read(context);
    if (!silent) setState(() => _loadingGroups = true);
    List<MihomoGroupInfo> groups = const [];
    if (MihomoController.isSupported && state.isConnected && state.isClashLike) {
      groups = await MihomoController.groups();
    }
    if (groups.isEmpty || groups.every((g) => g.nodes.isEmpty)) {
      groups = state.fallbackClashGroups();
    }
    if (!mounted) return;
    setState(() {
      _groups = groups;
      _loadingGroups = false;
      if (_selectedGroup == null ||
          !groups.any((g) => g.name == _selectedGroup)) {
        _selectedGroup = groups.isNotEmpty ? groups.first.name : null;
      }
    });
  }

  Future<void> _pingClashNode(AppState state, String nodeName) async {
    if (_pingingClash.contains(nodeName)) return;
    setState(() => _pingingClash.add(nodeName));
    int? ms;
    final ep = state.clashNodeEndpoint(nodeName);
    if (ep != null) {
      ms = await _tcpPingHost(ep.host, ep.port);
    }
    if (!mounted) return;
    setState(() {
      _pingingClash.remove(nodeName);
      if (ms != null) _clashPings[nodeName] = ms;
    });
  }

  Future<void> _testActiveGroup() async {
    if (_testingAll || _selectedGroup == null || !mounted) return;
    final state = AppScope.read(context);
    setState(() => _testingAll = true);
    try {
      if (state.isConnected && state.isClashLike && MihomoController.isSupported) {
        final fresh = await MihomoController.testGroup(_selectedGroup!);
        if (mounted && fresh.isNotEmpty) {
          setState(() => _groups = fresh);
        }
      }
      // Also run TCP latency fallback for any node without a live core delay
      // (works both when disconnected and when core url-test returned 0).
      final activeGroup = _groups
          .where((g) => g.name == _selectedGroup)
          .firstOrNull;
      final nodes = activeGroup?.nodes ?? const <MihomoNodeInfo>[];
      final toProbe = [
        for (final n in nodes)
          if ((n.delay == null || n.delay! <= 0) &&
              n.name != 'DIRECT' &&
              n.name != 'REJECT' &&
              !n.name.startsWith('MILI-'))
            n.name,
      ];
      for (var i = 0; i < toProbe.length; i += 6) {
        final slice = toProbe.sublist(
          i,
          (i + 6) > toProbe.length ? toProbe.length : (i + 6),
        );
        await Future.wait([
          for (final name in slice) _pingClashNode(state, name),
        ]);
      }
    } finally {
      if (mounted) setState(() => _testingAll = false);
    }
  }

  void _cycleColumns(AppState state) {
    final prefs = state.uiStudio.value;
    if (!prefs.multiColumnNodes) {
      state.setUiStudio(prefs.copyWith(multiColumnNodes: true, nodeColumns: 2));
    } else if (prefs.nodeColumns == 2) {
      state.setUiStudio(prefs.copyWith(multiColumnNodes: true, nodeColumns: 3));
    } else {
      state.setUiStudio(prefs.copyWith(multiColumnNodes: false));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);

    // Refresh Clash/Concord groups automatically when switching to a clash core or connecting.
    if (state.isClashLike &&
        (_lastLoadedEngine != state.engine || _lastConnected != state.isConnected)) {
      _lastLoadedEngine = state.engine;
      _lastConnected = state.isConnected;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadClashGroups(silent: _groups.isNotEmpty);
      });
    }

    final cols = design.nodeColumns;
    final dense = cols >= 3;

    return Stack(
      children: [
        ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            miliHomeTopInset(context) + 6,
            16,
            116,
          ),
          children: [
            // Header row + column toggle
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        MiliLocale.t('نودها و پروکسی‌ها', 'Nodes & Proxies'),
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        state.isAether
                            ? MiliLocale.t('هسته Aether · MASQUE H3/H2 و ورکر ترکیبی', 'Aether core · MASQUE H3/H2 & Worker Hybrid')
                            : state.isConcord
                            ? MiliLocale.t('هسته Concord · انتخاب سریع نود', 'Concord core · Quick node switch')
                            : state.isMihomo
                            ? MiliLocale.t('هسته Mihomo · انتخاب سریع نود', 'Mihomo core · Quick node switch')
                            : MiliLocale.t('هسته Xray · ورکرها و زنجیره پروکسی', 'Xray core · Workers & Chain proxies'),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                // Column grid toggle (1 / 2 / 3)
                Material(
                  color: design.cardBg,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: design.cardBorder),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      if (design.haptics) HapticFeedback.selectionClick();
                      _cycleColumns(state);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            cols == 1
                                ? Symbols.view_agenda_rounded
                                : cols == 2
                                ? Symbols.grid_view_rounded
                                : Symbols.apps_rounded,
                            size: 16,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '$cols',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: scheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Core selector pill bar (Xray / Concord / Mihomo)
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: design.cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: design.cardBorder),
              ),
              child: Row(
                children: [
                  for (final entry in const [
                    ('xray', 'Xray', Symbols.bolt_rounded),
                    ('concord', 'Concord', Symbols.hub_rounded),
                    ('mihomo', 'Mihomo', Symbols.route_rounded),
                    ('aether', 'Aether', Symbols.auto_awesome_rounded),
                  ])
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          if (design.haptics) HapticFeedback.selectionClick();
                          state.setEngine(entry.$1);
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOutCubic,
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                          decoration: BoxDecoration(
                            color: state.engine == entry.$1
                                ? scheme.primaryContainer
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                entry.$3,
                                size: 14,
                                color: state.engine == entry.$1
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  entry.$2,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: state.engine == entry.$1
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: state.engine == entry.$1
                                        ? scheme.primary
                                        : scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Search bar
            BentoSearchField(
              hint: MiliLocale.t('جستجوی نام نود، کشور یا پروتکل…', 'Search node, country or protocol…'),
              value: _query,
              controller: _search,
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
              onClear: () {
                _search.clear();
                setState(() => _query = '');
              },
            ),
            const SizedBox(height: 12),

            _buildCombinationBar(context, state),
            const SizedBox(height: 10),

            if (state.isClashLike)
              ..._buildClashBody(context, state, cols, dense)
            else
              ..._buildXrayBody(context, state, cols, dense),
          ],
        ),

        // Floating Latency Test FAB (matches Bettbox/FlClash UX)
        PositionedDirectional(
          end: 18,
          bottom: 100,
          child: FloatingActionButton.extended(
            heroTag: 'nodes-hub-ping-fab',
            onPressed: state.isClashLike
                ? (_testingAll ? null : _testActiveGroup)
                : (_testingAll ? null : () => _pingAllXrayNodes(state)),
            backgroundColor: design.cardBg,
            foregroundColor: scheme.primary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: scheme.primary.withValues(alpha: 0.35)),
            ),
            icon: (_testingAll || state.pinging)
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.primary,
                    ),
                  )
                : const Icon(Symbols.monitor_heart_rounded, size: 19),
            label: Text(
              MiliLocale.t('تست تأخیر', 'Test latency'),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );
  }

  void _showEngineHint(BuildContext context, String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 2)));
  }

  Future<void> _showAddXraySubscriptionDialog(
    BuildContext context,
    AppState state,
  ) async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(MiliLocale.t('افزودن لینک اشتراک Xray', 'Add Xray Subscription')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: InputDecoration(
                labelText: MiliLocale.t('نام اشتراک (اختیاری)', 'Name (optional)'),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: urlCtrl,
              decoration: InputDecoration(
                labelText: MiliLocale.t('لینک ساب (Base64 / URI)', 'Subscription URL'),
                hintText: 'https://...',
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(MiliLocale.t('انصراف', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(MiliLocale.t('افزودن', 'Add')),
          ),
        ],
      ),
    );
    final url = urlCtrl.text.trim();
    final name = nameCtrl.text.trim();
    nameCtrl.dispose();
    urlCtrl.dispose();
    if (ok != true || url.isEmpty) return;
    try {
      final added = await state.addXraySubscription(name: name, url: url);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              MiliLocale.t(
                'اشتراک «${added.name}» با ${added.nodes.length} نود اضافه شد.',
                'Added "${added.name}" with ${added.nodes.length} nodes.',
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    }
  }

  Future<void> _showAddSubscriptionDialog(
    BuildContext context,
    AppState state,
  ) async {
    final isConcord = state.isConcord;
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isConcord
              ? MiliLocale.t('افزودن اشتراک Concord', 'Add Concord subscription')
              : MiliLocale.t('افزودن اشتراک Mihomo', 'Add Mihomo subscription'),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: urlCtrl,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: MiliLocale.t('لینک ساب (YAML / Base64)', 'Subscription URL'),
                hintText: 'https://...',
                suffixIcon: IconButton(
                  tooltip: MiliLocale.t('چسباندن از کلیپ‌بورد', 'Paste from clipboard'),
                  icon: const Icon(Symbols.content_paste_rounded, size: 19),
                  onPressed: () async {
                    final clip = await Clipboard.getData(Clipboard.kTextPlain);
                    final text = clip?.text?.trim() ?? '';
                    if (text.isNotEmpty) {
                      urlCtrl.text = text;
                    }
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: nameCtrl,
              decoration: InputDecoration(
                labelText: MiliLocale.t('نام اختیاری', 'Optional name'),
                hintText: isConcord ? 'Concord Sub' : 'Mihomo Sub',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(MiliLocale.t('انصراف', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(MiliLocale.t('افزودن', 'Add')),
          ),
        ],
      ),
    );
    final url = urlCtrl.text.trim();
    final rawName = nameCtrl.text.trim();
    nameCtrl.dispose();
    urlCtrl.dispose();
    if (ok != true || url.isEmpty) return;

    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      if (mounted) {
        _showEngineHint(
          context,
          MiliLocale.t('لینک اشتراک معتبر نیست (باید با http یا https شروع شود).', 'Invalid subscription URL (must start with http/https).'),
        );
      }
      return;
    }

    final existing = isConcord ? state.concordSubscriptions : state.mihomoSubscriptions;
    final name = rawName.isNotEmpty
        ? rawName
        : (uri.host.isNotEmpty ? uri.host : '${isConcord ? 'Concord' : 'Mihomo'} ${existing.length + 1}');
    final item = MihomoSubscription(
      id: '${isConcord ? 'c' : 'm'}_${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      url: url,
    );
    if (isConcord) {
      await state.saveConcordSubscriptions([...existing, item]);
    } else {
      await state.saveMihomoSubscriptions([...existing, item]);
    }
    if (!mounted) return;
    _showEngineHint(
      context,
      MiliLocale.t('اشتراک «$name» اضافه شد؛ در حال دریافت نودها…', 'Added "$name"; fetching nodes…'),
    );
    await state.refreshMihomoProviderInfo();
    await _loadClashGroups();
  }

  /// Unified Mode + Exit + Worker Protocol combination bar for Xray, Concord & Mihomo.
  Widget _buildCombinationBar(BuildContext context, AppState state) {
    final scheme = Theme.of(context).colorScheme;
    final isAndroid = VpnChannel.isSupported;
    final engine = state.engine;
    final activeMode = state.mode;

    return BentoSurface(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 48,
                child: Text(
                  MiliLocale.t('حالت:', 'Mode:'),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                if (engine == 'aether')
                  for (final (presetId, label) in [
                    ('smart', MiliLocale.t('هوشمند', 'Smart')),
                    ('h3_turbo', 'H3 QUIC'),
                    ('stealth', MiliLocale.t('ضدفیلتر H2', 'Stealth H2')),
                    ('double_hop', MiliLocale.t('دوپله Gool', 'Double-Hop')),
                    ('worker_hybrid', MiliLocale.t('ورکر ترکیبی', 'Worker Hybrid')),
                  ]) ...[
                    _FilterPill(
                      label: label,
                      selected: state.device.aetherPreset == presetId,
                      onTap: () => state.updateDevice('aether.preset', presetId),
                    ),
                    const SizedBox(width: 6),
                  ]
                else
                for (final (mode, id, label) in const [
                  (ConnectionMode.worker, 'worker', 'Worker'),
                  (ConnectionMode.warp, 'warp', 'WARP'),
                  (ConnectionMode.masque, 'masque', 'MASQUE'),
                  (ConnectionMode.node, 'node', 'Node'),
                  (ConnectionMode.serverless, 'serverless', 'Serverless'),
                  (ConnectionMode.tor, 'tor', 'Tor'),
                ]) ...[
                  Builder(
                    builder: (_) {
                      final supported = EngineCapabilities.supportsMode(
                        engine,
                        mode,
                        isAndroid: isAndroid,
                      );
                      final badge = EngineCapabilities.modeDisabledBadge(
                        engine,
                        mode,
                        isAndroid: isAndroid,
                      );
                      return _FilterPill(
                        label: label,
                        selected: supported && state.device.connectionType == id,
                        disabled: !supported,
                        onTap: () {
                          if (!supported) {
                            _showEngineHint(
                              context,
                              MiliLocale.t(
                                'حالت $label در هسته ${EngineCapabilities.displayName(engine)} پشتیبانی نمی‌شود (${badge ?? 'فقط Xray'}).',
                                '$label mode is not supported on ${EngineCapabilities.displayName(engine)} (${badge ?? 'Xray only'}).',
                              ),
                            );
                            return;
                          }
                          state.write('device.connection.type', id);
                          if (state.isClashLike) {
                            _loadClashGroups(silent: true);
                          }
                        },
                      );
                    },
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              SizedBox(
                width: 48,
                child: Text(
                  MiliLocale.t('خروجی:', 'Exit:'),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                for (final (exit, label) in [
                  (ExitNode.worker, MiliLocale.t('مستقیم', 'Direct')),
                  (ExitNode.chain, MiliLocale.t('زنجیره', 'Chain')),
                  (ExitNode.psiphon, 'Psiphon'),
                  (ExitNode.tor, 'Tor'),
                ]) ...[
                  Builder(
                    builder: (_) {
                      final supported = EngineCapabilities.supportsExit(engine, exit);
                      return _FilterPill(
                        label: label,
                        selected: supported && state.exitNode == exit,
                        disabled: !supported,
                        onTap: () {
                          if (!supported) {
                            _showEngineHint(
                              context,
                              MiliLocale.t(
                                'خروجی $label فقط در هسته Xray فعال است.',
                                '$label exit is available on the Xray core only.',
                              ),
                            );
                            return;
                          }
                          state.setExitNode(exit);
                          if (state.isClashLike) {
                            _loadClashGroups(silent: true);
                          }
                        },
                      );
                    },
                  ),
                  const SizedBox(width: 6),
                ],
                if (state.exitNode == ExitNode.psiphon ||
                    state.exitNode == ExitNode.tor ||
                    activeMode == ConnectionMode.tor) ...[
                  _FilterPill(
                    label: '${MiliLocale.t('کشور خروج', 'Region')}: ${exitRegionLabel(state.device.exitRegion)}',
                    selected: state.device.exitRegion.isNotEmpty,
                    onTap: () async {
                      final picked = await showExitRegionPicker(
                        context,
                        selected: state.device.exitRegion,
                      );
                      if (picked != null) {
                        state.write('device.connection.exitRegion', picked);
                      }
                    },
                  ),
                  const SizedBox(width: 6),
                ],
                _FilterPill(
                  label: MiliLocale.t('پروتون و مکان‌ها', 'Proton & Exits'),
                  selected: false,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ExitLocationsPage(),
                    ),
                  ),
                ),
              ],
            ),
          ),
              ),
            ],
          ),
          if (EngineCapabilities.supportsWorkerProtocolSection(
            engine,
            state.device,
          )) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                SizedBox(
                  width: 48,
                  child: Text(
                    MiliLocale.t('پروتکل:', 'Proto:'),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                  for (final (id, label) in const [
                    ('vless_ws', 'VLESS WS'),
                    ('vless_xhttp', 'VLESS XHTTP'),
                    ('trojan_ws', 'Trojan WS'),
                    ('shadowsocks_ws', 'Shadowsocks'),
                  ]) ...[
                    Builder(
                      builder: (_) {
                        final protoOk = EngineCapabilities.supportsWorkerProtocol(
                          engine,
                          id,
                        );
                        final badge = EngineCapabilities.workerProtocolDisabledBadge(
                          engine,
                          id,
                        );
                        return _FilterPill(
                          label: label,
                          selected: protoOk && state.device.workerProtocol == id,
                          disabled: !protoOk,
                          onTap: () {
                            if (!protoOk) {
                              _showEngineHint(
                                context,
                                MiliLocale.t(
                                  'پروتکل $label در هسته ${EngineCapabilities.displayName(engine)} پشتیبانی نمی‌شود ($badge).',
                                  '$label is not supported on ${EngineCapabilities.displayName(engine)} ($badge).',
                                ),
                              );
                              return;
                            }
                            state.write('device.connection.workerProtocol', id);
                            if (state.isClashLike) {
                              _loadClashGroups(silent: true);
                            }
                          },
                        );
                      },
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildXrayBody(
    BuildContext context,
    AppState state,
    int cols,
    bool dense,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);
    final deployments = state.deployments;
    final chains = state.profile.chains;
    final selectedKey = state.selected == null
        ? null
        : AppState.deploymentKey(
            state.selected!.account,
            state.selected!.deployment,
          );
    final activeChainId =
        state.exitNode == ExitNode.chain ? state.exitChain?.id : null;

    final filteredDeployments = deployments.where((e) {
      if (_xrayFilter == 'chains') return false;
      if (_query.isEmpty) return true;
      final hay = '${e.deployment.host} ${e.account.name} ${e.deployment.type.name}'.toLowerCase();
      return hay.contains(_query);
    }).toList();

    final filteredChains = chains.where((c) {
      if (_xrayFilter == 'workers') return false;
      if (_query.isEmpty) return true;
      final hay = '${c.name} ${_chainProtocol(c.link)}'.toLowerCase();
      return hay.contains(_query);
    }).toList();

    return [
      // Filter chips + Quick actions
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _FilterPill(
              label: '${MiliLocale.t('همه', 'All')} (${deployments.length + chains.length})',
              selected: _xrayFilter == 'all',
              onTap: () => setState(() => _xrayFilter = 'all'),
            ),
            const SizedBox(width: 7),
            _FilterPill(
              label: '${MiliLocale.t('ورکرها', 'Workers')} (${deployments.length})',
              selected: _xrayFilter == 'workers',
              onTap: () => setState(() => _xrayFilter = 'workers'),
            ),
            const SizedBox(width: 7),
            _FilterPill(
              label: '${MiliLocale.t('زنجیره پروکسی', 'Chain Proxies')} (${chains.length})',
              selected: _xrayFilter == 'chains',
              onTap: () => setState(() => _xrayFilter = 'chains'),
            ),
            const SizedBox(width: 7),
            ActionChip(
              avatar: Icon(Symbols.rss_feed_rounded, size: 15, color: scheme.primary),
              label: Text(
                MiliLocale.t('افزودن ساب‌لینک Xray', 'Add Xray Sub'),
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
              ),
              onPressed: () => _showAddXraySubscriptionDialog(context, state),
            ),
            if (state.xraySubscriptions.isNotEmpty) ...[
              const SizedBox(width: 7),
              ActionChip(
                avatar: Icon(Symbols.refresh_rounded, size: 15, color: scheme.primary),
                label: Text(
                  MiliLocale.t('بروزرسانی ساب‌ها', 'Refresh Subs'),
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
                onPressed: () => state.refreshXraySubscriptions(),
              ),
            ],
            const SizedBox(width: 7),
            ActionChip(
              avatar: Icon(Symbols.add_rounded, size: 15, color: scheme.primary),
              label: Text(
                MiliLocale.t('مدیریت زنجیره‌ها', 'Manage chains'),
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
              ),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ChainProxiesPage()),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),

      if (filteredDeployments.isNotEmpty) ...[
        BentoSectionLabel(
          MiliLocale.t('ورکرها و دامنه‌های کلودفلر', 'Cloudflare Workers & Pages'),
          icon: Symbols.cloud_done_rounded,
          trailing: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const CfAccountsPage()),
            ),
            child: Text(MiliLocale.t('اکانت‌ها', 'Accounts')),
          ),
        ),
        _buildResponsiveGrid(
          cols: cols,
          children: [
            for (final item in filteredDeployments)
              Builder(
                builder: (_) {
                  final key = AppState.deploymentKey(item.account, item.deployment);
                  final host = item.deployment.customDomain ?? item.deployment.host;
                  final ms = _xrayPings[key] ??
                      (key == selectedKey ? state.pingMs : null);
                  return CompactNodeCard(
                    title: item.deployment.host,
                    protocol: state.device.workerProtocol.toUpperCase(),
                    selected: key == selectedKey && state.exitNode != ExitNode.chain,
                    pingMs: ms,
                    testing: _pingingXray.contains(key),
                    dense: dense,
                    onTap: () {
                      state.selectDeployment(item.account, item.deployment);
                      if (state.exitNode == ExitNode.chain) {
                        state.setExitNode(ExitNode.worker);
                      }
                    },
                    onPingTap: () {
                      final target = state.profile.vless.cleanIps.isNotEmpty
                          ? state.profile.vless.cleanIps.first.trim()
                          : host;
                      _pingXrayKey(key, target, 443);
                    },
                  );
                },
              ),
          ],
        ),
        const SizedBox(height: 14),
      ],

      if (filteredChains.isNotEmpty) ...[
        BentoSectionLabel(
          MiliLocale.t('زنجیره پروکسی (خروجی)', 'Chain Proxies (Exit)'),
          icon: Symbols.link_rounded,
        ),
        _buildResponsiveGrid(
          cols: cols,
          children: [
            for (final chain in filteredChains)
              CompactNodeCard(
                title: chain.name,
                protocol: _chainProtocol(chain.link),
                selected: chain.id == activeChainId,
                pingMs: _xrayPings[chain.id] ??
                    (chain.id == activeChainId ? state.pingMs : null),
                testing: _pingingXray.contains(chain.id),
                dense: dense,
                onTap: () {
                  state.setExitChain(chain);
                  state.setExitNode(ExitNode.chain);
                },
                onPingTap: () {
                  final ep = _chainEndpoint(chain.link);
                  if (ep != null) _pingXrayKey(chain.id, ep.host, ep.port);
                },
              ),
          ],
        ),
      ],

      for (final xsub in state.xraySubscriptions) ...[
        BentoSectionLabel(
          '${xsub.name} (${xsub.nodes.length})',
          icon: Symbols.rss_feed_rounded,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: MiliLocale.t('بروزرسانی', 'Refresh'),
                icon: const Icon(Symbols.refresh_rounded, size: 18),
                onPressed: () => state.refreshXraySubscriptions(id: xsub.id),
              ),
              IconButton(
                tooltip: MiliLocale.t('حذف', 'Delete'),
                icon: Icon(Symbols.delete_outline_rounded, size: 18, color: scheme.error),
                onPressed: () => state.removeXraySubscription(xsub.id),
              ),
            ],
          ),
        ),
        if (xsub.usageFraction != null) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: xsub.usageFraction,
                minHeight: 5,
              ),
            ),
          ),
        ],
        _buildResponsiveGrid(
          cols: cols,
          children: [
            for (final node in xsub.nodes.where((n) => _query.isEmpty || n.name.toLowerCase().contains(_query)))
              CompactNodeCard(
                title: node.name,
                protocol: _chainProtocol(node.link),
                selected: state.selectedXraySubNode?.id == node.id,
                pingMs: _xrayPings[node.id] ??
                    (state.selectedXraySubNode?.id == node.id ? state.pingMs : null),
                testing: _pingingXray.contains(node.id),
                dense: dense,
                onTap: () => state.selectXraySubNode(node),
                onPingTap: () {
                  final ep = _chainEndpoint(node.link);
                  if (ep != null) _pingXrayKey(node.id, ep.host, ep.port);
                },
              ),
          ],
        ),
        const SizedBox(height: 10),
      ],

      if (filteredDeployments.isEmpty && filteredChains.isEmpty && state.xraySubscriptions.isEmpty)
        BentoSurface(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              M3eShapeBadge(
                shape: design.iconShape,
                size: 52,
                backgroundColor: scheme.primary.withValues(alpha: 0.12),
                child: Icon(Symbols.dns_rounded, color: scheme.primary),
              ),
              const SizedBox(height: 10),
              Text(
                MiliLocale.t('نودی یافت نشد', 'No nodes found'),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
              ),
              const SizedBox(height: 6),
              Text(
                MiliLocale.t(
                  'از بخش اکانت‌های کلودفلر یا زنجیره پروکسی نود اضافه کنید.',
                  'Add a worker or chain proxy to see nodes here.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _buildClashBody(
    BuildContext context,
    AppState state,
    int cols,
    bool dense,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);
    final engineName = state.isConcord ? 'Concord' : 'Mihomo';
    final subsCount = state.isConcord
        ? state.concordSubscriptions.length
        : state.mihomoSubscriptions.length;

    final activeGroup = _groups
        .where((g) => g.name == _selectedGroup)
        .firstOrNull;
    final nodes = (activeGroup?.nodes ?? const <MihomoNodeInfo>[]).where((n) {
      if (_query.isEmpty) return true;
      return n.name.toLowerCase().contains(_query);
    }).toList();

    return [
      // Quick bar: Subscriptions + Multi-Node Category Routing + Refresh
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            ActionChip(
              backgroundColor: scheme.primaryContainer,
              side: BorderSide(color: scheme.primary.withValues(alpha: 0.45)),
              avatar: Icon(Symbols.add_link_rounded, size: 16, color: scheme.primary),
              label: Text(
                MiliLocale.t('افزودن ساب', 'Add Sub'),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: scheme.primary,
                ),
              ),
              onPressed: () => _showAddSubscriptionDialog(context, state),
            ),
            const SizedBox(width: 7),
            ActionChip(
              avatar: Icon(Symbols.subscriptions_rounded, size: 15, color: scheme.primary),
              label: Text(
                '${MiliLocale.t('اشتراک‌ها', 'Subscriptions')} ($subsCount)',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
              ),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => state.isConcord
                      ? const ConcordPage()
                      : const MihomoPage(),
                ),
              ),
            ),
            const SizedBox(width: 7),
            ActionChip(
              avatar: Icon(Symbols.alt_route_rounded, size: 15, color: design.toneTeal),
              label: Text(
                MiliLocale.t('مسیریابی چندنوده', 'Multi-Node Routes'),
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
              ),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MihomoRoutesPage()),
              ),
            ),
            const SizedBox(width: 7),
            ActionChip(
              avatar: Icon(Symbols.refresh_rounded, size: 15, color: scheme.onSurfaceVariant),
              label: Text(
                MiliLocale.t('بروزرسانی', 'Refresh'),
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
              ),
              onPressed: _loadingGroups
                  ? null
                  : () async {
                      await state.refreshMihomoProviderInfo();
                      await _loadClashGroups();
                    },
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),

      // Proxy group pills (e.g. MILI, MILI-AI, MILI-STREAMING, ...)
      if (_groups.isNotEmpty) ...[
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final g in _groups) ...[
                _FilterPill(
                  label: '${g.name} (${g.nodes.length})',
                  selected: g.name == _selectedGroup,
                  onTap: () => setState(() => _selectedGroup = g.name),
                ),
                const SizedBox(width: 7),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],

      if (_loadingGroups && _groups.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 42),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (nodes.isEmpty)
        BentoSurface(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              M3eShapeBadge(
                shape: design.iconShape,
                size: 52,
                backgroundColor: scheme.primary.withValues(alpha: 0.12),
                child: Icon(Symbols.hub_rounded, color: scheme.primary),
              ),
              const SizedBox(height: 10),
              Text(
                state.isConnected
                    ? MiliLocale.t('نودی در این گروه یافت نشد', 'No nodes in this group')
                    : MiliLocale.t(
                        'برای مشاهده و تست نودهای $engineName ابتدا متصل شوید',
                        'Connect to load and switch $engineName nodes',
                      ),
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
              ),
              const SizedBox(height: 12),
              if (!state.isConnected)
                FilledButton.icon(
                  onPressed: state.isBusy ? null : state.toggle,
                  icon: const Icon(Symbols.play_arrow_rounded, size: 18),
                  label: Text(MiliLocale.t('اتصال با $engineName', 'Connect with $engineName')),
                ),
            ],
          ),
        )
      else
        _buildResponsiveGrid(
          cols: cols,
          children: [
            for (final node in nodes)
              CompactNodeCard(
                title: node.name,
                protocol: node.name == 'DIRECT'
                    ? 'DIRECT'
                    : node.name == 'REJECT'
                    ? 'BLOCK'
                    : engineName,
                pingMs: (node.delay != null && node.delay! > 0)
                    ? node.delay
                    : _clashPings[node.name],
                testing: _pingingClash.contains(node.name),
                selected: activeGroup?.now == node.name,
                dense: dense,
                onTap: () async {
                  if (_selectedGroup == null) return;
                  if (state.isConnected && state.isClashLike) {
                    final ok = await MihomoController.select(
                      _selectedGroup!,
                      node.name,
                    );
                    if (ok && mounted) {
                      await _loadClashGroups(silent: true);
                    }
                  } else {
                    final matchingRoute = state.mihomoRoutes.groups
                        .where((r) => r.groupName == _selectedGroup)
                        .firstOrNull;
                    if (matchingRoute != null) {
                      final updated = state.mihomoRoutes.update(
                        matchingRoute.id,
                        (item) => item.copyWith(selected: node.name),
                      );
                      await state.saveMihomoRoutes(updated);
                      await _loadClashGroups(silent: true);
                    }
                  }
                },
                onPingTap: _testingAll
                    ? null
                    : () => state.isConnected
                        ? _testActiveGroup()
                        : _pingClashNode(state, node.name),
              ),
          ],
        ),
    ];
  }

  Widget _buildResponsiveGrid({
    required int cols,
    required List<Widget> children,
  }) {
    const gap = 9.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = (constraints.maxWidth - gap * (cols - 1)) / cols;
        final itemHeight = cols >= 3 ? 72.0 : (cols == 2 ? 78.0 : 68.0);
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final child in children)
              SizedBox(
                width: itemWidth,
                height: itemHeight,
                child: child,
              ),
          ],
        );
      },
    );
  }
}

class _FilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final bool disabled;
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.selected,
    this.disabled = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);
    return Opacity(
      opacity: disabled ? 0.42 : 1.0,
      child: Material(
        color: selected ? scheme.primaryContainer : design.cardBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected
                ? scheme.primary.withValues(alpha: 0.48)
                : design.cardBorder,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            if (design.haptics) HapticFeedback.selectionClick();
            onTap();
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected
                    ? scheme.primary
                    : (disabled ? scheme.onSurfaceVariant : scheme.onSurface),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
