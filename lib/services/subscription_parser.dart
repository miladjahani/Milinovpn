import 'dart:convert';

import '../models/settings.dart';
import 'concord_config.dart';

/// A single node parsed from a remote Mihomo/Concord subscription (Clash YAML,
/// Base64 URI bundle, or plain-text URI list).
///
/// Storing parsed nodes locally in the app solves two critical issues:
/// 1. Nodes appear immediately in Nodes Hub and Multi-Node Routing even before
///    connecting or while offline.
/// 2. When Iran ISPs block or throttle direct `proxy-providers` downloads inside
///    the core, the cached nodes are inlined directly into the generated YAML so
///    the core starts immediately with every node available.
class ParsedSubNode {
  final String name;
  final String protocol;
  final String server;
  final int port;
  final Map<String, Object?> proxy;

  const ParsedSubNode({
    required this.name,
    required this.protocol,
    required this.server,
    required this.port,
    required this.proxy,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'protocol': protocol,
    'server': server,
    'port': port,
    'proxy': proxy,
  };

  factory ParsedSubNode.fromJson(Map<String, dynamic> json) {
    final rawProxy = json['proxy'];
    final map = rawProxy is Map
        ? rawProxy.map((k, v) => MapEntry('$k', v))
        : <String, Object?>{};
    return ParsedSubNode(
      name: '${json['name'] ?? ''}'.trim(),
      protocol: '${json['protocol'] ?? 'proxy'}'.trim(),
      server: '${json['server'] ?? ''}'.trim(),
      port: (json['port'] as num?)?.toInt() ?? 443,
      proxy: map,
    );
  }

  static Map<String, List<ParsedSubNode>> decodeMap(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final out = <String, List<ParsedSubNode>>{};
      for (final entry in decoded.entries) {
        final key = '${entry.key}';
        final val = entry.value;
        if (val is! List) continue;
        final nodes = <ParsedSubNode>[];
        for (final item in val) {
          if (item is Map) {
            final parsed = ParsedSubNode.fromJson(
              item.map((k, v) => MapEntry('$k', v)),
            );
            if (parsed.name.isNotEmpty && parsed.proxy.isNotEmpty) {
              nodes.add(parsed);
            }
          }
        }
        if (nodes.isNotEmpty) out[key] = nodes;
      }
      return out;
    } catch (_) {
      return const {};
    }
  }

  static String encodeMap(Map<String, List<ParsedSubNode>> map) => jsonEncode({
    for (final entry in map.entries)
      entry.key: [for (final node in entry.value) node.toJson()],
  });
}

/// Parses Clash/Mihomo YAML, Base64 URI lists, and plain-text URI lists into
/// normalized [ParsedSubNode] objects usable by both Mihomo and Concord.
class SubscriptionParser {
  static const int maxNodesPerSub = 250;

  static final _uriSchemeRe = RegExp(
    r'^(mili|vless|vmess|trojan|ss|shadowsocks|hy2|hysteria2|tuic|wireguard|wg|anytls|naive|naive\+https|naive\+quic|ssh|snell|socks|socks5|http|https)://',
    caseSensitive: false,
  );

