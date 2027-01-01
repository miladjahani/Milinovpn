import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart' show MediaType;

import '../models/settings.dart';
import 'cloudflare_client.dart';

class CloudflareException implements Exception {
  final String message;
  const CloudflareException(this.message);

  @override
  String toString() => message;
}

class CfAccount {
  final String id;
  final String name;
  const CfAccount(this.id, this.name);
}

/// Minimal Cloudflare REST client for deploying the worker (as a Worker or as a Pages project,
/// like MiliConfig-Wizard). Every change is a full deployment: the script with its one ENV binding.
class CloudflareApi {
  static const _base = 'https://api.cloudflare.com/client/v4';
  static const workerAsset = 'worker/worker.min.js';

  /// The readable source, bundled as a fallback so a development build without
  /// the minified file can still deploy the worker.
  static const workerSourceAsset = 'worker/worker.js';

  /// The bundled worker script: the minified build when it is present and not
  /// empty, else the source file.
  static Future<String> loadWorkerSource() async {
    for (final asset in const [workerAsset, workerSourceAsset]) {
      try {
        final text = await rootBundle.loadString(asset);
        if (text.trim().isNotEmpty) return text;
      } catch (_) {
        // Missing from this build; try the next one.
      }
    }
    throw StateError('The worker script is missing from this build.');
  }

  /// The bundled worker's version, bumped with every change to worker/worker.js; deployments
  /// older than [minWorkerVersion] are redeployed automatically, the rest offer an update.
  static const workerVersion = 8;
  static const minWorkerVersion = 8;

  /// The worker's only binding (plain text): base64 of a JSON object, see [encodeEnv].

