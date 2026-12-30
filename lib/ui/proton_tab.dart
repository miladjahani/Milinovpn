import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/exit_location_service.dart';
import '../services/my_ip.dart';
import '../services/proton.dart';
import '../services/xray_config.dart';
import '../state/app_state.dart';
import 'country_flag.dart';
import 'engine_capabilities.dart';
import 'mili_i18n.dart';

/// Proton VPN without an account — now with real reachability verification
/// ("راستی‌آزمایی") and direct OR chained routing (Worker / WARP / MASQUE /
/// Serverless) synced across Xray, Mihomo, and Concord engines.
class ProtonTab extends StatefulWidget {
  const ProtonTab({super.key});

  @override
  State<ProtonTab> createState() => _ProtonTabState();
}

class _ProtonTabState extends State<ProtonTab> {
  final _search = TextEditingController();
  List<ProtonLocation>? _locations;
  String? _directoryError;
  bool _loadingDirectory = true;
  bool _usingBundled = false;
  DateTime? _loadedAt;
  String _query = '';
  String? _country;

  // Routing combination mode: direct Node, or chained behind Worker / WARP /
  // MASQUE / Serverless (engine-gated via EngineCapabilities).
  ConnectionMode _combineMode = ConnectionMode.node;

  // Real-time node verification state.
  final Map<String, ProtonVerifyResult> _verified = {};
  bool _verifying = false;
  int _verifyDone = 0;
  int _verifyTotal = 0;
  bool _onlyVerified = false;