  /// Parses [rawBody] into a deduplicated list of [ParsedSubNode] entries.
  static List<ParsedSubNode> parse(
    String rawBody, {
    bool nativeConcord = false,
  }) {
    final trimmed = rawBody.trim();
    if (trimmed.isEmpty) return const [];

    // 1. Clash/Mihomo YAML detection (`proxies:` top-level key).
    if (_looksLikeClashYaml(trimmed)) {
      final yamlNodes = _parseClashYaml(trimmed);
      if (yamlNodes.isNotEmpty) return _dedupe(yamlNodes);
    }

    // 2. Try Base64 decoding if it doesn't already start with a known URI scheme.
    var text = trimmed;
    if (!_hasUriLines(text)) {
      final decoded = _tryDecodeBase64(text);
      if (decoded != null && decoded.trim().isNotEmpty) {
        if (_looksLikeClashYaml(decoded)) {
          final yamlNodes = _parseClashYaml(decoded);
          if (yamlNodes.isNotEmpty) return _dedupe(yamlNodes);
        }
        text = decoded;
      }
    }

    // 3. Parse line-by-line URI list.
    final out = <ParsedSubNode>[];
    var idx = 1;
    for (final rawLine in text.split(RegExp(r'[\r\n]+'))) {
      if (out.length >= maxNodesPerSub) break;
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      if (!_uriSchemeRe.hasMatch(line)) continue;
      final label = _extractLabel(line) ?? 'Node $idx';
      if (line.toLowerCase().startsWith('mili://')) {
        final swarmNode = _parseMiliSwarmUri(line, label);
        if (swarmNode != null) {
          out.add(swarmNode);
          idx++;
        }
        continue;
      }
      final chain = ChainProxy(id: 'sub_$idx', name: label, link: line);
      final proxy = ConcordConnection.parseChainProxy(
        chain,
        'SUB',
        idx,
        nativeConcord: nativeConcord,
      );
      if (proxy == null) continue;
      // Preserve the human-readable node label from the subscription URI.
      proxy['name'] = label;
      // Enable dual-stack IPv4+IPv6 unless explicitly pinned, and apply ECH
      // SNI-hiding (outer SNI: cloudflare-ech.com) for Cloudflare Pages / Workers
      // or dialMode-tagged nodes so *.pages.dev pings & connects on Iran DPI.
      proxy.putIfAbsent('ip-version', () => 'dual');
      _applyCloudflareEchIfNeeded(
        proxy,
        rawUri: line,
        nativeConcord: nativeConcord,
      );
      final server = '${proxy['server'] ?? ''}'.trim();
      final port = (proxy['port'] as num?)?.toInt() ?? 443;
      final proto = '${proxy['type'] ?? 'proxy'}'.toUpperCase();
      if (server.isEmpty) continue;
      out.add(
        ParsedSubNode(
          name: label,
          protocol: proto,
          server: server,
          port: port,
          proxy: proxy,
        ),
      );
      idx++;
    }
    return _dedupe(out);
  }

  /// Renders a list of [ParsedSubNode] items as YAML entries for a `proxies:` block.
  static String renderYaml(List<ParsedSubNode> nodes) {
    final buf = StringBuffer();
    for (final node in nodes) {
      // MiLi-Swarm runs on its native Go bridge rather than Mihomo YAML.
      if ('${node.proxy['type'] ?? ''}'.toLowerCase() == 'mili') continue;
      final clean = Map<String, Object?>.from(node.proxy);
      _sanitizeProxyFields(clean);
      buf.write(ConcordConnection.renderProxyMap(clean));
    }
    return buf.toString();
  }

  static bool _looksLikeClashYaml(String text) {
    return RegExp(r'(^|\n)proxies\s*:', multiLine: true).hasMatch(text);
  }

  static bool _hasUriLines(String text) {
    for (final line in text.split(RegExp(r'[\r\n]+')).take(12)) {
      if (_uriSchemeRe.hasMatch(line.trim())) return true;
    }
    return false;
  }

