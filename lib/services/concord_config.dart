import 'dart:convert';
import 'dart:math';

import '../models/mihomo_profile.dart';
import '../models/mihomo_routes.dart';
import '../models/settings.dart';
import 'proxy_uri.dart';
import 'subscription_parser.dart';
import 'xray_config.dart';

/// One outbound proxy in a generated Concord YAML configuration.
typedef ConcordProxy = Map<String, Object?>;

/// Builds Concord (Rust core) outbound proxies from MiliConfig's active profile,
/// supporting all combined protocols and transports that Concord natively runs:
/// VLESS + REALITY + XHTTP / WS / gRPC / H2 / HTTPUpgrade, VMess, Trojan,
/// Shadowsocks / SS-2022, Hysteria2, TUIC, AnyTLS, WireGuard + AmneziaWG,
/// MASQUE, Snell, NaiveProxy, SSH, SOCKS5 and HTTP.
class ConcordConnection {
  static const entryGroup = 'MILI-CONCORD-ENTRY';

  final List<ConcordProxy> entries;
  final List<ConcordProxy> exits;
  final String label;
  final List<String> notes;
  final ExitNode? exitType;
  final bool preferFirstActive;

  const ConcordConnection({
    required this.entries,
    this.exits = const [],
    required this.label,
    this.notes = const [],
    this.exitType,
    this.preferFirstActive = false,
  });

  bool get isEmpty => entries.isEmpty;

  List<ConcordProxy> get active => exits.isNotEmpty ? exits : entries;

  List<String> get entryNames => [for (final p in entries) '${p['name']}'];

  List<String> get activeNames => [for (final p in active) '${p['name']}'];

  bool get isChained => exits.isNotEmpty;

  /// Converts the active MiliConfig connection into Concord outbounds.
  ///
  /// [nativeConcord] is true on Desktop (Windows/Linux) where the native Rust
  /// `concord` binary runs directly, unlocking native `xhttp`, `masque`,
  /// `anytls`, `tuic`, `amnezia-wg-option`, `ech`, and `smart` groups. On
  /// Android it emits Clash-compatible fallbacks so the embedded TUN core loads
  /// the profile cleanly with zero unsupported-key errors.
  static ConcordConnection of(
    Profile profile,
    DeviceSettings device, {
    ActiveWorker? worker,
    List<ActiveWorker> extraWorkers = const [],
    String? uuid,
    ChainProxy? overrideNode,
    bool nativeConcord = true,
    Random? random,
  }) {
    final rnd = random ?? Random();
    final mode =
        ConnectionMode.values.asNameMap()[device.connectionType] ??
        ConnectionMode.worker;

    final List<ConcordProxy> entries;
    final notes = <String>[];

    switch (mode) {
      case ConnectionMode.worker:
        entries = _worker(
          profile,
          device,
          worker,
          uuid,
          extraWorkers: extraWorkers,
          nativeConcord: nativeConcord,
          random: rnd,
        );
        if (!nativeConcord && device.workerProtocol == 'vless_xhttp') {
          notes.add(
            'Android Concord compatibility mode uses VLESS WebSocket for '
            'XHTTP workers; Desktop Concord uses native XHTTP.',
          );
        }
      case ConnectionMode.warp:
        entries = _warp(profile, device, nativeConcord: nativeConcord);
      case ConnectionMode.masque:
        if (!nativeConcord) {
          throw StateError(
            'Native MASQUE in Concord requires Desktop Concord or the Xray engine.',
          );
        }
        entries = _masque(profile, device);
      case ConnectionMode.node:
        final orderedChains = <ChainProxy>[
          if (overrideNode != null) overrideNode,
          for (final c in profile.chains)
            if (overrideNode == null || c.id != overrideNode.id) c,
        ];
        final chains = _chains(
          orderedChains,
          'NODE',
          nativeConcord: nativeConcord,
          ech: device.concordEch && profile.vless.ech.enabled,
        );
        if (chains.isEmpty) {
          throw StateError(
            'Add a node in Nodes → Chain proxies first, or add a Concord subscription.',
          );
        }
        if (orderedChains.any(_hasDialMode)) {
          notes.add(
            'Kernel SNI-Spoofing (dialMode) is an Xray MiLi-Core feature; '
            'Concord connects directly with TLS/REALITY/ECH.',
          );
        }
        return ConcordConnection(entries: chains, label: 'Node', notes: notes, preferFirstActive: overrideNode != null);
      case ConnectionMode.serverless:
        throw StateError(
          'Serverless obfuscation runs on the Xray (MiLi-Core) engine. '
          'Switch to Xray or use a Concord subscription / worker.',
        );
      case ConnectionMode.psiphon:
      case ConnectionMode.tor:
        throw StateError(
          '${mode.label} runs on the Xray engine. Use Xray, or pick a Worker, '
          'WARP, MASQUE, Node or Subscription for Concord.',
        );
    }

    final exit = XrayConfigBuilder.exitFor(mode, device, profile.chains);
    final exits = <ConcordProxy>[];
    ExitNode? processExit;
    if (exit == ExitNode.chain) {
      final chain = XrayConfigBuilder.chainFor(mode, device, profile.chains);
      if (chain != null) {
        final proxy = parseChainProxy(
          chain,
          'CHAIN',
          1,
          nativeConcord: nativeConcord,
          ech: device.concordEch,
        );
        if (proxy != null) {
          final isWg = proxy['type'] == 'wireguard';
          if (isWg && mode == ConnectionMode.warp && entries.isNotEmpty) {
            proxy['dialer-proxy'] = entries.first['name'];
          } else if (isWg && mode == ConnectionMode.worker) {
            if (profile.warp.account != null && profile.warp.endpoints.isNotEmpty) {
              final warpEntries = _warp(profile, device, nativeConcord: nativeConcord);
              if (warpEntries.isNotEmpty) {
                entries.addAll(warpEntries);
                proxy['dialer-proxy'] = warpEntries.first['name'];
                notes.add(
                  'Proton/WireGuard uses UDP: routed automatically via WARP instead of TCP-only Worker.',
                );
              }
            } else {
              notes.add(
                'Cloudflare Workers are TCP-only and cannot tunnel WireGuard UDP; Proton connects directly.',
              );
            }
          } else {
            proxy['dialer-proxy'] = entryGroup;
          }
          exits.add(proxy);
        }
        if (_hasDialMode(chain)) {
          notes.add(
            'Kernel SNI-Spoofing (dialMode) applies only on the Xray engine.',
          );
        }
      }
    } else if (exit == ExitNode.psiphon || exit == ExitNode.tor) {
      processExit = exit;
      exits.add({
        'name': exit == ExitNode.psiphon ? 'CONCORD-EXIT-PSIPHON' : 'CONCORD-EXIT-TOR',
        'type': 'socks5',
        'server': '127.0.0.1',
        'port': XrayConfigBuilder.exitPort,
        'udp': exit == ExitNode.psiphon,
      });
    }

    return ConcordConnection(
      entries: entries,
      exits: exits,
      label: mode.label,
      notes: notes,
      exitType: processExit,
    );
  }

