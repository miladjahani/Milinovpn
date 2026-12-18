import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/services/mili_live_scanner.dart';
import 'package:mili_vpn/ui/ip_route_map.dart';

void main() {
  group('MiliLiveScanner composite scoring', () {
    test('scores high-speed low-ping low-jitter stable edge as S grade', () {
      const top = MiliScanResult(
        ip: '104.16.1.1',
        country: 'US',
        port: 443,
        pingMs: 38,
        jitterMs: 3,
        stability: 1.0,
        mbps: 38.0,
      );
      expect(top.score, greaterThanOrEqualTo(90));
      expect(top.grade, 'S');
    });

    test('penalizes high jitter and poor stability', () {
      const stable = MiliScanResult(
        ip: '1.1.1.1',
        country: 'DE',
        port: 443,
        pingMs: 80,
        jitterMs: 4,
        stability: 1.0,
      );
      const jittery = MiliScanResult(
        ip: '1.1.1.2',
        country: 'DE',
        port: 443,
        pingMs: 75,
        jitterMs: 95,
        stability: 0.33,
      );
      expect(stable.score, greaterThan(jittery.score));
      final ranked = rankScanResults([jittery, stable]);
      expect(ranked.first.ip, '1.1.1.1');
    });

    test('measured speed still outranks unmeasured results', () {
      const unmeasured = MiliScanResult(
        ip: '10.0.0.1',
        country: 'NL',
        port: 443,
        pingMs: 15,
        jitterMs: 1,
        stability: 1.0,
      );
      const measured = MiliScanResult(
        ip: '10.0.0.2',
        country: 'NL',
        port: 443,
        pingMs: 90,
        jitterMs: 10,
        stability: 1.0,
        mbps: 14.5,
      );
      final ranked = rankScanResults([unmeasured, measured]);
      expect(ranked.first.ip, '10.0.0.2');
    });
  });

  group('IpRouteMap coordinate helpers', () {
    test('parses ipinfo loc string and falls back to country coords', () {
      final loc = IpRouteMap.parseLoc('52.3676,4.9041');
      expect(loc, isNotNull);
      expect(loc!.lat, closeTo(52.3676, 0.001));
      expect(loc.lon, closeTo(4.9041, 0.001));

      expect(IpRouteMap.parseLoc('invalid'), isNull);
      expect(IpRouteMap.coordsForCountry('ir')?.lat, closeTo(35.69, 0.1));
      expect(IpRouteMap.coordsForCountry('DE')?.lon, closeTo(8.68, 0.1));
    });
  });
}
