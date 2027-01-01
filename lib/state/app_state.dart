import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart' show PlatformException, rootBundle;
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../desktop/desktop_net.dart';
import '../desktop/portable_storage.dart';
import '../desktop/elevation.dart';
import '../desktop/desktop_tunnel.dart';
import '../desktop/desktop_updater.dart';
import '../desktop/system_proxy.dart';
import '../desktop/windows_engines.dart';
import '../models/cf_account.dart';
import '../models/mihomo_profile.dart';
import '../models/xray_subscription.dart';
import '../services/aether_config.dart';
import '../models/mihomo_routes.dart';
import '../services/mihomo_controller.dart';
import '../services/subscription_http.dart';
import '../services/subscription_parser.dart';
import '../models/settings.dart';
import '../models/theme_color.dart';
import '../models/ui_studio_prefs.dart';
import '../platform_support.dart';
import '../services/chain_proxy.dart';
import '../services/cloudflare_api.dart';
import '../services/easy_mode.dart';
import '../services/geo_assets.dart';
import '../services/local_proxy.dart';
import '../services/masque.dart';
import '../services/mihomo_channel.dart';
import '../services/concord_config.dart';
import '../services/mihomo_connection.dart';
import '../services/mili_ip_pool.dart';
import '../services/mili_live_scanner.dart';
import '../services/mitm_ca.dart';
import '../services/cloudflare_client.dart';
import '../services/my_ip.dart';
import '../services/net_errors.dart';
import '../services/proton.dart';
import '../services/tor_bridges.dart';
import '../services/update_installer.dart';
import '../services/updates.dart';
import '../services/vpn_channel.dart';
import '../services/warp.dart';
import '../services/xray_config.dart';
import '../services/build_flags.dart';
import '../ui/engine_capabilities.dart';
import '../version.dart';

/// The app's state. Settings live in three stores (see models/settings.dart): the profile,
/// [device] (this phone only) and secrets (the Cloudflare accounts with their tokens, UUIDs
/// and deployments, encrypted). Each deployment has its own VLESS settings.
class AppState extends ChangeNotifier {
  static const _kProfile = 'profile';
  static const _kDevice = 'device';
  static const _kSecretAccounts = 'cloudflareAccounts';
  static const _kMihomoSubs = 'mihomoSubscriptions';
  static const _kConcordSubs = 'concordSubscriptions';
  static const _kXraySubs = 'xraySubscriptions';
  static const wizardSubId = '__wizard__';
  static const _kSelectedXraySubNodeId = 'selectedXraySubNodeId';
  static const _kSingleNodes = 'singleNodesV1';
  static const _kWizardNodeOverrides = 'wizardNodeOverridesV1';
  static const _kSelectedMihomoNode = 'selectedMihomoNode';
  static const _kSelectedConcordNode = 'selectedConcordNode';
  static const _kMultiNodeSavedGroupIds = 'multiNodeSavedGroupIds';
  static const _kMihomoRoutes = 'mihomoRoutes';
  static const _kConcordRoutes = 'concordRoutes';
  static const _kUiStudio = 'ui_studio_prefs_v1';
  static const _kMihomoProviderInfo = 'mihomoProviderInfo';
  static const _kCachedSubNodes = 'cachedSubNodes';
  static const _kProtonIdentity = 'protonIdentity';
  static const _kProtonProfiles = 'protonProfiles';
  static const _kProtonCertificate = 'protonCertificateExpiry';

  late SharedPreferences _prefs;
  bool _ready = false;
  final _secrets = const AppSecretsStore();

  /// Persistence is ready; widget tests build the state without calling [init].
  bool get isReady => _ready;

  /// The stored profile, without the VLESS part (that's each deployment's).
  Profile _stored = const Profile();
  Profile? _profile;

  /// How configs are built: the stored profile with the selected deployment's VLESS settings.
  Profile get profile => _profile ??= _stored.updated('vless', vless.toJson());

  DeviceSettings device = const DeviceSettings();

  /// Cloudflare accounts saved on this device, each with the deployments this install made in
  /// it (secret: tokens and UUIDs).
  List<SavedCfAccount> cfAccounts = [];

  /// The independent Mihomo engine's subscriptions. Kept encrypted like the
  /// Cloudflare credentials because subscription URLs often carry tokens.
  List<MihomoSubscription> mihomoSubscriptions = [];

  /// Concord (Rust core) subscriptions, kept encrypted.
  List<MihomoSubscription> concordSubscriptions = [];
  List<XraySubscription> xraySubscriptions = [];
  List<ChainProxy> singleNodes = [];
  Map<String, ChainProxy> wizardNodeOverrides = const {};
  ChainProxy? selectedXraySubNode;

  bool isWizardNodeOverridden(String nodeId) =>
      wizardNodeOverrides.containsKey(nodeId);

  /// Default Worker and Pages nodes generated from Wizard deployments, with any
  /// user edits from NodeEditorPage layered on top so Wizard nodes behave
  /// identically to manually imported/subscription nodes in the Xray Nodes Hub.
  List<ChainProxy> get wizardNodes {
    final out = <ChainProxy>[];
    for (final entry in deployments) {
      final d = entry.deployment;
      final uuid = entry.account.uuid.trim();
      final domain = (d.customDomain ?? d.host).trim();
      if (uuid.isEmpty || domain.isEmpty) continue;
      final kind = d.type == WorkerType.pages ? 'Pages' : 'Worker';
      final v = d.vless;
      final port = v.ports.isNotEmpty ? v.ports.first : 443;
      final addr = v.cleanIps.isNotEmpty ? v.cleanIps.first.trim() : domain;
      final dm = _resolveSwarmDialMode(domain);

      void addWiz(String suffix, String label, String link) {
        final id = 'wiz_${entry.account.id}_${d.type.name}_$suffix';
        final ov = wizardNodeOverrides[id];
        out.add(ov ?? ChainProxy(id: id, name: label, link: link));
      }

      // 1. VLESS WebSocket
      addWiz(
        'vless',
        '$kind · ${d.name} (VLESS WS)',
        CloudflareApi.buildVlessUri(
          host: domain,
          uuid: uuid,
          address: addr,
          port: port,
          sni: domain,
          fingerprint: v.tlsFingerprint,
          proxyIps: v.proxyIps,
          dialMode: dm,
          remark: '$kind · ${d.name} (VLESS WS)',
        ),
      );

      // 2. VLESS XHTTP
      addWiz(
        'xhttp',
        '$kind · ${d.name} (VLESS XHTTP)',
        CloudflareApi.buildVlessXhttpUri(
          host: domain,
          uuid: uuid,
          address: addr,
          port: port,
          sni: domain,
          fingerprint: v.tlsFingerprint,
          proxyIps: v.proxyIps,
          dialMode: dm,
          remark: '$kind · ${d.name} (VLESS XHTTP)',
        ),
      );

      // 3. Trojan WebSocket
      addWiz(
        'trojan',
        '$kind · ${d.name} (Trojan WS)',
        CloudflareApi.buildTrojanUri(
          host: domain,
          uuid: uuid,
          address: addr,
          port: port,
          sni: domain,
          fingerprint: v.tlsFingerprint,
          proxyIps: v.proxyIps,
          dialMode: dm,
          remark: '$kind · ${d.name} (Trojan WS)',
        ),
      );

      // 4. Shadowsocks WebSocket
      addWiz(
        'ss',
        '$kind · ${d.name} (Shadowsocks WS)',
        CloudflareApi.buildShadowsocksWsUri(
          host: domain,
          uuid: uuid,
          address: addr,
          port: port,
          proxyIps: v.proxyIps,
          remark: '$kind · ${d.name} (Shadowsocks WS)',
        ),
      );

      // 5. MiLi-Swarm (no stale clean-IP edge override so MCI resolves live workers.dev/pages.dev IP first, matching MiLi-Panel)
      addWiz(
        'swarm',
        '$kind · ${d.name} (MiLi-Swarm)',
        CloudflareApi.buildSwarmUri(
          host: domain,
          uuid: uuid,
          address: domain,
          port: port,
          sni: domain,
          edgeIps: const [],
          relayHints: v.proxyIps,
          dialMode: dm,
          remark: '$kind · ${d.name} (MiLi-Swarm)',
        ),
      );
    }
    return out;
  }

  Future<void> saveWizardNodeOverrides(Map<String, ChainProxy> items) async {
    wizardNodeOverrides = Map.unmodifiable(items);
    notifyListeners();
    try {
      await _secrets.write(
        key: _kWizardNodeOverrides,
        value: jsonEncode({
          for (final e in wizardNodeOverrides.entries) e.key: e.value.toJson(),
        }),
      );
    } catch (_) {}
  }
  String? selectedMihomoNode;
  String? selectedConcordNode;

  /// The Mihomo engine's routes (AI, streaming, development, social, global),
  /// each with its own node. Not secret: it holds names and domains only.
  MihomoRoutes mihomoRoutes = MihomoRoutes.defaults;
  MihomoRoutes concordRoutes = MihomoRoutes.defaults;

  /// Routes active for the current Clash-like engine (Concord vs Mihomo).
  MihomoRoutes get activeClashRoutes => isConcord ? concordRoutes : mihomoRoutes;

  /// The usage and expiry the subscription panels last reported, by URL.
  Map<String, MihomoProviderInfo> mihomoProviderInfo = const {};
  Map<String, List<ParsedSubNode>> cachedSubNodes = const {};
  int _connectEpoch = 0;
  bool _disposed = false;

  /// Every deployment of the accounts in use: those with both Workers and Pages deployed.
  List<({SavedCfAccount account, Deployment deployment})> get deployments => [
    for (final a in cfAccounts.where((a) => a.isComplete))
      for (final d in a.deployments) (account: a, deployment: d),
  ];

  /// How [DeviceSettings.deployment] names a deployment.
  static String deploymentKey(SavedCfAccount a, Deployment d) =>
      '${a.id}/${d.type.name}';

  /// The deployment Worker mode connects to and Settings → VLESS edits (the first by default).
  ({SavedCfAccount account, Deployment deployment})? get selected {
    final all = deployments;
    return all
            .where(
              (e) =>
                  deploymentKey(e.account, e.deployment) == device.deployment,
            )
            .firstOrNull ??
        all.firstOrNull;
  }

  void selectDeployment(SavedCfAccount a, Deployment d) =>
      write('device.deployment', deploymentKey(a, d));

  /// Uses [a], with the same deployment type as now when it has one.
  void selectAccount(SavedCfAccount a) => selectDeployment(
    a,
    a.deployment(selected?.deployment.type ?? WorkerType.workers) ??
        a.deployments.first,
  );

  /// The selected deployment's VLESS settings.
  VlessSettings get vless =>
      selected?.deployment.vless ?? const VlessSettings();

  /// Switches to a deployment of [type] (Workers or Pages), preferring the
  /// currently selected Cloudflare account and falling back to any account
  /// that has one. Returns true if found and selected.
  bool selectDeploymentType(WorkerType type) {
    final currentAccount = selected?.account;
    if (currentAccount != null) {
      final match = currentAccount.deployment(type);
      if (match != null) {
        selectDeployment(currentAccount, match);
        return true;
      }
    }
    for (final entry in deployments) {
      if (entry.deployment.type == type) {
        selectDeployment(entry.account, entry.deployment);
        return true;
      }
    }
    return false;
  }

  /// True when any saved Cloudflare account has a deployment of [type].
  bool hasDeploymentType(WorkerType type) =>
      deployments.any((entry) => entry.deployment.type == type);

  /// All Workers and Pages deployments for the active account, used to populate
  /// Concord & Mihomo's concurrent multi-egress node pool.
  List<ActiveWorker> get accountWorkers {
    final s = selected;
    if (s == null) return const [];
    return [
      for (final d in s.account.deployments)
        ActiveWorker(
          accountId: s.account.id,
          name: d.name,
          type: d.type,
          host: d.host,
          customDomain: d.customDomain,
        ),
    ];
  }

  /// The selected deployment, as configs use it.
  ActiveWorker? get worker {
    final s = selected;
    if (s == null) return null;
    final d = s.deployment;
    return ActiveWorker(
      accountId: s.account.id,
      name: d.name,
      type: d.type,
      host: d.host,
      customDomain: d.customDomain,
    );
  }

  /// The selected deployment's VLESS UUID.
  String? get workerUuid => selected?.account.uuid;

  /// Default private DoH endpoints used before the DNS settings page has saved selections.
  List<String> get defaultPrivateDnsServers {
    if (profile.serverless.dnsSettings.fakeSniServers) return const [];
    final current = selected;
    final id = workerUuid;
    if (current == null || id == null) return const [];
    final customDomain = worker?.customDomain;
    return {
      for (final entry in deployments.where(
        (entry) => entry.account.id == current.account.id,
      ))
        'https://${entry.deployment.host}/$id',
      if (customDomain != null) 'https://$customDomain/$id',
    }.toList();
  }

  /// App theme colour, light/dark mode, font and text scale. Separate notifiers so only the
  /// theme rebuilds when appearance changes.
  final themeColor = ValueNotifier(ThemeColor.sky);
  final themeMode = ValueNotifier(ThemeMode.dark);
  final fontFamily = ValueNotifier<String>('system');
  final fontScale = ValueNotifier<double>(0.94);
  final motionEnabled = ValueNotifier<bool>(true);
  final pageTransition = ValueNotifier<String>('fade');
  final tabTransition = ValueNotifier<String>('slide');
  final meshBackground = ValueNotifier<bool>(false);
  final uiStudio = ValueNotifier<UiStudioPrefs>(UiStudioPrefs.defaults);
  final exportUnlocked = ValueNotifier<bool>(false);

  VpnStatus status = VpnStatus.disconnected;

  /// The desktop tunnel: Xray-core as a child process instead of the Android VPN service.
  final DesktopTunnel desktopTunnel = DesktopTunnel();

  /// Windows' own Tor and Mihomo processes (no-ops on other platforms).
  final WindowsTor windowsTor = WindowsTor();
  final WindowsMihomo windowsMihomo = WindowsMihomo();
  final WindowsConcord windowsConcord = WindowsConcord();
  final WindowsAether windowsAether = WindowsAether();
  final WindowsSwarm windowsSwarm = WindowsSwarm();
  String? error;
  DateTime? connectedAt;

  /// The latest release, when it is newer than this install. The home shell shows a banner;
  /// Settings can check again or install it without leaving the app.
  AppUpdate? availableUpdate;
  bool checkingUpdate = false;
  bool downloadingUpdate = false;
  double updateProgress = 0;
  String? updateError;

  /// Settings changed while connected; reconnect to apply them.
  bool needsReconnect = false;

  /// What the Psiphon / Tor exit is doing (progress while connecting, or reconnecting).
  String? exitDetail;

  /// The setup wizard is installing or showing its last page: keep it on screen even
  /// though a worker now exists.
  bool setupInProgress = false;

  /// Whether the app still needs the setup wizard: never finished (installs from before the
  /// flag count as finished when they have a deployment), or showing its last page.
  bool get needsSetup =>
      (!device.setupDone && deployments.isEmpty) || setupInProgress;

  /// Marks the wizard finished and leaves it.
  void finishSetup() {
    setupInProgress = false;
    write('device.setupDone', true);
  }

  void setSetupInProgress(bool value) {
    if (setupInProgress == value) return;
    setupInProgress = value;
    notifyListeners();
  }

  int upSpeed = 0;
  int downSpeed = 0;

  /// Bytes sent/received since the current connection started.
  int totalUp = 0;
  int totalDown = 0;
  int? pingMs;
  bool pinging = false;

  /// Exit IPs seen by Cloudflare-hosted and other sites (while connected).
  MyIps? myIps;
  bool loadingIps = false;

  /// Per-route exit of a Mihomo session: the node a route uses and the IP its
  /// own listener (see [MihomoConfigBuilder.routeListenerPorts]) reports.
  Map<String, ({String? node, IpInfo? ip})> mihomoRouteIps = const {};

  /// The phone's own address before the tunnel, used by the smart engine to
  /// prove that the exit really changed.
  IpInfo? directIpInfo;

  /// Proton VPN without an account: one identity for every profile, and the
  /// free endpoints that identity is registered with.
  ProtonIdentity? protonIdentity;
  List<ProtonProfile> protonProfiles = [];
  DateTime? protonCertificateExpiry;
  bool protonGenerating = false;
  ProtonStage? protonStage;
  String? protonError;

  /// The last generation fell back to the bundled node list (the live API was
  /// unreachable, but the stored certificate is still valid).
  bool protonUsingBundled = false;

  /// Smart connect: the stage shown under the connect button, and whether a run
  /// is in flight.
  EasyStage easyStage = EasyStage.idle;
  String easyDetail = '';
  bool easyRunning = false;
  EasyCandidate? easyChoice;

  /// This phone's address on Wi-Fi / hotspot / USB tethering (null on mobile data only).
  String? lanIp;

  /// Workers requests in the last 24 hours for the active worker's account.
  ({int total, int worker})? usage;
  bool loadingUsage = false;
  String? usageError;

  StreamSubscription<VpnStateEvent>? _stateSub;
  StreamSubscription<MihomoStateEvent>? _mihomoStateSub;
  Timer? _trafficTimer;
  Timer? _lanTimer;
  bool _trafficBusy = false;

  bool get isConnected => status == VpnStatus.connected;
  bool get isBusy =>
      status == VpnStatus.connecting || status == VpnStatus.disconnecting;

  /// The selected core; all three cores share the same connection card and status.
  String get engine => device.engine;
  bool get isMihomo => engine == 'mihomo';
  bool get isConcord => engine == 'concord';
  bool get isClashLike => engine == 'mihomo' || engine == 'concord';
  bool get isAether => engine == 'aether';

  static bool _isClashEngine(String? id) => id == 'mihomo' || id == 'concord';

  /// The core that actually carries the live session. It is fixed at connect time,
  /// so changing the selected engine mid-session cannot stop the wrong one.
  String? _activeEngine;
  bool _swarmActive = false;

  /// The core that carries the live session, or the selected one while idle.
  String? get runningEngine => _activeEngine ?? engine;

  /// The local mixed proxy port of the running engine: 7892 for Mihomo,
  /// 7898 for Concord, 10808 for Xray. Null while disconnected.
  int? get activeProxyPort {
    if (!isConnected) return null;
    final running = _activeEngine ?? engine;
    if (running == 'mihomo') return device.mihomoMixedPort;
    if (running == 'concord') return device.concordMixedPort;
    return LocalProxy.port;
  }

  // region connection type

  /// The connection types that can be used: Worker with an account that has both deployments,
  /// WARP / MASQUE once registered; Psiphon, Tor and Serverless always.
  List<ConnectionMode> get availableModes {
    final modes = <ConnectionMode>[
      for (final m in const [
        ConnectionMode.worker,
        ConnectionMode.masque,
        ConnectionMode.warp,
        ConnectionMode.psiphon,
        ConnectionMode.tor,
        ConnectionMode.serverless,
        ConnectionMode.node,
      ])
        if (EngineCapabilities.supportsMode(
              engine,
              m,
              isAndroid: VpnChannel.isSupported,
            ) &&
            switch (m) {
              ConnectionMode.worker => deployments.isNotEmpty,
              ConnectionMode.warp => profile.warp.account != null,
              ConnectionMode.masque => profile.masque.account != null,
              ConnectionMode.node => profile.chains.isNotEmpty,
              _ => true,
            })
          m,
    ];
    if (modes.isEmpty) modes.add(ConnectionMode.worker);
    return modes;
  }

  /// The chosen type, or the first available one when it can't be used (yet).
  ConnectionMode get mode {
    final chosen =
        ConnectionMode.values.asNameMap()[device.connectionType] ??
        ConnectionMode.worker;
    final available = availableModes;
    return available.contains(chosen) ? chosen : available.first;
  }

  /// Types with a Mode row on the home page: Worker's and WARP's variant, Serverless's mode or
  /// Tor's bridge.
  bool get hasModeOption =>
      mode.hasVariants ||
      mode == ConnectionMode.masque ||
      mode == ConnectionMode.serverless ||
      mode == ConnectionMode.tor;

  /// Human-readable label of the active Mode/Variant/Bridge for the current connection type.
  String get activeModeLabel => switch (mode) {
    ConnectionMode.serverless => serverlessMode.label,
    ConnectionMode.masque => masqueVariant.label(profile.masque.transport == 'h3'),
    ConnectionMode.tor => () {
      final b = device.torBridge;
      final count = profile.tor.bridges.length;
      if (b == 'custom' && count > 0) return 'Custom ($count)';
      return torBridges[b] ?? b;
    }(),
    ConnectionMode.worker || ConnectionMode.warp => variant.label(mode),
    _ => '',
  };