  static List<ConcordProxy> _worker(
    Profile profile,
    DeviceSettings device,
    ActiveWorker? worker,
    String? uuid, {
    List<ActiveWorker> extraWorkers = const [],
    required bool nativeConcord,
    required Random random,
  }) {
    if (worker == null || uuid == null) {
      throw StateError('Deploy or select a worker first.');
    }
    final proto = device.workerProtocol;
    if (proto == 'mili_swarm') {
      return const [
        {
          'name': 'CONCORD-SWARM-1',
          'type': 'socks5',
          'server': '127.0.0.1',
          'port': 1828,
          'udp': true,
        },
      ];
    }
    final allWorkers = <ActiveWorker>[
      worker,
      for (final extra in extraWorkers)
        if (extra.host != worker.host) extra,
    ];
    final domain = worker.customDomain ?? worker.host;
    final cdn = profile.vless.customCdn;
    // Prioritize Custom CDN & scanned Clean IPs BEFORE raw workers.dev/pages.dev domains
    // and include all active Worker + Pages deployments for concurrent multi-egress.
    final addresses = <String>[
      if (cdn.enabled) ...cdn.addresses,
      ...profile.vless.cleanIps,
      for (final w in allWorkers) w.customDomain ?? w.host,
    ];
    final ports = profile.vless.ports.isEmpty
        ? const [443]
        : profile.vless.ports;
    final fingerprint = _fingerprint(profile.vless.tlsFingerprint);
    final useEch =
        nativeConcord && (device.concordEch || profile.vless.ech.enabled);

    final proxyIpSlots = profile.vless.proxyIps.isEmpty
        ? const <String?>[null]
        : [for (final pip in profile.vless.proxyIps) pip.trim()]
              .where((pip) => pip.isNotEmpty)
              .toList(growable: false);
    final effectivePips = proxyIpSlots.isEmpty ? const <String?>[null] : proxyIpSlots;

    const maxNodes = 24;
    final proxies = <ConcordProxy>[];
    var index = 1;
    outer:
    for (final port in ports) {
      for (var pass = 0; pass < effectivePips.length; pass++) {
        for (var addrIdx = 0; addrIdx < addresses.length; addrIdx++) {
          if (proxies.length >= maxNodes) break outer;
          final address = addresses[addrIdx];
          final isCdn = cdn.enabled && cdn.addresses.contains(address);
          ActiveWorker? matchedWorker;
          for (final w in allWorkers) {
            if ((w.customDomain ?? w.host) == address) {
              matchedWorker = w;
              break;
            }
          }
          final effectiveDomain =
              matchedWorker != null ? (matchedWorker.customDomain ?? matchedWorker.host) : domain;
          final host = isCdn ? (cdn.host ?? effectiveDomain) : effectiveDomain;
          // Canonical lowercase SNI avoids rustls / Go TLS SAN handshake mismatches
          // on pages.dev and custom domains.
          final sni = isCdn ? (cdn.sni ?? effectiveDomain) : effectiveDomain.toLowerCase();
          final pipIdx = (addrIdx + pass) % effectivePips.length;
          final pip = effectivePips[pipIdx];
          final pipQuery = pip == null ? '' : '&proxyip=${Uri.encodeQueryComponent(pip)}';
          final pipOnlyQuery = pip == null ? '' : '?proxyip=${Uri.encodeQueryComponent(pip)}';
          final pipSuffix = pip == null ? '' : '-P${pipIdx + 1}';
          final nodeName = 'CONCORD-WORKER-$index$pipSuffix';

          if (proto == 'shadowsocks_ws') {
            proxies.add({
              'name': nodeName,
              'type': 'ss',
              'cipher': 'aes-256-gcm',
              'password': uuid,
              'server': address,
              'port': port,
              'udp': true,
              if (!nativeConcord && _resolveDialMode(profile.vless.dialMode, host: host, sni: sni) != null)
                'dial-mode': _resolveDialMode(profile.vless.dialMode, host: host, sni: sni),
              'plugin': 'v2ray-plugin',
              'plugin-opts': {
                'mode': 'websocket',
                'tls': true,
                'host': host,
                'path': '/$uuid/ss$pipOnlyQuery',
                'skip-cert-verify': false,
              },
            });
            index++;
            continue;
          }

          if (proto == 'vless_xhttp' && nativeConcord) {
            final xPath = '/$uuid/xhttp/$pipOnlyQuery';
            proxies.add({
              'name': nodeName,
              'type': 'vless',
              'uuid': uuid,
              'server': address,
              'port': port,
              'udp': true,
              'tls': true,
              'servername': sni,
              'alpn': const ['h2', 'http/1.1'],
              'skip-cert-verify': false,
              if (useEch) 'ech': true,
              if (fingerprint != null) 'client-fingerprint': fingerprint,
              'network': 'xhttp',
              'xhttp-opts': {
                'path': xPath,
                'host': host,
                'mode': 'auto',
              },
            });
            index++;
            continue;
          }

          final enableEch = device.concordEch || profile.vless.ech.enabled;
          final wsPath = '${_wsPath(random)}?ed=2560$pipQuery';
          proxies.add({
            'name': nodeName,
            'server': address,
            'port': port,
            'network': 'ws',
            'udp': true,
            'alpn': const ['http/1.1'],
            'skip-cert-verify': false,
            if (nativeConcord && enableEch) 'ech': true,
            if (!nativeConcord && _resolveDialMode(profile.vless.dialMode, host: host, sni: sni) != null)
              'dial-mode': _resolveDialMode(profile.vless.dialMode, host: host, sni: sni),
            if (!nativeConcord && enableEch)
              'ech-opts': const {
                'enable': true,
                'query-server-name': 'cloudflare-ech.com',
              },
            'client-fingerprint': fingerprint ?? 'chrome',
            'ws-opts': {
              'path': wsPath,
              'headers': {'Host': host},
            },
            if (proto == 'trojan_ws') ...{
              'type': 'trojan',
              'password': uuid,
              'sni': sni,
            } else ...{
              'type': 'vless',
              'uuid': uuid,
              'tls': true,
              'servername': sni,
            },
          });
          index++;
        }
      }
    }
    return proxies;
  }

