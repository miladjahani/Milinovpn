import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;

import 'mili_ip_pool.dart';

/// Computes a 0–100 composite quality score from:
/// - Median latency ([pingMs])
/// - Jitter ([jitterMs])
/// - Stability ([stability], 0.0–1.0) & Packet Loss ([packetLossPct], 0–100%)
/// - Real TLS/tunnel verification ([tlsVerified])
/// - Optional real download throughput ([mbps]) and upload throughput ([uploadMbps])
double computeQualityScore({
  required int pingMs,
  int jitterMs = 0,
  double stability = 1.0,
  double? packetLossPct,
  bool tlsVerified = false,
  double? mbps,
  double? uploadMbps,
}) {
  final clampedStability = stability.clamp(0.0, 1.0);
  final effectiveLoss = (packetLossPct ?? ((1.0 - clampedStability) * 100.0))
      .clamp(0.0, 100.0);
  final lossFactor = (1.0 - (effectiveLoss / 100.0)).clamp(0.0, 1.0);
  // Combined reliability factor from both stability and explicit packet loss.
  final reliability = ((clampedStability + lossFactor) / 2.0).clamp(0.0, 1.0);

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

  // Heavy penalty for severe packet loss (>35%) so unstable IPs never rank S/A.
  final lossPenalty = effectiveLoss > 35.0
      ? ((effectiveLoss - 35.0) * 0.45)
      : 0.0;

  if (mbps != null) {
    final dlFactor = (mbps.clamp(0.0, 40.0) / 40.0);
    // When upload speed is also measured, blend Download (70%) + Upload (30%).
    final speedFactor = uploadMbps != null
        ? (dlFactor * 0.70) + ((uploadMbps.clamp(0.0, 20.0) / 20.0) * 0.30)
        : dlFactor;
    // Real tunnel speed (42%), Latency (24%), Packet-loss/Stability (20%),
    // Low Jitter (14%), plus +6 bonus for verified clean TLS edge (capped 100).
    final raw =
        (speedFactor * 42.0) +
        (latencyFactor * 24.0) +
        (reliability * 20.0) +
        (jitterFactor * 14.0) +
        (tlsVerified ? 6.0 : 0.0) -
        lossPenalty;
    return double.parse(raw.clamp(0.0, 100.0).toStringAsFixed(1));
  }

  // Pre-speed / TCP+TLS stage: Latency (46%), Packet-loss/Stability (32%),
  // Low Jitter (22%), plus +6 bonus for verified clean TLS edge (capped 100).
  final raw =
      (latencyFactor * 46.0) +
      (reliability * 32.0) +
      (jitterFactor * 22.0) +
      (tlsVerified ? 6.0 : 0.0) -
      lossPenalty;
  return double.parse(raw.clamp(0.0, 100.0).toStringAsFixed(1));
}

/// One live multi-metric probe result from MiliConfig's built-in scanner.
class MiliScanResult {
  final String ip;
  final String country;
  final int port;
  final int pingMs;

  /// Jitter (mean absolute deviation in ms across multi-sample probes).
  final int jitterMs;

  /// Probe stability ratio (0.0–1.0) across the multi-sample burst.
  final double stability;

  /// Explicit packet loss percentage (0.0–100.0) from the multi-sample burst.
  final double? _packetLossPct;
  double get packetLossPct =>
      (_packetLossPct ?? ((1.0 - stability) * 100.0)).clamp(0.0, 100.0);

  /// Whether a real TLS handshake + Cloudflare edge `/cdn-cgi/trace` succeeded
  /// without DPI reset or hijack (proves the IP is genuinely clean for tunnels).
  final bool tlsVerified;

  /// Verified Cloudflare datacenter code (e.g. `FRA`, `AMS`, `SIN`) when
  /// [tlsVerified] is true.
  final String? colo;

  /// Real download rate through this edge (Mbps), measured over TLS.
  final double? mbps;

