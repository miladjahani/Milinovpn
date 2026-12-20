import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../state/app_state.dart';
import 'config_view_page.dart';
import 'expressive.dart';
import 'mili_i18n.dart';

/// Dedicated settings for the Concord (Rust) core, including shared inheritance
/// of Xray's DNS, Iran/ad-block routing rules, clean IPs, and TLS fingerprint.
class ConcordSettingsPage extends StatelessWidget {
  const ConcordSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final d = state.device;
        return Scaffold(
          appBar: ExpressiveSubpageHeader(
            title: MiliLocale.t('تنظیمات هسته Concord', 'Concord settings'),
            subtitle: MiliLocale.t(
              'هسته Rust با پشتیبانی BBR، Smart Group، ECH و اشتراک تنظیمات Xray',
              'Rust core with BBR, Smart Group, ECH and shared Xray settings',
            ),
            actions: [
              if (state.exportUnlocked.value)
                IconButton(
                  tooltip: MiliLocale.t('خروجی YAML هسته Concord', 'Export Concord YAML'),
                  icon: const Icon(Symbols.code_rounded),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const ConfigViewPage(initialEngine: 'concord'),
                    ),
                  ),
                ),
            ],
          ),
          body: ExpressivePageBackdrop(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
              children: [
                BentoSurface(
                  highlight: d.concordInheritXray,
                  padding: const EdgeInsets.all(14),
                  child: SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    secondary: BentoIcon(
                      Symbols.sync_alt_rounded,
                      filled: d.concordInheritXray,
                    ),
                    title: Text(
                      MiliLocale.t(
                        'اشتراک تنظیمات Xray (DNS، مسیریابی، آی‌پی تمیز)',
                        'Share Xray settings (DNS, routing, clean IPs)',
                      ),
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    subtitle: Text(
                      MiliLocale.t(
                        'سرورهای DNS تحریم‌شکن، دور زدن ایران، مسدودسازی تبلیغات و آی‌پی‌های تمیز اسکنر به صورت خودکار به Concord اعمال می‌شوند.',
                        'Anti-sanction DNS, Iran bypass, ad-blocking and scanned clean IPs apply automatically to Concord.',
                      ),
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    value: d.concordInheritXray,
                    onChanged: (v) => state.write('device.concord.inheritXray', v),
                  ),
                ),
                const SizedBox(height: 12),
                BentoSurface(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        MiliLocale.t('مسیریابی و عملکرد هسته', 'Core & performance'),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _ChoiceRow(
                        label: MiliLocale.t('حالت مسیریابی', 'Routing mode'),
                        value: d.concordMode,
                        options: const {
                          'rule': 'Rule',
                          'global': 'Global',
                          'direct': 'Direct',
                        },
                        onSelected: (v) => state.write('device.concord.mode', v),
                      ),
                      const SizedBox(height: 10),
                      _ChoiceRow(
                        label: MiliLocale.t('پشته شبکه TUN', 'TUN stack'),
                        value: d.concordTunStack,
                        options: const {
                          'mixed': 'Mixed',
                          'system': 'System',
                          'gvisor': 'gVisor',
                        },
                        onSelected: (v) => state.write('device.concord.tunStack', v),
                      ),
                      const SizedBox(height: 10),
                      _ChoiceRow(
                        label: MiliLocale.t('کنترل ازدحام TCP', 'TCP congestion'),
                        value: d.concordCongestionControl,
                        options: const {
                          'bbr': 'BBR',
                          'cubic': 'CUBIC',
                          'reno': 'Reno',
                        },
                        onSelected: (v) =>
                            state.write('device.concord.congestionControl', v),
                      ),
                      const SizedBox(height: 10),
                      _ChoiceRow(
                        label: MiliLocale.t('سطح لاگ', 'Log level'),
                        value: d.concordLogLevel,
                        options: const {
                          'silent': 'Silent',
                          'error': 'Error',
                          'warning': 'Warn',
                          'info': 'Info',
                        },
                        onSelected: (v) => state.write('device.concord.logLevel', v),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                BentoSurface(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: Column(
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          MiliLocale.t('گروه هوشمند (Smart Group)', 'Smart Group'),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          MiliLocale.t(
                            'انتخاب خودکار پایدارترین نود بر اساس تاخیر و نرخ خطا',
                            'Auto-selects the most stable node by latency and success rate',
                          ),
                          style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                        ),
                        value: d.concordSmartGroup,
                        onChanged: (v) => state.write('device.concord.smartGroup', v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          MiliLocale.t('فعال‌سازی ECH (Encrypted Client Hello)', 'Enable ECH'),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                        value: d.concordEch,
                        onChanged: (v) => state.write('device.concord.ech', v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          MiliLocale.t('اتصال هم‌زمان TCP (سریع‌تر)', 'TCP concurrent'),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                        value: d.concordTcpConcurrent,
                        onChanged: (v) => state.write('device.concord.tcpConcurrent', v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          MiliLocale.t('تاخیر یکپارچه (Unified Delay)', 'Unified delay'),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                        value: d.concordUnifiedDelay,
                        onChanged: (v) => state.write('device.concord.unifiedDelay', v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          MiliLocale.t('پشتیبانی IPv6', 'IPv6'),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                        value: d.concordIpv6,
                        onChanged: (v) => state.write('device.concord.ipv6', v),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          MiliLocale.t('اشتراک‌گذاری در شبکه محلی (LAN)', 'Allow LAN'),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                        ),
                        value: d.concordAllowLan,
                        onChanged: (v) => state.write('device.concord.allowLan', v),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                BentoSurface(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Symbols.lan_rounded, size: 18, color: scheme.primary),
                          const SizedBox(width: 8),
                          Text(
                            MiliLocale.t(
                              'پورت محلی Mixed: ${d.concordMixedPort}',
                              'Local mixed port: ${d.concordMixedPort}',
                            ),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      if (state.exportUnlocked.value) ...[
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.tonalIcon(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    const ConfigViewPage(initialEngine: 'concord'),
                              ),
                            ),
                            icon: const Icon(Symbols.code_rounded, size: 18),
                            label: Text(
                              MiliLocale.t(
                                'مشاهده و کپی خروجی YAML هسته Concord',
                                'View & copy Concord YAML config',
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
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

class _ChoiceRow extends StatelessWidget {
  final String label;
  final String value;
  final Map<String, String> options;
  final ValueChanged<String> onSelected;

  const _ChoiceRow({
    required this.label,
    required this.value,
    required this.options,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final e in options.entries)
              ChoiceChip(
                label: Text(e.value),
                selected: value == e.key,
                onSelected: (_) => onSelected(e.key),
              ),
          ],
        ),
      ],
    );
  }
}
