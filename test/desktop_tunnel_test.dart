import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/desktop/desktop_tunnel.dart';

void main() {
  // Point this at an Xray-core binary to run the tunnel tests:
  //   MILICONFIG_TEST_XRAY=/path/to/xray flutter test test/desktop_tunnel_test.dart
  final core = Platform.environment['MILICONFIG_TEST_XRAY'];

  group('desktop tunnel config', () {
    test('drops the Android TUN inbound and keeps the proxy inbound', () {
      final config = <String, dynamic>{
        'inbounds': [
          {
            'tag': 'tun',
            'protocol': 'tun',
            'settings': {'name': 'xray0'},
          },
          {'tag': 'mixed-in', 'protocol': 'mixed', 'port': 10808},
        ],
        'outbounds': [
          {'protocol': 'freedom'},
        ],
      };

      final tunneled = DesktopTunnel.tunnelConfig(config);
      final inbounds = tunneled['inbounds'] as List;
      expect(inbounds, hasLength(1));
      expect((inbounds.single as Map)['tag'], 'mixed-in');
      // The caller's config is left as it was.
      expect(config['inbounds'] as List, hasLength(2));
    });

    test('keeps everything else the config builder made', () {
      final config = <String, dynamic>{
        'log': {'loglevel': 'warning'},
        'dns': {
          'servers': ['1.1.1.1'],
        },
        'inbounds': [
          {'protocol': 'mixed', 'port': 10808},
        ],
        'outbounds': [
          {'protocol': 'vless', 'tag': 'proxy'},
        ],
        'routing': {'rules': <dynamic>[]},
      };

      final tunneled = DesktopTunnel.tunnelConfig(config);
      expect(tunneled['dns'], config['dns']);
      expect(tunneled['outbounds'], config['outbounds']);
      expect(tunneled['routing'], config['routing']);
    });
  });

  group('desktop tunnel process', () {
    test(
      'runs the core and carries traffic through its proxy',
      () async {
        DesktopTunnel.corePathOverride = core;
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) {
          request.response
            ..write('through-the-tunnel')
            ..close();
        });
        final tunnel = DesktopTunnel();
        addTearDown(() async {
          await tunnel.stop();
          await server.close(force: true);
        });

        await tunnel.start(<String, dynamic>{
          'log': {'loglevel': 'warning'},
          'inbounds': [
            {
              'tag': 'mixed-in',
              'listen': '127.0.0.1',
              'port': DesktopTunnel.proxyPort,
              'protocol': 'mixed',
              'settings': {'auth': 'noauth', 'udp': true},
            },
          ],
          'outbounds': [
            {'protocol': 'freedom'},
          ],
        });
        expect(tunnel.isRunning, isTrue);

        final client = HttpClient();
        client.findProxy =
            (_) => 'PROXY 127.0.0.1:${DesktopTunnel.proxyPort}';
        final response = await (await client
                .getUrl(Uri.parse('http://127.0.0.1:${server.port}/')))
            .close();
        final body = await response.transform(utf8.decoder).join();
        client.close();
        expect(response.statusCode, 200);
        expect(body, 'through-the-tunnel');

        await tunnel.stop();
        expect(tunnel.isRunning, isFalse);
      },
      skip: core == null
          ? 'Set MILICONFIG_TEST_XRAY to an Xray-core binary to run this test'
          : null,
    );
  });
}
