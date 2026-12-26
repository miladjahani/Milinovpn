import '../models/settings.dart';

/// Builds real `aether` CLI argument lists and command parsing for the Aether
/// (Rust + quiche) anti-censorship engine across Android, Windows, and Linux.
class AetherConfigBuilder {
  const AetherConfigBuilder._();

  static const int defaultSocksPort = 1819;
  static const int workerUpstreamPort = 10832;

  /// Smart 1-tap presets that hide CLI complexity while keeping full manual
  /// override available under the `custom` preset.
  static const Map<String, ({String protocol, String transport, String scan, bool upstreamWorker})>
      presets = {
    'smart': (
      protocol: 'masque',
      transport: 'auto',
      scan: 'balanced',
      upstreamWorker: false,
    ),
    'h3_turbo': (
      protocol: 'masque',
      transport: 'h3',
      scan: 'balanced',
      upstreamWorker: false,
    ),
    'stealth': (
      protocol: 'masque',
      transport: 'h2',
      scan: 'verified',
      upstreamWorker: false,
    ),
    'double_hop': (
      protocol: 'gool',
      transport: 'h2',
      scan: 'balanced',
      upstreamWorker: false,
    ),
    'worker_hybrid': (
      protocol: 'masque',
      transport: 'h2',
      scan: 'turbo',
      upstreamWorker: true,
    ),
  };

  /// Resolves the effective protocol/transport/scan/upstream parameters from
  /// [device] (applying the chosen preset unless `preset == 'custom'`).
  static ({
    String protocol,
    String transport,
    String scan,
    bool upstreamWorker,
  }) resolveProfile(DeviceSettings device) {
    final p = presets[device.aetherPreset];
    if (p != null) {
      return (
        protocol: p.protocol,
        transport: p.transport,
        scan: p.scan,
        upstreamWorker: p.upstreamWorker,
      );
    }
    return (
      protocol: device.aetherProtocol,
      transport: device.aetherTransport,
      scan: device.aetherScan,
      upstreamWorker: device.aetherUpstreamWorker,
    );
  }

  /// Builds the exact argv list passed to `libaether.so` / `aether` / `aether.exe`.
  ///
  /// When [upstreamSocksPort] is non-null (Worker/Pages hybrid mode), Aether
  /// dials out over HTTP/2 through the local Xray Worker/Pages SOCKS5 bridge.
  static List<String> buildArgs(
    DeviceSettings device, {
    int? bindPort,
    int? upstreamSocksPort,
    String? injectedPeer,
  }) {
    final eff = resolveProfile(device);
    final port = bindPort ?? device.aetherPort;
    final args = <String>[
      '--bind',
      '127.0.0.1:$port',
      '--stats',
      '--stats-secs',
      '10',
    ];

    // Protocol carrier
    switch (eff.protocol) {
      case 'wg':
        args.add('--wg');
      case 'gool':
        args.add('--gool');
      case 'mim':
        args.add('--mim');
      case 'gool-classic':
        args.add('--gool-classic');
      case 'masque':
      default:
        args.add('--masque');
    }

    // Transport (HTTP/2 is required when dialing through a TCP/SOCKS5 upstream)
    if (upstreamSocksPort != null) {
      args.addAll(['--upstream', 'socks5://127.0.0.1:$upstreamSocksPort']);
      if (eff.protocol == 'masque' || eff.protocol == 'gool' || eff.protocol == 'mim') {
        args.add('--h2');
      }
    } else if (eff.transport == 'h2') {
      args.add('--h2');
    } else if (eff.transport == 'h3') {
      args.add('--h3');
    }

    // Scan depth
    switch (eff.scan) {
      case 'turbo':
        args.add('--turbo');
      case 'thorough':
        args.add('--thorough');
      case 'verified':
        args.add('--verified');
      case 'ironclad':
        args.add('--ironclad');
      case 'balanced':
      default:
        args.add('--balanced');
    }

    // Address family
    switch (device.aetherIpMode) {
      case 'v6':
        args.add('-6');
      case 'both':
        args.add('--dual');
      case 'v4':
      default:
        args.add('-4');
    }

    // Reconnect speed
    args.add(device.aetherQuickReconnect ? '--quick-reconnect' : '--no-quick-reconnect');

    // Exit location & AI-Safe guard
    // Note: Single-hop Cloudflare WARP/MASQUE from Iran always assigns an IP
    // tagged `IR via FRA`, so enforcing `!IR` on single-hop causes an endless
    // reconnect loop. Only apply AI-Safe Exit on multi-hop or Worker Hybrid.
    final region = device.exitRegion.trim().toUpperCase();
    final canChangeExitGeo =
        upstreamSocksPort != null ||
        eff.protocol == 'gool' ||
        eff.protocol == 'mim' ||
        eff.protocol == 'gool-classic';
    if (region.isNotEmpty && region != 'AUTO') {
      args.addAll(['--exit-loc', region]);
    } else if (device.aetherAiSafeExit && canChangeExitGeo) {
      args.addAll(['--exit-loc', '!IR,HK,CN,RU']);
    }

    // Optional MASQUE/WARP peer injection (ignore Cloudflare VLESS/CDN IPs
    // such as 104.16.0.0/12 and 172.64.0.0/13 which reject CONNECT-IP with 400).
    final peer = (injectedPeer ?? device.aetherPeer).trim();
    if (peer.isNotEmpty && !isCloudflareCdnIp(peer)) {
      final isBareIpv6 =
          peer.contains(':') && !peer.startsWith('[') && peer.indexOf(':') != peer.lastIndexOf(':');
      final formattedPeer = isBareIpv6
          ? '[$peer]:443'
          : (peer.contains(':') ? peer : '$peer:443');
      args.addAll(['--peer', formattedPeer]);
    }

    // Optional MASQUE SNI override
    final sni = device.aetherMasqueSni.trim();
    if (sni.isNotEmpty) {
      args.addAll(['--masque-sni', sni]);
    }

    // Optional extra user flags (shell-tokenized safely)
    final extra = device.aetherExtraArgs.trim();
    if (extra.isNotEmpty) {
      args.addAll(_splitFlags(extra));
    }

    return args;
  }

