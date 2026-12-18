import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint;

import 'mili_ip_pool.dart';

/// Computes a 0–100 composite quality score from latency, jitter, stability
/// (0.0–1.0 probe success ratio), and optional real download throughput (Mbps).
double computeQualityScore({
  required int pingMs,
  int jitterMs = 0,
  double stability = 1.0,
  double? mbps,
}) {
  final clampedStability = stability.clamp(0.0, 1.0);
  // Latency: <=40ms -> 1.0, >=600ms -> 0.0
  final latencyFactor = (1.0 - ((pingMs - 40).clamp(0, 560) / 560.0)).clamp(
    0.0,
    1.0,
  );
  // Jitter: <=5ms -> 1.0, >=120ms -> 0.0
  final jitterFactor = (1.0 - ((jitterMs - 5).clamp(0, 115) / 115.0)).clamp(
    0.0,
    1.0,
  );

  if (mbps != null) {
    // Speed (45%), Latency (25%), Stability (18%), Low Jitter (12%).
    final speedFactor = (mbps.clamp(0.0, 40.0) / 40.0);
    final raw =
        (speedFactor * 45.0) +
        (latencyFactor * 25.0) +
        (clampedStability * 18.0) +
        (jitterFactor * 12.0);
    return double.parse(raw.clamp(0.0, 100.0).toStringAsFixed(1));
  }

  // Unmeasured speed: Latency (50%), Stability (30%), Low Jitter (20%).
  final raw =
      (latencyFactor * 50.0) +
      (clampedStability * 30.0) +
      (jitterFactor * 20.0);
  return double.parse(raw.clamp(0.0, 100.0).toStringAsFixed(1));
}

/// One live multi-metric probe result from MiliConfig's built-in scanner.
class MiliScanResult {
  final String ip;
  final String country;
  final int port;
  final int pingMs;

  /// Jitter (mean absolute deviation in ms across multi-sample TCP probes).
  final int jitterMs;

  /// Probe stability ratio (0.0–1.0) across the multi-sample burst.
  final double stability;

  /// Real download rate through this edge, measured after the TCP scan. Null
  /// until that stage runs, or when it could not carry bytes.
  final double? mbps;

  const MiliScanResult({
    required this.ip,
    required this.country,
    required this.port,
    required this.pingMs,
    this.jitterMs = 0,
    this.stability = 1.0,
    this.mbps,
  });

  String get endpoint => ip.contains(':') ? '[$ip]:$port' : '$ip:$port';

  String get key => endpoint;

  /// Composite 0–100 quality score combining speed, ping, stability and jitter.
  double get score => computeQualityScore(
    pingMs: pingMs,
    jitterMs: jitterMs,
    stability: stability,
    mbps: mbps,
  );

  /// Compact quality tier badge for UI display.
  String get grade {
    final s = score;
    if (s >= 85) return 'S';
    if (s >= 70) return 'A';
    if (s >= 50) return 'B';
    return 'C';
  }

  MiliScanResult copyWith({
    int? pingMs,
    int? jitterMs,
    double? stability,
    double? mbps,
  }) => MiliScanResult(
    ip: ip,
    country: country,
    port: port,
    pingMs: pingMs ?? this.pingMs,
    jitterMs: jitterMs ?? this.jitterMs,
    stability: stability ?? this.stability,
    mbps: mbps ?? this.mbps,
  );
}

/// Ranks scan results by composite quality:
/// 1. Measured download throughput results always rank ahead of unmeasured ones.
/// 2. Within each tier, higher composite [MiliScanResult.score] wins (speed,
///    stability, low latency and low jitter), breaking ties by speed, ping,
///    and jitter.
List<MiliScanResult> rankScanResults(Iterable<MiliScanResult> results) {
  final list = List<MiliScanResult>.of(results);
  list.sort((a, b) {
    final aMeasured = a.mbps != null;
    final bMeasured = b.mbps != null;
    if (aMeasured != bMeasured) return aMeasured ? -1 : 1;

    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;

    if (aMeasured && bMeasured) {
      final bySpeed = b.mbps!.compareTo(a.mbps!);
      if (bySpeed != 0) return bySpeed;
    }
    final byPing = a.pingMs.compareTo(b.pingMs);
    if (byPing != 0) return byPing;
    return a.jitterMs.compareTo(b.jitterMs);
  });
  return list;
}

