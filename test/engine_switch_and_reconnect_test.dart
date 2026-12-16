import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/models/mihomo_routes.dart';
import 'package:mili_vpn/services/mihomo_node_scorer.dart';
import 'package:mili_vpn/services/vpn_channel.dart';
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

Future<_TestState> _state() async {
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

  group('AppState.setEngine', () {
    test('clears session state and stores the new engine', () async {
      final state = await _state();
      state.device = state.device.updated('engine', 'xray');
      state.status = VpnStatus.connected;
      state.pingMs = 55;
      state.needsReconnect = true;

      await state.setEngine('mihomo');

      expect(state.engine, 'mihomo');
      expect(state.status, VpnStatus.disconnected);
      expect(state.pingMs, isNull);
      expect(state.myIps, isNull);
      expect(state.mihomoRouteIps, isEmpty);
      expect(state.needsReconnect, isFalse);
      expect(state.activeProxyPort, isNull);
    });

    test('switching back to xray also drops stale state', () async {
      final state = await _state();
      state.device = state.device.updated('engine', 'mihomo');
      state.status = VpnStatus.connected;
      state.pingMs = 12;
      state.needsReconnect = true;

      await state.setEngine('xray');

      expect(state.engine, 'xray');
      expect(state.status, VpnStatus.disconnected);
      expect(state.pingMs, isNull);
      expect(state.needsReconnect, isFalse);
    });

    test('an unknown engine is rejected', () async {
      final state = await _state();
      state.device = state.device.updated('engine', 'xray');
      await state.setEngine('bogus');
      expect(state.engine, 'xray');
    });
  });

  group('AppState.saveMihomoRoutes', () {
    test('a manual node change does not ask for a reconnect', () async {
      final state = await _state();
      state.device = state.device.updated('engine', 'mihomo');
      state.status = VpnStatus.connected;

      await state.saveMihomoRoutes(
        state.mihomoRoutes.update(
          'ai',
          (g) => g.copyWith(
            mode: MihomoRouteMode.manual,
            selected: 'Node A',
          ),
        ),
      );

      expect(state.mihomoRoutes.group('ai').selected, 'Node A');
      expect(state.needsReconnect, isFalse);
    });

    test('a structural change asks for a reconnect while connected', () async {
      final state = await _state();
      state.device = state.device.updated('engine', 'mihomo');
      state.status = VpnStatus.connected;

      await state.saveMihomoRoutes(
        state.mihomoRoutes.update('streaming', (g) => g.copyWith(enabled: false)),
      );
      expect(state.needsReconnect, isTrue);
    });

    test('a domain change is structural too', () async {
      final state = await _state();
      state.device = state.device.updated('engine', 'mihomo');
      state.status = VpnStatus.connected;

      await state.saveMihomoRoutes(
        state.mihomoRoutes.update(
          'dev',
          (g) => g.copyWith(domains: const ['example.com']),
        ),
      );
      expect(state.needsReconnect, isTrue);
    });
  });

  group('MihomoNodeScore.compute', () {
    test('stays inside 0..100', () {
      final low = MihomoNodeScore.compute(
        downloadMbps: 0,
        uploadMbps: 0,
        latencyMs: 0,
        jitterMs: 0,
        stability: 0,
      );
      final high = MihomoNodeScore.compute(
        downloadMbps: 500,
        uploadMbps: 500,
        latencyMs: 10,
        jitterMs: 0,
        stability: 1,
      );
      // 0 Mbps, 0 ms latency and 100% stability still gets the stability share.
      expect(low, inInclusiveRange(0, 100));
      expect(high, inInclusiveRange(95, 100));
    });

    test('ranks real throughput and stability above a low-ping slow node', () {
      final fast = MihomoNodeScore.compute(
        downloadMbps: 20,
        uploadMbps: 10,
        latencyMs: 180,
        jitterMs: 20,
        stability: 1,
      );
      final slow = MihomoNodeScore.compute(
        downloadMbps: 1,
        uploadMbps: 1,
        latencyMs: 40,
        jitterMs: 10,
        stability: 0.5,
      );
      expect(fast, greaterThan(slow));
      expect(fast, inInclusiveRange(0, 100));
      expect(slow, inInclusiveRange(0, 100));
    });
  });
}