  /// Whether an anti-DPI variant (Fragment / Obfuscated / Browser Dialer) is active
  /// for Worker, WARP, or MASQUE.
  bool get isDpiVariantActive => switch (mode) {
    ConnectionMode.masque => masqueVariant != MasqueVariant.normal,
    ConnectionMode.worker || ConnectionMode.warp => variant != ConnectionVariant.normal,
    _ => false,
  };

  /// Applies a battle-tested WARP UDP obfuscation preset and enables Obfuscated mode.
  void applyWarpObfuscationPreset(String presetId) {
    late final List<UdpNoise> noises;
    late final Range reset;
    late final bool reserved;
    switch (presetId) {
      case 'irancell':
        noises = const [
          UdpNoise(type: NoiseType.rand, size: Range(10, 30), count: 5, delay: Range(5, 12)),
        ];
        reset = const Range(20, 40);
        reserved = true;
      case 'heavy_dpi':
        noises = const [
          UdpNoise(type: NoiseType.hex, packet: '000100082112a442', count: 2, delay: Range(1, 4)),
          UdpNoise(type: NoiseType.rand, size: Range(120, 240), count: 4, delay: Range(3, 10)),
        ];
        reset = const Range(15, 30);
        reserved = true;
      case 'stealth_burst':
        noises = const [
          UdpNoise(type: NoiseType.rand, size: Range(16, 48), count: 8, delay: Range(1, 3)),
          UdpNoise(type: NoiseType.rand, size: Range(64, 128), count: 2, delay: Range(10, 20)),
        ];
        reset = const Range(10, 25);
        reserved = true;
      default: // 'standard'
        noises = const [
          UdpNoise(type: NoiseType.rand, size: Range(50, 100), count: 3, delay: Range(1, 5)),
          UdpNoise(
            type: NoiseType.str,
            packet: 'GET / HTTP/1.1\r\nHost: www.google.com\r\n\r\n',
            count: 1,
            delay: Range(2, 6),
          ),
        ];
        reset = const Range(30, 60);
        reserved = false;
    }
    write('udpNoises', noises.map((n) => n.toJson()).toList());
    write('udpNoiseReset', reset.toJson());
    write('warp.enableReservedBytes', reserved);
    write('device.connection.warpVariant', 'obfuscated');
  }

  /// Applies a MASQUE H2 TCP Fragment or H3 UDP Noise preset and enables obfuscation.
  void applyMasquePreset(String presetId) {
    switch (presetId) {
      case 'h2_fast':
        write('masque.transport', 'h2');
        write('masque.frontSni', '');
        write('masque.fragments', [
          const Fragment(
            packets: FragmentPackets.tlsHello,
            lengths: [Range(20, 60)],
            delays: [Range(1, 3)],
          ).toJson(),
        ]);
      case 'h2_mci':
        write('masque.transport', 'h2');
        write('masque.frontSni', '');
        write('masque.fragments', [
          const Fragment(
            packets: FragmentPackets.tlsHello,
            lengths: [Range(10, 30)],
            delays: [Range(5, 15)],
          ).toJson(),
        ]);
      case 'h2_strict':
        write('masque.transport', 'h2');
        write('masque.fragments', [
          const Fragment(
            packets: FragmentPackets.tlsHello,
            lengths: [Range(1, 5)],
            delays: [Range(1, 5)],
            maxSplit: Range(64, 128),
          ).toJson(),
        ]);
      case 'h2_fronted':
        write('masque.transport', 'h2');
        write('masque.frontSni', 'www.google.com');
        write('masque.fragments', [
          const Fragment(
            packets: FragmentPackets.tlsHello,
            lengths: [Range(10, 25)],
            delays: [Range(2, 8)],
          ).toJson(),
        ]);
      case 'h3_stun':
        write('masque.transport', 'h3');
        write('masque.udpNoises', [
          const UdpNoise(
            type: NoiseType.hex,
            packet: '000100082112a442',
            count: 2,
            delay: Range(1, 4),
          ).toJson(),
          const UdpNoise(
            type: NoiseType.rand,
            size: Range(60, 140),
            count: 3,
            delay: Range(4, 10),
          ).toJson(),
        ]);
        write('masque.udpNoiseReset', const Range(20, 40).toJson());
      case 'h3_heavy':
        write('masque.transport', 'h3');
        write('masque.udpNoises', [
          const UdpNoise(
            type: NoiseType.rand,
            size: Range(80, 200),
            count: 6,
            delay: Range(2, 8),
          ).toJson(),
        ]);
        write('masque.udpNoiseReset', const Range(15, 30).toJson());
      default: // 'h3_light'
        write('masque.transport', 'h3');
        write('masque.udpNoises', [
          const UdpNoise(
            type: NoiseType.rand,
            size: Range(20, 60),
            count: 3,
            delay: Range(2, 6),
          ).toJson(),
        ]);
        write('masque.udpNoiseReset', const Range(30, 60).toJson());
    }
    setMasqueVariant(MasqueVariant.obfuscated);
  }

  /// The current type's variant (Worker and WARP; [ConnectionVariant.normal] for the others).
  ConnectionVariant get variant {
    final name = switch (mode) {
      ConnectionMode.worker => device.workerVariant,
      ConnectionMode.warp => device.warpVariant,
      _ => null,
    };
    return ConnectionVariant.values.asNameMap()[name] ??
        ConnectionVariant.normal;
  }

  /// Proxy mode: only the local SOCKS/HTTP proxy, no VPN.
  bool get proxyMode => device.appMode == AppMode.proxy;

  void setMode(ConnectionMode value) =>
      write('device.connection.type', value.name);

  /// Switches the current type's (Worker / WARP) variant.
  void setVariant(ConnectionVariant value) {
    if (!mode.hasVariants) return;
    write('device.connection.${mode.name}Variant', value.name);
  }

  MasqueVariant get masqueVariant => XrayConfigBuilder.masqueVariantOf(device);

  void setMasqueVariant(MasqueVariant value) =>
      write('device.connection.masqueVariant', value.name);

  ServerlessMode get serverlessMode =>
      XrayConfigBuilder.serverlessModeOf(device);

  void setServerlessMode(ServerlessMode value) =>
      write('device.connection.serverlessMode', value.name);

  /// Domain Fronting's CA files (miliconfig-cert.crt / .key) are on this device.
  Future<bool> hasMitmCa() => VpnChannel.mitmCaExists();

  /// Ensures miliconfig-cert.crt / .key exist in app storage without triggering
  /// system CA installation (used by Domain Fronting combined exits via SSL_CERT_FILE).
  Future<void> ensureMitmCaFiles() async {
    if (!await VpnChannel.mitmCaExists()) {
      await VpnChannel.saveMitmCa(await Isolate.run(MitmCa.generate));
    }
  }

  /// Creates Domain Fronting's CA on first use, then opens Android's CA install. Returns where
  /// miliconfig-cert.crt was saved (Android 11+), or null.
  Future<String?> installMitmCa() async {
    await ensureMitmCaFiles();
    return VpnChannel.installMitmCa();
  }

  void setAppMode(AppMode value) => write('device.appMode', value.name);

  /// The proxy node used by Node mode (a manual or subscription node).
  /// Prefers the active Xray subscription node over saved chain proxies.
  ChainProxy? get nodeChain =>
      selectedXraySubNode ??
      XrayConfigBuilder.chainFor(ConnectionMode.node, device, profile.chains);

  /// The exit node in use with the current type (chosen per type; Serverless has no chain proxy).
  ExitNode get exitNode => XrayConfigBuilder.exitFor(
    mode,
    device,
    profile.chains,
    primaryNode: mode == ConnectionMode.node ? nodeChain : null,
  );

  void setExitNode(ExitNode value) =>
      write('device.exit.nodes.${mode.name}', value.name);

  /// All usable nodes for the current connection mode.
  List<ChainProxy> get usableChains =>
      XrayConfigBuilder.chainsFor(mode, profile.chains);

  /// Usable exit chain proxies (in Node mode, excludes the active primary node and mili://).
  List<ChainProxy> get exitChainChoices => XrayConfigBuilder.exitChainsFor(
    mode,
    device,
    profile.chains,
    primaryNode: mode == ConnectionMode.node ? nodeChain : null,
  );

  ChainProxy? get exitChain => XrayConfigBuilder.exitChainFor(
    mode,
    device,
    profile.chains,
    primaryNode: mode == ConnectionMode.node ? nodeChain : null,
  );

  void setNode(ChainProxy chain) {
    selectedXraySubNode = null;
    if (_ready) unawaited(_prefs.remove(_kSelectedXraySubNodeId));
    write('device.exit.chains.node', chain.id);
  }

  void setExitChain(ChainProxy chain) => write(
    mode == ConnectionMode.node
        ? 'device.exit.chains.node_exit'
        : 'device.exit.chains.${mode.name}',
    chain.id,
  );

  /// Adds chain proxies (Settings → Chain proxies).
  void addChains(List<ChainProxy> chains) => write('chains', [
    for (final c in [...profile.chains, ...chains]) c.toJson(),
  ]);

  void deleteChain(ChainProxy chain) => write('chains', [
    for (final c in profile.chains)
      if (c.id != chain.id) c.toJson(),
  ]);

  /// [region]: an exitRegions code, or empty for the fastest (any region).
  void setExitRegion(String region) => write('device.exit.region', region);

  /// Tor type: a torBridges name.
  void setTorBridge(String bridge) =>
      write('device.connection.torBridge', bridge);

  /// Switches the main connection between the Xray and Mihomo cores. A live
  /// session is stopped first so the two VPN services can never fight over TUN.
  Future<void> setEngine(String value) async {
    if (value == engine || !const {'xray', 'mihomo', 'concord', 'aether'}.contains(value)) {
      return;
    }
    ++_connectEpoch;
    if (_swarmActive) {
      _swarmActive = false;
      if (!VpnChannel.isSupported) {
        await windowsSwarm.stop().catchError((_) {});
      } else {
        await VpnChannel.stopSwarm().catchError((_) {});
      }
    }
    if (status != VpnStatus.disconnected) {
      status = VpnStatus.disconnecting;
      notifyListeners();
      if (!VpnChannel.isSupported) {
        // Desktop: stop the running cores and proxy before the switch.
        await _disconnectDesktop();
      } else {
        // Stop the engine that is really running, not the one the selector shows,
        // then wait until its TUN is gone before the new one can start.
        final running = _activeEngine ?? engine;
        final wasClash = _isClashEngine(running);
        try {
          await (wasClash ? MihomoChannel.stop() : VpnChannel.stop());
        } catch (_) {
          // The old service may already be gone; switching still proceeds.
        }
        await _waitForNativeStop(mihomo: wasClash);
      }
    }
    _clearSession();
    write('device.engine', value);
    final currentMode =
        ConnectionMode.values.asNameMap()[device.connectionType] ??
        ConnectionMode.worker;
    if (!EngineCapabilities.supportsMode(
      value,
      currentMode,
      isAndroid: VpnChannel.isSupported,
    )) {
      final fallback = availableModes.first;
      write('device.connection.type', fallback.name);
    }
    notifyListeners();
  }