  /// Parses a pasted `aether ...` command string into a patch map of Aether
  /// settings (mirroring the official engine flags).
  static Map<String, Object> parseCommand(String command) {
    final tokens = _splitFlags(command);
    final patch = <String, Object>{'preset': 'custom'};
    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      if (i == 0 && (t == 'aether' || t == './aether' || t == 'aether.exe')) {
        continue;
      }
      switch (t) {
        case '--masque':
          patch['protocol'] = 'masque';
        case '--wg' || '--wireguard' || '--warp':
          patch['protocol'] = 'wg';
        case '--gool' || '--wiw':
          patch['protocol'] = 'gool';
        case '--mim' || '--masque-in-masque':
          patch['protocol'] = 'mim';
        case '--gool-classic':
          patch['protocol'] = 'gool-classic';
        case '--h2' || '--http2':
          patch['transport'] = 'h2';
        case '--h3' || '--quic':
          patch['transport'] = 'h3';
        case '--turbo':
          patch['scan'] = 'turbo';
        case '--balanced':
          patch['scan'] = 'balanced';
        case '--thorough':
          patch['scan'] = 'thorough';
        case '--verified' || '--stealth':
          patch['scan'] = 'verified';
        case '--ironclad':
          patch['scan'] = 'ironclad';
        case '-4':
          patch['ipMode'] = 'v4';
        case '-6':
          patch['ipMode'] = 'v6';
        case '--dual':
          patch['ipMode'] = 'both';
        case '--quick-reconnect':
          patch['quickReconnect'] = true;
        case '--no-quick-reconnect':
          patch['quickReconnect'] = false;
        case '--peer' when i + 1 < tokens.length:
          patch['peer'] = tokens[++i];
        case '--masque-sni' when i + 1 < tokens.length:
          patch['masqueSni'] = tokens[++i];
      }
    }
    return patch;
  }


  /// Returns true if [hostOrPeer] is a Cloudflare CDN HTTP/VLESS edge IP
  /// (104.16.0.0/12 or 172.64.0.0/13), which does NOT serve MASQUE/WARP
  /// CONNECT-IP and always responds with HTTP 400/404.
  static bool isCloudflareCdnIp(String hostOrPeer) {
    var host = hostOrPeer.trim();
    if (host.isEmpty || host.startsWith('[')) return false;
    final colon = host.indexOf(':');
    if (colon > 0) host = host.substring(0, colon);
    final parts = host.split('.');
    if (parts.length != 4) return false;
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    if (a == null || b == null) return false;
    if (a == 104 && b >= 16 && b <= 31) return true;
    if (a == 172 && b >= 64 && b <= 71) return true;
    return false;
  }

  static List<String> _splitFlags(String input) {
    final out = <String>[];
    final buf = StringBuffer();
    String? quote;
    for (var i = 0; i < input.length; i++) {
      final ch = input[i];
      if (quote != null) {
        if (ch == quote) {
          quote = null;
        } else {
          buf.write(ch);
        }
      } else if (ch == '"' || ch == "'") {
        quote = ch;
      } else if (ch.trim().isEmpty) {
        if (buf.isNotEmpty) {
          out.add(buf.toString());
          buf.clear();
        }
      } else {
        buf.write(ch);
      }
    }
    if (buf.isNotEmpty) out.add(buf.toString());
    return out;
  }
}
