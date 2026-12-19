import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/models/settings.dart';
import 'package:mili_vpn/services/subscription_exporter.dart';

void main() {
  const uuid = '11111111-2222-4333-8444-555555555555';
  const worker = ActiveWorker(
    accountId: 'acc1',
    name: 'edge-1',
    type: WorkerType.worker,
    host: 'edge-1.example.workers.dev',
  );

  test('exports valid VLESS, Trojan, Shadowsocks, and XHTTP share URIs & Base64', () {
    final profile = Profile.defaults();

    for (final proto in const [
      'vless_ws',
      'vless_xhttp',
      'trojan_ws',
      'shadowsocks_ws',
    ]) {
      final device = DeviceSettings.fromJson({
        'connection': {'workerProtocol': proto},
      });
      final uris = SubscriptionExporter.buildShareUris(
        profile,
        device,
        worker: worker,
        uuid: uuid,
      );
      expect(uris, isNotEmpty, reason: 'proto=$proto');
      final b64 = SubscriptionExporter.buildBase64Subscription(
        profile,
        device,
        worker: worker,
        uuid: uuid,
      );
      expect(utf8.decode(base64Decode(b64)), uris.join('\n'));
    }
  });

  test('portable Clash YAML has zero local listeners or external-controller secrets', () {
    final profile = Profile.defaults();
    final device = DeviceSettings.fromJson({
      'connection': {'workerProtocol': 'trojan_ws'},
    });
    final yaml = SubscriptionExporter.buildPortableClashYaml(
      profile,
      device,
      worker: worker,
      uuid: uuid,
    );
    expect(yaml, contains('proxies:'));
    expect(yaml, contains('proxy-groups:'));
    expect(yaml, contains('rules:'));
    expect(yaml, isNot(contains('external-controller:')));
    expect(yaml, isNot(contains('listeners:')));
  });

  test('portable Sing-Box JSON is valid JSON with selector & outbounds', () {
    final profile = Profile.defaults();
    final device = DeviceSettings.fromJson({
      'connection': {'workerProtocol': 'shadowsocks_ws'},
    });
    final raw = SubscriptionExporter.buildPortableSingBoxJson(
      profile,
      device,
      worker: worker,
      uuid: uuid,
    );
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final outbounds = decoded['outbounds'] as List;
    expect(outbounds.any((o) => (o as Map)['type'] == 'shadowsocks'), isTrue);
    expect(outbounds.any((o) => (o as Map)['type'] == 'selector'), isTrue);
  });
}
