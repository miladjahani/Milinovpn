import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../models/mihomo_profile.dart';
import '../state/app_state.dart';
import 'chain_proxies_page.dart';
import 'concord_settings_page.dart';
import 'config_view_page.dart';
import 'expressive.dart';
import 'mihomo_routes_page.dart';
import 'mili_i18n.dart';

/// Subscription & node manager for the Concord (Rust) core.
/// Supports instant subscription deletion, multi-protocol node management,
/// route switching, and direct YAML config export.
class ConcordPage extends StatefulWidget {
  const ConcordPage({super.key});

  @override
  State<ConcordPage> createState() => _ConcordPageState();
}

class _ConcordPageState extends State<ConcordPage> {
  bool _busy = false;

  Future<void> _addSubscription(AppState state) async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          MiliLocale.t('افزودن اشتراک Concord', 'Add Concord subscription'),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: InputDecoration(
                labelText: MiliLocale.t('نام اشتراک', 'Name'),
                hintText: 'Concord Sub',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: urlCtrl,
              decoration: InputDecoration(
                labelText: MiliLocale.t('لینک ساب (YAML / Base64)', 'Subscription URL'),
                hintText: 'https://...',
                suffixIcon: IconButton(
                  tooltip: MiliLocale.t('چسباندن', 'Paste'),
                  icon: const Icon(Symbols.content_paste_rounded, size: 19),
                  onPressed: () async {
                    final clip = await Clipboard.getData(Clipboard.kTextPlain);
                    final text = clip?.text?.trim() ?? '';
                    if (text.isNotEmpty) urlCtrl.text = text;
                  },
                ),
              ),
              keyboardType: TextInputType.url,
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
    final name = nameCtrl.text.trim().isEmpty
        ? 'Concord ${state.concordSubscriptions.length + 1}'
        : nameCtrl.text.trim();
    nameCtrl.dispose();
    urlCtrl.dispose();
    if (ok != true || url.isEmpty) return;

    final next = [
      ...state.concordSubscriptions,
      MihomoSubscription(
        id: 'c_${DateTime.now().microsecondsSinceEpoch}',
        name: name,
        url: url,
      ),
    ];
    await state.saveConcordSubscriptions(next);
    await state.refreshMihomoProviderInfo();
  }

  Future<void> _deleteInstant(AppState state, MihomoSubscription sub) async {
    await state.removeConcordSubscription(sub.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            MiliLocale.t(
              'اشتراک «${sub.name}» حذف شد',
              'Removed "${sub.name}"',
            ),
          ),
          action: SnackBarAction(
            label: MiliLocale.t('بازگردانی', 'Undo'),
            onPressed: () => state.saveConcordSubscriptions([
              ...state.concordSubscriptions,
              sub,
            ]),
          ),
        ),
      );
  }

  Future<void> _connectConcord(AppState state) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (state.engine != 'concord') {
        await state.setEngine('concord');
      }
      if (state.isConnected) {
        await state.reconnect();
      } else {
        await state.connect();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final subs = state.concordSubscriptions;
        final isActive = state.isConcord && state.isConnected;
        return Scaffold(
          appBar: ExpressiveSubpageHeader(
            title: MiliLocale.t('مدیریت Concord (Rust)', 'Concord (Rust)'),
            subtitle: MiliLocale.t(
              'اشتراک‌ها، نودهای چندپروتکله و تنظیمات هسته Concord',
              'Subscriptions, multi-protocol nodes and Concord settings',
            ),
            actions: [
              if (state.exportUnlocked.value)
                IconButton(
                  tooltip: MiliLocale.t('خروجی YAML', 'Export YAML'),
                  icon: const Icon(Symbols.code_rounded),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          const ConfigViewPage(initialEngine: 'concord'),
                    ),
                  ),
                ),
              IconButton(
                tooltip: MiliLocale.t('تنظیمات Concord', 'Concord settings'),
                icon: const Icon(Symbols.tune_rounded),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const ConcordSettingsPage(),
                  ),
                ),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _addSubscription(state),
            icon: const Icon(Symbols.add_link_rounded),
            label: Text(MiliLocale.t('افزودن ساب', 'Add sub')),
          ),
          body: ExpressivePageBackdrop(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 92),
              children: [
                BentoSurface(
                  highlight: isActive,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          BentoIcon(Symbols.bolt_rounded, filled: isActive),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Concord Rust Core',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                Text(
                                  MiliLocale.t(
                                    '${subs.length} اشتراک · ${state.profile.chains.length} نود · ${state.device.concordCongestionControl.toUpperCase()}',
                                    '${subs.length} subs · ${state.profile.chains.length} nodes · ${state.device.concordCongestionControl.toUpperCase()}',
                                  ),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: scheme.onSurfaceVariant,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _busy ? null : () => _connectConcord(state),
                            icon: Icon(
                              isActive
                                  ? Symbols.refresh_rounded
                                  : Symbols.power_settings_new_rounded,
                              size: 18,
                            ),
                            label: Text(
                              isActive
                                  ? MiliLocale.t('اعمال مجدد', 'Reload')
                                  : MiliLocale.t('اتصال', 'Connect'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: const [
                          BentoTag('VLESS + REALITY'),
                          BentoTag('XHTTP'),
                          BentoTag('Hysteria2'),
                          BentoTag('TUIC'),
                          BentoTag('AnyTLS'),
                          BentoTag('AmneziaWG'),
                          BentoTag('MASQUE'),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const MihomoRoutesPage(),
                          ),
                        ),
                        icon: const Icon(Symbols.alt_route_rounded, size: 18),
                        label: Text(
                          MiliLocale.t('مسیریابی و نودها', 'Routes & nodes'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const ChainProxiesPage(),
                          ),
                        ),
                        icon: const Icon(Symbols.hub_rounded, size: 18),
                        label: Text(
                          MiliLocale.t('نودهای شخصی', 'Custom nodes'),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        MiliLocale.t('لیست اشتراک‌های Concord', 'Concord subscriptions'),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _addSubscription(state),
                      icon: const Icon(Symbols.add_rounded, size: 18),
                      label: Text(MiliLocale.t('افزودن ساب', 'Add Sub')),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (subs.isEmpty)
                  BentoSurface(
                    padding: const EdgeInsets.all(18),
                    child: Text(
                      MiliLocale.t(
                        'هنوز اشتراکی اضافه نشده است. Concord می‌تواند مستقیم با ورکر، WARP، MASQUE یا نودهای شخصی شما نیز متصل شود.',
                        'No subscriptions yet. Concord also connects directly with your Worker, WARP, MASQUE, or custom nodes.',
                      ),
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  for (final sub in subs) ...[
                    BentoSurface(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Symbols.link_rounded,
                            size: 20,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  sub.name,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  sub.url,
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
                          IconButton(
                            tooltip: MiliLocale.t('حذف فوری اشتراک', 'Delete subscription'),
                            icon: Icon(
                              Symbols.delete_rounded,
                              color: scheme.error,
                              size: 20,
                            ),
                            onPressed: () => _deleteInstant(state, sub),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
              ],
            ),
          ),
        );
      },
    );
  }
}