  /// Waits, bounded, until the native service reports its TUN as stopped. The
  /// two cores share one TUN slot, so the next core must not start too early.
  Future<void> _waitForNativeStop({
    bool mihomo = false,
    Duration limit = const Duration(seconds: 10),
  }) async {
    if (!VpnChannel.isSupported) return;
    final deadline = DateTime.now().add(limit);
    while (DateTime.now().isBefore(deadline)) {
      try {
        final stopped = mihomo
            ? (await MihomoChannel.status()).state == 'disconnected'
            : await VpnChannel.state() == VpnStatus.disconnected;
        if (stopped) return;
      } catch (_) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }

  /// Drops every piece of session state so a stopped or failed session never
  /// leaves a stale ping, IP, engine or reconnect flag behind.
  void _clearSession({bool clearPing = true}) {
    status = VpnStatus.disconnected;
    error = null;
    connectedAt = null;
    exitDetail = null;
    upSpeed = downSpeed = totalUp = totalDown = 0;
    if (clearPing) pingMs = null;
    myIps = null;
    mihomoRouteIps = const {};
    needsReconnect = false;
    _activeEngine = null;
    _trafficTimer?.cancel();
    _syncLanTimer();
  }

  /// Replaces the Mihomo subscription list (stored encrypted), immediately
  /// pruning stale provider cache and flagging reconnect if live.
  Future<void> saveMihomoSubscriptions(List<MihomoSubscription> items) async {
    mihomoSubscriptions = List.unmodifiable(items);
    _pruneStaleProviderInfo();
    if (isConnected && runningEngine == 'mihomo') {
      needsReconnect = true;
    }
    notifyListeners();
    try {
      await _secrets.write(
        key: _kMihomoSubs,
        value: MihomoSubscription.encodeList(mihomoSubscriptions),
      );
      if (_ready) {
        await _prefs.setString(
          _kMihomoProviderInfo,
          MihomoProviderInfo.encodeMap(mihomoProviderInfo),
        );
      }
      if (items.isNotEmpty) {
        unawaited(refreshMihomoProviderInfo());
      }
    } catch (e) {
      error = 'Mihomo subscriptions could not be saved: $e';
      notifyListeners();
    }
  }

  /// Instantly removes a single Mihomo subscription by [id].
  Future<void> removeMihomoSubscription(String id) => saveMihomoSubscriptions(
    mihomoSubscriptions.where((s) => s.id != id).toList(growable: false),
  );

  /// Replaces the Concord subscription list (stored encrypted), immediately
  /// pruning stale provider cache and flagging reconnect if live.
  Future<void> saveConcordSubscriptions(List<MihomoSubscription> items) async {
    concordSubscriptions = List.unmodifiable(items);
    _pruneStaleProviderInfo();
    if (isConnected && runningEngine == 'concord') {
      needsReconnect = true;
    }
    notifyListeners();
    try {
      await _secrets.write(
        key: _kConcordSubs,
        value: MihomoSubscription.encodeList(concordSubscriptions),
      );
      if (_ready) {
        await _prefs.setString(
          _kMihomoProviderInfo,
          MihomoProviderInfo.encodeMap(mihomoProviderInfo),
        );
      }
      if (items.isNotEmpty) {
        unawaited(refreshMihomoProviderInfo());
      }
    } catch (e) {
      error = 'Concord subscriptions could not be saved: $e';
      notifyListeners();
    }
  }

  /// Instantly removes a single Concord subscription by [id].
  Future<void> removeConcordSubscription(String id) => saveConcordSubscriptions(
    concordSubscriptions.where((s) => s.id != id).toList(growable: false),
  );

  /// Updates the name/URL of a Mihomo or Concord subscription in place.
  Future<void> updateClashSubscription(
    String id, {
    required String name,
    required String url,
    required bool isConcord,
  }) {
    final cleanName = name.trim();
    final cleanUrl = SubscriptionHttp.cleanUrl(url);
    final list = isConcord ? concordSubscriptions : mihomoSubscriptions;
    final updated = [
      for (final s in list)
        if (s.id == id)
          MihomoSubscription(
            id: s.id,
            name: cleanName.isEmpty ? s.name : cleanName,
            url: cleanUrl.isEmpty ? s.url : cleanUrl,
          )
        else
          s,
    ];
    return isConcord
        ? saveConcordSubscriptions(updated)
        : saveMihomoSubscriptions(updated);
  }

  Future<void> saveXraySubscriptions(List<XraySubscription> items) async {
    xraySubscriptions = List.unmodifiable(items);
    notifyListeners();
    try {
      await _secrets.write(
        key: _kXraySubs,
        value: XraySubscription.encodeList(xraySubscriptions),
      );
    } catch (_) {}
  }

  Future<XraySubscription> addXraySubscription({
    required String name,
    required String url,
  }) async {
    final id = 'xs_${DateTime.now().millisecondsSinceEpoch}';
    final draft = XraySubscription(
      id: id,
      name: name.trim().isEmpty ? (Uri.tryParse(url)?.host ?? 'Xray Sub') : name.trim(),
      url: url.trim(),
    );
    final fetched = await XraySubscription.fetch(draft, proxyPort: activeProxyPort);
    await saveXraySubscriptions([...xraySubscriptions, fetched]);
    return fetched;
  }

  Future<void> refreshXraySubscriptions({String? id}) async {
    if (xraySubscriptions.isEmpty) return;
    final updated = <XraySubscription>[];
    for (final s in xraySubscriptions) {
      if (id != null && s.id != id) {
        updated.add(s);
        continue;
      }
      try {
        updated.add(await XraySubscription.fetch(s, proxyPort: activeProxyPort));
      } catch (_) {
        updated.add(s);
      }
    }
    await saveXraySubscriptions(updated);
  }

  Future<void> removeXraySubscription(String id) async {
    if (selectedXraySubNode != null && selectedXraySubNode!.id.startsWith('xsub_${id}_')) {
      selectedXraySubNode = null;
      if (_ready) unawaited(_prefs.remove(_kSelectedXraySubNodeId));
    }
    await saveXraySubscriptions(
      xraySubscriptions.where((s) => s.id != id).toList(growable: false),
    );
  }

  /// Convenience helper for updating a nested `device.<path>` setting.
  Future<void> updateDevice(String path, Object? value) async {
    write('device.$path', value);
  }

  Future<void> selectXraySubNode(ChainProxy node) async {
    if (selectedXraySubNode?.id != node.id) {
      pingMs = null;
    }
    selectedXraySubNode = node;
    if (_ready) {
      await _prefs.setString(_kSelectedXraySubNodeId, node.id);
    }
    if (isClashLike) {
      if (isConcord) {
        selectedConcordNode = null;
        if (_ready) await _prefs.remove(_kSelectedConcordNode);
      } else {
        selectedMihomoNode = null;
        if (_ready) await _prefs.remove(_kSelectedMihomoNode);
      }
      final updated = activeClashRoutes.update(
        'global',
        (item) => item.copyWith(mode: MihomoRouteMode.auto, selected: null),
      );
      await saveActiveClashRoutes(updated);
    }
    await updateDevice('connection.type', 'node');
    notifyListeners();
  }

  Future<void> selectClashNode(String nodeName, {String? groupName}) async {
    final clean = nodeName.trim();
    if (clean.isEmpty) return;
    if (isConcord) {
      selectedConcordNode = clean;
      if (_ready) await _prefs.setString(_kSelectedConcordNode, clean);
    } else {
      selectedMihomoNode = clean;
      if (_ready) await _prefs.setString(_kSelectedMihomoNode, clean);
    }
    final isAutoGroup = clean.endsWith('-AUTO') ||
        clean.endsWith('-SMART') ||
        clean.endsWith('-ACTIVE') ||
        clean.contains('-AUTO-');
    final nextMode = isAutoGroup ? MihomoRouteMode.auto : MihomoRouteMode.manual;
    final routes = activeClashRoutes;
    final targetGroup = groupName != null
        ? routes.groups.where((r) => r.groupName == groupName).firstOrNull
        : routes.group('global');
    if (targetGroup != null) {
      final updated = routes.update(
        targetGroup.id,
        (item) => item.copyWith(mode: nextMode, selected: clean),
      );
      await saveActiveClashRoutes(updated);
    } else {
      notifyListeners();
    }
  }

  Future<void> saveSingleNodes(List<ChainProxy> items) async {
    singleNodes = List.unmodifiable(items);
    notifyListeners();
    try {
      await _secrets.write(
        key: _kSingleNodes,
        value: jsonEncode([for (final n in singleNodes) n.toJson()]),
      );
    } catch (_) {}
  }

  Future<ChainProxy> addSingleNode({
    required String name,
    required String link,
  }) async {
    final id = 'single_${DateTime.now().microsecondsSinceEpoch}';
    final cleanName = name.trim().isEmpty ? 'Node ${singleNodes.length + 1}' : name.trim();
    final node = ChainProxy(id: id, name: cleanName, link: link.trim());
    await saveSingleNodes([node, ...singleNodes]);
    return node;
  }

  Future<void> updateNode(ChainProxy updated, {String? subId}) async {
    if (subId == wizardSubId) {
      final next = Map<String, ChainProxy>.from(wizardNodeOverrides);
      next[updated.id] = updated;
      await saveWizardNodeOverrides(next);
    } else if (subId == null) {
      final next = [
        for (final n in singleNodes) n.id == updated.id ? updated : n,
      ];
      await saveSingleNodes(next);
    } else {
      final nextSubs = [
        for (final s in xraySubscriptions)
          if (s.id == subId)
            s.copyWith(
              nodes: [for (final n in s.nodes) n.id == updated.id ? updated : n],
            )
          else
            s,
      ];
      await saveXraySubscriptions(nextSubs);
    }
    if (selectedXraySubNode?.id == updated.id) {
      selectedXraySubNode = updated;
      notifyListeners();
    }
  }

  Future<void> deleteNode(String nodeId, {String? subId}) async {
    if (subId == wizardSubId) {
      final next = Map<String, ChainProxy>.from(wizardNodeOverrides);
      next.remove(nodeId);
      await saveWizardNodeOverrides(next);
      if (selectedXraySubNode?.id == nodeId) {
        final fresh = wizardNodes.where((n) => n.id == nodeId).firstOrNull;
        selectedXraySubNode = fresh;
        notifyListeners();
      }
      return;
    }
    if (selectedXraySubNode?.id == nodeId) {
      selectedXraySubNode = null;
      if (_ready) unawaited(_prefs.remove(_kSelectedXraySubNodeId));
    }
    if (subId == null) {
      await saveSingleNodes(
        singleNodes.where((n) => n.id != nodeId).toList(growable: false),
      );
    } else {
      final nextSubs = [
        for (final s in xraySubscriptions)
          if (s.id == subId)
            s.copyWith(
              nodes: s.nodes.where((n) => n.id != nodeId).toList(growable: false),
            )
          else
            s,
      ];
      await saveXraySubscriptions(nextSubs);
    }
  }

  Future<void> updateXraySubscription(
    String id, {
    required String name,
    required String url,
  }) async {
    final next = [
      for (final s in xraySubscriptions)
        if (s.id == id)
          s.copyWith(
            name: name.trim().isEmpty ? s.name : name.trim(),
            url: url.trim().isEmpty ? s.url : url.trim(),
          )
        else
          s,
    ];
    await saveXraySubscriptions(next);
  }

  static String protocolLabelFromLink(String link) {
    final low = link.trim().toLowerCase();
    if (low.startsWith('mili://')) return 'SWARM';
    if (low.startsWith('vless://')) return 'VLESS';
    if (low.startsWith('vmess://')) return 'VMESS';
    if (low.startsWith('trojan://')) return 'TROJAN';
    if (low.startsWith('ss://')) return 'SS';
    if (low.startsWith('hysteria2://') || low.startsWith('hy2://')) return 'HY2';
    if (low.startsWith('wireguard://') || low.startsWith('wg://') || low.contains('[interface]')) {
      return 'WG';
    }
    if (low.startsWith('socks')) return 'SOCKS';
    if (low.startsWith('http')) return 'HTTP';
    return 'NODE';
  }

  /// Human-readable active core name for dashboard & status bars across all engines.
  String get activeCoreLabel {
    if (isAether) return 'Aether';
    if (isConcord) return 'Concord';
    if (isMihomo) return 'Mihomo';
    if (_resolveActiveSwarmUri() != null) return 'MiLi-Swarm';
    return 'Xray';
  }

  /// Active selected node name across ALL cores (Xray, Swarm, Mihomo, Concord, Aether).
  String get activeNodeTitle {
    if (isAether) return 'Aether · ${device.aetherPreset.toUpperCase()}';
    if (isClashLike) {
      final directPick = (isConcord ? selectedConcordNode : selectedMihomoNode)?.trim();
      if (directPick != null && directPick.isNotEmpty) return directPick;
      final globalPick = activeClashRoutes.group('global').selected?.trim();
      final isStale = globalPick != null &&
          ((!isConcord && globalPick.startsWith('CONCORD-WORKER-')) ||
              (isConcord && globalPick.startsWith('MILI-WORKER-')));
      if (globalPick != null && globalPick.isNotEmpty && !isStale) {
        return globalPick;
      }
      final subs = isConcord ? concordSubscriptions : mihomoSubscriptions;
      if (subs.isNotEmpty) return subs.first.name;
      return isConcord ? 'Concord' : 'Mihomo';
    }
    if (mode == ConnectionMode.node) {
      final active = selectedXraySubNode ?? nodeChain;
      if (active != null && active.name.trim().isNotEmpty) return active.name.trim();
      return 'Direct Node';
    }
    if (mode == ConnectionMode.worker) {
      final w = selected?.deployment;
      if (w != null) return (w.customDomain ?? w.host).trim();
      return 'Worker';
    }
    return mode.name.toUpperCase();
  }

  /// Short protocol pill label for the active node across ALL cores.
  String get activeNodeProtocol {
    if (isAether) return device.aetherPreset.toUpperCase();
    if (isConcord) return 'Concord';
    if (isMihomo) return 'Mihomo';
    if (mode == ConnectionMode.node) {
      final active = selectedXraySubNode ?? nodeChain;
      if (active != null) return protocolLabelFromLink(active.link);
      return 'NODE';
    }
    if (mode == ConnectionMode.worker) {
      return switch (device.workerProtocol) {
        'vless_xhttp' => 'XHTTP',
        'trojan_ws' => 'Trojan',
        'shadowsocks_ws' => 'SS',
        'mili_swarm' => 'Swarm',
        _ => 'VLESS',
      };
    }
    return mode.name.toUpperCase();
  }

  void _pruneStaleProviderInfo() {
    final activeUrls = <String>{
      for (final s in mihomoSubscriptions) s.url,
      for (final s in concordSubscriptions) s.url,
    };
    if (mihomoProviderInfo.isNotEmpty) {
      final pruned = <String, MihomoProviderInfo>{
        for (final entry in mihomoProviderInfo.entries)
          if (activeUrls.contains(entry.key)) entry.key: entry.value,
      };
      if (pruned.length != mihomoProviderInfo.length) {
        mihomoProviderInfo = Map.unmodifiable(pruned);
      }
    }
    if (cachedSubNodes.isNotEmpty) {
      final prunedNodes = <String, List<ParsedSubNode>>{
        for (final entry in cachedSubNodes.entries)
          if (activeUrls.contains(entry.key)) entry.key: entry.value,
      };
      if (prunedNodes.length != cachedSubNodes.length) {
        cachedSubNodes = Map.unmodifiable(prunedNodes);
        if (_ready) {
          unawaited(
            _prefs.setString(
              _kCachedSubNodes,
              ParsedSubNode.encodeMap(cachedSubNodes),
            ),
          );
        }
      }
    }
  }

  /// True when at least one non-global category route is enabled (Mihomo / Concord).
  bool get multiNodeRoutingEnabled =>
      activeClashRoutes.groups.any((g) => !g.isGlobal && g.enabled);

  /// Toggles concurrent multi-node category routing ON or OFF for Mihomo / Concord,
  /// preserving the user's previously enabled category subset across OFF -> ON toggles.
  Future<void> setMultiNodeRoutingEnabled(bool enabled) async {
    final current = activeClashRoutes;
    if (!enabled) {
      final activeIds = [
        for (final g in current.groups)
          if (!g.isGlobal && g.enabled) g.id,
      ];
      if (_ready && activeIds.isNotEmpty) {
        await _prefs.setStringList(_kMultiNodeSavedGroupIds, activeIds);
      }
      final updated = MihomoRoutes([
        for (final g in current.groups)
          g.isGlobal ? g : g.copyWith(enabled: false),
      ]);
      await saveActiveClashRoutes(updated);
    } else {
      final savedIds = _ready
          ? (_prefs.getStringList(_kMultiNodeSavedGroupIds) ?? const <String>[])
          : const <String>[];
      final nonGlobalIds = {
        for (final g in current.groups)
          if (!g.isGlobal) g.id,
      };
      final validSaved = savedIds.where(nonGlobalIds.contains).toSet();
      final updated = MihomoRoutes([
        for (final g in current.groups)
          g.isGlobal
              ? g
              : g.copyWith(
                  enabled: validSaved.isEmpty ? true : validSaved.contains(g.id),
                ),
      ]);
      await saveActiveClashRoutes(updated);
    }
    if (isConnected && isClashLike) {
      unawaited(reconnect());
    }
  }

  /// Replaces the Mihomo routes and keeps the next connection in step. Only a
  /// structural change (a route's on/off, preset, lock, mode or domains) needs
  /// a reconnect; a node selection is pushed to the live core instead.
  Future<void> saveActiveClashRoutes(MihomoRoutes value) =>
      isConcord ? saveConcordRoutes(value) : saveMihomoRoutes(value);

  Future<void> saveConcordRoutes(MihomoRoutes value) async {
    final previous = concordRoutes;
    concordRoutes = value;
    await _prefs.setString(_kConcordRoutes, value.encode());
    if (isConnected && runningEngine == 'concord') {
      if (_routeStructureChanged(previous, value)) {
        needsReconnect = true;
      } else {
        await _applyMihomoRouteSelections();
      }
    }
    notifyListeners();
  }

  Future<void> saveMihomoRoutes(MihomoRoutes value) async {
    final previous = mihomoRoutes;
    mihomoRoutes = value;
    await _prefs.setString(_kMihomoRoutes, value.encode());
    if (isConnected && runningEngine == 'mihomo') {
      if (_routeStructureChanged(previous, value)) {
        needsReconnect = true;
      } else {
        await _applyMihomoRouteSelections();
      }
    }
    notifyListeners();
  }

  static bool _routeStructureChanged(MihomoRoutes a, MihomoRoutes b) {
    if (a.groups.length != b.groups.length) return true;
    for (final before in a.groups) {
      final after = b.group(before.id);
      final beforeDirectOrReject =
          before.mode == MihomoRouteMode.direct || before.mode == MihomoRouteMode.reject;
      final afterDirectOrReject =
          after.mode == MihomoRouteMode.direct || after.mode == MihomoRouteMode.reject;
      // Zero-reload rule: switching between auto & manual only moves the
      // category's live selector; only direct/reject or rule/enabled changes reload.
      if (before.enabled != after.enabled ||
          before.preset != after.preset ||
          before.locked != after.locked ||
          beforeDirectOrReject != afterDirectOrReject ||
          (beforeDirectOrReject && before.mode != after.mode)) {
        return true;
      }
      final x = before.domains, y = after.domains;
      if (x.length != y.length) return true;
      for (var i = 0; i < x.length; i++) {
        if (x[i] != y[i]) return true;
      }
    }
    return false;
  }

  /// Live policy sync: pushes every category's strategy/node
  /// choice to its live `select` group with ZERO core reload and ZERO disconnect.
  String _globalAutoTarget({required bool isConcord}) {
    if (isConcord) {
      final own = concordConnection(nativeConcord: isDesktopPlatform);
      if (own != null && !own.isEmpty) {
        if (own.exitType != null ||
            own.activeNames.length == 1 ||
            own.preferFirstActive) {
          return own.activeNames.first;
        }
        return '${MihomoRoutes.globalGroup}-ACTIVE';
      }
      return '${MihomoRoutes.globalGroup}-SMART';
    }
    final own = mihomoConnection();
    if (own != null && !own.isEmpty) {
      if (own.exitType != null ||
          own.activeNames.length == 1 ||
          own.preferFirstActive) {
        return own.activeNames.first;
      }
      return '${MihomoRoutes.globalGroup}-ACTIVE';
    }
    return '${MihomoRoutes.globalGroup}-AUTO';
  }

  Future<void> _applyMihomoRouteSelections() async {
    if (!isConnected || !_isClashEngine(runningEngine)) return;
    if (!MihomoController.isSupported) return;
    final isConcord = runningEngine == 'concord';
    final globalTarget = _globalAutoTarget(isConcord: isConcord);
    for (final route in activeClashRoutes.groups) {
      if (!route.isGlobal && !route.enabled) continue;
      if (route.mode == MihomoRouteMode.direct || route.mode == MihomoRouteMode.reject) {
        continue;
      }
      if (route.mode == MihomoRouteMode.auto) {
        final autoTarget = route.isGlobal
            ? globalTarget
            : MihomoConfigBuilder.autoName(route.safeKey);
        try {
          await MihomoController.select(route.groupName, autoTarget);
        } catch (_) {}
      } else if (route.mode == MihomoRouteMode.manual) {
        final selected = route.selected;
        if (selected == null || selected.isEmpty) continue;
        final isStaleCrossEngine =
            (!isConcord && selected.startsWith('CONCORD-')) ||
            (isConcord &&
                (selected.startsWith('MILI-WORKER-') ||
                    selected.startsWith('MILI-NODE-') ||
                    selected.startsWith('MILI-WARP-') ||
                    selected.startsWith('MILI-CHAIN-')));
        final target = isStaleCrossEngine
            ? (route.isGlobal
                  ? globalTarget
                  : MihomoConfigBuilder.autoName(route.safeKey))
            : selected;
        try {
          await MihomoController.select(route.groupName, target);
        } catch (_) {}
      }
    }
  }

  /// Downloads usage/expiry AND parses nodes for every Mihomo and Concord
  /// subscription so nodes appear immediately in Nodes Hub & Multi-Node Routing
  /// and are inlined into YAML even when direct provider fetch is blocked.
  Future<void> refreshMihomoProviderInfo() async {
    final allSubs = <MihomoSubscription>[
      ...mihomoSubscriptions,
      ...concordSubscriptions,
    ];
    if (allSubs.isEmpty) return;
    final uniqueUrls = <String>{for (final s in allSubs) s.url};
    final nextInfo = Map<String, MihomoProviderInfo>.of(mihomoProviderInfo);
    final nextNodes = Map<String, List<ParsedSubNode>>.of(cachedSubNodes);
    var infoChanged = false;
    var nodesChanged = false;

    await Future.wait([
        for (final url in uniqueUrls)
          () async {
            try {
              final uri = Uri.tryParse(SubscriptionHttp.cleanUrl(url));
              if (uri == null || !uri.hasScheme) return;
              final resp = await SubscriptionHttp.get(
                uri,
                headers: const {
                  'User-Agent': 'clash-verge/v2.2.3 mihomo/1.19',
                  'Accept': '*/*',
                },
                proxyPort: activeProxyPort,
                timeout: const Duration(seconds: 15),
              );
              if (resp.statusCode >= 200 && resp.statusCode < 300) {
                final header =
                    resp.headers['subscription-userinfo'] ??
                    resp.headers['Subscription-Userinfo'];
                if (header != null && header.isNotEmpty) {
                  final parsedInfo = MihomoProviderInfo.parseHeader(header);
                  if (parsedInfo != null && parsedInfo.ok) {
                    nextInfo[url] = parsedInfo;
                    infoChanged = true;
                  }
                }
                final parsedNodes = SubscriptionParser.parse(
                  resp.body,
                  nativeConcord: isDesktopPlatform,
                );
                if (parsedNodes.isNotEmpty) {
                  nextNodes[url] = parsedNodes;
                  nodesChanged = true;
                  if (nextInfo[url] == null) {
                    nextInfo[url] = const MihomoProviderInfo();
                    infoChanged = true;
                  }
                }
              } else {
                nextInfo[url] = MihomoProviderInfo(
                  upload: nextInfo[url]?.upload ?? 0,
                  download: nextInfo[url]?.download ?? 0,
                  total: nextInfo[url]?.total ?? 0,
                  expire: nextInfo[url]?.expire ?? 0,
                  error: 'HTTP ${resp.statusCode}',
                );
                infoChanged = true;
              }
            } catch (e) {
              nextInfo[url] = MihomoProviderInfo(
                upload: nextInfo[url]?.upload ?? 0,
                download: nextInfo[url]?.download ?? 0,
                total: nextInfo[url]?.total ?? 0,
                expire: nextInfo[url]?.expire ?? 0,
                error: '$e',
              );
              infoChanged = true;
            }
          }(),
    ]);

    if (infoChanged) {
      mihomoProviderInfo = Map.unmodifiable(nextInfo);
      if (_ready) {
        await _prefs.setString(
          _kMihomoProviderInfo,
          MihomoProviderInfo.encodeMap(mihomoProviderInfo),
        );
      }
    }
    if (nodesChanged) {
      cachedSubNodes = Map.unmodifiable(nextNodes);
      if (_ready) {
        await _prefs.setString(
          _kCachedSubNodes,
          ParsedSubNode.encodeMap(cachedSubNodes),
        );
      }
    }
    if ((infoChanged || nodesChanged) && !_disposed) {
      notifyListeners();
    }
  }

  /// All locally cached subscription nodes for the currently active Clash-like engine.
  List<ParsedSubNode> get activeClashCachedNodes {
    final subs = isConcord ? concordSubscriptions : mihomoSubscriptions;
    final out = <ParsedSubNode>[];
    final seen = <String>{};
    for (final s in subs) {
      for (final node in cachedSubNodes[s.url] ?? const <ParsedSubNode>[]) {
        if (seen.add(node.name)) out.add(node);
      }
    }
    return out;
  }

  /// Endpoint lookup (`server:port`) for offline/fallback TCP ping of any
  /// Mihomo/Concord node (from cached subscriptions or local worker/WARP/chain proxies).
  ({String host, int port})? clashNodeEndpoint(String nodeName) {
    for (final node in activeClashCachedNodes) {
      if (node.name == nodeName && node.server.isNotEmpty) {
        return (host: node.server, port: node.port);
      }
    }
    final proxies = isConcord
        ? (concordConnection(nativeConcord: isDesktopPlatform)?.active ??
            const <Map<String, Object?>>[])
        : (mihomoConnection()?.active ?? const <Map<String, Object?>>[]);
    for (final p in proxies) {
      if ('${p['name']}' == nodeName) {
        final server = '${p['server'] ?? ''}'.trim();
        final port = (p['port'] as num?)?.toInt() ?? 443;
        if (server.isNotEmpty) return (host: server, port: port);
      }
    }
    return null;
  }

  /// Builds local fallback groups (Worker/WARP/Chain + cached subscription nodes)
  /// so Nodes Hub and Multi-Node Routing ALWAYS display nodes even before connecting
  /// or when remote provider fetch is blocked.
  List<MihomoGroupInfo> fallbackClashGroups() {
    final ownNames = isConcord
        ? (concordConnection(nativeConcord: isDesktopPlatform)?.activeNames ??
            const <String>[])
        : (mihomoConnection()?.activeNames ?? const <String>[]);
    final subNames = [for (final n in activeClashCachedNodes) n.name];
    final allNames = <String>[
      ...ownNames,
      for (final name in subNames)
        if (!ownNames.contains(name)) name,
    ];
    if (allNames.isEmpty) return const [];
    final baseNodes = [
      for (final name in allNames) MihomoNodeInfo(name, null),
    ];
    final groups = <MihomoGroupInfo>[
      MihomoGroupInfo(
        name: MihomoConfigBuilder.groupName,
        now: activeClashRoutes.group('global').selected ?? allNames.first,
        nodes: baseNodes,
        isSelector: true,
      ),
    ];
    for (final route in activeClashRoutes.groups) {
      if (route.isGlobal || !route.enabled) continue;
      if (route.mode == MihomoRouteMode.direct ||
          route.mode == MihomoRouteMode.reject) {
        continue;
      }
      groups.add(
        MihomoGroupInfo(
          name: route.groupName,
          now: route.selected ?? allNames.first,
          nodes: baseNodes,
          isSelector: route.mode != MihomoRouteMode.auto,
        ),
      );
    }
    return groups;
  }

  void setThemeColor(ThemeColor value) =>
      write('device.theme.color', value.name);

  void setThemeMode(ThemeMode value) => write('device.theme.mode', value.name);

  void setFontFamily(String value) {
    if (!const {'OpenSans', 'JetBrainsMono', 'system'}.contains(value)) return;
    write('device.theme.font', value);
  }

  void setFontScale(double value) =>
      write('device.theme.fontScale', value.clamp(0.9, 1.3));

  void setMotionEnabled(bool value) => write('device.ui.motion', value);

  void setPageTransition(String value) {
    if (!const {'fade', 'zoom', 'slide'}.contains(value)) return;
    write('device.ui.pageTransition', value);
  }

  void setTabTransition(String value) {
    if (!const {'fade', 'slide', 'scale', 'lift'}.contains(value)) return;
    write('device.ui.tabTransition', value);
  }

  void setMeshBackground(bool value) => write('device.ui.mesh', value);

  Future<void> setUiStudio(UiStudioPrefs next) async {
    uiStudio.value = next;
    if (_ready) {
      await _prefs.setString(_kUiStudio, next.encode());
    }
    notifyListeners();
  }

  /// Restores the visual preferences without touching profiles, accounts or routing.
  void unlockExport() {
    if (!exportUnlocked.value) {
      exportUnlocked.value = true;
      notifyListeners();
    }
  }

  /// Restores the visual preferences without touching profiles, accounts or routing.
  void resetAppearance() {
    uiStudio.value = UiStudioPrefs.defaults;
    if (_ready) {
      unawaited(_prefs.remove(_kUiStudio));
    }
    _setDevice(
      device
          .updated('theme.color', ThemeColor.sky.name)
          .updated('theme.mode', ThemeMode.dark.name)
          .updated('theme.font', 'system')
          .updated('theme.fontScale', 0.94)
          .updated('ui.motion', true)
          .updated('ui.pageTransition', 'fade')
          .updated('ui.tabTransition', 'slide')
          .updated('ui.mesh', false),
      reconnect: false,
    );
  }

  // endregion

  // region configs

  XrayConfigBuilder get builder => XrayConfigBuilder(
    profile,
    device,
    worker: worker,
    uuid: workerUuid,
    overrideNode: selectedXraySubNode,
    defaultPrivateDnsServers: defaultPrivateDnsServers,
  );

  /// Builds the config used for both display and connection startup.
  Future<XrayBuild> buildConfig() => builder.build(mode, variant: variant);

  /// The app's own connection (worker, WARP or node) as mihomo proxies. Null
  /// when Mihomo cannot run the picked connection type; [mihomoConnectionError]
  /// then says why, so a subscription can still connect.
  MihomoConnection? mihomoConnection({bool strict = false}) {
    try {
      mihomoConnectionError = null;
      return MihomoConnection.of(
        profile,
        device,
        worker: worker,
        extraWorkers: accountWorkers,
        uuid: workerUuid,
        overrideNode: nodeChain,
      );
    } on StateError catch (e) {
      mihomoConnectionError = e.message;
      if (strict) rethrow;
      return null;
    }
  }

  /// Why the app's own connection cannot run on Mihomo; null when it can.
  String? mihomoConnectionError;

  /// The Mihomo config both platforms start: the app's own connection plus
  /// every subscription, with the device's settings.
  String buildMihomoConfig({
    bool desktopTun = false,
    bool desktopController = false,
    MihomoConnection? connection,
  }) => MihomoConfigBuilder.build(
    mihomoSubscriptions,
    routes: mihomoRoutes,
    connection: connection,
    desktopTun: desktopTun,
    desktopController: desktopController,
    mixedPort: device.mihomoMixedPort,
    mode: device.mihomoMode,
    logLevel: device.mihomoLogLevel,
    ipv6: device.mihomoIpv6,
    unifiedDelay: device.mihomoUnifiedDelay,
    tcpConcurrent: device.mihomoTcpConcurrent,
    allowLan: device.mihomoAllowLan,
    testUrlOverride: device.mihomoTestUrl,
    healthInterval: device.mihomoHealthInterval,
    healthTimeout: device.mihomoHealthTimeout,
    providerInterval: device.mihomoProviderInterval,
    cachedSubNodes: cachedSubNodes,
  );

  /// Why the app's own connection cannot run on Concord; null when it can.
  String? concordConnectionError;

  ConcordConnection? concordConnection({
    bool strict = false,
    bool? nativeConcord,
  }) {
    try {
      concordConnectionError = null;
      return ConcordConnection.of(
        profile,
        device,
        worker: worker,
        extraWorkers: accountWorkers,
        uuid: workerUuid,
        overrideNode: nodeChain,
        nativeConcord: nativeConcord ?? isDesktopPlatform,
      );
    } on StateError catch (e) {
      concordConnectionError = e.message;
      if (strict) rethrow;
      return null;
    }
  }

  /// The Concord YAML config for Desktop (native Rust Concord) or Android
  /// (Clash-compatible fallback). Inherits Xray DNS, routing and clean IPs
  /// when `device.concordInheritXray` is true.
  String buildConcordConfig({
    bool desktopTun = false,
    bool desktopController = false,
    bool? nativeConcord,
    ConcordConnection? connection,
  }) => ConcordConfigBuilder.build(
    concordSubscriptions,
    routes: concordRoutes,
    xrayProfile: profile,
    connection: connection,
    desktopTun: desktopTun,
    desktopController: desktopController,
    nativeConcord: nativeConcord ?? isDesktopPlatform,
    mixedPort: device.concordMixedPort,
    mode: device.concordMode,
    logLevel: device.concordLogLevel,
    tunStack: device.concordTunStack,
    congestionControl: device.concordCongestionControl,
    smartGroup: device.concordSmartGroup,
    ipv6: device.concordIpv6,
    unifiedDelay: device.concordUnifiedDelay,
    tcpConcurrent: device.concordTcpConcurrent,
    allowLan: device.concordAllowLan,
    inheritXray: device.concordInheritXray,
    testUrlOverride: device.concordTestUrl,
    healthInterval: device.concordHealthInterval,
    healthTimeout: device.concordHealthTimeout,
    providerInterval: device.concordProviderInterval,
    cachedSubNodes: cachedSubNodes,
  );

  // endregion

  // region init

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _ready = true;
    _stored = Profile.fromJson(_decodeMap(_prefs.getString(_kProfile)))
        .updated('vless', null);
    device = DeviceSettings.fromJson(_decodeMap(_prefs.getString(_kDevice)));
    mihomoRoutes = MihomoRoutes.decode(_prefs.getString(_kMihomoRoutes));
    final rawConcordRoutes = _prefs.getString(_kConcordRoutes);
    concordRoutes = rawConcordRoutes != null
        ? MihomoRoutes.decode(rawConcordRoutes)
        : mihomoRoutes;
    uiStudio.value = UiStudioPrefs.decode(_prefs.getString(_kUiStudio));
    mihomoProviderInfo = MihomoProviderInfo.decodeMap(
      _prefs.getString(_kMihomoProviderInfo),
    );
    cachedSubNodes = ParsedSubNode.decodeMap(
      _prefs.getString(_kCachedSubNodes),
    );
    if (_prefs.containsKey('configOverrides')) {
      await _prefs.remove('configOverrides');
    }

    try {
      final accounts = await _secrets.read(key: _kSecretAccounts);
      if (accounts != null) {
        cfAccounts = (jsonDecode(accounts) as List)
            .whereType<Map>()
            .map((e) => SavedCfAccount.fromJson(Map<String, dynamic>.from(e)))
            .whereType<SavedCfAccount>()
            .toList();
      }
    } catch (_) {
      // Unreadable secrets (e.g. restored from another device): set up again.
    }
    try {
      mihomoSubscriptions = MihomoSubscription.decodeList(
        await _secrets.read(key: _kMihomoSubs),
      );
      concordSubscriptions = MihomoSubscription.decodeList(
        await _secrets.read(key: _kConcordSubs),
      );
      xraySubscriptions = XraySubscription.decodeList(
        await _secrets.read(key: _kXraySubs),
      );
      final rawSingleNodes = await _secrets.read(key: _kSingleNodes);
      if (rawSingleNodes != null && rawSingleNodes.trim().isNotEmpty) {
        final decoded = jsonDecode(rawSingleNodes);
        if (decoded is List) {
          singleNodes = List.unmodifiable([
            for (final item in decoded)
              if (ChainProxy.parse(item) case final node?) node,
          ]);
        }
      }
      final rawWizOverrides = await _secrets.read(key: _kWizardNodeOverrides);
      if (rawWizOverrides != null && rawWizOverrides.trim().isNotEmpty) {
        final decoded = jsonDecode(rawWizOverrides);
        if (decoded is Map) {
          final parsed = <String, ChainProxy>{};
          for (final entry in decoded.entries) {
            if (ChainProxy.parse(entry.value) case final node?) {
              parsed[entry.key.toString()] = node;
            }
          }
          wizardNodeOverrides = Map.unmodifiable(parsed);
        }
      }
      selectedMihomoNode = _prefs.getString(_kSelectedMihomoNode);
      selectedConcordNode = _prefs.getString(_kSelectedConcordNode);
      final savedSubNodeId = _prefs.getString(_kSelectedXraySubNodeId);
      if (savedSubNodeId != null && savedSubNodeId.isNotEmpty) {
        for (final n in wizardNodes) {
          if (n.id == savedSubNodeId) {
            selectedXraySubNode = n;
            break;
          }
        }
        if (selectedXraySubNode == null) {
          for (final n in singleNodes) {
            if (n.id == savedSubNodeId) {
              selectedXraySubNode = n;
              break;
            }
          }
        }
        if (selectedXraySubNode == null) {
          for (final sub in xraySubscriptions) {
            for (final n in sub.nodes) {
              if (n.id == savedSubNodeId) {
                selectedXraySubNode = n;
                break;
              }
            }
            if (selectedXraySubNode != null) break;
          }
        }
      }
    } catch (_) {
      // A locked keystore must not block the rest of the app.
    }
    try {
      protonIdentity = ProtonIdentity.fromStored(
        await _secrets.read(key: _kProtonIdentity),
      );
      final profiles = await _secrets.read(key: _kProtonProfiles);
      if (profiles != null && profiles.isNotEmpty) {
        protonProfiles = (jsonDecode(profiles) as List)
            .whereType<Map>()
            .map((e) => ProtonProfile.fromJson(Map<String, dynamic>.from(e)))
            .where((p) => p.server.entryIp.isNotEmpty && p.server.peerPublicKey.isNotEmpty)
            .toList();
      }
      final expiry = await _secrets.read(key: _kProtonCertificate);
      final millis = int.tryParse(expiry ?? '');
      if (millis != null && millis > 0) {
        protonCertificateExpiry = DateTime.fromMillisecondsSinceEpoch(millis);
      }
    } catch (_) {
      // A locked keystore must not block the rest of the app.
    }
    _applyDeviceSideEffects();

    // The state events come from the Android VPN service; a desktop build has none.
    if (VpnChannel.isSupported) {
      _stateSub = VpnChannel.states.listen(_onVpnState);
      _mihomoStateSub = MihomoChannel.states.listen(
        _onMihomoState,
        onError: (_) {},
      );
    }
    CloudflareClient.tunnelPort = () => activeProxyPort;
    // A desktop core that stops on its own (a crash, a lost adapter) must not leave the
    // app showing protection that is gone.
    desktopTunnel.onUnexpectedExit = _onDesktopCoreExit;
    windowsTor.onUnexpectedExit = (reason) =>
        _onDesktopCoreExit('Tor: $reason');
    windowsMihomo.onUnexpectedExit = (reason) =>
        _onDesktopCoreExit('Mihomo: $reason');
    windowsConcord.onUnexpectedExit = (reason) =>
        _onDesktopCoreExit('Concord: $reason');
    windowsAether.onUnexpectedExit = (reason) => _onDesktopCoreExit('Aether: $reason');
    notifyListeners();
    _redeployDue();
    unawaited(refreshUsage());
    unawaited(refreshLanIp());
    if (isDesktopPlatform) unawaited(SystemProxy.recover());
    _syncLanTimer();
  }

