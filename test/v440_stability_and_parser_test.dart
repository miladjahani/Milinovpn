import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/models/mihomo_profile.dart';
import 'package:mili_vpn/models/settings.dart';
import 'package:mili_vpn/services/concord_config.dart';
import 'package:mili_vpn/services/mihomo_connection.dart';
import 'package:mili_vpn/services/subscription_parser.dart';
import 'package:mili_vpn/services/xray_config.dart';

void main() {
  const worker = ActiveWorker(
    accountId: 'acc1',
    name: 'worker1',
    host: 'MyWorker.Edge.workers.dev',
    type: WorkerType.workers,
  );
  const uuid = '11111111-2222-3333-4444-555555555555';

  group('v4.4.0 Clash YAML Multi-Level Parser & Sanitizer', () {
    test('parses 2-level nested ws-opts.headers as Map instead of empty string', () {
      const yaml = '''
proxies:
  - name: "DE-WS-Node"
    type: vless
    server: 104.17.147.22
    port: 443
    uuid: 11111111-2222-3333-4444-555555555555
    tls: true
    network: ws
    alpn:
      - http/1.1
    ws-opts:
      path: /ws?ed=2048
      headers:
        Host: example.workers.dev
        User-Agent: Chrome
''';
      final nodes = SubscriptionParser.parse(yaml);
      expect(nodes.length, 1);
      final wsOpts = nodes.first.proxy['ws-opts'];
      expect(wsOpts, isA<Map>());
      final headers = (wsOpts as Map)['headers'];
      expect(headers, isA<Map>());
      expect((headers as Map)['Host'], 'example.workers.dev');
      expect(headers['User-Agent'], 'Chrome');
      expect(nodes.first.proxy['alpn'], ['http/1.1']);

      final rendered = SubscriptionParser.renderYaml(nodes);
      expect(rendered, contains('ws-opts:'));
      expect(rendered, contains('headers:'));
      expect(rendered, contains('Host:'));
      expect(rendered, isNot(contains('headers: ""')));
    });

    test('sanitizes legacy cached string headers before rendering YAML', () {
      final legacyBrokenNode = ParsedSubNode(
        name: 'BrokenNode',
        protocol: 'VLESS',
        server: '1.2.3.4',
        port: 443,
        proxy: {
          'name': 'BrokenNode',
          'type': 'vless',
          'server': '1.2.3.4',
          'port': 443,
          'ws-opts': {
            'path': '/ws',
            'headers': '',
          },
        },
      );
      final rendered = SubscriptionParser.renderYaml([legacyBrokenNode]);
      expect(rendered, contains('path: "/ws"'));
      expect(rendered, isNot(contains('headers:')));
    });
  });

  group('v4.4.0 FlClash-Standard Android TUN DNS & Worker DoH Protection', () {
    test('Concord Android TUN enables fake-ip, geodata-mode, and excludes workers.dev/pages.dev DoH', () {
      const xrayProfile = Profile(
        general: GeneralSettings(enableFakeDns: false),
        serverless: ServerlessSettings(
          dnsSettings: ServerlessDnsSettings(
            servers: [
              SelectedDnsServer(
                addresses: [
                  'https://50a81gdmi.petal-tribute-used.workers.dev/dns-query',
                  'https://sxidmaznoqghogg5ck.pages.dev/dns-query',
                  '8.8.8.8',
                ],
              ),
            ],
          ),
        ),
      );
      final yaml = ConcordConfigBuilder.build(
        const [],
        desktopTun: false,
        nativeConcord: false,
        inheritXray: true,
        xrayProfile: xrayProfile,
      );
      expect(yaml, contains('enhanced-mode: fake-ip'));
      expect(yaml, contains('fake-ip-range: 198.18.0.1/16'));
      expect(yaml, contains('proxy-server-nameserver:'));
      expect(yaml, contains('geodata-mode: true'));
      expect(yaml, contains('geo-auto-update: false'));
      expect(yaml, isNot(contains('workers.dev')));
      expect(yaml, isNot(contains('pages.dev')));
    });

    test('Mihomo Android TUN always enables fake-ip, geodata-mode, and proxy-server-nameserver', () {
      final yaml = MihomoConfigBuilder.build(const [], desktopTun: false);
      expect(yaml, contains('enhanced-mode: fake-ip'));
      expect(yaml, contains('proxy-server-nameserver:'));
      expect(yaml, contains('default-nameserver:'));
      expect(yaml, contains('geodata-mode: true'));
    });
  });

  group('v4.4.0 Round-Robin CleanIP × ProxyIP Pairing', () {
    test('8 Clean IPs × 5 Proxy IPs preserves domain and varies consecutive addresses', () async {
      final cleanIps = [for (var i = 1; i <= 8; i++) '104.17.147.$i'];
      final proxyIps = [for (var i = 1; i <= 5; i++) '45.80.228.$i:443'];
      final profile = Profile(
        vless: VlessSettings(
          cleanIps: cleanIps,
          proxyIps: proxyIps,
          ports: const [443],
        ),
      );

      // Concord
      final concordConn = ConcordConnection.of(
        profile,
        const DeviceSettings(engine: 'concord', connectionType: 'worker'),
        worker: worker,
        uuid: uuid,
        nativeConcord: false,
        random: Random(1),
      );
      expect(concordConn.entries.length, 24);
      final concordFirst9Servers = concordConn.entries
          .take(9)
          .map((e) => e['server'])
          .toList();
      expect(concordFirst9Servers.toSet().length, 9);
      expect(concordFirst9Servers, contains(worker.host));

      // Mihomo
      final mihomoConn = MihomoConnection.of(
        profile,
        const DeviceSettings(engine: 'mihomo', connectionType: 'worker'),
        worker: worker,
        uuid: uuid,
        random: Random(1),
      );
      expect(mihomoConn.entries.length, 24);
      final mihomoFirst9Servers = mihomoConn.entries
          .take(9)
          .map((e) => e['server'])
          .toList();
      expect(mihomoFirst9Servers.toSet().length, 9);
      expect(mihomoFirst9Servers, contains(worker.host));

      // Xray
      final builder = XrayConfigBuilder(
        profile,
        const DeviceSettings(engine: 'xray', connectionType: 'worker'),
        worker: worker,
        uuid: uuid,
        random: Random(1),
      );
      final built = await builder.build(ConnectionMode.worker);
      final outbounds = (built.config['outbounds'] as List)
          .cast<Map<String, dynamic>>();
      final proxies = outbounds
          .where((o) => '${o['tag']}'.startsWith('proxy-'))
          .toList();
      expect(proxies.length, 24);
      String addrOf(Map<String, dynamic> o) {
        final settings = o['settings'] as Map;
        if (settings.containsKey('address')) return '${settings['address']}';
        final vnext = settings['vnext'] as List;
        return '${(vnext.first as Map)['address']}';
      }

      // First two proxies (primary + balancerFallback) must use distinct addresses
      expect(addrOf(proxies[0]), isNot(equals(addrOf(proxies[1]))));
      final first9 = proxies.take(9).map(addrOf).toSet();
      expect(first9, contains(worker.host));
    });
  });

  group('v4.8.1 Node/Panel MUX & DNS Loop Protection', () {
    test('keeps MUX off by default on VLESS/Trojan WS (Mili Panel / CF Worker safe) and opt-in via mux=1', () async {
      final trojanProfile = Profile(
        chains: const [
          ChainProxy(
            id: 'c1',
            name: 'TrojanExit',
            link: 'trojan://secret@example.com:443?security=tls&type=ws&path=/ws#TrojanExit',
          ),
        ],
      );
      final trojanBuilt = await XrayConfigBuilder(
        trojanProfile,
        const DeviceSettings(engine: 'xray', connectionType: 'node'),
      ).build(ConnectionMode.node);
      final trojanOut =
          ((trojanBuilt.config['outbounds'] as List).first) as Map<String, dynamic>;
      expect(trojanOut.containsKey('mux'), isFalse);

      final vlessProfile = Profile(
        chains: const [
          ChainProxy(
            id: 'c2',
            name: 'VlessPanel',
            link: 'vless://11111111-2222-3333-4444-555555555555@panel.example.com:443?security=tls&type=ws&host=panel.example.com&path=/ws#VlessPanel',
          ),
        ],
      );
      final vlessBuilt = await XrayConfigBuilder(
        vlessProfile,
        const DeviceSettings(engine: 'xray', connectionType: 'node'),
      ).build(ConnectionMode.node);
      final vlessOut =
          ((vlessBuilt.config['outbounds'] as List).first) as Map<String, dynamic>;
      expect(vlessOut.containsKey('mux'), isFalse);
      final tls = (vlessOut['streamSettings'] as Map)['tlsSettings'] as Map;
      expect(tls['alpn'], const ['http/1.1']);
      expect(tls['serverName'], 'panel.example.com');
      final dnsServers = (vlessBuilt.config['dns'] as Map)['servers'] as List;
      final bypassServer = dnsServers.whereType<Map>().any(
        (s) => ((s['domains'] as List?) ?? const []).contains('full:panel.example.com'),
      );
      expect(bypassServer, isTrue);

      final muxProfile = Profile(
        chains: const [
          ChainProxy(
            id: 'c3',
            name: 'VlessMux',
            link: 'vless://11111111-2222-3333-4444-555555555555@example.com:443?security=tls&type=ws&path=/ws&mux=1#VlessMux',
          ),
        ],
      );
      final muxBuilt = await XrayConfigBuilder(
        muxProfile,
        const DeviceSettings(engine: 'xray', connectionType: 'node'),
      ).build(ConnectionMode.node);
      final muxOut =
          ((muxBuilt.config['outbounds'] as List).first) as Map<String, dynamic>;
      expect(muxOut.containsKey('mux'), isTrue);
    });
  });
}
