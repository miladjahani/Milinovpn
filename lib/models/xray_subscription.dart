import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../services/subscription_http.dart';
import '../services/proxy_uri.dart';
import 'settings.dart';

/// A remote subscription feed for the Xray core (Base64 or plain URI list:
/// VLESS, VMess, Trojan, Shadowsocks, Hysteria2, WireGuard, SOCKS, HTTP).
class XraySubscription {
  final String id;
  final String name;
  final String url;
  final int? updatedAt;
  final int? uploadBytes;
  final int? downloadBytes;
  final int? totalBytes;
  final int? expireSec;
  final List<ChainProxy> nodes;

  const XraySubscription({
    required this.id,
    required this.name,
    required this.url,
    this.updatedAt,
    this.uploadBytes,
    this.downloadBytes,
    this.totalBytes,
    this.expireSec,
    this.nodes = const [],
  });

  int get usedBytes => (uploadBytes ?? 0) + (downloadBytes ?? 0);

  double? get usageFraction {
    final t = totalBytes;
    if (t == null || t <= 0) return null;
    return (usedBytes / t).clamp(0.0, 1.0);
  }

  XraySubscription copyWith({
    String? id,
    String? name,
    String? url,
    int? updatedAt,
    int? uploadBytes,
    int? downloadBytes,
    int? totalBytes,
    int? expireSec,
    List<ChainProxy>? nodes,
  }) =>
      XraySubscription(
        id: id ?? this.id,
        name: name ?? this.name,
        url: url ?? this.url,
        updatedAt: updatedAt ?? this.updatedAt,
        uploadBytes: uploadBytes ?? this.uploadBytes,
        downloadBytes: downloadBytes ?? this.downloadBytes,
        totalBytes: totalBytes ?? this.totalBytes,
        expireSec: expireSec ?? this.expireSec,
        nodes: nodes ?? this.nodes,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'url': url,
        if (updatedAt != null) 'updatedAt': updatedAt,
        if (uploadBytes != null) 'uploadBytes': uploadBytes,
        if (downloadBytes != null) 'downloadBytes': downloadBytes,
        if (totalBytes != null) 'totalBytes': totalBytes,
        if (expireSec != null) 'expireSec': expireSec,
        'nodes': [for (final n in nodes) n.toJson()],
      };