  /// Polls the LAN address only while it can change what the user sees: LAN
  /// sharing is on, or a tunnel is up. Otherwise the timer is stopped.
  void _syncLanTimer() {
    final needed = device.lanSharing || isConnected;
    if (needed) {
      _lanTimer ??= Timer.periodic(
        const Duration(seconds: 5),
        (_) => refreshLanIp(),
      );
    } else {
      _lanTimer?.cancel();
      _lanTimer = null;
    }
  }

  static Map<String, dynamic> _decodeMap(String? raw) {
    if (raw == null) return {};
    try {
      final v = jsonDecode(raw);
      return v is Map ? Map<String, dynamic>.from(v) : {};
    } catch (_) {
      return {};
    }
  }

  @override
  void dispose() {
    _disposed = true;
    // The desktop tunnel is stopped by [shutdownDesktop] before the window closes; doing the
    // async work here would run long after the widget tree is gone.
    unawaited(desktopTunnel.stop().catchError((_) {}));
    _stateSub?.cancel();
    _mihomoStateSub?.cancel();
    _trafficTimer?.cancel();
    _lanTimer?.cancel();
    themeColor.dispose();
    themeMode.dispose();
    fontFamily.dispose();
    fontScale.dispose();
    motionEnabled.dispose();
    pageTransition.dispose();
    tabTransition.dispose();
    meshBackground.dispose();
    uiStudio.dispose();
    exportUnlocked.dispose();
    super.dispose();
  }

  // endregion

  // region reading and writing settings

  /// A setting by path: "device.…" reads [device], anything else [profile]
  /// (e.g. "vless.ech.enabled", the selected deployment's).
  Object? read(String path) => path.startsWith('device.')
      ? readPath(device.toJson(), path.substring(7))
      : readPath(profile.toJson(), path);

  String readString(String path) => '${read(path) ?? ''}';

  bool readBool(String path) => read(path) == true;

  int readInt(String path) => (read(path) as num?)?.toInt() ?? 0;

  List<String> readList(String path) =>
      (read(path) as List? ?? const []).map((e) => '$e').toList();

  /// Sets a setting by path (see [read]). Empty strings mean "not set".
  void write(String path, Object? value) {
    if (value is String && value.trim().isEmpty) value = null;
    if (path.startsWith('device.')) {
      _setDevice(
        device.updated(path.substring(7), value),
        reconnect:
            !path.startsWith('device.theme.') &&
            !path.startsWith('device.ui.') &&
            !path.startsWith('device.dashboard.'),
      );
    } else if (path.startsWith('vless.')) {
      _setVless(
        VlessSettings.parse(
          writePath(vless.toJson(), path.substring(6), value),
        ),
      );
    } else {
      _setProfile(profile.updated(path, value));
    }
  }

  /// Stores [value]; its VLESS part goes to the selected deployment.
  void _setProfile(Profile value) {
    _stored = value.updated('vless', null);
    _profile = null;
    _prefs.setString(_kProfile, jsonEncode(_stored.toSparseJson()));
    _markChangedWhileConnected();
    if (jsonEncode(value.vless.toJson()) != jsonEncode(vless.toJson())) {
      _setVless(value.vless);
    }
    notifyListeners();
  }

  /// Saves the selected deployment's VLESS settings. A new proxy IPs list or fallback website
  /// (its ENV) is deployed right away.
  void _setVless(VlessSettings value) {
    final s = selected;
    if (s == null) return;
    final old = s.deployment.vless;
    final envChanged =
        jsonEncode(old.proxyIps) != jsonEncode(value.proxyIps) ||
        old.fallbackUrl != value.fallbackUrl;
    // Placement is part of the script upload's metadata, so a change needs a redeploy too.
    final scriptChanged =
        envChanged ||
        old.placement != value.placement ||
        old.placementRegion != value.placementRegion;
    _putDeployment(
      s.account,
      s.deployment.copyWith(vless: value, pending: scriptChanged ? true : null),
    );
    _markChangedWhileConnected();
    notifyListeners();
    if (scriptChanged) unawaited(redeploy(s.account, s.deployment.type));
  }

  void _setDevice(DeviceSettings value, {bool reconnect = true}) {
    device = value;
    _profile = null;
    _prefs.setString(_kDevice, jsonEncode(device.toSparseJson()));
    _applyDeviceSideEffects();
    if (reconnect) _markChangedWhileConnected();
    notifyListeners();
  }

  void _applyDeviceSideEffects() {
    LocalProxy.credentials = device.lanAuth;
    themeColor.value = ThemeColor.fromName(device.themeColor);
    themeMode.value =
        ThemeMode.values.asNameMap()[device.themeMode] ?? ThemeMode.system;
    fontFamily.value = device.fontFamily;
    fontScale.value = device.fontScale;
    motionEnabled.value = device.motionEnabled;
    pageTransition.value = device.pageTransition;
    tabTransition.value = device.tabTransition;
    meshBackground.value = device.meshBackground;
  }

  /// Defaults everywhere except the private parts and the configured clean IPs and endpoints.
  void resetSettings() {
    final current = profile;
    _setProfile(
      current
          .keepingPrivate(const Profile())
          .updated('vless.cleanIps', current.vless.cleanIps)
          .updated('warp.endpoints', current.warp.endpoints)
          .updated('masque.endpoints', current.masque.endpoints),
    );
  }

  void _markChangedWhileConnected() {
    if (status != VpnStatus.disconnected) needsReconnect = true;
  }

  // endregion

  // region settings file

  static const _settingsFileFormat = 'miliconfig-settings';

  /// A settings file to share: the profile (VLESS: the selected deployment's) without the
  /// private parts.
  String exportSettingsFile() => const JsonEncoder.withIndent('  ').convert({
    'format': _settingsFileFormat,
    'exportedAt': DateTime.now().toUtc().toIso8601String(),
    'profile': profile.toExportJson(),
  });

  /// Applies a file from [exportSettingsFile] (its VLESS settings to the selected deployment);
  /// the private parts and device settings stay. Throws [FormatException] if [text] isn't a
  /// settings file.
  void importSettingsFile(String text) {
    final Object? data;
    try {
      data = jsonDecode(text);
    } on FormatException {
      throw const FormatException("This file isn't valid JSON.");
    }
    if (data is! Map ||
        data['format'] != _settingsFileFormat ||
        data['profile'] is! Map) {
      throw const FormatException("This isn't a MiliConfig settings file.");
    }
    final imported = Profile.fromJson(
      Map<String, dynamic>.from(data['profile'] as Map),
    );
    _setProfile(profile.keepingPrivate(imported));
  }

  // endregion

  // region VPN

  void _onVpnState(VpnStateEvent event) {
    if (_isClashEngine(_activeEngine ?? engine)) return;
    _applyConnectionState(
      event.status,
      event.error,
      event.connectedAt,
      event.detail,
    );
  }

  void _onMihomoState(MihomoStateEvent event) {
    if (!_isClashEngine(_activeEngine ?? engine)) return;
    final next = switch (event.state) {
      'connected' => VpnStatus.connected,
      'connecting' => VpnStatus.connecting,
      'disconnecting' => VpnStatus.disconnecting,
      _ => VpnStatus.disconnected,
    };
    _applyConnectionState(
      next,
      event.error,
      event.connectedAt > 0
          ? DateTime.fromMillisecondsSinceEpoch(event.connectedAt)
          : null,
      event.remark,
    );
  }

  void _applyConnectionState(
    VpnStatus next,
    String? nextError,
    DateTime? nextConnectedAt,
    String? detail,
  ) {
    final wasConnected = status == VpnStatus.connected;
    final sameSession = connectedAt != null && connectedAt == nextConnectedAt;
    status = next;
    error = nextError;
    connectedAt = nextConnectedAt;
    exitDetail = detail;
    if (status == VpnStatus.connected) {
      _startTrafficTimer();
      if (!wasConnected && !sameSession) {
        needsReconnect = false;
        totalUp = totalDown = 0;
        unawaited(refreshMyIps());
        unawaited(refreshUsage());
        _redeployDue(); // The API may only be reachable through the tunnel.
      }
    } else {
      _trafficTimer?.cancel();
      upSpeed = downSpeed = 0;
      if (status == VpnStatus.disconnected) {
        pingMs = null;
        myIps = null;
        mihomoRouteIps = const {};
        needsReconnect = false;
        _activeEngine = null;
        if (!easyRunning) easyStage = EasyStage.idle;
      }
    }
    notifyListeners();
  }

