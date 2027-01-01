import 'dart:convert';

import '../models/settings.dart';
import 'concord_config.dart';
import 'mihomo_connection.dart';
import 'proxy_uri.dart';

/// Standards-compliant subscription & client config exporter.
///
/// Produces clean, portable outputs that import with zero errors into:
/// - v2rayNG, v2rayN, ZedSecure, Hiddify, Karing, NekoBox, Shadowrocket (URI / Base64)
/// - FlClash, Clash Verge, Mihomo Party, ZedSecure, Karing (Portable Clash/Mihomo YAML)
/// - Hiddify, Sing-Box, NekoBox, ZedSecure (Portable Sing-Box JSON)
class SubscriptionExporter {
  /// Generates clean, RFC-3986 percent-encoded share URIs for every configured
  /// worker endpoint, WARP endpoint, and chain proxy.
  static List<String> buildShareUris(
    Profile profile,
    DeviceSettings device, {
    ActiveWorker? worker,
    String? uuid,
  }) {
    final uris = <String>[];
    final seen = <String>{};

    void addUnique(String uri) {
      final clean = uri.trim();
      if (clean.isEmpty || !seen.add(clean)) return;
      uris.add(clean);
    }

    // 1. Worker / Pages deployments (VLESS WS, XHTTP, Trojan WS, Shadowsocks WS)
    if (worker != null && uuid != null && uuid.trim().isNotEmpty) {
      final proto = device.workerProtocol;
      final domain = (worker.customDomain ?? worker.host).trim();
      final cdn = profile.vless.customCdn;
      final addresses = <String>[
        domain,
        ...profile.vless.cleanIps,
        if (cdn.enabled) ...cdn.addresses,
      ];
      final ports = profile.vless.ports.isEmpty
          ? const [443]
          : profile.vless.ports;
      final fp = profile.vless.tlsFingerprint == 'unsafe'
          ? 'chrome'
          : (profile.vless.tlsFingerprint.trim().isEmpty
                ? 'chrome'
                : profile.vless.tlsFingerprint.trim());

      var idx = 1;
      for (final port in ports) {
        for (final rawAddr in addresses) {
          final addr = rawAddr.trim();
          if (addr.isEmpty) continue;
          final isCdn = cdn.enabled && cdn.addresses.contains(addr);
          final host = isCdn ? (cdn.host ?? domain) : domain;
          final sni = isCdn ? (cdn.sni ?? domain) : domain;
          final hostSpec = addr.contains(':') && !addr.startsWith('[')
              ? '[$addr]'
              : addr;

          if (proto == 'mili_swarm') {
            final label = Uri.encodeComponent('MiliConfig-Swarm');
            final relays = profile.vless.proxyIps
                .map((e) => e.trim())
                .where((e) => e.isNotEmpty && !e.toLowerCase().startsWith('mesh:'))
                .take(3)
                .toList();
            final cleanU = uuid.replaceAll('-', '').trim();
            final xhPath = '/xhttp/${cleanU.length >= 8 ? cleanU.substring(0, 8) : 'sync'}';
            final swarmPort = profile.vless.ports.isNotEmpty ? profile.vless.ports.first : 2083;
            final qp = <String, String>{
              'mode': 'fast',
              'path': xhPath,
              'frag': '1',
              'fmin': '20',
              'fmax': '60',
              'fdelay': '10',
              'xpad': '100-1000',
              'morph': '1',
              'sni': domain,
              if (relays.isNotEmpty) 'relay': relays.join(','),
            };
            addUnique(
              'mili://${uuid.trim()}@$domain:$swarmPort?${_encodeQuery(qp)}#$label',
            );
          } else if (proto == 'trojan_ws') {
            final label = Uri.encodeComponent('MiliConfig-Trojan-$idx');
            final query = _encodeQuery({
              'security': 'tls',
              'sni': sni,
              'fp': fp,
              'type': 'ws',
              'host': host,
              'path': '/$uuid?ed=2560',
              'alpn': 'http/1.1',
            });
            addUnique(
              'trojan://${Uri.encodeComponent(uuid)}@$hostSpec:$port?$query#$label',
            );
          } else if (proto == 'shadowsocks_ws') {
            final label = Uri.encodeComponent('MiliConfig-SS-$idx');
            final userInfo = base64Encode(utf8.encode('aes-256-gcm:$uuid'));
            final plugin = Uri.encodeComponent(
              'v2ray-plugin;mode=websocket;tls;host=$host;path=/$uuid/ss',
            );
            addUnique(
              'ss://$userInfo@$hostSpec:$port/?plugin=$plugin#$label',
            );
          } else if (proto == 'vless_xhttp') {
            final label = Uri.encodeComponent('MiliConfig-XHTTP-$idx');
            final query = _encodeQuery({
              'encryption': 'none',
              'security': 'tls',
              'sni': sni,
              'fp': fp,
              'type': 'xhttp',
              'host': host,
              'path': '/$uuid/xhttp',
              'mode': 'stream-one',
              'alpn': 'h2,http/1.1',
            });
            addUnique(
              'vless://${Uri.encodeComponent(uuid)}@$hostSpec:$port?$query#$label',
            );
          } else {
            final label = Uri.encodeComponent('MiliConfig-VLESS-$idx');
            final query = _encodeQuery({
              'encryption': 'none',
              'security': 'tls',
              'sni': sni,
              'fp': fp,
              'type': 'ws',
              'host': host,
              'path': '/$uuid?ed=2560',
              'alpn': 'http/1.1',
            });
            addUnique(
              'vless://${Uri.encodeComponent(uuid)}@$hostSpec:$port?$query#$label',
            );
          }
          idx++;
        }
      }
    }

    // 2. WARP endpoints (if account registered)
    final warp = profile.warp.account;
    if (warp != null && profile.warp.endpoints.isNotEmpty) {
      var idx = 1;
      for (final endpoint in profile.warp.endpoints) {
        final clean = endpoint.trim();
        if (clean.isEmpty) continue;
        final label = Uri.encodeComponent('MiliConfig-WARP-$idx');
        final reserved = profile.warp.enableReservedBytes
            ? warp.reserved.join(',')
            : '0,0,0';
        final query = _encodeQuery({
          'publickey': warp.publicKey,
          'address': '172.16.0.2/32,${warp.ipv6}',
          'mtu': '1280',
          'reserved': reserved,
        });
        final isBareIpv6 =
            clean.contains(':') && !clean.startsWith('[') && clean.indexOf(':') != clean.lastIndexOf(':');
        final epHost = isBareIpv6 ? '[$clean]' : clean;
        addUnique(
          'wireguard://${Uri.encodeComponent(warp.privateKey)}@$epHost?$query#$label',
        );
        idx++;
      }
    }

    // 3. Saved Chain Proxies (validated & normalized)
    for (final chain in profile.chains) {
      final raw = chain.link.trim();
      if (raw.isEmpty) continue;
      // Validate that ProxyUri can parse it so corrupt lines never poison exports.
      try {
        ProxyUri.parse(raw);
        addUnique(raw);
      } catch (_) {
        // Skip invalid links that would break third-party client imports.
      }
    }

    return uris;
  }

