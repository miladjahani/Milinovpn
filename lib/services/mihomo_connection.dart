import 'dart:convert';
import 'dart:math';

import '../models/settings.dart';
import 'proxy_uri.dart';
import 'xray_config.dart';

/// One proxy in the generated mihomo config, as an ordered field map. The
/// builder writes it as YAML, so a proxy has the same fields mihomo's own
/// documentation lists.
typedef MihomoProxy = Map<String, Object?>;

/// The app's own connection, written as Mihomo proxies: the same worker, WARP
/// account or node the Xray engine uses.
///
/// Mihomo then runs the connection the user picked, instead of only the
/// subscription's nodes. A chain proxy is dialed through the connection with
/// mihomo's `dialer-proxy`, which is the same entry → exit design the Xray
/// config uses.
class MihomoConnection {
  /// The group a chain proxy dials through. It holds the connection's own
  /// proxies and moves to a living one by itself.
  static const entryGroup = 'MILI-ENTRY';

  /// The connection's own outbounds. With a chain exit, these are the entry.
  final List<MihomoProxy> entries;

  /// The chain proxy that carries the traffic, dialed through [entryGroup].
  final List<MihomoProxy> exits;

  /// What the connection is, for the UI and the release notes.
  final String label;

  /// Settings Mihomo cannot carry, so the user is not left guessing.
  final List<String> notes;

  /// Optional external exit process (`psiphon` or `tor`) chained over [entryGroup].
  final ExitNode? exitType;

  /// True when the user explicitly chose a specific node (e.g. Node mode with
  /// [overrideNode]) so `MILI-GLOBAL` binds directly to `activeNames.first`.
  final bool preferFirstActive;

  const MihomoConnection({
    required this.entries,
    this.exits = const [],
    required this.label,
    this.notes = const [],
    this.exitType,
    this.preferFirstActive = false,
  });

  bool get isEmpty => entries.isEmpty;

  /// The proxies the global group offers: the exit when there is one.
  List<MihomoProxy> get active => exits.isNotEmpty ? exits : entries;

  List<String> get entryNames => [for (final proxy in entries) '${proxy['name']}'];

  List<String> get activeNames => [for (final proxy in active) '${proxy['name']}'];

  /// True when a chain proxy carries the traffic.
  bool get isChained => exits.isNotEmpty;

