import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/models/mihomo_profile.dart';
import 'package:mili_vpn/models/mihomo_routes.dart';
import 'package:mili_vpn/models/settings.dart';
import 'package:mili_vpn/services/concord_config.dart';
import 'package:mili_vpn/services/mihomo_connection.dart';
import 'package:mili_vpn/services/subscription_parser.dart';
import 'package:mili_vpn/services/warp.dart';
import 'package:mili_vpn/services/xray_config.dart';
import 'package:mili_vpn/ui/engine_capabilities.dart';

const _testWorker = ActiveWorker(
  accountId: 'acc1',
  name: 'edge-worker',
  type: WorkerType.workers,
  host: 'edge.example.workers.dev',
);

const _testUuid = '11111111-2222-3333-4444-555555555555';

void main() {
  group('SubscriptionParser (Clash YAML, Base64, Plain URIs)', () {
    test('parses Clash/Mihomo YAML proxies (flow + block syntax)', () {
      const yaml = '''
proxies:
  - {name: "DE-Frankfurt", type: vless, server: 1.2.3.4, port: 443, uuid: "11111111-2222-3333-4444-555555555555", tls: true}
  - name: US-NewYork
    type: trojan
    server: us.example.com
    port: 8443
    password: secret
    sni: us.example.com
proxy-groups:
  - name: PROXY
    type: select
''';
      final nodes = SubscriptionParser.parse(yaml);
      expect(nodes, hasLength(2));
      expect(nodes[0].name, 'DE-Frankfurt');
      expect(nodes[0].protocol, 'VLESS');
      expect(nodes[0].server, '1.2.3.4');
      expect(nodes[0].port, 443);
      expect(nodes[1].name, 'US-NewYork');
      expect(nodes[1].protocol, 'TROJAN');
      expect(nodes[1].server, 'us.example.com');
      expect(nodes[1].port, 8443);
    });

    test('parses Base64-encoded URI subscription and deduplicates names', () {
      const uris =
          'vless://$_testUuid@104.17.147.22:443?type=ws&security=tls&sni=cdn.test&path=%2Fws#CF-Node\n'
          'trojan://pass123@9.8.7.6:443?security=tls&sni=tr.test#CF-Node\n';
      final b64 = base64Encode(utf8.encode(uris));
      final nodes = SubscriptionParser.parse(b64);
      expect(nodes, hasLength(2));
      expect(nodes[0].name, 'CF-Node');
      expect(nodes[0].server, '104.17.147.22');
      expect(nodes[1].name, 'CF-Node #2');
      expect(nodes[1].server, '9.8.7.6');
    });

    test('round-trips ParsedSubNode map encoding for SharedPreferences cache', () {
      final nodes = SubscriptionParser.parse(
        'vless://$_testUuid@5.6.7.8:443?type=ws&security=tls&sni=a.test#NL-1',
      );
      final encoded = ParsedSubNode.encodeMap({'https://sub.test/1': nodes});
      final decoded = ParsedSubNode.decodeMap(encoded);
      expect(decoded['https://sub.test/1'], hasLength(1));
      expect(decoded['https://sub.test/1']!.first.name, 'NL-1');
      expect(decoded['https://sub.test/1']!.first.server, '5.6.7.8');
    });
  });

  group('Cross-Core Clean IP Priority, WARP IPv4 & Cached Sub Inlining', () {
    test('MihomoConnection puts Clean IPs before workers.dev domain', () {
      const profile = Profile(
        vless: VlessSettings(cleanIps: ['104.17.147.22', '104.17.148.22']),
      );
      final conn = MihomoConnection.of(
        profile,
        const DeviceSettings(connectionType: 'worker'),
        worker: _testWorker,
        uuid: _testUuid,
        random: Random(1),
      );
      expect(conn.entries.first['server'], '104.17.147.22');
      expect(conn.entries.last['server'], 'edge.example.workers.dev');
    });

    test('ConcordConnection puts Clean IPs first and uses exact /$_testUuid/xhttp/ path', () {
      const profile = Profile(
        vless: VlessSettings(cleanIps: ['104.17.147.22']),
      );
      final conn = ConcordConnection.of(
        profile,
        const DeviceSettings(
          connectionType: 'worker',
          workerProtocol: 'vless_xhttp',
        ),
        worker: _testWorker,
        uuid: _testUuid,
        nativeConcord: true,
        random: Random(1),
      );
      expect(conn.entries.first['server'], '104.17.147.22');
      expect(conn.entries.first['network'], 'xhttp');
      final opts = conn.entries.first['xhttp-opts'] as Map;
      expect(opts['path'], '/$_testUuid/xhttp/');
    });

    test('Mihomo & Concord WARP use IPv4 172.16.0.2/32 in ip field', () {
      final account = WarpAccount(
        id: 'w1',
        token: 't',
        privateKey: 'priv',
        publicKey: 'pub',
        ipv6: '2606:4700:110::1/128',
        reserved: const [1, 2, 3],
      );
      final profile = Profile(
        warp: WarpSettings(
          account: account,
          endpoints: const ['162.159.192.1:2408'],
        ),
      );
      final mConn = MihomoConnection.of(
        profile,
        const DeviceSettings(connectionType: 'warp'),
      );
      expect(mConn.entries.first['ip'], '172.16.0.2/32');
      expect(mConn.entries.first['ipv6'], '2606:4700:110::1/128');

      final cConn = ConcordConnection.of(
        profile,
        const DeviceSettings(connectionType: 'warp'),
        nativeConcord: true,
      );
      expect(cConn.entries.first['ip'], '172.16.0.2/32');
      expect(cConn.entries.first['ipv6'], '2606:4700:110::1/128');
    });

    test('MihomoConfigBuilder & ConcordConfigBuilder inline cached subscription nodes & auto groups', () {
      final cached = SubscriptionParser.parse(
        'vless://$_testUuid@1.1.1.2:443?type=ws&security=tls&sni=sub.test#Cached-DE',
      );
      const sub = MihomoSubscription(
        id: 's1',
        name: 'MySub',
        url: 'https://sub.test/list',
      );

      final mYaml = MihomoConfigBuilder.build(
        const [sub],
        routes: MihomoRoutes.defaults,
        cachedSubNodes: {sub.url: cached},
      );
      expect(mYaml, contains('name: "Cached-DE"'));
      expect(mYaml, contains('name: MILI-AUTO'));
      expect(mYaml, isNot(contains('proxy-providers:')));

      final cYaml = ConcordConfigBuilder.build(
        const [sub],
        routes: MihomoRoutes.defaults,
        nativeConcord: true,
        cachedSubNodes: {sub.url: cached},
      );
      expect(cYaml, contains('name: "Cached-DE"'));
      expect(cYaml, contains('name: MILI-SMART'));
      expect(cYaml, contains('type: smart'));
      expect(cYaml, isNot(contains('proxy-providers:')));
    });
  });

  group('XrayConfigBuilder Protocols & EngineCapabilities', () {
    test('Xray WARP filters IPv6 address when enableIpv6 is false', () async {
      final account = WarpAccount(
        id: 'w1',
        token: 't',
        privateKey: 'priv',
        publicKey: 'pub',
        ipv6: '2606:4700:110::1/128',
        reserved: const [1, 2, 3],
      );
      final profile = Profile(
        general: const GeneralSettings(enableIpv6: false),
        warp: WarpSettings(
          account: account,
          endpoints: const ['162.159.192.1:2408'],
        ),
      );
      final builder = XrayConfigBuilder(
        profile: profile,
        device: const DeviceSettings(connectionType: 'warp'),
      );
      final build = await builder.build(ConnectionMode.warp);
      final outbounds = (build.config['outbounds'] as List).cast<Map>();
      final wg = outbounds.firstWhere((o) => o['protocol'] == 'wireguard');
      final addrs = (wg['settings'] as Map)['address'] as List;
      expect(addrs, ['172.16.0.2/32']);
    });

    test('EngineCapabilities gates modes and settings accurately across all 3 cores', () {
      expect(
        EngineCapabilities.supportsMode('xray', ConnectionMode.masque, isAndroid: true),
        isTrue,
      );
      expect(
        EngineCapabilities.supportsMode('mihomo', ConnectionMode.masque, isAndroid: true),
        isFalse,
      );
      expect(
        EngineCapabilities.supportsMode('concord', ConnectionMode.masque, isAndroid: false),
        isTrue,
      );
      expect(
        EngineCapabilities.supportsSetting('xray', 'fragments'),
        isTrue,
      );
      expect(
        EngineCapabilities.supportsSetting('mihomo', 'fragments'),
        isFalse,
      );
      expect(
        EngineCapabilities.supportsSetting('concord', 'concord_settings'),
        isTrue,
      );
    });
  });
}
