import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../state/app_state.dart';
import 'about_page.dart';
import 'cf_accounts_page.dart';
import 'chain_proxies_page.dart';
import 'dns_page.dart';
import 'engine_capabilities.dart';
import 'engine_page.dart';
import 'exit_locations_page.dart';
import 'expressive.dart';
import 'fragments_page.dart';
import 'concord_page.dart';
import 'aether_settings_page.dart';
import 'concord_settings_page.dart';
import 'mihomo_settings_page.dart';
import 'interface_settings_page.dart';
import 'log_page.dart';
import 'mili_hub_page.dart';
import 'm3e_shapes.dart';
import 'mili_i18n.dart';
import 'theme.dart';
import 'noises_page.dart';
import 'per_app_page.dart';
import 'routing_page.dart';
import 'settings_page.dart';
import 'tor_bridges_page.dart';
import 'update_sheet.dart';

/// The central settings destination.
///
/// A calm expressive hero, live palette controls, actual inline quick settings
/// and a bento directory replace the old toolbox/all-settings segmented header.
/// Every control here is real; specialist pages remain reachable with one tap
/// and share the same visual language.
class MiliBettboxSettingsTab extends StatefulWidget {

  const MiliBettboxSettingsTab({super.key});

  @override
  State<MiliBettboxSettingsTab> createState() => _MiliBettboxSettingsTabState();
}