  /// The connection the user picked, as mihomo proxies. Throws [StateError]
  /// with a message the UI shows when Mihomo cannot run that connection type.
  static MihomoConnection of(
    Profile profile,
    DeviceSettings device, {
    ActiveWorker? worker,
    List<ActiveWorker> extraWorkers = const [],
    String? uuid,
    ChainProxy? overrideNode,
    Random? random,
  }) {
    final rnd = random ?? Random();
    final mode =
        ConnectionMode.values.asNameMap()[device.connectionType] ??
        ConnectionMode.worker;

    final List<MihomoProxy> entries;
    switch (mode) {
      case ConnectionMode.worker:
        entries = _worker(profile, device, worker, uuid, rnd, extraWorkers: extraWorkers);
      case ConnectionMode.warp:
        entries = _warp(profile, device);
      case ConnectionMode.node:
        final primaryNode = overrideNode ??
            XrayConfigBuilder.chainFor(ConnectionMode.node, device, profile.chains);
        final orderedChains = <ChainProxy>[
          if (primaryNode != null) primaryNode,
          for (final c in profile.chains)
            if (primaryNode == null || c.id != primaryNode.id) c,
        ];
        final chains = _chains(orderedChains, 'NODE');
        if (chains.isEmpty) {
          throw StateError(
            'Add a node in Nodes → Chain proxies first, or pick another '
            'connection type for Mihomo.',
          );
        }
        entries = chains;
      case ConnectionMode.masque:
        throw StateError(
          'Mihomo has no MASQUE support. Choose the Xray engine for MASQUE, '
          'or use WARP.',
        );
      case ConnectionMode.serverless:
        throw StateError(
          'Mihomo has no Serverless obfuscation (TLS fragment, domain '
          'fronting). Choose the Xray engine for Serverless.',
        );
      case ConnectionMode.psiphon:
      case ConnectionMode.tor:
        throw StateError(
          'The ${mode.label} exit process only runs with the Xray engine. Use '
          'Xray, or pick a node or subscription for Mihomo.',
        );
    }

    // A chain proxy, Psiphon, or Tor chosen as the exit runs through the connection.
    final primaryNode = mode == ConnectionMode.node
        ? (overrideNode ??
            XrayConfigBuilder.chainFor(ConnectionMode.node, device, profile.chains))
        : null;
    final exit = XrayConfigBuilder.exitFor(
      mode,
      device,
      profile.chains,
      primaryNode: primaryNode,
    );
    final exits = <MihomoProxy>[];
    ExitNode? processExit;
    final chainNotes = <String>[];
    if (exit == ExitNode.chain) {
      final chain = XrayConfigBuilder.exitChainFor(
        mode,
        device,
        profile.chains,
        primaryNode: primaryNode,
      );
      if (chain != null) {
        final proxy = _chainProxy(chain, 'CHAIN', 1);
        if (proxy != null) {
          final isWg = proxy['type'] == 'wireguard';
          if (isWg && mode == ConnectionMode.warp && entries.isNotEmpty) {
            // Point WireGuard dialer-proxy directly to a concrete UDP-capable WARP proxy
            // (avoids Mihomo's url-test group UDP packet-conn limitation).
            proxy['dialer-proxy'] = entries.first['name'];
          } else if (isWg && mode == ConnectionMode.worker) {
            // Cloudflare Workers/Pages are TCP-only and cannot carry raw WireGuard UDP:51820.
            // If a WARP account is registered, route Proton/WireGuard over WARP UDP automatically;
            // otherwise connect directly so the tunnel does not hang.
            if (profile.warp.account != null && profile.warp.endpoints.isNotEmpty) {
              final warpEntries = _warp(profile, device);
              if (warpEntries.isNotEmpty) {
                entries.addAll(warpEntries);
                proxy['dialer-proxy'] = warpEntries.first['name'];
                chainNotes.add(
                  'Proton/WireGuard uses UDP: routed automatically via WARP instead of TCP-only Worker.',
                );
              }
            } else {
              chainNotes.add(
                'Cloudflare Workers are TCP-only and cannot tunnel WireGuard UDP; Proton connects directly.',
              );
            }
          } else {
            proxy['dialer-proxy'] = entryGroup;
          }
          exits.add(proxy);
        }
      }
    } else if (exit == ExitNode.psiphon || exit == ExitNode.tor) {
      processExit = exit;
      exits.add({
        'name': exit == ExitNode.psiphon ? 'MIHOMO-EXIT-PSIPHON' : 'MIHOMO-EXIT-TOR',
        'type': 'socks5',
        'server': '127.0.0.1',
        'port': XrayConfigBuilder.exitPort,
        'udp': exit == ExitNode.psiphon,
      });
    }

    final notes = <String>[
      ...chainNotes,
      if (mode == ConnectionMode.worker &&
          device.workerProtocol == 'vless_xhttp')
        'Mihomo has no XHTTP transport: it connects to the same worker with '
            'VLESS over WebSocket.',
      if (mode == ConnectionMode.warp &&
          device.warpVariant == 'obfuscated')
        'Mihomo has no WARP obfuscation: it connects without it.',

    ];

    return MihomoConnection(
      entries: entries,
      exits: exits,
      label: mode.label,
      notes: notes,
      exitType: processExit,
      preferFirstActive: mode == ConnectionMode.node && primaryNode != null,
    );
  }

  // region connections

