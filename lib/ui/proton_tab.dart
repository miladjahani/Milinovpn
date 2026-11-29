import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_symbols_icons/symbols.dart';

import '../services/exit_location_service.dart';
import '../services/local_proxy.dart';
import '../services/my_ip.dart';
import '../services/proton.dart';
import '../state/app_state.dart';
import 'mili_i18n.dart';

/// Proton VPN without an account.
///
/// The live path generates profiles from Proton's official credentialless
/// session; the public Gluetun directory stays as a read-only fallback when the
/// API cannot be reached and no certificate is stored yet.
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
  String _query = '';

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
    final client = state.isConnected
        ? proxiedClient(LocalProxy.port)
        : http.Client();
    try {
      final locations = await fetchProtonLocations(client: client);
      if (mounted) setState(() => _locations = locations);
    } catch (e) {
      if (mounted) setState(() => _directoryError = '$e');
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

  Future<void> _use(ProtonProfile profile) async {
    final state = AppScope.read(context);
    try {
      await state.useProtonProfile(profile);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            MiliLocale.t(
              'حالت «نود مستقیم» با ${profile.server.label} فعال شد؛ دکمه اتصال را بزنید.',
              'Node mode now uses ${profile.server.label}; press connect.',
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e')),
      );
    }
  }

  /// A location straight from the public directory: no certificate needed, so
  /// Proton stays usable even when the API registration fails.
  Future<void> _useLocation(ProtonLocation location) async {
    final state = AppScope.read(context);
    try {
      await state.useProtonNode(
        name: location.label,
        country: location.country,
        city: location.city,
        host: location.hostname,
        peerPublicKey: location.publicKey,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            MiliLocale.t(
              'حالت «نود مستقیم» با ${location.place} فعال شد؛ دکمه اتصال را بزنید.',
              'Node mode now uses ${location.place}; press connect.',
            ),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  List<ProtonProfile> _filteredProfiles(List<ProtonProfile> all) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return all;
    return all
        .where(
          (p) =>
              p.server.country.toLowerCase().contains(q) ||
              p.server.city.toLowerCase().contains(q) ||
              p.server.label.toLowerCase().contains(q) ||
              p.server.entryIp.contains(q),
        )
        .toList();
  }

  List<ProtonLocation> _filteredLocations() {
    final all = _locations ?? const <ProtonLocation>[];
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return all;
    return all
        .where(
          (l) =>
              l.country.toLowerCase().contains(q) ||
              l.city.toLowerCase().contains(q) ||
              l.server.toLowerCase().contains(q) ||
              l.hostname.toLowerCase().contains(q),
        )
        .toList();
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
    ScaffoldMessenger.of(context).showSnackBar(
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
    final profiles = _filteredProfiles(state.protonProfiles);
    final locations = _filteredLocations();
    final stage = state.protonStage;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh.withValues(alpha: 0.58),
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
                  Icon(Symbols.shield_rounded, color: scheme.primary, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      MiliLocale.t(
                        'پروفایل‌های پروتون (بدون حساب)',
                        'Proton profiles (no account)',
                      ),
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                MiliLocale.t(
                  'کلید این دستگاه یک‌بار با نشست رسمی «credentialless» پروتون ثبت می‌شود و بعد بدون حساب به سرورهای رایگان وصل می‌شوید. پروتون WireGuard است، پس در حالت «نود مستقیم» استفاده می‌شود.',
                  'This device key is registered once through Proton\'s official credentialless session, then free servers work without an account. Proton is WireGuard, so it runs in Direct Node mode.',
                ),
                style: TextStyle(
                  fontSize: 10.5,
                  height: 1.55,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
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
                Row(
                  children: [
                    FilledButton.icon(
                      onPressed: _generate,
                      icon: Icon(
                        state.protonProfiles.isEmpty
                            ? Symbols.bolt_rounded
                            : Symbols.refresh_rounded,
                        size: 17,
                      ),
                      label: Text(
                        state.protonProfiles.isEmpty
                            ? MiliLocale.t('ساخت پروفایل پروتون', 'Generate Proton profiles')
                            : MiliLocale.t('بروزرسانی پروفایل‌ها', 'Refresh profiles'),
                      ),
                    ),
                    if (state.protonProfiles.isNotEmpty) ...[
                      const SizedBox(width: 10),
                      Text(
                        MiliLocale.t(
                          '${state.protonProfiles.length} سرور',
                          '${state.protonProfiles.length} servers',
                        ),
                        style: TextStyle(
                          fontSize: 10.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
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
                    'لیست زنده پروتون دریافت نشد؛ از لیست سرورهای همراه برنامه استفاده شد. این سرورها را می‌توانید همین‌جا انتخاب کنید.',
                    'The live Proton list could not be fetched; the bundled servers are shown and usable here.',
                  ),
                  style: TextStyle(
                    fontSize: 10,
                    color: scheme.tertiary,
                    height: 1.5,
                  ),
                ),
              ],
              if (state.protonCertificateExpiry != null) ...[
                const SizedBox(height: 8),
                Text(
                  MiliLocale.t(
                    'اعتبار کلید: ${state.protonCertificateExpiry!.toLocal().toString().split(' ').first}',
                    'Key valid until: ${state.protonCertificateExpiry!.toLocal().toString().split(' ').first}',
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
        const SizedBox(height: 10),
        TextField(
          controller: _search,
          decoration: InputDecoration(
            isDense: true,
            prefixIcon: const Icon(Symbols.search_rounded, size: 20),
            hintText: MiliLocale.t(
              'جستجوی کشور، شهر یا سرور…',
              'Search country, city or server…',
            ),
          ),
          onChanged: (value) => setState(() => _query = value),
        ),
        const SizedBox(height: 10),
        if (state.protonProfiles.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, bottom: 6),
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
          for (final profile in profiles)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: _ProtonProfileRow(
                profile: profile,
                onUse: () => _use(profile),
              ),
            ),
        ] else ...[
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, bottom: 6),
            child: Text(
              MiliLocale.t(
                'لوکیشن‌های پروتون (برای انتخاب لمس کنید)',
                'Proton locations (tap to use)',
              ),
              style: TextStyle(
                fontSize: 10.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          if (_loadingDirectory)
            const LinearProgressIndicator(minHeight: 3)
          else if (_directoryError != null)
            Text(
              MiliLocale.t(
                'کاتالوگ دریافت نشد: $_directoryError',
                'Could not load the directory: $_directoryError',
              ),
              style: TextStyle(fontSize: 10.5, color: scheme.error),
            )
          else
            for (final location in locations)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: _ProtonLocationRow(
                  location: location,
                  onUse: () => _useLocation(location),
                  onCopy: () => _copy(location),
                ),
              ),
        ],
      ],
    );
  }
}

class _ProtonProfileRow extends StatelessWidget {
  final ProtonProfile profile;
  final VoidCallback onUse;

  const _ProtonProfileRow({required this.profile, required this.onUse});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final country = profile.server.country;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh.withValues(alpha: 0.58),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Row(
        children: [
          Text(
            country.length == 2 ? countryFlag(country) : '🌐',
            style: const TextStyle(fontSize: 19),
          ),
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
                  '${profile.server.entryIp}:${profile.port}'
                  '${profile.latencyMs == null ? '' : ' · ${profile.latencyMs} ms'}',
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
  final VoidCallback onUse;
  final VoidCallback onCopy;

  const _ProtonLocationRow({
    required this.location,
    required this.onUse,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 7, 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh.withValues(alpha: 0.58),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Row(
        children: [
          Icon(Symbols.public_rounded, size: 18, color: scheme.primary),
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