  static List<ConcordProxy> _warp(
    Profile profile,
    DeviceSettings device, {
    required bool nativeConcord,
  }) {
    final account = profile.warp.account;
    if (account == null) {
      throw StateError('No WARP account yet. Register it in Settings → WARP.');
    }
    final endpoints = profile.warp.endpoints;
    if (endpoints.isEmpty) {
      throw StateError('Add at least one WARP endpoint in settings.');
    }
    final ipv6 = device.concordIpv6 || profile.general.enableIpv6;
    final obfuscated = nativeConcord && device.warpVariant == 'obfuscated';
    final proxies = <ConcordProxy>[];
    var index = 1;
    for (final endpoint in endpoints) {
      final parsed = Uri.http(endpoint);
      final host = parsed.host;
      if (!ipv6 && host.contains(':')) continue;
      proxies.add({
        'name': 'CONCORD-WARP-$index',
        'type': 'wireguard',
        'server': host,
        'port': parsed.port,
        'ip': '172.16.0.2/32',
        if (ipv6 && account.ipv6.isNotEmpty) 'ipv6': account.ipv6,
        'private-key': account.privateKey,
        'public-key': account.publicKey,
        if (profile.warp.enableReservedBytes) 'reserved': account.reserved,
        'mtu': 1280,
        'udp': true,
        'remote-dns-resolve': true,
        'dns': [profile.warp.remoteDns],
        if (obfuscated)
          'amnezia-wg-option': {
            'jc': 4,
            'jmin': 40,
            'jmax': 70,
            's1': 0,
            's2': 0,
            'h1': 1,
            'h2': 2,
            'h3': 3,
            'h4': 4,
          },
      });
      index++;
    }
    if (proxies.isEmpty) {
      throw StateError(
        'All WARP endpoints are IPv6: enable IPv6 or add an IPv4 endpoint.',
      );
    }
    return proxies;
  }

  static List<ConcordProxy> _masque(Profile profile, DeviceSettings device) {
    final account = profile.masque.account;
    if (account == null) {
      throw StateError('No MASQUE account yet. Register it in Settings → MASQUE.');
    }
    final endpoints = profile.masque.endpoints;
    if (endpoints.isEmpty) {
      throw StateError('Add at least one MASQUE endpoint in settings.');
    }
    final ipv6 = device.concordIpv6 || profile.general.enableIpv6;
    final proxies = <ConcordProxy>[];
    var index = 1;
    for (final endpoint in endpoints) {
      final parsed = Uri.http(endpoint);
      final host = parsed.host;
      if (!ipv6 && host.contains(':')) continue;
      proxies.add({
        'name': 'CONCORD-MASQUE-$index',
        'type': 'masque',
        'server': host,
        'port': parsed.port,
        'private-key': account.privateKey,
        'public-key': account.publicKey,
        'ip': account.ipv4,
        if (ipv6 && account.ipv6.isNotEmpty) 'ipv6': account.ipv6,
        'sni': profile.masque.sni,
        'mtu': 1280,
        'udp': true,
        'remote-dns-resolve': true,
        'dns': [profile.masque.remoteDns],
      });
      index++;
    }
    if (proxies.isEmpty) {
      throw StateError(
        'All MASQUE endpoints are IPv6: enable IPv6 or add an IPv4 endpoint.',
      );
    }
    return proxies;
  }

  static List<ConcordProxy> _chains(
    List<ChainProxy> chains,
    String tag, {
    required bool nativeConcord,
    required bool ech,
  }) {
    final proxies = <ConcordProxy>[];
    for (var i = 0; i < chains.length; i++) {
      final p = parseChainProxy(
        chains[i],
        tag,
        i + 1,
        nativeConcord: nativeConcord,
        ech: ech,
      );
      if (p != null) proxies.add(p);
    }
    return proxies;
  }



  static String? _resolveDialMode(String setting, {required String host, required String sni}) {
    final mode = setting.trim();
    if (mode.isEmpty || mode.toLowerCase() == 'off') return null;
    if (mode.toLowerCase() == 'auto') {
      final h = host.trim().toLowerCase();
      final sn = sni.trim().toLowerCase();
      if (h.endsWith('.pages.dev') ||
          sn.endsWith('.pages.dev') ||
          h.endsWith('.workers.dev') ||
          sn.endsWith('.workers.dev')) {
        return 'mili.auto.cf';
      }
      return null;
    }
    return mode;
  }

  static bool _hasDialMode(ChainProxy chain) {
    try {
      final uri = ProxyUri.parse(chain.link);
      return (uri['dialMode'] ?? uri['dialmode'] ?? '').trim().isNotEmpty;
    } on FormatException {
      return false;
    }
  }