  @override
  void initState() {
    super.initState();
    _loadDirectory();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadDirectory() async {
    setState(() {
      _loadingDirectory = true;
      _directoryError = null;
    });
    final state = AppScope.read(context);
    final client = proxiedClient(state.activeProxyPort);
    try {
      final locations = await fetchProtonLocations(client: client);
      if (!mounted) return;
      setState(() {
        _locations = locations;
        _usingBundled = false;
        _loadedAt = DateTime.now();
      });
    } catch (e) {
      try {
        final bundled = await loadBundledProtonLocations();
        if (!mounted) return;
        setState(() {
          _locations = bundled;
          _usingBundled = true;
          _directoryError = '$e';
        });
      } catch (fallbackError) {
        if (mounted) {
          setState(() => _directoryError = '$e · $fallbackError');
        }
      }
    } finally {
      client.close();
      if (mounted) setState(() => _loadingDirectory = false);
    }
  }

  Future<void> _generate() async {
    final state = AppScope.read(context);
    await state.prepareProtonProfiles(force: true);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    if (state.protonProfiles.isEmpty) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            state.protonError ??
                MiliLocale.t(
                  'ساخت پروفایل پروتون ناموفق بود',
                  'Proton profile generation failed',
                ),
          ),
        ),
      );
    } else {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            MiliLocale.t(
              '${state.protonProfiles.length} پروفایل پروتون آماده شد',
              '${state.protonProfiles.length} Proton profiles ready',
            ),
          ),
        ),
      );
    }
  }

  /// Real reachability + latency verification for ready profiles and visible
  /// directory locations (capped at 60 hosts per run to keep mobile cool).
  Future<void> _verifyNodes() async {
    if (_verifying) return;
    final state = AppScope.read(context);
    final profiles = _filteredProfiles(state.protonProfiles, ignoreVerifiedFilter: true);
    final locations = _filteredLocations(ignoreVerifiedFilter: true);

    final hosts = <String>[
      for (final p in profiles) p.server.entryIp,
      for (final l in locations.take(60)) l.hostname,
    ].where((h) => h.trim().isNotEmpty).toSet().toList();

    if (hosts.isEmpty) return;
    setState(() {
      _verifying = true;
      _verifyDone = 0;
      _verifyTotal = hosts.length;
    });

    try {
      final results = await verifyProtonHostsBatch(
        hosts,
        concurrency: 12,
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _verifyDone = done;
            _verifyTotal = total;
          });
        },
      );
      if (!mounted) return;
      final okCount = results.values.where((r) => r.reachable).length;
      setState(() {
        _verified.addAll(results);
        _verifying = false;
      });
      ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
        SnackBar(
          content: Text(
            MiliLocale.t(
              'راستی‌آزمایی انجام شد: $okCount از ${results.length} نود در دسترس است',
              'Verified: $okCount of ${results.length} nodes reachable',
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _verifying = false);
      ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
  }

  /// Picks the fastest verified Proton node (profile first, then directory)
  /// and activates it in the currently selected direct/chained mode.
  Future<void> _pickFastestVerified() async {
    final state = AppScope.read(context);
    ProtonProfile? bestProfile;
    int? bestProfileMs;
    for (final p in state.protonProfiles) {
      final v = _verified[p.server.entryIp];
      final ms = (v != null && v.reachable) ? v.latencyMs : p.latencyMs;
      if (ms != null && ms > 0 && (bestProfileMs == null || ms < bestProfileMs)) {
        bestProfile = p;
        bestProfileMs = ms;
      }
    }
    if (bestProfile != null) {
      await _use(bestProfile);
      return;
    }

    ProtonLocation? bestLoc;
    int? bestLocMs;
    for (final l in (_locations ?? const <ProtonLocation>[])) {
      final v = _verified[l.hostname];
      if (v != null && v.reachable && v.latencyMs != null) {
        if (bestLocMs == null || v.latencyMs! < bestLocMs) {
          bestLoc = l;
          bestLocMs = v.latencyMs;
        }
      }
    }
    if (bestLoc != null) {
      await _useLocation(bestLoc);
      return;
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
      SnackBar(
        content: Text(
          MiliLocale.t(
            'ابتدا دکمه «راستی‌آزمایی نودها» را بزنید تا سریع‌ترین نود پیدا شود.',
            'Run "Verify nodes" first to find the fastest reachable node.',
          ),
        ),
      ),
    );
  }

  String _modeLabel(ConnectionMode mode) => switch (mode) {
    ConnectionMode.node => MiliLocale.t('مستقیم (Node)', 'Direct (Node)'),
    ConnectionMode.worker => MiliLocale.t('ترکیب با Worker', 'Chain + Worker'),
    ConnectionMode.warp => MiliLocale.t('ترکیب با WARP', 'Chain + WARP'),
    ConnectionMode.masque => MiliLocale.t('ترکیب با MASQUE', 'Chain + MASQUE'),
    ConnectionMode.serverless => MiliLocale.t('ترکیب با Serverless', 'Chain + Serverless'),
    _ => mode.name,
  };

  ConnectionMode _effectiveCombineMode(AppState state) {
    final supported = EngineCapabilities.supportsMode(
      state.device.engine,
      _combineMode,
      isAndroid: Platform.isAndroid,
    );
    return supported ? _combineMode : EngineCapabilities.defaultModeFor(state.device.engine);
  }

  Future<void> _use(ProtonProfile profile) async {
    final state = AppScope.read(context);
    final mode = _effectiveCombineMode(state);
    try {
      await state.useProtonProfile(profile, combineWith: mode);
      if (!mounted) return;
      ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
        SnackBar(
          content: Text(
            MiliLocale.t(
              'پروتون (${profile.server.label}) روی «${_modeLabel(mode)}» فعال شد؛ دکمه اتصال را بزنید.',
              'Proton (${profile.server.label}) active in ${_modeLabel(mode)}; press connect.',
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
  }

  Future<void> _useLocation(ProtonLocation location) async {
    final state = AppScope.read(context);
    final mode = _effectiveCombineMode(state);
    try {
      await state.useProtonNode(
        name: location.label,
        country: location.country,
        city: location.city,
        host: location.hostname,
        peerPublicKey: location.publicKey,
        combineWith: mode,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
        SnackBar(
          content: Text(
            MiliLocale.t(
              'پروتون (${location.place}) روی «${_modeLabel(mode)}» فعال شد؛ دکمه اتصال را بزنید.',
              'Proton (${location.place}) active in ${_modeLabel(mode)}; press connect.',
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  List<ProtonProfile> _filteredProfiles(
    List<ProtonProfile> all, {
    bool ignoreVerifiedFilter = false,
  }) {
    final q = _query.trim().toLowerCase();
    final filtered = all.where((p) {
      if (!ignoreVerifiedFilter && _onlyVerified) {
        final v = _verified[p.server.entryIp];
        final ok = (v != null && v.reachable) || (v == null && (p.latencyMs ?? 0) > 0);
        if (!ok) return false;
      }
      if (q.isEmpty) return true;
      return p.server.country.toLowerCase().contains(q) ||
          p.server.city.toLowerCase().contains(q) ||
          p.server.label.toLowerCase().contains(q) ||
          p.server.entryIp.contains(q);
    }).toList();

    filtered.sort((a, b) {
      final av = _verified[a.server.entryIp];
      final bv = _verified[b.server.entryIp];
      final ams = (av != null && av.reachable) ? av.latencyMs : a.latencyMs;
      final bms = (bv != null && bv.reachable) ? bv.latencyMs : b.latencyMs;
      if (ams != null && bms != null) return ams.compareTo(bms);
      if (ams != null) return -1;
      if (bms != null) return 1;
      return a.server.label.compareTo(b.server.label);
    });
    return filtered;
  }

  List<ProtonLocation> _filteredLocations({bool ignoreVerifiedFilter = false}) {
    final all = _locations ?? const <ProtonLocation>[];
    final q = _query.trim().toLowerCase();
    final country = _country;
    final filtered = all.where((l) {
      if (country != null && l.country != country) return false;
      if (!ignoreVerifiedFilter && _onlyVerified) {
        final v = _verified[l.hostname];
        if (v == null || !v.reachable) return false;
      }
      if (q.isEmpty) return true;
      return l.country.toLowerCase().contains(q) ||
          l.city.toLowerCase().contains(q) ||
          l.server.toLowerCase().contains(q) ||
          l.hostname.toLowerCase().contains(q);
    }).toList();

    if (_verified.isNotEmpty) {
      filtered.sort((a, b) {
        final av = _verified[a.hostname];
        final bv = _verified[b.hostname];
        final aOk = av != null && av.reachable && av.latencyMs != null;
        final bOk = bv != null && bv.reachable && bv.latencyMs != null;
        if (aOk && bOk) return av.latencyMs!.compareTo(bv.latencyMs!);
        if (aOk) return -1;
        if (bOk) return 1;
        return 0;
      });
    }
    return filtered;
  }

  void _copy(ProtonLocation location) {
    Clipboard.setData(
      ClipboardData(
        text:
            '${location.place} · ${location.label}\n'
            'Endpoint: ${location.hostname}:51820\n'
            'PublicKey: ${location.publicKey}',
      ),
    );
    ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
      SnackBar(
        content: Text(
          MiliLocale.t('مشخصات WireGuard کپی شد', 'WireGuard details copied'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final engine = state.device.engine;
    final isAndroid = Platform.isAndroid;
    final effectiveMode = _effectiveCombineMode(state);
    final profiles = _filteredProfiles(state.protonProfiles);
    final all = _locations ?? const <ProtonLocation>[];
    final locations = _filteredLocations();
    final countries = (all.map((l) => l.country).toSet().toList()..sort());
    final stage = state.protonStage;
    final verifiedReachableCount =
        _verified.values.where((r) => r.reachable).length;

    const comboModes = [
      (ConnectionMode.node, 'مستقیم', 'Direct', Symbols.rocket_launch_rounded),
      (ConnectionMode.worker, 'Worker', 'Worker', Symbols.cloud_rounded),
      (ConnectionMode.warp, 'WARP', 'WARP', Symbols.bolt_rounded),
      (ConnectionMode.masque, 'MASQUE', 'MASQUE', Symbols.shield_rounded),
      (ConnectionMode.serverless, 'Serverless', 'Serverless', Symbols.dns_rounded),
    ];

    return RefreshIndicator(
      onRefresh: _loadDirectory,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh.withValues(alpha: 0.62),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.65),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Symbols.shield_rounded,
                            color: scheme.primary,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                MiliLocale.t(
                                  'پروتون VPN (سینک با Xray · Concord · Mihomo · Aether)',
                                  'Proton VPN (Synced: Xray · Concord · Mihomo · Aether)',
                                ),
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                MiliLocale.t(
                                  'هسته فعلی: ${EngineCapabilities.displayName(engine)} · حالت: ${_modeLabel(effectiveMode)}',
                                  'Engine: ${EngineCapabilities.displayName(engine)} · Mode: ${_modeLabel(effectiveMode)}',
                                ),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      MiliLocale.t(
                        'پروتون را می‌توانید مستقیم (WireGuard) یا به‌صورت زنجیره‌ای روی Worker، WARP، MASQUE و Serverless استفاده کنید. با «راستی‌آزمایی نودها» سرورهای واقعاً در دسترس با پینگ واقعی مشخص می‌شوند.',
                        'Use Proton directly (WireGuard) or chained over Worker, WARP, MASQUE, or Serverless. Run "Verify nodes" to test real reachability and latency.',
                      ),
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Routing mode / chaining combination selector (engine-gated)
                    Text(
                      MiliLocale.t('روش اتصال و ترکیب پروتون:', 'Routing & chain combination:'),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final item in comboModes)
                          Builder(
                            builder: (context) {
                              final mode = item.$1;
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
                              final selected = effectiveMode == mode;
                              return InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: supported
                                    ? () => setState(() => _combineMode = mode)
                                    : () => ScaffoldMessenger.of(context)
                                        .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              MiliLocale.t(
                                                'حالت ${item.$2} در هسته ${EngineCapabilities.displayName(engine)} پشتیبانی نمی‌شود ($badge).',
                                                '${item.$3} is unavailable on ${EngineCapabilities.displayName(engine)} ($badge).',
                                              ),
                                            ),
                                          ),
                                        ),
                                child: Opacity(
                                  opacity: supported ? 1.0 : 0.42,
                                  child: AnimatedContainer(
                                    duration: const Duration(milliseconds: 160),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? scheme.primary.withValues(alpha: 0.18)
                                          : scheme.surfaceContainerHighest
                                              .withValues(alpha: 0.45),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: selected
                                            ? scheme.primary
                                            : scheme.outlineVariant
                                                .withValues(alpha: 0.55),
                                        width: selected ? 1.3 : 0.9,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          item.$4,
                                          size: 14,
                                          color: selected
                                              ? scheme.primary
                                              : scheme.onSurfaceVariant,
                                        ),
                                        const SizedBox(width: 5),
                                        Text(
                                          MiliLocale.t(item.$2, item.$3),
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: selected
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                            color: selected
                                                ? scheme.primary
                                                : scheme.onSurface,
                                          ),
                                        ),
                                        if (!supported && badge != null) ...[
                                          const SizedBox(width: 5),
                                          Text(
                                            badge,
                                            style: TextStyle(
                                              fontSize: 8.5,
                                              fontWeight: FontWeight.w700,
                                              color: scheme.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    ),

                    const SizedBox(height: 12),
                    if (state.protonGenerating) ...[
                      LinearProgressIndicator(
                        minHeight: 3,
                        color: scheme.primary,
                      ),
                      const SizedBox(height: 7),
                      Text(
                        stage == null
                            ? MiliLocale.t('در حال آماده‌سازی…', 'Preparing…')
                            : MiliLocale.t(stage.fa, stage.en),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                    ] else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          FilledButton.icon(
                            onPressed: _generate,
                            icon: Icon(
                              state.protonProfiles.isEmpty
                                  ? Symbols.bolt_rounded
                                  : Symbols.refresh_rounded,
                              size: 16,
                            ),
                            label: Text(
                              state.protonProfiles.isEmpty
                                  ? MiliLocale.t(
                                      'ثبت کلید و ساخت پروفایل',
                                      'Register key & profiles',
                                    )
                                  : MiliLocale.t(
                                      'بروزرسانی پروفایل‌ها',
                                      'Refresh profiles',
                                    ),
                            ),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _verifying ? null : _verifyNodes,
                            icon: _verifying
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Symbols.verified_rounded, size: 16),
                            label: Text(
                              _verifying
                                  ? MiliLocale.t(
                                      'تست $_verifyDone از $_verifyTotal…',
                                      'Testing $_verifyDone/$_verifyTotal…',
                                    )
                                  : MiliLocale.t(
                                      'راستی‌آزمایی نودها',
                                      'Verify nodes',
                                    ),
                            ),
                          ),
                          if (verifiedReachableCount > 0 ||
                              state.protonProfiles.isNotEmpty)
                            OutlinedButton.icon(
                              onPressed: _pickFastestVerified,
                              icon: const Icon(Symbols.speed_rounded, size: 16),
                              label: Text(
                                MiliLocale.t(
                                  'سریع‌ترین نود',
                                  'Fastest node',
                                ),
                              ),
                            ),
                        ],
                      ),

                    if (_verifying && _verifyTotal > 0) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: _verifyDone / _verifyTotal,
                          minHeight: 4,
                        ),
                      ),
                    ],

                    if (_verified.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(
                            Symbols.check_circle_rounded,
                            size: 15,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              MiliLocale.t(
                                '$verifiedReachableCount از ${_verified.length} نود بررسی‌شده در دسترس است',
                                '$verifiedReachableCount of ${_verified.length} audited nodes reachable',
                              ),
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                          FilterChip(
                            label: Text(
                              MiliLocale.t('فقط تاییدشده‌ها', 'Verified only'),
                              style: const TextStyle(fontSize: 10.5),
                            ),
                            selected: _onlyVerified,
                            visualDensity: VisualDensity.compact,
                            onSelected: (v) => setState(() => _onlyVerified = v),
                          ),
                        ],
                      ),
                    ],

                    if (state.protonError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        MiliLocale.t(
                          'خطا: ${state.protonError}',
                          'Error: ${state.protonError}',
                        ),
                        style: TextStyle(fontSize: 10.5, color: scheme.error),
                      ),
                    ],
                    if (state.protonUsingBundled) ...[
                      const SizedBox(height: 8),
                      Text(
                        MiliLocale.t(
                          'لیست زنده پروتون دریافت نشد؛ از سرورهای همراه برنامه استفاده شد.',
                          'Live Proton list unavailable; using bundled servers.',
                        ),
                        style: TextStyle(
                          fontSize: 10,
                          color: scheme.tertiary,
                          height: 1.5,
                        ),
                      ),
                    ],
                    if (state.protonCertificateExpiry != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        MiliLocale.t(
                          'اعتبار کلید ثبت‌شده: ${state.protonCertificateExpiry!.toLocal().toString().split(' ').first}',
                          'Registered key valid until: ${state.protonCertificateExpiry!.toLocal().toString().split(' ').first}',
                        ),
                        style: TextStyle(
                          fontSize: 9.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _search,
                      decoration: InputDecoration(
                        isDense: true,
                        prefixIcon: const Icon(
                          Symbols.search_rounded,
                          size: 20,
                        ),
                        hintText: MiliLocale.t(
                          'جستجوی کشور، شهر یا سرور…',
                          'Search country, city or server…',
                        ),
                      ),
                      onChanged: (value) => setState(() => _query = value),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _CountryPicker(
                    countries: countries,
                    selected: _country,
                    onSelected: (value) => setState(() => _country = value),
                  ),
                ],
              ),
            ),
          ),
          if (state.protonProfiles.isNotEmpty) ...[
            SliverPadding(
              padding: const EdgeInsetsDirectional.fromSTEB(20, 12, 16, 6),
              sliver: SliverToBoxAdapter(
                child: Text(
                  MiliLocale.t(
                    '${profiles.length} پروفایل آماده (سریع‌ترین اول)',
                    '${profiles.length} ready profiles (fastest first)',
                  ),
                  style: TextStyle(
                    fontSize: 10.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemCount: profiles.length,
                itemBuilder: (context, index) {
                  final p = profiles[index];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: _ProtonProfileRow(
                      profile: p,
                      verification: _verified[p.server.entryIp],
                      onUse: () => _use(p),
                    ),
                  );
                },
              ),
            ),
          ],
          SliverPadding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 8, 2),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          MiliLocale.t(
                            'همهٔ لوکیشن‌های پروتون (برای انتخاب لمس کنید)',
                            'All Proton locations (tap to use)',
                          ),
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (all.isNotEmpty)
                              MiliLocale.t(
                                '${locations.length} از ${all.length} لوکیشن · ${countries.length} کشور',
                                '${locations.length} of ${all.length} locations · ${countries.length} countries',
                              )
                            else
                              MiliLocale.t(
                                'در حال خواندن کاتالوگ…',
                                'Reading the catalog…',
                              ),
                            if (_loadedAt != null)
                              ' · ${_loadedAt!.toLocal().toString().substring(11, 16)}',
                          ].join(),
                          style: TextStyle(
                            fontSize: 10,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: MiliLocale.t(
                      'بروزرسانی کاتالوگ',
                      'Update the catalog',
                    ),
                    onPressed: _loadingDirectory ? null : _loadDirectory,
                    icon: _loadingDirectory
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Symbols.refresh_rounded, size: 20),
                  ),
                ],
              ),
            ),
          ),
          if (_directoryError != null)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 6),
              sliver: SliverToBoxAdapter(
                child: Text(
                  _usingBundled
                      ? MiliLocale.t(
                          'کاتالوگ زنده بروز نشد؛ فهرست همراه برنامه نمایش داده می‌شود. ($_directoryError)',
                          'Live catalog unavailable; showing bundled list. ($_directoryError)',
                        )
                      : MiliLocale.t(
                          'کاتالوگ دریافت نشد: $_directoryError',
                          'Could not load the directory: $_directoryError',
                        ),
                  style: TextStyle(
                    fontSize: 10,
                    height: 1.5,
                    color: _usingBundled ? scheme.tertiary : scheme.error,
                  ),
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
            sliver: SliverList.builder(
              itemCount: locations.length,
              itemBuilder: (context, index) {
                final loc = locations[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 7),
                  child: _ProtonLocationRow(
                    location: loc,
                    verification: _verified[loc.hostname],
                    onUse: () => _useLocation(loc),
                    onCopy: () => _copy(loc),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CountryPicker extends StatelessWidget {
  final List<String> countries;
  final String? selected;
  final ValueChanged<String?> onSelected;

  const _CountryPicker({
    required this.countries,
    required this.selected,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      tooltip: MiliLocale.t('انتخاب کشور', 'Choose a country'),
      enabled: countries.isNotEmpty,
      initialValue: selected ?? '',
      onSelected: (value) => onSelected(value.isEmpty ? null : value),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: '',
          child: Text(MiliLocale.t('همهٔ کشورها', 'All countries')),
        ),
        for (final country in countries)
          PopupMenuItem(value: country, child: Text(country)),
      ],
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Symbols.public_rounded, size: 18, color: scheme.primary),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 110),
              child: Text(
                selected ?? MiliLocale.t('کشور', 'Country'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Icon(
              Symbols.arrow_drop_down_rounded,
              size: 20,
              color: scheme.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _VerifyBadge extends StatelessWidget {
  final ProtonVerifyResult? verification;
  final int? fallbackMs;

  const _VerifyBadge({required this.verification, this.fallbackMs});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final v = verification;
    if (v != null) {
      if (v.reachable && v.latencyMs != null) {
        final ms = v.latencyMs!;
        final color = ms < 160
            ? scheme.primary
            : (ms < 350 ? Colors.amber.shade400 : scheme.error);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(color: color.withValues(alpha: 0.4)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Symbols.verified_rounded, size: 12, color: color),
              const SizedBox(width: 3),
              Text(
                '$ms ms',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
        );
      }
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: scheme.error.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          MiliLocale.t('ناموفق', 'Unreachable'),
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            color: scheme.error,
          ),
        ),
      );
    }

    if (fallbackMs != null && fallbackMs! > 0) {
      return Text(
        '$fallbackMs ms',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: scheme.primary,
        ),
      );
    }
    return const SizedBox.shrink();
  }
}

class _ProtonProfileRow extends StatelessWidget {
  final ProtonProfile profile;
  final ProtonVerifyResult? verification;
  final VoidCallback onUse;

  const _ProtonProfileRow({
    required this.profile,
    required this.verification,
    required this.onUse,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final country =
        CountryFlagBadge.guessFromText(profile.server.country) ??
        profile.server.country;
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh.withValues(alpha: 0.58),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: verification?.reachable == true
              ? scheme.primary.withValues(alpha: 0.5)
              : scheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Row(
        children: [
          CountryFlagBadge.medium(countryCode: country),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${profile.server.place} · ${profile.server.label}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${profile.server.entryIp}:${profile.port}',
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
          const SizedBox(width: 6),
          _VerifyBadge(
            verification: verification,
            fallbackMs: profile.latencyMs,
          ),
          const SizedBox(width: 6),
          FilledButton.tonal(
            onPressed: onUse,
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: Text(MiliLocale.t('استفاده', 'Use')),
          ),
        ],
      ),
    );
  }
}

class _ProtonLocationRow extends StatelessWidget {
  final ProtonLocation location;
  final ProtonVerifyResult? verification;
  final VoidCallback onUse;
  final VoidCallback onCopy;

  const _ProtonLocationRow({
    required this.location,
    required this.verification,
    required this.onUse,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final code = CountryFlagBadge.guessFromText(location.country) ??
        CountryFlagBadge.guessFromText(location.server);
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 7, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh.withValues(alpha: 0.58),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: verification?.reachable == true
              ? scheme.primary.withValues(alpha: 0.5)
              : scheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Row(
        children: [
          CountryFlagBadge.medium(countryCode: code),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${location.place} · ${location.label}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  location.hostname,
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
          _VerifyBadge(verification: verification),
          IconButton(
            tooltip: MiliLocale.t('کپی WireGuard', 'Copy WireGuard'),
            visualDensity: VisualDensity.compact,
            onPressed: onCopy,
            icon: const Icon(Symbols.content_copy_rounded, size: 16),
          ),
          const SizedBox(width: 2),
          FilledButton.tonal(
            onPressed: onUse,
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: Text(MiliLocale.t('استفاده', 'Use')),
          ),
        ],
      ),
    );
  }
}
