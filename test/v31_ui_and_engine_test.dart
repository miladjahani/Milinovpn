import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/models/settings.dart';
import 'package:mili_vpn/services/concord_config.dart';
import 'package:mili_vpn/services/xray_config.dart';
import 'package:mili_vpn/ui/country_flag.dart';
import 'package:mili_vpn/ui/engine_capabilities.dart';
import 'package:mili_vpn/ui/ip_route_map.dart';

void main() {
  group('WireGuard dual-stack CIDR parsing (v3.1.0 crash fix)', () {
    test('splits comma-separated IPv4 and IPv6 into ip and ipv6 fields', () {
      const wgUri =
          'wireguard://privKey123@162.159.192.1:2408'
          '?publickey=pubKey456'
          '&address=10.2.0.2/32,2a07:b944::2:2/128'
          '&mtu=1280#WG-Dual';

      final parsed = ConcordConnection.parseChainProxy(
        const ChainProxy(id: '1', name: 'WG-Dual', link: wgUri),
        'CHAIN',
        1,
        nativeConcord: false,
      );
      expect(parsed, isNotNull);
      expect(parsed!['type'], 'wireguard');
      expect(parsed['ip'], '10.2.0.2/32');
      expect(parsed['ipv6'], '2a07:b944::2:2/128');
      expect(parsed['public-key'], 'pubKey456');
      expect(parsed['mtu'], 1280);
    });

    test('handles single IPv4 WireGuard address without setting ipv6', () {
      const wgUri =
          'wireguard://privKey@1.2.3.4:51820'
          '?publicKey=pubKey&address=10.0.0.2/32#WG-V4';

      final parsed = ConcordConnection.parseChainProxy(
        const ChainProxy(id: '2', name: 'WG-V4', link: wgUri),
        'CHAIN',
        2,
        nativeConcord: true,
      );
      expect(parsed, isNotNull);
      expect(parsed!['ip'], '10.0.0.2/32');
      expect(parsed.containsKey('ipv6'), isFalse);
      expect(parsed['public-key'], 'pubKey');
    });
  });

  group('EngineCapabilities gating', () {
    test('Android Concord disables MASQUE, Tor, Psiphon, and Serverless', () {
      expect(
        EngineCapabilities.supportsMode(
          'concord',
          ConnectionMode.worker,
          isAndroid: true,
        ),
        isTrue,
      );
      expect(
        EngineCapabilities.supportsMode(
          'concord',
          ConnectionMode.node,
          isAndroid: true,
        ),
        isTrue,
      );
      expect(
        EngineCapabilities.supportsMode(
          'concord',
          ConnectionMode.masque,
          isAndroid: true,
        ),
        isFalse,
      );
      expect(
        EngineCapabilities.supportsMode(
          'concord',
          ConnectionMode.tor,
          isAndroid: true,
        ),
        isFalse,
      );
      expect(
        EngineCapabilities.supportsMode(
          'concord',
          ConnectionMode.masque,
          isAndroid: false,
        ),
        isTrue,
      );
    });

    test('Settings & dashboard cards gate Xray-only and Concord-only items', () {
      expect(EngineCapabilities.supportsSetting('xray', 'fragments'), isTrue);
      expect(EngineCapabilities.supportsSetting('concord', 'fragments'), isFalse);
      expect(EngineCapabilities.supportsSetting('mihomo', 'tor'), isFalse);
      expect(EngineCapabilities.supportsSetting('concord', 'concord_subs'), isTrue);
      expect(EngineCapabilities.supportsSetting('xray', 'concord_subs'), isFalse);
      expect(EngineCapabilities.supportsDashboardCard('concord', 'noises'), isFalse);
      expect(EngineCapabilities.supportsDashboardCard('xray', 'noises'), isTrue);
    });
  });

  group('IpRouteMap multi-location merging', () {
    test('merges same-country routes and keeps distinct exit countries separate', () {
      final pins = IpRouteMap.mergeDestinations(
        primaryColor: const Color(0xFF10B981),
        destinations: const [
          RouteDestination(
            id: 'global',
            routeLabel: 'Global',
            countryCode: 'NL',
            city: 'Amsterdam',
          ),
          RouteDestination(
            id: 'ai',
            routeLabel: 'AI',
            countryCode: 'DE',
            city: 'Frankfurt',
          ),
          RouteDestination(
            id: 'streaming',
            routeLabel: 'Streaming',
            countryCode: 'DE',
            city: 'Dreieich',
          ),
          RouteDestination(
            id: 'dev',
            routeLabel: 'Dev',
            countryCode: 'NL',
            city: 'Amsterdam',
          ),
          RouteDestination(
            id: 'social',
            routeLabel: 'Social',
            countryCode: 'DE',
            city: 'Frankfurt',
          ),
        ],
      );

      expect(pins.length, 2);
      final nlPin = pins.firstWhere((p) => p.countryCode == 'NL');
      final dePin = pins.firstWhere((p) => p.countryCode == 'DE');
      expect(nlPin.routeLabels, containsAll(['Global', 'Dev']));
      expect(dePin.routeLabels, containsAll(['AI', 'Streaming', 'Social']));
      expect(nlPin.isPrimary, isTrue);
    });
  });

  group('CountryFlagBadge vector flags', () {
    test('normalizes ISO codes and supports common exit countries', () {
      expect(CountryFlagBadge.normalize(' de '), 'DE');
      expect(CountryFlagBadge.normalize('nl'), 'NL');
      expect(CountryFlagBadge.normalize(''), '');
      expect(CountryFlagBadge.normalize('123'), '');
      for (final cc in const ['DE', 'NL', 'US', 'GB', 'FR', 'FI', 'IR', 'TR', 'AE', 'SG', 'JP']) {
        expect(CountryFlagBadge.hasVectorFlag(cc), isTrue);
      }
    });
  });
}
