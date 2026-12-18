import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/models/mihomo_profile.dart';
import 'package:mili_vpn/models/settings.dart';
import 'package:mili_vpn/services/concord_config.dart';
import 'package:mili_vpn/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestState extends AppState {
  @override
  Future<void> refreshUsage() async {}

  @override
  Future<void> refreshLanIp() async {}

  @override
  Future<void> refreshMyIps() async {}
}

Future<_TestState> _makeState() async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  for (final name in const ['miliconfig/state', 'miliconfig/mihomoState']) {
    messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
  }
  addTearDown(() {
    for (final name in const ['miliconfig/state', 'miliconfig/mihomoState']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), null);
    }
  });
  final state = _TestState();
  await state.init();
  addTearDown(state.dispose);
  return state;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeviceSettings Concord', () {
    test('accepts concord engine and round-trips all concord settings', () {
      const defaults = DeviceSettings();
      expect(defaults.concordMode, 'rule');
      expect(defaults.concordTunStack, 'mixed');
      expect(defaults.concordCongestionControl, 'bbr');
      expect(defaults.concordSmartGroup, isTrue);
      expect(defaults.concordInheritXray, isTrue);
      expect(defaults.concordMixedPort, 7898);

      final updated = defaults
          .updated('engine', 'concord')
          .updated('concord.mode', 'global')
          .updated('concord.tunStack', 'system')
          .updated('concord.congestionControl', 'cubic')
          .updated('concord.smartGroup', false)
          .updated('concord.ech', false)
          .updated('concord.inheritXray', false)
          .updated('concord.mixedPort', 8899);

      final roundTripped = DeviceSettings.fromJson(updated.toJson());
      expect(roundTripped.engine, 'concord');
      expect(roundTripped.concordMode, 'global');
      expect(roundTripped.concordTunStack, 'system');
      expect(roundTripped.concordCongestionControl, 'cubic');
      expect(roundTripped.concordSmartGroup, isFalse);
      expect(roundTripped.concordEch, isFalse);
      expect(roundTripped.concordInheritXray, isFalse);
      expect(roundTripped.concordMixedPort, 8899);
    });

    test('clamps invalid concord ports and rejects unknown congestion values', () {
      final parsed = DeviceSettings.fromJson({
        'engine': 'concord',
        'concord': {
          'mixedPort': 80,
          'congestionControl': 'unknown',
          'tunStack': 'bad',
        },
      });
      expect(parsed.concordMixedPort, 1024);
      expect(parsed.concordCongestionControl, 'bbr');
      expect(parsed.concordTunStack, 'mixed');
    });
  });

  group('ConcordConnection & ConcordConfigBuilder', () {
    test('builds native XHTTP + ECH worker on desktop and WS fallback on Android', () {
      const profile = Profile();
      const device = DeviceSettings(
        engine: 'concord',
        connectionType: 'worker',
        workerProtocol: 'vless_xhttp',
        concordEch: true,
      );
      const worker = ActiveWorker(
        accountId: 'acc1',
        name: 'mili',
        type: WorkerType.workers,
        host: 'edge.example.com',
      );

      final desktop = ConcordConnection.of(
        profile,
        device,
        worker: worker,
        uuid: '11111111-1111-1111-1111-111111111111',
        nativeConcord: true,
        random: Random(1),
      );
      expect(desktop.entries.first['network'], 'xhttp');
      expect(desktop.entries.first['ech'], isTrue);

      final android = ConcordConnection.of(
        profile,
        device,
        worker: worker,
        uuid: '11111111-1111-1111-1111-111111111111',
        nativeConcord: false,
        random: Random(1),
      );
      expect(android.entries.first['network'], 'ws');
      expect(android.entries.first.containsKey('ech'), isFalse);
    });

    test('parses combined protocols: TUIC, AnyTLS, AmneziaWG, Snell, Naive, SSH', () {
      final tuic = ConcordConnection.parseChainProxy(
        const ChainProxy(
          id: '1',
          name: 'TUIC',
          link:
              'tuic://11111111-1111-1111-1111-111111111111:pass@tuic.example.com:8443?congestion_control=bbr&sni=tuic.example.com',
        ),
        'NODE',
        1,
      );
      expect(tuic?['type'], 'tuic');
      expect(tuic?['congestion-controller'], 'bbr');

      final anytls = ConcordConnection.parseChainProxy(
        const ChainProxy(
          id: '2',
          name: 'AnyTLS',
          link: 'anytls://secret@any.example.com:443?sni=any.example.com&fp=chrome',
        ),
        'NODE',
        2,
      );
      expect(anytls?['type'], 'anytls');
      expect(anytls?['password'], 'secret');

      final awg = ConcordConnection.parseChainProxy(
        const ChainProxy(
          id: '3',
          name: 'AWG',
          link:
              'wireguard://priv@162.159.192.1:2408?publickey=pub&address=172.16.0.2/32&jc=4&jmin=40&jmax=70',
        ),
        'NODE',
        3,
        nativeConcord: true,
      );
      expect(awg?['type'], 'wireguard');
      expect(awg?['amnezia-wg-option'], isA<Map>());

      final snell = ConcordConnection.parseChainProxy(
        const ChainProxy(
          id: '4',
          name: 'Snell',
          link: 'snell://mypsk@snell.example.com:1443?version=4&obfs=tls',
        ),
        'NODE',
        4,
      );
      expect(snell?['type'], 'snell');
      expect(snell?['version'], 4);

      final naive = ConcordConnection.parseChainProxy(
        const ChainProxy(
          id: '5',
          name: 'Naive',
          link: 'naive+https://user:pass@naive.example.com:443',
        ),
        'NODE',
        5,
      );
      expect(naive?['type'], 'naive');
      expect(naive?['username'], 'user');

      final ssh = ConcordConnection.parseChainProxy(
        const ChainProxy(
          id: '6',
          name: 'SSH',
          link: 'ssh://root:pw@ssh.example.com:22',
        ),
        'NODE',
        6,
      );
      expect(ssh?['type'], 'ssh');
      expect(ssh?['port'], 22);
    });

    test('inherits Xray DNS & routing rules when inheritXray is enabled', () {
      final profile = const Profile()
          .updated('routing.bypass.presets.iran', true)
          .updated('routing.block.presets.ads', true)
          .updated('general.antiSanctionDns', '178.22.122.100');

      const subs = [
        MihomoSubscription(
          id: 'c1',
          name: 'Sub 1',
          url: 'https://sub.example.com/clash.yaml',
        ),
      ];

      final yamlOn = ConcordConfigBuilder.build(
        subs,
        xrayProfile: profile,
        inheritXray: true,
        desktopTun: true,
        nativeConcord: true,
        smartGroup: true,
        congestionControl: 'bbr',
      );
      expect(yamlOn, contains('178.22.122.100'));
      expect(yamlOn, contains('GEOIP,IR,DIRECT'));
      expect(yamlOn, contains('GEOSITE,category-ads-all,REJECT'));
      expect(yamlOn, contains('type: smart'));
      expect(yamlOn, contains('congestion-control: bbr'));

      final yamlOff = ConcordConfigBuilder.build(
        subs,
        xrayProfile: profile,
        inheritXray: false,
        desktopTun: false,
        nativeConcord: false,
        smartGroup: true,
      );
      expect(yamlOff, isNot(contains('GEOIP,IR,DIRECT')));
      expect(yamlOff, isNot(contains('type: smart')));
      expect(yamlOff, contains('type: url-test'));
    });
  });

  group('AppState 3-engine & instant subscription deletion', () {
    test('switches cleanly across xray, mihomo and concord and deletes subs instantly', () async {
      final state = await _makeState();

      await state.setEngine('concord');
      expect(state.engine, 'concord');
      expect(state.isConcord, isTrue);
      expect(state.isClashLike, isTrue);

      await state.saveConcordSubscriptions(const [
        MihomoSubscription(id: 'a', name: 'A', url: 'https://a.example/sub'),
        MihomoSubscription(id: 'b', name: 'B', url: 'https://b.example/sub'),
      ]);
      expect(state.concordSubscriptions.length, 2);

      // Instant deletion removes the target immediately
      await state.removeConcordSubscription('a');
      expect(state.concordSubscriptions.map((s) => s.id).toList(), ['b']);

      await state.setEngine('xray');
      expect(state.engine, 'xray');
      expect(state.isConcord, isFalse);
      expect(state.isMihomo, isFalse);
    });
  });
}