/// Fast, core-safe native Dart multi-metric scanner that probes IPs from
/// MiliConfig's IP pool and Cloudflare/ProxyIP sources in any VPN state
/// (disconnected, Xray, Mihomo, or Concord).
///
/// Reachable IPs automatically receive a fast multi-sample burst to measure
/// median ping, jitter, and stability before optional real TLS download testing.
class MiliLiveScanner {
  bool _cancelled = false;

  void cancel() => _cancelled = true;

  /// Probes [entries] concurrently on [port] with [timeout], yielding live
  /// progress updates sorted by composite quality score.
  Stream<({int tested, int total, List<MiliScanResult> results})> scan({
    required List<MiliIpEntry> entries,
    int port = 443,
    int concurrency = 16,
    Duration timeout = const Duration(milliseconds: 1400),
    int maxResults = 30,
    int samples = 3,
  }) async* {
    _cancelled = false;
    final total = entries.length;
    final found = <MiliScanResult>[];
    int tested = 0;

    for (var i = 0; i < total && !_cancelled; i += concurrency) {
      final batch = entries.skip(i).take(concurrency).toList();
      final probes = await Future.wait(
        batch.map(
          (entry) => _probeMulti(
            entry,
            port,
            timeout,
            samples: samples.clamp(1, 5),
          ),
        ),
      );
      if (_cancelled) break;
      tested += batch.length;
      for (final r in probes) {
        if (r != null) found.add(r);
      }
      final ranked = rankScanResults(found);
      final snapshot = ranked.take(maxResults).toList(growable: false);
      yield (tested: tested, total: total, results: snapshot);
    }
  }

  /// Measures a real TLS download through one scanned edge.
  ///
  /// The TLS socket is opened directly to the scanned IP itself (using [host]
  /// as SNI), so the rate reflects that exact edge regardless of whether Xray,
  /// Mihomo, or Concord is currently idle or running.
  Future<double?> measureSpeed(
    MiliScanResult result, {
    String host = 'speed.cloudflare.com',
    int bytes = 4 * 1024 * 1024,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (_cancelled) return null;
    final client = HttpClient()..connectionTimeout = timeout;
    client.connectionFactory = (uri, proxyHost, proxyPort) =>
        Socket.startConnect(result.ip, result.port);
    try {
      final request = await client
          .getUrl(Uri.https(host, '/__down', {'bytes': '$bytes'}))
          .timeout(timeout);
      final response = await request.close().timeout(timeout);
      if (response.statusCode != 200) return null;
      final stopwatch = Stopwatch()..start();
      var received = 0;
      await for (final chunk in response.timeout(timeout)) {
        if (_cancelled) break;
        received += chunk.length;
        if (stopwatch.elapsedMilliseconds >= 4000 || received >= bytes) break;
      }
      stopwatch.stop();
      final seconds = stopwatch.elapsedMilliseconds / 1000;
      if (received < 50000 || seconds < 0.25) return null;
      return received * 8 / seconds / 1000000;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<MiliScanResult?> _probeMulti(
    MiliIpEntry entry,
    int port,
    Duration timeout, {
    required int samples,
  }) async {
    final target = entry.port > 0 ? entry.port : port;
    // Fast initial gate: dead IPs fail on probe 1 with zero extra overhead.
    final first = await _singleTcpPing(entry.ip, target, timeout);
    if (first == null || _cancelled) return null;

    final pings = <int>[first];
    for (var s = 1; s < samples && !_cancelled; s++) {
      final p = await _singleTcpPing(entry.ip, target, timeout);
      if (p != null) pings.add(p);
    }

    pings.sort();
    final median = pings[pings.length ~/ 2];
    final stability = pings.length / samples;
    int jitter = 0;
    if (pings.length > 1) {
      final mean = pings.reduce((a, b) => a + b) / pings.length;
      final mad =
          pings.map((p) => (p - mean).abs()).reduce((a, b) => a + b) /
          pings.length;
      jitter = math.max(0, mad.round());
    }

    return MiliScanResult(
      ip: entry.ip,
      country: entry.country,
      port: target,
      pingMs: median,
      jitterMs: jitter,
      stability: stability,
    );
  }

  Future<int?> _singleTcpPing(
    String ip,
    int port,
    Duration timeout,
  ) async {
    final sw = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await Socket.connect(ip, port, timeout: timeout);
      sw.stop();
      return sw.elapsedMilliseconds.clamp(1, 9999);
    } catch (_) {
      return null;
    } finally {
      try {
        socket?.destroy();
      } catch (e) {
        debugPrint('MiliScanner: could not close the probe socket: $e');
      }
    }
  }
}