  static String? _tryDecodeBase64(String input) {
    final cleaned = input.replaceAll(RegExp(r'\s+'), '');
    if (cleaned.length < 12) return null;
    try {
      final normalized = base64Url.normalize(
        cleaned.replaceAll('+', '-').replaceAll('/', '_'),
      );
      return utf8.decode(base64Url.decode(normalized), allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  static String? _extractLabel(String uri) {
    final hash = uri.indexOf('#');
    if (hash >= 0 && hash + 1 < uri.length) {
      try {
        final decoded = Uri.decodeComponent(uri.substring(hash + 1)).trim();
        if (decoded.isNotEmpty) return decoded;
      } catch (_) {
        final raw = uri.substring(hash + 1).trim();
        if (raw.isNotEmpty) return raw;
      }
    }
    // VMess base64 JSON carries `ps`.
    if (uri.toLowerCase().startsWith('vmess://')) {
      final decoded = _tryDecodeBase64(uri.substring(8));
      if (decoded != null) {
        try {
          final obj = jsonDecode(decoded);
          if (obj is Map && obj['ps'] != null) {
            final ps = '${obj['ps']}'.trim();
            if (ps.isNotEmpty) return ps;
          }
        } catch (_) {}
      }
    }
    return null;
  }

  /// Lightweight parser for Clash/Mihomo YAML `proxies:` blocks supporting both
  /// inline JSON-style flow maps (`- {name: ..., type: ..., server: ..., port: ...}`)
  /// and standard indented YAML mapping blocks (`- name: ...`).
  static List<ParsedSubNode> _parseClashYaml(String yaml) {
    final lines = yaml.split(RegExp(r'\r?\n'));
    var inProxies = false;
    final out = <ParsedSubNode>[];
    Map<String, Object?>? current;
    int itemIndent = -1;
    // Arbitrary-depth indentation stack: each frame holds (indent, map, keyInParent).
    final stack = <(int, Map<String, Object?>, String?)>[];

    void flushCurrent() {
      if (current == null) return;
      _sanitizeProxyFields(current!);
      final name = '${current!['name'] ?? ''}'.trim();
      final type = '${current!['type'] ?? ''}'.trim();
      final server = '${current!['server'] ?? ''}'.trim();
      final port = int.tryParse('${current!['port'] ?? ''}') ?? 443;
      if (name.isNotEmpty && type.isNotEmpty && server.isNotEmpty) {
        current!['port'] = port;
        out.add(
          ParsedSubNode(
            name: name,
            protocol: type.toUpperCase(),
            server: server,
            port: port,
            proxy: Map<String, Object?>.from(current!),
          ),
        );
      }
      current = null;
      itemIndent = -1;
      stack.clear();
    }

    for (final rawLine in lines) {
      if (out.length >= maxNodesPerSub) break;
      final raw = rawLine.replaceAll('\t', '  ');
      final trimmed = raw.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;

      final indent = raw.length - raw.trimLeft().length;
      if (indent == 0 && !trimmed.startsWith('-')) {
        if (trimmed == 'proxies:' || trimmed.startsWith('proxies:')) {
          inProxies = true;
          continue;
        }
        if (inProxies) {
          flushCurrent();
          break;
        }
        continue;
      }
      if (!inProxies) continue;

      if (trimmed.startsWith('- ') &&
          (itemIndent == -1 ? indent <= 4 : indent <= itemIndent)) {
        flushCurrent();
        final rest = trimmed.substring(2).trim();
        if (rest.startsWith('{') && rest.endsWith('}')) {
          final parsedFlow = _parseFlowMap(rest);
          if (parsedFlow != null) {
            current = parsedFlow;
            flushCurrent();
          }
          continue;
        }
        current = <String, Object?>{};
        itemIndent = indent;
        stack.add((indent, current!, null));
        _assignKv(current!, rest);
        continue;
      }

      if (current == null || stack.isEmpty) continue;

      if (trimmed.startsWith('- ')) {
        // Nested sequence item (e.g. alpn: [h2, http/1.1]).
        while (stack.length > 2 && indent < stack.last.$1) {
          stack.removeLast();
        }
        final item = _parseScalar(trimmed.substring(2).trim());
        if (stack.length >= 2) {
          final parentMap = stack[stack.length - 2].$2;
          final keyInParent = stack.last.$3;
          if (keyInParent != null) {
            final existing = parentMap[keyInParent];
            if (existing is List) {
              existing.add(item);
            } else {
              parentMap[keyInParent] = <Object?>[item];
            }
          }
        }
        continue;
      }

      while (stack.length > 1 && indent <= stack.last.$1) {
        stack.removeLast();
      }
      final target = stack.last.$2;
      final colon = trimmed.indexOf(':');
      if (colon <= 0) continue;
      final key = trimmed.substring(0, colon).trim();
      final val = trimmed.substring(colon + 1).trim();
      if (val.isEmpty) {
        final nested = <String, Object?>{};
        target[key] = nested;
        stack.add((indent, nested, key));
      } else if (val.startsWith('{') && val.endsWith('}')) {
        target[key] = _parseFlowMap(val) ?? val;
      } else if (val.startsWith('[') && val.endsWith(']')) {
        target[key] = _parseFlowList(val);
      } else {
        target[key] = _parseScalar(val);
      }
    }
    flushCurrent();
    return out;
  }

  static const _mapOnlyOptionKeys = {
    'ws-opts',
    'http-opts',
    'h2-opts',
    'grpc-opts',
    'plugin-opts',
    'reality-opts',
    'ech-opts',
    'smux',
  };

  /// Drops malformed scalar placeholders (e.g. `headers: ""`) that would cause
  /// libmihomo to reject the whole YAML profile.
  static void _sanitizeProxyFields(Map<String, Object?> map) {
    // Ensure dual-stack IPv4+IPv6 on Clash YAML nodes unless explicitly pinned,
    // and apply Cloudflare ECH SNI-hiding on *.pages.dev / *.workers.dev nodes.
    map.putIfAbsent('ip-version', () => 'dual');
    _applyCloudflareEchIfNeeded(map);
    for (final optKey in _mapOnlyOptionKeys) {
      final raw = map[optKey];
      if (raw == null) continue;
      if (raw is! Map) {
        map.remove(optKey);
        continue;
      }
      final optMap = raw is Map<String, Object?>
          ? Map<String, Object?>.from(raw)
          : raw.map((k, v) => MapEntry('$k', v));
      if (optMap.containsKey('headers')) {
        final hdrs = optMap['headers'];
        if (hdrs is! Map || hdrs.isEmpty) {
          optMap.remove('headers');
        }
      }
      if (optMap.isEmpty) {
        map.remove(optKey);
      } else {
        map[optKey] = optMap;
      }
    }
  }


  /// Detects Cloudflare Pages / Workers (`*.pages.dev`, `*.workers.dev`) or
  /// `dialMode` / SNI-spoofing tagged TLS nodes and enables Mihomo v1.19+
  /// `ech-opts` (outer SNI `cloudflare-ech.com`) so DPI cannot drop the inner
  /// `*.pages.dev` ClientHello SNI on filtered networks.
  static void _applyCloudflareEchIfNeeded(
    Map<String, Object?> proxy, {
    String rawUri = '',
    bool nativeConcord = false,
  }) {
    if (proxy.containsKey('reality-opts')) return;
    final type = '${proxy['type'] ?? ''}'.toLowerCase();
    final isTls = proxy['tls'] == true || type == 'trojan';
    if (!isTls) return;
    if (proxy.containsKey('ech-opts') || proxy['ech'] == true) return;

    final lowerUri = rawUri.toLowerCase();
    final rawExplicitDialMode = _extractDialModeFromUri(rawUri);
    final explicitDisabled = rawExplicitDialMode != null &&
        (rawExplicitDialMode.toLowerCase() == 'off' ||
            rawExplicitDialMode.toLowerCase() == 'none');
    final explicitDialMode = explicitDisabled ? null : rawExplicitDialMode;
    final hasDialModeTag = !explicitDisabled &&
        (explicitDialMode != null ||
            lowerUri.contains('snispoof=') ||
            lowerUri.contains('dm=dual'));

    final candidates = <String>[
      '${proxy['servername'] ?? ''}',
      '${proxy['sni'] ?? ''}',
      '${proxy['server'] ?? ''}',
    ];
    final wsOpts = proxy['ws-opts'];
    if (wsOpts is Map) {
      final hdrs = wsOpts['headers'];
      if (hdrs is Map && hdrs['Host'] != null) {
        candidates.add('${hdrs['Host']}');
      }
    }
    final isCloudflarePagesOrWorker = candidates.any((raw) {
      final h = raw.trim().toLowerCase();
      return h.endsWith('.pages.dev') || h.endsWith('.workers.dev');
    });

    if (!isCloudflarePagesOrWorker && !hasDialModeTag) return;

    // Emit `dial-mode` ONLY when explicitly requested in the URI (off by default
    // so standard Cloudflare Workers/Pages nodes connect cleanly out of the box).
    if (!nativeConcord && hasDialModeTag) {
      proxy.putIfAbsent(
        'dial-mode',
        () => explicitDialMode ?? 'mili.auto.cf',
      );
    }
    final explicitEch = RegExp(
      r'[?&]ech=(1|true|on)(?:&|#|$)',
      caseSensitive: false,
    ).hasMatch(rawUri);
    if (explicitEch) {
      if (nativeConcord) {
        proxy['ech'] = true;
      } else {
        proxy['ech-opts'] = <String, Object?>{
          'enable': true,
          'query-server-name': 'cloudflare-ech.com',
        };
      }
    }
    proxy.putIfAbsent('client-fingerprint', () => 'chrome');
    if (proxy['network'] == 'ws') {
      proxy.putIfAbsent('alpn', () => const ['http/1.1']);
    }
  }


  static String? _extractDialModeFromUri(String rawUri) {
    if (rawUri.isEmpty) return null;
    final m = RegExp(r'[?&]dialmode=([^&#]+)', caseSensitive: false).firstMatch(rawUri);
    if (m == null) return null;
    try {
      final v = Uri.decodeQueryComponent(m.group(1)!).trim();
      return v.isEmpty ? null : v;
    } catch (_) {
      final v = m.group(1)!.trim();
      return v.isEmpty ? null : v;
    }
  }

  static void _assignKv(Map<String, Object?> target, String line) {
    final colon = line.indexOf(':');
    if (colon <= 0) return;
    final key = line.substring(0, colon).trim();
    final val = line.substring(colon + 1).trim();
    if (val.startsWith('{') && val.endsWith('}')) {
      target[key] = _parseFlowMap(val) ?? val;
    } else if (val.startsWith('[') && val.endsWith(']')) {
      target[key] = _parseFlowList(val);
    } else {
      target[key] = _parseScalar(val);
    }
  }

  static Map<String, Object?>? _parseFlowMap(String raw) {
    // Try direct JSON first (works for JSON-style Clash flow maps).
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return decoded.map((k, v) => MapEntry('$k', v));
      }
    } catch (_) {}
    // Fallback: simple YAML flow map `{name: foo, type: vless, port: 443}`.
    final inner = raw.substring(1, raw.length - 1).trim();
    if (inner.isEmpty) return null;
    final map = <String, Object?>{};
    final parts = _splitFlowTopLevel(inner);
    for (final part in parts) {
      _assignKv(map, part.trim());
    }
    return map.isEmpty ? null : map;
  }

  static List<Object?> _parseFlowList(String raw) {
    final inner = raw.substring(1, raw.length - 1).trim();
    if (inner.isEmpty) return const [];
    return [for (final p in _splitFlowTopLevel(inner)) _parseScalar(p.trim())];
  }

  static List<String> _splitFlowTopLevel(String input) {
    final out = <String>[];
    final buf = StringBuffer();
    var depth = 0;
    var inSingle = false;
    var inDouble = false;
    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (ch == "'" && !inDouble) {
        inSingle = !inSingle;
      } else if (ch == '"' && !inSingle) {
        inDouble = !inDouble;
      } else if (!inSingle && !inDouble) {
        if (ch == '{' || ch == '[') depth++;
        if (ch == '}' || ch == ']') depth--;
        if (ch == ',' && depth == 0) {
          out.add(buf.toString());
          buf.clear();
          continue;
        }
      }
      buf.write(ch);
    }
    if (buf.isNotEmpty) out.add(buf.toString());
    return out;
  }