  /// Parses any supported share URI (including Concord-native combined
  /// protocols such as TUIC, AnyTLS, Hysteria2, VLESS+REALITY+XHTTP/HTTPUpgrade/
  /// H2/gRPC/WS, AmneziaWG, Snell, NaiveProxy, SSH, SS, VMess, Trojan, SOCKS5,
  /// and HTTP) into a Concord outbound map.
  static ConcordProxy? parseChainProxy(
    ChainProxy chain,
    String tag,
    int index, {
    bool nativeConcord = true,
    bool ech = false,
  }) {
    final raw = chain.link.trim();
    if (raw.isEmpty) return null;
    final name = 'CONCORD-$tag-$index';

    // Handle extended schemes that ProxyUri may not parse natively (tuic://,
    // anytls://, naive+https://, ssh://, snell://).
    final lower = raw.toLowerCase();
    if (lower.startsWith('tuic://')) {
      return _parseTuic(raw, name);
    }
    if (lower.startsWith('anytls://')) {
      return _parseAnyTls(raw, name);
    }
    if (lower.startsWith('naive+https://') ||
        lower.startsWith('naive+quic://') ||
        lower.startsWith('naive://')) {
      return _parseNaive(raw, name);
    }
    if (lower.startsWith('ssh://')) {
      return _parseSsh(raw, name);
    }
    if (lower.startsWith('snell://')) {
      return _parseSnell(raw, name);
    }

    final ProxyUri uri;
    try {
      uri = ProxyUri.parse(raw);
    } on FormatException {
      return null;
    }

    final sni = uri['sni'] ?? uri['host'] ?? uri.server;
    final security = (uri['security'] ?? '').toLowerCase();
    final type = (uri['type'] ?? '').toLowerCase();

    Map<String, Object?> transport() {
      if (type == 'ws') {
        return {
          'network': 'ws',
          'ws-opts': {
            'path': uri['path'] ?? '/',
            if ((uri['host'] ?? '').isNotEmpty)
              'headers': {'Host': uri['host']},
          },
        };
      }
      if (type == 'grpc') {
        return {
          'network': 'grpc',
          'grpc-opts': {'grpc-service-name': uri['serviceName'] ?? ''},
        };
      }
      if (type == 'h2' || type == 'http') {
        return {
          'network': 'h2',
          'h2-opts': {
            'path': uri['path'] ?? '/',
            if ((uri['host'] ?? '').isNotEmpty) 'host': [uri['host']],
          },
        };
      }
      if (type == 'httpupgrade') {
        return {
          'network': nativeConcord ? 'httpupgrade' : 'ws',
          if (nativeConcord)
            'httpupgrade-opts': {
              'path': uri['path'] ?? '/',
              if ((uri['host'] ?? '').isNotEmpty) 'host': uri['host'],
            }
          else
            'ws-opts': {
              'path': uri['path'] ?? '/',
              if ((uri['host'] ?? '').isNotEmpty)
                'headers': {'Host': uri['host']},
            },
        };
      }
      if (type == 'xhttp' || type == 'splithttp') {
        if (nativeConcord) {
          return {
            'network': 'xhttp',
            'xhttp-opts': {
              'path': uri['path'] ?? '/',
              if ((uri['host'] ?? '').isNotEmpty) 'host': uri['host'],
              'mode': uri['mode'] ?? 'auto',
            },
          };
        }
        return {
          'network': 'ws',
          'ws-opts': {
            'path': uri['path'] ?? '/',
            if ((uri['host'] ?? '').isNotEmpty)
              'headers': {'Host': uri['host']},
          },
        };
      }
      return {'network': 'tcp'};
    }

    switch (uri.protocol) {
      case 'vless':
        return {
          'name': name,
          'type': 'vless',
          'server': uri.server,
          'port': uri.port,
          'uuid': uri['uuid'] ?? '',
          if ((uri['flow'] ?? '').isNotEmpty) 'flow': uri['flow'],
          'udp': true,
          'tls': security == 'tls' || security == 'reality',
          'servername': sni,
          if (security == 'tls' && type == 'ws')
            'alpn': const ['http/1.1'],
          'skip-cert-verify': uri['allowInsecure'] == '1',
          if (nativeConcord && ech && security == 'tls') 'ech': true,
          if (security == 'reality') ...{
            'reality-opts': {
              'public-key': uri['pbk'] ?? '',
              if ((uri['sid'] ?? '').isNotEmpty) 'short-id': uri['sid'],
            },
            'client-fingerprint': uri['fp'] ?? 'chrome',
          } else if ((uri['fp'] ?? '').isNotEmpty)
            'client-fingerprint': uri['fp'],
          ...transport(),
        };
      case 'vmess':
        return {
          'name': name,
          'type': 'vmess',
          'server': uri.server,
          'port': uri.port,
          'uuid': uri['uuid'] ?? '',
          'alterId': int.tryParse(uri['aid'] ?? '') ?? 0,
          'cipher': 'auto',
          'udp': true,
          'tls': security == 'tls',
          'servername': sni,
          'skip-cert-verify': uri['allowInsecure'] == '1',
          ...transport(),
        };
      case 'trojan':
        return {
          'name': name,
          'type': 'trojan',
          'server': uri.server,
          'port': uri.port,
          'password': uri['password'] ?? '',
          'udp': true,
          'sni': sni,
          'skip-cert-verify': uri['allowInsecure'] == '1',
          if (nativeConcord && ech) 'ech': true,
          ...transport(),
        };
      case 'shadowsocks':
        final ssProxy = <String, Object?>{
          'name': name,
          'type': 'ss',
          'server': uri.server,
          'port': uri.port,
          'cipher': uri['method'] ?? '',
          'password': uri['password'] ?? '',
          'udp': true,
        };
        final rawPlugin = (uri['plugin'] ?? '').trim();
        if (rawPlugin.isNotEmpty) {
          final parts = rawPlugin.split(';');
          final pluginName = parts.first.trim();
          final normalized = pluginName == 'obfs-local' || pluginName == 'simple-obfs'
              ? 'obfs'
              : pluginName;
          ssProxy['plugin'] = normalized;
          final opts = <String, Object?>{};
          for (final kv in parts.skip(1)) {
            final eq = kv.indexOf('=');
            if (eq < 0) {
              final flag = kv.trim();
              if (flag.isNotEmpty) opts[flag] = true;
            } else {
              final k = kv.substring(0, eq).trim();
              final v = kv.substring(eq + 1).trim();
              if (k == 'obfs') {
                opts['mode'] = v;
              } else if (k == 'obfs-host') {
                opts['host'] = v;
              } else if (k.isNotEmpty) {
                opts[k] = v;
              }
            }
          }
          if (opts.isNotEmpty) ssProxy['plugin-opts'] = opts;
        }
        return ssProxy;
      case 'mili':
        return {
          'name': name,
          'type': 'socks5',
          'server': '127.0.0.1',
          'port': 1828,
          'udp': true,
        };
      case 'socks':
        return {
          'name': name,
          'type': 'socks5',
          'server': uri.server,
          'port': uri.port,
          if ((uri['user'] ?? '').isNotEmpty) 'username': uri['user'],
          if ((uri['pass'] ?? '').isNotEmpty) 'password': uri['pass'],
          'udp': true,
        };
      case 'http':
        return {
          'name': name,
          'type': 'http',
          'server': uri.server,
          'port': uri.port,
          if ((uri['user'] ?? '').isNotEmpty) 'username': uri['user'],
          if ((uri['pass'] ?? '').isNotEmpty) 'password': uri['pass'],
          'tls': security == 'tls',
        };
      case 'hysteria2':
        return {
          'name': name,
          'type': 'hysteria2',
          'server': uri.server,
          'port': uri.port,
          'password': uri['auth'] ?? '',
          'sni': sni,
          'skip-cert-verify': uri['insecure'] == '1',
          if ((uri['obfs'] ?? '').isNotEmpty) 'obfs': uri['obfs'],
          if ((uri['obfs-password'] ?? '').isNotEmpty)
            'obfs-password': uri['obfs-password'],
        };
      case 'wireguard':
        final rawAddrs = (uri['address'] ?? '')
            .split(',')
            .map((a) => a.trim())
            .where((a) => a.isNotEmpty)
            .toList();
        String? wgIpv4;
        String? wgIpv6;
        for (final addr in rawAddrs) {
          if (addr.contains(':')) {
            wgIpv6 ??= addr;
          } else {
            wgIpv4 ??= addr;
          }
        }
        final jc = int.tryParse(uri['jc'] ?? '');
        final jmin = int.tryParse(uri['jmin'] ?? '');
        final jmax = int.tryParse(uri['jmax'] ?? '');
        return {
          'name': name,
          'type': 'wireguard',
          'server': uri.server,
          'port': uri.port,
          'private-key': uri['privateKey'] ?? uri['private-key'] ?? '',
          'public-key': uri['publickey'] ?? uri['publicKey'] ?? uri['public-key'] ?? '',
          if (wgIpv4 != null) 'ip': wgIpv4,
          if (wgIpv6 != null) 'ipv6': wgIpv6,
          if (int.tryParse(uri['mtu'] ?? '') != null)
            'mtu': int.parse(uri['mtu']!),
          'remote-dns-resolve': true,
          'udp': true,
          if (nativeConcord && jc != null && jmin != null && jmax != null)
            'amnezia-wg-option': {
              'jc': jc,
              'jmin': jmin,
              'jmax': jmax,
              's1': int.tryParse(uri['s1'] ?? '') ?? 0,
              's2': int.tryParse(uri['s2'] ?? '') ?? 0,
              'h1': int.tryParse(uri['h1'] ?? '') ?? 1,
              'h2': int.tryParse(uri['h2'] ?? '') ?? 2,
              'h3': int.tryParse(uri['h3'] ?? '') ?? 3,
              'h4': int.tryParse(uri['h4'] ?? '') ?? 4,
            },
        };
      default:
        return null;
    }
  }

