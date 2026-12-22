import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../state/app_state.dart';
import 'aether_settings_page.dart';
import 'concord_page.dart';
import 'concord_settings_page.dart';
import 'config_view_page.dart';
import 'expressive.dart';
import 'mihomo_page.dart';
import 'mihomo_settings_page.dart';
import 'mili_i18n.dart';

/// One address for choosing the network core (Xray MiLi-Core, Mihomo, or
/// Concord Rust). The main connection card and power button use this selection.
class EngineSettingsPage extends StatefulWidget {
  const EngineSettingsPage({super.key});

  @override
  State<EngineSettingsPage> createState() => _EngineSettingsPageState();
}

class _EngineSettingsPageState extends State<EngineSettingsPage> {
  bool _switching = false;

  Future<void> _pick(AppState state, String engine) async {
    if (state.engine == engine || _switching) return;
    setState(() => _switching = true);
    await state.setEngine(engine);
    if (mounted) setState(() => _switching = false);
  }

  String _engineTitle(String id) => switch (id) {
    'mihomo' => 'Mihomo',
    'concord' => 'Concord (Rust)',
    'aether' => 'Aether (Rust · MASQUE)',
    _ => 'Xray (MiLi-Core)',
  };

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final current = state.engine;
        return Scaffold(
          appBar: ExpressiveSubpageHeader(
            title: MiliLocale.t('هسته اتصال', 'Connection engine'),
            subtitle: MiliLocale.t(
              'انتخاب بین Xray، Mihomo و هسته فوق‌سریع Concord',
              'Choose between Xray, Mihomo and the Rust Concord core',
            ),
            actions: [
              if (state.exportUnlocked.value)
                IconButton(
                  tooltip: MiliLocale.t('خروجی کانفیگ', 'Export config'),
                  icon: const Icon(Symbols.code_rounded),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ConfigViewPage(initialEngine: current),
                    ),
                  ),
                ),
            ],
          ),
          body: ExpressivePageBackdrop(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
              children: [
                BentoSurface(
                  highlight: true,
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      BentoIcon(Symbols.memory_rounded, filled: true),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              MiliLocale.t('هسته فعال', 'Active engine'),
                              style: TextStyle(
                                fontSize: 10,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              _engineTitle(current),
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                      BentoTag(
                        state.isConnected
                            ? MiliLocale.t('متصل', 'Connected')
                            : MiliLocale.t('آماده', 'Ready'),
                        filled: state.isConnected,
                        icon: Symbols.circle_rounded,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _EngineCard(
                  selected: current == 'xray',
                  icon: Symbols.hub_rounded,
                  title: 'Xray (MiLi-Core)',
                  subtitle: MiliLocale.t(
                    'موتور اصلی MiliConfig با SNI-Spoofing کرنل: Worker، WARP، MASQUE، Serverless، Psiphon، Tor و زنجیره پروکسی',
                    'MiliConfig main core with kernel SNI-Spoofing: Worker, WARP, MASQUE, Serverless, Psiphon, Tor and chain proxies',
                  ),
                  tags: const ['VLESS', 'XHTTP', 'SNI-Spoof', 'WARP', 'MASQUE', 'Tor'],
                  onTap: _switching ? null : () => _pick(state, 'xray'),
                ),
                const SizedBox(height: 10),
                _EngineCard(
                  selected: current == 'concord',
                  icon: Symbols.bolt_rounded,
                  title: 'Concord (Rust)',
                  subtitle: MiliLocale.t(
                    'هسته نسل جدید Rust (مصرف رم کمتر و سرعت بالاتر) با Smart Group، BBR، ECH، XHTTP، Hysteria2، TUIC، AnyTLS و AmneziaWG',
                    'Next-gen Rust core (lower RAM, higher throughput) with Smart Group, BBR, ECH, XHTTP, Hysteria2, TUIC, AnyTLS & AmneziaWG',
                  ),
                  tags: const ['Rust', 'Smart', 'BBR', 'XHTTP', 'Hysteria2', 'TUIC', 'AnyTLS'],
                  onTap: _switching ? null : () => _pick(state, 'concord'),
                ),
                const SizedBox(height: 10),
                _EngineCard(
                  selected: current == 'mihomo',
                  icon: Symbols.language_rounded,
                  title: 'Mihomo',
                  subtitle: MiliLocale.t(
                    'موتور Clash.Meta برای اشتراک‌های شخصی؛ مناسب پروکسی‌های Clash و لینک‌های base64',
                    'Clash.Meta core for personal subscriptions; works with Clash proxies and base64 links',
                  ),
                  tags: const ['Clash', 'YAML', 'Subscriptions'],
                  onTap: _switching ? null : () => _pick(state, 'mihomo'),
                ),
                const SizedBox(height: 10),
                _EngineCard(
                  selected: current == 'aether',
                  icon: Symbols.shield_rounded,
                  title: 'Aether (Rust · MASQUE)',
                  subtitle: MiliLocale.t(
                    'هسته ضدفیلتر Rust/quiche با MASQUE H2/H3، Gool دوپله، MiM و ترکیب با ورکر کلودفلر، پروتون، سایفون و تور',
                    'Anti-censorship Rust/quiche core with MASQUE H2/H3, Gool double-hop, MiM & CF Worker/Proton/Psiphon/Tor chaining',
                  ),
                  tags: const ['MASQUE H2/H3', 'Gool', 'MiM', 'WARP', 'CF-Hybrid'],
                  onTap: _switching ? null : () => _pick(state, 'aether'),
                ),
                const SizedBox(height: 12),
                if (current == 'aether')
                  BentoSurface(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Symbols.shield_rounded, size: 19, color: scheme.primary),
                            const SizedBox(width: 8),
                            Text(
                              MiliLocale.t('تنظیمات هسته Aether', 'Aether Core Settings'),
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          MiliLocale.t(
                            'حالت فعال: ${state.device.aetherPreset} · برای انتخاب پروفایل هوشمند، ترکیب با ورکر کلودفلر یا تزریق آی‌پی تمیز باز کنید.',
                            'Active preset: ${state.device.aetherPreset} · Open to configure smart presets, CF Worker upstream, or clean-IP peers.',
                          ),
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            icon: const Icon(Symbols.tune_rounded, size: 18),
                            label: Text(MiliLocale.t('تنظیمات و پروفایل‌های Aether', 'Aether Settings & Presets')),
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => const AetherSettingsPage()),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (current == 'concord')
                  BentoSurface(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Symbols.bolt_rounded,
                              size: 19,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                MiliLocale.t(
                                  'اشتراک‌ها و تنظیمات Concord',
                                  'Concord subscriptions & settings',
                                ),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            BentoTag(
                              '${state.concordSubscriptions.length}',
                              icon: Symbols.link_rounded,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          MiliLocale.t(
                            'Concord تنظیمات DNS تحریم‌شکن، دور زدن ایران و آی‌پی‌های تمیز Xray را به صورت خودکار به ارث می‌برد.',
                            'Concord automatically inherits Xray anti-sanction DNS, Iran bypass rules, and scanned clean IPs.',
                          ),
                          style: TextStyle(
                            fontSize: 10.5,
                            height: 1.45,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 11),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.tonalIcon(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const ConcordPage(),
                                  ),
                                ),
                                icon: const Icon(Symbols.link_rounded, size: 18),
                                label: Text(
                                  MiliLocale.t('ساب و نودها', 'Subs & nodes'),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton.tonalIcon(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const ConcordSettingsPage(),
                                  ),
                                ),
                                icon: const Icon(Symbols.tune_rounded, size: 18),
                                label: Text(
                                  MiliLocale.t('تنظیمات هسته', 'Core settings'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                if (current == 'mihomo')
                  BentoSurface(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Symbols.cloud_download_rounded,
                              size: 19,
                              color: scheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                MiliLocale.t(
                                  'اشتراک‌ها و تنظیمات Mihomo',
                                  'Mihomo subscriptions & settings',
                                ),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            BentoTag(
                              '${state.mihomoSubscriptions.length}',
                              icon: Symbols.link_rounded,
                            ),
                          ],
                        ),
                        const SizedBox(height: 11),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.tonalIcon(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const MihomoPage(),
                                  ),
                                ),
                                icon: const Icon(Symbols.link_rounded, size: 18),
                                label: Text(
                                  MiliLocale.t('ساب و نودها', 'Subs & nodes'),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: FilledButton.tonalIcon(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const MihomoSettingsPage(),
                                  ),
                                ),
                                icon: const Icon(Symbols.tune_rounded, size: 18),
                                label: Text(
                                  MiliLocale.t('تنظیمات هسته', 'Core settings'),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  MiliLocale.t(
                    'هنگام تغییر هسته، اتصال فعلی با ایمنی کامل متوقف می‌شود. هر سه هسته از همان دکمه اتصال و کارت وضعیت مشترک استفاده می‌کنند.',
                    'Switching cores stops the active session safely. All three cores share the same power button and status card.',
                  ),
                  style: TextStyle(
                    fontSize: 9.5,
                    height: 1.55,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _EngineCard extends StatelessWidget {
  final bool selected;
  final IconData icon;
  final String title;
  final String subtitle;
  final List<String> tags;
  final VoidCallback? onTap;

  const _EngineCard({
    required this.selected,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.tags,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return BentoSurface(
      highlight: selected,
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              BentoIcon(
                icon,
                filled: selected,
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Icon(
                selected
                    ? Symbols.check_circle_rounded
                    : Symbols.radio_button_unchecked_rounded,
                size: 21,
                color: selected ? scheme.primary : scheme.outline,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: TextStyle(
              fontSize: 10.5,
              height: 1.45,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final tag in tags) BentoTag(tag)],
          ),
        ],
      ),
    );
  }
}
