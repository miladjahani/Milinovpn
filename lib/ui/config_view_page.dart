import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/aether_config.dart';
import '../services/subscription_exporter.dart';
import '../services/vpn_channel.dart';
import '../state/app_state.dart';
import 'expressive.dart';
import 'mili_i18n.dart';

/// Multi-client subscription & core config exporter:
/// - Standard Share URIs (v2rayNG, ZedSecure, Hiddify, Karing, NekoBox)
/// - Base64 Subscription (universal import in all VPN clients)
/// - Portable Clash / Mihomo YAML (FlClash, Clash Verge, Mihomo Party, ZedSecure)
/// - Portable Sing-Box JSON (Hiddify, Sing-Box, NekoBox)
/// - Raw Core Configs (Xray JSON, Mihomo YAML, Concord YAML)
class ConfigViewPage extends StatefulWidget {
  final String? initialEngine;

  const ConfigViewPage({super.key, this.initialEngine});

  @override
  State<ConfigViewPage> createState() => _ConfigViewPageState();
}

class _ConfigViewPageState extends State<ConfigViewPage> {
  String _selectedFormat = 'uris';
  Future<String>? _config;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_config == null) {
      final init = widget.initialEngine;
      if (init == 'xray' || init == 'mihomo' || init == 'concord' || init == 'aether') {
        _selectedFormat = init!;
      }
      _load(_selectedFormat);
    }
  }

  void _load(String format) {
    final state = AppScope.read(context);
    final worker = state.worker;
    final uuid = state.selected?.account.uuid;

    setState(() {
      _selectedFormat = format;
      switch (format) {
        case 'uris':
          _config = Future<String>.value(
            SubscriptionExporter.buildPlainUris(
              state.profile,
              state.device,
              worker: worker,
              uuid: uuid,
            ),
          );
        case 'base64':
          _config = Future<String>.value(
            SubscriptionExporter.buildBase64Subscription(
              state.profile,
              state.device,
              worker: worker,
              uuid: uuid,
            ),
          );
        case 'clash':
          _config = Future<String>.value(
            SubscriptionExporter.buildPortableClashYaml(
              state.profile,
              state.device,
              worker: worker,
              uuid: uuid,
            ),
          );
        case 'singbox':
          _config = Future<String>.value(
            SubscriptionExporter.buildPortableSingBoxJson(
              state.profile,
              state.device,
              worker: worker,
              uuid: uuid,
            ),
          );
        case 'mihomo':
          final own = state.mihomoConnection();
          _config = Future<String>.value(
            state.buildMihomoConfig(connection: own),
          );
        case 'concord':
          final own = state.concordConnection();
          _config = Future<String>.value(
            state.buildConcordConfig(connection: own),
          );
        case 'aether':
          final eff = AetherConfigBuilder.resolveProfile(state.device);
          final useUpstream =
              eff.upstreamWorker && worker != null && uuid != null;
          final args = AetherConfigBuilder.buildArgs(
            state.device,
            upstreamSocksPort: useUpstream
                ? AetherConfigBuilder.workerUpstreamPort
                : null,
          );
          _config = Future<String>.value(
            '# Aether (${eff.protocol.toUpperCase()} · ${eff.transport.toUpperCase()} · ${eff.scan})\n'
            'aether ${args.join(' ')}\n',
          );
        case 'xray':
        default:
          _config = state.buildConfig().then(
            (build) => const JsonEncoder.withIndent('  ').convert(build.config),
          );
      }
    });
  }

  String _fileName(String format) => switch (format) {
    'uris' => 'miliconfig-links.txt',
    'base64' => 'miliconfig-sub.txt',
    'clash' => 'miliconfig-clash.yaml',
    'singbox' => 'miliconfig-singbox.json',
    'mihomo' => 'miliconfig-mihomo.yaml',
    'concord' => 'miliconfig-concord.yaml',
    'aether' => 'miliconfig-aether.txt',
    _ => 'miliconfig-xray.json',
  };

  String _formatHint(String format) => switch (format) {
    'uris' => MiliLocale.t(
      'سازگار با v2rayNG، ZedSecure، Hiddify، Karing و NekoBox',
      'Compatible with v2rayNG, ZedSecure, Hiddify, Karing & NekoBox',
    ),
    'base64' => MiliLocale.t(
      'خروجی استاندارد Base64 برای ایمپورت مستقیم ساب در همه کلاینت‌ها',
      'Standard Base64 subscription for error-free import in any client',
    ),
    'clash' => MiliLocale.t(
      'پروفایل استاندارد Clash/Mihomo برای FlClash، Clash Verge و Karing',
      'Portable Clash/Mihomo profile for FlClash, Clash Verge & Karing',
    ),
    'singbox' => MiliLocale.t(
      'کانفیگ استاندارد Sing-Box 1.11+ برای Hiddify، Sing-Box و ZedSecure',
      'Standard Sing-Box 1.11+ JSON for Hiddify, Sing-Box & ZedSecure',
    ),
    'mihomo' => MiliLocale.t(
      'خروجی خام هسته داخلی Mihomo (شامل پورت‌ها و مسیرها)',
      'Raw internal Mihomo core YAML (includes local listeners & routes)',
    ),
    'concord' => MiliLocale.t(
      'خروجی خام هسته داخلی Concord (Rust)',
      'Raw internal Concord (Rust) core YAML',
    ),
    'aether' => MiliLocale.t(
      'دستور و پرچم‌های فعال هسته Aether (Rust + quiche)',
      'Active Aether (Rust + quiche) CLI command & flags',
    ),
    _ => MiliLocale.t(
      'خروجی خام هسته داخلی Xray (v26)',
      'Raw internal Xray (v26) core JSON',
    ),
  };

  Future<void> _showQr(String data) async {
    if (data.trim().isEmpty) return;
    final payload = data.length > 2200 ? data.substring(0, 2200) : data;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(MiliLocale.t('کد QR اشتراک', 'Subscription QR')),
        content: SizedBox(
          width: 260,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: QrImageView(
                  data: payload,
                  version: QrVersions.auto,
                  size: 220,
                  backgroundColor: Colors.white,
                ),
              ),
              if (data.length > 2200) ...[
                const SizedBox(height: 10),
                Text(
                  MiliLocale.t(
                    'متن طولانی بود و برای QR خلاصه شد؛ برای کل خروجی از کپی یا ذخیره استفاده کنید.',
                    'Truncated for QR capacity; use Copy or Save for the full export.',
                  ),
                  style: const TextStyle(fontSize: 11),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(MiliLocale.t('بستن', 'Close')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final formats = <(String, String)>[
      ('uris', MiliLocale.t('لینک‌ها', 'URIs')),
      ('base64', 'Base64'),
      ('clash', 'Clash/Mihomo'),
      ('singbox', 'Sing-Box'),
      ('xray', 'Xray Raw'),
      ('mihomo', 'Mihomo Raw'),
      ('concord', 'Concord Raw'),
      ('aether', 'Aether CLI'),
    ];

    return Scaffold(
      appBar: ExpressiveSubpageHeader(
        title: MiliLocale.t('خروجی ساب و کانفیگ', 'Export subs & configs'),
        subtitle: _formatHint(_selectedFormat),
        actions: [
          IconButton(
            tooltip: MiliLocale.t('کد QR', 'QR Code'),
            icon: const Icon(Symbols.qr_code_2_rounded),
            onPressed: () async {
              final text = await _config;
              if (text == null || !context.mounted) return;
              await _showQr(text);
            },
          ),
          IconButton(
            tooltip: MiliLocale.t('ذخیره فایل', 'Save file'),
            icon: const Icon(Symbols.download_rounded),
            onPressed: () async {
              final text = await _config;
              if (text == null || text.trim().isEmpty || !context.mounted) return;
              try {
                await VpnChannel.saveFile(
                  name: _fileName(_selectedFormat),
                  content: text,
                );
                if (!context.mounted) return;
                ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
                  SnackBar(
                    content: Text(
                      MiliLocale.t(
                        'فایل ${_fileName(_selectedFormat)} ذخیره شد',
                        'Saved ${_fileName(_selectedFormat)}',
                      ),
                    ),
                  ),
                );
              } catch (e) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
                  SnackBar(content: Text('$e')),
                );
              }
            },
          ),
          IconButton(
            tooltip: MiliLocale.t('کپی', 'Copy'),
            icon: const Icon(Symbols.content_copy_rounded),
            onPressed: () async {
              final text = await _config;
              if (text == null || !context.mounted) return;
              await Clipboard.setData(ClipboardData(text: text));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
                SnackBar(
                  content: Text(
                    MiliLocale.t(
                      'خروجی کپی شد و آماده ایمپورت است',
                      'Export copied and ready to import',
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 46,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
              itemCount: formats.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final (key, label) = formats[i];
                final active = key == _selectedFormat;
                return ChoiceChip(
                  label: Text(label),
                  selected: active,
                  onSelected: (_) => _load(key),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: scheme.outlineVariant.withValues(alpha: 0.45),
                ),
              ),
              child: Text(
                _formatHint(_selectedFormat),
                style: TextStyle(
                  fontSize: 11.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<String>(
              future: _config,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('${snapshot.error}'),
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final text = snapshot.data!;
                if (text.trim().isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        MiliLocale.t(
                          'هنوز ورکر یا نودی برای خروجی گرفتن ثبت نشده است.',
                          'No worker or node is configured to export yet.',
                        ),
                      ),
                    ),
                  );
                }
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(14),
                  child: SelectableText(
                    text,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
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