  /// Real upload rate through this edge (Mbps), measured over TLS.
  final double? uploadMbps;

  const MiliScanResult({
    required this.ip,
    required this.country,
    required this.port,
    required this.pingMs,
    this.jitterMs = 0,
    this.stability = 1.0,
    double? packetLossPct,
    this.tlsVerified = false,
    this.colo,
    this.mbps,
    this.uploadMbps,
  }) : _packetLossPct = packetLossPct;

  String get endpoint => ip.contains(':') ? '[$ip]:$port' : '$ip:$port';

  String get key => endpoint;

  /// Composite 0–100 quality score combining real tunnel download/upload speed,
  /// latency, packet loss, stability, jitter, and clean TLS verification.
  double get score => computeQualityScore(
    pingMs: pingMs,
    jitterMs: jitterMs,
    stability: stability,
    packetLossPct: packetLossPct,
    tlsVerified: tlsVerified,
    mbps: mbps,
    uploadMbps: uploadMbps,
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
    double? packetLossPct,
    bool? tlsVerified,
    String? colo,
    double? mbps,
    double? uploadMbps,
  }) => MiliScanResult(
    ip: ip,
    country: country,
    port: port,
    pingMs: pingMs ?? this.pingMs,
    jitterMs: jitterMs ?? this.jitterMs,
    stability: stability ?? this.stability,
    packetLossPct: packetLossPct ?? this.packetLossPct,
    tlsVerified: tlsVerified ?? this.tlsVerified,
    colo: colo ?? this.colo,
    mbps: mbps ?? this.mbps,
    uploadMbps: uploadMbps ?? this.uploadMbps,
  );
}

/// Ranks scan results by composite quality:
/// 1. Real-tunnel verified / speed-measured results rank ahead of TCP-only ones.
/// 2. Higher composite [MiliScanResult.score] wins (download/upload speed,
///    clean TLS, low packet loss, stability, low latency, low jitter).
List<MiliScanResult> rankScanResults(Iterable<MiliScanResult> results) {
  final list = List<MiliScanResult>.of(results);
  list.sort((a, b) {
    final aVerified = a.mbps != null || a.tlsVerified;
    final bVerified = b.mbps != null || b.tlsVerified;
    if (aVerified != bVerified) return aVerified ? -1 : 1;

    final byScore = b.score.compareTo(a.score);
    if (byScore != 0) return byScore;

    if (a.mbps != null && b.mbps != null) {
      final bySpeed = b.mbps!.compareTo(a.mbps!);
      if (bySpeed != 0) return bySpeed;
    }
    final byLoss = a.packetLossPct.compareTo(b.packetLossPct);
    if (byLoss != 0) return byLoss;

    final byPing = a.pingMs.compareTo(b.pingMs);
    if (byPing != 0) return byPing;
    return a.jitterMs.compareTo(b.jitterMs);
  });
  return list;
}

/// Fast, core-safe native Dart multi-metric scanner that probes IPs from
/// MiliConfig's IP pool and Cloudflare/ProxyIP/MASQUE sources in any VPN state.
///
/// Reachable IPs receive a 4-sample burst measuring median ping, jitter,
/// packet loss, and stability, followed by real TLS + Cloudflare edge
/// `/cdn-cgi/trace` cleanliness verification and real download + upload tests.
class MiliLiveScanner {
  bool _cancelled = false;

  void cancel() => _cancelled = true;

