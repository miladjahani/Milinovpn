import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/mihomo_profile.dart';
import '../models/mihomo_routes.dart';
import '../models/settings.dart';
import '../models/xray_subscription.dart';
import '../services/proxy_uri.dart';
import 'node_editor_page.dart';
import '../services/mihomo_controller.dart';
import '../services/subscription_http.dart';
import '../services/subscription_parser.dart';
import '../services/xray_config.dart';
import '../state/app_state.dart';
import 'concord_page.dart';
import 'country_flag.dart';
import 'expressive.dart';
import 'm3e_shapes.dart';
import 'mihomo_page.dart';
import 'mihomo_routes_page.dart';
import 'mili_i18n.dart';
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
  if (trimmed.startsWith('mili://')) return 'MILI';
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
    if (pingMs! < 500) return const Color(0xFF2EAD68);
    if (pingMs! < 1000) return const Color(0xFFD9952B);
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

/// Standalone Subscription Nodes Client tab with 1-tap clipboard import,
/// clear active-node status, per-node & batch latency test, and a floating
/// Connect/Disconnect FAB (FlClash / v2rayNG style).
class NodesHubTab extends StatefulWidget {
  final VoidCallback? onOpenSettings;
  const NodesHubTab({super.key, this.onOpenSettings});

  @override
  State<NodesHubTab> createState() => _NodesHubTabState();
}

class _NodesHubTabState extends State<NodesHubTab> {
  final TextEditingController _search = TextEditingController();
  static const _kTabAll = '__all__';
  static const _kTabWizard = AppState.wizardSubId;
  static const _kTabSingle = '__single__';
  String _query = '';
  String _selectedSubTab = _kTabAll;
  String _selectedClashTab = _kTabAll;
  bool _sortByPing = false;
  List<MihomoGroupInfo> _groups = const [];
  String? _selectedGroup;
  bool _loadingGroups = false;
  bool _testingAll = false;
  final Map<String, int> _xrayPings = {};
  final Set<String> _pingingXray = {};
  final Map<String, int> _clashPings = {};
  final Set<String> _pingingClash = {};
  String? _lastLoadedEngine;
  bool _lastConnected = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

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

