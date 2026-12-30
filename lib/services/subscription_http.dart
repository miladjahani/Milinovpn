import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'my_ip.dart';

/// Resilient HTTP fetcher for subscription URLs across Windows, Linux, and Android.
///
/// Order of attempts:
/// 1. Active in-app tunnel proxy ([proxyPort]), when connected.
/// 2. Direct connection (short timeout so blocked domains fail over fast).
/// 3. Active Windows system proxy (registry WinINET ProxyServer), on Windows.
/// 4. Cloudflare clean Anycast CDN edges via custom [HttpClient.connectionFactory]
///    (bypasses DNS poisoning / blackholed default workers.dev / pages.dev IPs
///    without requiring an active VPN).
class SubscriptionHttp {
  static const List<String> _cfCleanEdges = <String>[
    '104.18.0.6',
    '104.24.4.6',
    '172.64.155.10',
    '188.114.97.0',
    '104.19.152.10',
  ];

  /// Strips invisible Unicode bidi/BOM characters and normalizes missing scheme.
  static String cleanUrl(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[\u200B-\u200F\u202A-\u202E\uFEFF]'), '')
        .trim();
    if (cleaned.isEmpty) return '';
    if (!cleaned.contains('://') && cleaned.contains('.')) {
      return 'https://$cleaned';
    }
    return cleaned;
  }

  static Future<http.Response> get(
    Uri uri, {
    Map<String, String>? headers,
    int? proxyPort,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    Object? lastError;
    StackTrace? lastStack;

    // 1. In-app tunnel proxy when connected.
    if (proxyPort != null) {
      final c = proxiedClient(proxyPort, connectTimeout: timeout);
      try {
        return await c.get(uri, headers: headers).timeout(timeout);
      } catch (e, st) {
        lastError = e;
        lastStack = st;
      } finally {
        c.close();
      }
    }

    // 2. Direct attempt (capped to 8s when HTTPS so failover stays responsive).
    final directTimeout = uri.scheme == 'https' && timeout.inSeconds > 8
        ? const Duration(seconds: 8)
        : timeout;
    final directClient = proxiedClient(null, connectTimeout: directTimeout);
    try {
      return await directClient
          .get(uri, headers: headers)
          .timeout(directTimeout);
    } catch (e, st) {
      lastError = e;
      lastStack = st;
    } finally {
      directClient.close();
    }

    // 3. Windows system proxy (v2rayN, Clash, Hiddify, etc.) if enabled.
    if (Platform.isWindows) {
      final sysProxy = await _detectWindowsSystemProxy();
      if (sysProxy != null) {
        final inner = HttpClient()
          ..connectionTimeout = const Duration(seconds: 10)
          ..findProxy = (_) => 'PROXY $sysProxy';
        final c = IOClient(inner);
        try {
          return await c
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 12));
        } catch (e, st) {
          lastError = e;
          lastStack = st;
        } finally {
          c.close();
        }
      }
    }

    // 4. Cloudflare clean Anycast edge failover for HTTPS URLs.
    if (uri.scheme == 'https' && uri.host.isNotEmpty) {
      final port = uri.hasPort && uri.port > 0 ? uri.port : 443;
      for (final edgeIp in _cfCleanEdges) {
        final inner = HttpClient()
          ..connectionTimeout = const Duration(seconds: 5)
          ..connectionFactory = (Uri target, String? proxyHost, int? proxyPort) {
            final dialHost = target.host == uri.host ? edgeIp : target.host;
            final dialPort = target.hasPort && target.port > 0 ? target.port : port;
            return Socket.startConnect(dialHost, dialPort).then((task) {
              return ConnectionTask.fromSocket(
                task.socket.then<Socket>((sock) async {
                  if (target.scheme == 'https') {
                    return SecureSocket.secure(sock, host: target.host);
                  }
                  return sock;
                }),
                task.cancel,
              );
            });
          };
        final c = IOClient(inner);
        try {
          final resp = await c
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 8));
          if (resp.statusCode >= 200 && resp.statusCode < 400) {
            return resp;
          }
          // Non-CF host returning 4xx/5xx from CF edge: return it directly so
          // callers see the real HTTP status instead of a stale direct DNS error.
          if (resp.statusCode == 403 || resp.statusCode == 404 || resp.statusCode == 522) {
            return resp;
          }
        } catch (e, st) {
          lastError = e;
          lastStack = st;
        } finally {
          c.close();
        }
      }
    }

    Error.throwWithStackTrace(
      lastError ?? TimeoutException('Subscription fetch failed'),
      lastStack ?? StackTrace.current,
    );
  }

  static Future<String?> _detectWindowsSystemProxy() async {
    try {
      final res = await Process.run(
        'reg',
        const [
          'query',
          r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
        ],
      ).timeout(const Duration(seconds: 2));
      if (res.exitCode != 0) return null;
      final out = '${res.stdout}';
      final enabled = RegExp(
        r'ProxyEnable\s+REG_DWORD\s+0x1\b',
        caseSensitive: false,
      ).hasMatch(out);
      if (!enabled) return null;
      final match = RegExp(
        r'ProxyServer\s+REG_SZ\s+([^\r\n]+)',
        caseSensitive: false,
      ).firstMatch(out);
      var raw = match?.group(1)?.trim() ?? '';
      if (raw.isEmpty) return null;
      // Handle per-protocol strings like "http=127.0.0.1:7890;https=127.0.0.1:7890"
      if (raw.contains('=')) {
        final parts = raw.split(';');
        String? chosen;
        for (final p in parts) {
          final t = p.trim();
          if (t.toLowerCase().startsWith('https=')) {
            chosen = t.substring(6).trim();
            break;
          }
          if (t.toLowerCase().startsWith('http=')) {
            chosen ??= t.substring(5).trim();
          }
        }
        raw = chosen ?? '';
      }
      raw = raw.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
      return raw.isEmpty ? null : raw;
    } catch (_) {
      return null;
    }
  }
}
