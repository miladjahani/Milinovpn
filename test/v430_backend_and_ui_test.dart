import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/models/settings.dart';
import 'package:mili_vpn/services/concord_config.dart';
import 'package:mili_vpn/services/mihomo_connection.dart';
import 'package:mili_vpn/services/xray_config.dart';
import 'package:mili_vpn/ui/engine_capabilities.dart';
import 'package:mili_vpn/ui/staggered_bento_grid.dart';

void main() {
  const worker = ActiveWorker(
    accountId: 'acc1',
    name: 'worker1',
    host: 'MyWorker.Edge.workers.dev',
    type: WorkerType.workers,
  );
  const uuid = '11111111-2222-3333-4444-555555555555';

  group('v4.3.0 Handshake-safe TLS & Clean IP × Proxy IP Node Generation', () {
    test('Concord emits alpn http/1.1, lowercase SNI, and multiplies Clean IPs × Proxy IPs', () {
      const profile = Profile(
        vless: VlessSettings(
          cleanIps: ['104.17.147.22', '104.17.148.22'],
          proxyIps: ['1.2.3.4:443', '5.6.7.8:443'],
          ports: [443],
        ),
      );
      const device = DeviceSettings(
        engine: 'concord',
        connectionType: 'worker',
        workerProtocol: 'vless_ws',
      );

      final conn = ConcordConnection.of(
        profile,
        device,
        worker: worker,
        uuid: uuid,
        nativeConcord: false,
        random: Random(7),
      );

      // 3 addresses (2 clean IPs + domain) × 2 proxy IPs = 6 nodes
      expect(conn.entries.length, 6);
      expect(conn.entries.first['server'], '104.17.147.22');
      expect(conn.entries.first['servername'], 'myworker.edge.workers.dev');
      expect(conn.entries.first['alpn'], ['http/1.1']);
      final wsOpts = conn.entries.first['ws-opts'] as Map<String, Object?>;
      expect('${wsOpts['path']}', contains('proxyip=1.2.3.4%3A443'));
    });

    test('Mihomo emits alpn http/1.1, lowercase SNI, and multiplies Clean IPs × Proxy IPs', () {
      const profile = Profile(
        vless: VlessSettings(
          cleanIps: ['104.17.147.22'],
          proxyIps: ['9.9.9.9:443', '8.8.4.4:443'],
          ports: [443],
        ),
      );
      const device = DeviceSettings(
        engine: 'mihomo',
        connectionType: 'worker',
        workerProtocol: 'trojan_ws',
      );

      final conn = MihomoConnection.of(
        profile,
        device,
        worker: worker,
        uuid: uuid,
        random: Random(7),
      );

      // 2 addresses (1 clean IP + domain) × 2 proxy IPs = 4 nodes
      expect(conn.entries.length, 4);
      expect(conn.entries.first['type'], 'trojan');
      expect(conn.entries.first['server'], '104.17.147.22');
      expect(conn.entries.first['sni'], 'myworker.edge.workers.dev');
      expect(conn.entries.first['alpn'], ['http/1.1']);
      final wsOpts = conn.entries.first['ws-opts'] as Map<String, Object?>;
      expect('${wsOpts['path']}', contains('proxyip=9.9.9.9%3A443'));
    });

    test('Xray prioritizes Clean IPs before domain and encodes proxyip per outbound', () async {
      const profile = Profile(
        vless: VlessSettings(
          cleanIps: ['104.17.147.22'],
          proxyIps: ['1.2.3.4:443', '5.6.7.8:443'],
          ports: [443],
        ),
      );
      const device = DeviceSettings(
        engine: 'xray',
        connectionType: 'worker',
        workerProtocol: 'vless_ws',
      );

      final build = await XrayConfigBuilder(
        profile,
        device,
        worker: worker,
        uuid: uuid,
        random: Random(7),
      ).build(ConnectionMode.worker);

      final outbounds = (build.config['outbounds'] as List)
          .cast<Map<String, dynamic>>()
          .where((o) => '${o['tag']}'.startsWith('proxy-'))
          .toList();

      expect(outbounds.length, 4);
      expect(outbounds.first['settings']['address'], '104.17.147.22');
      expect(
        outbounds.first['streamSettings']['wsSettings']['path'],
        contains('proxyip=1.2.3.4%3A443'),
      );
    });

    test('EngineCapabilities gates exits accurately across cores', () {
      expect(EngineCapabilities.supportsExit('xray', ExitNode.psiphon), isTrue);
      expect(EngineCapabilities.supportsExit('xray', ExitNode.tor), isTrue);
      expect(EngineCapabilities.supportsExit('concord', ExitNode.worker), isTrue);
      expect(EngineCapabilities.supportsExit('concord', ExitNode.chain), isTrue);
      expect(EngineCapabilities.supportsExit('concord', ExitNode.psiphon), isFalse);
      expect(EngineCapabilities.supportsExit('mihomo', ExitNode.tor), isFalse);
    });
  });

  group('v4.3.0 MiliSlideToConnectBar latching toggle', () {
    Widget wrap(Widget child, {TextDirection dir = TextDirection.rtl}) {
      return MaterialApp(
        theme: ThemeData.dark(),
        home: Directionality(
          textDirection: dir,
          child: Scaffold(
            body: Center(
              child: SizedBox(width: 300, child: child),
            ),
          ),
        ),
      );
    }

    testWidgets('contains zero Text widgets and latches LEFT in RTL when connected', (tester) async {
      var toggles = 0;
      await tester.pumpWidget(
        wrap(
          MiliSlideToConnectBar(
            connected: false,
            busy: false,
            onToggle: () => toggles++,
          ),
          dir: TextDirection.rtl,
        ),
      );

      // Zero text inside the slide bar!
      expect(find.descendant(of: find.byType(MiliSlideToConnectBar), matching: find.byType(Text)), findsNothing);

      final offCenter = tester.getCenter(find.byType(Icon).last);
      final barCenter = tester.getCenter(find.byType(MiliSlideToConnectBar));
      // In RTL, disconnected thumb rests on the RIGHT side
      expect(offCenter.dx, greaterThan(barCenter.dx));

      // Tap triggers toggle
      await tester.tap(find.byType(MiliSlideToConnectBar));
      expect(toggles, 1);

      // Re-render as connected: thumb latches on the LEFT side in RTL
      await tester.pumpWidget(
        wrap(
          MiliSlideToConnectBar(
            connected: true,
            busy: false,
            onToggle: () => toggles++,
          ),
          dir: TextDirection.rtl,
        ),
      );
      await tester.pumpAndSettle();

      final onCenter = tester.getCenter(find.byIcon(Icons.power_settings_new_rounded));
      expect(onCenter.dx, lessThan(barCenter.dx));
    });

    testWidgets('latches RIGHT in LTR when connected', (tester) async {
      await tester.pumpWidget(
        wrap(
          MiliSlideToConnectBar(
            connected: false,
            busy: false,
            onToggle: () {},
          ),
          dir: TextDirection.ltr,
        ),
      );

      final barCenter = tester.getCenter(find.byType(MiliSlideToConnectBar));
      final offCenter = tester.getCenter(find.byIcon(Icons.keyboard_double_arrow_right_rounded));
      // In LTR, disconnected thumb rests on the LEFT side
      expect(offCenter.dx, lessThan(barCenter.dx));

      await tester.pumpWidget(
        wrap(
          MiliSlideToConnectBar(
            connected: true,
            busy: false,
            onToggle: () {},
          ),
          dir: TextDirection.ltr,
        ),
      );
      await tester.pumpAndSettle();

      final onCenter = tester.getCenter(find.byIcon(Icons.power_settings_new_rounded));
      // In LTR, connected thumb latches on the RIGHT side
      expect(onCenter.dx, greaterThan(barCenter.dx));
    });
  });
}
