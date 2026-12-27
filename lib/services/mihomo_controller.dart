import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/mihomo_profile.dart';
import '../platform_support.dart';
import 'mihomo_channel.dart';

/// What a subscription says about itself: the bytes used and left, and when it
/// ends. Mihomo's HTTP provider sends this in the `subscription-userinfo`
/// response header on every download.
class MihomoProviderInfo {
  final int upload;
  final int download;
  final int total;
  final int expire; // epoch seconds; 0 when the provider gives none
  final String? error;

  const MihomoProviderInfo({
    this.upload = 0,
    this.download = 0,
    this.total = 0,
    this.expire = 0,
    this.error,
  });

  bool get ok => error == null;

  int get used => upload + download;

  /// Used share of the plan, 0 to 1; null when the plan has no limit.
  double? get fraction => total <= 0 ? null : (used / total).clamp(0.0, 1.0);

  int get remaining => total <= 0 ? 0 : (total - used).clamp(0, total);

  DateTime? get expiresAt =>
      expire <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(expire * 1000);

  /// Whole days until [expiresAt]; negative when it already ended.
  int? get daysLeft {
    final at = expiresAt;
    if (at == null) return null;
    return at.difference(DateTime.now()).inDays;
  }

  /// Parses `upload=1; download=2; total=3; expire=1700000000`.
  static MihomoProviderInfo? parseHeader(String? header) {
    if (header == null || header.trim().isEmpty) return null;
    final values = <String, int>{};
    for (final part in header.split(';')) {
      final index = part.indexOf('=');
      if (index <= 0) continue;
      final key = part.substring(0, index).trim().toLowerCase();
      final value = int.tryParse(part.substring(index + 1).trim());
      if (value != null) values[key] = value;
    }
    if (!values.containsKey('total') &&
        !values.containsKey('upload') &&
        !values.containsKey('download')) {
      return null;
    }
    return MihomoProviderInfo(
      upload: values['upload'] ?? 0,
      download: values['download'] ?? 0,
      total: values['total'] ?? 0,
      expire: values['expire'] ?? 0,
    );
  }

  factory MihomoProviderInfo.fromJson(Map<String, dynamic> json) =>
      MihomoProviderInfo(
        upload: (json['upload'] as num?)?.toInt() ?? 0,
        download: (json['download'] as num?)?.toInt() ?? 0,
        total: (json['total'] as num?)?.toInt() ?? 0,
        expire: (json['expire'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
    'upload': upload,
    'download': download,
    'total': total,
    'expire': expire,
  };

  static Map<String, MihomoProviderInfo> decodeMap(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      return {
        for (final entry in decoded.entries)
          if (entry.value is Map)
            '${entry.key}': MihomoProviderInfo.fromJson(
              Map<String, dynamic>.from(entry.value as Map),
            ),
      };
    } catch (_) {
      return const {};
    }
  }

  static String encodeMap(Map<String, MihomoProviderInfo> items) => jsonEncode({
    for (final entry in items.entries) entry.key: entry.value.toJson(),
  });
}

/// One node of a route group, with the delay the core last measured.
class MihomoNodeInfo {
  final String name;
  final int? delay;

  const MihomoNodeInfo(this.name, this.delay);

  bool get alive => delay != null && delay! > 0;

  /// "—", "1.2 s" or "84 ms".
  String get delayLabel => delay == null || delay! <= 0
      ? '—'
      : delay! >= 1000
      ? '${(delay! / 1000).toStringAsFixed(1)} s'
      : '$delay ms';
}

/// A route group as the running core reports it: its nodes and chosen node.
class MihomoGroupInfo {
  final String name;
  final String? now;
  final List<MihomoNodeInfo> nodes;
  final bool isSelector;

  const MihomoGroupInfo({
    required this.name,
    required this.now,
    required this.nodes,
    this.isSelector = true,
  });

  /// The group as the app writes it (`MILI-AI`).
  static String nameFor(String routeId) =>
      routeId == 'global' ? 'MILI' : 'MILI-${routeId.toUpperCase()}';

