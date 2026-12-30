import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/aether_config.dart';
import '../state/app_state.dart';
import 'config_view_page.dart';
import 'mili_i18n.dart';

/// Material 3 Expressive configuration page for the Aether (Rust + quiche) core.
/// Offers 1-tap smart presets, Cloudflare Worker/Pages hybrid upstream,
/// AI-Safe exit guard, Clean-IP peer injection, and full manual CLI flags.
class AetherSettingsPage extends StatefulWidget {
  const AetherSettingsPage({super.key});

  @override
  State<AetherSettingsPage> createState() => _AetherSettingsPageState();
}

class _AetherSettingsPageState extends State<AetherSettingsPage> {
  final _cmdCtrl = TextEditingController();
  final _peerCtrl = TextEditingController();
  final _sniCtrl = TextEditingController();
  bool _synced = false;

  @override
  void dispose() {
    _cmdCtrl.dispose();
    _peerCtrl.dispose();
    _sniCtrl.dispose();
    super.dispose();
  }

  Future<void> _applyCommand(AppState state) async {
    final text = _cmdCtrl.text.trim();
    if (text.isEmpty) return;
    final patch = AetherConfigBuilder.parseCommand(text);
    for (final entry in patch.entries) {
      await state.updateDevice('aether.${entry.key}', entry.value);
    }
    if (!mounted) return;
    _cmdCtrl.clear();
    ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
      SnackBar(
        content: Text(
          MiliLocale.t(
            'دستور Aether با موفقیت اعمال شد.',
            'Aether command applied.',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final d = state.device;
    if (!_synced) {
      _peerCtrl.text = d.aetherPeer;
      _sniCtrl.text = d.aetherMasqueSni;
      _synced = true;
    }

    final scheme = Theme.of(context).colorScheme;
    final eff = AetherConfigBuilder.resolveProfile(d);
    final hasWorker = state.worker != null && state.workerUuid != null;
    final previewArgs = AetherConfigBuilder.buildArgs(
      d,
      upstreamSocksPort:
          (eff.upstreamWorker && hasWorker)
              ? AetherConfigBuilder.workerUpstreamPort
              : null,
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(MiliLocale.t('تنظیمات هسته Aether', 'Aether Core Settings')),
        actions: [
          IconButton(
            tooltip: MiliLocale.t('مشاهده دستور و کانفیگ خام', 'View raw CLI & config'),
            icon: const Icon(Symbols.code_rounded),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const ConfigViewPage(initialEngine: 'aether'),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          // 1. Smart 1-Tap Presets
          Text(
            MiliLocale.t('حالت اتصال هوشمند (تک‌کلیکی)', 'One-Tap Smart Presets'),
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: scheme.primary,
                ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _PresetChip(
                label: MiliLocale.t('هوشمند خودکار', 'Smart Auto'),
                subtitle: 'MASQUE · Auto H3/H2',
                icon: Symbols.auto_awesome_rounded,
                selected: d.aetherPreset == 'smart',
                onTap: () => state.updateDevice('aether.preset', 'smart'),
              ),
              _PresetChip(
                label: MiliLocale.t('سرعت بالا (H3 QUIC)', 'H3 QUIC'),
                subtitle: 'HTTP/3 UDP · Balanced',
                icon: Symbols.speed_rounded,
                selected: d.aetherPreset == 'h3_turbo',
                onTap: () => state.updateDevice('aether.preset', 'h3_turbo'),
              ),
              _PresetChip(
                label: MiliLocale.t('ضدفیلتر شدید (ایران)', 'Stealth H2'),
                subtitle: 'HTTP/2 + Fragment · Verified',
                icon: Symbols.shield_rounded,
                selected: d.aetherPreset == 'stealth',
                onTap: () => state.updateDevice('aether.preset', 'stealth'),
              ),
              _PresetChip(
                label: MiliLocale.t('دوپله ناشناس', 'Double-Hop'),
                subtitle: 'Gool (WG over MASQUE)',
                icon: Symbols.hub_rounded,
                selected: d.aetherPreset == 'double_hop',
                onTap: () => state.updateDevice('aether.preset', 'double_hop'),
              ),
              _PresetChip(
                label: MiliLocale.t('ترکیبی با ورکر کلودفلر', 'Worker Hybrid'),
                subtitle: 'CF Worker/Pages → Aether H2',
                icon: Symbols.cloud_sync_rounded,
                selected: d.aetherPreset == 'worker_hybrid',
                onTap: () => state.updateDevice('aether.preset', 'worker_hybrid'),
              ),
              _PresetChip(
                label: MiliLocale.t('دستی پیشرفته', 'Custom'),
                subtitle: MiliLocale.t('انتخاب دقیق پرچم‌ها', 'Manual flags'),
                icon: Symbols.tune_rounded,
                selected: d.aetherPreset == 'custom',
                onTap: () => state.updateDevice('aether.preset', 'custom'),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 2. Ecosystem Integration Switches
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  secondary: Icon(Symbols.bolt_rounded, color: scheme.primary),
                  title: Text(MiliLocale.t('اتصال مجدد سریع (Quick Reconnect)', 'Quick Reconnect')),
                  subtitle: Text(
                    MiliLocale.t(
                      'ذخیره آخرین گیت‌وی سالم برای وصل شدن در چند ثانیه بدون اسکن مجدد',
                      'Reuse last working gateway to skip full endpoint scan',
                    ),
                  ),
                  value: d.aetherQuickReconnect,
                  onChanged: (v) => state.updateDevice('aether.quickReconnect', v),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: Icon(Symbols.verified_user_rounded, color: scheme.primary),
                  title: Text(MiliLocale.t('محافظ هوش مصنوعی (AI-Safe Exit)', 'AI-Safe Exit Guard')),
                  subtitle: Text(
                    MiliLocale.t(
                      'حذف خروجی‌های تحریمی (!IR,HK,CN,RU) روی دوپله (Gool) و ورکر ترکیبی — در تک‌پله غیرفعال است تا تانل قطع نشود',
                      'Refuse sanctioned exits (!IR,HK,CN,RU) on Double-Hop & Worker Hybrid (skipped on single-hop to prevent reconnect loops)',
                    ),
                  ),
                  value: d.aetherAiSafeExit,
                  onChanged: (v) => state.updateDevice('aether.aiSafeExit', v),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  secondary: Icon(Symbols.cloud_done_rounded, color: scheme.primary),
                  title: Text(
                    MiliLocale.t(
                      'عبور از ورکر/پیجز کلودفلر (--upstream)',
                      'Dial via CF Worker/Pages (--upstream)',
                    ),
                  ),
                  subtitle: Text(
                    hasWorker
                        ? MiliLocale.t(
                            'ورکر فعال آماده است (${state.worker!.host}) — مناسب وقتی UDP/WARP بسته است.',
                            'Active worker ready (${state.worker!.host}) — bypasses total UDP/WARP blocks.',
                          )
                        : MiliLocale.t(
                            'ابتدا یک ورکر یا پیجز در بخش اکانت‌ها انتخاب کنید.',
                            'Select a Cloudflare Worker/Pages deployment first.',
                          ),
                  ),
                  value: eff.upstreamWorker,
                  onChanged: (v) async {
                    if (v && d.aetherPreset != 'custom') {
                      await state.updateDevice('aether.preset', 'worker_hybrid');
                    } else if (!v && d.aetherPreset == 'worker_hybrid') {
                      await state.updateDevice('aether.preset', 'smart');
                    }
                    await state.updateDevice('aether.upstreamWorker', v);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 3. MASQUE Endpoint Scanner Integration (never inject VLESS CDN IPs)
          if (state.profile.masque.endpoints.isNotEmpty)
            Card(
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: Icon(Symbols.radar_rounded, color: scheme.primary),
                title: Text(MiliLocale.t('تزریق اندپوینت MASQUE از اسکنر', 'Inject MASQUE Endpoint')),
                subtitle: Text(
                  MiliLocale.t(
                    'استفاده از ${state.profile.masque.endpoints.first} به عنوان --peer برای اتصال فوری',
                    'Use ${state.profile.masque.endpoints.first} as --peer to skip scanning',
                  ),
                ),
                trailing: FilledButton.tonal(
                  onPressed: () {
                    final ep = state.profile.masque.endpoints.first.trim();
                    _peerCtrl.text = ep;
                    state.updateDevice('aether.peer', ep);
                  },
                  child: Text(MiliLocale.t('تزریق', 'Inject')),
                ),
              ),
            ),
          if (state.profile.masque.endpoints.isNotEmpty) const SizedBox(height: 14),

          // 4. Advanced Manual Controls
          Card(
            margin: EdgeInsets.zero,
            child: ExpansionTile(
              initiallyExpanded: d.aetherPreset == 'custom',
              leading: Icon(Symbols.settings_rounded, color: scheme.primary),
              title: Text(MiliLocale.t('تنظیمات پیشرفته پروتکل و اسکن', 'Advanced Protocol & Scan')),
              childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              children: [
                _DropdownRow(
                  label: MiliLocale.t('پروتکل حامل', 'Carrier Protocol'),
                  value: d.aetherProtocol,
                  items: const {
                    'masque': 'MASQUE (Recommended)',
                    'gool': 'Gool (WG over MASQUE)',
                    'mim': 'MiM (MASQUE-in-MASQUE)',
                    'wg': 'WireGuard (WARP)',
                    'gool-classic': 'Gool Classic (WG-in-WG)',
                  },
                  onChanged: (v) async {
                    await state.updateDevice('aether.preset', 'custom');
                    await state.updateDevice('aether.protocol', v);
                  },
                ),
                const SizedBox(height: 10),
                _DropdownRow(
                  label: MiliLocale.t('ترنسپورت', 'Transport'),
                  value: d.aetherTransport,
                  items: const {
                    'auto': 'Auto',
                    'h2': 'HTTP/2 TCP + TLS Fragment',
                    'h3': 'HTTP/3 QUIC (UDP)',
                  },
                  onChanged: (v) async {
                    await state.updateDevice('aether.preset', 'custom');
                    await state.updateDevice('aether.transport', v);
                  },
                ),
                const SizedBox(height: 10),
                _DropdownRow(
                  label: MiliLocale.t('عمق اسکن', 'Scan Mode'),
                  value: d.aetherScan,
                  items: const {
                    'turbo': 'Turbo (Fastest)',
                    'balanced': 'Balanced',
                    'thorough': 'Thorough',
                    'verified': 'Verified (Stealth)',
                    'ironclad': 'Ironclad (Maximum DPI)',
                  },
                  onChanged: (v) async {
                    await state.updateDevice('aether.preset', 'custom');
                    await state.updateDevice('aether.scan', v);
                  },
                ),
                const SizedBox(height: 10),
                _DropdownRow(
                  label: MiliLocale.t('نسخه IP', 'Address Family'),
                  value: d.aetherIpMode,
                  items: const {
                    'v4': 'IPv4 (-4)',
                    'v6': 'IPv6 (-6)',
                    'both': 'Dual Stack (--dual)',
                  },
                  onChanged: (v) => state.updateDevice('aether.ipMode', v),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _peerCtrl,
                  decoration: InputDecoration(
                    labelText: MiliLocale.t('اندپوینت دستی (--peer)', 'Manual Peer (--peer)'),
                    hintText: '162.159.192.1:443',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    helperText: AetherConfigBuilder.isCloudflareCdnIp(d.aetherPeer)
                        ? MiliLocale.t(
                            'آی‌پی CDN کلودفلر برای MASQUE معتبر نیست و خودکار نادیده گرفته می‌شود.',
                            'Cloudflare CDN IP is invalid for MASQUE and is automatically ignored.',
                          )
                        : null,
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (d.aetherPeer.isNotEmpty || _peerCtrl.text.isNotEmpty)
                          IconButton(
                            tooltip: MiliLocale.t('پاک کردن', 'Clear'),
                            icon: const Icon(Symbols.close_rounded),
                            onPressed: () {
                              _peerCtrl.clear();
                              state.updateDevice('aether.peer', '');
                            },
                          ),
                        IconButton(
                          tooltip: MiliLocale.t('ذخیره', 'Save'),
                          icon: const Icon(Symbols.check_rounded),
                          onPressed: () =>
                              state.updateDevice('aether.peer', _peerCtrl.text.trim()),
                        ),
                      ],
                    ),
                  ),
                  onSubmitted: (v) => state.updateDevice('aether.peer', v.trim()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _sniCtrl,
                  decoration: InputDecoration(
                    labelText: MiliLocale.t('SNI سفارشی MASQUE (--masque-sni)', 'Custom MASQUE SNI'),
                    hintText: 'consumer-masque.cloudflareclient.com',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: const Icon(Symbols.check_rounded),
                      onPressed: () =>
                          state.updateDevice('aether.masqueSni', _sniCtrl.text.trim()),
                    ),
                  ),
                  onSubmitted: (v) => state.updateDevice('aether.masqueSni', v.trim()),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _cmdCtrl,
                  decoration: InputDecoration(
                    labelText: MiliLocale.t('چسباندن دستور مستقیم Aether', 'Paste Aether Command'),
                    hintText: 'aether --masque --h2 --verified -4',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    suffixIcon: IconButton(
                      icon: const Icon(Symbols.play_arrow_rounded),
                      onPressed: () => _applyCommand(state),
                    ),
                  ),
                  onSubmitted: (_) => _applyCommand(state),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 5. Effective CLI Preview
          Card(
            margin: EdgeInsets.zero,
            color: scheme.surfaceContainerHigh,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    MiliLocale.t('دستور نهایی اجرا روی هسته:', 'Effective Engine Arguments:'),
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    'aether ${previewArgs.join(' ')}',
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                      fontFamily: 'JetBrainsMono',
                      fontSize: 11.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  final String label;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _PresetChip({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? scheme.primaryContainer
              : scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 18,
              color: selected ? scheme.onPrimaryContainer : scheme.primary,
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: selected ? scheme.onPrimaryContainer : scheme.onSurface,
                  ),
                ),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 10,
                    color: selected
                        ? scheme.onPrimaryContainer.withValues(alpha: 0.8)
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DropdownRow extends StatelessWidget {
  final String label;
  final String value;
  final Map<String, String> items;
  final ValueChanged<String> onChanged;

  const _DropdownRow({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final safeValue = items.containsKey(value) ? value : items.keys.first;
    return DropdownButtonFormField<String>(
      initialValue: safeValue,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
      items: [
        for (final e in items.entries)
          DropdownMenuItem(value: e.key, child: Text(e.value)),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}