  /// Probes [entries] concurrently across one or more [ports] (simultaneous multi-port)
  /// with [timeout], filtering out high-packet-loss endpoints (> [maxPacketLossPct]%)
  /// and yielding live progress updates sorted by composite quality score.
  Stream<({int tested, int total, List<MiliScanResult> results})> scan({
    required List<MiliIpEntry> entries,
    int port = 443,
    List<int>? ports,
    int concurrency = 16,
    Duration timeout = const Duration(milliseconds: 1400),
    int maxResults = 30,
    int samples = 4,
    double maxPacketLossPct = 35.0,
  }) async* {
    _cancelled = false;
    final activePorts = (ports != null && ports.isNotEmpty)
        ? ports.where((p) => p > 0 && p < 65536).toSet().toList()
        : [port];
    final targets = <({MiliIpEntry entry, int port})>[
      for (final p in activePorts)
        for (final e in entries) (entry: e, port: p),
    ];
    final total = targets.length;
    final found = <MiliScanResult>[];
    int tested = 0;

    final step = concurrency < 1 ? 1 : concurrency;
    for (var i = 0; i < total && !_cancelled; i += step) {
      final batch = targets.skip(i).take(step).toList();
      final probes = await Future.wait(
        batch.map(
          (t) => _probeMulti(
            t.entry,
            t.port,
            timeout,
            samples: samples.clamp(1, 6),
          ),
        ),
      );
      if (_cancelled) break;
      tested += batch.length;
      for (final r in probes) {
        if (r != null && r.packetLossPct <= maxPacketLossPct) {
          found.add(r);
        }
      }
      final ranked = rankScanResults(found);
      final snapshot = ranked.take(maxResults).toList(growable: false);
      yield (tested: tested, total: total, results: snapshot);
    }
  }

  /// Runs a complete single-endpoint audit (4-sample jitter/packet-loss/stability
  /// burst + real TLS cleanliness + download & upload throughput). Used by
  /// MASQUE H3, MASQUE H2, WARP, and VLESS scanners to score discovered edges.
  Future<MiliScanResult?> auditEndpoint(
    String ip,
    int port, {
    String country = '',
    int samples = 4,
    bool runSpeed = true,
    Duration timeout = const Duration(milliseconds: 1600),
  }) async {
    _cancelled = false;
    final probe = await _probeMulti(
      MiliIpEntry(ip: ip, country: country, port: port),
      port,
      timeout,
      samples: samples.clamp(2, 6),
    );
    if (probe == null) return null;
    if (!runSpeed || _cancelled) return probe;
    return verifyCleanTunnel(probe);
  }