  static List<MihomoGroupInfo> parse(String raw) {
    if (raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const [];
      final source = decoded['proxies'] is Map
          ? Map<String, dynamic>.from(decoded['proxies'] as Map)
          : Map<String, dynamic>.from(decoded);
      final delays = <String, int?>{};
      for (final entry in source.entries) {
        final value = entry.value;
        if (value is! Map) continue;
        final history = value['history'];
        int? delay;
        if (history is List && history.isNotEmpty) {
          final last = history.last;
          if (last is Map) delay = (last['delay'] as num?)?.toInt();
        }
        delays['${entry.key}'] = delay;
      }
      final groups = <MihomoGroupInfo>[];
      for (final entry in source.entries) {
        final value = entry.value;
        if (value is! Map) continue;
        final all = value['all'];
        if (all is! List) continue;
        // Keep a sane ceiling so a huge provider cannot freeze the UI thread.
        final nodes = <MihomoNodeInfo>[];
        for (final node in all) {
          final name = '$node'.trim();
          if (name.isEmpty) continue;
          if (nodes.length >= 500) break;
          nodes.add(MihomoNodeInfo(name, delays[name]));
        }
        groups.add(
          MihomoGroupInfo(
            name: '${entry.key}',
            now: value['now']?.toString(),
            nodes: nodes,
            isSelector: '${value['type'] ?? ''}'.toLowerCase().contains('selector'),
          ),
        );
      }
      return groups;
    } catch (_) {
      return const [];
    }
  }
}

/// Reads and steers the running mihomo core.
///
/// Android asks the bundled library through [MihomoChannel]; the Windows build
/// talks to the same core over its loopback API at `127.0.0.1:9090`, which the
/// config enables only for the whole-system (TUN) mode.
class MihomoController {
  const MihomoController._();

  static const controllerBase =
      'http://127.0.0.1:${MihomoConfigBuilder.controllerPort}';
  static const testUrl = 'http://cp.cloudflare.com/generate_204';

  /// Every call to the loopback API carries the config's bearer token, so only
  /// this app can read or steer the core.
  static Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    'Authorization': 'Bearer ${MihomoConfigBuilder.controllerSecret}',
  };

  static bool get isSupported => isAndroidPlatform || isDesktopPlatform;

  static bool get _usesChannel => isAndroidPlatform;

  /// Every group the core holds, or an empty list when it is not running.
  static Future<List<MihomoGroupInfo>> groups() async {
    try {
      if (_usesChannel) {
        // The core downloads its providers after setup; the first read can be
        // empty, so retry a few times instead of showing "no nodes" forever.
        for (var attempt = 0; attempt < 4; attempt++) {
          final parsed = MihomoGroupInfo.parse(await MihomoChannel.proxies());
          if (parsed.isNotEmpty && parsed.any((g) => g.nodes.isNotEmpty)) {
            return parsed;
          }
          if (attempt < 3) await Future.delayed(const Duration(milliseconds: 1200));
        }
        return MihomoGroupInfo.parse(await MihomoChannel.proxies());
      }
      final response = await http
          .get(Uri.parse('$controllerBase/proxies'), headers: _headers)
          .timeout(const Duration(seconds: 4));
      if (response.statusCode != 200) return const [];
      return MihomoGroupInfo.parse(response.body);
    } catch (_) {
      return const [];
    }
  }

  static Future<bool> select(String group, String node) async {
    try {
      if (_usesChannel) {
        await MihomoChannel.select(node, group: group);
        return true;
      }
      final response = await http
          .put(
            Uri.parse('$controllerBase/proxies/${Uri.encodeComponent(group)}'),
            headers: _headers,
            body: jsonEncode({'name': node}),
          )
          .timeout(const Duration(seconds: 6));
      return response.statusCode == 204 || response.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Measures every node of [group] and returns the fresh list.
  static Future<List<MihomoGroupInfo>> testGroup(String group) async {
    try {
      if (_usesChannel) {
        await MihomoChannel.testGroups([group], url: testUrl);
      } else {
        await http
            .get(
              Uri.parse(
                '$controllerBase/group/${Uri.encodeComponent(group)}/delay'
                '?url=${Uri.encodeComponent(testUrl)}&timeout=5000',
              ),
              headers: _headers,
            )
            .timeout(const Duration(seconds: 25));
      }
    } catch (_) {
      // A failed test leaves the old delays in place.
    }
    return groups();
  }

  /// Reads the size and expiry a subscription reports about itself.
  static Future<MihomoProviderInfo> subscriptionInfo(
    String url, {
    http.Client? client,
  }) async {
    final own = client == null;
    final httpClient = client ?? http.Client();
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      if (own) httpClient.close();
      return const MihomoProviderInfo(
        error: 'The subscription URL is not a valid http(s) address.',
      );
    }
    try {
      // A HEAD request is enough; some panels only answer GET, so ask for one byte.
      final response = await httpClient
          .get(
            uri,
            headers: const {'Range': 'bytes=0-0', 'User-Agent': 'MiliConfig/2.13'},
          )
          .timeout(const Duration(seconds: 15));
      final header = response.headers['subscription-userinfo'];
      final parsed = MihomoProviderInfo.parseHeader(header);
      if (parsed != null) return parsed;
      return MihomoProviderInfo(
        error: 'The panel sent no usage or expiry (HTTP ${response.statusCode}).',
      );
    } catch (e) {
      return MihomoProviderInfo(error: '$e');
    } finally {
      if (own) httpClient.close();
    }
  }
}