  void _startTrafficTimer() {
    _trafficTimer?.cancel();
    _trafficBusy = false;
    _trafficTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (_trafficBusy) return;
      _trafficBusy = true;
      try {
        if (!VpnChannel.isSupported) {
          // A desktop build has no VPN service to count bytes: the machine's interfaces are
          // sampled instead, so the speed card shows real traffic instead of 0 B/s.
          final t = await DesktopNet.traffic();
          if (!isConnected) return;
          upSpeed = t.up;
          downSpeed = t.down;
          totalUp = t.totalUp;
          totalDown = t.totalDown;
        } else if (_isClashEngine(_activeEngine ?? engine)) {
          // Use the engine that is actually running, so switching the selector
          // mid-session does not read the other core's counters.
          final rate = await MihomoChannel.traffic();
          if (!isConnected) return;
          final total = await MihomoChannel.totalTraffic();
          if (!isConnected) return;
          upSpeed = rate.up;
          downSpeed = rate.down;
          totalUp = total.up;
          totalDown = total.down;
        } else {
          final t = await VpnChannel.traffic();
          if (!isConnected) return;
          upSpeed = t.up;
          downSpeed = t.down;
          totalUp = t.totalUp;
          totalDown = t.totalDown;
        }
        // The dashboard has its own 2s ticker. Avoid rebuilding the whole app (all tabs and
        // the shell) just to update two labels.
      } catch (_) {
        // Core stopping; ignore.
      } finally {
        _trafficBusy = false;
      }
    });
  }

  /// The main connect button: the chosen connection type, straight away. The smart
  /// engine is its own button ([easyConnect]).
  Future<void> toggle() =>
      status == VpnStatus.disconnected ? connect() : disconnect();

  Future<void> connect() async {
    if (isBusy) return;
    // Desktop builds run the tunnel themselves (see [_connectDesktop]).
    if (!VpnChannel.isSupported) return _connectDesktop();
    final epoch = ++_connectEpoch;
    error = null;
    status = VpnStatus.connecting;
    notifyListeners();
    try {
      if (isAether) {
        if (!await VpnChannel.prepare(vpn: !proxyMode)) {
          throw StateError('VPN permission denied');
        }
        if (epoch != _connectEpoch) return;
        final eff = AetherConfigBuilder.resolveProfile(device);
        final useWorkerUpstream =
            eff.upstreamWorker && worker != null && workerUuid != null;
        final build = await builder.buildAether(
          aetherPort: device.aetherPort,
          useWorkerUpstream: useWorkerUpstream,
        );
        if (epoch != _connectEpoch) return;
        final aetherArgs = AetherConfigBuilder.buildArgs(
          device,
          bindPort: device.aetherPort,
          upstreamSocksPort:
              useWorkerUpstream ? AetherConfigBuilder.workerUpstreamPort : null,
        );
        final inbounds = (build.config['inbounds'] as List?) ?? const [];
        bool hasIn(String tag) => inbounds.any((i) => i is Map && i['tag'] == tag);
        final exit = const ['psiphon', 'tor']
            .where((name) => hasIn('$name-in'))
            .firstOrNull;
        await VpnChannel.start(
          config: build.config,
          remark: [
            'Aether',
            eff.protocol.toUpperCase(),
            if (useWorkerUpstream) 'CF-Hybrid',
            if (exit != null) XrayConfigBuilder.exitLabel(ExitNode.values.byName(exit)),
            if (proxyMode) 'Proxy',
          ].join(' · '),
          perAppMode: device.perAppMode.name,
          apps: device.perAppApps,
          mtu: device.mtu,
          appendHttpProxy: device.appendHttpProxy,
          proxyOnly: proxyMode,
          exit: exit,
          exitDirect: false,
          exitRegion: device.exitRegion,
          torBridge: device.torBridge,
          torCustomBridges: profile.tor.bridges,
          psiphonConfig: null,
          browserDialer: false,
          verifyConnection: true,
          aetherArgs: aetherArgs,
          aetherPort: device.aetherPort,
        );
        _activeEngine = 'aether';
        return;
      }
      if (isClashLike) {
        final concord = isConcord;
        final subs = concord ? concordSubscriptions : mihomoSubscriptions;
        if (mode == ConnectionMode.warp &&
            (profile.warp.account == null || profile.warp.endpoints.isEmpty)) {
          await renewWarpAccount();
        }
        if (mode == ConnectionMode.masque &&
            (profile.masque.account == null || profile.masque.endpoints.isEmpty)) {
          await renewMasqueAccount();
        }
        final String yaml;
        ExitNode? clashExit;
        if (concord) {
          final own = concordConnection(
            strict: subs.isEmpty,
            nativeConcord: false,
          );
          if (subs.isEmpty && (own == null || own.isEmpty)) {
            throw StateError(
              concordConnectionError ??
                  'Deploy or select a worker first, or add a Concord subscription.',
            );
          }
          clashExit = own?.exitType;
          yaml = buildConcordConfig(nativeConcord: false, connection: own);
        } else {
          final own = mihomoConnection(strict: subs.isEmpty);
          if (subs.isEmpty && (own == null || own.isEmpty)) {
            throw StateError(
              mihomoConnectionError ??
                  'Deploy or select a worker first, or add a Mihomo subscription.',
            );
          }
          clashExit = own?.exitType;
          yaml = buildMihomoConfig(connection: own);
        }
        if (!await VpnChannel.prepare(vpn: !proxyMode)) {
          throw StateError('VPN permission denied');
        }
        if (epoch != _connectEpoch) return;
        _activeEngine = concord ? 'concord' : 'mihomo';
        await _ensureSwarmEngine();
        if (epoch != _connectEpoch) {
          if (_swarmActive) {
            _swarmActive = false;
            await VpnChannel.stopSwarm().catchError((_) {});
          }
          return;
        }
        await MihomoChannel.setup(yaml);
        if (epoch != _connectEpoch) {
          await MihomoChannel.stop();
          if (_swarmActive) {
            _swarmActive = false;
            await VpnChannel.stopSwarm().catchError((_) {});
          }
          return;
        }
        final exitName = clashExit?.name;
        final psiphonCfg = exitName == 'psiphon'
            ? XrayConfigBuilder.psiphonConfigFor(mode, device)
            : null;
        await MihomoChannel.start(
          engineLabel: concord ? 'Concord' : 'Mihomo',
          exit: exitName,
          exitRegion: exitName != null ? device.exitRegion : '',
          psiphonConfig: psiphonCfg != null ? jsonEncode(psiphonCfg) : null,
        );
        if (epoch != _connectEpoch) {
          await MihomoChannel.stop();
          if (_swarmActive) {
            _swarmActive = false;
            await VpnChannel.stopSwarm().catchError((_) {});
          }
          return;
        }
        if (!await _waitForMihomoNodes()) {
          await MihomoChannel.stop();
          if (_swarmActive) {
            _swarmActive = false;
            await VpnChannel.stopSwarm().catchError((_) {});
          }
          throw StateError(
            'The ${concord ? 'Concord' : 'Mihomo'} core loaded no node. Check '
            'the worker settings or subscription URL and try again.',
          );
        }
        if (epoch != _connectEpoch) return;
        unawaited(_refreshMihomoPing());
        await _applyMihomoRouteSelections();
        unawaited(refreshMihomoRouteIps());
        return;
      }
      if (!await VpnChannel.prepare(vpn: !proxyMode)) {
        throw StateError('VPN permission denied');
      }
      if (epoch != _connectEpoch) return;
      _activeEngine = 'xray';
      // First WARP / MASQUE connection (or Serverless exit via WARP / MASQUE):
      // register the account, which also gives its endpoints.
      final warp = profile.warp, masque = profile.masque;
      final needsWarp =
          mode.isWarp ||
          (mode == ConnectionMode.serverless && exitNode == ExitNode.warp);
      final needsMasque =
          mode == ConnectionMode.masque ||
          (mode == ConnectionMode.serverless && exitNode == ExitNode.masque);
      if (needsWarp && (warp.account == null || warp.endpoints.isEmpty)) {
        await renewWarpAccount();
      }
      if (needsMasque && (masque.account == null || masque.endpoints.isEmpty)) {
        await renewMasqueAccount();
      }
      if (mode == ConnectionMode.serverless &&
          serverlessMode == ServerlessMode.domainFronting) {
        if (exitNode == ExitNode.worker) {
          if (!await VpnChannel.mitmCaExists()) {
            throw StateError(
              'Install the MITM certificate first: Settings → Serverless.',
            );
          }
        } else {
          // Combined exits (Psiphon, Tor, MASQUE, WARP, Chain) trust the internal
          // CA automatically via SSL_CERT_FILE — no system CA install required.
          await ensureMitmCaFiles();
        }
      }
      if (epoch != _connectEpoch) return;
      await _start();
    } catch (e) {
      if (epoch != _connectEpoch) return;
      _clearSession();
      error = e is StateError ? e.message : '$e';
      notifyListeners();
    }
  }

  /// Reads the exit IP and active node of every enabled Mihomo route through
  /// its own local listener port (see [MihomoConfigBuilder.routeListenerPorts]).
  Future<void> refreshMihomoRouteIps() async {
    if (!isConnected || !_isClashEngine(runningEngine)) return;
    if (!VpnChannel.isSupported && !isDesktopPlatform) return;
    final groups = await MihomoController.groups();
    if (!isConnected || !_isClashEngine(runningEngine)) return;
    final next = <String, ({String? node, IpInfo? ip})>{};
    final routes = runningEngine == 'concord' ? concordRoutes : mihomoRoutes;
    final portMap = MihomoConfigBuilder.listenerPortsFor(routes);
    for (final entry in portMap.entries) {
      final route = routes.group(entry.key);
      if (!route.enabled) continue;
      String? node;
      for (final group in groups) {
        if (group.name == route.groupName ||
            group.name == MihomoConfigBuilder.failoverName(route.safeKey)) {
          node ??= group.now;
        }
      }
      IpInfo? ip;
      final client = proxiedClient(entry.value);
      try {
        ip = await fetchExitInfo(
          client: client,
          timeout: const Duration(seconds: 8),
        );
      } catch (_) {
        // A route whose node is dead shows without an IP.
      } finally {
        client.close();
      }
      next[entry.key] = (node: node ?? route.selected, ip: ip);
    }
    if (!isConnected || !_isClashEngine(runningEngine)) return;
    mihomoRouteIps = Map.unmodifiable(next);
    notifyListeners();
  }

  /// Asks the Mihomo core to test its nodes and shows the best delay.
  Future<void> _refreshMihomoPing() async {
    try {
      final groups = await MihomoController.testGroup(
        MihomoConfigBuilder.groupName,
      );
      final delays = <int>[
        for (final group in groups)
          for (final node in group.nodes)
            if (node.delay != null &&
                node.delay! > 0 &&
                node.name.toUpperCase() != 'DIRECT' &&
                node.name.toUpperCase() != 'REJECT')
              node.delay!,
      ];
      if (delays.isEmpty) return;
      pingMs = delays.reduce((a, b) => a < b ? a : b);
      notifyListeners();
    } catch (_) {
      // Testing is best effort; the ping button retries.
    }
  }

  /// Waits, bounded, until the core reports at least one group with a node.
  /// Returns false when the wait ends or the user cancels the connection.
  Future<bool> _waitForMihomoNodes({
    Duration limit = const Duration(seconds: 20),
  }) async {
    final deadline = DateTime.now().add(limit);
    while (DateTime.now().isBefore(deadline)) {
      final groups = await MihomoController.groups();
      if (groups.any((group) => group.nodes.isNotEmpty)) return true;
      if (status == VpnStatus.disconnected) return false;
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    return false;
  }

  Future<void> disconnect() async {
    if (status == VpnStatus.disconnecting) return;
    _connectEpoch++;
    status = VpnStatus.disconnecting;
    notifyListeners();
    if (!VpnChannel.isSupported) return _disconnectDesktop();
    // Stop the engine that is running AND defensively stop the alternate service
    // if it lingered in the background, so neither Mihomo/Concord nor Xray can stay stuck.
    final running = _activeEngine ?? engine;
    final wasClash = _isClashEngine(running);
    if (_swarmActive) {
      _swarmActive = false;
      try {
        await VpnChannel.stopSwarm();
      } catch (_) {}
    }
    try {
      await (wasClash ? MihomoChannel.stop() : VpnChannel.stop());
    } catch (_) {}
    await _waitForNativeStop(mihomo: wasClash);
    try {
      if (wasClash) {
        if (await VpnChannel.state() != VpnStatus.disconnected) {
          await VpnChannel.stop();
        }
      } else {
        if ((await MihomoChannel.status()).state != 'disconnected') {
          await MihomoChannel.stop();
        }
      }
    } catch (_) {}
    _clearSession();
    notifyListeners();
  }

  /// Desktop: starts the bundled Xray core with the same config the Android build makes. In VPN
  /// mode the core creates its own TUN interface and takes over the system's routing table, so
  /// every program is tunneled; where that is not permitted the core falls back to its mixed
  /// inbound and the system proxy (127.0.0.1:10808) is pointed at it.
  Future<void> _connectDesktop() async {
    if (isBusy) return;
    error = null;
    exitDetail = null;
    status = VpnStatus.connecting;
    notifyListeners();
    try {
      // A whole-system tunnel needs administrator rights. Ask now, not at
      // start-up, and only when the user actually picked that mode.
      if (!proxyMode && !await ensureWholeSystemPrivileges()) {
        // An elevated instance is now starting; close this unprivileged copy
        // cleanly so two windows never fight over local ports.
        exit(0);
      }
      // Start MiLi-Swarm local 0-RTT engine on desktop when Swarm protocol or mili:// node is active.
      await _ensureSwarmEngine();
      // Mihomo is its own core on every platform: on Windows it owns a TUN adapter the
      // way NekoBox and Throne run it, instead of Xray's.
      if (isMihomo) return await _connectDesktopMihomo();
      if (isConcord) return await _connectDesktopConcord();
      if (isAether) return await _connectDesktopAether();
      if (mode == ConnectionMode.psiphon) {
        throw StateError(
          'Psiphon has no official Windows build. Use Tor, VLESS, WARP, MASQUE or '
          'Mihomo on $platformLabel.',
        );
      }
      final torExit =
          mode == ConnectionMode.tor ||
          XrayConfigBuilder.exitFor(mode, device, profile.chains) ==
              ExitNode.tor;
      final build = await buildConfig();
      // Tor's own relay connections bypass the TUN through Xray's tor-in inbound; without
      // that rule a whole-system tunnel would route Tor back into itself.
      final config = torExit
          ? WindowsEngines.withTorUpstream(build.config)
          : build.config;
      // The address this machine has on its own: a tunnel that still leaves with it is
      // caught below instead of being shown as connected.
      directIpInfo ??= await fetchDirectIpInfo().timeout(
        const Duration(seconds: 8),
        onTimeout: () => null,
      );
      final failures = <String>[];
      // VPN mode first (the default); the proxy is both the fallback and the mode the user
      // picked. Each attempt has to prove it carries traffic before it is called connected:
      // a core that loads a config and opens its port says nothing about the exit working.
      for (final wholeSystem in <bool>[if (!proxyMode) true, false]) {
        final label = wholeSystem ? 'VPN mode' : 'proxy mode';
        try {
          await _startDesktopCore(
            config,
            wholeSystem: wholeSystem,
            torExit: torExit,
          );
          final check = await DesktopNet.verify(
            directIp: directIpInfo?.ip,
            timeout: Duration(seconds: torExit ? 36 : 18),
            attempts: torExit ? 4 : 3,
            isAlive: () => desktopTunnel.isRunning && (!torExit || windowsTor.isRunning),
          );
          if (!check.ok) {
            throw DesktopTunnelException(
              check.reason ?? 'the tunnel did not carry any traffic',
            );
          }
          final note = desktopTunnel.mode == TunnelMode.wholeSystem
              ? desktopTunnel.note ??
                    'Whole-system tunnel: every program goes through the VPN.'
              : await SystemProxy.enable(DesktopTunnel.proxyPort);
          status = VpnStatus.connected;
          connectedAt = DateTime.now();
          exitDetail = failures.isEmpty
              ? note
              : '${failures.last} → $note';
          needsReconnect = false;
          notifyListeners();
          unawaited(DesktopNet.resetTraffic());
          unawaited(refreshMyIps());
          unawaited(refreshUsage());
          unawaited(testPing());
          return;
        } on WindowsEngineException catch (e) {
          failures.add('$label: ${e.message}');
          await _stopDesktopTunnel();
        } on DesktopTunnelException catch (e) {
          failures.add('$label: ${e.message}');
          await _stopDesktopTunnel();
        }
      }
      throw DesktopTunnelException(
        'Neither the VPN nor the proxy could carry traffic:\n'
        '${failures.join('\n')}',
      );
    } on WindowsEngineException catch (e) {
      await _stopDesktopTunnel();
      status = VpnStatus.disconnected;
      error = e.message;
      notifyListeners();
    } on DesktopTunnelException catch (e) {
      await _stopDesktopTunnel();
      status = VpnStatus.disconnected;
      error = e.message;
      notifyListeners();
    } catch (e) {
      await _stopDesktopTunnel();
      status = VpnStatus.disconnected;
      error = e is StateError ? e.message : '$e';
      notifyListeners();
    }
  }

  /// Starts the desktop core for one capture mode, with Tor when it is the exit, and leaves
  /// the system proxy in the state that mode needs.
  Future<void> _startDesktopCore(
    Map<String, dynamic> config, {
    required bool wholeSystem,
    required bool torExit,
  }) async {
    await desktopTunnel.start(config, wholeSystem: wholeSystem);
    if (wholeSystem) {
      // A proxy left over from an earlier session would double up on the tunnel.
      await SystemProxy.disable();
    }
    if (torExit) {
      // After the core: Tor's bridges leave through its relay inbound, which only exists
      // once the core runs.
      await windowsTor.start(
        bridgeOption: device.torBridge,
        customBridges: profile.tor.bridges,
        builtInBridges: await _desktopTorBridges(),
        region: device.exitRegion,
      );
    }
  }

  /// Desktop Mihomo: the core owns the adapter when Windows allows it, and falls back to
  /// its mixed port plus the system proxy when it does not (a standard account, a missing
  /// driver), so a subscription always connects instead of failing.
  Future<void> _connectDesktopMihomo() async {
    if (mode == ConnectionMode.warp &&
        (profile.warp.account == null || profile.warp.endpoints.isEmpty)) {
      await renewWarpAccount();
    }
    final own = mihomoConnection(strict: mihomoSubscriptions.isEmpty);
    if (mihomoSubscriptions.isEmpty && (own == null || own.isEmpty)) {
      throw StateError(
        mihomoConnectionError ??
            'Deploy or select a worker first, or add a Mihomo subscription.',
      );
    }
    final mixedPort = device.mihomoMixedPort;
    final failures = <String>[];
    for (final wholeSystem in <bool>[if (!proxyMode) true, false]) {
      final label = wholeSystem ? 'Mihomo TUN' : 'Mihomo proxy';
      try {
        await windowsMihomo.start(
          buildMihomoConfig(
            desktopTun: wholeSystem,
            desktopController: true,
            connection: own,
          ),
          wholeSystem: wholeSystem,
          mixedPort: mixedPort,
          wintun: wholeSystem
              ? DesktopTunnel.wintunBesideBundledCore()
              : null,
        );
        if (own?.exitType == ExitNode.tor) {
          await windowsTor.start(
            bridgeOption: device.torBridge,
            customBridges: profile.tor.bridges,
            builtInBridges: await _desktopTorBridges(),
            region: device.exitRegion,
          );
        }
        // Its port answers as soon as the config loads; retry while providers
        // and url-test/smart groups warm up.
        final check = await DesktopNet.verify(
          port: mixedPort,
          timeout: const Duration(seconds: 24),
          attempts: 4,
          isAlive: () => windowsMihomo.isRunning,
        );
        if (!check.ok) {
          throw WindowsEngineException(
            check.reason ?? 'the subscription carried no traffic',
          );
        }
        final sysProxy = wholeSystem
            ? null
            : await SystemProxy.enable(mixedPort);
        desktopTunnel.attachExternal(
          wholeSystem: wholeSystem,
          note: wholeSystem
              ? 'Mihomo TUN: every program goes through the subscription.'
              : [
                  'Mihomo proxy on 127.0.0.1:$mixedPort',
                  if (failures.isNotEmpty) '(${failures.last})',
                ].join(' '),
        );
        _activeEngine = 'mihomo';
        status = VpnStatus.connected;
        connectedAt = DateTime.now();
        exitDetail = [desktopTunnel.note, ?sysProxy].nonNulls.join(' ');
        needsReconnect = false;
        notifyListeners();
        unawaited(DesktopNet.resetTraffic());
        unawaited(refreshMyIps());
        unawaited(refreshUsage());
        unawaited(testPing());
        unawaited(_applyMihomoRouteSelections());
        unawaited(refreshMihomoRouteIps());
        return;
      } on WindowsEngineException catch (e) {
        failures.add('$label: ${e.message}');
        await windowsTor.stop();
        await windowsMihomo.stop();
        desktopTunnel.detachExternal();
      }
    }
    throw WindowsEngineException(
      'Mihomo connected neither as a TUN nor as a proxy:\n${failures.join('\n')}',
    );
  }

  /// Desktop Concord (Windows & Linux): runs the native Rust `concord` core
  /// with optional whole-system TUN + BBR/CUBIC congestion control, falling
  /// back to its mixed port + system proxy if TUN is unavailable.
  Future<void> _connectDesktopConcord() async {
    if (mode == ConnectionMode.warp &&
        (profile.warp.account == null || profile.warp.endpoints.isEmpty)) {
      await renewWarpAccount();
    }
    if (mode == ConnectionMode.masque &&
        (profile.masque.account == null || profile.masque.endpoints.isEmpty)) {
      await renewMasqueAccount();
    }
    final own = concordConnection(
      strict: concordSubscriptions.isEmpty,
      nativeConcord: true,
    );
    if (concordSubscriptions.isEmpty && (own == null || own.isEmpty)) {
      throw StateError(
        concordConnectionError ??
            'Deploy or select a worker first, or add a Concord subscription.',
      );
    }
    final mixedPort = device.concordMixedPort;
    final failures = <String>[];
    for (final wholeSystem in <bool>[if (!proxyMode) true, false]) {
      final label = wholeSystem ? 'Concord TUN' : 'Concord proxy';
      try {
        await windowsConcord.start(
          buildConcordConfig(
            desktopTun: wholeSystem,
            desktopController: true,
            nativeConcord: true,
            connection: own,
          ),
          wholeSystem: wholeSystem,
          mixedPort: mixedPort,
          wintun: wholeSystem && Platform.isWindows
              ? DesktopTunnel.wintunBesideBundledCore()
              : null,
        );
        if (own?.exitType == ExitNode.tor) {
          await windowsTor.start(
            bridgeOption: device.torBridge,
            customBridges: profile.tor.bridges,
            builtInBridges: await _desktopTorBridges(),
            region: device.exitRegion,
          );
        }
        final check = await DesktopNet.verify(
          port: mixedPort,
          timeout: const Duration(seconds: 24),
          attempts: 4,
          isAlive: () => windowsConcord.isRunning,
        );
        if (!check.ok) {
          throw WindowsEngineException(
            check.reason ?? 'Concord carried no traffic',
          );
        }
        final sysProxy = wholeSystem
            ? null
            : await SystemProxy.enable(mixedPort);
        desktopTunnel.attachExternal(
          wholeSystem: wholeSystem,
          note: wholeSystem
              ? 'Concord Rust TUN: every program goes through Concord.'
              : [
                  'Concord proxy on 127.0.0.1:$mixedPort',
                  if (failures.isNotEmpty) '(${failures.last})',
                ].join(' '),
        );
        _activeEngine = 'concord';
        status = VpnStatus.connected;
        connectedAt = DateTime.now();
        exitDetail = [desktopTunnel.note, ?sysProxy].nonNulls.join(' ');
        needsReconnect = false;
        notifyListeners();
        unawaited(DesktopNet.resetTraffic());
        unawaited(refreshMyIps());
        unawaited(refreshUsage());
        unawaited(_applyMihomoRouteSelections());
        unawaited(testPing());
        unawaited(refreshMihomoRouteIps());
        return;
      } on WindowsEngineException catch (e) {
        failures.add('$label: ${e.message}');
        await windowsTor.stop();
        await windowsConcord.stop();
        desktopTunnel.detachExternal();
      }
    }
    throw WindowsEngineException(
      'Concord connected neither as a TUN nor as a proxy:\n${failures.join('\n')}',
    );
  }


  /// Desktop Aether (Windows & Linux): runs native `aether.exe` (MASQUE/WARP/Gool/MiM)
  /// bridged through Xray into whole-system TUN or Windows System Proxy, with optional
  /// Cloudflare Worker upstream hybrid chaining.
  Future<void> _connectDesktopAether() async {
    final eff = AetherConfigBuilder.resolveProfile(device);
    final useWorkerUpstream =
        eff.upstreamWorker && worker != null && workerUuid != null;
    final aetherPort = device.aetherPort;
    final build = await builder.buildAether(
      aetherPort: aetherPort,
      useWorkerUpstream: useWorkerUpstream,
    );
    final aetherArgs = AetherConfigBuilder.buildArgs(
      device,
      bindPort: aetherPort,
      upstreamSocksPort:
          useWorkerUpstream ? AetherConfigBuilder.workerUpstreamPort : null,
    );
    directIpInfo ??= await fetchDirectIpInfo().timeout(
      const Duration(seconds: 8),
      onTimeout: () => null,
    );
    final failures = <String>[];
    for (final wholeSystem in <bool>[if (!proxyMode) true, false]) {
      final label = wholeSystem ? 'Aether TUN' : 'Aether proxy';
      try {
        // Start Xray bridge first when worker_hybrid needs aether-upstream-in,
        // otherwise start Aether first then bridge Xray into TUN/System Proxy.
        if (useWorkerUpstream) {
          await desktopTunnel.start(build.config, wholeSystem: wholeSystem);
          if (wholeSystem) await SystemProxy.disable();
          await windowsAether.start(aetherArgs, bindPort: aetherPort);
        } else {
          await windowsAether.start(aetherArgs, bindPort: aetherPort);
          await desktopTunnel.start(build.config, wholeSystem: wholeSystem);
          if (wholeSystem) await SystemProxy.disable();
        }
        final check = await DesktopNet.verify(
          directIp: directIpInfo?.ip,
          timeout: const Duration(seconds: 48),
          attempts: 6,
          retryDelay: const Duration(seconds: 3),
          isAlive: () => windowsAether.isRunning && desktopTunnel.isRunning,
        );
        if (!check.ok) {
          throw DesktopTunnelException(
            check.reason ?? 'Aether tunnel carried no traffic',
          );
        }
        final note = desktopTunnel.mode == TunnelMode.wholeSystem
            ? 'Aether ${eff.protocol.toUpperCase()} TUN: whole-system tunnel active.'
            : await SystemProxy.enable(DesktopTunnel.proxyPort);
        _activeEngine = 'aether';
        status = VpnStatus.connected;
        connectedAt = DateTime.now();
        exitDetail = failures.isEmpty ? note : '${failures.last} → $note';
        needsReconnect = false;
        notifyListeners();
        unawaited(DesktopNet.resetTraffic());
        unawaited(refreshMyIps());
        unawaited(refreshUsage());
        unawaited(testPing());
        return;
      } on WindowsEngineException catch (e) {
        failures.add('$label: ${e.message}');
        await _stopDesktopTunnel();
      } on DesktopTunnelException catch (e) {
        failures.add('$label: ${e.message}');
        await _stopDesktopTunnel();
      }
    }
    throw WindowsEngineException(
      'Aether connected neither as a TUN nor as a proxy:\n${failures.join('\n')}',
    );
  }

  /// Tor Project's bundled bridges, grouped by transport, for the Windows Tor process.
  Future<Map<String, List<String>>> _desktopTorBridges() async {
    try {
      final raw = await rootBundle.loadString('assets/tor/bridges.json');
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      final lines = decoded['bridges'];
      if (lines is! List) return const {};
      return TorConfig.groupBridges(lines.whereType<String>());
    } catch (_) {
      // A build without the fetched bridges still has direct Tor and custom bridges.
      return const {};
    }
  }

  /// The desktop core stopped by itself: put the machine back on its own settings and
  /// offer a reconnect, instead of leaving the dashboard saying "Connected".
  void _onDesktopCoreExit(String reason) {
    if (!isDesktopPlatform) return;
    if (status == VpnStatus.disconnected) return;
    status = VpnStatus.disconnected;
    connectedAt = null;
    upSpeed = downSpeed = totalUp = totalDown = 0;
    pingMs = null;
    myIps = null;
    mihomoRouteIps = const {};
    needsReconnect = true;
    _activeEngine = null;
    error = 'The tunnel core stopped unexpectedly: $reason';
    unawaited(windowsTor.stop());
    unawaited(windowsMihomo.stop());
    unawaited(windowsConcord.stop());
    unawaited(windowsAether.stop());
    unawaited(SystemProxy.disable());
    notifyListeners();
  }

  Future<void> _disconnectDesktop() async {
    final active =
        status != VpnStatus.disconnected ||
        desktopTunnel.isRunning ||
        windowsTor.isRunning ||
        windowsMihomo.isRunning ||
        windowsConcord.isRunning ||
        windowsAether.isRunning;
    await _stopDesktopTunnel();
    if (!active) return;
    status = VpnStatus.disconnected;
    connectedAt = null;
    exitDetail = null;
    upSpeed = downSpeed = totalUp = totalDown = 0;
    pingMs = null;
    myIps = null;
    mihomoRouteIps = const {};
    needsReconnect = false;
    _activeEngine = null;
    _syncLanTimer();
    unawaited(DesktopNet.resetTraffic());
    notifyListeners();
  }

  /// Stops every engine and restores the system proxy without touching [status], so a
  /// failed start can reset it itself.
  Future<void> _stopDesktopTunnel() async {
    try { await windowsMihomo.stop(); } catch (_) {}
    try { await windowsConcord.stop(); } catch (_) {}
    try { await windowsAether.stop(); } catch (_) {}
    try { await windowsSwarm.stop(); } catch (_) {}
    _swarmActive = false;
    try { await windowsTor.stop(); } catch (_) {}
    try { await desktopTunnel.stop(); } catch (_) {}
    desktopTunnel.detachExternal();
    try { await SystemProxy.disable(); } catch (_) {}
  }

  /// Called when the desktop window closes: a tunnel (or a system proxy) must never outlive
  /// the app.
  Future<void> shutdownDesktop() async {
    if (isDesktopPlatform) await _disconnectDesktop();
  }

  Future<void> reconnect() async {
    if (isBusy) return;
    if (!VpnChannel.isSupported) {
      // A reconnect must replace the engines too, not stack a second Tor on the old one.
      await _disconnectDesktop();
      return _connectDesktop();
    }
    if (isClashLike) {
      ++_connectEpoch;
      if (_swarmActive) {
        _swarmActive = false;
        await VpnChannel.stopSwarm().catchError((_) {});
      }
      final running = _activeEngine ?? engine;
      final wasClash = _isClashEngine(running);
      try {
        await MihomoChannel.stop();
      } catch (_) {}
      if (wasClash || status == VpnStatus.connected) {
        await _waitForNativeStop(mihomo: true);
      }
      if (!wasClash && status != VpnStatus.disconnected) {
        try {
          await VpnChannel.stop();
        } catch (_) {}
        await _waitForNativeStop();
      }
      _clearSession(clearPing: false);
      notifyListeners();
      return connect();
    }
    if (status == VpnStatus.disconnected) return connect();
    // Starting again replaces the running session in the service.
    needsReconnect = false;
    // Switching from Proxy to VPN mode needs the VPN permission.
    if (!await VpnChannel.prepare(vpn: !proxyMode)) {
      error = 'VPN permission denied';
      notifyListeners();
      return;
    }
    try {
      await _start();
    } catch (e) {
      error = e is StateError ? e.message : '$e';
      notifyListeners();
    }
  }

  String _resolveSwarmDialMode(String domain) {
    final raw = profile.vless.dialMode.trim();
    if (raw.isEmpty || raw.toLowerCase() == 'off' || raw.toLowerCase() == 'none') {
      return '';
    }
    if (raw.toLowerCase() == 'auto') {
      final low = domain.trim().toLowerCase();
      if (low.endsWith('.pages.dev') || low.endsWith('.workers.dev')) {
        return 'mili.auto.cf';
      }
      return '';
    }
    return raw;
  }

  String? _resolveActiveSwarmUri() {
    if (mode == ConnectionMode.node) {
      final link = (selectedXraySubNode ?? nodeChain)?.link.trim() ?? '';
      if (link.toLowerCase().startsWith('mili://')) return link;
      return null;
    }
    if (mode == ConnectionMode.worker && device.workerProtocol == 'mili_swarm') {
      final w = worker;
      final u = workerUuid;
      if (w == null || u == null || u.trim().isEmpty) return null;
      final domain = (w.customDomain ?? w.host).trim();
      return CloudflareApi.buildSwarmUri(
        host: domain,
        uuid: u,
        address: domain,
        port: 443,
        sni: domain,
        edgeIps: const [],
        relayHints: profile.vless.proxyIps,
        dialMode: _resolveSwarmDialMode(domain),
        remark: 'MiLi-Swarm',
      );
    }
    return null;
  }

  Future<void> _ensureSwarmEngine() async {
    final swarmUri = _resolveActiveSwarmUri();
    if (swarmUri != null) {
      if (!VpnChannel.isSupported) {
        await windowsSwarm.start(
          uri: swarmUri,
          listenAddr: '127.0.0.1:${VpnChannel.swarmLocalPort}',
        );
        _swarmActive = true;
        return;
      }
      if (!await VpnChannel.isSwarmAvailable()) {
        throw StateError(
          'MiLi-Swarm engine (libmiliswarm.so) is not bundled in this APK build.',
        );
      }
      await VpnChannel.startSwarm(
        uri: swarmUri,
        listenAddr: '127.0.0.1:${VpnChannel.swarmLocalPort}',
      );
      _swarmActive = true;
    } else if (_swarmActive) {
      _swarmActive = false;
      if (!VpnChannel.isSupported) {
        await windowsSwarm.stop().catchError((_) {});
      } else {
        await VpnChannel.stopSwarm().catchError((_) {});
      }
    }
  }

  Future<void> _start() async {
    await _ensureSwarmEngine();
    final build = await buildConfig();
    // The Psiphon / Tor types connect directly. As an exit, Psiphon / Tor run only when the
    // config has their upstream inbound.
    final exitType = switch (mode) {
      ConnectionMode.psiphon => ExitNode.psiphon,
      ConnectionMode.tor => ExitNode.tor,
      _ => null,
    };
    final inbounds = (build.config['inbounds'] as List?) ?? const [];
    bool hasInbound(String tag) =>
        inbounds.any((i) => i is Map && i['tag'] == tag);
    final dnsMode =
        mode == ConnectionMode.serverless &&
        serverlessMode == ServerlessMode.dns;
    // The exit process: "psiphon" or "tor".
    final exit = dnsMode
        ? null
        : exitType?.name ??
              const [
                'psiphon',
                'tor',
              ].where((name) => hasInbound('$name-in')).firstOrNull;
    // The Psiphon / Tor types are already named after their exit.
    final exitInRemark = exit != null && exitType == null;
    final configToStart = build.probeOutboundTag == null
        ? build.config
        : {
            ...build.config,
            'miliProbeOutboundTag': build.probeOutboundTag,
          };
    await VpnChannel.start(
      config: configToStart,
      // Shown after the app name in the notification header: "MiliConfig · Fragment · Psiphon".
      remark: [
        mode.label,
        if (exitInRemark)
          XrayConfigBuilder.exitLabel(
            exitNode == ExitNode.masque || exitNode == ExitNode.warp
                ? exitNode
                : ExitNode.values.byName(exit),
          ),
        if (proxyMode) 'Proxy',
      ].join(' · '),
      perAppMode: device.perAppMode.name,
      apps: device.perAppApps,
      mtu: device.mtu,
      appendHttpProxy: device.appendHttpProxy,
      proxyOnly: proxyMode,
      exit: exit,
      exitDirect: exitType != null,
      exitRegion: dnsMode ? '' : device.exitRegion,
      torBridge: XrayConfigBuilder.torBridgeFor(mode, device, profile),
      torCustomBridges: profile.tor.bridges,
      psiphonConfig: exit == 'psiphon'
          ? XrayConfigBuilder.psiphonConfigFor(
              mode,
              device,
              chains: profile.chains,
            )
          : null,
      browserDialer:
          mode == ConnectionMode.worker &&
          variant == ConnectionVariant.browserDialer,
      verifyConnection: mode.verifiesConnection,
    );
  }

  bool renewingWarp = false;

  /// Registers a fresh WARP account.
  Future<void> renewWarpAccount() async {
    if (renewingWarp) return;
    renewingWarp = true;
    notifyListeners();
    try {
      final reg = await const WarpRegistrar().register();
      write('warp.account', reg.account.toJson());
      // Its endpoints: the v4 / v6 addresses Cloudflare offered, on each port (Best Ping picks).
      write('warp.endpoints', reg.endpoints);
    } on WarpException catch (e) {
      throw e.network ? NetworkStateError(e.message) : StateError(e.message);
    } finally {
      renewingWarp = false;
      notifyListeners();
    }
  }

  bool renewingMasque = false;

  /// Registers a fresh WARP account enrolled for MASQUE, like [renewWarpAccount].
  Future<void> renewMasqueAccount() async {
    if (renewingMasque) return;
    renewingMasque = true;
    notifyListeners();
    try {
      final reg = await const MasqueRegistrar().register();
      write('masque.account', reg.account.toJson());
      write('masque.endpoints', reg.endpoints);
    } on MasqueException catch (e) {
      throw e.network ? NetworkStateError(e.message) : StateError(e.message);
    } finally {
      renewingMasque = false;
      notifyListeners();
    }
  }

  /// Checks GitHub for a newer release: through the tunnel when connected (release downloads
  /// may be slow or blocked otherwise). Null when this is the latest.
  Future<AppUpdate?> checkForUpdate({bool silent = false}) async {
    // F-Droid builds are updated by the store; never contact GitHub for updates.
    if (kFdroidBuild) return null;
    if (checkingUpdate) return availableUpdate;
    checkingUpdate = true;
    updateError = null;
    notifyListeners();
    final client = proxiedClient(activeProxyPort);
    try {
      // Desktop builds know their version at compile time and look for their own archive.
      final android = VpnChannel.isSupported;
      final info = android
          ? await VpnChannel.appInfo()
          : (version: kAppVersion, abis: const <String>[]);
      final update = await UpdateChecker(client).check(
        installed: info.version,
        abis: info.abis,
        desktopAssetSuffix: android ? null : desktopReleaseSuffix,
      );
      availableUpdate = update;
      return update;
    } on UpdateException catch (e) {
      updateError = e.message;
      if (!silent) throw StateError(e.message);
      return null;
    } on PlatformException catch (e) {
      updateError = e.message ?? 'Update check failed';
      if (!silent) throw StateError(updateError!);
      return null;
    } finally {
      checkingUpdate = false;
      client.close();
      notifyListeners();
    }
  }

  /// Downloads the available APK through the tunnel (when connected) and hands it to Android's
  /// package installer. Throws [StateError] with a user-facing message on failure.
  Future<void> installUpdate() async {
    final update = availableUpdate;
    if (update == null || downloadingUpdate) return;
    if (!VpnChannel.isSupported) {
      // A desktop build can't hand a package to an installer: save the archive into
      // Downloads and show it in the file manager.
      final url = update.desktopUrl;
      if (url == null || url.isEmpty) {
        throw StateError('This release has no $platformLabel build.');
      }
      downloadingUpdate = true;
      updateProgress = 0;
      updateError = null;
      notifyListeners();
      final client = proxiedClient(null);
      try {
        var lastNotified = -1.0;
        final file = await DesktopUpdater(client).download(
          url: url,
          fileName: update.desktopName ?? url.split('/').last,
          onProgress: (fraction) {
            updateProgress = fraction;
            if (fraction - lastNotified >= 0.01 || fraction >= 1) {
              lastNotified = fraction;
              notifyListeners();
            }
          },
        );
        await revealDownload(file);
        availableUpdate = null;
      } on DesktopUpdateException catch (e) {
        updateError = e.message;
        throw StateError(e.message);
      } finally {
        downloadingUpdate = false;
        client.close();
        notifyListeners();
      }
      return;
    }
    if (update.apkUrl == null || update.apkUrl!.isEmpty) {
      throw StateError('This release has no APK for this phone.');
    }
    downloadingUpdate = true;
    updateProgress = 0;
    updateError = null;
    notifyListeners();
    final client = proxiedClient(activeProxyPort);
    try {
      var lastNotified = -1.0;
      final file = await UpdateInstaller(client).download(
        update,
        onProgress: (fraction, _, __) {
          updateProgress = fraction;
          if (fraction - lastNotified >= 0.01 || fraction >= 1) {
            lastNotified = fraction;
            notifyListeners();
          }
        },
      );
      // Hand the update straight to the package installer. Existing installs are
      // upgrades of the same signed package, so Android applies its normal update flow.
      final started = await VpnChannel.installApk(file.path);
      if (!started) {
        throw StateError("Android couldn't open the package installer.");
      }
      // The installer took over; don't keep showing the banner if the user returns.
      availableUpdate = null;
    } on UpdateException catch (e) {
      updateError = e.message;
      throw StateError(e.message);
    } on PlatformException catch (e) {
      updateError = e.message ?? "Android couldn't install the update.";
      throw StateError(updateError!);
    } finally {
      downloadingUpdate = false;
      client.close();
      notifyListeners();
    }
  }

  /// Replaces Xray's geo files with the latest Iran-v2ray-rules release's, through the tunnel
  /// when connected (like [checkForUpdate]). A running connection uses them once it reconnects.
  Future<void> updateGeoAssets() async {
    final client = proxiedClient(activeProxyPort);
    try {
      await VpnChannel.saveGeoAssets(
        await GeoAssetsDownloader(client).download(),
      );
    } on GeoAssetsException catch (e) {
      throw StateError(e.message);
    } on PlatformException catch (e) {
      throw StateError(e.message ?? "Couldn't save the geo assets");
    } finally {
      client.close();
    }
  }

  /// Gets bridges of [transports] from Tor Project (Moat). Goes through the tunnel when
  /// connected, since bridges.torproject.org is often filtered.
  Future<List<String>> fetchTorBridges(List<String> transports) async {
    try {
      return await TorBridgeFetcher(proxyPort: activeProxyPort).fetch(transports);
    } on TorBridgesException catch (e) {
      throw StateError(
        isConnected
            ? e.message
            : '${e.message}. Connect first, then try again.',
      );
    }
  }

  /// Adds [lines] to the custom bridges, skipping ones already there; returns how many were added.
  int installTorBridges(List<String> lines) {
    final current = profile.tor.bridges;
    final added = lines.where((l) => !current.contains(l)).toSet().toList();
    if (added.isNotEmpty) write('tor.bridges', [...current, ...added]);
    return added.length;
  }

  /// Adds scan results to the selected protocol's existing endpoint setting.
  int installScannedIPs(List<String> ips, {required String protocol, required int port}) {
    final path = switch (protocol) {
      'vless' => 'vless.cleanIps',
      'warp' => 'warp.endpoints',
      'masque' => 'masque.endpoints',
      _ => throw ArgumentError.value(protocol, 'protocol'),
    };
    final current = readList(path);
    final values = ips.map((ip) {
      if (protocol == 'vless') return ip;
      return ip.contains(':') ? '[$ip]:$port' : '$ip:$port';
    });
    final added = values.where((value) => !current.contains(value)).toSet().toList();
    if (added.isNotEmpty) write(path, [...current, ...added]);
    return added.length;
  }

  Future<void> testPing() async {
    if (pinging) return;
    pinging = true;
    notifyListeners();
    try {
      final port = activeProxyPort;
      if (!isConnected) {
        // Measure direct TCP latency to the active worker/WARP/MASQUE/chain endpoint
        // and sync the direct IP card so the Ping button works offline too.
        final measured = await _desktopNodeDelay();
        pingMs = measured ?? -1;
        unawaited(
          fetchDirectIpInfo()
              .timeout(const Duration(seconds: 6), onTimeout: () => null)
              .then((info) {
                if (info != null) {
                  directIpInfo = info;
                  notifyListeners();
                }
              }),
        );
      } else if (isDesktopPlatform) {
        final measured = port != null
            ? await DesktopNet.delay(port: port)
            : await _desktopNodeDelay();
        pingMs = measured ?? -1;
      } else if (_isClashEngine(_activeEngine ?? engine)) {
        // Measure live tunnel latency directly through the running Mihomo/Concord
        // local mixed proxy (safe, zero JNI crash risk) and sync exit IP cards.
        int? measured;
        if (port != null) {
          measured = await _proxyHttpDelay(port);
        }
        if (measured == null || measured <= 0) {
          final fallback = await MihomoChannel.testDelay(
            MihomoConfigBuilder.groupName,
          );
          measured = fallback;
        }
        pingMs = measured > 0 ? measured : -1;
      } else {
        int measured = -1;
        try {
          measured = await VpnChannel.measureDelay();
        } catch (_) {
          measured = -1;
        }
        if (measured <= 0 && port != null) {
          measured = (await _proxyHttpDelay(port)) ?? -1;
        }
        pingMs = measured;
      }
    } catch (_) {
      pingMs = -1;
    }
    pinging = false;
    notifyListeners();

    // Keep the IP & DNS card and multi-route map 100% synced with the live exit
    // across ALL engines (Xray, Mihomo, and Concord) whenever ping is tested.
    if (isConnected) {
      loadingIps = false;
      unawaited(refreshMyIps());
      if (_isClashEngine(_activeEngine ?? engine)) {
        unawaited(refreshMihomoRouteIps());
      }
    }
  }

  /// Measures real HTTP 204 round-trip latency through the active local proxy
  /// port (works uniformly for Xray, Mihomo, and Concord without risking JNI crashes).
  Future<int?> _proxyHttpDelay(int port) async {
    const urls = <String>[
      'http://cp.cloudflare.com/generate_204',
      'http://www.gstatic.com/generate_204',
      'https://cp.cloudflare.com/generate_204',
    ];
    for (final url in urls) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 5)
        ..findProxy = (_) => 'PROXY 127.0.0.1:$port';
      try {
        final sw = Stopwatch()..start();
        final req = await client
            .getUrl(Uri.parse(url))
            .timeout(const Duration(seconds: 6));
        final resp = await req.close().timeout(const Duration(seconds: 6));
        await resp.drain<void>();
        sw.stop();
        if (resp.statusCode >= 200 && resp.statusCode < 400) {
          return sw.elapsedMilliseconds.clamp(1, 9999);
        }
      } catch (_) {
        // Try next probe URL.
      } finally {
        client.close(force: true);
      }
    }
    return null;
  }

  /// TCP latency to the selected exit's own endpoint (a node's server, the worker's host or
  /// a WARP endpoint), measured here instead of through the Android channel.
  Future<int?> _desktopNodeDelay() async {
    final chain = mode == ConnectionMode.node ? nodeChain : exitChain;
    if (chain != null) {
      final address = _splitEndpoint(_chainEndpoint(chain.link));
      if (address != null) return _tcpProbe(address.host, address.port);
    }
    final host = worker?.customDomain ?? worker?.host;
    if (host != null) return _tcpProbe(host, 443);
    final warp = _splitEndpoint(profile.warp.endpoints.firstOrNull ?? '');
    if (warp != null) return _tcpProbe(warp.host, warp.port);
    final masque = _splitEndpoint(profile.masque.endpoints.firstOrNull ?? '');
    if (masque != null) return _tcpProbe(masque.host, masque.port);
    return null;
  }

  /// Looks up the exit IPs through the tunnel (panel's "My IP").
  Future<void> refreshMyIps() async {
    if (!isConnected || loadingIps) return;
    loadingIps = true;
    notifyListeners();
    try {
      final port = activeProxyPort;
      if (port == null) return;
      myIps = await fetchMyIps(proxyPort: port);
      if (directIpInfo == null) {
        unawaited(
          fetchDirectIpInfo()
              .timeout(const Duration(seconds: 8), onTimeout: () => null)
              .then((info) {
                if (info != null) {
                  directIpInfo = info;
                  notifyListeners();
                }
              }),
        );
      }
    } finally {
      loadingIps = false;
      if (!isConnected) myIps = null;
      notifyListeners();
    }
  }

  /// The LAN address can change (Wi-Fi switch, hotspot on/off), so it's re-checked often.
  Future<void> refreshLanIp() async {
    final ip = await lanIPv4();
    if (ip == lanIp) return;
    lanIp = ip;
    notifyListeners();
  }

  // endregion

  // region Proton VPN

  bool get hasProtonProfiles => protonProfiles.isNotEmpty;

  /// The certificate is still valid, so stored or bundled endpoints can be used.
  bool get protonCertificateValid =>
      protonCertificateExpiry != null &&
      protonCertificateExpiry!.isAfter(DateTime.now());

  /// Builds the identity, registers it and ranks the free endpoints.
  ///
  /// With [force] it runs again even when profiles already exist (the UI's
  /// refresh button). When the API cannot be reached but a valid certificate is
  /// stored, the bundled public node list is used instead — the key is already
  /// registered, so those endpoints are usable.
  Future<void> prepareProtonProfiles({bool force = false}) async {
    if (protonGenerating) return;
    if (!force && protonProfiles.isNotEmpty && protonCertificateValid) return;
    protonGenerating = true;
    protonError = null;
    protonUsingBundled = false;
    protonStage = ProtonStage.session;
    notifyListeners();
    protonIdentity ??= ProtonIdentity.generate();
    // Keep the identity even when this run fails later: the key may already be
    // registered, and a fresh seed would need a second registration.
    try {
      await _secrets.write(
        key: _kProtonIdentity,
        value: protonIdentity!.seedBase64,
      );
    } catch (_) {
      // A locked keystore is reported by the save at the end of a run.
    }
    final port = activeProxyPort;
    final client = proxiedClient(port);
    try {
      ProtonGeneration generation;
      try {
        generation = await generateProtonProfiles(
          identity: protonIdentity!,
          client: client,
          onStage: (stage) {
            protonStage = stage;
            notifyListeners();
          },
        );
      } on ProtonException {
        if (port == null) rethrow;
        // If the local proxy failed (e.g. another system VPN or proxy restarting),
        // retry once directly before falling back to bundled servers.
        final directClient = proxiedClient(null);
        try {
          generation = await generateProtonProfiles(
            identity: protonIdentity!,
            client: directClient,
            onStage: (stage) {
              protonStage = stage;
              notifyListeners();
            },
          );
        } finally {
          directClient.close();
        }
      }
      protonProfiles = generation.profiles;
      protonCertificateExpiry = generation.certificateExpiry;
      await _saveProton();
    } on ProtonException catch (e) {
      // The certificate only covers Proton's own API bookkeeping: a WireGuard
      // handshake needs this install's key and the server's public key, so the
      // bundled endpoints stay usable even when registration failed.
      final bundled = await _bundledProtonProfiles();
      if (bundled.isNotEmpty) {
        protonProfiles = bundled;
        protonUsingBundled = true;
        protonError = isConnected
            ? 'لیست زنده پروتون پاسخ نداد (${e.message})؛ ${bundled.length} سرور آماده بارگذاری شد.'
            : 'برای دریافت لیست زنده پروتون ابتدا به VPN متصل شوید؛ ${bundled.length} سرور آماده بارگذاری شد.';
      } else {
        protonError = e.message;
      }
    } catch (e) {
      protonError = '$e';
    } finally {
      client.close();
      protonGenerating = false;
      protonStage = protonProfiles.isEmpty ? null : ProtonStage.done;
      notifyListeners();
    }
  }

  /// Uses [profile] either directly (default: [ConnectionMode.node]) OR chained
  /// behind another transport ([combineWith]: worker, warp, masque, serverless)
  /// across Xray, Mihomo, and Concord engines.
  Future<void> useProtonProfile(
    ProtonProfile profile, {
    ConnectionMode? combineWith,
  }) async {
    final identity = protonIdentity ??= ProtonIdentity.generate();
    try {
      await _secrets.write(
        key: _kProtonIdentity,
        value: identity.seedBase64,
      );
    } catch (_) {
      // A locked keystore only costs a new key on the next run.
    }
    final chain = profile.toChain(identity);
    // Replace earlier Proton chains so the list does not grow on every pick.
    final kept = this.profile.chains
        .where((c) => !c.name.startsWith('Proton · '))
        .map((c) => c.toJson())
        .toList();
    write('chains', [...kept, chain.toJson()]);

    final targetMode = combineWith ?? ConnectionMode.node;
    if (targetMode == ConnectionMode.node) {
      write('device.exit.chains.node', chain.id);
      setMode(ConnectionMode.node);
    } else {
      // Chain Proton as the WireGuard exit behind Worker / WARP / MASQUE / Serverless.
      // Switch mode FIRST so setExitChain/setExitNode write under targetMode.
      setMode(targetMode);
      setExitChain(chain);
      setExitNode(ExitNode.chain);
    }
    notifyListeners();
  }

  /// Uses one of the public Proton locations either directly or chained behind
  /// [combineWith] (Worker, WARP, MASQUE, Serverless).
  Future<void> useProtonNode({
    required String name,
    required String country,
    required String city,
    required String host,
    required String peerPublicKey,
    int port = protonDefaultPort,
    ConnectionMode? combineWith,
  }) => useProtonProfile(
    ProtonProfile(
      server: ProtonServer(
        name: name,
        country: country,
        city: city,
        entryIp: host,
        peerPublicKey: peerPublicKey,
      ),
      port: port,
    ),
    combineWith: combineWith,
  );

  Future<void> _saveProton() async {
    try {
      if (protonIdentity != null) {
        await _secrets.write(
          key: _kProtonIdentity,
          value: protonIdentity!.seedBase64,
        );
      }
      await _secrets.write(
        key: _kProtonProfiles,
        value: jsonEncode([for (final p in protonProfiles) p.toJson()]),
      );
      if (protonCertificateExpiry != null) {
        await _secrets.write(
          key: _kProtonCertificate,
          value: '${protonCertificateExpiry!.millisecondsSinceEpoch}',
        );
      }
    } catch (e) {
      error = 'Proton profiles could not be saved: $e';
    }
  }

  Future<List<ProtonProfile>> _bundledProtonProfiles() async {
    try {
      final raw = await rootBundle.loadString(protonBundledNodesAsset);
      final servers = parseProtonBundledNodes(raw);
      return [
        for (final server in servers.take(20))
          ProtonProfile(server: server, port: protonDefaultPort),
      ];
    } catch (_) {
      return const [];
    }
  }

  // endregion

  // region smart connect

  /// Routes tried recently that failed, and routes that already produced a
  /// verified exit, so the engine learns from this session.
  final Map<String, int> _easyFailures = {};
  final Set<String> _easyVerified = {};

  void _setEasyStage(EasyStage stage, [String detail = '']) {
    easyStage = stage;
    easyDetail = detail;
    notifyListeners();
  }

  /// Smart connect: the user only presses the button.
  ///
  /// It checks the network, auto-scans clean IPs when the worker has none,
  /// measures every usable route, connects to the best one, and verifies that
  /// the real exit IP changed. A route that fails or does not change the exit is
  /// replaced by the next one, and every step is reported through [easyStage].
  Future<void> easyConnect() async {
    if (easyRunning || isBusy) return;
    if (!VpnChannel.isSupported) return _easyConnectDesktop();
    if (isConnected) {
      await disconnect();
      return;
    }
    easyRunning = true;
    easyChoice = null;
    error = null;
    notifyListeners();
    try {
      _setEasyStage(EasyStage.checkingNetwork);
      // Let the frame with the first stage paint before the network work.
      await Future<void>.delayed(Duration.zero);
      directIpInfo = await fetchDirectIpInfo().timeout(
        const Duration(seconds: 10),
        onTimeout: () => null,
      );

      if (isClashLike || isAether) {
        final label = isAether ? 'Aether' : (isConcord ? 'Concord' : 'Mihomo');
        _setEasyStage(EasyStage.connecting, label);
        await connect();
        if (await _waitForConnected(const Duration(seconds: 30))) {
          _setEasyStage(EasyStage.verifying);
          if (await _verifyExit()) {
            _setEasyStage(EasyStage.connected);
            return;
          }
        }
        _setEasyStage(EasyStage.failed, error ?? '$label did not connect');
        return;
      }

      // Auto-scan only when the worker has no clean IPs yet: a full scan on
      // every press would add half a minute to a connection that already works.
      if (deployments.isNotEmpty && readList('vless.cleanIps').isEmpty) {
        _setEasyStage(EasyStage.scanning);
        await _autoScanCleanIps();
      }

      _setEasyStage(EasyStage.measuring);
      final candidates = await _measureEasyCandidates();
      if (candidates.isEmpty) {
        throw StateError('No connection type is ready. Finish setup first.');
      }
      final attempts = easyAttempts(candidates);
      for (var i = 0; i < attempts.length; i++) {
        final candidate = attempts[i];
        _setEasyStage(
          EasyStage.connecting,
          '${candidate.label} · ${i + 1}/${attempts.length}',
        );
        await _applyEasyCandidate(candidate);
        await connect();
        final connected = await _waitForConnected(const Duration(seconds: 30));
        if (connected) {
          _setEasyStage(EasyStage.verifying);
          if (await _verifyExit()) {
            _easyVerified.add(candidate.key);
            easyChoice = candidate;
            _setEasyStage(EasyStage.connected);
            return;
          }
        }
        _easyFailures[candidate.key] = (_easyFailures[candidate.key] ?? 0) + 1;
        if (i < attempts.length - 1 || status != VpnStatus.disconnected) {
          await disconnect();
          await _waitForDisconnected();
        }
      }
      _setEasyStage(
        EasyStage.failed,
        error ?? 'None of the routes produced a working exit',
      );
    } catch (e) {
      error = e is StateError ? e.message : '$e';
      _setEasyStage(EasyStage.failed, error!);
    } finally {
      easyRunning = false;
      notifyListeners();
    }
  }

  /// Smart connect on Windows and Linux: the same loop as Android's — check, measure, pick,
  /// prove — over the routes a desktop build can really run. Psiphon has no desktop build and
  /// is left out; every saved node and Proton profile is measured (not only the selected one),
  /// and a route only counts as the winner after a request through the running tunnel comes
  /// back with a different exit address.
  Future<void> _easyConnectDesktop() async {
    if (easyRunning || isBusy) return;
    if (isConnected) {
      await disconnect();
      return;
    }
    easyRunning = true;
    easyChoice = null;
    error = null;
    notifyListeners();
    try {
      _setEasyStage(EasyStage.checkingNetwork);
      await Future<void>.delayed(Duration.zero);
      directIpInfo = await fetchDirectIpInfo().timeout(
        const Duration(seconds: 10),
        onTimeout: () => null,
      );

      if (isClashLike) {
        final label = isConcord ? 'Concord' : 'Mihomo';
        final port = isConcord ? device.concordMixedPort : device.mihomoMixedPort;
        _setEasyStage(EasyStage.connecting, label);
        await connect();
        if (status == VpnStatus.connected) {
          _setEasyStage(EasyStage.verifying);
          if (await _verifyExit(port: port)) {
            _setEasyStage(EasyStage.connected);
            return;
          }
        }
        _setEasyStage(EasyStage.failed, error ?? '$label did not connect');
        return;
      }

      _setEasyStage(EasyStage.measuring);
      final candidates = await _measureEasyCandidates(allNodes: true);
      if (candidates.isEmpty) {
        throw StateError('No connection type is ready. Finish setup first.');
      }
      final attempts = easyAttempts(candidates);
      for (var i = 0; i < attempts.length; i++) {
        final candidate = attempts[i];
        _setEasyStage(
          EasyStage.connecting,
          '${candidate.label} · ${i + 1}/${attempts.length}',
        );
        await _applyEasyCandidate(candidate);
        await connect();
        // A cold Tor or a fresh WARP registration can take a while on a desktop.
        final connected = await _waitForConnected(const Duration(seconds: 45));
        if (connected) {
          _setEasyStage(EasyStage.verifying);
          if (await _verifyExit()) {
            _easyVerified.add(candidate.key);
            easyChoice = candidate;
            _setEasyStage(EasyStage.connected);
            return;
          }
        }
        _easyFailures[candidate.key] =
            (_easyFailures[candidate.key] ?? 0) + 1;
        if (status != VpnStatus.disconnected) {
          await disconnect();
          await _waitForDisconnected();
        }
      }
      _setEasyStage(
        EasyStage.failed,
        error ?? 'None of the routes produced a working exit',
      );
    } catch (e) {
      error = e is StateError ? e.message : '$e';
      _setEasyStage(EasyStage.failed, error!);
    } finally {
      easyRunning = false;
      notifyListeners();
    }
  }

  /// A short, bounded scan of the bundled clean-IP pool; the best answers are
  /// added to the selected deployment's Clean IPs.
  Future<void> _autoScanCleanIps() async {
    try {
      final pool = await MiliCatalog.loadIpPool();
      if (pool.ips.isEmpty) return;
      final entries = [...pool.ips]..shuffle();
      final sample = entries.take(32).toList();
      final scanner = MiliLiveScanner();
      final last = await scanner
          .scan(
            entries: sample,
            port: 443,
            concurrency: 16,
            timeout: const Duration(milliseconds: 900),
            maxResults: 6,
          )
          .last
          .timeout(
            const Duration(seconds: 12),
            onTimeout: () => (
              tested: 0,
              total: sample.length,
              results: const <MiliScanResult>[],
            ),
          );
      if (last.results.isEmpty) return;
      installScannedIPs(
        last.results.map((r) => r.ip).toList(),
        protocol: 'vless',
        port: 443,
      );
    } catch (_) {
      // A scan failure must not stop the connection attempt.
    }
  }

  /// Every route the app can try, with its measured latency.
  ///
  /// With [allNodes] each saved node and Proton profile becomes its own candidate, so the
  /// engine picks the node that answers instead of the one that happened to be selected.
  Future<List<EasyCandidate>> _measureEasyCandidates({
    bool allNodes = false,
  }) async {
    final candidates = <EasyCandidate>[];

    void add(
      ConnectionMode mode,
      String label, {
      String? endpoint,
      int port = 443,
      int? staticLatency,
      String? chainId,
      String? chainName,
      String? chainLink,
      String? deploymentKey,
      String? workerProtocol,
    }) {
      // A failure is remembered against the exact route, so one dead node does not
      // demote its whole protocol, and one blocked worker protocol does not hide
      // the deployment's other protocols.
      final key =
          chainId ??
          chainName ??
          (deploymentKey == null ? mode.name : '$deploymentKey:$workerProtocol');
      candidates.add(
        EasyCandidate(
          mode: mode,
          label: label,
          host: endpoint,
          port: port,
          latencyMs: staticLatency,
          failures: _easyFailures[key] ?? 0,
          verified: _easyVerified.contains(key),
          chainId: chainId,
          chainName: chainName,
          chainLink: chainLink,
          deploymentKey: deploymentKey,
          workerProtocol: workerProtocol,
        ),
      );
    }

    void addNode(ChainProxy chain) {
      final address = _splitEndpoint(_chainEndpoint(chain.link));
      if (address == null) return;
      add(
        ConnectionMode.node,
        chain.name,
        endpoint: address.host,
        port: address.port,
        chainId: chain.id,
      );
    }

    // Worker and Pages deployments are the routes this app is built around, so the
    // engine gives each of them the full setting ladder: the protocol in use first,
    // then the other three. A blocked WebSocket path still leaves XHTTP, Trojan and
    // Shadowsocks to try on the same host, which is exactly what a user would do by
    // hand in Settings.
    const workerProtocols = <String>[
      'vless_ws',
      'mili_swarm',
      'vless_xhttp',
      'trojan_ws',
      'shadowsocks_ws',
    ];
    final ladder = <String>[
      device.workerProtocol,
      for (final p in workerProtocols)
        if (p != device.workerProtocol) p,
    ];
    final chosenKey = selected == null
        ? null
        : deploymentKey(selected!.account, selected!.deployment);
    final deployTargets = allNodes
        ? deployments.take(3).toList()
        : deployments
              .where(
                (d) =>
                    chosenKey == null ||
                    deploymentKey(d.account, d.deployment) == chosenKey,
              )
              .take(1)
              .toList();
    for (final target in deployTargets) {
      final host = target.deployment.customDomain ?? target.deployment.host;
      final pages = target.deployment.type == WorkerType.pages;
      final key = deploymentKey(target.account, target.deployment);
      // The selected deployment tries every protocol; the others get the protocol
      // already in use, so a long list of deployments cannot exhaust the attempts.
      final protocols = allNodes && chosenKey == key ? ladder : ladder.take(1);
      for (final protocol in protocols) {
        add(
          ConnectionMode.worker,
          '${pages ? 'Pages' : 'Worker'} · ${_protocolShortName(protocol)}',
          endpoint: host,
          deploymentKey: key,
          workerProtocol: protocol,
        );
      }
    }
    final warp = _splitEndpoint(profile.warp.endpoints.firstOrNull ?? '');
    if (profile.warp.account != null && warp != null) {
      add(ConnectionMode.warp, 'WARP', endpoint: warp.host, port: warp.port);
    }
    final masque = _splitEndpoint(profile.masque.endpoints.firstOrNull ?? '');
    if (profile.masque.account != null && masque != null) {
      add(ConnectionMode.masque, 'MASQUE', endpoint: masque.host, port: masque.port);
    }
    if (allNodes) {
      for (final chain in usableChains) {
        addNode(chain);
      }
    } else if (exitChain case final chain?) {
      addNode(chain);
    }
    final identity = protonIdentity;
    if (identity != null) {
      final profiles = allNodes
          ? protonProfiles.take(16).toList()
          : protonProfiles.take(1).toList();
      for (final proton in profiles) {
        add(
          ConnectionMode.node,
          'Proton · ${proton.server.label}',
          endpoint: proton.server.entryIp,
          port: proton.port,
          chainName: 'Proton · ${proton.server.label}',
          chainLink: proton.link(identity),
        );
      }
    }
    // Psiphon publishes no desktop build, so offering it there would only fail.
    if (!isDesktopPlatform && availableModes.contains(ConnectionMode.psiphon)) {
      add(ConnectionMode.psiphon, 'Psiphon', staticLatency: 350);
    }
    if (availableModes.contains(ConnectionMode.tor)) {
      add(ConnectionMode.tor, 'Tor', staticLatency: 900);
    }

    final measured = await Future.wait(
      candidates.map((c) async {
        if (c.host == null) return c;
        // Two samples, and the slower of the two: one dropped SYN on a filtered network
        // used to mark a working node dead, and a lucky fast handshake is not stability.
        final samples = await Future.wait([
          _tcpProbe(c.host!, c.port),
          _tcpProbe(c.host!, c.port),
        ]);
        final alive = samples.whereType<int>().toList()..sort();
        return c.withLatency(alive.isEmpty ? null : alive.last);
      }),
    );
    return measured;
  }

  /// A short protocol name for the easy-mode label.
  static String _protocolShortName(String protocol) => switch (protocol) {
    'vless_xhttp' => 'XHTTP',
    'trojan_ws' => 'Trojan',
    'shadowsocks_ws' => 'SS',
    _ => 'VLESS',
  };

  Future<void> _applyEasyCandidate(EasyCandidate candidate) async {
    if (candidate.workerProtocol != null) {
      write('device.connection.workerProtocol', candidate.workerProtocol);
    }
    if (candidate.deploymentKey != null) {
      final target = deployments
          .where(
            (d) =>
                deploymentKey(d.account, d.deployment) == candidate.deploymentKey,
          )
          .firstOrNull;
      if (target != null) selectDeployment(target.account, target.deployment);
    }
    if (candidate.chainLink != null) {
      final chain = ChainProxy(
        id: newChainId(),
        name: candidate.chainName ?? 'Node',
        link: candidate.chainLink!,
      );
      final kept = profile.chains
          .where((c) => !c.name.startsWith('Proton · '))
          .map((c) => c.toJson())
          .toList();
      write('chains', [...kept, chain.toJson()]);
      write('device.exit.chains.node', chain.id);
    } else if (candidate.mode == ConnectionMode.node && candidate.chainId != null) {
      write('device.exit.chains.node', candidate.chainId!);
    }
    setMode(candidate.mode);
    notifyListeners();
  }

  Future<bool> _waitForConnected(Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (status == VpnStatus.connected) return true;
      if (status == VpnStatus.disconnected && error != null) return false;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    return status == VpnStatus.connected;
  }

  Future<void> _waitForDisconnected() async {
    for (var i = 0; i < 25 && status != VpnStatus.disconnected; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }

  /// True when a proxied lookup returns an IP that differs from the one seen
  /// before connecting. Only the address is checked here (short timeout); the
  /// full location/ISP lookup continues in the background for the dashboard.
  Future<bool> _verifyExit({int port = LocalProxy.port}) async {
    // Twice: a cold TLS path (a fresh Tor circuit, a just-registered WARP peer) can miss
    // the first request without the route being wrong.
    for (var attempt = 0; attempt < 2; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(const Duration(milliseconds: 1500));
      }
      final client = proxiedClient(port);
      try {
        final ip = await fetchExitIp(client: client).timeout(
          const Duration(seconds: 18),
          onTimeout: () => null,
        );
        if (ip == null) continue;
        // The same address means the traffic never entered the tunnel.
        if (directIpInfo != null && directIpInfo!.ip == ip) return false;
        unawaited(refreshMyIps());
        return true;
      } catch (_) {
        // The next attempt may get through.
      } finally {
        client.close();
      }
    }
    return false;
  }

  Future<int?> _tcpProbe(
    String host,
    int port, {
    Duration timeout = const Duration(milliseconds: 1500),
  }) async {
    final watch = Stopwatch()..start();
    Socket? socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
      watch.stop();
      return watch.elapsedMilliseconds.clamp(1, 9999);
    } catch (_) {
      return null;
    } finally {
      socket?.destroy();
    }
  }

  ({String host, int port})? _splitEndpoint(String endpoint) {
    final value = endpoint.trim();
    if (value.isEmpty) return null;
    if (value.startsWith('[')) {
      final end = value.indexOf(']');
      if (end < 0) return null;
      final port = int.tryParse(value.substring(end + 1).replaceFirst(':', ''));
      if (port == null) return null;
      return (host: value.substring(1, end), port: port);
    }
    final colon = value.lastIndexOf(':');
    if (colon <= 0) return null;
    final port = int.tryParse(value.substring(colon + 1));
    if (port == null) return null;
    return (host: value.substring(0, colon), port: port);
  }

  String _chainEndpoint(String link) {
    final info = ChainInfo.of(link);
    if (info != null) return info.address;
    try {
      final uri = Uri.parse(link);
      return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
    } catch (_) {
      return '';
    }
  }

  // endregion

  // region Cloudflare API access

  /// Runs [action] with the API (routing and fallbacks are [CloudflareClient]'s).
  Future<T> _withApi<T>(
    String token,
    Future<T> Function(CloudflareApi api) action,
  ) async {
    final api = CloudflareApi(token);
    try {
      return await action(api);
    } finally {
      api.close();
    }
  }

  /// [_withApi], with Cloudflare's errors as [StateError]s for the UI.
  Future<T> _cf<T>(
    String token,
    Future<T> Function(CloudflareApi api) action,
  ) async {
    try {
      return await _withApi(token, action);
    } on CloudflareException catch (e) {
      throw StateError(e.message);
    }
  }

  // endregion

  // region deployments

  final _deploying = <String>{};
  final _deployAgain = <String>{};

  /// Why a deployment's last redeploy failed, by [deploymentKey].
  final deployErrors = <String, String>{};

  bool isDeploying(SavedCfAccount a, Deployment d) =>
      _deploying.contains(deploymentKey(a, d));

  /// A newer worker script than [d]'s is bundled.
  static bool updateAvailable(Deployment d) =>
      d.version < CloudflareApi.workerVersion;

  ({SavedCfAccount account, Deployment deployment})? _find(
    String accountId,
    WorkerType type,
  ) {
    final a = cfAccounts.where((a) => a.id == accountId).firstOrNull;
    final d = a?.deployment(type);
    return a == null || d == null ? null : (account: a, deployment: d);
  }

  /// Replaces [d] (by type) in [account] and saves.
  void _putDeployment(SavedCfAccount account, Deployment d) {
    final current = cfAccounts.where((a) => a.id == account.id).firstOrNull;
    if (current == null) return;
    unawaited(
      _saveAccounts([
        for (final a in cfAccounts)
          a.id == account.id ? current.withDeployment(d) : a,
      ]),
    );
  }

  /// Deploys the bundled script with the deployment's current ENV (also the script update).
  /// One at a time per deployment: a change while one runs deploys again after it.
  Future<void> redeploy(SavedCfAccount account, WorkerType type) async {
    final key = '${account.id}/${type.name}';
    if (!_deploying.add(key)) {
      _deployAgain.add(key);
      return;
    }
    deployErrors.remove(key);
    notifyListeners();
    try {
      do {
        _deployAgain.remove(key);
        final e = _find(account.id, type);
        if (e == null) break;
        final d = e.deployment;
        final env = CloudflareApi.encodeEnv(
          uuid: e.account.uuid,
          proxyIps: d.vless.proxyIps,
          fallbackUrl: d.vless.fallbackUrl ?? '',
          dialMode: 'dual',
        );
        final host = await _withApi(
          e.account.token,
          (api) => type == WorkerType.pages
              ? api.deployPages(e.account.id, d.name, env, create: false)
              : api.deployWorker(
                  e.account.id,
                  d.name,
                  env,
                  placement: d.vless.placement,
                  placementRegion: d.vless.placementRegion,
                ),
        );
        final now = _find(account.id, type);
        if (now != null) {
          _putDeployment(
            now.account,
            now.deployment.copyWith(
              host: host,
              version: CloudflareApi.workerVersion,
              pending: _deployAgain.contains(key),
            ),
          );
        }
      } while (_deployAgain.contains(key));
    } catch (e) {
      _deployAgain.remove(key);
      deployErrors[key] = e is CloudflareException ? e.message : '$e';
    } finally {
      _deploying.remove(key);
      notifyListeners();
    }
  }

  /// Redeploys what's due: changes that didn't deploy, and scripts older than
  /// [CloudflareApi.minWorkerVersion] (e.g. the app installed again after a long while).
  void _redeployDue() {
    for (final e in deployments) {
      final d = e.deployment;
      if (d.pending || d.version < CloudflareApi.minWorkerVersion) {
        unawaited(redeploy(e.account, d.type));
      }
    }
  }

  // endregion

  // region usage

  /// Refreshes the 24-hour Workers request usage for the selected deployment's account.
  Future<void> refreshUsage() async {
    final s = selected, w = worker;
    if (s == null || w == null || loadingUsage) return;
    loadingUsage = true;
    usageError = null;
    notifyListeners();
    try {
      // Pages Functions are reported under the project name, like Workers scripts.
      usage = await _withApi(
        s.account.token,
        (api) => api.workerUsage(w.accountId, w.name),
      );
    } catch (e) {
      usageError = e is CloudflareException
          ? e.message
          : 'Could not load usage';
    } finally {
      loadingUsage = false;
      notifyListeners();
    }
  }

  // endregion

  // region worker

  /// Waits for the selected deployment to come online: a WebSocket handshake, as a VPN client
  /// would start one. New workers.dev / pages.dev hosts take a little while to go live.
  /// Returns false if it's still unreachable (~2 minutes).
  Future<bool> waitForWorkerOnline() async {
    final w = worker;
    if (w == null) return false;
    for (var i = 0; i < 40; i++) {
      try {
        final socket = await WebSocket.connect('wss://${w.host}/')
            .timeout(const Duration(seconds: 10));
        await socket.close();
        return true;
      } catch (_) {
        await Future<void>.delayed(const Duration(seconds: 3));
      }
    }
    return false;
  }

  ({SavedCfAccount account, Deployment deployment}) _manageable() =>
      selected ??
      (throw StateError('No VPN worker yet. Add a Cloudflare account first.'));

  /// Routes [hostname] to the selected deployment in Cloudflare (replacing its previous one).
  Future<void> setCustomDomain(String hostname) async {
    final s = _manageable();
    final w = worker!;
    if (hostname == w.customDomain) return;
    await _cf(s.account.token, (api) async {
      if (w.customDomain != null) {
        await api.detachCustomDomain(w, w.customDomain!);
      }
      await api.attachCustomDomain(w, hostname);
    });
    _putDeployment(
      s.account,
      s.deployment.copyWith(customDomain: () => hostname),
    );
    _markChangedWhileConnected();
  }

  /// Detaches the selected deployment's custom domain in Cloudflare.
  Future<void> removeCustomDomain() async {
    final s = _manageable();
    final w = worker!;
    final domain = w.customDomain;
    if (domain == null) return;
    await _cf(s.account.token, (api) => api.detachCustomDomain(w, domain));
    _putDeployment(s.account, s.deployment.copyWith(customDomain: () => null));
    _markChangedWhileConnected();
  }

  // endregion

  // region Cloudflare accounts

  Future<void> _saveAccounts(List<SavedCfAccount> accounts) async {
    cfAccounts = accounts;
    _profile = null;
    notifyListeners();
    await _secrets.write(
      key: _kSecretAccounts,
      value: jsonEncode(cfAccounts.map((a) => a.toJson()).toList()),
    );
  }

  /// Checks [token]; returns it cleaned up, its user's email and the accounts it can access.
  Future<({String token, String email, List<CfAccount> accounts})> checkCfToken(
    String token,
  ) async {
    final CloudflareApi api;
    try {
      api = CloudflareApi(token);
    } on CloudflareException catch (e) {
      throw StateError(e.message);
    }
    try {
      final accounts = await api.accounts();
      if (accounts.isEmpty) {
        throw StateError('This token has no account access');
      }
      return (
        token: api.token,
        email: await api.userEmail(),
        accounts: accounts,
      );
    } on CloudflareException catch (e) {
      throw StateError(e.message);
    } finally {
      api.close();
    }
  }

  /// Deploys a fresh [type] worker in [accountId] with [uuid] in its ENV; nothing is saved (see
  /// [addCfAccount]). Through Network failures throw [NetworkStateError].
  Future<Deployment> deployFresh({
    required String token,
    required String accountId,
    required WorkerType type,
    required String uuid,
  }) async {
    final env = CloudflareApi.encodeEnv(
      uuid: uuid,
      proxyIps: const [],
      fallbackUrl: '',
      dialMode: 'dual',
    );
    final api = CloudflareApi(token);
    try {
      final name = await api.freeName(accountId, type);
      final host = type == WorkerType.pages
          ? await api.deployPages(accountId, name, env, create: true)
          : await api.deployWorker(accountId, name, env);
      return Deployment(
        type: type,
        name: name,
        host: host,
        version: CloudflareApi.workerVersion,
      );
    } on CloudflareException catch (e) {
      throw StateError(e.message);
    } catch (e) {
      if (isNetworkError(e)) {
        throw NetworkStateError("Can't reach Cloudflare: $e");
      }
      rethrow;
    } finally {
      api.close();
    }
  }

  /// Saves [account] once its Workers and Pages are both deployed, and selects it unless a usable
  /// deployment already is. Adding an account again replaces it: its earlier workers are deleted
  /// from Cloudflare (best effort).
  Future<void> addCfAccount({
    required String token,
    required String email,
    required CfAccount account,
    required String uuid,
    required List<Deployment> deployments,
  }) async {
    final earlier = cfAccounts.where((a) => a.id == account.id).firstOrNull;
    if (earlier != null) {
      await _deleteDeployments(earlier).catchError((_) {});
    }
    final saved = SavedCfAccount(
      id: account.id,
      name: account.name,
      token: token,
      email: email,
      uuid: uuid,
      deployments: [...deployments]
        ..sort((a, b) => a.type.index.compareTo(b.type.index)),
    );
    final wasUsable = selected != null && selected!.account.id != account.id;
    await _saveAccounts([
      ...cfAccounts.where((a) => a.id != account.id),
      saved,
    ]);
    if (!wasUsable) selectDeployment(saved, saved.deployments.first);
  }

  /// Deletes [deployments] of [accountId] from Cloudflare, custom domains first (see
  /// CloudflareApi.deleteDeployment). The setup wizard uses it for a half-deployed account it
  /// skips.
  Future<void> deleteFresh({
    required String token,
    required String accountId,
    required List<Deployment> deployments,
  }) async {
    final api = CloudflareApi(token);
    try {
      for (final d in deployments) {
        await api.deleteDeployment(
          ActiveWorker(
            accountId: accountId,
            name: d.name,
            type: d.type,
            host: d.host,
            customDomain: d.customDomain,
          ),
        );
      }
    } finally {
      api.close();
    }
  }

  Future<void> _deleteDeployments(SavedCfAccount account) =>
      _cf(account.token, (api) async {
        for (final d in account.deployments) {
          await api.deleteDeployment(
            ActiveWorker(
              accountId: account.id,
              name: d.name,
              type: d.type,
              host: d.host,
              customDomain: d.customDomain,
            ),
          );
        }
      });

  /// Removes the account: its custom domains and workers from Cloudflare, then the account from
  /// this device. With [cleanUp] false (Cloudflare couldn't be reached or refused), only the
  /// latter. Network failures throw [NetworkStateError].
  Future<void> removeCfAccount(
    SavedCfAccount account, {
    bool cleanUp = true,
  }) async {
    if (selected?.account.id == account.id &&
        status != VpnStatus.disconnected) {
      await disconnect();
    }
    if (cleanUp) {
      try {
        await _deleteDeployments(account);
      } on StateError {
        rethrow;
      } catch (e) {
        if (isNetworkError(e)) {
          throw NetworkStateError("Can't reach Cloudflare: $e");
        }
        rethrow;
      }
    }
    await _saveAccounts(cfAccounts.where((a) => a.id != account.id).toList());
  }

  // endregion
}

/// Makes [AppState] available to the widget tree.
class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);

  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  /// Access without subscribing to rebuilds (for callbacks).
  static AppState read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