  /// Real tunnel cleanliness, download & upload speed verification for one edge:
  /// 1. Opens a real TLS connection directly to `result.ip:result.port`
  ///    (SNI: [host]) and fetches `/cdn-cgi/trace` to confirm the IP is a
  ///    genuine, un-hijacked, clean Cloudflare edge (extracting `colo`).
  /// 2. Streams real download bytes from `/__down` over that same TLS edge.
  /// 3. Streams real upload bytes to `/__up` over that same TLS edge.
  Future<MiliScanResult> verifyCleanTunnel(
    MiliScanResult result, {
    String host = 'speed.cloudflare.com',
    int downloadBytes = 3 * 1024 * 1024,
    int uploadBytes = 512 * 1024,
    Duration timeout = const Duration(seconds: 12),
  }) async {
    if (_cancelled) return result;
    final client = HttpClient()..connectionTimeout = timeout;
    client.connectionFactory = (uri, proxyHost, proxyPort) {
      return Socket.startConnect(result.ip, result.port).then((task) {
        return ConnectionTask.fromSocket(
          task.socket.then<Socket>((sock) async {
            if (uri.scheme == 'https') {
              return SecureSocket.secure(sock, host: uri.host);
            }
            return sock;
          }),
          task.cancel,
        );
      });
    };
    try {
      // Stage 1: Clean TLS + Cloudflare edge trace verification
      String? colo;
      var tlsClean = false;
      try {
        final traceReq = await client
            .getUrl(Uri.https(host, '/cdn-cgi/trace'))
            .timeout(const Duration(seconds: 6));
        final traceRes = await traceReq.close().timeout(
          const Duration(seconds: 6),
        );
        if (traceRes.statusCode == 200) {
          final body = await traceRes
              .transform(const Utf8Decoder(allowMalformed: true))
              .join()
              .timeout(const Duration(seconds: 6));
          for (final line in body.split('\n')) {
            if (line.startsWith('colo=')) {
              colo = line.substring(5).trim().toUpperCase();
              tlsClean = colo.isNotEmpty;
              break;
            }
          }
          if (!tlsClean && body.contains('fl=')) {
            tlsClean = true;
          }
        } else {
          await traceRes.drain<void>();
        }
      } catch (_) {}

      if (_cancelled) {
        return result.copyWith(tlsVerified: tlsClean, colo: colo);
      }

      // Stage 2: Real TLS download throughput test
      double? mbps;
      try {
        final req = await client
            .getUrl(Uri.https(host, '/__down', {'bytes': '$downloadBytes'}))
            .timeout(timeout);
        final res = await req.close().timeout(timeout);
        if (res.statusCode == 200) {
          tlsClean = true;
          final sw = Stopwatch()..start();
          var received = 0;
          await for (final chunk in res.timeout(timeout)) {
            if (_cancelled) break;
            received += chunk.length;
            if (sw.elapsedMilliseconds >= 3500 || received >= downloadBytes) {
              break;
            }
          }
          sw.stop();
          final sec = sw.elapsedMilliseconds / 1000.0;
          if (received >= 40000 && sec >= 0.2) {
            mbps = received * 8 / sec / 1000000;
          }
        } else {
          await res.drain<void>();
        }
      } catch (_) {}

      if (_cancelled) {
        return result.copyWith(tlsVerified: tlsClean, colo: colo, mbps: mbps);
      }

      // Stage 3: Real TLS upload throughput test (POST /__up)
      double? uploadMbps;
      try {
        final payload = Uint8List(uploadBytes);
        final upReq = await client
            .postUrl(Uri.https(host, '/__up'))
            .timeout(const Duration(seconds: 8));
        upReq.headers.contentType = ContentType.binary;
        upReq.contentLength = payload.length;
        final sw = Stopwatch()..start();
        upReq.add(payload);
        final upRes = await upReq.close().timeout(const Duration(seconds: 8));
        await upRes.drain<void>();
        sw.stop();
        if (upRes.statusCode >= 200 && upRes.statusCode < 400) {
          tlsClean = true;
          final sec = sw.elapsedMilliseconds / 1000.0;
          if (sec >= 0.05) {
            uploadMbps = payload.length * 8 / sec / 1000000;
          }
        }
      } catch (_) {}

      return result.copyWith(
        tlsVerified: tlsClean,
        colo: colo,
        mbps: mbps,
        uploadMbps: uploadMbps,
      );
    } catch (_) {
      return result;
    } finally {
      client.close(force: true);
    }
  }

  /// Backwards-compatible wrapper returning real TLS download rate (Mbps).
  Future<double?> measureSpeed(
    MiliScanResult result, {
    String host = 'speed.cloudflare.com',
    int bytes = 4 * 1024 * 1024,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final verified = await verifyCleanTunnel(
      result,
      host: host,
      downloadBytes: bytes,
      timeout: timeout,
    );
    return verified.mbps;
  }

  Future<MiliScanResult?> _probeMulti(
    MiliIpEntry entry,
    int port,
    Duration timeout, {
    required int samples,
  }) async {
    final target = port > 0 ? port : entry.port;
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
    final lossPct = double.parse(
      (((samples - pings.length) / samples) * 100.0)
          .clamp(0.0, 100.0)
          .toStringAsFixed(0),
    );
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
      packetLossPct: lossPct,
    );
  }

  Future<int?> _singleTcpPing(String ip, int port, Duration timeout) async {
    final sw = Stopwatch()..start();
    try {
      final socket = await Socket.connect(ip, port, timeout: timeout);
      sw.stop();
      socket.destroy();
      return sw.elapsedMilliseconds;
    } catch (_) {
      return null;
    }
  }
}

/// Helper to log scanner diagnostics without crashing release builds.
void logScannerNote(String msg) => debugPrint('[MiliLiveScanner] $msg');
