import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/models/mihomo_profile.dart';
import 'package:mili_vpn/models/mihomo_routes.dart';
import 'package:mili_vpn/models/settings.dart';
import 'package:mili_vpn/services/cloudflare_api.dart';
import 'package:mili_vpn/services/concord_config.dart';
import 'package:mili_vpn/services/mihomo_connection.dart';
import 'package:mili_vpn/services/scanner_channel.dart';
import 'package:mili_vpn/services/xray_config.dart';
import 'package:mili_vpn/ui/engine_capabilities.dart';

void main() {
  group('v4.5.0 Worker dualMode & version', () {
    test('CloudflareApi.encodeEnv includes dm: dual by default and workerVersion >= 4', () {
      expect(CloudflareApi.workerVersion, greaterThanOrEqualTo(4));
      final encoded = CloudflareApi.encodeEnv(
        uuid: '11111111-2222-3333-4444-555555555555',
        proxyIps: const ['1.2.3.4:443'],
        fallbackUrl: '',
      );
      final decoded = jsonDecode(utf8.decode(base64.decode(encoded))) as Map<String, dynamic>;
      expect(decoded['v'], 1);
      expect(decoded['dm'], 'dual');
      expect(decoded['pips'], ['1.2.3.4:443']);
    });
  });

  group('v4.5.0 Multi-Engine Routing, QUIC block & Bowel defaults', () {
    test('QUIC UDP:443 block is enabled by default in routing settings', () {
      const profile = Profile();
      expect(profile.routing.block.isOn('quic'), isTrue);
    });

    test('All 3 engines support Direct, Chain, Psiphon, and Tor exits', () {
      for (final engine in const ['xray', 'concord', 'mihomo']) {
        for (final exit in ExitNode.values) {
          expect(
            EngineCapabilities.supportsExit(engine, exit),
            isTrue,
            reason: '$engine should support ${exit.name}',
          );
        }
      }
    });

    test('MihomoRoutes.defaults emits Bowel category groups with auto-select default & failover', () {
      final yaml = ConcordConfigBuilder.build(const [], connection: const ConcordConnection(
        entries: [
          {'name': 'CONCORD-WORKER-1', 'type': 'vless', 'server': '104.18.10.20', 'port': 443},
        ],
        label: 'Worker',
      ));
      for (final cat in const ['AI', 'STREAMING', 'DEV', 'SOCIAL']) {
        expect(yaml, contains('name: MILI-$cat'));
        expect(yaml, contains('name: MILI-AUTO-$cat'));
        expect(yaml, contains('name: MILI-FAILOVER-$cat'));
      }
    });

    test('ConcordConfigBuilder emits QUIC REJECT and exit upstream listener for Psiphon/Tor', () {
      const conn = ConcordConnection(
        entries: [
          {'name': 'CONCORD-WARP-1', 'type': 'wireguard', 'server': '162.159.192.1', 'port': 2408},
        ],
        exits: [
          {'name': 'CONCORD-EXIT-PSIPHON', 'type': 'socks5', 'server': '127.0.0.1', 'port': 10829, 'udp': true},
        ],
        label: 'WARP',
        exitType: ExitNode.psiphon,
      );
      final yaml = ConcordConfigBuilder.build(const [], connection: conn);
      expect(yaml, contains('AND,((NETWORK,UDP),(DST-PORT,443)),REJECT'));
      expect(yaml, contains('mili-exit-upstream'));
      expect(yaml, contains('port: ${XrayConfigBuilder.exitUpstreamPort}'));
      expect(yaml, contains('proxy: ${ConcordConnection.entryGroup}'));
    });

    test('MihomoConfigBuilder emits QUIC REJECT and exit upstream listener for Tor', () {
      const conn = MihomoConnection(
        entries: [
          {'name': 'MIHOMO-WARP-1', 'type': 'wireguard', 'server': '162.159.192.1', 'port': 2408},
        ],
        exits: [
          {'name': 'MIHOMO-EXIT-TOR', 'type': 'socks5', 'server': '127.0.0.1', 'port': 10829, 'udp': false},
        ],
        label: 'WARP',
        exitType: ExitNode.tor,
      );
      final yaml = MihomoConfigBuilder.build(const [], connection: conn);
      expect(yaml, contains('AND,((NETWORK,UDP),(DST-PORT,443)),REJECT'));
      expect(yaml, contains('mili-exit-upstream'));
      expect(yaml, contains('port: ${XrayConfigBuilder.exitUpstreamPort}'));
      expect(yaml, contains('proxy: ${MihomoConnection.entryGroup}'));
    });
  });

  group('v4.5.0 Multi-Port & Packet-Loss Scanner Models', () {
    test('ScanResult parses port and lossPct cleanly', () {
      final r = ScanResult.fromJson({
        'ip': '104.18.10.20',
        'port': 8443,
        'httpMillis': 142.5,
        'lossPct': 25.0,
      });
      expect(r.ip, '104.18.10.20');
      expect(r.port, 8443);
      expect(r.httpMillis, 142.5);
      expect(r.lossPct, 25.0);
    });
  });
}