class _MiliBettboxSettingsTabState extends State<MiliBettboxSettingsTab> {
  final _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<_SettingsDestination> _destinations(AppState state) => [
    _SettingsDestination(
      id: 'engine',
      icon: Symbols.memory_rounded,
      title: MiliLocale.t('هسته اتصال', 'Connection engine'),
      subtitle: MiliLocale.t(
        'انتخاب Xray، Mihomo یا Concord و مدیریت اشتراک‌ها',
        'Choose Xray, Mihomo or Concord and manage subscriptions',
      ),
      keywords: 'engine core xray mihomo clash subscription هسته موتور',
      onTap: (context) => _push(context, const EngineSettingsPage()),
    ),
    _SettingsDestination(
      id: 'connection',
      icon: Symbols.deployed_code_rounded,
      title: MiliLocale.t('اتصال و شبکه', 'Connection & network'),
      subtitle: MiliLocale.t(
        'پروتکل، پورت، CDN، WARP، MASQUE، DNS و MTU',
        'Protocol, ports, CDN, WARP, MASQUE, DNS and MTU',
      ),
      keywords: 'worker vless xhttp trojan shadowsocks cdn ech port deployment اتصال ورکر',
      onTap: (context) => _openAdvanced(context, const SettingsPage()),
    ),
    _SettingsDestination(
      id: 'dns',
      icon: Symbols.dns_rounded,
      title: MiliLocale.t('سرورهای DNS', 'DNS servers'),
      subtitle: MiliLocale.t(
        'انتخاب DoH/DoQ، DNS محلی و سرورهای سفارشی',
        'Choose DoH/DoQ, local DNS and custom servers',
      ),
      keywords: 'dns doh doq local servers سرور dns',
      onTap: (context) => _push(context, const DnsPage()),
    ),
    _SettingsDestination(
      id: 'routing',
      icon: Symbols.alt_route_rounded,
      title: MiliLocale.t('مسیریابی', 'Routing'),
      subtitle: MiliLocale.t(
        'عبور مستقیم ایران، مسدودسازی و قوانین دستی',
        'Iran bypass, ad blocking and manual rules',
      ),
      keywords: 'routing bypass iran block ads rules مسیر ایران',
      onTap: (context) => _push(context, const RoutingHubPage()),
    ),
    _SettingsDestination(
      id: 'fragments',
      icon: Symbols.broken_image_rounded,
      title: MiliLocale.t('فرگمنت TCP', 'TCP fragments'),
      subtitle: MiliLocale.t(
        'تکه‌سازی ClientHello برای عبور از DPI',
        'Split ClientHello to pass deep packet inspection',
      ),
      keywords: 'fragment dpi tls split فرگمنت',
      onTap: (context) => _push(context, const FragmentsPage()),
    ),
    _SettingsDestination(
      id: 'noises',
      icon: Symbols.graphic_eq_rounded,
      title: MiliLocale.t('نویز UDP', 'UDP noise'),
      subtitle: MiliLocale.t(
        'مبهم‌سازی بسته‌های WARP و MASQUE',
        'Obfuscation for WARP and MASQUE traffic',
      ),
      keywords: 'udp noise warp masque obfuscation نویز',
      onTap: (context) => _push(context, const NoisesPage()),
    ),
    _SettingsDestination(
      id: 'per_app',
      icon: Symbols.apps_rounded,
      title: MiliLocale.t('تفکیک برنامه‌ها', 'Per-app proxy'),
      subtitle: MiliLocale.t(
        'انتخاب برنامه‌های عبوری یا مستثنی',
        'Include or exclude selected Android apps',
      ),
      keywords: 'per app proxy split tunnel برنامه',
      onTap: (context) => _push(context, const PerAppPage()),
    ),
    _SettingsDestination(
      id: 'chains',
      icon: Symbols.link_rounded,
      title: MiliLocale.t('زنجیره پروکسی', 'Chain proxies'),
      subtitle: MiliLocale.t(
        'ورود از کلیپ‌بورد، QR و فایل WireGuard',
        'Import from clipboard, QR or WireGuard file',
      ),
      keywords: 'chain proxy vless trojan shadowsocks wireguard زنجیره',
      onTap: (context) => _push(context, const ChainProxiesPage()),
    ),
    _SettingsDestination(
      id: 'exit_locations',
      icon: Symbols.travel_explore_rounded,
      title: MiliLocale.t('لوکیشن‌های خروج', 'Exit locations'),
      subtitle: MiliLocale.t(
        'لبه ورکر و پیجز، و کاتالوگ پروتون VPN',
        'Worker and Pages edge, Proton VPN directory',
      ),
      keywords: 'exit location proton worker pages colo لوکیشن پروتون خروجی',
      onTap: (context) => _push(context, const ExitLocationsPage()),
    ),
    _SettingsDestination(
      id: 'cloudflare',
      icon: Symbols.cloud_rounded,
      title: MiliLocale.t('حساب‌های کلادفلر', 'Cloudflare accounts'),
      subtitle: MiliLocale.t(
        'مدیریت حساب‌ها، ورکرها و استقرار مجدد',
        'Accounts, Workers and one-tap redeploy',
      ),
      keywords: 'cloudflare worker pages account token deployment حساب',
      onTap: (context) => _push(context, const CfAccountsPage()),
    ),
    _SettingsDestination(
      id: 'tor',
      icon: Symbols.vpn_key_rounded,
      title: MiliLocale.t('پل‌های تور', 'Tor bridges'),
      subtitle: MiliLocale.t(
        'Snowflake، WebTunnel و پل‌های سفارشی',
        'Snowflake, WebTunnel and custom bridges',
      ),
      keywords: 'tor bridge snowflake webtunnel obfs پل',
      onTap: (context) => _push(context, const TorBridgesPage()),
    ),
    _SettingsDestination(
      id: 'hub',
      icon: Symbols.hub_rounded,
      title: 'Mili Hub',
      subtitle: MiliLocale.t(
        'مخزن آی‌پی تمیز، پریست‌ها و همگام‌سازی پنل',
        'Clean IP pool, presets and panel sync',
      ),
      keywords: 'mili hub ip pool presets panel sync clean cloudflare پنل آی پی',
      onTap: (context) => _push(context, const MiliHubPage()),
    ),
    _SettingsDestination(
      id: 'appearance',
      icon: Symbols.palette_rounded,
      title: MiliLocale.t('ظاهر و حرکت', 'Appearance & motion'),
      subtitle: MiliLocale.t(
        'رنگ پویا، فونت، انیمیشن و ترنزیشن صفحات',
        'Dynamic colour, type, motion and page transitions',
      ),
      keywords: 'theme color font motion animation palette appearance ظاهر تم',
      onTap: (context) => _push(context, const InterfaceSettingsPage()),
    ),
  ];

