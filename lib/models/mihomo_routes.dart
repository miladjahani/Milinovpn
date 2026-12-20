import 'dart:convert';

/// Which node or action a category route uses (Bowel-style multi-node routing).
enum MihomoRouteMode {
  /// Pin a specific node for this category (with automatic failover if it drops).
  manual,

  /// Continuously select the lowest-latency node for this category.
  auto,

  /// Bypass the tunnel completely for this category.
  direct,

  /// Block all traffic matching this category.
  reject,
}

/// One concurrent category route shared by both Mihomo and Concord cores.
///
/// Modeled natively after Bowel's concurrent multi-node category routing:
/// each category owns its own proxy group, failover companion, local probe
/// listener, domain rules, and optional IP-CIDR rules so multiple nodes run
/// simultaneously for different traffic categories.
class MihomoRouteGroup {
  /// Stable key: built-in (`ai`, `streaming`, `dev`, `social`, `global`) or
  /// custom (`custom_<slug>`).
  final String id;

  /// Optional human-readable label for custom categories.
  final String? label;

  /// True for user-added or preset-pack categories (can be deleted).
  final bool isCustom;

  /// False leaves the route's domains on the global group.
  final bool enabled;

  /// True emits the built-in domain list of this purpose.
  final bool preset;

  /// Exit lock: the group has no DIRECT fallback, so a dead node cuts traffic
  /// instead of sending it around the tunnel.
  final bool locked;

  /// Routing mode: manual node, auto fastest, direct bypass, or reject block.
  final MihomoRouteMode mode;

  /// The node picked in manual mode; null means the group's own default.
  final String? selected;

  /// Domains added by the user, matched as DOMAIN-SUFFIX.
  final List<String> domains;

  /// Optional IP / CIDR blocks matched as IP-CIDR (no-resolve).
  final List<String> ipCidrs;

  const MihomoRouteGroup({
    required this.id,
    this.label,
    this.isCustom = false,
    this.enabled = true,
    this.preset = true,
    this.locked = false,
    this.mode = MihomoRouteMode.manual,
    this.selected,
    this.domains = const [],
    this.ipCidrs = const [],
  });

  bool get isGlobal => id == 'global';

  /// Safe uppercase identifier for YAML proxy-group names.
  String get safeKey => id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_').toUpperCase();

  /// The proxy group name in the generated Mihomo / Concord config.
  String get groupName => isGlobal ? MihomoRoutes.globalGroup : 'MILI-$safeKey';

  MihomoRouteGroup copyWith({
    String? label,
    bool? isCustom,
    bool? enabled,
    bool? preset,
    bool? locked,
    MihomoRouteMode? mode,
    String? selected,
    bool clearSelected = false,
    List<String>? domains,
    List<String>? ipCidrs,
  }) => MihomoRouteGroup(
    id: id,
    label: label ?? this.label,
    isCustom: isCustom ?? this.isCustom,
    enabled: enabled ?? this.enabled,
    preset: preset ?? this.preset,
    locked: locked ?? this.locked,
    mode: mode ?? this.mode,
    selected: clearSelected ? null : (selected ?? this.selected),
    domains: domains ?? this.domains,
    ipCidrs: ipCidrs ?? this.ipCidrs,
  );

