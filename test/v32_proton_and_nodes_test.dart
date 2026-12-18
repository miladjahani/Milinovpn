import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/services/mili_live_scanner.dart';
import 'package:mili_vpn/services/proton.dart';
import 'package:mili_vpn/services/xray_config.dart';
import 'package:mili_vpn/ui/country_flag.dart';
import 'package:mili_vpn/ui/engine_capabilities.dart';

void main() {
  group('CountryFlagBadge text & emoji parsing', () {
    test('detects ISO codes from country names, IATA codes, and flag emojis', () {
      expect(CountryFlagBadge.guessFromText('DE'), 'DE');
      expect(CountryFlagBadge.guessFromText('Germany · Frankfurt'), 'DE');
      expect(CountryFlagBadge.guessFromText('سرور آلمان ۱'), 'DE');
      expect(CountryFlagBadge.guessFromText('Netherlands'), 'NL');
      expect(CountryFlagBadge.guessFromText('MILICONFIG | FRA-01'), 'DE');
      expect(CountryFlagBadge.guessFromText('Auto AMS Edge'), 'NL');
      expect(CountryFlagBadge.guessFromText('🇩🇪 DE-Free#4'), 'DE');
      expect(CountryFlagBadge.guessFromText('🇫🇮 Helsinki-02'), 'FI');
      expect(CountryFlagBadge.guessFromText('US-FREE#12'), 'US');
      expect(CountryFlagBadge.guessFromText('Unknown Node 99'), isNull);
    });

    test('strips Unicode flag emojis while preserving clean remark text', () {
      expect(
        CountryFlagBadge.stripFlagEmojis('🇩🇪 Germany #1'),
        'Germany #1',
      );
      expect(
        CountryFlagBadge.stripFlagEmojis('🇳🇱   Amsterdam   Fast'),
        'Amsterdam Fast',
      );
      expect(
        CountryFlagBadge.stripFlagEmojis('MiliConfig Node'),
        'MiliConfig Node',
      );
    });
  });

  group('Proton real verification batch', () {
    test('deduplicates hosts, invokes progress, and records reachability', () async {
      final progress = <(int, int)>[];
      final results = await verifyProtonHostsBatch(
        ['nl-01.protonvpn.net', 'de-01.protonvpn.net', 'nl-01.protonvpn.net', ''],
        concurrency: 2,
        onProgress: (done, total) => progress.add((done, total)),
        verifier: (host) async {
          if (host.startsWith('nl-')) {
            return ProtonVerifyResult(
              host: host,
              reachable: true,
              latencyMs: 68,
              verifiedPort: 443,
            );
          }
          return ProtonVerifyResult(
            host: host,
            reachable: false,
            error: 'timeout',
          );
        },
      );

      expect(results.length, 2);
      expect(results['nl-01.protonvpn.net']?.reachable, isTrue);
      expect(results['nl-01.protonvpn.net']?.latencyMs, 68);
      expect(results['de-01.protonvpn.net']?.reachable, isFalse);
      expect(progress.length, 2);
      expect(progress.last, (2, 2));
    });
  });

  group('Proton combo mode engine gating', () {
    test('Xray supports all Proton direct and chained combo modes', () {
      for (final mode in [
        ConnectionMode.node,
        ConnectionMode.worker,
        ConnectionMode.warp,
        ConnectionMode.masque,
        ConnectionMode.serverless,
      ]) {
        expect(
          EngineCapabilities.supportsMode('xray', mode, isAndroid: true),
          isTrue,
        );
      }
    });

    test('Concord and Mihomo support Direct, Worker, and WARP combos on Android', () {
      for (final engine in ['concord', 'mihomo']) {
        expect(
          EngineCapabilities.supportsMode(engine, ConnectionMode.node, isAndroid: true),
          isTrue,
        );
        expect(
          EngineCapabilities.supportsMode(engine, ConnectionMode.worker, isAndroid: true),
          isTrue,
        );
        expect(
          EngineCapabilities.supportsMode(engine, ConnectionMode.warp, isAndroid: true),
          isTrue,
        );
        expect(
          EngineCapabilities.supportsMode(engine, ConnectionMode.masque, isAndroid: true),
          isFalse,
        );
        expect(
          EngineCapabilities.supportsMode(engine, ConnectionMode.serverless, isAndroid: true),
          isFalse,
        );
      }
      // Desktop Concord supports MASQUE too.
      expect(
        EngineCapabilities.supportsMode('concord', ConnectionMode.masque, isAndroid: false),
        isTrue,
      );
    });
  });

  group('MiliLiveScanner packet loss & TLS clean tunnel scoring', () {
    test('verified clean TLS edge with 0% loss outranks high-loss unverified IP', () {
      const cleanEdge = MiliScanResult(
        ip: '104.16.10.1',
        country: 'DE',
        port: 443,
        pingMs: 85,
        jitterMs: 6,
        stability: 1.0,
        packetLossPct: 0,
        tlsVerified: true,
        colo: 'FRA',
        mbps: 18.0,
      );
      const lossyEdge = MiliScanResult(
        ip: '104.16.10.2',
        country: 'DE',
        port: 443,
        pingMs: 65,
        jitterMs: 45,
        stability: 0.5,
        packetLossPct: 50,
        tlsVerified: false,
        mbps: 18.0,
      );
      expect(cleanEdge.score, greaterThan(lossyEdge.score));
      final ranked = rankScanResults([lossyEdge, cleanEdge]);
      expect(ranked.first.ip, '104.16.10.1');
    });

    test('upload throughput improves composite quality score', () {
      final lowUp = computeQualityScore(
        pingMs: 90,
        jitterMs: 8,
        stability: 1.0,
        packetLossPct: 0,
        tlsVerified: true,
        mbps: 20.0,
        uploadMbps: 1.0,
      );
      final highUp = computeQualityScore(
        pingMs: 90,
        jitterMs: 8,
        stability: 1.0,
        packetLossPct: 0,
        tlsVerified: true,
        mbps: 20.0,
        uploadMbps: 18.0,
      );
      expect(highUp, greaterThan(lowUp));
    });
  });
}