  static Object? _parseScalar(String raw) {
    if (raw.isEmpty) return '';
    if ((raw.startsWith('"') && raw.endsWith('"')) ||
        (raw.startsWith("'") && raw.endsWith("'"))) {
      if (raw.length >= 2) {
        return raw.substring(1, raw.length - 1);
      }
    }
    if (raw == 'true') return true;
    if (raw == 'false') return false;
    final asInt = int.tryParse(raw);
    if (asInt != null) return asInt;
    return raw;
  }

  static List<ParsedSubNode> _dedupe(List<ParsedSubNode> nodes) {
    final seen = <String, int>{};
    final out = <ParsedSubNode>[];
    for (final node in nodes) {
      final base = node.name.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
      if (base.isEmpty) continue;
      final count = (seen[base] ?? 0) + 1;
      seen[base] = count;
      final finalName = count == 1 ? base : '$base #$count';
      final proxy = Map<String, Object?>.from(node.proxy);
      proxy['name'] = finalName;
      out.add(
        ParsedSubNode(
          name: finalName,
          protocol: node.protocol,
          server: node.server,
          port: node.port,
          proxy: proxy,
        ),
      );
    }
    return out;
  }

  static ParsedSubNode? _parseMiliSwarmUri(String raw, String label) {
    try {
      final withoutFrag = raw.contains('#') ? raw.substring(0, raw.indexOf('#')) : raw;
      final uri = Uri.parse(withoutFrag);
      final host = uri.host.trim();
      if (host.isEmpty) return null;
      final uriPort = uri.hasPort ? uri.port : 443;
      final uuid = Uri.decodeComponent(uri.userInfo).trim();
      if (uuid.isEmpty) return null;
      final qp = uri.queryParameters;

      var displayServer = host;
      var displayPort = uriPort;
      final edgeRaw = (qp['edge'] ?? '').trim();
      if (edgeRaw.isNotEmpty) {
        final firstEdge = edgeRaw.split(',').first.trim();
        if (firstEdge.startsWith('[')) {
          final end = firstEdge.indexOf(']');
          if (end > 1) {
            displayServer = firstEdge.substring(1, end);
            final rest = firstEdge.substring(end + 1);
            if (rest.startsWith(':')) {
              displayPort = int.tryParse(rest.substring(1)) ?? uriPort;
            }
          }
        } else {
          final colons = ':'.allMatches(firstEdge).length;
          if (colons == 1) {
            final idx = firstEdge.lastIndexOf(':');
            final h = firstEdge.substring(0, idx).trim();
            final p = int.tryParse(firstEdge.substring(idx + 1).trim());
            if (h.isNotEmpty) displayServer = h;
            if (p != null && p > 0 && p <= 65535) displayPort = p;
          } else if (firstEdge.isNotEmpty) {
            displayServer = firstEdge;
          }
        }
      }

      return ParsedSubNode(
        name: label,
        protocol: 'MILI',
        server: displayServer,
        port: displayPort,
        proxy: {
          'name': label,
          'type': 'mili',
          'server': displayServer,
          'port': displayPort,
          'uuid': uuid,
          'uri': raw,
          'mode': (qp['mode'] ?? 'auto').trim(),
          'frag': (qp['frag'] ?? '1').trim(),
          'morph': (qp['morph'] ?? '1').trim(),
          if ((qp['path'] ?? '').trim().isNotEmpty) 'path': qp['path']!.trim(),
          if ((qp['security'] ?? '').trim().isNotEmpty) 'security': qp['security']!.trim(),
          if ((qp['xpad'] ?? '').trim().isNotEmpty) 'xpad': qp['xpad']!.trim(),
          if ((qp['alpn'] ?? '').trim().isNotEmpty) 'alpn': qp['alpn']!.trim(),
          if ((qp['relay'] ?? '').trim().isNotEmpty) 'relay': qp['relay']!.trim(),
          if ((qp['dialMode'] ?? '').trim().isNotEmpty) 'dialMode': qp['dialMode']!.trim(),
          if (edgeRaw.isNotEmpty) 'edge': edgeRaw,
          if ((qp['sni'] ?? '').trim().isNotEmpty) 'sni': qp['sni']!.trim(),
          'host': (qp['host'] ?? host).trim(),
        },
      );
    } catch (_) {
      return null;
    }
  }
}