  /// Plain newline-separated share URI list.
  static String buildPlainUris(
    Profile profile,
    DeviceSettings device, {
    ActiveWorker? worker,
    String? uuid,
  }) => buildShareUris(profile, device, worker: worker, uuid: uuid).join('\n');

  /// Standard Base64 subscription string (UTF-8, valid padding, zero BOM/junk).
  static String buildBase64Subscription(
    Profile profile,
    DeviceSettings device, {
    ActiveWorker? worker,
    String? uuid,
  }) {
    final plain = buildPlainUris(profile, device, worker: worker, uuid: uuid);
    if (plain.isEmpty) return '';
    return base64Encode(utf8.encode(plain));
  }

  /// Portable Clash / Mihomo YAML profile with zero conflicting local listeners,
  /// zero random external-controller secrets, and zero platform-specific TUN blocks.
  /// Imports cleanly into FlClash, Clash Verge, Mihomo Party, ZedSecure, and Karing.
  static String buildPortableClashYaml(
    Profile profile,
    DeviceSettings device, {
    ActiveWorker? worker,
    String? uuid,
  }) {
    final proxies = <Map<String, Object?>>[];
    final names = <String>[];
    final seenNames = <String>{};

    void addProxy(Map<String, Object?> proxy) {
      final rawName = '${proxy['name'] ?? 'Node'}'.trim();
      var name = rawName.isEmpty ? 'Node' : rawName;
      var suffix = 2;
      while (!seenNames.add(name)) {
        name = '$rawName-$suffix';
        suffix++;
      }
      final copy = Map<String, Object?>.of(proxy);
      copy['name'] = name;
      // Remove internal MiliConfig dialer-proxy group references that won't exist
      // in a standalone portable profile.
      if (copy['dialer-proxy'] == MihomoConnection.entryGroup ||
          copy['dialer-proxy'] == ConcordConnection.entryGroup) {
        copy.remove('dialer-proxy');
      }
      proxies.add(copy);
      names.add(name);
    }

    // Try collecting worker / WARP proxies via MihomoConnection (Clash-Meta safe)
    if (worker != null && uuid != null && uuid.trim().isNotEmpty) {
      try {
        final conn = MihomoConnection.of(
          profile,
          DeviceSettings.fromJson({
            ...device.toJson(),
            'connection': {
              ...(device.toJson()['connection'] as Map? ?? const {}),
              'type': 'worker',
            },
          }),
          worker: worker,
          uuid: uuid,
        );
        for (final p in conn.entries) {
          addProxy(p);
        }
      } catch (_) {}
    }

    // Collect WARP proxies if registered
    if (profile.warp.account != null && profile.warp.endpoints.isNotEmpty) {
      try {
        final conn = MihomoConnection.of(
          profile,
          DeviceSettings.fromJson({
            ...device.toJson(),
            'connection': {
              ...(device.toJson()['connection'] as Map? ?? const {}),
              'type': 'warp',
            },
          }),
          worker: worker,
          uuid: uuid,
        );
        for (final p in conn.entries) {
          addProxy(p);
        }
      } catch (_) {}
    }

    // Collect all saved chain proxies
    var chainIdx = 1;
    for (final chain in profile.chains) {
      final parsed = ConcordConnection.parseChainProxy(
        chain,
        'MILI-NODE',
        chainIdx,
        nativeConcord: false,
      );
      if (parsed != null) {
        addProxy(parsed);
        chainIdx++;
      }
    }

    final buf = StringBuffer()
      ..writeln('# Portable Clash / Mihomo Profile — Generated by MiliConfig')
      ..writeln('mixed-port: 7890')
      ..writeln('allow-lan: false')
      ..writeln('mode: rule')
      ..writeln('log-level: warning')
      ..writeln('ipv6: true')
      ..writeln('unified-delay: true')
      ..writeln('tcp-concurrent: true')
      ..writeln('dns:')
      ..writeln('  enable: true')
      ..writeln('  enhanced-mode: fake-ip')
      ..writeln('  fake-ip-range: 198.18.0.1/16')
      ..writeln('  nameserver:')
      ..writeln('    - 1.1.1.1')
      ..writeln('    - 8.8.8.8')
      ..writeln('proxies:');

    if (proxies.isEmpty) {
      buf.writeln('  []');
    } else {
      for (final proxy in proxies) {
        _writeYamlProxy(buf, proxy);
      }
    }

    buf
      ..writeln('proxy-groups:')
      ..writeln('  - name: MiliConfig')
      ..writeln('    type: select')
      ..writeln('    proxies:');
    if (names.isNotEmpty) {
      buf.writeln('      - MiliConfig-Auto');
      for (final n in names) {
        buf.writeln('      - ${jsonEncode(n)}');
      }
    }
    buf.writeln('      - DIRECT');

    if (names.isNotEmpty) {
      buf
        ..writeln('  - name: MiliConfig-Auto')
        ..writeln('    type: url-test')
        ..writeln('    url: "https://www.gstatic.com/generate_204"')
        ..writeln('    interval: 300')
        ..writeln('    tolerance: 50')
        ..writeln('    proxies:');
      for (final n in names) {
        buf.writeln('      - ${jsonEncode(n)}');
      }
    }

    buf
      ..writeln('rules:')
      ..writeln('  - DOMAIN-SUFFIX,ir,DIRECT')
      ..writeln('  - GEOIP,IR,DIRECT')
      ..writeln('  - GEOIP,PRIVATE,DIRECT')
      ..writeln('  - MATCH,MiliConfig');

    return buf.toString();
  }