  /// Builds a MiLi-Swarm share URI (`mili://...`) for a deployed Worker or Pages host.
  static String buildSwarmUri({
    required String host,
    required String uuid,
    String? address,
    int port = 2083,
    String? sni,
    List<String> edgeIps = const [],
    List<String> relayHints = const [],
    String remark = 'MiLi-Swarm',
    String mode = 'fast',
    String? path,
    String? security,
    String xpad = '100-1000',
    String alpn = 'http/1.1',
    bool frag = true,
    bool morph = true,
    String dialMode = '',
  }) {
    final cleanHost = host.trim().replaceFirst(RegExp(r'^https?://'), '').split('/').first;
    final cleanSni = (sni != null && sni.trim().isNotEmpty) ? sni.trim() : cleanHost;
    final targetPort = (port > 0 && port <= 65535) ? port : 443;
    final isNonTls = security == 'none' || const {80, 8080, 8880, 2052, 2082, 2086, 2095}.contains(targetPort);
    final uuidPrefix = uuid.replaceAll('-', '').trim();
    final xhPath = (path != null && path.trim().isNotEmpty)
        ? path.trim()
        : '/xhttp/${uuidPrefix.length >= 8 ? uuidPrefix.substring(0, 8) : 'sync'}';
    final qp = <String, String>{
      'mode': isNonTls ? 'fast' : mode,
      'path': xhPath,
      if (isNonTls) 'security': 'none',
      'frag': (!isNonTls && frag) ? '1' : '0',
      if (!isNonTls && frag) 'fmin': '20',
      if (!isNonTls && frag) 'fmax': '60',
      if (!isNonTls && frag) 'fdelay': '10',
      if (!isNonTls && alpn.trim().toLowerCase() == 'none') 'alpn': 'none',
      if (!isNonTls && xpad.trim().isNotEmpty) 'xpad': xpad.trim(),
      if (!isNonTls) 'morph': morph ? '1' : '0',
      if (!isNonTls && cleanSni != cleanHost) 'sni': cleanSni,
    };
    final cleanRelays = relayHints
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && !e.toLowerCase().startsWith('mesh:'))
        .take(3)
        .toList();
    if (cleanRelays.isNotEmpty) {
      qp['relay'] = cleanRelays.join(',');
    }
    final cleanEdges = edgeIps
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .take(4)
        .toList();
    if (cleanEdges.isNotEmpty) {
      qp['edge'] = cleanEdges.join(',');
    }
    final dm = dialMode.trim();
    if (dm.isNotEmpty && dm.toLowerCase() != 'off' && dm.toLowerCase() != 'none') {
      qp['dialMode'] = dm;
    }
    final query = Uri(queryParameters: qp).query;
    final label = Uri.encodeComponent(remark.trim().isEmpty ? 'MiLi-Swarm' : remark.trim());
    return 'mili://${uuid.trim()}@$cleanHost:$targetPort?$query#$label';
  }

  /// Builds a standard VLESS-WS-TLS share URI (`vless://...`) for a Wizard Worker or Pages deployment.
  static String buildVlessUri({
    required String host,
    required String uuid,
    String? address,
    int port = 443,
    String? sni,
    String fingerprint = 'chrome',
    String alpn = 'http/1.1',
    List<String> proxyIps = const [],
    String dialMode = '',
    String remark = 'MiliConfig-VLESS',
  }) {
    final cleanHost = host.trim().replaceFirst(RegExp(r'^https?://'), '').split('/').first;
    final cleanAddr = (address != null && address.trim().isNotEmpty) ? address.trim() : cleanHost;
    final cleanSni = (sni != null && sni.trim().isNotEmpty) ? sni.trim() : cleanHost;
    final targetPort = (port > 0 && port <= 65535) ? port : 443;
    final cleanPip = proxyIps.map((e) => e.trim()).where((e) => e.isNotEmpty).firstOrNull;
    final path = cleanPip != null
        ? '/${uuid.trim()}?ed=2560&proxyip=${Uri.encodeQueryComponent(cleanPip)}'
        : '/${uuid.trim()}?ed=2560';
    final qp = <String, String>{
      'encryption': 'none',
      'security': 'tls',
      'sni': cleanSni,
      'fp': fingerprint.trim().isEmpty ? 'chrome' : fingerprint.trim(),
      'alpn': alpn.trim().isEmpty ? 'http/1.1' : alpn.trim(),
      'type': 'ws',
      'host': cleanHost,
      'path': path,
    };
    final dm = dialMode.trim();
    if (dm.isNotEmpty && dm.toLowerCase() != 'off' && dm.toLowerCase() != 'none') {
      qp['dialMode'] = dm;
    }
    final query = Uri(queryParameters: qp).query;
    final label = Uri.encodeComponent(remark.trim().isEmpty ? 'MiliConfig-VLESS' : remark.trim());
    final addrHost = cleanAddr.contains(':') && !cleanAddr.startsWith('[') ? '[$cleanAddr]' : cleanAddr;
    return 'vless://${uuid.trim()}@$addrHost:$targetPort?$query#$label';
  }

  /// Builds a VLESS-XHTTP-TLS share URI (`vless://...type=xhttp...`) for a Wizard Worker or Pages deployment.
  static String buildVlessXhttpUri({
    required String host,
    required String uuid,
    String? address,
    int port = 443,
    String? sni,
    String fingerprint = 'chrome',
    List<String> proxyIps = const [],
    String dialMode = '',
    String remark = 'MiliConfig-XHTTP',
  }) {
    final cleanHost = host.trim().replaceFirst(RegExp(r'^https?://'), '').split('/').first;
    final cleanAddr = (address != null && address.trim().isNotEmpty) ? address.trim() : cleanHost;
    final cleanSni = (sni != null && sni.trim().isNotEmpty) ? sni.trim() : cleanHost;
    final targetPort = (port > 0 && port <= 65535) ? port : 443;
    final cleanPip = proxyIps.map((e) => e.trim()).where((e) => e.isNotEmpty).firstOrNull;
    final path = cleanPip != null
        ? '/${uuid.trim()}/xhttp/?proxyip=${Uri.encodeQueryComponent(cleanPip)}'
        : '/${uuid.trim()}/xhttp/';
    final qp = <String, String>{
      'encryption': 'none',
      'security': 'tls',
      'sni': cleanSni,
      'fp': fingerprint.trim().isEmpty ? 'chrome' : fingerprint.trim(),
      'alpn': 'h2,http/1.1',
      'type': 'xhttp',
      'mode': 'stream-one',
      'host': cleanHost,
      'path': path,
    };
    final dm = dialMode.trim();
    if (dm.isNotEmpty && dm.toLowerCase() != 'off' && dm.toLowerCase() != 'none') {
      qp['dialMode'] = dm;
    }
    final query = Uri(queryParameters: qp).query;
    final label = Uri.encodeComponent(remark.trim().isEmpty ? 'MiliConfig-XHTTP' : remark.trim());
    final addrHost = cleanAddr.contains(':') && !cleanAddr.startsWith('[') ? '[$cleanAddr]' : cleanAddr;
    return 'vless://${uuid.trim()}@$addrHost:$targetPort?$query#$label';
  }

  /// Builds a Trojan-WS-TLS share URI (`trojan://...`) for a Wizard Worker or Pages deployment.
  static String buildTrojanUri({
    required String host,
    required String uuid,
    String? address,
    int port = 443,
    String? sni,
    String fingerprint = 'chrome',
    List<String> proxyIps = const [],
    String dialMode = '',
    String remark = 'MiliConfig-Trojan',
  }) {
    final cleanHost = host.trim().replaceFirst(RegExp(r'^https?://'), '').split('/').first;
    final cleanAddr = (address != null && address.trim().isNotEmpty) ? address.trim() : cleanHost;
    final cleanSni = (sni != null && sni.trim().isNotEmpty) ? sni.trim() : cleanHost;
    final targetPort = (port > 0 && port <= 65535) ? port : 443;
    final cleanPip = proxyIps.map((e) => e.trim()).where((e) => e.isNotEmpty).firstOrNull;
    final path = cleanPip != null
        ? '/${uuid.trim()}?ed=2560&proxyip=${Uri.encodeQueryComponent(cleanPip)}'
        : '/${uuid.trim()}?ed=2560';
    final qp = <String, String>{
      'security': 'tls',
      'sni': cleanSni,
      'fp': fingerprint.trim().isEmpty ? 'chrome' : fingerprint.trim(),
      'alpn': 'http/1.1',
      'type': 'ws',
      'host': cleanHost,
      'path': path,
    };
    final dm = dialMode.trim();
    if (dm.isNotEmpty && dm.toLowerCase() != 'off' && dm.toLowerCase() != 'none') {
      qp['dialMode'] = dm;
    }
    final query = Uri(queryParameters: qp).query;
    final label = Uri.encodeComponent(remark.trim().isEmpty ? 'MiliConfig-Trojan' : remark.trim());
    final addrHost = cleanAddr.contains(':') && !cleanAddr.startsWith('[') ? '[$cleanAddr]' : cleanAddr;
    return 'trojan://${Uri.encodeComponent(uuid.trim())}@$addrHost:$targetPort?$query#$label';
  }

  /// Builds a Shadowsocks-WS-TLS share URI (`ss://...`) for a Wizard Worker or Pages deployment.
  static String buildShadowsocksWsUri({
    required String host,
    required String uuid,
    String? address,
    int port = 443,
    List<String> proxyIps = const [],
    String remark = 'MiliConfig-SS',
  }) {
    final cleanHost = host.trim().replaceFirst(RegExp(r'^https?://'), '').split('/').first;
    final cleanAddr = (address != null && address.trim().isNotEmpty) ? address.trim() : cleanHost;
    final targetPort = (port > 0 && port <= 65535) ? port : 443;
    final cleanPip = proxyIps.map((e) => e.trim()).where((e) => e.isNotEmpty).firstOrNull;
    final path = cleanPip != null
        ? '/${uuid.trim()}/ss?proxyip=${Uri.encodeQueryComponent(cleanPip)}'
        : '/${uuid.trim()}/ss';
    final userInfo = base64UrlEncode(utf8.encode('aes-256-gcm:${uuid.trim()}')).replaceAll('=', '');
    final plugin = 'v2ray-plugin;mode=websocket;tls;host=$cleanHost;path=$path';
    final label = Uri.encodeComponent(remark.trim().isEmpty ? 'MiliConfig-SS' : remark.trim());
    final addrHost = cleanAddr.contains(':') && !cleanAddr.startsWith('[') ? '[$cleanAddr]' : cleanAddr;
    return 'ss://$userInfo@$addrHost:$targetPort/?plugin=${Uri.encodeComponent(plugin)}#$label';
  }

  static const envVar = 'ENV';

  /// ENV's value: `{v, id, pips, fb, dm}` as JSON, base64.
  /// `dm` (dialMode) defaults to `'dual'` so both Workers and Pages deployed from the
  /// setup wizard use dual-mode routing (direct + automatic CF ProxyIP failover).
  static String encodeEnv({
    required String uuid,
    required List<String> proxyIps,
    required String fallbackUrl,
    String dialMode = 'dual',
  }) =>
      base64.encode(
        utf8.encode(jsonEncode({
          'v': 1,
          'id': uuid,
          'pips': proxyIps,
          'fb': fallbackUrl,
          'dm': dialMode,
        })),
      );

  /// Token creation page with the permissions pre-selected (same set as MiliConfig-Wizard).
  static String tokenCreationUrl() {
    final permissions = jsonEncode([
      {'key': 'workers_scripts', 'type': 'edit'},
      {'key': 'page', 'type': 'edit'},
      {'key': 'dns', 'type': 'edit'},
      {'key': 'user_details', 'type': 'read'},
    ]);
    return Uri.https('dash.cloudflare.com', '/profile/api-tokens', {
      'permissionGroupKeys': permissions,
      'accountId': '*',
      'zoneId': 'all',
      'name': 'MiliConfig-Edge',
    }).toString();
  }

  /// Extracts the API token from pasted text.
  ///
  /// Cloudflare only accepts `[A-Za-z0-9_-]` in a Bearer token (anything else is
  /// error 6003/6111), so every other character is dropped. Long `cfut_` tokens that
  /// were copied across two lines are joined back together, and invisible characters
  /// and quotes disappear. For a pasted `curl ... "Authorization: Bearer <token>"`
  /// command only the part after "Bearer" is used.
  /// Throws for a Global API Key, which can't be used as a Bearer token.
  static String normalizeToken(String input) {
    var text = input;
    final bearer = text.toLowerCase().lastIndexOf('bearer');
    if (bearer >= 0) {
      text = text.substring(bearer + 6).trimLeft();
      final quote = text.indexOf(RegExp('["\']'));
      if (quote > 0) text = text.substring(0, quote);
    }
    final token = text.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
    if (token.isEmpty) throw const CloudflareException('Enter your API token');
    if (RegExp(r'^[0-9a-f]{37}$').hasMatch(token)) {
      throw const CloudflareException(
        'This looks like the Global API Key. Create an API token instead (use the button above).',
      );
    }
    if (token.length < 30) {
      throw const CloudflareException("That doesn't look like a Cloudflare API token. Copy the token itself.");
    }
    return token;
  }

  final String token;
  final http.Client _client;

  CloudflareApi(String token, {http.Client? client}) : token = normalizeToken(token), _client = client ?? CloudflareClient();

  void close() => _client.close();

  Map<String, String> get _auth => {'Authorization': 'Bearer $token'};

  Future<dynamic> _send(String method, String path, {Object? json, String? body, String? contentType}) async {
    final request = http.Request(method, Uri.parse('$_base$path'))..headers.addAll(_auth);
    if (json != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(json);
    } else if (body != null) {
      request.headers['Content-Type'] = contentType ?? 'text/plain';
      request.body = body;
    }
    return _decode(await http.Response.fromStream(await _client.send(request).timeout(const Duration(seconds: 60))));
  }

  Future<dynamic> _sendMultipart(String method, String path, void Function(http.MultipartRequest) build) async {
    final request = http.MultipartRequest(method, Uri.parse('$_base$path'))..headers.addAll(_auth);
    build(request);
    return _decode(await http.Response.fromStream(await _client.send(request).timeout(const Duration(seconds: 90))));
  }

  dynamic _decode(http.Response response) {
    Map<String, dynamic>? data;
    try {
      data = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      // Not JSON; handled below.
    }
    if (data != null && data['success'] == true) return data['result'];
    // Some endpoints (e.g. deleting a Workers custom domain) answer 2xx with an empty body.
    if (data == null && response.statusCode >= 200 && response.statusCode < 300) return null;
    String describe(Map e) {
      final chain = (e['error_chain'] as List? ?? const []).whereType<Map>().map(describe).join(', ');
      return '${e['message']}${e['code'] != null ? ' (${e['code']})' : ''}${chain.isNotEmpty ? ': $chain' : ''}';
    }

    final errors = (data?['errors'] as List? ?? const []).whereType<Map>().map(describe).join('; ');
    throw CloudflareException(errors.isNotEmpty ? errors : 'Cloudflare API error ${response.statusCode}');
  }

  /// Email of the token's user (needs User Details: Read), or '' if not available.
  Future<String> userEmail() async {
    try {
      final result = await _send('GET', '/user') as Map;
      return '${result['email'] ?? ''}';
    } on CloudflareException {
      return '';
    }
  }

  Future<List<CfAccount>> accounts() async {
    final result = await _send('GET', '/accounts?per_page=50') as List;
    return result.whereType<Map>().map((a) => CfAccount('${a['id']}', '${a['name']}')).toList();
  }

  // region workers

  Future<T> _retryTransient<T>(Future<T> Function() action, {int attempts = 3}) async {
    Object? lastError;
    for (var i = 0; i < attempts; i++) {
      try {
        return await action();
      } on CloudflareException catch (e) {
        if (_isAuthError(e)) rethrow;
        final m = e.message.toLowerCase();
        final transient = m.contains('not found') ||
            m.contains('10007') ||
            m.contains('timeout') ||
            m.contains('rate limit') ||
            m.contains('internal error') ||
            m.contains('api error 5') ||
            m.contains('api error 429');
        if (!transient || i == attempts - 1) rethrow;
        lastError = e;
      } catch (e) {
        if (i == attempts - 1) rethrow;
        lastError = e;
      }
      await Future<void>.delayed(Duration(milliseconds: 1500 * (i + 1)));
    }
    throw lastError!;
  }

  /// Returns the account's workers.dev subdomain, registering a random one if it has none yet.
  Future<String> ensureSubdomain(String accountId) async {
    try {
      final result = await _send('GET', '/accounts/$accountId/workers/subdomain') as Map;
      final sub = '${result['subdomain'] ?? ''}';
      if (sub.isNotEmpty) return sub;
    } on CloudflareException catch (e) {
      final m = e.message.toLowerCase();
      final missing = m.contains('10007') || m.contains('not found') || m.contains('404') || m.contains('does not exist');
      if (!missing) rethrow;
    }
    final name = _randomName(10);
    try {
      final result = await _send('PUT', '/accounts/$accountId/workers/subdomain', json: {'subdomain': name}) as Map;
      // Allow Cloudflare edge propagation for brand-new workers.dev subdomains.
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      return '${result['subdomain']}';
    } on CloudflareException catch (e) {
      if (_isAuthError(e)) rethrow;
      // Subdomain may have been registered concurrently; re-read once before failing.
      try {
        final existing = await _send('GET', '/accounts/$accountId/workers/subdomain') as Map;
        final sub = '${existing['subdomain'] ?? ''}';
        if (sub.isNotEmpty) return sub;
      } catch (_) {}
      rethrow;
    }
  }

  /// Uploads the worker script with its ENV binding (replacing every other binding), and its
  /// placement: none, Cloudflare's Smart Placement, or targeted at [placementRegion].
  Future<void> uploadScript(
    String accountId,
    String scriptName,
    String env, {
    String placement = 'auto',
    String placementRegion = '',
  }) async {
    final script = await loadWorkerSource();
    final metadata = {
      'main_module': 'worker.js',
      'compatibility_date': _currentCompatibilityDate(),
      'bindings': [
        {'type': 'plain_text', 'name': envVar, 'text': env},
      ],
      if (placement == 'smart')
        'placement': {'mode': 'smart'}
      else if (placement == 'targeted' && placementRegion.trim().isNotEmpty)
        'placement': {
          'mode': 'targeted',
          'region': placementRegion.trim(),
        },
    };
    await _sendMultipart('PUT', '/accounts/$accountId/workers/scripts/$scriptName', (r) {
      r.files
        ..add(
          http.MultipartFile.fromString(
            'metadata',
            jsonEncode(metadata),
            contentType: MediaType('application', 'json'),
          ),
        )
        ..add(
          http.MultipartFile.fromString(
            'worker.js',
            script,
            filename: 'worker.js',
            contentType: MediaType('application', 'javascript+module'),
          ),
        );
    });
  }

  Future<void> enableWorkersDev(String accountId, String scriptName) => _send(
    'POST',
    '/accounts/$accountId/workers/scripts/$scriptName/subdomain',
    json: {'enabled': true, 'previews_enabled': false},
  );

  /// Routes [hostname] to the worker. The hostname's zone must be on the same account.
  ///
  /// Only needs "Workers Scripts: Edit". The zone is passed by name, trying the
  /// hostname's parent domains (longest first), so no zone-read permission is needed.
  Future<void> _attachWorkerDomain(String accountId, String scriptName, String hostname) async {
    CloudflareException? lastError;
    for (final zoneName in _zoneCandidates(hostname)) {
      try {
        await _send(
          'PUT',
          '/accounts/$accountId/workers/domains',
          json: {'hostname': hostname, 'service': scriptName, 'zone_name': zoneName},
        );
        return;
      } on CloudflareException catch (e) {
        if (_isAuthError(e)) rethrow;
        lastError = e;
      }
    }
    throw CloudflareException(
      'Could not attach $hostname: ${lastError?.message ?? 'no matching zone'}. '
      'The domain must be a zone on this Cloudflare account.',
    );
  }

  Future<void> _detachWorkerDomain(String accountId, String scriptName, String hostname) async {
    final domains = await _send(
      'GET',
      '/accounts/$accountId/workers/domains?hostname=${Uri.encodeQueryComponent(hostname)}'
          '&service=${Uri.encodeQueryComponent(scriptName)}',
    ) as List;
    for (final d in domains.whereType<Map>().where((d) => '${d['hostname']}' == hostname)) {
      await _send('DELETE', '/accounts/$accountId/workers/domains/${d['id']}');
    }
  }

  // endregion

  // region pages

  /// Direct-upload deployment of the worker as Pages' `_worker.js`.
  Future<void> uploadPagesDeployment(String accountId, String projectName) async {
    final script = await loadWorkerSource();
    await _sendMultipart('POST', '/accounts/$accountId/pages/projects/$projectName/deployments', (r) {
      r.fields['manifest'] = '{}';
      r.fields['branch'] = 'main';
      r.files.add(
        http.MultipartFile.fromString(
          '_worker.js',
          script,
          filename: '_worker.js',
          contentType: MediaType('application', 'javascript'),
        ),
      );
    });
  }

  /// Pages custom domain: add it to the project and point a proxied CNAME at its [target]
  /// (*.pages.dev) host.
  Future<void> _attachPagesDomain(String accountId, String projectName, String target, String hostname) async {
    final zoneId = await _zoneIdFor(hostname);
    await _send('POST', '/accounts/$accountId/pages/projects/$projectName/domains', json: {'name': hostname});

    final records = await _send('GET', '/zones/$zoneId/dns_records?name=${Uri.encodeQueryComponent(hostname)}') as List;
    final existing = records.whereType<Map>().toList();
    final record = {'type': 'CNAME', 'name': hostname, 'content': target, 'proxied': true, 'ttl': 1};
    final cname = existing.where((r) => r['type'] == 'CNAME').firstOrNull;
    if (cname != null) {
      await _send('PUT', '/zones/$zoneId/dns_records/${cname['id']}', json: record);
    } else if (existing.any((r) => r['type'] == 'A' || r['type'] == 'AAAA')) {
      throw CloudflareException('$hostname already has an A/AAAA record. Remove it in the Cloudflare dashboard first.');
    } else {
      await _send('POST', '/zones/$zoneId/dns_records', json: record);
    }
  }

  Future<void> _detachPagesDomain(String accountId, String projectName, String target, String hostname) async {
    try {
      await _send('DELETE', '/accounts/$accountId/pages/projects/$projectName/domains/$hostname');
    } on CloudflareException catch (e) {
      if (_isAuthError(e)) rethrow; // Otherwise it was already removed.
    }
    final zoneId = await _zoneIdFor(hostname);
    final records =
        await _send('GET', '/zones/$zoneId/dns_records?type=CNAME&name=${Uri.encodeQueryComponent(hostname)}') as List;
    // Only remove the record we created (pointing at this project).
    for (final r in records.whereType<Map>().where((r) => '${r['content']}' == target)) {
      await _send('DELETE', '/zones/$zoneId/dns_records/${r['id']}');
    }
  }

  Future<String> _zoneIdFor(String hostname) async {
    for (final name in _zoneCandidates(hostname)) {
      final zones = await _send('GET', '/zones?name=${Uri.encodeQueryComponent(name)}') as List;
      if (zones.isNotEmpty) return '${(zones.first as Map)['id']}';
    }
    throw CloudflareException(
      'No Cloudflare zone found for $hostname. '
      'The domain must be on this account and the token needs DNS: Edit.',
    );
  }

  // endregion

  // region usage

  /// Workers requests in the last 24 hours (MiliConfig's GraphQL query): account total and,
  /// when [scriptName] is given, that worker alone. Free plan limit: 100,000 per day.
  Future<({int total, int worker})> workerUsage(String accountId, String scriptName) async {
    final end = DateTime.now().toUtc();
    final start = end.subtract(const Duration(hours: 24));
    final request = http.Request('POST', Uri.parse('$_base/graphql'))
      ..headers.addAll({..._auth, 'Content-Type': 'application/json'})
      ..body = jsonEncode({
        'query': r'''
          query GetUsage($accountTag: String!, $scriptName: String!, $start: String!, $end: String!) {
            viewer {
              accounts(filter: { accountTag: $accountTag }) {
                total: workersInvocationsAdaptive(limit: 100, filter: { datetime_geq: $start, datetime_leq: $end }) {
                  sum { requests }
                }
                worker: workersInvocationsAdaptive(
                  limit: 100
                  filter: { scriptName: $scriptName, datetime_geq: $start, datetime_leq: $end }
                ) {
                  sum { requests }
                }
              }
            }
          }''',
        'variables': {
          'accountTag': accountId,
          'scriptName': scriptName,
          'start': start.toIso8601String(),
          'end': end.toIso8601String(),
        },
      });
    final response = await http.Response.fromStream(await _client.send(request).timeout(const Duration(seconds: 30)));
    final Map<String, dynamic> data;
    try {
      data = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw CloudflareException('Usage query failed (HTTP ${response.statusCode})');
    }
    final errors = (data['errors'] as List? ?? const []).whereType<Map>().map((e) => '${e['message']}').toList();
    if (errors.isNotEmpty) throw CloudflareException('Usage query failed: ${errors.join('; ')}');
    final account = ((data['data'] as Map?)?['viewer'] as Map?)?['accounts'] as List?;
    if (account == null || account.isEmpty) throw const CloudflareException('No usage data for this account');
    int sum(Object? rows) => (rows as List? ?? const []).whereType<Map>().fold(
      0,
      (n, r) => n + (((r['sum'] as Map?)?['requests'] as num?)?.toInt() ?? 0),
    );
    final a = account.first as Map;
    return (total: sum(a['total']), worker: sum(a['worker']));
  }

  // endregion

  // region deployments

  /// A random name (8–18 characters) not used yet by a [type] project in the account.
  Future<String> freeName(String accountId, WorkerType type) async {
    for (var i = 0; i < 5; i++) {
      final name = _randomName(8 + _random.nextInt(11));
      final path = type == WorkerType.pages
          ? '/accounts/$accountId/pages/projects/$name'
          : '/accounts/$accountId/workers/scripts/$name/settings';
      try {
        await _send('GET', path);
      } on CloudflareException catch (e) {
        if (_isAuthError(e)) rethrow;
        return name; // Not found: free.
      }
    }
    throw const CloudflareException('Could not find a free worker name');
  }

  /// Deploys the Worker [name] with [env] (creating it or replacing it) and turns on its
  /// workers.dev route. Returns its workers.dev host.
  Future<String> deployWorker(
    String accountId,
    String name,
    String env, {
    String placement = 'auto',
    String placementRegion = '',
  }) async {
    final subdomain = await ensureSubdomain(accountId);
    await _retryTransient(
      () => uploadScript(
        accountId,
        name,
        env,
        placement: placement,
        placementRegion: placementRegion,
      ),
    );
    await _retryTransient(() => enableWorkersDev(accountId, name));
    return '$name.$subdomain.workers.dev';
  }

  /// Deploys the Pages project [name] with [env]: creates it ([create]) or sets its ENV, then
  /// uploads a deployment (variables only apply to new ones). Returns its pages.dev host.
  Future<String> deployPages(String accountId, String name, String env, {required bool create}) async {
    final compatibilityDate = _currentCompatibilityDate();
    final production = {
      'compatibility_date': compatibilityDate,
      'env_vars': {
        envVar: {'type': 'plain_text', 'value': env},
      },
    };
    dynamic project;
    if (create) {
      try {
        project = await _retryTransient(
          () => _send(
            'POST',
            '/accounts/$accountId/pages/projects',
            json: {
              'name': name,
              'production_branch': 'main',
              'deployment_configs': {
                'production': production,
              },
            },
          ),
        );
      } on CloudflareException catch (e) {
        final m = e.message.toLowerCase();
        if (m.contains('already exists') || m.contains('8000002')) {
          project = await _send(
            'PATCH',
            '/accounts/$accountId/pages/projects/$name',
            json: {
              'deployment_configs': {'production': production},
            },
          );
        } else {
          rethrow;
        }
      }
      // Brief pause so Cloudflare registers the brand-new Pages project before direct upload.
      await Future<void>.delayed(const Duration(milliseconds: 1200));
    } else {
      project = await _retryTransient(
        () => _send(
          'PATCH',
          '/accounts/$accountId/pages/projects/$name',
          json: {
            'deployment_configs': {'production': production},
          },
        ),
      );
    }
    await _retryTransient(() => uploadPagesDeployment(accountId, name));
    return '${(project as Map)['subdomain']}';
  }

  // Fixed, verified compatibility date so drifted phone clocks never cause 400 errors.
  static String _currentCompatibilityDate() => '2025-12-01';

  Future<void> attachCustomDomain(ActiveWorker w, String hostname) => w.type == WorkerType.pages
      ? _attachPagesDomain(w.accountId, w.name, w.host, hostname)
      : _attachWorkerDomain(w.accountId, w.name, hostname);

  Future<void> detachCustomDomain(ActiveWorker w, String hostname) => w.type == WorkerType.pages
      ? _detachPagesDomain(w.accountId, w.name, w.host, hostname)
      : _detachWorkerDomain(w.accountId, w.name, hostname);

  /// Deletes the Worker or Pages project [w] from Cloudflare, its custom domains first: a Pages
  /// project with a domain can't be deleted, and its CNAME record (which we created) is removed
  /// from the zone. A Workers custom domain's DNS record goes with the domain. Anything already
  /// gone is skipped.
  Future<void> deleteDeployment(ActiveWorker w) async {
    Future<void> ignoringGone(Future<void> Function() action) async {
      try {
        await action();
      } on CloudflareException catch (e) {
        if (!_isGone(e)) rethrow;
      }
    }

    if (w.type == WorkerType.pages) {
      final domains = <String>{?w.customDomain};
      await ignoringGone(() async {
        final listed = await _send('GET', '/accounts/${w.accountId}/pages/projects/${w.name}/domains') as List?;
        domains.addAll((listed ?? const []).whereType<Map>().map((d) => '${d['name']}'));
      });
      for (final domain in domains.where((d) => d.isNotEmpty && d != w.host)) {
        await ignoringGone(() => _detachPagesDomain(w.accountId, w.name, w.host, domain));
      }
      await ignoringGone(() => _send('DELETE', '/accounts/${w.accountId}/pages/projects/${w.name}'));
    } else {
      await ignoringGone(() async {
        final domains =
            await _send(
                  'GET',
                  '/accounts/${w.accountId}/workers/domains?service=${Uri.encodeQueryComponent(w.name)}',
                )
                as List? ??
            const [];
        for (final d in domains.whereType<Map>()) {
          await _send('DELETE', '/accounts/${w.accountId}/workers/domains/${d['id']}');
        }
      });
      await ignoringGone(() => _send('DELETE', '/accounts/${w.accountId}/workers/scripts/${w.name}?force=true'));
    }
  }

  // endregion

  static List<String> _zoneCandidates(String hostname) {
    final labels = hostname.split('.');
    return [for (var i = 0; i <= labels.length - 2; i++) labels.sublist(i).join('.')];
  }

  /// The thing asked for doesn't exist (any more).
  static bool _isGone(CloudflareException e) {
    final m = e.message.toLowerCase();
    return m.contains('not found') || m.contains('not_found') || m.contains('does not exist');
  }

  static bool _isAuthError(CloudflareException e) =>
      e.message.contains('(10000)') || e.message.contains('(9109)') || e.message.contains('(6003)');
}

final _random = Random.secure();

/// Random lowercase alphanumeric name (always starts with a letter for CF subdomain rules).
String _randomName(int length) {
  const letters = 'abcdefghijklmnopqrstuvwxyz';
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final first = letters[_random.nextInt(letters.length)];
  if (length <= 1) return first;
  return first + List.generate(length - 1, (_) => chars[_random.nextInt(chars.length)]).join();
}

String generateUuid() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}