  Future<void> _push(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));

  Future<void> _openAdvanced(BuildContext context, Widget page) =>
      _push(context, page);

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return ValueListenableBuilder<String>(
      valueListenable: MiliLocale.code,
      builder: (context, _, __) {
        final destinations = _destinations(state);
        final query = _query.trim().toLowerCase();
        final filtered = query.isEmpty
            ? destinations
            : destinations.where((destination) {
                final haystack = [
                  destination.title,
                  destination.subtitle,
                  destination.keywords,
                ].join(' ').toLowerCase();
                return haystack.contains(query);
              }).toList();

        return ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            miliHomeTopInset(context) + 8,
            16,
            112,
          ),
          children: [
            const _SettingsHero(),
            const SizedBox(height: 14),
            BentoSearchField(
              controller: _search,
              value: _query,
              hint: MiliLocale.t(
                'جستجوی تنظیمات، ابزارها و صفحات…',
                'Search settings, tools and pages…',
              ),
              onChanged: (value) => setState(() => _query = value),
              onClear: () {
                _search.clear();
                setState(() => _query = '');
              },
            ),
            if (query.isEmpty) ...[
              const SizedBox(height: 10),
              BentoSectionLabel(
                MiliLocale.t('همه تنظیمات', 'All settings'),
                icon: Symbols.grid_view_rounded,
              ),
            ] else
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 16, 6, 8),
                child: Text(
                  filtered.isEmpty
                      ? MiliLocale.t('نتیجه‌ای پیدا نشد', 'No matching settings')
                      : MiliLocale.t(
                          '${filtered.length} نتیجه',
                          '${filtered.length} result(s)',
                        ),
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            _DestinationGrid(destinations: filtered, engine: state.engine),
            const SizedBox(height: 4),
            BentoSectionLabel(
              MiliLocale.t('برنامه', 'App'),
              icon: Symbols.info_rounded,
            ),
            BentoSurface(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(
                children: [
                  _AppRow(
                    icon: Symbols.info_rounded,
                    title: MiliLocale.t('درباره و بروزرسانی', 'About & updates'),
                    subtitle: MiliLocale.t(
                      'نسخه، هسته‌ها، کد منبع، پشتیبانی و مجوز',
                      'Version, cores, source, support and license',
                    ),
                    onTap: () => _push(context, const AboutPage()),
                  ),
                  Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.55)),
                  _AppRow(
                    icon: Symbols.terminal_rounded,
                    title: MiliLocale.t('لاگ زنده', 'Live logs'),
                    subtitle: MiliLocale.t(
                      'مشاهده، فیلتر، کپی و پاک‌سازی خروجی هسته',
                      'View, filter, copy and clear core output',
                    ),
                    onTap: () => _push(context, const LogPage()),
                  ),
                  Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.55)),
                  _AppRow(
                    icon: Symbols.bolt_rounded,
                    title: MiliLocale.t('مدیریت و ساب Concord', 'Concord core & subs'),
                    subtitle: MiliLocale.t(
                      'مدیریت اشتراک‌ها، حذف فوری و نودهای هسته Rust',
                      'Manage subscriptions, instant delete and Rust core nodes',
                    ),
                    disabled: !EngineCapabilities.supportsSetting(state.engine, 'concord_subs'),
                    disabledBadge: EngineCapabilities.settingDisabledBadge(state.engine, 'concord_subs'),
                    onTap: () => _push(context, const ConcordPage()),
                  ),
                  Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.55)),
                  _AppRow(
                    icon: Symbols.tune_rounded,
                    title: MiliLocale.t('تنظیمات اختصاصی Concord', 'Concord settings'),
                    subtitle: MiliLocale.t(
                      'BBR، Smart Group، ECH و اشتراک تنظیمات Xray',
                      'BBR, Smart Group, ECH and shared Xray settings',
                    ),
                    disabled: !EngineCapabilities.supportsSetting(state.engine, 'concord_settings'),
                    disabledBadge: EngineCapabilities.settingDisabledBadge(state.engine, 'concord_settings'),
                    onTap: () => _push(context, const ConcordSettingsPage()),
                  ),
                  Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.55)),
                  _AppRow(
                    icon: Symbols.tune_rounded,
                    title: MiliLocale.t('تنظیمات اختصاصی Mihomo', 'Mihomo settings'),
                    subtitle: MiliLocale.t(
                      'حالت اجرا، پورت، IPv6 و بررسی سلامت نودها',
                      'Run mode, port, IPv6 and node health checks',
                    ),
                    disabled: !EngineCapabilities.supportsSetting(state.engine, 'mihomo_settings'),
                    disabledBadge: EngineCapabilities.settingDisabledBadge(state.engine, 'mihomo_settings'),
                    onTap: () => _push(context, const MihomoSettingsPage()),
                  ),
                  Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.55)),
                  _AppRow(
                    icon: Symbols.waves_rounded,
                    title: MiliLocale.t('تنظیمات اختصاصی Aether', 'Aether settings'),
                    subtitle: MiliLocale.t(
                      'پروفایل‌های هوشمند H3/Stealth، Carrier و تونل ترکیبی',
                      'Smart H3/Stealth profiles, carrier and hybrid tunnel',
                    ),
                    disabled: !EngineCapabilities.supportsSetting(state.engine, 'aether_settings'),
                    disabledBadge: EngineCapabilities.settingDisabledBadge(state.engine, 'aether_settings'),
                    onTap: () => _push(context, const AetherSettingsPage()),
                  ),
                  Divider(
                    height: 1,
                    color: Theme.of(context).colorScheme.outlineVariant
                        .withValues(alpha: 0.55),
                  ),
                  _AppRow(
                    icon: Symbols.settings_backup_restore_rounded,
                    title: MiliLocale.t('بازنشانی تنظیمات', 'Reset settings'),
                    subtitle: MiliLocale.t(
                      'بازگردانی تنظیمات پروکسی به پیش‌فرض',
                      'Restore proxy settings to their defaults',
                    ),
                    onTap: () => _confirmReset(context, state),
                    danger: true,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _confirmReset(BuildContext context, AppState state) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(MiliLocale.t('بازنشانی تنظیمات؟', 'Reset settings?')),
        content: Text(
          MiliLocale.t(
            'تنظیمات پروکسی به پیش‌فرض برمی‌گردند. آی‌پی‌های سالم، اندپوینت‌های WARP/MASQUE و پل‌های تور حفظ می‌شوند.',
            'Proxy settings return to their defaults. Clean IPs, WARP/MASQUE '
                'endpoints and Tor bridges are preserved.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MiliLocale.t('انصراف', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(MiliLocale.t('بازنشانی', 'Reset')),
          ),
        ],
      ),
    );
    if (confirmed == true) state.resetSettings();
  }
}