  /// Portable Sing-Box 1.11+ JSON configuration.
  /// Imports cleanly into Hiddify, Sing-Box, NekoBox, and ZedSecure.
  static String buildPortableSingBoxJson(
    Profile profile,
    DeviceSettings device, {
    ActiveWorker? worker,
    String? uuid,
  }) {
    final outbounds = <Map<String, Object?>>[];
    final tags = <String>[];

    if (worker != null && uuid != null && uuid.trim().isNotEmpty) {
      final proto = device.workerProtocol;
      final domain = (worker.customDomain ?? worker.host).trim();
      final cdn = profile.vless.customCdn;
      final addresses = <String>[
        domain,
        ...profile.vless.cleanIps,
        if (cdn.enabled) ...cdn.addresses,
      ];
      final ports = profile.vless.ports.isEmpty
          ? const [443]
          : profile.vless.ports;
      final fp = profile.vless.tlsFingerprint == 'unsafe'
          ? 'chrome'
          : (profile.vless.tlsFingerprint.trim().isEmpty
                ? 'chrome'
                : profile.vless.tlsFingerprint.trim());

      var idx = 1;
      for (final port in ports) {
        for (final rawAddr in addresses) {
          final addr = rawAddr.trim();
          if (addr.isEmpty) continue;
          final isCdn = cdn.enabled && cdn.addresses.contains(addr);
          final host = isCdn ? (cdn.host ?? domain) : domain;
          final sni = isCdn ? (cdn.sni ?? domain) : domain;
          final tag = 'MiliConfig-$idx';

          if (proto == 'trojan_ws') {
            outbounds.add({
              'type': 'trojan',
              'tag': tag,
              'server': addr,
              'server_port': port,
              'password': uuid,
              'tls': {
                'enabled': true,
                'server_name': sni,
                'utls': {'enabled': true, 'fingerprint': fp},
              },
              'transport': {
                'type': 'ws',
                'path': '/$uuid',
                'headers': {'Host': host},
                'max_early_data': 2560,
                'early_data_header_name': 'Sec-WebSocket-Protocol',
              },
            });
            tags.add(tag);
          } else if (proto == 'shadowsocks_ws') {
            outbounds.add({
              'type': 'shadowsocks',
              'tag': tag,
              'server': addr,
              'server_port': port,
              'method': 'aes-256-gcm',
              'password': uuid,
              'plugin': 'v2ray-plugin',
              'plugin_opts': 'mode=websocket;tls;host=$host;path=/$uuid/ss',
            });
            tags.add(tag);
          } else {
            outbounds.add({
              'type': 'vless',
              'tag': tag,
              'server': addr,
              'server_port': port,
              'uuid': uuid,
              'packet_encoding': 'xudp',
              'tls': {
                'enabled': true,
                'server_name': sni,
                'utls': {'enabled': true, 'fingerprint': fp},
              },
              'transport': {
                'type': 'ws',
                'path': proto == 'vless_xhttp' ? '/$uuid/xhttp' : '/$uuid',
                'headers': {'Host': host},
                'max_early_data': 2560,
                'early_data_header_name': 'Sec-WebSocket-Protocol',
              },
            });
            tags.add(tag);
          }
          idx++;
        }
      }
    }

    final config = <String, Object?>{
      'log': {'level': 'warn', 'timestamp': true},
      'dns': {
        'servers': [
          {'tag': 'remote', 'address': 'https://1.1.1.1/dns-query'},
          {'tag': 'local', 'address': '223.5.5.5', 'detour': 'direct'},
        ],
        'strategy': 'prefer_ipv4',
      },
      'inbounds': [
        {
          'type': 'mixed',
          'tag': 'mixed-in',
          'listen': '127.0.0.1',
          'listen_port': 2080,
          'sniff': true,
        },
      ],
      'outbounds': [
        {
          'type': 'selector',
          'tag': 'proxy',
          'outbounds': [
            if (tags.isNotEmpty) 'auto',
            ...tags,
            'direct',
          ],
          'default': tags.isNotEmpty ? 'auto' : 'direct',
        },
        if (tags.isNotEmpty)
          {
            'type': 'urltest',
            'tag': 'auto',
            'outbounds': tags,
            'url': 'https://www.gstatic.com/generate_204',
            'interval': '3m',
            'tolerance': 50,
          },
        ...outbounds,
        {'type': 'direct', 'tag': 'direct'},
        {'type': 'block', 'tag': 'block'},
      ],
      'route': {
        'rules': [
          {'ip_is_private': true, 'outbound': 'direct'},
          {'domain_suffix': ['ir'], 'outbound': 'direct'},
        ],
        'final': 'proxy',
        'auto_detect_interface': true,
      },
    };

    return const JsonEncoder.withIndent('  ').convert(config);
  }