  Future<void> _pingAllXraySubNodes(AppState state, {List<ChainProxy>? onlyNodes}) async {
    if (_testingAll) return;
    setState(() => _testingAll = true);
    try {
      if (state.isConnected) {
        unawaited(state.testPing());
      }
      final source = onlyNodes ??
          <ChainProxy>[
            ...state.wizardNodes,
            ...state.singleNodes,
            for (final sub in state.xraySubscriptions) ...sub.nodes,
          ];
      final targets = <({String id, String host, int port})>[
        for (final node in source)
          if (_chainEndpoint(node.link) case final ep?)
            (id: node.id, host: ep.host, port: ep.port),
      ];
      for (int i = 0; i < targets.length; i += 6) {
        if (!mounted) return;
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
        if (!mounted) return;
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

  void _showHint(BuildContext context, String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  /// Picks the lowest-latency Xray subscription node (or first available) when
  /// the user taps the floating Connect button without pre-selecting a node.
  ChainProxy? _bestXraySubNode(AppState state) {
    final all = <ChainProxy>[
      ...state.wizardNodes,
      ...state.singleNodes,
      for (final s in state.xraySubscriptions) ...s.nodes,
    ];
    if (all.isEmpty) return null;
    ChainProxy? best;
    int? bestPing;
    for (final n in all) {
      final p = _xrayPings[n.id];
      if (p != null && p > 0 && (bestPing == null || p < bestPing)) {
        bestPing = p;
        best = n;
      }
    }
    return best ?? all.first;
  }

  Future<void> _handleFloatingConnect(BuildContext context, AppState state) async {
    if (state.isBusy) return;
    if (state.isConnected) {
      await state.disconnect();
      return;
    }
    if (state.isAether) {
      await state.toggle();
      return;
    }
    if (!state.isClashLike) {
      // Xray standalone subscription flow
      var target = state.selectedXraySubNode;
      if (target == null) {
        target = _bestXraySubNode(state);
        if (target == null) {
          _showHint(
            context,
            MiliLocale.t(
              'ابتدا یک لینک اشتراک اضافه کنید تا به نود متصل شوید.',
              'Add a subscription link first to connect to a node.',
            ),
          );
          await _showAddXraySubscriptionDialog(context, state);
          return;
        }
        await state.selectXraySubNode(target);
      } else if (state.device.connectionType != 'node') {
        await state.selectXraySubNode(target);
      }
      await state.connect();
      return;
    }
    // Mihomo / Concord flow
    final subs = state.isConcord
        ? state.concordSubscriptions
        : state.mihomoSubscriptions;
    if (subs.isEmpty && _groups.every((g) => g.nodes.isEmpty)) {
      _showHint(
        context,
        MiliLocale.t(
          'ابتدا یک لینک اشتراک اضافه کنید.',
          'Add a subscription link first.',
        ),
      );
      await _showAddClashSubscriptionDialog(context, state);
      return;
    }
    await state.connect();
  }

  Future<void> _quickPasteSubscription(BuildContext context, AppState state) async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final rawText = (clip?.text ?? '').trim();
    if (!mounted) return;
    if (rawText.isEmpty) {
      _showHint(
        context,
        MiliLocale.t('کلیپ‌بورد خالی است.', 'Clipboard is empty.'),
      );
      return;
    }
    // Check if clipboard contains one or more single proxy URIs (vless://, mili://, trojan://, vmess://, ss://, etc.)
    final parsedSingles = XraySubscription.parseBody(rawText, subId: 'clip');
    if (parsedSingles.isNotEmpty) {
      if (state.isAether) await state.setEngine('xray');
      ChainProxy? firstAdded;
      for (final n in parsedSingles) {
        final added = await state.addSingleNode(name: n.name, link: n.link);
        firstAdded ??= added;
      }
      if (!mounted) return;
      setState(() => _selectedSubTab = _kTabSingle);
      if (firstAdded != null && state.selectedXraySubNode == null) {
        await state.selectXraySubNode(firstAdded);
      }
      _showHint(
        context,
        MiliLocale.t(
          '${parsedSingles.length} نود تکی از کلیپ‌بورد اضافه شد.',
          'Imported ${parsedSingles.length} single node(s) from clipboard.',
        ),
      );
      return;
    }
    final url = SubscriptionHttp.cleanUrl(rawText);
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      _showHint(
        context,
        MiliLocale.t(
          'لینک اشتراک (http/https) یا کانفیگ معتبری در کلیپ‌بورد یافت نشد.',
          'No valid subscription URL or proxy URI found in clipboard.',
        ),
      );
      return;
    }
    if (state.isClashLike) {
      final isConcord = state.isConcord;
      final existing = isConcord ? state.concordSubscriptions : state.mihomoSubscriptions;
      final item = MihomoSubscription(
        id: '${isConcord ? 'c' : 'm'}_${DateTime.now().microsecondsSinceEpoch}',
        name: uri.host,
        url: url,
      );
      if (isConcord) {
        await state.saveConcordSubscriptions([...existing, item]);
      } else {
        await state.saveMihomoSubscriptions([...existing, item]);
      }
      if (!mounted) return;
      _showHint(
        context,
        MiliLocale.t('اشتراک «${uri.host}» اضافه شد؛ در حال دریافت نودها…', 'Added "${uri.host}"; fetching nodes…'),
      );
      await state.refreshMihomoProviderInfo();
      await _loadClashGroups();
    } else {
      if (state.isAether) {
        await state.setEngine('xray');
      }
      try {
        final added = await state.addXraySubscription(name: uri.host, url: url);
        if (!mounted) return;
        if (state.selectedXraySubNode == null && added.nodes.isNotEmpty) {
          await state.selectXraySubNode(added.nodes.first);
        }
        _showHint(
          context,
          MiliLocale.t(
            'اشتراک «${added.name}» با ${added.nodes.length} نود اضافه شد.',
            'Added "${added.name}" with ${added.nodes.length} nodes.',
          ),
        );
      } catch (e) {
        if (mounted) _showHint(context, e.toString());
      }
    }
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
              controller: urlCtrl,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: MiliLocale.t('لینک ساب (Base64 / URI)', 'Subscription URL'),
                hintText: 'https://...',
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: IconButton(
                  tooltip: MiliLocale.t('چسباندن از کلیپ‌بورد', 'Paste from clipboard'),
                  icon: const Icon(Symbols.content_paste_rounded, size: 19),
                  onPressed: () async {
                    final clip = await Clipboard.getData(Clipboard.kTextPlain);
                    final text = clip?.text?.trim() ?? '';
                    if (text.isNotEmpty) urlCtrl.text = text;
                  },
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: nameCtrl,
              decoration: InputDecoration(
                labelText: MiliLocale.t('نام اشتراک (اختیاری)', 'Name (optional)'),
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
    if (!mounted || ok != true || url.isEmpty) return;
    try {
      final added = await state.addXraySubscription(name: name, url: url);
      if (!mounted) return;
      if (state.selectedXraySubNode == null && added.nodes.isNotEmpty) {
        await state.selectXraySubNode(added.nodes.first);
      }
      _showHint(
        context,
        MiliLocale.t(
          'اشتراک «${added.name}» با ${added.nodes.length} نود اضافه شد.',
          'Added "${added.name}" with ${added.nodes.length} nodes.',
        ),
      );
    } catch (e) {
      if (mounted) _showHint(context, e.toString());
    }
  }

  Future<void> _showAddClashSubscriptionDialog(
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
                border: const OutlineInputBorder(),
                isDense: true,
                suffixIcon: IconButton(
                  tooltip: MiliLocale.t('چسباندن از کلیپ‌بورد', 'Paste from clipboard'),
                  icon: const Icon(Symbols.content_paste_rounded, size: 19),
                  onPressed: () async {
                    final clip = await Clipboard.getData(Clipboard.kTextPlain);
                    final text = clip?.text?.trim() ?? '';
                    if (text.isNotEmpty) urlCtrl.text = text;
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
                border: const OutlineInputBorder(),
                isDense: true,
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
    if (!mounted || ok != true || url.isEmpty) return;

    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      _showHint(
        context,
        MiliLocale.t(
          'لینک اشتراک معتبر نیست (باید با http یا https شروع شود).',
          'Invalid subscription URL (must start with http/https).',
        ),
      );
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
    _showHint(
      context,
      MiliLocale.t('اشتراک «$name» اضافه شد؛ در حال دریافت نودها…', 'Added "$name"; fetching nodes…'),
    );
    await state.refreshMihomoProviderInfo();
    await _loadClashGroups();
  }

  String? _activeNodeTitle(AppState state) {
    if (state.isAether) return state.activeNodeTitle;
    if (state.isClashLike) {
      final activeGroup = _groups
          .where((g) => g.name == _selectedGroup)
          .firstOrNull;
      return activeGroup?.now ?? state.activeNodeTitle;
    }
    if (state.mode == ConnectionMode.node) {
      return state.selectedXraySubNode?.name ?? state.nodeChain?.name;
    }
    return state.activeNodeTitle;
  }

  Future<bool> _confirmDelete(
    BuildContext context, {
    required String title,
    required String message,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(MiliLocale.t('انصراف', 'Cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(MiliLocale.t('حذف', 'Delete')),
          ),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);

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
    final totalXrayNodes = state.wizardNodes.length +
        state.singleNodes.length +
        state.xraySubscriptions.fold<int>(
          0,
          (sum, s) => sum + s.nodes.length,
        );
    final activeGroup = _groups
        .where((g) => g.name == _selectedGroup)
        .firstOrNull;
    final activeNode = _activeNodeTitle(state);

    final isConnected = state.isConnected;
    final isBusy = state.isBusy;
    final connectBg = isConnected
        ? const Color(0xFFEF4444)
        : (isBusy ? const Color(0xFFF59E0B) : scheme.primary);
    final connectFg = Colors.white;

    return Stack(
      children: [
        ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            miliHomeTopInset(context) + 6,
            16,
            220,
          ),
          children: [
            // Clean Header: Title + Add Sub button + Grid columns toggle
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        MiliLocale.t('نودهای اشتراک', 'Subscription Nodes'),
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        state.isAether
                            ? MiliLocale.t(
                                'هسته فعلی Aether است · برای ساب یکی از هسته‌های زیر را بزنید',
                                'Active core is Aether · pick Xray, Mihomo or Concord for subs',
                              )
                            : state.isClashLike
                            ? MiliLocale.t(
                                'کلاینت مستقل اشتراک · ${state.isConcord ? 'Concord' : 'Mihomo'} · ${activeGroup?.nodes.length ?? 0} نود',
                                'Standalone sub client · ${state.isConcord ? 'Concord' : 'Mihomo'} · ${activeGroup?.nodes.length ?? 0} nodes',
                              )
                            : MiliLocale.t(
                                'کلاینت مستقل اشتراک · Xray · $totalXrayNodes نود',
                                'Standalone sub client · Xray · $totalXrayNodes nodes',
                              ),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                // Prominent 1-tap + Sub button
                if (!state.isAether) ...[
                  Material(
                    color: scheme.primaryContainer,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: scheme.primary.withValues(alpha: 0.45)),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _showAddMenuSheet(context, state),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Symbols.add_rounded, size: 16, color: scheme.primary),
                            const SizedBox(width: 4),
                            Text(
                              MiliLocale.t('افزودن', 'Add'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: scheme.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                ],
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
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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

            // Active node & live status strip so user always knows what Connect does
            _buildActiveNodeStatusStrip(context, state, activeNode),
            const SizedBox(height: 10),

            // Clean 3-Core Subscription Switcher (Xray / Mihomo / Concord)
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
                    ('mihomo', 'Mihomo', Symbols.route_rounded),
                    ('concord', 'Concord', Symbols.hub_rounded),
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
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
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
                                size: 15,
                                color: state.engine == entry.$1
                                    ? scheme.primary
                                    : scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  entry.$2,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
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

            if (state.isAether)
              _buildAetherNoticeCard(context, state)
            else ...[
              // Search bar
              BentoSearchField(
                hint: MiliLocale.t(
                  'جستجوی نام نود، کشور یا پروتکل…',
                  'Search node, country or protocol…',
                ),
                value: _query,
                controller: _search,
                onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                onClear: () {
                  _search.clear();
                  setState(() => _query = '');
                },
              ),
              const SizedBox(height: 10),

              if (state.isClashLike)
                ..._buildClashBody(context, state, cols, dense)
              else
                ..._buildXraySubscriptionBody(context, state, cols, dense),
            ],
          ],
        ),

        // Stacked Floating Action Buttons: Mini Latency Test + Primary Connect FAB
        PositionedDirectional(
          end: 16,
          bottom: 96,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!state.isAether) ...[
                FloatingActionButton.small(
                  heroTag: 'nodes-hub-ping-fab',
                  tooltip: MiliLocale.t('تست پینگ نودها', 'Test node latency'),
                  onPressed: _testingAll
                      ? null
                      : (state.isClashLike &&
                              _selectedClashTab != _kTabWizard &&
                              _selectedClashTab != _kTabSingle)
                          ? _testActiveGroup
                          : () => _pingAllXraySubNodes(state),
                  backgroundColor: design.cardBg,
                  foregroundColor: scheme.primary,
                  elevation: 2,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: scheme.primary.withValues(alpha: 0.35)),
                  ),
                  child: (_testingAll || state.pinging)
                      ? SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: scheme.primary,
                          ),
                        )
                      : const Icon(Symbols.monitor_heart_rounded, size: 19),
                ),
                const SizedBox(height: 10),
              ],
              FloatingActionButton.extended(
                heroTag: 'nodes-hub-connect-fab',
                onPressed: isBusy
                    ? null
                    : () {
                        if (design.haptics) HapticFeedback.mediumImpact();
                        _handleFloatingConnect(context, state);
                      },
                backgroundColor: connectBg,
                foregroundColor: connectFg,
                elevation: 4,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                icon: isBusy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : Icon(
                        isConnected
                            ? Symbols.stop_rounded
                            : Symbols.power_settings_new_rounded,
                        size: 20,
                      ),
                label: Text(
                  isBusy
                      ? MiliLocale.t('در حال اتصال…', 'Connecting…')
                      : isConnected
                      ? MiliLocale.t('قطع اتصال', 'Disconnect')
                      : MiliLocale.t('اتصال', 'Connect'),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildActiveNodeStatusStrip(
    BuildContext context,
    AppState state,
    String? activeNode,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final statusColor = state.isConnected
        ? const Color(0xFF10B981)
        : (state.isBusy ? const Color(0xFFF59E0B) : scheme.onSurfaceVariant);
    final code = activeNode != null ? inferCountryFromNodeName(activeNode) : null;

    return BentoSurface(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(
              color: statusColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 9),
          if (code != null) ...[
            CountryFlagBadge.small(countryCode: code),
            const SizedBox(width: 7),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  activeNode != null
                      ? (state.isConnected
                          ? MiliLocale.t('متصل به $activeNode', 'Connected to $activeNode')
                          : MiliLocale.t('نود انتخابی: $activeNode', 'Selected: $activeNode'))
                      : MiliLocale.t('نودی انتخاب نشده است', 'No node selected yet'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  state.isConnected
                      ? MiliLocale.t(
                          'برای تغییر سرور، روی هر نود بزنید یا دکمه قطع اتصال را لمس کنید',
                          'Tap any node to switch or press Disconnect below',
                        )
                      : activeNode != null
                      ? MiliLocale.t(
                          'دکمه اتصال شناور پایین صفحه را بزنید',
                          'Tap the floating Connect button below',
                        )
                      : MiliLocale.t(
                          '۱) ساب اضافه کنید  ۲) نود را انتخاب کنید  ۳) اتصال بزنید',
                          '1) Add a sub  2) Pick a node  3) Tap Connect',
                        ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (state.isConnected && state.pingMs != null && state.pingMs! > 0) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${state.pingMs} ms',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF10B981),
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAetherNoticeCard(BuildContext context, AppState state) {
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);
    return BentoSurface(
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          M3eShapeBadge(
            shape: design.iconShape,
            size: 52,
            backgroundColor: scheme.primary.withValues(alpha: 0.12),
            child: Icon(Symbols.auto_awesome_rounded, color: scheme.primary),
          ),
          const SizedBox(height: 10),
          Text(
            MiliLocale.t(
              'هسته Aether مستقل است و به لینک ساب نیاز ندارد',
              'Aether is a standalone core and does not use subscriptions',
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
          ),
          const SizedBox(height: 6),
          Text(
            MiliLocale.t(
              'برای مدیریت و اتصال به نودهای لینک اشتراک، یکی از هسته‌های زیر را انتخاب کنید:',
              'To import and connect to subscription nodes, switch to one of these cores:',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.tonalIcon(
                onPressed: () => state.setEngine('xray'),
                icon: const Icon(Symbols.bolt_rounded, size: 17),
                label: const Text('Xray'),
              ),
              FilledButton.tonalIcon(
                onPressed: () => state.setEngine('mihomo'),
                icon: const Icon(Symbols.route_rounded, size: 17),
                label: const Text('Mihomo'),
              ),
              FilledButton.tonalIcon(
                onPressed: () => state.setEngine('concord'),
                icon: const Icon(Symbols.hub_rounded, size: 17),
                label: const Text('Concord'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGuidedEmptyState(
    BuildContext context,
    AppState state, {
    required String engineLabel,
    required VoidCallback onAdd,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);
    return BentoSurface(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          M3eShapeBadge(
            shape: design.iconShape,
            size: 54,
            backgroundColor: scheme.primary.withValues(alpha: 0.12),
            child: Icon(Symbols.rss_feed_rounded, color: scheme.primary),
          ),
          const SizedBox(height: 12),
          Text(
            MiliLocale.t(
              'هنوز اشتراکی برای $engineLabel اضافه نشده',
              'No $engineLabel subscriptions yet',
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5),
          ),
          const SizedBox(height: 8),
          Text(
            MiliLocale.t(
              '۱. لینک ساب خود را اضافه یا از کلیپ‌بورد پیست کنید\n'
              '۲. نود دلخواه را لمس کنید (یا تست پینگ بگیرید)\n'
              '۳. دکمه اتصال شناور پایین صفحه را بزنید',
              '1. Add or paste your subscription link\n'
              '2. Tap a node (or run latency test)\n'
              '3. Press the floating Connect button below',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              height: 1.55,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: onAdd,
                icon: const Icon(Symbols.add_link_rounded, size: 18),
                label: Text(MiliLocale.t('افزودن لینک اشتراک', 'Add Subscription')),
              ),
              OutlinedButton.icon(
                onPressed: () => _quickPasteSubscription(context, state),
                icon: const Icon(Symbols.content_paste_rounded, size: 17),
                label: Text(MiliLocale.t('چسباندن از کلیپ‌بورد', 'Paste Clipboard')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _showAddMenuSheet(BuildContext context, AppState state) async {
    final scheme = Theme.of(context).colorScheme;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(Symbols.content_paste_rounded, color: scheme.primary),
              title: Text(
                MiliLocale.t('چسباندن از کلیپ‌بورد (لینک ساب یا نود تکی)', 'Import from clipboard (Sub or Node URI)'),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
              ),
              subtitle: Text(
                MiliLocale.t('تشخیص خودکار http/https، VLESS، MiLi-Swarm، Trojan، VMess و SS', 'Auto-detects sub links and single node URIs'),
                style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                _quickPasteSubscription(context, state);
              },
            ),
            ListTile(
              leading: Icon(Symbols.add_circle_outline_rounded, color: scheme.primary),
              title: Text(
                MiliLocale.t('افزودن نود تکی (ویرایشگر کامل)', 'Add single node (Full editor)'),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
              ),
              subtitle: Text(
                MiliLocale.t('ساخت دستی VLESS، MiLi-Swarm، Trojan، VMess، SS و Hysteria2', 'Create VLESS, MiLi-Swarm, Trojan, VMess, SS or Hysteria2'),
                style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                _openNodeEditor(context, state);
              },
            ),
            ListTile(
              leading: Icon(Symbols.rss_feed_rounded, color: scheme.primary),
              title: Text(
                MiliLocale.t('افزودن لینک اشتراک جدید', 'Add subscription URL'),
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5),
              ),
              onTap: () {
                Navigator.of(ctx).pop();
                if (state.isClashLike) {
                  _showAddClashSubscriptionDialog(context, state);
                } else {
                  _showAddXraySubscriptionDialog(context, state);
                }
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _openNodeEditor(
    BuildContext context,
    AppState state, {
    ChainProxy? existing,
    String? subId,
  }) async {
    final res = await Navigator.of(context).push<NodeEditorResult>(
      MaterialPageRoute(
        builder: (_) => NodeEditorPage(existing: existing),
      ),
    );
    if (!mounted || res == null) return;
    if (res.deleted && existing != null) {
      await state.deleteNode(existing.id, subId: subId);
      if (mounted) {
        _showHint(
          context,
          subId == _kTabWizard
              ? MiliLocale.t('نود «${existing.name}» به پیش‌فرض ویزارد برگشت.', 'Reset "${existing.name}" to Wizard defaults.')
              : MiliLocale.t('نود «${existing.name}» حذف شد.', 'Deleted "${existing.name}".'),
        );
      }
      return;
    }
    final edited = res.node;
    if (edited == null) return;
    if (existing == null) {
      final created = await state.addSingleNode(name: edited.name, link: edited.link);
      if (!mounted) return;
      setState(() => _selectedSubTab = _kTabSingle);
      await state.selectXraySubNode(created);
      if (mounted) {
        _showHint(context, MiliLocale.t('نود «${created.name}» اضافه و انتخاب شد.', 'Added & selected "${created.name}".'));
      }
    } else {
      await state.updateNode(edited, subId: subId);
      if (mounted) {
        _showHint(context, MiliLocale.t('تغییرات نود «${edited.name}» ذخیره شد.', 'Saved "${edited.name}".'));
      }
    }
  }

  Future<void> _showEditXraySubDialog(
    BuildContext context,
    AppState state,
    XraySubscription sub,
  ) async {
    final nameCtrl = TextEditingController(text: sub.name);
    final urlCtrl = TextEditingController(text: sub.url);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(MiliLocale.t('ویرایش اشتراک', 'Edit Subscription')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: InputDecoration(
                labelText: MiliLocale.t('نام اشتراک', 'Name'),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: urlCtrl,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: MiliLocale.t('لینک اشتراک', 'Subscription URL'),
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
            child: Text(MiliLocale.t('ذخیره', 'Save')),
          ),
        ],
      ),
    );
    final name = nameCtrl.text.trim();
    final url = urlCtrl.text.trim();
    nameCtrl.dispose();
    urlCtrl.dispose();
    if (!mounted || ok != true) return;
    final parsed = Uri.tryParse(url);
    if (url.isEmpty || parsed == null || !parsed.hasScheme || parsed.host.isEmpty) {
      _showHint(context, MiliLocale.t('لینک اشتراک معتبر نیست.', 'Invalid subscription URL.'));
      return;
    }
    await state.updateXraySubscription(sub.id, name: name, url: url);
    if (mounted) {
      _showHint(context, MiliLocale.t('اشتراک «$name» ویرایش شد.', 'Updated "$name".'));
    }
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    var val = bytes.toDouble();
    var idx = 0;
    while (val >= 1024 && idx < units.length - 1) {
      val /= 1024;
      idx++;
    }
    return '${val.toStringAsFixed(val >= 100 ? 0 : 1)} ${units[idx]}';
  }

  String _maskEndpoint(String link) {
    final ep = _chainEndpoint(link);
    if (ep == null) return '';
    final h = ep.host;
    final masked = h.length <= 8
        ? h
        : '${h.substring(0, (h.length * 0.65).floor())}***';
    return '$masked : ${ep.port}';
  }

  String _nodeTechBadge(String link) {
    try {
      final p = ProxyUri.parse(link);
      if (p.protocol == 'mili') {
        final mode = (p['mode'] ?? 'fast').toLowerCase();
        final dm = (p['dialMode'] ?? p['dm'] ?? '').trim();
        return dm.isNotEmpty ? 'SWARM / $mode / dialMode' : 'SWARM / $mode';
      }
      final net = (p['type'] ?? '').toLowerCase();
      final sec = (p['security'] ?? '').toLowerCase();
      final parts = <String>[
        p.protocol.toUpperCase(),
        if (net.isNotEmpty) net,
        if (sec.isNotEmpty && sec != 'none') sec,
      ];
      return parts.join(' / ');
    } catch (_) {
      return _chainProtocol(link);
    }
  }

  Future<void> _selectAndMaybeSwitchXrayNode(
    BuildContext context,
    AppState state,
    ChainProxy node,
  ) async {
    await state.selectXraySubNode(node);
    if (!mounted) return;
    if (state.isConnected && !state.isAether) {
      _showHint(
        context,
        MiliLocale.t(
          'در حال جابه‌جایی به «${node.name}»…',
          'Switching to "${node.name}"…',
        ),
      );
      await state.reconnect();
    } else {
      _showHint(
        context,
        MiliLocale.t(
          'نود «${node.name}» انتخاب شد — دکمه اتصال را بزنید',
          'Selected "${node.name}" — tap Connect',
        ),
      );
    }
  }

  Future<void> _showEditClashSubDialog(
    BuildContext context,
    AppState state,
    MihomoSubscription sub,
  ) async {
    final nameCtrl = TextEditingController(text: sub.name);
    final urlCtrl = TextEditingController(text: sub.url);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(MiliLocale.t('ویرایش اشتراک', 'Edit Subscription')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: InputDecoration(
                labelText: MiliLocale.t('نام اشتراک', 'Name'),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: urlCtrl,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: MiliLocale.t('لینک اشتراک', 'Subscription URL'),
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
            child: Text(MiliLocale.t('ذخیره', 'Save')),
          ),
        ],
      ),
    );
    final name = nameCtrl.text.trim();
    final url = urlCtrl.text.trim();
    nameCtrl.dispose();
    urlCtrl.dispose();
    if (!mounted || ok != true) return;
    final parsed = Uri.tryParse(url);
    if (url.isEmpty || parsed == null || !parsed.hasScheme || parsed.host.isEmpty) {
      _showHint(context, MiliLocale.t('لینک اشتراک معتبر نیست.', 'Invalid subscription URL.'));
      return;
    }
    await state.updateClashSubscription(
      sub.id,
      name: name,
      url: url,
      isConcord: state.isConcord,
    );
    if (!mounted) return;
    await state.refreshMihomoProviderInfo();
    if (!mounted) return;
    await _loadClashGroups(silent: true);
    if (mounted) {
      _showHint(context, MiliLocale.t('اشتراک ذخیره شد.', 'Subscription updated.'));
    }
  }

  Widget _buildArasNodeCard(
    BuildContext context,
    AppState state, {
    required ChainProxy node,
    required String? subId,
    required bool selected,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);
    final ping = _xrayPings[node.id] ?? (selected ? state.pingMs : null);
    final testing = _pingingXray.contains(node.id);
    final code = inferCountryFromNodeName(node.name);
    final endpoint = _maskEndpoint(node.link);
    final techBadge = _nodeTechBadge(node.link);
    final pingColor = (ping == null || ping <= 0)
        ? scheme.onSurfaceVariant
        : (ping < 500
            ? const Color(0xFF2EAD68)
            : (ping < 1000 ? const Color(0xFFD9952B) : const Color(0xFFD95850)));

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: selected
            ? Color.alphaBlend(scheme.primary.withValues(alpha: 0.14), design.cardBg)
            : design.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected ? scheme.primary.withValues(alpha: 0.72) : design.cardBorder,
          width: selected ? 1.5 : 0.9,
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            if (design.haptics) HapticFeedback.selectionClick();
            _selectAndMaybeSwitchXrayNode(context, state, node);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Left/Start info column (Title, masked host:port, protocol pill)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (code != null) ...[
                            CountryFlagBadge.small(countryCode: code),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              node.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: selected ? FontWeight.w900 : FontWeight.w800,
                                color: selected ? scheme.primary : scheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (endpoint.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          endpoint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: scheme.primary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              techBadge,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                          if (subId == _kTabWizard) ...[
                            const SizedBox(width: 5),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                              decoration: BoxDecoration(
                                color: (state.isWizardNodeOverridden(node.id)
                                        ? const Color(0xFFD9952B)
                                        : const Color(0xFF2EAD68))
                                    .withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                state.isWizardNodeOverridden(node.id)
                                    ? MiliLocale.t('ویرایش‌شده', 'Edited')
                                    : MiliLocale.t('ویزارد', 'Wizard'),
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: state.isWizardNodeOverridden(node.id)
                                      ? const Color(0xFFD9952B)
                                      : const Color(0xFF2EAD68),
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 8),
                          if (testing)
                            SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.8,
                                color: scheme.primary,
                              ),
                            )
                          else if (ping != null && ping > 0)
                            Text(
                              '$ping ms',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: pingColor,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                // ArasClient Action Icons (Ping, Share/Copy, Edit, Delete)
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                          tooltip: MiliLocale.t('کپی لینک', 'Copy URI'),
                          icon: const Icon(Symbols.share_rounded, size: 17),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: node.link));
                            _showHint(context, MiliLocale.t('لینک نود کپی شد.', 'Node URI copied.'));
                          },
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                          tooltip: MiliLocale.t('ویرایش نود', 'Edit node'),
                          icon: const Icon(Symbols.edit_rounded, size: 17),
                          onPressed: () => _openNodeEditor(
                            context,
                            state,
                            existing: node,
                            subId: subId,
                          ),
                        ),
                        if (subId != _kTabWizard)
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                            tooltip: MiliLocale.t('حذف نود', 'Delete node'),
                            icon: Icon(Symbols.delete_outline_rounded, size: 17, color: scheme.error),
                            onPressed: () async {
                              final confirmed = await _confirmDelete(
                                context,
                                title: MiliLocale.t('حذف نود؟', 'Delete node?'),
                                message: MiliLocale.t(
                                  'نود «${node.name}» به‌صورت دائمی حذف شود؟',
                                  'Permanently delete "${node.name}"?',
                                ),
                              );
                              if (!confirmed || !mounted) return;
                              await state.deleteNode(node.id, subId: subId);
                              if (mounted) {
                                _showHint(context, MiliLocale.t('نود «${node.name}» حذف شد.', 'Deleted "${node.name}".'));
                              }
                            },
                          )
                        else if (state.isWizardNodeOverridden(node.id))
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                            tooltip: MiliLocale.t('بازگردانی پیش‌فرض ویزارد', 'Reset to Wizard default'),
                            icon: const Icon(Symbols.restart_alt_rounded, size: 17, color: Color(0xFFD9952B)),
                            onPressed: () async {
                              await state.deleteNode(node.id, subId: subId);
                              if (mounted) {
                                _showHint(context, MiliLocale.t('نود «${node.name}» به پیش‌فرض ویزارد برگشت.', 'Reset "${node.name}" to Wizard defaults.'));
                              }
                            },
                          ),
                      ],
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 28),
                      tooltip: MiliLocale.t('تست پینگ', 'Test ping'),
                      icon: Icon(Symbols.speed_rounded, size: 18, color: const Color(0xFFD9952B)),
                      onPressed: () {
                        final ep = _chainEndpoint(node.link);
                        if (ep != null) _pingXrayKey(node.id, ep.host, ep.port);
                      },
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

  List<Widget> _buildXraySubscriptionBody(
    BuildContext context,
    AppState state,
    int cols,
    bool dense,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);
    final subs = state.xraySubscriptions;
    final singles = state.singleNodes;
    final wizards = state.wizardNodes;

    // Reset tab selection cleanly if selected subscription was deleted
    final activeSub = subs.where((s) => s.id == _selectedSubTab).firstOrNull;
    if (_selectedSubTab != _kTabAll &&
        _selectedSubTab != _kTabWizard &&
        _selectedSubTab != _kTabSingle &&
        activeSub == null) {
      _selectedSubTab = subs.isNotEmpty ? subs.first.id : _kTabAll;
    }

    final totalAll = wizards.length + singles.length + subs.fold<int>(0, (acc, s) => acc + s.nodes.length);

    // Collect visible (node, subId) pairs for the active horizontal tab
    final entries = <({ChainProxy node, String? subId})>[
      if (_selectedSubTab == _kTabAll || _selectedSubTab == _kTabWizard)
        for (final n in wizards) (node: n, subId: _kTabWizard),
      if (_selectedSubTab == _kTabAll || _selectedSubTab == _kTabSingle)
        for (final n in singles) (node: n, subId: null),
      if (_selectedSubTab == _kTabAll)
        for (final sub in subs)
          for (final n in sub.nodes) (node: n, subId: sub.id)
      else if (activeSub != null)
        for (final n in activeSub.nodes) (node: n, subId: activeSub.id),
    ];

    final filtered = entries.where((e) {
      if (_query.isEmpty) return true;
      final hay = '${e.node.name} ${_nodeTechBadge(e.node.link)} ${e.node.link}'.toLowerCase();
      return hay.contains(_query);
    }).toList();

    if (_sortByPing) {
      filtered.sort((a, b) {
        final pa = _xrayPings[a.node.id] ?? 999999;
        final pb = _xrayPings[b.node.id] ?? 999999;
        return pa.compareTo(pb);
      });
    }

    return [
      // 1. Horizontal Scrollable Subscription Tabs (ArasClient style — NEVER stacked vertically)
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        decoration: BoxDecoration(
          color: design.cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: design.cardBorder),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _FilterPill(
                label: '${MiliLocale.t("همه", "All")} ($totalAll)',
                selected: _selectedSubTab == _kTabAll,
                onTap: () => setState(() => _selectedSubTab = _kTabAll),
              ),
              if (wizards.isNotEmpty) ...[
                const SizedBox(width: 6),
                _FilterPill(
                  label: '${MiliLocale.t("ویزارد", "Wizard")} (${wizards.length})',
                  selected: _selectedSubTab == _kTabWizard,
                  onTap: () => setState(() => _selectedSubTab = _kTabWizard),
                ),
              ],
              const SizedBox(width: 6),
              _FilterPill(
                label: '${MiliLocale.t("نودهای تکی", "Single Nodes")} (${singles.length})',
                selected: _selectedSubTab == _kTabSingle,
                onTap: () => setState(() => _selectedSubTab = _kTabSingle),
              ),
              for (final sub in subs) ...[
                const SizedBox(width: 6),
                _FilterPill(
                  label: '${sub.name} (${sub.nodes.length})',
                  selected: _selectedSubTab == sub.id,
                  onTap: () => setState(() => _selectedSubTab = sub.id),
                ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 10),

      // 2. ArasClient-Style Active Subscription Header + Action Toolbar
      if (activeSub != null)
        BentoSurface(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Symbols.rss_feed_rounded, size: 18, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      activeSub.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
                    ),
                  ),
                  Text(
                    activeSub.totalBytes != null && activeSub.totalBytes! > 0
                        ? '${_formatBytes(activeSub.usedBytes)} / ${_formatBytes(activeSub.totalBytes!)}'
                        : (activeSub.usedBytes > 0
                            ? '${_formatBytes(activeSub.usedBytes)} · ${MiliLocale.t("نامحدود", "Unlimited")}'
                            : '${activeSub.nodes.length} ${MiliLocale.t("نود", "nodes")}'),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              if (activeSub.usageFraction != null) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: activeSub.usageFraction,
                    minHeight: 5,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  IconButton(
                    tooltip: MiliLocale.t('بروزرسانی ساب', 'Refresh sub'),
                    icon: const Icon(Symbols.refresh_rounded, size: 20),
                    onPressed: () async {
                      await state.refreshXraySubscriptions(id: activeSub.id);
                      if (mounted) {
                        _showHint(context, MiliLocale.t('اشتراک بروزرسانی شد.', 'Subscription refreshed.'));
                      }
                    },
                  ),
                  IconButton(
                    tooltip: MiliLocale.t('ویرایش ساب', 'Edit sub'),
                    icon: const Icon(Symbols.edit_rounded, size: 20, color: Color(0xFF2EAD68)),
                    onPressed: () => _showEditXraySubDialog(context, state, activeSub),
                  ),
                  IconButton(
                    tooltip: MiliLocale.t('تست پینگ همه نودها', 'Ping all nodes'),
                    icon: const Icon(Symbols.speed_rounded, size: 20, color: Color(0xFFD9952B)),
                    onPressed: _testingAll
                        ? null
                        : () => _pingAllXraySubNodes(state, onlyNodes: activeSub.nodes),
                  ),
                  IconButton(
                    tooltip: MiliLocale.t('مرتب‌سازی بر اساس پینگ', 'Sort by ping'),
                    icon: Icon(
                      Symbols.filter_list_rounded,
                      size: 20,
                      color: _sortByPing ? scheme.primary : scheme.onSurfaceVariant,
                    ),
                    onPressed: () => setState(() => _sortByPing = !_sortByPing),
                  ),
                  IconButton(
                    tooltip: MiliLocale.t('کپی لینک ساب', 'Copy sub URL'),
                    icon: const Icon(Symbols.content_copy_rounded, size: 19),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: activeSub.url));
                      _showHint(context, MiliLocale.t('لینک اشتراک کپی شد.', 'Subscription URL copied.'));
                    },
                  ),
                  IconButton(
                    tooltip: MiliLocale.t('حذف ساب', 'Delete sub'),
                    icon: Icon(Symbols.delete_outline_rounded, size: 20, color: scheme.error),
                    onPressed: () async {
                      final confirmed = await _confirmDelete(
                        context,
                        title: MiliLocale.t('حذف اشتراک؟', 'Delete subscription?'),
                        message: MiliLocale.t(
                          'اشتراک «${activeSub.name}» و همه نودهای آن حذف شوند؟',
                          'Delete "${activeSub.name}" and all its nodes?',
                        ),
                      );
                      if (!confirmed || !mounted) return;
                      await state.removeXraySubscription(activeSub.id);
                      if (mounted) {
                        setState(() => _selectedSubTab = _kTabAll);
                        _showHint(context, MiliLocale.t('اشتراک حذف شد.', 'Subscription deleted.'));
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        )
      else
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ActionChip(
                backgroundColor: scheme.primaryContainer,
                side: BorderSide(color: scheme.primary.withValues(alpha: 0.45)),
                avatar: Icon(Symbols.add_rounded, size: 16, color: scheme.primary),
                label: Text(
                  MiliLocale.t('افزودن نود تکی', 'Add Single Node'),
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: scheme.primary),
                ),
                onPressed: () => _openNodeEditor(context, state),
              ),
              const SizedBox(width: 7),
              ActionChip(
                avatar: Icon(Symbols.content_paste_rounded, size: 15, color: scheme.primary),
                label: Text(
                  MiliLocale.t('چسباندن سریع', 'Quick Paste'),
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                onPressed: () => _quickPasteSubscription(context, state),
              ),
              const SizedBox(width: 7),
              ActionChip(
                avatar: Icon(
                  Symbols.sort_rounded,
                  size: 15,
                  color: _sortByPing ? scheme.primary : scheme.onSurfaceVariant,
                ),
                label: Text(
                  _sortByPing
                      ? MiliLocale.t('مرتب: پینگ', 'Sort: Ping')
                      : MiliLocale.t('مرتب‌سازی پینگ', 'Sort Ping'),
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                onPressed: () => setState(() => _sortByPing = !_sortByPing),
              ),
              if (subs.isNotEmpty) ...[
                const SizedBox(width: 7),
                ActionChip(
                  avatar: Icon(Symbols.refresh_rounded, size: 15, color: scheme.onSurfaceVariant),
                  label: Text(
                    MiliLocale.t('بروزرسانی ساب‌ها', 'Refresh Subs'),
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                  onPressed: () async {
                    await state.refreshXraySubscriptions();
                    if (mounted) {
                      _showHint(context, MiliLocale.t('اشتراک‌ها بروزرسانی شدند.', 'Subscriptions refreshed.'));
                    }
                  },
                ),
              ],
            ],
          ),
        ),
      const SizedBox(height: 10),

      // 3. Node List / Grid for the Selected Tab
      if (totalAll == 0)
        _buildGuidedEmptyState(
          context,
          state,
          engineLabel: 'Xray / Swarm',
          onAdd: () => _showAddMenuSheet(context, state),
        )
      else if (filtered.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Center(
            child: Text(
              _selectedSubTab == _kTabSingle
                  ? MiliLocale.t('هنوز نود تکی اضافه نشده — از دکمه «افزودن» استفاده کنید.', 'No single nodes yet — tap Add above.')
                  : MiliLocale.t('نودی با این جستجو یافت نشد.', 'No matching nodes.'),
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
        )
      else if (cols == 1)
        for (final entry in filtered)
          _buildArasNodeCard(
            context,
            state,
            node: entry.node,
            subId: entry.subId,
            selected: state.selectedXraySubNode?.id == entry.node.id,
          )
      else
        _buildResponsiveGrid(
          cols: cols,
          children: [
            for (final entry in filtered)
              CompactNodeCard(
                title: entry.node.name,
                protocol: _chainProtocol(entry.node.link),
                selected: state.selectedXraySubNode?.id == entry.node.id,
                pingMs: _xrayPings[entry.node.id] ??
                    (state.selectedXraySubNode?.id == entry.node.id ? state.pingMs : null),
                testing: _pingingXray.contains(entry.node.id),
                dense: dense,
                onTap: () => _selectAndMaybeSwitchXrayNode(context, state, entry.node),
                onLongPress: () => _openNodeEditor(
                  context,
                  state,
                  existing: entry.node,
                  subId: entry.subId,
                ),
                onPingTap: () {
                  final ep = _chainEndpoint(entry.node.link);
                  if (ep != null) _pingXrayKey(entry.node.id, ep.host, ep.port);
                },
              ),
          ],
        ),
    ];
  }

  Widget _buildArasClashNodeCard(
    BuildContext context,
    AppState state, {
    required MihomoNodeInfo node,
    required String engineName,
    required bool selected,
    required String targetGroup,
    ParsedSubNode? parsedMeta,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);
    final ping = (node.delay != null && node.delay! > 0)
        ? node.delay
        : _clashPings[node.name];
    final testing = _pingingClash.contains(node.name);
    final country = inferCountryFromNodeName(node.name);
    final proto = node.name == 'DIRECT'
        ? 'DIRECT'
        : node.name == 'REJECT'
        ? 'BLOCK'
        : (parsedMeta?.protocol.isNotEmpty == true
            ? parsedMeta!.protocol.toUpperCase()
            : engineName.toUpperCase());
    final endpoint = parsedMeta != null && parsedMeta.server.isNotEmpty
        ? '${parsedMeta.server}:${parsedMeta.port}'
        : '';

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected
            ? scheme.primaryContainer.withValues(alpha: 0.45)
            : design.cardBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? scheme.primary : design.cardBorder,
            width: selected ? 1.8 : 1.0,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () async {
            await state.selectClashNode(node.name, groupName: targetGroup);
            if (state.isConnected && state.isClashLike) {
              final ok = await MihomoController.select(targetGroup, node.name);
              if (ok && mounted) {
                await _loadClashGroups(silent: true);
                _showHint(
                  context,
                  MiliLocale.t('نود فعال: ${node.name}', 'Active node: ${node.name}'),
                );
              }
            } else {
              await _loadClashGroups(silent: true);
              if (mounted) {
                _showHint(
                  context,
                  MiliLocale.t(
                    'نود «${node.name}» انتخاب شد — دکمه اتصال را بزنید',
                    'Selected "${node.name}" — tap Connect',
                  ),
                );
              }
            }
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (country != null) ...[
                      CountryFlagBadge.small(countryCode: country),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        node.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                          color: selected ? scheme.primary : scheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (testing)
                      SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: scheme.primary,
                        ),
                      )
                    else if (ping != null && ping > 0)
                      Text(
                        '$ping ms',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: ping < 250
                              ? const Color(0xFF2EAD68)
                              : (ping < 600
                                  ? const Color(0xFFD9952B)
                                  : scheme.error),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        proto,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                    if (endpoint.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          endpoint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 28),
                      tooltip: MiliLocale.t('کپی مشخصات نود', 'Copy node info'),
                      icon: const Icon(Symbols.content_copy_rounded, size: 17),
                      onPressed: () {
                        final copyText = parsedMeta != null
                            ? '${node.name} | ${parsedMeta.protocol} | ${parsedMeta.server}:${parsedMeta.port}'
                            : node.name;
                        Clipboard.setData(ClipboardData(text: copyText));
                        _showHint(
                          context,
                          MiliLocale.t('مشخصات نود کپی شد.', 'Node info copied.'),
                        );
                      },
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 28),
                      tooltip: MiliLocale.t('تست پینگ', 'Test ping'),
                      icon: const Icon(Symbols.speed_rounded, size: 18, color: Color(0xFFD9952B)),
                      onPressed: _testingAll
                          ? null
                          : () => _pingClashNode(state, node.name),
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

  List<Widget> _buildClashBody(
    BuildContext context,
    AppState state,
    int cols,
    bool dense,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);
    final engineName = state.isConcord ? 'Concord' : 'Mihomo';
    final subs = state.isConcord
        ? state.concordSubscriptions
        : state.mihomoSubscriptions;
    final subsCount = subs.length;
    final wizards = state.wizardNodes;
    final singles = state.singleNodes;

    // Reset tab selection cleanly if selected subscription was deleted
    final activeSub = subs.where((sub) => sub.id == _selectedClashTab).firstOrNull;
    if (_selectedClashTab != _kTabAll &&
        _selectedClashTab != _kTabWizard &&
        _selectedClashTab != _kTabSingle &&
        activeSub == null) {
      _selectedClashTab = _kTabAll;
    }

    final activeGroup = _groups
        .where((g) => g.name == _selectedGroup)
        .firstOrNull;

    // Build visible Clash nodes: when a specific subscription tab is selected,
    // filter to that subscription's parsed nodes (if cached) or fall back to activeGroup.
    final List<ParsedSubNode> cachedForActiveSub = activeSub != null
        ? (state.cachedSubNodes[activeSub.url] ?? const <ParsedSubNode>[])
        : const <ParsedSubNode>[];
    final cachedSubNames = {for (final n in cachedForActiveSub) n.name};

    List<MihomoNodeInfo> clashNodes;
    if (activeSub != null && cachedForActiveSub.isNotEmpty) {
      final liveByName = {
        for (final n in (activeGroup?.nodes ?? const <MihomoNodeInfo>[])) n.name: n,
      };
      clashNodes = [
        for (final cn in cachedForActiveSub)
          liveByName[cn.name] ?? MihomoNodeInfo(cn.name, null),
      ];
    } else if (activeSub != null && cachedSubNames.isNotEmpty) {
      clashNodes = (activeGroup?.nodes ?? const <MihomoNodeInfo>[])
          .where((n) => cachedSubNames.contains(n.name))
          .toList();
    } else {
      clashNodes = (activeGroup?.nodes ?? const <MihomoNodeInfo>[]).toList();
    }

    clashNodes = clashNodes.where((n) {
      if (_query.isEmpty) return true;
      return n.name.toLowerCase().contains(_query);
    }).toList();

    if (_sortByPing) {
      clashNodes.sort((a, b) {
        final pa = (a.delay != null && a.delay! > 0)
            ? a.delay!
            : (_clashPings[a.name] ?? 999999);
        final pb = (b.delay != null && b.delay! > 0)
            ? b.delay!
            : (_clashPings[b.name] ?? 999999);
        return pa.compareTo(pb);
      });
    }

    // Wizard / Single ChainProxy entries for ArasClient parity in Mihomo & Concord
    final chainEntries = <({ChainProxy node, String? subId})>[
      if (_selectedClashTab == _kTabWizard)
        for (final n in wizards) (node: n, subId: _kTabWizard),
      if (_selectedClashTab == _kTabSingle)
        for (final n in singles) (node: n, subId: null),
    ].where((e) {
      if (_query.isEmpty) return true;
      final hay = '${e.node.name} ${_nodeTechBadge(e.node.link)} ${e.node.link}'.toLowerCase();
      return hay.contains(_query);
    }).toList();

    if (_sortByPing && chainEntries.isNotEmpty) {
      chainEntries.sort((a, b) {
        final pa = _xrayPings[a.node.id] ?? 999999;
        final pb = _xrayPings[b.node.id] ?? 999999;
        return pa.compareTo(pb);
      });
    }

    final totalAll = (activeGroup?.nodes.length ?? 0);
    final activeInfo = activeSub != null
        ? state.mihomoProviderInfo[activeSub.url]
        : null;

    return [
      // 1. Horizontal Scrollable Subscription & Source Tabs (ArasClient parity)
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        decoration: BoxDecoration(
          color: design.cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: design.cardBorder),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _FilterPill(
                label: '${MiliLocale.t("همه", "All")} ($totalAll)',
                selected: _selectedClashTab == _kTabAll,
                onTap: () => setState(() => _selectedClashTab = _kTabAll),
              ),
              if (wizards.isNotEmpty) ...[
                const SizedBox(width: 6),
                _FilterPill(
                  label: '${MiliLocale.t("ویزارد", "Wizard")} (${wizards.length})',
                  selected: _selectedClashTab == _kTabWizard,
                  onTap: () => setState(() => _selectedClashTab = _kTabWizard),
                ),
              ],
              const SizedBox(width: 6),
              _FilterPill(
                label: '${MiliLocale.t("نودهای تکی", "Single Nodes")} (${singles.length})',
                selected: _selectedClashTab == _kTabSingle,
                onTap: () => setState(() => _selectedClashTab = _kTabSingle),
              ),
              for (final sub in subs) ...[
                const SizedBox(width: 6),
                _FilterPill(
                  label: '${sub.name} (${(state.cachedSubNodes[sub.url] ?? const []).length})',
                  selected: _selectedClashTab == sub.id,
                  onTap: () => setState(() => _selectedClashTab = sub.id),
                ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 10),

      // 2. ArasClient Subscription Header + Usage Bar + Action Toolbar (for active Clash sub)
      if (activeSub != null)
        BentoSurface(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Symbols.rss_feed_rounded, size: 18, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      activeSub.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900),
                    ),
                  ),
                  Text(
                    activeInfo != null && activeInfo.total > 0
                        ? '${_formatBytes(activeInfo.used)} / ${_formatBytes(activeInfo.total)}'
                        : (activeInfo != null && activeInfo.used > 0
                            ? '${_formatBytes(activeInfo.used)} · ${MiliLocale.t("نامحدود", "Unlimited")}'
                            : '${cachedForActiveSub.length} ${MiliLocale.t("نود", "nodes")}'),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              if (activeInfo?.fraction != null) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: activeInfo!.fraction,
                    minHeight: 5,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  IconButton(
                    tooltip: MiliLocale.t('بروزرسانی ساب', 'Refresh sub'),
                    icon: const Icon(Symbols.refresh_rounded, size: 20),
                    onPressed: _loadingGroups
                        ? null
                        : () async {
                            await state.refreshMihomoProviderInfo();
                            await _loadClashGroups();
                            if (mounted) {
                              _showHint(context, MiliLocale.t('اشتراک بروزرسانی شد.', 'Subscription refreshed.'));
                            }
                          },
                  ),
                  IconButton(
                    tooltip: MiliLocale.t('ویرایش ساب', 'Edit sub'),
                    icon: const Icon(Symbols.edit_rounded, size: 20, color: Color(0xFF2EAD68)),
                    onPressed: () => _showEditClashSubDialog(context, state, activeSub),
                  ),
                  IconButton(
                    tooltip: MiliLocale.t('تست پینگ همه نودها', 'Ping all nodes'),
                    icon: const Icon(Symbols.speed_rounded, size: 20, color: Color(0xFFD9952B)),
                    onPressed: _testingAll ? null : _testActiveGroup,
                  ),
                  IconButton(
                    tooltip: MiliLocale.t('مرتب‌سازی بر اساس پینگ', 'Sort by ping'),
                    icon: Icon(
                      Symbols.filter_list_rounded,
                      size: 20,
                      color: _sortByPing ? scheme.primary : scheme.onSurfaceVariant,
                    ),
                    onPressed: () => setState(() => _sortByPing = !_sortByPing),
                  ),
                  IconButton(
                    tooltip: MiliLocale.t('کپی لینک ساب', 'Copy sub URL'),
                    icon: const Icon(Symbols.content_copy_rounded, size: 19),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: activeSub.url));
                      _showHint(context, MiliLocale.t('لینک اشتراک کپی شد.', 'Subscription URL copied.'));
                    },
                  ),
                  IconButton(
                    tooltip: MiliLocale.t('حذف ساب', 'Delete sub'),
                    icon: Icon(Symbols.delete_outline_rounded, size: 20, color: scheme.error),
                    onPressed: () async {
                      final confirmed = await _confirmDelete(
                        context,
                        title: MiliLocale.t('حذف اشتراک؟', 'Delete subscription?'),
                        message: MiliLocale.t(
                          'اشتراک «${activeSub.name}» حذف شود؟',
                          'Delete subscription "${activeSub.name}"?',
                        ),
                      );
                      if (!confirmed || !mounted) return;
                      if (state.isConcord) {
                        await state.removeConcordSubscription(activeSub.id);
                      } else {
                        await state.removeMihomoSubscription(activeSub.id);
                      }
                      if (mounted) {
                        setState(() => _selectedClashTab = _kTabAll);
                        await _loadClashGroups(silent: true);
                        _showHint(context, MiliLocale.t('اشتراک حذف شد.', 'Subscription deleted.'));
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        )
      else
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
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: scheme.primary,
                  ),
                ),
                onPressed: () => _showAddClashSubscriptionDialog(context, state),
              ),
              const SizedBox(width: 7),
              ActionChip(
                avatar: Icon(Symbols.add_rounded, size: 15, color: scheme.primary),
                label: Text(
                  MiliLocale.t('افزودن نود تکی', 'Add Node'),
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                onPressed: () => _openNodeEditor(context, state),
              ),
              const SizedBox(width: 7),
              ActionChip(
                avatar: Icon(Symbols.content_paste_rounded, size: 15, color: scheme.primary),
                label: Text(
                  MiliLocale.t('چسباندن سریع', 'Quick Paste'),
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                onPressed: () => _quickPasteSubscription(context, state),
              ),
              const SizedBox(width: 7),
              ActionChip(
                avatar: Icon(
                  Symbols.sort_rounded,
                  size: 15,
                  color: _sortByPing ? scheme.primary : scheme.onSurfaceVariant,
                ),
                label: Text(
                  _sortByPing
                      ? MiliLocale.t('مرتب: پینگ', 'Sort: Ping')
                      : MiliLocale.t('مرتب‌سازی پینگ', 'Sort Ping'),
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                onPressed: () => setState(() => _sortByPing = !_sortByPing),
              ),
              const SizedBox(width: 7),
              ActionChip(
                avatar: Icon(Symbols.alt_route_rounded, size: 15, color: design.toneTeal),
                label: Text(
                  MiliLocale.t('مسیریابی چندنوده', 'Multi-Node Routes'),
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const MihomoRoutesPage()),
                ),
              ),
              const SizedBox(width: 7),
              ActionChip(
                avatar: Icon(Symbols.subscriptions_rounded, size: 15, color: scheme.primary),
                label: Text(
                  '${MiliLocale.t('تنظیمات ساب', 'Sub Settings')} ($subsCount)',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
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
                avatar: Icon(Symbols.refresh_rounded, size: 15, color: scheme.onSurfaceVariant),
                label: Text(
                  MiliLocale.t('بروزرسانی', 'Refresh'),
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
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

      // 3. Wizard or Single Nodes view (Full ArasClient NodeEditorPage parity!)
      if (_selectedClashTab == _kTabWizard || _selectedClashTab == _kTabSingle) ...[
        if (chainEntries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                _selectedClashTab == _kTabSingle
                    ? MiliLocale.t('هنوز نود تکی اضافه نشده — از دکمه «افزودن نود تکی» استفاده کنید.', 'No single nodes yet — tap Add Node above.')
                    : MiliLocale.t('نود ویزاردی یافت نشد.', 'No Wizard nodes found.'),
                style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
              ),
            ),
          )
        else if (cols == 1)
          for (final entry in chainEntries)
            _buildArasNodeCard(
              context,
              state,
              node: entry.node,
              subId: entry.subId,
              selected: state.selectedXraySubNode?.id == entry.node.id,
            )
        else
          _buildResponsiveGrid(
            cols: cols,
            children: [
              for (final entry in chainEntries)
                CompactNodeCard(
                  title: entry.node.name,
                  protocol: _chainProtocol(entry.node.link),
                  selected: state.selectedXraySubNode?.id == entry.node.id,
                  pingMs: _xrayPings[entry.node.id] ??
                      (state.selectedXraySubNode?.id == entry.node.id ? state.pingMs : null),
                  testing: _pingingXray.contains(entry.node.id),
                  dense: dense,
                  onTap: () => _selectAndMaybeSwitchXrayNode(context, state, entry.node),
                  onLongPress: () => _openNodeEditor(
                    context,
                    state,
                    existing: entry.node,
                    subId: entry.subId,
                  ),
                  onPingTap: () {
                    final ep = _chainEndpoint(entry.node.link);
                    if (ep != null) _pingXrayKey(entry.node.id, ep.host, ep.port);
                  },
                ),
            ],
          ),
      ] else ...[
        // Proxy group pills (e.g. MILI-GLOBAL, MILI-AI, MILI-STREAMING, ...)
        if (_groups.isNotEmpty && activeSub == null) ...[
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

        if (_loadingGroups && _groups.isEmpty && clashNodes.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 42),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (subsCount == 0 && clashNodes.isEmpty && wizards.isEmpty)
          _buildGuidedEmptyState(
            context,
            state,
            engineLabel: engineName,
            onAdd: () => _showAddClashSubscriptionDialog(context, state),
          )
        else if (clashNodes.isEmpty)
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
                          'برای بارگذاری کامل نودهای $engineName دکمه اتصال شناور یا بروزرسانی را بزنید',
                          'Press Connect or Refresh to load $engineName nodes',
                        ),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
              ],
            ),
          )
        else if (cols == 1)
          for (final node in clashNodes)
            _buildArasClashNodeCard(
              context,
              state,
              node: node,
              engineName: engineName,
              targetGroup: _selectedGroup ?? MihomoRoutes.globalGroup,
              selected: activeGroup?.now == node.name ||
                  (state.isConcord
                      ? state.selectedConcordNode == node.name
                      : state.selectedMihomoNode == node.name),
              parsedMeta: state.cachedSubNodes.values
                  .expand((list) => list)
                  .where((m) => m.name == node.name)
                  .firstOrNull,
            )
        else
          _buildResponsiveGrid(
            cols: cols,
            children: [
              for (final node in clashNodes)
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
                  selected: activeGroup?.now == node.name ||
                      (state.isConcord
                          ? state.selectedConcordNode == node.name
                          : state.selectedMihomoNode == node.name),
                  dense: dense,
                  onTap: () async {
                    final targetGroup = _selectedGroup ?? MihomoRoutes.globalGroup;
                    await state.selectClashNode(node.name, groupName: targetGroup);
                    if (state.isConnected && state.isClashLike) {
                      final ok = await MihomoController.select(
                        targetGroup,
                        node.name,
                      );
                      if (ok && mounted) {
                        await _loadClashGroups(silent: true);
                        _showHint(
                          context,
                          MiliLocale.t('نود فعال: ${node.name}', 'Active node: ${node.name}'),
                        );
                      }
                    } else {
                      await _loadClashGroups(silent: true);
                      if (mounted) {
                        _showHint(
                          context,
                          MiliLocale.t(
                            'نود «${node.name}» انتخاب شد — دکمه اتصال را بزنید',
                            'Selected "${node.name}" — tap Connect',
                          ),
                        );
                      }
                    }
                  },
                  onPingTap: _testingAll
                      ? null
                      : () => _pingClashNode(state, node.name),
                ),
            ],
          ),
      ],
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
  final VoidCallback onTap;

  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final design = MiliDesignTheme.of(context);
    return Material(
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
              color: selected ? scheme.primary : scheme.onSurface,
            ),
          ),
        ),
      ),
    );
  }
}
