import 'dart:async';

import 'mihomo_controller.dart';
import 'my_ip.dart';

/// A node's fitness as one 0..100 number, so a "smart" pick balances real
/// throughput and stability instead of the lowest ping alone.
class MihomoNodeScore {
  const MihomoNodeScore._();

  /// Reference targets: a node at or above these gets the full share.
  static const downloadTargetMbps = 25.0;
  static const uploadTargetMbps = 12.0;
  static const latencyWindowMs = 1200.0;
  static const jitterWindowMs = 300.0;

  /// Weights: 40% download, 20% upload, 20% latency, 5% jitter, 15% stability.
  static const downloadWeight = 40.0;
  static const uploadWeight = 20.0;
  static const latencyWeight = 20.0;
  static const jitterWeight = 5.0;
  static const stabilityWeight = 15.0;

  /// The composite 0..100 score. Each metric is normalised to 0..1 first;
  /// [stability] is the success rate (0..1 stands for 0%..100%).
  static double compute({
    required double downloadMbps,
    required double uploadMbps,
    required double latencyMs,
    double jitterMs = 0,
    double stability = 1,
  }) {
    final download =
        (downloadMbps <= 0 ? 0.0 : downloadMbps / downloadTargetMbps).clamp(
          0.0,
          1.0,
        );
    final upload = (uploadMbps <= 0 ? 0.0 : uploadMbps / uploadTargetMbps)
        .clamp(0.0, 1.0);
    final latency = latencyMs <= 0
        ? 0.0
        : (1 - latencyMs / latencyWindowMs).clamp(0.0, 1.0);
    final jitter = jitterMs <= 0
        ? 1.0
        : (1 - jitterMs / jitterWindowMs).clamp(0.0, 1.0);
    final stable = stability.clamp(0.0, 1.0);
    final score =
        downloadWeight * download +
        uploadWeight * upload +
        latencyWeight * latency +
        jitterWeight * jitter +
        stabilityWeight * stable;
    return score.clamp(0.0, 100.0);
  }
}

/// Probes real throughput through a node and picks the best one of a group.
class MihomoNodeScorer {
  const MihomoNodeScorer._();

  static const _downUrl =
      'https://speed.cloudflare.com/__down?bytes=262144';
  static const _upUrl = 'https://speed.cloudflare.com/__up';
  static const _uploadBytes = 64 * 1024;

  /// Downloads 256 KB and uploads 64 KB through the local proxy on [proxyPort].
  /// A failed transfer reports 0 Mbps instead of throwing.
  static Future<({double downloadMbps, double uploadMbps})> probeThroughput(
    int proxyPort, {
    Duration timeout = const Duration(seconds: 12),
  }) async {
    final client = proxiedClient(proxyPort);
    try {
      var downloadMbps = 0.0;
      final downWatch = Stopwatch()..start();
      try {
        final response = await client
            .get(Uri.parse(_downUrl))
            .timeout(timeout);
        downWatch.stop();
        if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
          final seconds = downWatch.elapsedMicroseconds / 1000000;
          if (seconds > 0) {
            downloadMbps = response.bodyBytes.length * 8 / seconds / 1000000;
          }
        }
      } catch (_) {
        downWatch.stop();
      }

      var uploadMbps = 0.0;
      final upWatch = Stopwatch()..start();
      try {
        final payload = List<int>.filled(_uploadBytes, 0x61);
        final response = await client
            .post(Uri.parse(_upUrl), body: payload)
            .timeout(timeout);
        upWatch.stop();
        if (response.statusCode >= 200 && response.statusCode < 300) {
          final seconds = upWatch.elapsedMicroseconds / 1000000;
          if (seconds > 0) {
            uploadMbps = payload.length * 8 / seconds / 1000000;
          }
        }
      } catch (_) {
        upWatch.stop();
      }
      return (downloadMbps: downloadMbps, uploadMbps: uploadMbps);
    } finally {
      client.close();
    }
  }

  /// Scores the fastest-alive nodes of [groupName] and selects the best one.
  /// Returns the winner's name, or null when the group has no live node.
  static Future<String?> rankAndSelectBest(
    String groupName, {
    required int proxyPort,
    int maxCandidates = 4,
  }) async {
    if (!MihomoController.isSupported) return null;
    final tested = await MihomoController.testGroup(groupName);
    MihomoGroupInfo? info;
    for (final group in tested) {
      if (group.name == groupName) {
        info = group;
        break;
      }
    }
    if (info == null) return null;
    final alive =
        info.nodes.where((node) => node.alive).toList()
          ..sort((a, b) => a.delay!.compareTo(b.delay!));
    if (alive.isEmpty) return null;
    final candidates = alive.take(maxCandidates).toList();

    String? best;
    var bestScore = -1.0;
    for (final node in candidates) {
      final selected = await MihomoController.select(groupName, node.name);
      if (!selected) continue;
      // Let the core switch its outbound before the transfer starts.
      await Future<void>.delayed(const Duration(milliseconds: 150));
      final speed = await probeThroughput(proxyPort);
      final ok = speed.downloadMbps > 0 || speed.uploadMbps > 0;
      final score = MihomoNodeScore.compute(
        downloadMbps: speed.downloadMbps,
        uploadMbps: speed.uploadMbps,
        latencyMs: (node.delay ?? 0).toDouble(),
        jitterMs: 0,
        stability: ok ? 1 : 0,
      );
      if (score > bestScore) {
        bestScore = score;
        best = node.name;
      }
    }
    if (best == null) return null;
    await MihomoController.select(groupName, best);
    return best;
  }
}
