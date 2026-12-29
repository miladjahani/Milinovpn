import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/models/mihomo_profile.dart';
import 'package:mili_vpn/models/settings.dart';
import 'package:mili_vpn/models/xray_subscription.dart';
import 'package:mili_vpn/services/aether_config.dart';
import 'package:mili_vpn/services/subscription_parser.dart';
import 'package:mili_vpn/services/xray_config.dart';

void main() {
  group('AetherConfigBuilder & Xray Aether Bridge', () {
    test('smart, stealth, double_hop and worker_hybrid presets emit exact CLI flags', () {
      const smart = DeviceSettings(engine: 'aether', aetherPreset: 'smart');
      final smartArgs = AetherConfigBuilder.buildArgs(smart);
      expect(smartArgs, containsAll(['--bind', '127.0.0.1:1819', '--masque', '--balanced', '-4', '--quick-reconnect']));
      expect(smartArgs, isNot(contains('--exit-loc')));

      // Single-hop skips AI-Safe Exit even when enabled to prevent reconnect loops.
      const smartAiSafe = DeviceSettings(engine: 'aether', aetherPreset: 'smart', aetherAiSafeExit: true);
      expect(AetherConfigBuilder.buildArgs(smartAiSafe), isNot(contains('--exit-loc')));

      const stealth = DeviceSettings(engine: 'aether', aetherPreset: 'stealth');
      final stealthArgs = AetherConfigBuilder.buildArgs(stealth);
      expect(stealthArgs, containsAll(['--masque', '--h2', '--verified']));

      const doubleHop = DeviceSettings(engine: 'aether', aetherPreset: 'double_hop', aetherAiSafeExit: true);
      final dhArgs = AetherConfigBuilder.buildArgs(doubleHop);
      expect(dhArgs, containsAll(['--gool', '--h2', '--exit-loc', '!IR,HK,CN,RU']));

      const hybrid = DeviceSettings(engine: 'aether', aetherPreset: 'worker_hybrid');
      final hybridArgs = AetherConfigBuilder.buildArgs(
        hybrid,
        upstreamSocksPort: AetherConfigBuilder.workerUpstreamPort,
      );
      expect(hybridArgs, containsAll(['--upstream', 'socks5://127.0.0.1:10832', '--h2', '--turbo']));
    });

    test('parseCommand decodes pasted aether CLI commands cleanly', () {
      final patch = AetherConfigBuilder.parseCommand(
        'aether --gool --h2 --ironclad --dual --peer 162.159.192.1:443',
      );
      expect(patch['preset'], 'custom');
      expect(patch['protocol'], 'gool');
      expect(patch['transport'], 'h2');
      expect(patch['scan'], 'ironclad');
      expect(patch['ipMode'], 'both');
      expect(patch['peer'], '162.159.192.1:443');
    });

    test('XrayConfigBuilder.buildAether wires TUN -> Aether SOCKS5 + optional Worker upstream', () async {
      const device = DeviceSettings(engine: 'aether', aetherPreset: 'worker_hybrid');
      final builder = XrayConfigBuilder(
        const Profile(),
        device,
        worker: const ActiveWorker(accountId: 'acc1', name: 'edge', type: WorkerType.workers, host: 'edge.example.workers.dev'),
        uuid: '11111111-2222-3333-4444-555555555555',
      );
      final build = await builder.buildAether(
        aetherPort: 1819,
        useWorkerUpstream: true,
      );
      final outbounds = (build.config['outbounds'] as List).cast<Map<String, dynamic>>();
      final inbounds = (build.config['inbounds'] as List).cast<Map<String, dynamic>>();
      expect(
        outbounds.any((o) => o['tag'] == 'proxy' && o['protocol'] == 'socks'),
        isTrue,
      );
      expect(
        outbounds.any((o) => o['tag'] == 'aether-worker-upstream' && o['protocol'] == 'vless'),
        isTrue,
      );
      expect(
        inbounds.any((i) => i['tag'] == 'aether-upstream-in' && i['port'] == 10832),
        isTrue,
      );
    });

    test('XrayConfigBuilder.buildAether bypasses WARP/MASQUE CIDRs to direct to prevent Windows TUN loop', () async {
      const device = DeviceSettings(
        engine: 'aether',
        aetherPreset: 'h3_turbo',
        aetherPeer: '162.159.193.10:443',
      );
      final builder = XrayConfigBuilder(const Profile(), device);
      final build = await builder.buildAether(
        aetherPort: 1819,
        useWorkerUpstream: false,
      );
      final rules = ((build.config['routing'] as Map)['rules'] as List)
          .cast<Map<String, dynamic>>();
      final ipRule = rules.firstWhere(
        (r) => r['outboundTag'] == 'direct' && r['ip'] is List,
      );
      final ips = (ipRule['ip'] as List).cast<String>();
      expect(ips, contains('162.159.192.0/21'));
      expect(ips, contains('162.159.193.10'));
      final domainRule = rules.firstWhere(
        (r) => r['outboundTag'] == 'direct' && r['domain'] is List,
      );
      expect(
        (domainRule['domain'] as List).cast<String>(),
        contains('full:api.cloudflareclient.com'),
      );
    });
  });

  group('XraySubscription parser & CF Quota Saver', () {
    test('parses Base64 and plain URI subscriptions and Subscription-Userinfo headers', () {
      const rawLinks = 'vless://11111111-2222-3333-4444-555555555555@1.2.3.4:443?type=ws&security=tls#DE-Node\n'
          'trojan://secretpass@5.6.7.8:443?security=tls#NL-Trojan\n';
      final b64 = base64Encode(utf8.encode(rawLinks));

      final fromB64 = XraySubscription.parseBody(b64, subId: 's1');
      expect(fromB64, hasLength(2));
      expect(fromB64[0].name, 'DE-Node');
      expect(fromB64[1].name, 'NL-Trojan');

      final info = XraySubscription.parseUserInfo(
        'upload=1048576; download=2097152; total=10737418240; expire=1800000000',
      );
      expect(info['upload'], 1048576);
      expect(info['download'], 2097152);
      expect(info['total'], 10737418240);
      expect(info['expire'], 1800000000);
    });

    test('CF Quota Saver defaults keep lazy probes & non-concurrent dials', () {
      const d = DeviceSettings();
      expect(d.mihomoTcpConcurrent, isFalse);
      expect(d.concordTcpConcurrent, isFalse);
      expect(d.mihomoHealthInterval, 1800);
      expect(d.concordHealthInterval, 1800);
      expect(const VlessSettings().speedTestInterval, 600);

      final yaml = MihomoConfigBuilder.build(const [
        MihomoSubscription(id: 'sub1', name: 'Test', url: 'https://example.com/sub'),
      ]);
      expect(yaml, contains('tcp-concurrent: false'));
      expect(yaml, isNot(contains('lazy: false')));
    });

    test('Concord and Mihomo subscriptions keep ECH opt-in on *.pages.dev & preserve dialMode', () {
      const pagesUri = 'vless://11111111-2222-3333-4444-555555555555@104.16.132.229:443'
          '?type=ws&security=tls&sni=my-edge.pages.dev&host=my-edge.pages.dev&path=%2Fws#CF-Pages';
      final mihomoNodes = SubscriptionParser.parse(pagesUri, nativeConcord: false);
      final concordNodes = SubscriptionParser.parse(pagesUri, nativeConcord: true);
      expect(mihomoNodes, hasLength(1));
      expect(concordNodes, hasLength(1));
      expect(mihomoNodes.first.proxy['ip-version'], 'dual');
      expect(mihomoNodes.first.proxy['client-fingerprint'], 'chrome');
      expect(mihomoNodes.first.proxy['alpn'], const ['http/1.1']);
      expect(mihomoNodes.first.proxy.containsKey('ech-opts'), isFalse);
      expect(mihomoNodes.first.proxy.containsKey('dial-mode'), isFalse);
      expect(concordNodes.first.proxy.containsKey('ech'), isFalse);
      expect(concordNodes.first.proxy.containsKey('dial-mode'), isFalse);

      // Explicit ech=1 in URI enables ECH opt-in.
      const echUri = 'vless://11111111-2222-3333-4444-555555555555@104.16.132.229:443'
          '?type=ws&security=tls&sni=my-edge.pages.dev&ech=1#CF-ECH';
      final echMihomo = SubscriptionParser.parse(echUri, nativeConcord: false);
      final echConcord = SubscriptionParser.parse(echUri, nativeConcord: true);
      expect((echMihomo.first.proxy['ech-opts'] as Map)['enable'], isTrue);
      expect(echConcord.first.proxy['ech'], isTrue);

      // Explicit Decoy222.* / mili.* dialMode in URI is preserved verbatim for MiLi-Mihomo.
      const decoyUri = 'vless://11111111-2222-3333-4444-555555555555@104.16.132.229:443'
          '?type=ws&security=tls&sni=my-edge.pages.dev&dialMode=Decoy222.digikala.com#Decoy-Pages';
      final decoyNodes = SubscriptionParser.parse(decoyUri, nativeConcord: false);
      expect(decoyNodes.first.proxy['dial-mode'], 'Decoy222.digikala.com');

      final rendered = SubscriptionParser.renderYaml(echMihomo);
      expect(rendered, contains('ech-opts:'));
      expect(rendered, contains('cloudflare-ech.com'));

      final yaml = MihomoConfigBuilder.build(const [
        MihomoSubscription(id: 'sub1', name: 'Pages', url: 'https://my-edge.pages.dev/sub'),
      ]);
      expect(yaml, contains('178.22.122.100'));
      expect(yaml, contains('https://1.1.1.1/dns-query'));
    });
 
    test('MiLi-Core SNI-Spoofing (dialMode) is opt-in (off by default) and activates on *.pages.dev when set to auto', () async {
      const pagesWorker = ActiveWorker(accountId: 'acc1', name: 'edge-portal', type: WorkerType.pages, host: 'edge-portal.pages.dev');
      const uid = '11111111-2222-3333-4444-555555555555';
      const autoProfile = Profile(vless: VlessSettings(dialMode: 'auto'));

      // Default profile keeps dialMode off.
      final defaultBuild = await XrayConfigBuilder(
        const Profile(),
        const DeviceSettings(workerProtocol: 'vless_ws'),
        worker: pagesWorker,
        uuid: uid,
      ).build(ConnectionMode.worker);
      final defaultOuts = (defaultBuild.config['outbounds'] as List).cast<Map<String, dynamic>>();
      final defaultProxy = defaultOuts.firstWhere((o) => '${o['tag']}'.startsWith('proxy'));
      expect(defaultProxy['streamSettings']?['sockopt']?['dialMode'], isNull);

      for (final proto in const ['vless_ws', 'vless_xhttp', 'trojan_ws', 'shadowsocks_ws']) {
        final b = XrayConfigBuilder(
          autoProfile,
          DeviceSettings(workerProtocol: proto),
          worker: pagesWorker,
          uuid: uid,
        );
        final built = await b.build(ConnectionMode.worker);
        final outbounds = (built.config['outbounds'] as List).cast<Map<String, dynamic>>();
        final proxyOuts = outbounds.where((o) => '${o['tag']}'.startsWith('proxy')).toList();
        expect(proxyOuts, isNotEmpty, reason: 'protocol=$proto');
        expect(
          proxyOuts.first['streamSettings']?['sockopt']?['dialMode'],
          'mili.auto.cf',
          reason: 'protocol=$proto should auto-enable MiLi-Core SNI-Spoofing on *.pages.dev',
        );
      }

      // Aether Worker-Hybrid also inherits MiLi-Core SNI-Spoofing on aether-worker-upstream.
      final aetherBuilder = XrayConfigBuilder(
        autoProfile,
        const DeviceSettings(engine: 'aether', aetherPreset: 'worker_hybrid'),
        worker: pagesWorker,
        uuid: uid,
      );
      final aetherBuild = await aetherBuilder.buildAether(
        aetherPort: 1819,
        useWorkerUpstream: true,
      );
      final aOuts = (aetherBuild.config['outbounds'] as List).cast<Map<String, dynamic>>();
      final upstream = aOuts.firstWhere((o) => o['tag'] == 'aether-worker-upstream');
      expect(upstream['streamSettings']?['sockopt']?['dialMode'], 'mili.auto.cf');

      // Xray Subscription *.pages.dev node also auto-activates MiLi-Core SNI-Spoofing.
      const subNode = ChainProxy(
        id: 'sub_pages',
        name: 'Pages Sub',
        link: 'vless://$uid@104.16.132.229:443?type=ws&security=tls&sni=edge-portal.pages.dev&host=edge-portal.pages.dev#Pages',
      );
      final subBuilder = XrayConfigBuilder(
        autoProfile,
        const DeviceSettings(connectionType: 'node'),
        overrideNode: subNode,
      );
      final subBuild = await subBuilder.build(ConnectionMode.node);
      final subOuts = (subBuild.config['outbounds'] as List).cast<Map<String, dynamic>>();
      final proxy = subOuts.firstWhere((o) => o['tag'] == 'proxy');
      expect(proxy['streamSettings']?['sockopt']?['dialMode'], 'mili.auto.cf');
    });
  });
}