  static ConcordProxy? _parseTuic(String raw, String name) {
    final parsed = Uri.tryParse(raw);
    if (parsed == null || parsed.host.isEmpty) return null;
    final parts = Uri.decodeComponent(parsed.userInfo).split(':');
    final uuid = parts.isNotEmpty ? parts[0] : '';
    final password = parts.length > 1 ? parts.sublist(1).join(':') : '';
    final q = parsed.queryParameters;
    return {
      'name': name,
      'type': 'tuic',
      'server': parsed.host,
      'port': parsed.hasPort ? parsed.port : 443,
      'uuid': uuid,
      if (password.isNotEmpty) 'password': password,
      'congestion-controller': q['congestion_control'] ?? 'bbr',
      'udp-relay-mode': q['udp_relay_mode'] ?? 'native',
      'sni': q['sni'] ?? parsed.host,
      'skip-cert-verify': q['allow_insecure'] == '1' || q['insecure'] == '1',
      if ((q['alpn'] ?? '').isNotEmpty) 'alpn': q['alpn']!.split(','),
    };
  }

  static ConcordProxy? _parseAnyTls(String raw, String name) {
    final parsed = Uri.tryParse(raw);
    if (parsed == null || parsed.host.isEmpty) return null;
    final q = parsed.queryParameters;
    return {
      'name': name,
      'type': 'anytls',
      'server': parsed.host,
      'port': parsed.hasPort ? parsed.port : 443,
      'password': Uri.decodeComponent(parsed.userInfo),
      'sni': q['sni'] ?? parsed.host,
      'skip-cert-verify': q['insecure'] == '1' || q['allowInsecure'] == '1',
      if ((q['fp'] ?? '').isNotEmpty) 'client-fingerprint': q['fp'],
      if ((q['alpn'] ?? '').isNotEmpty) 'alpn': q['alpn']!.split(','),
      'udp': true,
    };
  }

  static ConcordProxy? _parseNaive(String raw, String name) {
    final normalized = raw
        .replaceFirst(RegExp(r'^naive\+https://', caseSensitive: false), 'https://')
        .replaceFirst(RegExp(r'^naive\+quic://', caseSensitive: false), 'https://')
        .replaceFirst(RegExp(r'^naive://', caseSensitive: false), 'https://');
    final parsed = Uri.tryParse(normalized);
    if (parsed == null || parsed.host.isEmpty) return null;
    final parts = Uri.decodeComponent(parsed.userInfo).split(':');
    final q = parsed.queryParameters;
    return {
      'name': name,
      'type': 'naive',
      'server': parsed.host,
      'port': parsed.hasPort ? parsed.port : 443,
      if (parts.isNotEmpty && parts[0].isNotEmpty) 'username': parts[0],
      if (parts.length > 1) 'password': parts.sublist(1).join(':'),
      'sni': q['sni'] ?? parsed.host,
      'udp': true,
    };
  }

  static ConcordProxy? _parseSsh(String raw, String name) {
    final parsed = Uri.tryParse(raw);
    if (parsed == null || parsed.host.isEmpty) return null;
    final parts = Uri.decodeComponent(parsed.userInfo).split(':');
    return {
      'name': name,
      'type': 'ssh',
      'server': parsed.host,
      'port': parsed.hasPort ? parsed.port : 22,
      if (parts.isNotEmpty && parts[0].isNotEmpty) 'username': parts[0],
      if (parts.length > 1) 'password': parts.sublist(1).join(':'),
    };
  }

  static ConcordProxy? _parseSnell(String raw, String name) {
    final parsed = Uri.tryParse(raw);
    if (parsed == null || parsed.host.isEmpty) return null;
    final q = parsed.queryParameters;
    return {
      'name': name,
      'type': 'snell',
      'server': parsed.host,
      'port': parsed.hasPort ? parsed.port : 443,
      'psk': Uri.decodeComponent(parsed.userInfo),
      'version': int.tryParse(q['version'] ?? '') ?? 4,
      if ((q['obfs'] ?? '').isNotEmpty)
        'obfs-opts': {
          'mode': q['obfs'],
          if ((q['obfs-host'] ?? '').isNotEmpty) 'host': q['obfs-host'],
        },
    };
  }

  String toYaml() {
    final buffer = StringBuffer();
    for (final proxy in [...entries, ...exits]) {
      buffer.write(_renderProxy(proxy));
    }
    return buffer.toString();
  }

  static String renderProxyMap(ConcordProxy proxy) => _renderProxy(proxy);

  static String _renderProxy(ConcordProxy proxy) {
    final buffer = StringBuffer('  - name: ${_value(proxy['name'])}\n');
    for (final entry in proxy.entries) {
      if (entry.key == 'name') continue;
      _writeField(buffer, entry.key, entry.value, 4);
    }
    return buffer.toString();
  }

