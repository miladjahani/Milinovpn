import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/desktop/windows_engines.dart';
import 'package:mili_vpn/services/local_proxy.dart';
import 'package:mili_vpn/services/vpn_channel.dart';
import 'package:mili_vpn/state/app_state.dart';

AppState _stateWith(String engine, {VpnStatus status = VpnStatus.disconnected}) {
  final state = AppState();
  state.status = status;
  state.device = state.device.updated('engine', engine);
  return state;
}

void main() {
  group('AppState.activeProxyPort', () {
    test('is null while disconnected', () {
      final state = _stateWith('mihomo');
      addTearDown(state.dispose);
      expect(state.activeProxyPort, isNull);
    });

    test('uses Xray port 10808 for the Xray engine', () {
      final state = _stateWith('xray', status: VpnStatus.connected);
      addTearDown(state.dispose);
      expect(state.activeProxyPort, LocalProxy.port);
      expect(state.activeProxyPort, 10808);
    });

    test('uses Mihomo mixed port 7892 for the Mihomo engine', () {
      final state = _stateWith('mihomo', status: VpnStatus.connected);
      addTearDown(state.dispose);
      expect(state.activeProxyPort, WindowsEngines.mihomoMixedPort);
      expect(state.activeProxyPort, 7892);
    });
  });

  group('LocalProxy.proxyString', () {
    test('has no credentials without a LAN login', () {
      LocalProxy.credentials = null;
      expect(LocalProxy.proxyString, 'PROXY 127.0.0.1:10808');
    });

    test('percent-encodes a user and password with special characters', () {
      LocalProxy.credentials = (user: 'us er@x', pass: 'p:a/ss#1');
      addTearDown(() => LocalProxy.credentials = null);
      expect(
        LocalProxy.proxyString,
        'PROXY us%20er%40x:p%3Aa%2Fss%231@127.0.0.1:10808',
      );
    });
  });

  group('AppState.disconnect', () {
    test('resets the status even after the selected engine changed', () async {
      final state = _stateWith('xray', status: VpnStatus.connected);
      addTearDown(state.dispose);
      // The user switched the selector while the session carried on.
      state.device = state.device.updated('engine', 'mihomo');
      await state.disconnect();
      expect(state.status, VpnStatus.disconnected);
      expect(state.activeProxyPort, isNull);
    });
  });
}