  factory MihomoRouteGroup.fromJson(Map<String, dynamic> json) {
    final mode = switch ('${json['mode'] ?? ''}') {
      'auto' => MihomoRouteMode.auto,
      'direct' => MihomoRouteMode.direct,
      'reject' => MihomoRouteMode.reject,
      _ => MihomoRouteMode.manual,
    };
    return MihomoRouteGroup(
      id: '${json['id'] ?? ''}',
      label: (json['label'] as String?)?.trim().isEmpty == true
          ? null
          : (json['label'] as String?)?.trim(),
      isCustom: json['isCustom'] == true,
      enabled: json['enabled'] != false,
      preset: json['preset'] != false,
      locked: json['locked'] == true,
      mode: mode,
      selected: (json['selected'] as String?)?.trim().isEmpty == true
          ? null
          : (json['selected'] as String?)?.trim(),
      domains: [
        for (final value in (json['domains'] as List? ?? const []))
          if ('$value'.trim().isNotEmpty) '$value'.trim(),
      ],
      ipCidrs: [
        for (final value in (json['ipCidrs'] as List? ?? const []))
          if ('$value'.trim().isNotEmpty) '$value'.trim(),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    if (label != null && label!.isNotEmpty) 'label': label,
    if (isCustom) 'isCustom': true,
    'enabled': enabled,
    'preset': preset,
    'locked': locked,
    'mode': mode.name,
    if (selected != null) 'selected': selected,
    if (domains.isNotEmpty) 'domains': domains,
    if (ipCidrs.isNotEmpty) 'ipCidrs': ipCidrs,
  };
}

/// Optional one-tap Bowel-style category packs users can add on top of the 4 defaults.
class RouteCategoryPack {
  final String id;
  final String titleFa;
  final String titleEn;
  final List<String> domains;
  final MihomoRouteMode defaultMode;

  const RouteCategoryPack({
    required this.id,
    required this.titleFa,
    required this.titleEn,
    required this.domains,
    this.defaultMode = MihomoRouteMode.manual,
  });
}

/// Every concurrent category route of the Mihomo & Concord engines, in rule order.
class MihomoRoutes {
  final List<MihomoRouteGroup> groups;

  const MihomoRoutes(this.groups);

  /// The global group every unmatched connection ends in.
  static const globalGroup = 'MILI';

  /// Built-in default category IDs (preserved in exact order for compatibility).
  static const defaultIds = ['ai', 'streaming', 'dev', 'social', 'global'];

  /// One-tap Bowel-inspired category packs that users can install with one tap.
  static const extraPacks = <RouteCategoryPack>[
    RouteCategoryPack(
      id: 'gaming',
      titleFa: 'گیمینگ و بازی آنلاین',
      titleEn: 'Gaming & Low-Latency',
      domains: [
        'steampowered.com',
        'steamcommunity.com',
        'steamstatic.com',
        'epicgames.com',
        'riotgames.com',
        'valorant.com',
        'leagueoflegends.com',
        'battle.net',
        'blizzard.com',
        'ea.com',
        'playstation.com',
        'playstation.net',
        'xboxlive.com',
        'ubisoft.com',
        'faceit.com',
        'supercell.com',
      ],
    ),
    RouteCategoryPack(
      id: 'finance',
      titleFa: 'مالی و کریپتو (IP ثابت)',
      titleEn: 'Finance & Crypto (Fixed IP)',
      domains: [
        'binance.com',
        'coinbase.com',
        'kraken.com',
        'okx.com',
        'bybit.com',
        'kucoin.com',
        'tradingview.com',
        'paypal.com',
        'wise.com',
        'stripe.com',
        'revolut.com',
        'interactivebrokers.com',
      ],
    ),
    RouteCategoryPack(
      id: 'apple_google',
      titleFa: 'سرویس‌های گوگل و اپل',
      titleEn: 'Google & Apple Services',
      domains: [
        'google.com',
        'googleapis.com',
        'gstatic.com',
        'play.google.com',
        'apple.com',
        'icloud.com',
        'mzstatic.com',
        'cdn-apple.com',
      ],
    ),
    RouteCategoryPack(
      id: 'iran_direct',
      titleFa: 'بانک و سایت‌های ایران (مستقیم)',
      titleEn: 'Iran Banking & Local (Direct)',
      defaultMode: MihomoRouteMode.direct,
      domains: [
        'ir',
        'shaparak.ir',
        'bmi.ir',
        'bankmellat.ir',
        'saderatbank.ir',
        'digikala.com',
        'snapp.ir',
        'divar.ir',
        'aparat.com',
        'telewebion.com',
      ],
    ),
  ];

  /// The domains each purpose starts with. A domain here follows the whole
  /// host: `openai.com` also covers `api.openai.com`.
  static const presets = <String, List<String>>{
    'ai': [
      'openai.com',
      'chatgpt.com',
      'oaistatic.com',
      'oaiusercontent.com',
      'anthropic.com',
      'claude.ai',
      'gemini.google.com',
      'aistudio.google.com',
      'copilot.microsoft.com',
      'perplexity.ai',
      'poe.com',
      'grok.com',
      'x.ai',
      'mistral.ai',
      'huggingface.co',
      'openrouter.ai',
      'deepseek.com',
      'midjourney.com',
      'suno.com',
      'elevenlabs.io',
      'manus.im',
    ],
    'streaming': [
      'netflix.com',
      'nflxvideo.net',
      'nflximg.net',
      'youtube.com',
      'youtubekids.com',
      'googlevideo.com',
      'ytimg.com',
      'disneyplus.com',
      'bamgrid.com',
      'hulu.com',
      'hbomax.com',
      'max.com',
      'primevideo.com',
      'amazonvideo.com',
      'aiv-cdn.net',
      'spotify.com',
      'scdn.co',
      'twitch.tv',
      'ttvnw.net',
      'dazn.com',
      'crunchyroll.com',
      'vrv.co',
      'bilibili.com',
      'iq.com',
      'vimeo.com',
      'soundcloud.com',
      'tidal.com',
      'tv.apple.com',
      'music.apple.com',
      'deezer.com',
      'pluto.tv',
      'tubitv.com',
      'viu.com',
    ],
    'dev': [
      'github.com',
      'githubusercontent.com',
      'githubassets.com',
      'ghcr.io',
      'gitlab.com',
      'bitbucket.org',
      'docker.com',
      'docker.io',
      'registry-1.docker.io',
      'npmjs.org',
      'npmjs.com',
      'yarnpkg.com',
      'pypi.org',
      'pythonhosted.org',
      'crates.io',
      'golang.org',
      'go.dev',
      'proxy.golang.org',
      'stackoverflow.com',
      'stackexchange.com',
      'jetbrains.com',
      'cursor.com',
      'windsurf.com',
      'sourceforge.net',
      'maven.org',
      'gradle.org',
    ],
    'social': [
      'telegram.org',
      't.me',
      'telegram.me',
      'telegram-cdn.org',
      'whatsapp.com',
      'whatsapp.net',
      'instagram.com',
      'cdninstagram.com',
      'facebook.com',
      'fbcdn.net',
      'messenger.com',
      'x.com',
      'twitter.com',
      'twimg.com',
      'reddit.com',
      'redd.it',
      'redditmedia.com',
      'discord.com',
      'discordapp.com',
      'discord.gg',
      'linkedin.com',
      'licdn.com',
      'threads.net',
      'threads.com',
      'signal.org',
      'whispersystems.org',
      'snapchat.com',
      'sc-cdn.net',
      'pinterest.com',
      'pinimg.com',
      'tiktok.com',
      'tiktokcdn.com',
      'bsky.app',
      'mastodon.social',
      'vk.com',
      'line.me',
      'naver.com',
    ],
    'global': [],
  };

  /// Every default route on with Bowel-style per-category auto selection
  /// (AI, Streaming, Dev, Social each auto-pick their fastest node; global stays selectable).
  static MihomoRoutes get defaults => MihomoRoutes([
    for (final id in defaultIds) MihomoRouteGroup(id: id),
  ]);

  MihomoRouteGroup group(String id) => groups.firstWhere(
    (item) => item.id == id,
    orElse: () => MihomoRouteGroup.fromJson({'id': id}),
  );

  bool hasGroup(String id) => groups.any((item) => item.id == id);

  MihomoRoutes update(
    String id,
    MihomoRouteGroup Function(MihomoRouteGroup) change,
  ) => MihomoRoutes([
    for (final item in groups) item.id == id ? change(item) : item,
  ]);

  /// Adds a custom category right before the `global` catch-all group.
  MihomoRoutes addCustom(MihomoRouteGroup custom) {
    if (hasGroup(custom.id)) return this;
    final out = <MihomoRouteGroup>[];
    var inserted = false;
    for (final item in groups) {
      if (item.isGlobal && !inserted) {
        out.add(custom.copyWith(isCustom: true));
        inserted = true;
      }
      out.add(item);
    }
    if (!inserted) out.add(custom.copyWith(isCustom: true));
    return MihomoRoutes(out);
  }

  /// Removes a custom category (built-in categories cannot be deleted).
  MihomoRoutes removeCustom(String id) => MihomoRoutes([
    for (final item in groups)
      if (item.id != id || !item.isCustom) item,
  ]);

  /// Reads a stored payload, keeping defaults for built-in routes AND
  /// preserving all user-created custom categories.
  static MihomoRoutes decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return defaults;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return defaults;
      final stored = <String, MihomoRouteGroup>{};
      final customOrder = <MihomoRouteGroup>[];
      for (final entry in decoded.whereType<Map>()) {
        final group = MihomoRouteGroup.fromJson(
          Map<String, dynamic>.from(entry),
        );
        if (group.id.isEmpty) continue;
        if (defaultIds.contains(group.id)) {
          stored[group.id] = group;
        } else if (group.isCustom) {
          customOrder.add(group);
        }
      }
      if (stored.isEmpty && customOrder.isEmpty) return defaults;
      final merged = <MihomoRouteGroup>[];
      for (final fallback in defaults.groups) {
        if (fallback.isGlobal) {
          merged.addAll(customOrder);
        }
        merged.add(stored[fallback.id] ?? fallback);
      }
      return MihomoRoutes(merged);
    } catch (_) {
      return defaults;
    }
  }

  String encode() => jsonEncode([for (final item in groups) item.toJson()]);

  /// The domains of one route: its preset plus the user's own, without repeats.
  List<String> domainsOf(MihomoRouteGroup item) {
    if (!item.enabled || item.isGlobal) return const [];
    final seen = <String>{};
    final out = <String>[];
    for (final domain in [
      if (item.preset) ...presets[item.id] ?? const <String>[],
      ...item.domains,
    ]) {
      final clean = domain.trim().toLowerCase();
      if (clean.isEmpty || !seen.add(clean)) continue;
      out.add(clean);
    }
    return out;
  }

  /// Normalized IP/CIDR rules for one route.
  List<String> ipCidrsOf(MihomoRouteGroup item) {
    if (!item.enabled || item.isGlobal) return const [];
    final seen = <String>{};
    final out = <String>[];
    for (final raw in item.ipCidrs) {
      final clean = raw.trim();
      if (clean.isEmpty || !seen.add(clean)) continue;
      out.add(clean.contains('/') ? clean : '$clean/32');
    }
    return out;
  }
}
