import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/models/mihomo_profile.dart';
import 'package:mili_vpn/models/settings.dart';
import 'package:mili_vpn/services/mihomo_connection.dart';
import 'package:mili_vpn/services/warp.dart';

const _worker = ActiveWorker(
  accountId: 'a',
  name: 'w',
  type: WorkerType.workers,
  host: 'miliconfig.example.workers.dev',
);

const _node = ChainProxy(
  id: 'c1',
  name: 'node',
  link: 'vless://11111111-2222-3333-4444-555555555555@1.2.3.4:443'
      '?type=ws&security=tls&sni=cdn.example.com&path=%2Fws#node',
);

void main() {
  test('the worker becomes VLESS over WS + TLS proxies', () {
    final connection = MihomoConnection.of(
      const Profile(),
      const DeviceSettings(connectionType: 'worker'),
      worker: _worker,
      uuid: '11111111-2222-3333-4444-555555555555',
      random: Random(1),
    );

    expect(connection.isEmpty, isFalse);
    // One proxy per port and address: the host plus the two clean IPs.
    expect(connection.entries, hasLength(3 * const VlessSettings().ports.length));
    final first = connection.entries.first;
    expect(first['name'], 'MILI-WORKER-1');
    expect(first['type'], 'vless');
    expect(first['network'], 'ws');
    expect(first['tls'], isTrue);
    expect(first['uuid'], '11111111-2222-3333-4444-555555555555');

    final yaml = connection.toYaml();
    expect(yaml, contains('  - name: "MILI-WORKER-1"'));
    expect(yaml, contains('    type: "vless"'));
    expect(yaml, contains('      path: "'));
  });

  test('the worker protocols Mihomo knows keep their own fields', () {
    MihomoConnection build(String protocol) => MihomoConnection.of(
      const Profile(),
      DeviceSettings(connectionType: 'worker', workerProtocol: protocol),
      worker: _worker,
      uuid: '11111111-2222-3333-4444-555555555555',
      random: Random(1),
    );

    final trojan = build('trojan_ws').entries.first;
    expect(trojan['type'], 'trojan');
    expect(trojan['password'], '11111111-2222-3333-4444-555555555555');
    expect(trojan['sni'], isNotEmpty);
    expect(trojan.containsKey('servername'), isFalse);
    expect(trojan['ws-opts'], isA<Map>());

    final ss = build('shadowsocks_ws').entries.first;
    expect(ss['type'], 'ss');
    expect(ss['cipher'], 'aes-256-gcm');
    expect(ss['plugin'], 'v2ray-plugin');
    // Shadowsocks is not a WebSocket proxy in Mihomo: the plugin carries it.
    expect(ss.containsKey('network'), isFalse);
    expect(ss.containsKey('ws-opts'), isFalse);
    expect((ss['plugin-opts'] as Map)['path'],
        '/11111111-2222-3333-4444-555555555555/ss');

    // Mihomo has no XHTTP: the same worker is dialed over VLESS WS.
    final xhttp = build('vless_xhttp');
    expect(xhttp.entries.first['type'], 'vless');
    expect(xhttp.entries.first['network'], 'ws');
    expect(xhttp.notes.single, contains('XHTTP'));
  });

  test('a chain exit dials through the entry group', () {
    final connection = MihomoConnection.of(
      Profile(chains: const [_node]),
      const DeviceSettings(
        connectionType: 'worker',
        exitNode: ExitNode.chain,
        exitChains: {'worker': 'c1'},
      ),
      worker: _worker,
      uuid: '11111111-2222-3333-4444-555555555555',
      random: Random(1),
    );

    expect(connection.isChained, isTrue);
    expect(connection.activeNames, ['MILI-CHAIN-1']);
    expect(connection.exits.first['dialer-proxy'], MihomoConnection.entryGroup);
    expect(connection.toYaml(), contains('    dialer-proxy: "MILI-ENTRY"'));
  });

  test('a node is used as the connection by itself', () {
    final connection = MihomoConnection.of(
      Profile(chains: const [_node]),
      const DeviceSettings(connectionType: 'node'),
      random: Random(1),
    );

    expect(connection.entries.single['type'], 'vless');
    expect(connection.entries.single['servername'], 'cdn.example.com');
    expect(connection.entries.single['network'], 'ws');
  });

  test('WARP uses the registered account and its endpoints', () {
    final connection = MihomoConnection.of(
      const Profile(
        warp: WarpSettings(
          endpoints: ['162.159.192.1:2408'],
          account: WarpAccount(
            privateKey: 'private',
            publicKey: 'public',
            ipv6: '2606:4700::1/128',
            reserved: [1, 2, 3],
          ),
        ),
      ),
      const DeviceSettings(
        connectionType: 'warp',
        warpVariant: 'obfuscated',
      ),
      random: Random(1),
    );

    final warp = connection.entries.single;
    expect(warp['type'], 'wireguard');
    expect(warp['server'], '162.159.192.1');
    expect(warp['port'], 2408);
    expect(warp['private-key'], 'private');
    // Mihomo has no WARP obfuscation: the user is told, not left guessing.
    expect(connection.notes.single, contains('obfuscation'));
  });

  test('a weightless connection type says why Mihomo cannot run it', () {
    expect(
      () => MihomoConnection.of(
        const Profile(),
        const DeviceSettings(connectionType: 'masque'),
      ),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('MASQUE'),
        ),
      ),
    );
  });

  test('the config lists the own connection in every group', () {
    final connection = MihomoConnection.of(
      const Profile(),
      const DeviceSettings(connectionType: 'worker'),
      worker: _worker,
      uuid: '11111111-2222-3333-4444-555555555555',
      random: Random(1),
    );
    final yaml = MihomoConfigBuilder.build(
      const [],
      connection: connection,
    );

    expect(yaml, contains('proxies:\n  - name: "MILI-WORKER-1"'));
    // The worker is the first member, so the tunnel is the default route.
    expect(yaml, contains('    proxies:\n      - "MILI-WORKER-1"'));
    expect(yaml.indexOf('- "MILI-WORKER-1"'), lessThan(yaml.indexOf('- DIRECT')));
    // A worker only connection still has a route group of its own.
    expect(yaml, contains('- "MILI-WORKER-1"'));
    // No subscription: no empty provider block, and no empty auto group.
    expect(yaml, isNot(contains('proxy-providers:')));
    final autoGroup = yaml.substring(yaml.indexOf('name: MILI-AUTO-AI'));
    expect(
      autoGroup.substring(0, autoGroup.indexOf('- name: MILI-AI\n')),
      contains('- "MILI-WORKER-1"'),
    );
  });

  test('a config without any node has no empty group', () {
    final yaml = MihomoConfigBuilder.build(const []);

    // Every group carries a member, so the core loads the config.
    expect(yaml, contains('  - name: MILI\n    type: select\n    proxies:\n      - DIRECT'));
    expect(yaml, isNot(contains('MILI-AUTO-')));
    expect(yaml, isNot(contains('proxy-providers:')));
    expect(yaml, isNot(contains('proxies:\n\n')));
    expect(yaml, contains('MATCH,MILI'));
  });

  test('a subscription keeps the app connection as the default route', () {
    final connection = MihomoConnection.of(
      const Profile(),
      const DeviceSettings(connectionType: 'worker'),
      worker: _worker,
      uuid: '11111111-2222-3333-4444-555555555555',
      random: Random(1),
    );
    final yaml = MihomoConfigBuilder.build(
      const [
        MihomoSubscription(id: 's1', name: 'sub', url: 'https://example.com/sub'),
      ],
      connection: connection,
    );

    expect(yaml, contains('proxy-providers:\n  mili_0:'));
    expect(yaml, contains('    proxies:\n      - "MILI-WORKER-1"'));
    expect(yaml.indexOf('- "MILI-WORKER-1"'), lessThan(yaml.indexOf('- DIRECT')));
  });
}