  static void _writeField(
    StringBuffer buffer,
    String key,
    Object? value,
    int indent,
  ) {
    final pad = ' ' * indent;
    if (value is Map) {
      buffer.write('$pad$key:\n');
      for (final entry in value.entries) {
        _writeField(buffer, '${entry.key}', entry.value, indent + 2);
      }
      return;
    }
    if (value is List) {
      if (value.isEmpty) return;
      if (value.every((item) => item is! Map)) {
        buffer.write('$pad$key: [${value.map(_value).join(', ')}]\n');
        return;
      }
      buffer.write('$pad$key:\n');
      for (final item in value) {
        buffer.write('$pad  - ${_value(item)}\n');
      }
      return;
    }
    if (value == null) return;
    buffer.write('$pad$key: ${_value(value)}\n');
  }

  static String _value(Object? value) => switch (value) {
    null => 'null',
    final bool v => '$v',
    final int v => '$v',
    final double v => '$v',
    final String v => jsonEncode(v),
    _ => jsonEncode('$value'),
  };

  static String? _fingerprint(String value) => switch (value) {
    'chrome' || 'firefox' || 'safari' || 'ios' || 'android' ||
    'edge' || 'random' || 'randomized' => value,
    _ => null,
  };


  static String _wsPath(Random random) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final length = 16 + random.nextInt(17);
    return '/${List.generate(length, (_) => chars[random.nextInt(chars.length)]).join()}';
  }
}

/// Generates a complete Concord (Rust core) YAML profile, inheriting Xray's DNS,
/// routing presets (Iran/China/Russia bypass, ad-block, custom rules), and
/// Clean IPs when [inheritXray] is enabled.
class ConcordConfigBuilder {
  static const groupName = MihomoRoutes.globalGroup;
  static const defaultTestUrl = 'https://www.gstatic.com/generate_204';
  static const globalListenerPort = 7898;