  static String _encodeQuery(Map<String, String> params) => params.entries
      .where((e) => e.value.isNotEmpty)
      .map(
        (e) =>
            '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
      )
      .join('&');

  static void _writeYamlProxy(
    StringBuffer buf,
    Map<String, Object?> proxy,
  ) {
    var first = true;
    for (final entry in proxy.entries) {
      if (entry.value == null) continue;
      final prefix = first ? '  - ' : '    ';
      first = false;
      _writeYamlField(buf, prefix, '    ', entry.key, entry.value);
    }
  }

  static void _writeYamlField(
    StringBuffer buf,
    String prefix,
    String indent,
    String key,
    Object? value,
  ) {
    if (value is Map) {
      buf.writeln('$prefix$key:');
      for (final sub in value.entries) {
        if (sub.value == null) continue;
        _writeYamlField(
          buf,
          '$indent  ',
          '$indent  ',
          '${sub.key}',
          sub.value,
        );
      }
    } else if (value is List) {
      buf.writeln('$prefix$key:');
      for (final item in value) {
        if (item is String) {
          buf.writeln('$indent  - ${jsonEncode(item)}');
        } else {
          buf.writeln('$indent  - $item');
        }
      }
    } else if (value is String) {
      buf.writeln('$prefix$key: ${jsonEncode(value)}');
    } else {
      buf.writeln('$prefix$key: $value');
    }
  }
}