  static XraySubscription? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id']?.toString().trim() ?? '';
    final url = raw['url']?.toString().trim() ?? '';
    if (id.isEmpty || url.isEmpty) return null;
    final name = raw['name']?.toString().trim();
    final rawNodes = raw['nodes'];
    final parsedNodes = <ChainProxy>[];
    if (rawNodes is List) {
      for (final item in rawNodes) {
        final node = ChainProxy.parse(item);
        if (node != null) parsedNodes.add(node);
      }
    }
    return XraySubscription(
      id: id,
      name: (name == null || name.isEmpty) ? _hostFallback(url) : name,
      url: url,
      updatedAt: _asInt(raw['updatedAt']),
      uploadBytes: _asInt(raw['uploadBytes']),
      downloadBytes: _asInt(raw['downloadBytes']),
      totalBytes: _asInt(raw['totalBytes']),
      expireSec: _asInt(raw['expireSec']),
      nodes: List.unmodifiable(parsedNodes),
    );
  }

  static String encodeList(List<XraySubscription> items) =>
      jsonEncode([for (final s in items) s.toJson()]);

  static List<XraySubscription> decodeList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final out = <XraySubscription>[];
      for (final item in decoded) {
        final sub = fromJson(item);
        if (sub != null) out.add(sub);
      }
      return List.unmodifiable(out);
    } catch (_) {
      return const [];
    }
  }

  /// Parses either a Base64-encoded or plain-text multi-line URI subscription
  /// into Xray-compatible [ChainProxy] nodes.
  static List<ChainProxy> parseBody(String body, {required String subId}) {
    var text = body.trim();
    if (text.isEmpty) return const [];
    if (!text.contains('://')) {
      final decoded = _tryDecodeBase64(text);
      if (decoded != null && decoded.contains('://')) {
        text = decoded;
      }
    }
    final nodes = <ChainProxy>[];
    final seenLinks = <String>{};
    var idx = 0;
    const supportedSchemes = <String>{
      'vless', 'vmess', 'trojan', 'ss', 'shadowsocks', 'mili',
      'socks', 'socks5', 'http', 'https', 'hysteria2', 'hy2',
      'tuic', 'wireguard', 'wg',
    };
    for (final rawLine in text.split(RegExp(r'[\r\n]+'))) {
      final line = rawLine.trim();
      if (line.isEmpty || !line.contains('://')) continue;
      final schemeEnd = line.indexOf('://');
      final scheme = line.substring(0, schemeEnd).toLowerCase();
      if (!supportedSchemes.contains(scheme)) continue;
      if (!seenLinks.add(line)) continue;

      String? label;
      try {
        final parsed = ProxyUri.parse(line);
        label = parsed.remark.trim().isNotEmpty
            ? parsed.remark.trim()
            : '${parsed.protocol.toUpperCase()} · ${parsed.server}:${parsed.port}';
      } catch (_) {
        // Sanitize unencoded spaces or special characters in `#remark` and retry.
        final hashIdx = line.indexOf('#');
        final sanitized = hashIdx >= 0
            ? '${line.substring(0, hashIdx)}#${Uri.encodeComponent(line.substring(hashIdx + 1))}'
            : line;
        try {
          final parsed = ProxyUri.parse(sanitized);
          label = parsed.remark.trim().isNotEmpty
              ? parsed.remark.trim()
              : '${parsed.protocol.toUpperCase()} · ${parsed.server}:${parsed.port}';
        } catch (_) {
          // Never silently drop a valid supported-scheme subscription URI.
          String remark = '';
          if (hashIdx >= 0 && hashIdx + 1 < line.length) {
            final rawRemark = line.substring(hashIdx + 1).trim();
            try {
              remark = Uri.decodeComponent(rawRemark).trim();
            } catch (_) {
              remark = rawRemark;
            }
          }
          label = remark.isNotEmpty
              ? remark
              : '${scheme.toUpperCase()} #${idx + 1}';
        }
      }
      idx++;
      nodes.add(
        ChainProxy(
          id: 'xsub_${subId}_$idx',
          name: label,
          link: line,
        ),
      );
    }
    return List.unmodifiable(nodes);
  }

  /// Parses the standard `Subscription-Userinfo` HTTP header:
  /// `upload=0; download=12345; total=53687091200; expire=1760000000`.
  static Map<String, int?> parseUserInfo(String? header) {
    if (header == null || header.trim().isEmpty) return const {};
    final out = <String, int?>{};
    for (final part in header.split(';')) {
      final kv = part.split('=');
      if (kv.length != 2) continue;
      final k = kv[0].trim().toLowerCase();
      final v = int.tryParse(kv[1].trim());
      if (v != null) out[k] = v;
    }
    return out;
  }

  /// Fetches [sub.url] and returns an updated [XraySubscription] with fresh
  /// parsed nodes and `Subscription-Userinfo` quota/expiry metadata.
  static Future<XraySubscription> fetch(
    XraySubscription sub, {
    http.Client? client,
    int? proxyPort,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final clean = SubscriptionHttp.cleanUrl(sub.url);
    final uri = Uri.parse(clean);
    const hdrs = {
      'User-Agent': 'MiliConfig/4.9 (Xray)',
      'Accept': '*/*',
    };
    try {
      final resp = client != null
          ? await client.get(uri, headers: hdrs).timeout(timeout)
          : await SubscriptionHttp.get(
              uri,
              headers: hdrs,
              proxyPort: proxyPort,
              timeout: timeout,
            );
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw StateError('HTTP ${resp.statusCode}');
      }
      final nodes = parseBody(resp.body, subId: sub.id);
      final infoHeader =
          resp.headers['subscription-userinfo'] ??
          resp.headers['Subscription-Userinfo'];
      final info = parseUserInfo(infoHeader);
      return sub.copyWith(
        updatedAt: DateTime.now().millisecondsSinceEpoch,
        uploadBytes: info['upload'] ?? sub.uploadBytes,
        downloadBytes: info['download'] ?? sub.downloadBytes,
        totalBytes: info['total'] ?? sub.totalBytes,
        expireSec: info['expire'] ?? sub.expireSec,
        nodes: nodes,
      );
    } on TimeoutException {
      if (proxyPort == null) {
        throw StateError(
          'دریافت لینک ساب تایم‌اوت شد (دامنه روی اینترنت مستقیم فیلتر است). ابتدا VPN را وصل کنید و دوباره امتحان کنید. / Subscription timed out; connect VPN first and retry.',
        );
      }
      rethrow;
    }
  }

  static String? _tryDecodeBase64(String input) {
    final cleaned = input.replaceAll(RegExp(r'\s+'), '');
    if (cleaned.length < 12) return null;
    try {
      final normalized = base64.normalize(
        cleaned.replaceAll('-', '+').replaceAll('_', '/'),
      );
      return utf8.decode(base64Decode(normalized), allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  static String _hostFallback(String url) {
    final host = Uri.tryParse(url)?.host ?? '';
    return host.isNotEmpty ? host : 'Xray Sub';
  }

  static int? _asInt(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim());
    return null;
  }
}
