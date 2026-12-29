import 'dart:convert';
import 'dart:math';

import '../services/mihomo_connection.dart';
import '../services/xray_config.dart';
import '../services/subscription_parser.dart';
import 'mihomo_routes.dart';

/// A remote subscription for the independent Mihomo client. It is kept in its own
/// SharedPreferences key, so adding or removing it never touches the main VPN profile.
class MihomoSubscription {
  final String id;
  final String name;
  final String url;

  const MihomoSubscription({
    required this.id,
    required this.name,
    required this.url,
  });

  factory MihomoSubscription.fromJson(Map<String, dynamic> json) =>
      MihomoSubscription(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? 'Subscription',
        url: json['url'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'url': url};

  static List<MihomoSubscription> decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((item) => MihomoSubscription.fromJson(item.cast<String, dynamic>()))
          .where((item) => item.url.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  static String encodeList(List<MihomoSubscription> items) =>
      jsonEncode([for (final item in items) item.toJson()]);
}

/// Builds a complete mihomo config. Mihomo itself understands YAML, URI lists and
/// base64 subscriptions, so every provider is fetched by the core via HTTP and no
/// subscription parser is needed in Dart.
///
/// The routes model (see [MihomoRoutes]) gives the traffic a node per purpose:
/// AI, streaming, development and social each become a proxy group over all
/// providers, and their domains are written as rules before the catch-all.
class MihomoConfigBuilder {
  static const groupName = MihomoRoutes.globalGroup;
  static const testUrl = 'http://cp.cloudflare.com/generate_204';

  /// One local mixed listener per purpose route, so each route can be probed for
  /// its own exit IP without touching the global mixed port (7892).
  static const routeListenerPorts = <String, int>{
    'ai': 7893,
    'streaming': 7894,
    'dev': 7895,
    'social': 7896,
  };

  /// Returns a unique local listener port for any category (built-in or custom).
  /// Built-ins keep 7893..7896; custom categories start at 7899 (skipping 7898 Concord mixed).
  static Map<String, int> listenerPortsFor(MihomoRoutes plan) {
    final map = <String, int>{};
    var nextCustomPort = 7899;
    for (final route in plan.groups) {
      if (route.isGlobal || !route.enabled) continue;
      if (route.mode == MihomoRouteMode.direct || route.mode == MihomoRouteMode.reject) {
        continue;
      }
      final builtIn = routeListenerPorts[route.id];
      if (builtIn != null) {
        map[route.id] = builtIn;
      } else {
        map[route.id] = nextCustomPort++;
      }
    }
    return map;
  }

  /// The global mixed port (also WindowsEngines.mihomoMixedPort).
  static const globalListenerPort = 7892;

  static String autoName(String id) => '$groupName-AUTO-${id.toUpperCase()}';

  static String failoverName(String id) =>
      '$groupName-FAILOVER-${id.toUpperCase()}';

  /// Loopback API port and the per-session bearer token that guards it. Without
  /// the secret any local process could read or change the core's state.
  static const controllerPort = 9090;
  static String? _controllerSecret;

  static String get controllerSecret =>
      _controllerSecret ??= _newSecret();

  static String _newSecret() {
    final random = Random.secure();
    return List<String>.generate(
      24,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  /// A label for a route group in the generated config, from its id.
  static String groupLabel(String id) =>
      id == 'global' ? groupName : '$groupName-${id.toUpperCase()}';

  /// [desktopTun] adds the block Mihomo needs on Windows to own the machine's
  /// traffic (the way NekoBox and Throne run it): a TUN adapter with automatic
  /// routes and DNS hijack, plus Mihomo's own API on loopback. Android builds
  /// its TUN in the VPN service, so it keeps the plain config.
  /// [desktopController] opens mihomo's loopback API, which the Routes page on
  /// Windows reads nodes and delays from. Android uses the bundled library and
  /// needs no API.
  ///
  /// [connection] is the app's own connection (worker, WARP or node) written as
  /// mihomo proxies, so the engine runs the picked connection and not only the
  /// subscription's nodes. Its chain proxy dials through the entry group.
  static String build(
    List<MihomoSubscription> subscriptions, {
    MihomoRoutes? routes,
    bool desktopTun = false,
    bool desktopController = false,
    int mixedPort = 7892,
    String mode = 'rule',
    String logLevel = 'warning',
    bool ipv6 = true,
    bool unifiedDelay = true,
    bool tcpConcurrent = false,
    bool allowLan = false,
    String testUrlOverride = '',
    int healthInterval = 1800,
    int healthTimeout = 5000,
    int providerInterval = 86400,
    MihomoConnection? connection,
    Map<String, List<ParsedSubNode>> cachedSubNodes = const {},
  }) {
    final healthUrl = testUrlOverride.trim().isEmpty
        ? testUrl
        : testUrlOverride.trim();
    final plan = routes ?? MihomoRoutes.defaults;
    final providers = StringBuffer();
    final uses = StringBuffer();

    final inlinedNodes = <ParsedSubNode>[];
    final usedNames = <String>{...?connection?.activeNames};
    for (var i = 0; i < subscriptions.length; i++) {
      final sub = subscriptions[i];
      final cached = cachedSubNodes[sub.url];
      if (cached != null && cached.isNotEmpty) {
        for (final node in cached) {
          if (usedNames.add(node.name)) {
            inlinedNodes.add(node);
          }
        }
        continue;
      }
      final provider = 'mili_$i';
      uses.writeln('      - $provider');
      providers
        ..writeln('  $provider:')
        ..writeln('    type: http')
        ..writeln('    url: ${_yaml(sub.url)}')
        ..writeln('    path: ./providers/$provider.yaml')
        ..writeln('    interval: $providerInterval')
        ..writeln('    health-check:')
        ..writeln('      enable: true')
        ..writeln('      url: ${_yaml(healthUrl)}')
        ..writeln('      interval: $healthInterval')
        ..writeln('      timeout: $healthTimeout');
    }
    final useList = uses.isEmpty ? '' : uses.toString().trimRight();
    final providersSection = providers.isEmpty
        ? ''
        : 'proxy-providers:\n$providers';
    final ownNames = <String>[
      ...?connection?.activeNames,
      for (final node in inlinedNodes) node.name,
    ];
    // A group with no member stops mihomo from loading the whole config
    // ("'use' or 'proxies' missing"), so an empty connection writes no groups.
    final hasNodes = ownNames.isNotEmpty || useList.isNotEmpty;
    final ownYaml = '${connection?.toYaml() ?? ''}${SubscriptionParser.renderYaml(inlinedNodes)}';
    final proxiesSection = ownYaml.trim().isEmpty ? '' : 'proxies:\n$ownYaml';

    // Reliable Iran/Global TUN DNS: plain IPv4 bootstrap + proxy-server-nameserver
    // so Worker/Proxy domains resolve immediately without blocked DoH deadlocks.
    final dns = '''
dns:
  enable: true
  ipv6: ${desktopTun ? ipv6 : false}
  respect-rules: false
  enhanced-mode: fake-ip
  fake-ip-range: 198.18.0.1/16
  fake-ip-filter:
    - "*.lan"
    - "*.local"
    - "time.*.com"
    - "ntp.*.com"
    - localhost.ptlogin2.qq.com
  default-nameserver:
    - 1.1.1.1
    - 8.8.8.8
    - 178.22.122.100
    - 10.202.10.202
  proxy-server-nameserver:
    - 1.1.1.1
    - 8.8.8.8
    - 178.22.122.100
    - 10.202.10.202
  nameserver:
    - 1.1.1.1
    - 8.8.8.8
    - https://1.1.1.1/dns-query
    - https://8.8.8.8/dns-query
''';

    final tun = desktopTun
        ? '''
# Whole-system capture on Windows: the core owns the adapter and its routes.
tun:
  enable: true
  stack: gvisor
  device: MiliMihomo
  mtu: 1500
  auto-route: true
  auto-detect-interface: true
  strict-route: true
  dns-hijack:
    - any:53
    - tcp://any:53
'''
        : '';

    final controller = desktopController || desktopTun
        ? 'external-controller: 127.0.0.1:$controllerPort\n'
              'secret: ${_yaml(controllerSecret)}\n'
        : '';

    // The global group first, then one group per enabled route. A group without
    // DIRECT is an exit lock: no node means no connection, not a direct one.
    final groups = StringBuffer();
    final listeners = StringBuffer();
    final globalLocked = plan.group('global').locked;
    groups
      ..writeln('  - name: $groupName')
      ..writeln('    type: select');
    final hasProcessExit = connection != null && connection.exitType != null;
    final hasActiveConnection =
        connection != null && !connection.isEmpty && !hasProcessExit;
    final activeConnGroup = '$groupName-ACTIVE';
    // The catch-all may fall back to direct; the exit lock removes that.
    if (!globalLocked || ownNames.isNotEmpty || hasNodes) {
      groups.writeln('    proxies:');
      // When Psiphon or Tor exit is active, put the exit proxy first so traffic
      // routes through 127.0.0.1:10829 immediately without premature url-test death.
      if (hasProcessExit) {
        for (final name in connection.activeNames) {
          groups.writeln('      - ${_yaml(name)}');
        }
      } else if (hasActiveConnection) {
        if (connection.activeNames.length == 1 || connection.preferFirstActive) {
          groups.writeln('      - ${_yaml(connection.activeNames.first)}');
        } else {
          groups.writeln('      - ${_yaml(activeConnGroup)}');
        }
      }
      if (hasNodes) {
        groups.writeln('      - ${_yaml('$groupName-AUTO')}');
      }
      for (final name in ownNames) {
        if (hasProcessExit && connection.activeNames.contains(name)) continue;
        if (hasActiveConnection &&
            (connection.activeNames.length == 1 || connection.preferFirstActive) &&
            name == connection.activeNames.first) {
          continue;
        }
        groups.writeln('      - ${_yaml(name)}');
      }
      if (!globalLocked || !hasNodes) groups.writeln('      - DIRECT');
    } else if (useList.isEmpty) {
      // Exit lock with nothing to lock onto: keep the config loadable.
      groups
        ..writeln('    proxies:')
        ..writeln('      - DIRECT');
    }
    if (useList.isNotEmpty) {
      groups
        ..writeln('    use:')
        ..writeln(useList);
    }
    if (hasActiveConnection &&
        connection.activeNames.length > 1 &&
        !connection.preferFirstActive) {
      groups
        ..writeln('  - name: $activeConnGroup')
        ..writeln('    type: url-test')
        ..writeln('    lazy: true')
        ..writeln('    url: ${_yaml(healthUrl)}')
        ..writeln('    interval: $healthInterval')
        ..writeln('    tolerance: 50')
        ..writeln('    proxies:');
      for (final name in connection.activeNames) {
        groups.writeln('      - ${_yaml(name)}');
      }
    }
    if (hasNodes) {
      groups
        ..writeln('  - name: $groupName-AUTO')
        ..writeln('    type: url-test')
        ..writeln('    lazy: true')
        ..writeln('    url: ${_yaml(healthUrl)}')
        ..writeln('    interval: $healthInterval')
        ..writeln('    tolerance: 50');
      if (ownNames.isNotEmpty) {
        groups.writeln('    proxies:');
        for (final name in ownNames) {
          groups.writeln('      - ${_yaml(name)}');
        }
      }
      if (useList.isNotEmpty) {
        groups
          ..writeln('    use:')
          ..writeln(useList);
      }
    }

    // A chain proxy dials through the entry group, which is the connection\n    // itself and moves to a living proxy by itself.
    if (connection != null && connection.isChained) {
      groups
        ..writeln('  - name: ${MihomoConnection.entryGroup}')
        ..writeln('    type: url-test')
        ..writeln('    lazy: true')
        ..writeln('    url: ${_yaml(healthUrl)}')
        ..writeln('    interval: $healthInterval')
        ..writeln('    tolerance: 50')
        ..writeln('    proxies:');
      for (final name in connection.entryNames) {
        groups.writeln('      - ${_yaml(name)}');
      }
    }

    if (connection != null && connection.exitType != null) {
      listeners
        ..writeln('  - name: mili-exit-upstream')
        ..writeln('    type: mixed')
        ..writeln('    listen: 127.0.0.1')
        ..writeln('    port: ${XrayConfigBuilder.exitUpstreamPort}')
        ..writeln('    proxy: ${MihomoConnection.entryGroup}');
    }

    final rules = StringBuffer();
    // Block QUIC (UDP:443) so browsers cleanly use HTTP/2 over TCP and never hit ERR_QUIC_PROTOCOL_ERROR.
    rules.writeln('  - AND,((NETWORK,UDP),(DST-PORT,443)),REJECT');
    final portMap = listenerPortsFor(plan);
    for (final route in plan.groups) {
      if (route.isGlobal || !route.enabled) continue;
      if (route.mode == MihomoRouteMode.direct || route.mode == MihomoRouteMode.reject) {
        final action = route.mode == MihomoRouteMode.direct ? 'DIRECT' : 'REJECT';
        for (final domain in plan.domainsOf(route)) {
          rules.writeln('  - DOMAIN-SUFFIX,$domain,$action');
        }
        for (final cidr in plan.ipCidrsOf(route)) {
          rules.writeln('  - IP-CIDR,$cidr,$action,no-resolve');
        }
        continue;
      }
      if (!hasNodes) continue;
      final label = route.groupName;
      final autoLabel = autoName(route.safeKey);
      final failoverLabel = failoverName(route.safeKey);
      // A hand-picked node can die while the tunnel stays up, and a `select`
      // group never moves by itself. Every route therefore carries a url-test
      // companion that is never lazy, so a dead node is replaced quickly.
      groups
        ..writeln('  - name: $autoLabel')
        ..writeln('    type: url-test')
        ..writeln('    lazy: true')
        ..writeln('    url: ${_yaml(healthUrl)}')
        ..writeln('    interval: $healthInterval')
        ..writeln('    tolerance: 50');
      // A group needs at least one member, with or without a subscription.
      if (ownNames.isNotEmpty) {
        groups.writeln('    proxies:');
        for (final name in ownNames) {
          groups.writeln('      - ${_yaml(name)}');
        }
      }
      if (useList.isNotEmpty) {
        groups
          ..writeln('    use:')
          ..writeln(useList);
      }

      // Zero-reload multi-egress architecture: EVERY category has an Auto (url-test),
      // a Failover (fallback, interval 60s, max-failed-times 2), and a top-level
      // Select group (`label`). Switching between Auto, Failover, or any fixed
      // node moves the selector live with ZERO core reload and ZERO disconnect.
      groups
        ..writeln('  - name: $failoverLabel')
        ..writeln('    type: fallback')
        ..writeln('    lazy: true')
        ..writeln('    url: ${_yaml(healthUrl)}')
        ..writeln('    interval: 600')
        ..writeln('    max-failed-times: 3');
      if (ownNames.isNotEmpty) {
        groups.writeln('    proxies:');
        for (final name in ownNames) {
          groups.writeln('      - ${_yaml(name)}');
        }
      }
      if (useList.isNotEmpty) {
        groups
          ..writeln('    use:')
          ..writeln(useList);
      }

      groups
        ..writeln('  - name: $label')
        ..writeln('    type: select')
        ..writeln('    proxies:')
        ..writeln('      - ${_yaml(autoLabel)}')
        ..writeln('      - ${_yaml(failoverLabel)}');
      for (final name in ownNames) {
        groups.writeln('      - ${_yaml(name)}');
      }
      if (useList.isNotEmpty) {
        groups
          ..writeln('    use:')
          ..writeln(useList);
      }
      final ruleTarget = label;

      // A dedicated local port per purpose route, for its own exit IP.
      final port = portMap[route.id];
      if (port != null) {
        listeners
          ..writeln('  - name: mili-${route.safeKey.toLowerCase()}')
          ..writeln('    type: mixed')
          ..writeln('    listen: 127.0.0.1')
          ..writeln('    port: $port')
          ..writeln('    proxy: $ruleTarget');
      }
      for (final domain in plan.domainsOf(route)) {
        rules.writeln('  - DOMAIN-SUFFIX,$domain,$ruleTarget');
      }
      for (final cidr in plan.ipCidrsOf(route)) {
        rules.writeln('  - IP-CIDR,$cidr,$ruleTarget,no-resolve');
      }
    }
    rules.writeln('  - MATCH,$groupName');
    final listenersSection = listeners.isEmpty
        ? ''
        : 'listeners:\n$listeners';

    return '''
# Generated by MiliConfig for the Mihomo engine.
mixed-port: $mixedPort
allow-lan: $allowLan
mode: $mode
log-level: $logLevel
ipv6: $ipv6
unified-delay: $unifiedDelay
tcp-concurrent: $tcpConcurrent
geodata-mode: true
geo-auto-update: false
profile:
  store-selected: true
$dns
$proxiesSection
$providersSection
$listenersSection
proxy-groups:
$groups
rules:
$rules$tun$controller''';
  }

  /// JSON-style double quoting is valid YAML and protects URLs containing `#`, `:` etc.
  static String _yaml(String value) => jsonEncode(value);
}