class _SettingsHero extends StatelessWidget {
  const _SettingsHero();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final state = AppScope.of(context);
    final connected = state.isConnected;
    return BentoSurface(
      highlight: true,
      padding: const EdgeInsetsDirectional.fromSTEB(18, 18, 16, 17),
      child: Row(
        children: [
          const BentoOrb(Symbols.tune_rounded, size: 58),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        MiliLocale.t('مرکز تنظیمات', 'Settings center'),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    BentoTag(
                      connected
                          ? MiliLocale.t('متصل', 'Connected')
                          : MiliLocale.t('آماده', 'Ready'),
                      icon: Symbols.circle,
                      filled: connected,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  MiliLocale.t(
                    'همه‌چیز برای اتصال، ظاهر و کنترل هسته — بدون شلوغی',
                    'Everything for connection, looks and core control — without the clutter',
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DestinationGrid extends StatelessWidget {
  final List<_SettingsDestination> destinations;
  final String engine;
  const _DestinationGrid({required this.destinations, required this.engine});

  Color _toneFor(MiliDesignTheme design, int index) {
    final palette = [
      design.toneIndigo,
      design.toneTeal,
      design.tonePlum,
      design.toneSage,
      design.toneTerracotta,
      design.toneSlate,
    ];
    return palette[index % palette.length];
  }

  Widget _buildTile(
    BuildContext context,
    _SettingsDestination d, {
    Color? accent,
    bool featured = false,
  }) {
    final supported = EngineCapabilities.supportsSetting(engine, d.id);
    final design = MiliDesignTheme.of(context);
    final tile = BentoNavTile(
      icon: d.icon,
      title: d.title,
      subtitle: d.subtitle,
      accent: design.isExpressive ? accent : null,
      featured: featured,
      disabled: !supported,
      disabledBadge: EngineCapabilities.settingDisabledBadge(engine, d.id),
      onTap: supported ? () => d.onTap(context) : null,
    );
    if (!design.isExpressive || !supported || accent == null) return tile;
    return ClipRRect(
      borderRadius: BorderRadius.circular(design.cardRadius),
      child: Stack(
        children: [
          tile,
          PositionedDirectional(
            end: -14,
            bottom: -16,
            child: IgnorePointer(
              child: M3eWatermarkShape(
                shape: design.iconShape,
                size: featured ? 78 : 62,
                color: accent.withValues(alpha: 0.08),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final design = MiliDesignTheme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final twoColumns = constraints.maxWidth >= 340;
        // Air Minimal style renders a calm, single-column grouped list.
        if (!twoColumns || design.isAir) {
          return Column(
            children: [
              for (final (i, destination) in destinations.indexed) ...[
                _buildTile(
                  context,
                  destination,
                  accent: _toneFor(design, i),
                ),
                const SizedBox(height: kBentoGap),
              ],
            ],
          );
        }

        final rows = <Widget>[];
        var startIndex = 0;

        // Expressive Bento style: featured full-width header tile followed by
        // an asymmetric 1×2 tall tile beside two stacked 1×1 tiles.
        if (design.isExpressive && destinations.length >= 4) {
          rows.add(
            _buildTile(
              context,
              destinations[0],
              accent: _toneFor(design, 0),
              featured: true,
            ),
          );
          rows.add(const SizedBox(height: kBentoGap));
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _buildTile(
                      context,
                      destinations[1],
                      accent: _toneFor(design, 1),
                      featured: true,
                    ),
                  ),
                  const SizedBox(width: kBentoGap),
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(
                          child: _buildTile(
                            context,
                            destinations[2],
                            accent: _toneFor(design, 2),
                          ),
                        ),
                        const SizedBox(height: kBentoGap),
                        Expanded(
                          child: _buildTile(
                            context,
                            destinations[3],
                            accent: _toneFor(design, 3),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
          rows.add(const SizedBox(height: kBentoGap));
          startIndex = 4;
        }

        for (var i = startIndex; i < destinations.length; i += 2) {
          final first = destinations[i];
          final second = i + 1 < destinations.length ? destinations[i + 1] : null;
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: second == null ? 2 : 1,
                    child: _buildTile(
                      context,
                      first,
                      accent: _toneFor(design, i),
                    ),
                  ),
                  if (second != null) ...[
                    const SizedBox(width: kBentoGap),
                    Expanded(
                      child: _buildTile(
                        context,
                        second,
                        accent: _toneFor(design, i + 1),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
          rows.add(const SizedBox(height: kBentoGap));
        }
        return Column(children: rows);
      },
    );
  }
}

class _UpdateCard extends StatefulWidget {
  final AppState state;
  const _UpdateCard({required this.state});

  @override
  State<_UpdateCard> createState() => _UpdateCardState();
}

class _UpdateCardState extends State<_UpdateCard> {
  Future<void> _check() async {
    try {
      final update = await widget.state.checkForUpdate();
      if (!mounted) return;
      if (update == null) {
        ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
          SnackBar(
            content: Text(
              MiliLocale.t('شما آخرین نسخه را دارید', 'You are up to date'),
            ),
          ),
        );
      } else if (mounted) {
        await showUpdateSheet(context, update);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
        SnackBar(content: Text('$error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final update = widget.state.availableUpdate;
    final downloading = widget.state.downloadingUpdate;
    final busy = widget.state.checkingUpdate || downloading;
    return BentoSurface(
      padding: const EdgeInsets.all(16),
      accent: scheme.tertiary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              BentoIcon(
                Symbols.system_update_rounded,
                color: scheme.tertiary,
                filled: update != null,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      update == null
                          ? MiliLocale.t('بروزرسانی برنامه', 'App update')
                          : MiliLocale.t(
                              'نسخه ${update.version} آماده است',
                              'Version ${update.version} is ready',
                            ),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      update == null
                          ? MiliLocale.t(
                              'آخرین نسخه را داخل برنامه بررسی و نصب کنید',
                              'Check and install the latest release in-app',
                            )
                          : MiliLocale.t(
                              'دانلود و نصب امن با حفظ امضای برنامه',
                              'Secure in-app download with the same signature',
                            ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.8,
                        height: 1.4,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (downloading) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: widget.state.updateProgress > 0
                    ? widget.state.updateProgress
                    : null,
                minHeight: 5,
              ),
            ),
          ],
          const SizedBox(height: 13),
          Row(
            children: [
              Expanded(
                child: BentoTag(
                  update != null
                      ? MiliLocale.t('بروزرسانی موجود', 'Update available')
                      : MiliLocale.t('آخرین نسخه', 'Latest release'),
                  icon: update != null
                      ? Symbols.new_releases_rounded
                      : Symbols.verified_rounded,
                  color: update != null ? scheme.primary : scheme.tertiary,
                ),
              ),
              const Spacer(),
              if (update != null)
                FilledButton.tonalIcon(
                  onPressed: busy
                      ? null
                      : () => showUpdateSheet(context, update),
                  icon: widget.state.checkingUpdate
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Symbols.download_rounded, size: 16),
                  label: Text(MiliLocale.t('نصب', 'Install')),
                )
              else
                FilledButton.tonalIcon(
                  onPressed: busy ? null : _check,
                  icon: widget.state.checkingUpdate
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Symbols.refresh_rounded, size: 16),
                  label: Text(MiliLocale.t('بررسی', 'Check')),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AppRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool danger;
  final bool disabled;
  final String? disabledBadge;

  const _AppRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.danger = false,
    this.disabled = false,
    this.disabledBadge,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Opacity(
      opacity: disabled ? 0.45 : 1.0,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: disabled ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
          child: Row(
            children: [
              Icon(
                icon,
                size: 21,
                color: disabled
                    ? scheme.outline
                    : (danger ? scheme.error : scheme.primary),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                        color: danger ? scheme.error : scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (disabled && disabledBadge != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    disabledBadge!,
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                Icon(
                  Directionality.of(context) == TextDirection.rtl
                      ? Symbols.chevron_left_rounded
                      : Symbols.chevron_right_rounded,
                  size: 19,
                  color: scheme.onSurfaceVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsDestination {
  final String id;
  final IconData icon;
  final String title;
  final String subtitle;
  final String keywords;
  final Future<void> Function(BuildContext context) onTap;

  const _SettingsDestination({
    required this.id,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.keywords,
    required this.onTap,
  });
}
