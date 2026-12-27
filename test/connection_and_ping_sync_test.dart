import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/desktop/desktop_net.dart';
import 'package:mili_vpn/models/mihomo_profile.dart';
import 'package:mili_vpn/models/settings.dart';
import 'package:mili_vpn/services/concord_config.dart';
import 'package:mili_vpn/services/mihomo_connection.dart';
import 'package:mili_vpn/services/mihomo_controller.dart';
import 'package:mili_vpn/services/xray_config.dart';

const _primaryWorker = ActiveWorker(
  accountId: 'acc1',
  name: 'primary',
  type: WorkerType.workers,
  host: 'primary.example.workers.dev',
);

const _pagesWorker = ActiveWorker(
  accountId: 'acc1',
  name: 'pages',
  type: WorkerType.pages,
  host: 'mili-pages.pages.dev',
);

const _chainA = ChainProxy(
  id: 'chain-a',
  name: 'Germany A',
  link: 'vless://11111111-2222-3333-4444-555555555555@1.1.1.1:443'
      '?type=ws&security=tls&sni=a.example.com&path=%2Fws#GermanyA',
);

const _chainB = ChainProxy(
  id: 'chain-b',
  name: 'Finland B',
  link: 'vless://22222222-2222-3333-4444-555555555555@2.2.2.2:443'
      '?type=ws&security=tls&sni=b.example.com&path=%2Fws#FinlandB',
);

void main() {
  group('Ping probe URLs', () {
    test('prioritize plain HTTP 204 over HTTPS to avoid double-TLS latency inflation', () {
      expect(DesktopNet.probeUrls.first, startsWith('http://'));
      expect(XrayConfigBuilder.probeUrl, startsWith('http://'));
      expect(MihomoConfigBuilder.testUrl, startsWith('http://'));
      expect(MihomoController.testUrl, startsWith('http://'));
    });
  });

  group('Mihomo node & worker/pages sync', () {
    test('Node mode with overrideNode puts selected node first and binds MILI directly to it', () {
      final conn = MihomoConnection.of(
        const Profile(chains: [_chainA, _chainB]),
        const DeviceSettings(connectionType: 'node'),
        overrideNode: _chainB,
      );
      expect(conn.preferFirstActive, isTrue);
      expect(conn.entries.first['name'], 'MILI-NODE-1');
      expect(conn.entries.first['server'], '2.2.2.2');
      expect(conn.entries[1]['server'], '1.1.1.1');

      final yaml = MihomoConfigBuilder.build(
        const [
          MihomoSubscription(
            id: 's1',
            name: 'Sub',
            url: 'https://example.com/sub',
          ),
        ],
        connection: conn,
      );
      final idxNode1 = yaml.indexOf('- "MILI-NODE-1"');
      final idxAuto = yaml.indexOf('- "MILI-AUTO"');
      expect(idxNode1, greaterThan(0));
      expect(idxAuto, greaterThan(idxNode1));
    });

    test('Worker mode keeps each extra Worker/Pages own Host and lowercase SNI and prioritizes MILI-ACTIVE', () {
      final conn = MihomoConnection.of(
        const Profile(),
        const DeviceSettings(connectionType: 'worker'),
        worker: _primaryWorker,
        extraWorkers: const [_primaryWorker, _pagesWorker],
        uuid: '11111111-2222-3333-4444-555555555555',
        random: Random(1),
      );
      final pagesProxy = conn.entries.firstWhere(
        (p) => p['server'] == 'mili-pages.pages.dev',
      );
      expect(pagesProxy['servername'], 'mili-pages.pages.dev');
      expect((pagesProxy['ws-opts'] as Map)['headers'], {'Host': 'mili-pages.pages.dev'});

      final yaml = MihomoConfigBuilder.build(
        const [
          MihomoSubscription(
            id: 's1',
            name: 'Sub',
            url: 'https://example.com/sub',
          ),
        ],
        connection: conn,
      );
      final idxActive = yaml.indexOf('- "MILI-ACTIVE"');
      final idxAuto = yaml.indexOf('- "MILI-AUTO"');
      expect(idxActive, greaterThan(0));
      expect(idxAuto, greaterThan(idxActive));
    });
  });

  group('Concord node & worker/pages sync', () {
    test('defaults concordEch to false for compatibility', () {
      const defaults = DeviceSettings();
      expect(defaults.concordEch, isFalse);
    });

    test('Node mode with overrideNode puts CONCORD-NODE-1 directly first in MILI ahead of MILI-SMART', () {
      final conn = ConcordConnection.of(
        const Profile(chains: [_chainA, _chainB]),
        const DeviceSettings(engine: 'concord', connectionType: 'node'),
        overrideNode: _chainB,
        nativeConcord: true,
      );
      expect(conn.preferFirstActive, isTrue);
      expect(conn.entries.first['name'], 'CONCORD-NODE-1');
      expect(conn.entries.first['server'], '2.2.2.2');

      final yaml = ConcordConfigBuilder.build(
        const [
          MihomoSubscription(
            id: 's1',
            name: 'Sub',
            url: 'https://example.com/sub',
          ),
        ],
        connection: conn,
        nativeConcord: true,
      );
      final idxNode1 = yaml.indexOf('- "CONCORD-NODE-1"');
      final idxSmart = yaml.indexOf('- "MILI-SMART"');
      expect(idxNode1, greaterThan(0));
      expect(idxSmart, greaterThan(idxNode1));
    });

    test('Worker mode keeps each extra Worker/Pages own Host and lowercase SNI and prioritizes MILI-ACTIVE', () {
      final conn = ConcordConnection.of(
        const Profile(),
        const DeviceSettings(engine: 'concord', connectionType: 'worker'),
        worker: _primaryWorker,
        extraWorkers: const [_primaryWorker, _pagesWorker],
        uuid: '11111111-2222-3333-4444-555555555555',
        nativeConcord: true,
        random: Random(1),
      );
      final pagesProxy = conn.entries.firstWhere(
        (p) => p['server'] == 'mili-pages.pages.dev',
      );
      expect(pagesProxy['servername'], 'mili-pages.pages.dev');
      expect((pagesProxy['ws-opts'] as Map)['headers'], {'Host': 'mili-pages.pages.dev'});

      final yaml = ConcordConfigBuilder.build(
        const [
          MihomoSubscription(
            id: 's1',
            name: 'Sub',
            url: 'https://example.com/sub',
          ),
        ],
        connection: conn,
        nativeConcord: true,
      );
      final idxActive = yaml.indexOf('- "MILI-ACTIVE"');
      final idxSmart = yaml.indexOf('- "MILI-SMART"');
      expect(idxActive, greaterThan(0));
      expect(idxSmart, greaterThan(idxActive));
    });
  });
}
