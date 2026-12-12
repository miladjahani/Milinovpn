import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/models/mihomo_profile.dart';
import 'package:mili_vpn/models/settings.dart';

void main() {
  test('Mihomo settings survive a JSON round trip', () {
    final settings = const DeviceSettings()
        .updated('mihomo.mode', 'global')
        .updated('mihomo.logLevel', 'info')
        .updated('mihomo.ipv6', false)
        .updated('mihomo.allowLan', true)
        .updated('mihomo.mixedPort', 7893)
        .updated('mihomo.testUrl', 'https://cp.cloudflare.com/generate_204');

    final restored = DeviceSettings.fromJson(settings.toJson());

    expect(restored.mihomoMode, 'global');
    expect(restored.mihomoLogLevel, 'info');
    expect(restored.mihomoIpv6, isFalse);
    expect(restored.mihomoAllowLan, isTrue);
    expect(restored.mihomoMixedPort, 7893);
    expect(restored.mihomoTestUrl, 'https://cp.cloudflare.com/generate_204');
  });

  test('unknown and out-of-range values fall back or clamp', () {
    final restored = DeviceSettings.fromJson({
      'mihomo': {
        'mode': 'chaos',
        'logLevel': 'verbose',
        'mixedPort': 80,
        'healthInterval': 1,
        'healthTimeout': 999999,
      },
    });
    expect(restored.mihomoMode, 'rule');
    expect(restored.mihomoLogLevel, 'warning');
    expect(restored.mihomoMixedPort, 1024);
    expect(restored.mihomoHealthInterval, 30);
    expect(restored.mihomoHealthTimeout, 60000);
  });

  test('the generated config uses the chosen settings', () {
    const subs = [MihomoSubscription(id: 'a', name: 'a', url: 'https://x/sub')];
    final yaml = MihomoConfigBuilder.build(
      subs,
      mixedPort: 7893,
      mode: 'global',
      logLevel: 'debug',
      ipv6: false,
      unifiedDelay: false,
      tcpConcurrent: false,
      allowLan: true,
      testUrlOverride: 'https://cp.cloudflare.com/generate_204',
      healthInterval: 120,
      healthTimeout: 3000,
      providerInterval: 3600,
    );

    expect(yaml, contains('mixed-port: 7893'));
    expect(yaml, contains('mode: global'));
    expect(yaml, contains('log-level: debug'));
    expect(yaml, contains('allow-lan: true'));
    expect(yaml, contains('ipv6: false'));
    expect(yaml, contains('unified-delay: false'));
    expect(yaml, contains('tcp-concurrent: false'));
    expect(yaml, contains('https://cp.cloudflare.com/generate_204'));
    expect(yaml, contains('interval: 120'));
    expect(yaml, contains('timeout: 3000'));
    expect(yaml, contains('interval: 3600'));
  });
}