  /// The worker: VLESS, Trojan or Shadowsocks over WebSocket + TLS, on every
  /// enabled port and address, as [XrayConfigBuilder] does.
  static List<MihomoProxy> _worker(
    Profile profile,
    DeviceSettings device,
    ActiveWorker? worker,
    String? uuid,
    Random random, {
    List<ActiveWorker> extraWorkers = const [],
  }) {
    if (worker == null || uuid == null) {
      throw StateError('Deploy or select a worker first.');
    }
    final proto = device.workerProtocol;
    if (proto == 'mili_swarm') {
      return const [
        {
          'name': 'MILI-SWARM-1',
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
    // Mihomo has no XHTTP transport. The worker answers VLESS over WebSocket on
    // any path, so the same worker and UUID still connect, over VLESS WS.
    final domain = worker.customDomain ?? worker.host;
    final cdn = profile.vless.customCdn;
    // Prioritize Custom CDN & scanned Clean IPs BEFORE the raw workers.dev domain
    // so Mihomo connects immediately on filtered networks without hitting blocked edges first.
    final addresses = <String>[
      if (cdn.enabled) ...cdn.addresses,
      ...profile.vless.cleanIps,
      for (final w in allWorkers) w.customDomain ?? w.host,
    ];
    final ports = profile.vless.ports.isEmpty
        ? const [443]
        : profile.vless.ports;
    final fingerprint = _fingerprint(profile.vless.tlsFingerprint);

    final proxyIpSlots = profile.vless.proxyIps.isEmpty
        ? const <String?>[null]
        : [for (final pip in profile.vless.proxyIps) pip.trim()]
              .where((pip) => pip.isNotEmpty)
              .toList(growable: false);
    final effectivePips = proxyIpSlots.isEmpty ? const <String?>[null] : proxyIpSlots;

    const maxNodes = 24;
    final proxies = <MihomoProxy>[];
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
          final sni = isCdn ? (cdn.sni ?? effectiveDomain) : effectiveDomain.toLowerCase();
          final pipIdx = (addrIdx + pass) % effectivePips.length;
          final pip = effectivePips[pipIdx];
          final pipQuery = pip == null ? '' : '&proxyip=${Uri.encodeQueryComponent(pip)}';
          final pipOnlyQuery = pip == null ? '' : '?proxyip=${Uri.encodeQueryComponent(pip)}';
          final pipSuffix = pip == null ? '' : '-P${pipIdx + 1}';
          final nodeName = 'MILI-WORKER-$index$pipSuffix';

          if (proto == 'shadowsocks_ws') {
            // Mihomo carries Shadowsocks over WebSocket through v2ray-plugin, the
            // same wire the worker's /<uuid>/ss path speaks.
            proxies.add({
              'name': nodeName,
              'type': 'ss',
              'cipher': 'aes-256-gcm',
              'password': uuid,
              'server': address,
              'port': port,
              'udp': true,
              if (_resolveDialMode(profile.vless.dialMode, host: host, sni: sni) != null)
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
          final ws = {
            'path': '${_wsPath(random)}?ed=2560$pipQuery',
            'headers': {'Host': host},
          };
          final enableEch = profile.vless.ech.enabled;
          proxies.add({
            'name': nodeName,
            'server': address,
            'port': port,
            'network': 'ws',
            'udp': true,
            'alpn': const ['http/1.1'],
            'skip-cert-verify': false,
            'client-fingerprint': fingerprint ?? 'chrome',
            if (_resolveDialMode(profile.vless.dialMode, host: host, sni: sni) != null)
              'dial-mode': _resolveDialMode(profile.vless.dialMode, host: host, sni: sni),
            if (enableEch)
              'ech-opts': const {
                'enable': true,
                'query-server-name': 'cloudflare-ech.com',
              },
            'ws-opts': ws,
            // Mihomo's trojan is always TLS and reads the name from `sni`; vless
            // needs the TLS switch and `servername`.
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

  /// Cloudflare WARP over WireGuard, one proxy per endpoint. Mihomo's
  /// `wireguard` outbound takes the account's keys and its own IP.
  static List<MihomoProxy> _warp(Profile profile, DeviceSettings device) {
    final account = profile.warp.account;
    if (account == null) {
      throw StateError('No WARP account yet. Register it in Settings → WARP.');
    }
    final endpoints = profile.warp.endpoints;
    if (endpoints.isEmpty) {
      throw StateError('Add at least one WARP endpoint in settings.');
    }
    final ipv6 = profile.general.enableIpv6;
    final proxies = <MihomoProxy>[];
    var index = 1;
    for (final endpoint in endpoints) {
      final host = Uri.http(endpoint).host;
      if (!ipv6 && host.contains(':')) continue;
      proxies.add({
        'name': 'MILI-WARP-$index',
        'type': 'wireguard',
        'server': host,
        'port': Uri.http(endpoint).port,
        'ip': '172.16.0.2/32',
        if (ipv6 && account.ipv6.isNotEmpty) 'ipv6': account.ipv6,
        'private-key': account.privateKey,
        'public-key': account.publicKey,
        if (profile.warp.enableReservedBytes) 'reserved': account.reserved,
        'mtu': 1280,
        'udp': true,
        'remote-dns-resolve': true,
        'dns': [profile.warp.remoteDns],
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

  /// Every chain proxy as a mihomo proxy, named `MILI-<tag>-<n>`.
  static List<MihomoProxy> _chains(List<ChainProxy> chains, String tag) {
    final proxies = <MihomoProxy>[];
    for (var i = 0; i < chains.length; i++) {
      final proxy = _chainProxy(chains[i], tag, i + 1);
      if (proxy != null) proxies.add(proxy);
    }
    return proxies;
  }

  // endregion

  // region chain proxies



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

  /// One share link as a mihomo proxy; null for a protocol it cannot run.
  static MihomoProxy? _chainProxy(ChainProxy chain, String tag, int index) {
    final ProxyUri uri;
    try {
      uri = ProxyUri.parse(chain.link);
    } on FormatException {
      return null;
    }
    final name = 'MILI-$tag-$index';
    final sni = uri['sni'] ?? uri['host'] ?? uri.server;
    final security = (uri['security'] ?? '').toLowerCase();
    final type = (uri['type'] ?? '').toLowerCase();
    final explicitDialMode = (uri['dialMode'] ?? uri['dialmode'] ?? '').trim();
    final chainDialMode = explicitDialMode.isNotEmpty &&
            explicitDialMode.toLowerCase() != 'off' &&
            explicitDialMode.toLowerCase() != 'none'
        ? explicitDialMode
        : null;

    Map<String, Object?> transport() {
      if (type == 'ws' || type == 'httpupgrade' || type == 'xhttp' || type == 'splithttp') {
        return {
          'network': 'ws',
          'ws-opts': {
            'path': uri['path'] ?? '/',
            if (type == 'httpupgrade') 'v2ray-http-upgrade': true,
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
          if (security == 'tls' && (type == 'ws' || type == 'httpupgrade'))
            'alpn': const ['http/1.1'],
          'skip-cert-verify': uri['allowInsecure'] == '1',
          if (chainDialMode != null) 'dial-mode': chainDialMode,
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
        };
      default:
        return null;
    }
  }

  // endregion

  // region yaml

  /// The `proxies:` blocks of [entries] and [exits], two-space indented.
  String toYaml() {
    final buffer = StringBuffer();
    for (final proxy in [...entries, ...exits]) {
      buffer.write(_renderProxy(proxy));
    }
    return buffer.toString();
  }

  static String _renderProxy(MihomoProxy proxy) {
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

  /// JSON scalars are valid YAML and protect hosts and paths that hold `:` or `#`.
  static String _value(Object? value) => switch (value) {
    null => 'null',
    final bool v => '$v',
    final int v => '$v',
    final double v => '$v',
    final String v => jsonEncode(v),
    _ => jsonEncode('$value'),
  };

  // endregion

  // region helpers

  /// Mihomo's own fingerprint names; `unsafe` has no equal and is left out.
  static String? _fingerprint(String value) => switch (value) {
    'chrome' || 'firefox' || 'safari' || 'ios' || 'android' ||
    'edge' || 'random' || 'randomized' => value,
    _ => null,
  };

  /// A random-case host, as Xray's settings make one (a cheap SNI variation).

  /// A random WebSocket path in the same shape the Xray config uses.
  static String _wsPath(Random random) {
    const chars =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final length = 16 + random.nextInt(17);
    return '/${List.generate(length, (_) => chars[random.nextInt(chars.length)]).join()}';
  }

  // endregion
}