  static String build(
    List<MihomoSubscription> subscriptions, {
    MihomoRoutes? routes,
    Profile? xrayProfile,
    ConcordConnection? connection,
    bool desktopTun = false,
    bool desktopController = false,
    bool nativeConcord = true,
    int mixedPort = globalListenerPort,
    String mode = 'rule',
    String logLevel = 'warning',
    String tunStack = 'mixed',
    String congestionControl = 'bbr',
    bool smartGroup = true,
    bool ipv6 = true,
    bool unifiedDelay = true,
    bool tcpConcurrent = false,
    bool allowLan = false,
    bool inheritXray = true,
    String testUrlOverride = '',
    int healthInterval = 1800,
    int healthTimeout = 5000,
    int providerInterval = 86400,
    Map<String, List<ParsedSubNode>> cachedSubNodes = const {},
  }) {
    final healthUrl = testUrlOverride.trim().isEmpty
        ? defaultTestUrl
        : testUrlOverride.trim();
    final plan = routes ?? MihomoRoutes.defaults;
    final providers = StringBuffer();
    final uses = StringBuffer();

    final inlinedNodes = <ParsedSubNode>[];
    final usedNames = <String>{...?connection?.activeNames};
    for (var i = 0; i < subscriptions.length; i++) {
      final sub = subscriptions[i];
      final cached = cachedSubNodes[sub.url];
      if (cached != null && cached.isNotEmpty) {
        for (final node in cached) {
          if (usedNames.add(node.name)) {
            inlinedNodes.add(node);
          }
        }
        continue;
      }
      final provider = 'concord_$i';
      uses.writeln('      - $provider');
      providers
        ..writeln('  $provider:')
        ..writeln('    type: http')
        ..writeln('    url: ${_yaml(sub.url)}')
        ..writeln('    path: ./providers/$provider.yaml')
        ..writeln('    interval: $providerInterval')
        ..writeln('    health-check:')
        ..writeln('      enable: true')
        ..writeln('      url: ${_yaml(healthUrl)}')
        ..writeln('      interval: $healthInterval')
        ..writeln('      timeout: $healthTimeout');
    }

    final useList = uses.isEmpty ? '' : uses.toString().trimRight();
    final providersSection = providers.isEmpty
        ? ''
        : 'proxy-providers:\n$providers';
    final ownNames = <String>[
      ...?connection?.activeNames,
      for (final node in inlinedNodes) node.name,
    ];
    final hasNodes = ownNames.isNotEmpty || useList.isNotEmpty;
    final ownYaml = '${connection?.toYaml() ?? ''}${SubscriptionParser.renderYaml(inlinedNodes)}';
    final proxiesSection = ownYaml.trim().isEmpty ? '' : 'proxies:\n$ownYaml';

    // Inherit safe Xray DNS servers, strictly excluding blocked workers.dev /
    // pages.dev DoH URLs that cause a bootstrap DNS deadlock in TUN mode.
    bool isUnsafeWorkerDns(String s) {
      final lower = s.toLowerCase();
      return lower.contains('.workers.dev') || lower.contains('.pages.dev');
    }
    bool isPlainIp(String s) =>
        RegExp(r'^\d{1,3}(\.\d{1,3}){3}(:\d+)?$').hasMatch(s);

    final nameservers = <String>[];
    final defaultNs = <String>[];
    if (inheritXray && xrayProfile != null) {
      final localDns = xrayProfile.general.localDns.trim();
      if (localDns.isNotEmpty &&
          localDns != 'localhost' &&
          isPlainIp(localDns)) {
        defaultNs.add(localDns);
      }
      final antiSanction = xrayProfile.general.antiSanctionDns.trim();
      if (antiSanction.isNotEmpty && !isUnsafeWorkerDns(antiSanction)) {
        nameservers.add(antiSanction);
      }
      for (final srv in xrayProfile.serverless.dnsSettings.servers) {
        for (final addr in srv.addresses) {
          final clean = addr.trim();
          if (clean.isNotEmpty &&
              !isUnsafeWorkerDns(clean) &&
              !nameservers.contains(clean)) {
            nameservers.add(clean);
          }
        }
      }
    }
    for (final fallbackDefault in const ['1.1.1.1', '8.8.8.8', '178.22.122.100', '10.202.10.202']) {
      if (!defaultNs.contains(fallbackDefault)) defaultNs.add(fallbackDefault);
    }
    for (final fallbackNs in const [
      '1.1.1.1',
      '8.8.8.8',
      'https://1.1.1.1/dns-query',
      'https://8.8.8.8/dns-query',
    ]) {
      if (!nameservers.contains(fallbackNs)) nameservers.add(fallbackNs);
    }

    // Reliable Iran/Global TUN DNS: plain IPv4 bootstrap + proxy-server-nameserver
    // so Worker/Proxy domains resolve immediately without blocked DoH deadlocks.
    final dnsBuf = StringBuffer()
      ..writeln('dns:')
      ..writeln('  enable: true')
      ..writeln('  ipv6: ${desktopTun ? ipv6 : false}')
      ..writeln('  respect-rules: false')
      ..writeln('  enhanced-mode: fake-ip')
      ..writeln('  fake-ip-range: 198.18.0.1/16')
      ..writeln('  fake-ip-filter:')
      ..writeln('    - "*.lan"')
      ..writeln('    - "*.local"')
      ..writeln('    - "time.*.com"')
      ..writeln('    - "ntp.*.com"')
      ..writeln('    - localhost.ptlogin2.qq.com');
    dnsBuf.writeln('  default-nameserver:');
    for (final ns in defaultNs.take(4)) {
      dnsBuf.writeln('    - ${_yaml(ns)}');
    }
    dnsBuf.writeln('  proxy-server-nameserver:');
    for (final ns in defaultNs.take(4)) {
      dnsBuf.writeln('    - ${_yaml(ns)}');
    }
    dnsBuf.writeln('  nameserver:');
    for (final ns in nameservers.take(6)) {
      dnsBuf.writeln('    - ${_yaml(ns)}');
    }

    final tunBuf = StringBuffer();
    if (desktopTun) {
      tunBuf
        ..writeln('# Whole-system TUN capture for Concord.')
        ..writeln('tun:')
        ..writeln('  enable: true')
        ..writeln('  stack: $tunStack')
        ..writeln('  device: MiliConcord')
        ..writeln('  mtu: 1500')
        ..writeln('  auto-route: true')
        ..writeln('  auto-detect-interface: true')
        ..writeln('  strict-route: true');
      if (nativeConcord) {
        tunBuf.writeln('  congestion-control: $congestionControl');
      }
      tunBuf
        ..writeln('  dns-hijack:')
        ..writeln('    - any:53')
        ..writeln('    - tcp://any:53');
    }

    final controller = desktopController || desktopTun
        ? 'external-controller: 127.0.0.1:${MihomoConfigBuilder.controllerPort}\n'
              'secret: ${_yaml(MihomoConfigBuilder.controllerSecret)}\n'
        : '';

    final autoGroupType = (nativeConcord && smartGroup) ? 'smart' : 'url-test';
    final groups = StringBuffer();
    final listeners = StringBuffer();
    final globalLocked = plan.group('global').locked;

    final hasProcessExit = connection != null && connection.exitType != null;
    final hasActiveConnection =
        connection != null && !connection.isEmpty && !hasProcessExit;
    final activeConnGroup = '$groupName-ACTIVE';
    // Primary global selector group: prioritize the user's selected Worker/Node
    // ahead of subscription pools so switching Worker/Node always syncs cleanly.
    groups
      ..writeln('  - name: $groupName')
      ..writeln('    type: select');
    if (!globalLocked || ownNames.isNotEmpty || hasNodes) {
      groups.writeln('    proxies:');
      if (hasProcessExit) {
        for (final name in connection.activeNames) {
          groups.writeln('      - ${_yaml(name)}');
        }
      } else if (hasActiveConnection) {
        if (connection.activeNames.length == 1 || connection.preferFirstActive) {
          groups.writeln('      - ${_yaml(connection.activeNames.first)}');
        } else {
          groups.writeln('      - ${_yaml(activeConnGroup)}');
        }
      }
      if (hasNodes) {
        groups.writeln('      - ${_yaml('$groupName-SMART')}');
      }
      for (final name in ownNames) {
        if (hasProcessExit && connection.activeNames.contains(name)) continue;
        if (hasActiveConnection &&
            (connection.activeNames.length == 1 || connection.preferFirstActive) &&
            name == connection.activeNames.first) {
          continue;
        }
        groups.writeln('      - ${_yaml(name)}');
      }
      if (!globalLocked || !hasNodes) {
        groups.writeln('      - DIRECT');
      }
    }
    if (useList.isNotEmpty) {
      groups
        ..writeln('    use:')
        ..writeln(useList);
    }

    // Dedicated auto-best group for the active Worker / Node / WARP / MASQUE
    // connection so it stays synced even when Concord subscriptions exist.
    if (hasActiveConnection && connection.activeNames.length > 1 && !connection.preferFirstActive) {
      groups
        ..writeln('  - name: $activeConnGroup')
        ..writeln('    type: $autoGroupType')
        ..writeln('    url: ${_yaml(healthUrl)}')
        ..writeln('    interval: $healthInterval');
      if (autoGroupType == 'url-test') {
        groups
          ..writeln('    lazy: true')
          ..writeln('    tolerance: 50');
      }
      groups.writeln('    proxies:');
      for (final name in connection.activeNames) {
        groups.writeln('      - ${_yaml(name)}');
      }
    }

    // Smart / auto-best companion group across all nodes & providers.
    if (hasNodes) {
      groups
        ..writeln('  - name: $groupName-SMART')
        ..writeln('    type: $autoGroupType')
        ..writeln('    url: ${_yaml(healthUrl)}')
        ..writeln('    interval: $healthInterval');
      if (autoGroupType == 'url-test') {
        groups
          ..writeln('    lazy: true')
          ..writeln('    tolerance: 50');
      }
      if (ownNames.isNotEmpty) {
        groups.writeln('    proxies:');
        for (final name in ownNames) {
          groups.writeln('      - ${_yaml(name)}');
        }
      }
      if (useList.isNotEmpty) {
        groups
          ..writeln('    use:')
          ..writeln(useList);
      }
    }

    if (connection != null && connection.isChained) {
      groups
        ..writeln('  - name: ${ConcordConnection.entryGroup}')
        ..writeln('    type: url-test')
        ..writeln('    lazy: true')
        ..writeln('    url: ${_yaml(healthUrl)}')
        ..writeln('    interval: $healthInterval')
        ..writeln('    tolerance: 50')
        ..writeln('    proxies:');
      for (final name in connection.entryNames) {
        groups.writeln('      - ${_yaml(name)}');
      }
    }

    // When Psiphon or Tor is selected as exit on Concord, expose the upstream
    // mixed listener on 127.0.0.1:10828 routed through MILI-CONCORD-ENTRY
    // (WARP / MASQUE / Worker / Node) so the exit process dials through the entry.
    if (connection != null && connection.exitType != null) {
      listeners
        ..writeln('  - name: mili-exit-upstream')
        ..writeln('    type: mixed')
        ..writeln('    listen: 127.0.0.1')
        ..writeln('    port: ${XrayConfigBuilder.exitUpstreamPort}')
        ..writeln('    proxy: ${ConcordConnection.entryGroup}');
    }

    final rules = StringBuffer();
    final blockQuic = xrayProfile == null || xrayProfile.routing.block.isOn('quic');
    if (blockQuic) {
      rules.writeln('  - AND,((NETWORK,UDP),(DST-PORT,443)),REJECT');
    }
    // Inherit Xray routing rules (bypass Iran/China/Russia, block ads/malware,
    // custom bypass & block domains/IPs) before catch-all.
    if (inheritXray && xrayProfile != null) {
      final routing = xrayProfile.routing;
      if (routing.block.isOn('ads')) {
        rules.writeln('  - GEOSITE,category-ads-all,REJECT');
      }
      if (routing.block.isOn('malware')) {
        rules.writeln('  - GEOSITE,malware,REJECT');
      }
      if (routing.block.isOn('phishing')) {
        rules.writeln('  - GEOSITE,phishing,REJECT');
      }

      for (final d in routing.block.domains) {
        final clean = d.trim();
        if (clean.isNotEmpty) rules.writeln('  - DOMAIN-SUFFIX,$clean,REJECT');
      }
      for (final ip in routing.block.ips) {
        final clean = ip.trim();
        if (clean.isNotEmpty) {
          rules.writeln(
            clean.contains('/')
                ? '  - IP-CIDR,$clean,REJECT,no-resolve'
                : '  - IP-CIDR,$clean/32,REJECT,no-resolve',
          );
        }
      }
      if (routing.bypass.isOn('iran')) {
        rules
          ..writeln('  - DOMAIN-SUFFIX,ir,DIRECT')
          ..writeln('  - GEOIP,IR,DIRECT');
      }
      if (routing.bypass.isOn('china')) {
        rules
          ..writeln('  - DOMAIN-SUFFIX,cn,DIRECT')
          ..writeln('  - GEOIP,CN,DIRECT');
      }
      if (routing.bypass.isOn('russia')) {
        rules
          ..writeln('  - DOMAIN-SUFFIX,ru,DIRECT')
          ..writeln('  - GEOIP,RU,DIRECT');
      }
      for (final d in routing.bypass.domains) {
        final clean = d.trim();
        if (clean.isNotEmpty) rules.writeln('  - DOMAIN-SUFFIX,$clean,DIRECT');
      }
      for (final ip in routing.bypass.ips) {
        final clean = ip.trim();
        if (clean.isNotEmpty) {
          rules.writeln(
            clean.contains('/')
                ? '  - IP-CIDR,$clean,DIRECT,no-resolve'
                : '  - IP-CIDR,$clean/32,DIRECT,no-resolve',
          );
        }
      }
    }

    // Concurrent multi-node category groups (built-in + custom multi-node categories).
    final portMap = MihomoConfigBuilder.listenerPortsFor(plan);
    for (final route in plan.groups) {
      if (route.isGlobal || !route.enabled) continue;
      if (route.mode == MihomoRouteMode.direct || route.mode == MihomoRouteMode.reject) {
        final action = route.mode == MihomoRouteMode.direct ? 'DIRECT' : 'REJECT';
        for (final domain in plan.domainsOf(route)) {
          rules.writeln('  - DOMAIN-SUFFIX,$domain,$action');
        }
        for (final cidr in plan.ipCidrsOf(route)) {
          rules.writeln('  - IP-CIDR,$cidr,$action,no-resolve');
        }
        continue;
      }
      if (!hasNodes) continue;
      final label = route.groupName;
      final autoLabel = MihomoConfigBuilder.autoName(route.safeKey);
      final failoverLabel = MihomoConfigBuilder.failoverName(route.safeKey);

      groups
        ..writeln('  - name: $autoLabel')
        ..writeln('    type: $autoGroupType')
        ..writeln('    url: ${_yaml(healthUrl)}')
        ..writeln('    interval: $healthInterval');
      if (autoGroupType == 'url-test') {
        groups
          ..writeln('    lazy: true')
          ..writeln('    tolerance: 50');
      }
      if (ownNames.isNotEmpty) {
        groups.writeln('    proxies:');
        for (final name in ownNames) {
          groups.writeln('      - ${_yaml(name)}');
        }
      }
      if (useList.isNotEmpty) {
        groups
          ..writeln('    use:')
          ..writeln(useList);
      }

      // Zero-reload multi-egress architecture: EVERY category has Auto (smart/url-test),
      // Failover (fallback, interval 60s, max-failed-times 2), and a top-level
      // Select group (`label`) so switching nodes/strategies is 100% live (zero reload).
      groups
        ..writeln('  - name: $failoverLabel')
        ..writeln('    type: fallback')
        ..writeln('    lazy: true')
        ..writeln('    url: ${_yaml(healthUrl)}')
        ..writeln('    interval: 600')
        ..writeln('    max-failed-times: 3');
      if (ownNames.isNotEmpty) {
        groups.writeln('    proxies:');
        for (final name in ownNames) {
          groups.writeln('      - ${_yaml(name)}');
        }
      }
      if (useList.isNotEmpty) {
        groups
          ..writeln('    use:')
          ..writeln(useList);
      }

      groups
        ..writeln('  - name: $label')
        ..writeln('    type: select')
        ..writeln('    proxies:')
        ..writeln('      - ${_yaml(autoLabel)}')
        ..writeln('      - ${_yaml(failoverLabel)}');
      for (final name in ownNames) {
        groups.writeln('      - ${_yaml(name)}');
      }
      if (useList.isNotEmpty) {
        groups
          ..writeln('    use:')
          ..writeln(useList);
      }
      final ruleTarget = label;

      final port = portMap[route.id];
      if (port != null) {
        listeners
          ..writeln('  - name: mili-${route.safeKey.toLowerCase()}')
          ..writeln('    type: mixed')
          ..writeln('    listen: 127.0.0.1')
          ..writeln('    port: $port')
          ..writeln('    proxy: $ruleTarget');
      }
      for (final domain in plan.domainsOf(route)) {
        rules.writeln('  - DOMAIN-SUFFIX,$domain,$ruleTarget');
      }
      for (final cidr in plan.ipCidrsOf(route)) {
        rules.writeln('  - IP-CIDR,$cidr,$ruleTarget,no-resolve');
      }
    }

    rules.writeln('  - MATCH,$groupName');
    final listenersSection = listeners.isEmpty
        ? ''
        : 'listeners:\n$listeners';

    return '''
# Generated by MiliConfig for the Concord (Rust) engine.
mixed-port: $mixedPort
allow-lan: $allowLan
mode: $mode
log-level: $logLevel
ipv6: $ipv6
unified-delay: $unifiedDelay
tcp-concurrent: $tcpConcurrent
geodata-mode: true
geo-auto-update: false
profile:
  store-selected: true
$dnsBuf$proxiesSection
$providersSection
$listenersSection
proxy-groups:
$groups
rules:
$rules$tunBuf$controller''';
  }

  static String _yaml(String value) => jsonEncode(value);
}
