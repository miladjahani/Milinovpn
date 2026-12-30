import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../services/mili_ip_pool.dart';
import '../services/mili_live_scanner.dart';
import '../services/scanner_channel.dart';
import '../services/xray_config.dart';
import '../state/app_state.dart';
import 'expressive.dart';
import 'mili_i18n.dart';
import 'prefs.dart';
import 'theme.dart';

class CloudflareScannerPage extends StatefulWidget {
  const CloudflareScannerPage({super.key, required this.protocol});

  final ScanProtocol protocol;

  @override
  State<CloudflareScannerPage> createState() => _CloudflareScannerPageState();
}

class _CloudflareScannerPageState extends State<CloudflareScannerPage> {
  final _probeCount = TextEditingController(text: '100');
  final _outputCount = TextEditingController(text: '10');
  final _attemptInterval = TextEditingController(text: '50');
  final _probeInterval = TextEditingController(text: '100');
  ScanProtocol get _protocol => widget.protocol;
  String _mode = 'normal';
  bool _customCidrs = false;
  Set<String> _selectedCidrs = {};
  List<String> _cidrs = const [];
  StreamSubscription<ScannerEvent>? _events;
  bool _loadingCidrs = true;
  bool _running = false;
  bool _paused = false;
  int _attemptCount = 3;
  late int _port;
  late Set<int> _selectedPorts;
  int? _resultPort;
  int _completed = 0;
  int _total = 0;
  String? _phase;
  String? _error;
  List<ScanResult> _results = const [];
  Set<String> _selectedResults = {};
  final _liveScanner = MiliLiveScanner();
  final Map<String, MiliScanResult> _audits = {};
  bool _auditing = false;
  int _auditDone = 0;
  int _auditTotal = 0;

  @override
  void initState() {
    super.initState();
    _port = _protocol == ScanProtocol.warp ? 2408 : 443;
    // BPB-style MCI/Iran defaults: Fragment for MASQUE H2, Noise for MASQUE H3 & WARP,
    // and simultaneous multi-port scanning out of the box.
    _mode = switch (_protocol) {
      ScanProtocol.masqueH2 => 'fragment',
      ScanProtocol.masqueH3 || ScanProtocol.warp => 'noise',
      ScanProtocol.vless => 'fragment',
    };
    _selectedPorts = switch (_protocol) {
      ScanProtocol.vless => {443},
      ScanProtocol.masqueH2 => {443, 8443, 2053},
      ScanProtocol.masqueH3 => {443, 2408, 500, 1701, 4500},
      ScanProtocol.warp => {2408, 500, 1701, 4500, 854},
    };
    if (_protocol.isMasque) _attemptCount = 3;
    unawaited(_loadCidrs());
    // Scanner settings are per protocol and survive leaving the page.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final saved = AppScope.read(context).device.scanners[_protocol.wireName];
      if (saved == null) return;
      setState(() {
        int? number(String key) =>
            saved[key] is num ? (saved[key] as num).toInt() : null;
        final probe = number('probeCount');
        final output = number('outputCount');
        final attemptGap = number('attemptInterval');
        final probeGap = number('probeInterval');
        final attempts = number('attemptCount');
        final port = number('port');
        if (probe != null) _probeCount.text = '$probe';
        if (output != null) _outputCount.text = '$output';
        if (attemptGap != null) _attemptInterval.text = '$attemptGap';
        if (probeGap != null) _probeInterval.text = '$probeGap';
        if (attempts != null) _attemptCount = attempts;
        if (port != null) _port = port;
        if (saved['ports'] case final List savedPorts) {
          final parsed = savedPorts.whereType<num>().map((e) => e.toInt()).toSet();
          if (parsed.isNotEmpty) _selectedPorts = parsed;
        }
        if (saved['mode'] case final String v) _mode = v;
        if (saved['customCidrs'] == true) _customCidrs = true;
        if (saved['selectedCidrs'] case final List v) {
          final wanted = v.whereType<String>().toSet();
          _selectedCidrs = _cidrs.isEmpty
              ? wanted
              : wanted.intersection(_cidrs.toSet());
        }
      });
    });
  }

  @override
  void dispose() {
    _liveScanner.cancel();
    _events?.cancel();
    _probeCount.dispose();
    _outputCount.dispose();
    _attemptInterval.dispose();
    _probeInterval.dispose();
    super.dispose();
  }

  Future<void> _loadCidrs() async {
    setState(() {
      _loadingCidrs = true;
      _error = null;
      _cidrs = const [];
      _selectedCidrs = {};
    });
    try {
      final values = await ScannerAssets.loadCidrs(
        warpLike: _protocol.isWarpLike,
      );
      if (!mounted) return;
      setState(() {
        _cidrs = values;
        // Keep a restored custom selection when it is still in the bundled list.
        _selectedCidrs = _selectedCidrs.intersection(values.toSet());
        _loadingCidrs = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loadingCidrs = false;
      });
    }
  }

  Future<void> _selectCidrs() async {
    final selected = Set<String>.of(_selectedCidrs);
    var query = '';
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text(MiliLocale.t('انتخاب رنج‌های CIDR', 'Select CIDRs')),
          content: SizedBox(
            width: 420,
            height: 420,
            child: Column(
              spacing: 12,
              children: [
                TextField(
                  decoration: InputDecoration(labelText: MiliLocale.t('جستجوی CIDR', 'Search CIDRs')),
                  onChanged: (value) =>
                      update(() => query = value.trim().toLowerCase()),
                ),
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final filtered = _cidrs
                          .where((cidr) => cidr.toLowerCase().contains(query))
                          .toList();
                      final ordered = [
                        ...filtered.where(selected.contains),
                        ...filtered.where((cidr) => !selected.contains(cidr)),
                      ];
                      return ListView.builder(
                        primary: false,
                        itemCount: ordered.length,
                        itemBuilder: (context, index) {
                          final cidr = ordered[index];
                          final isSelected = selected.contains(cidr);
                          void toggle() {
                            update(
                              () => isSelected
                                  ? selected.remove(cidr)
                                  : selected.add(cidr),
                            );
                            if (!isSelected) {
                              Scrollable.of(context).position.jumpTo(0);
                            }
                          }

                          return MergeSemantics(
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Transform.translate(
                                offset: const Offset(-11, 0),
                                child: Checkbox(
                                  value: isSelected,
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  onChanged: (_) => toggle(),
                                ),
                              ),
                              title: Text(cidr),
                              onTap: toggle,
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(MiliLocale.t('انصراف', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, selected),
              child: Text(MiliLocale.t('اعمال', 'Apply')),
            ),
          ],
        ),
      ),
    );
    if (!mounted || result == null) return;
    setState(() => _selectedCidrs = result);
  }

  Future<void> _start(AppState state) async {
    final probeCount = int.tryParse(_probeCount.text);
    final output = int.tryParse(_outputCount.text);
    final attemptInterval = int.tryParse(_attemptInterval.text);
    final probeInterval = int.tryParse(_probeInterval.text);

    if (probeCount == null || probeCount < 10 || probeCount > 1000000) {
      setState(() => _error = 'Probe count must be between 10 and 1000000.');
      return;
    }
    if (output == null || output < 1 || output > probeCount) {
      setState(() => _error = 'Output count must be 1 and $probeCount.');
      return;
    }
    if (attemptInterval == null ||
        attemptInterval < 10 ||
        attemptInterval > 100) {
      setState(
        () => _error = 'Attempt interval must be between 10 and 100 ms.',
      );
      return;
    }
    if (probeInterval == null || probeInterval < 100 || probeInterval > 1000) {
      setState(
        () => _error = 'Probe interval must be between 100 and 1000 ms.',
      );
      return;
    }
    final cidrs = _customCidrs ? _selectedCidrs.toList() : _cidrs;
    if (cidrs.isEmpty) {
      setState(() => _error = 'Select at least one CIDR.');
      return;
    }
    if (state.isReady) {
      state.write('device.scanners.${_protocol.wireName}', {
        'probeCount': probeCount,
        'outputCount': output,
        'attemptCount': _attemptCount,
        'attemptInterval': attemptInterval,
        'probeInterval': probeInterval,
        'port': _port,
        'ports': _selectedPorts.toList(),
        'mode': _mode,
        'customCidrs': _customCidrs,
        'selectedCidrs': _selectedCidrs.toList(),
      });
    }
    // The native scanner needs the VPN stopped; it waits for the tunnel to close.
    if (state.isConnected || state.isBusy) await state.disconnect();
    if (!mounted) return;
    // On Windows/Linux desktop, run the pure-Dart multi-metric Cloudflare Clean-IP scanner
    // directly on sampled CIDR endpoints (TCP + real TLS /cdn-cgi/trace + speed audit).
    if (!ScannerChannel.isSupported && _protocol == ScanProtocol.vless) {
      await _startDesktopVlessScan(
        cidrs: cidrs,
        probeCount: probeCount,
        output: output,
        ports: _selectedPorts.isNotEmpty ? _selectedPorts.toList() : [_port],
      );
      return;
    }
    final worker = state.worker;
    if (_protocol == ScanProtocol.vless && worker == null) {
      setState(
        () => _error = 'Set up a VLESS deployment before scanning VLESS IPs.',
      );
      return;
    }

    final masque = state.profile.masque;
    final modeData = _protocol == ScanProtocol.warp
        ? {
            'noises': state.profile.udpNoises
                .map((item) => item.toJson())
                .toList(),
            'noiseReset': state.profile.udpNoiseReset.toJson(),
          }
        : _protocol.isMasque
        ? _protocol == ScanProtocol.masqueH3
              ? {
                  'noises': masque.udpNoises
                      .map((item) => item.toJson())
                      .toList(),
                  'noiseReset': masque.udpNoiseReset.toJson(),
                }
              : {
                  'fragments': masque.fragments
                      .map((item) => item.toJson())
                      .toList(),
                }
        : {
            'fragments': state.profile.fragments.isNotEmpty
                ? state.profile.fragments.map((item) => item.toJson()).toList()
                : [
                    {
                      'packets': 'tlsHello',
                      'lengths': [
                        {'min': 10, 'max': 20},
                      ],
                      'delays': [
                        {'min': 10, 'max': 20},
                      ],
                    },
                  ],
          };
    final port = _port;
    final builder = state.builder;
    late final String sni;
    late final Map<String, dynamic> outbound;
    try {
      sni = _protocol == ScanProtocol.warp
          ? 'engage.cloudflareclient.com'
          : builder.scannerDomain(masque: _protocol.isMasque);
      outbound = builder.scannerOutbound(
        protocol: _protocol.wireName,
        mode: _mode,
        domain: sni,
        port: port,
      );
    } catch (error) {
      setState(() => _error = error.toString());
      return;
    }
    final options = <String, dynamic>{
      'protocol': _protocol.wireName,
      'mode': _mode,
      'sni': sni,
      'port': _selectedPorts.isNotEmpty ? _selectedPorts.first : port,
      'ports': _selectedPorts.isNotEmpty ? _selectedPorts.toList() : [port],
      'cidrs': cidrs,
      'enableIpv6': state.profile.general.enableIpv6,
      'probeCount': probeCount,
      'outputCount': output,
      'attemptCount': _attemptCount,
      'attemptInterval': attemptInterval,
      'probeInterval': probeInterval,
      'maxLossPct': 35.0,
      'outbound': outbound,
      'probeUrl': XrayConfigBuilder.probeUrl,
      ...modeData,
    };

    _liveScanner.cancel();
    await _events?.cancel();
    if (!mounted) return;
    setState(() {
      _error = null;
      _results = const [];
      _selectedResults.clear();
      _audits.clear();
      _auditing = false;
      _auditDone = 0;
      _auditTotal = 0;
      _completed = 0;
      _total = 0;
      _resultPort = port;
      _phase = 'Starting…';
      _running = true;
      _paused = false;
    });
    _events = ScannerChannel.events.listen(
      _onEvent,
      onError: (Object error) {
        if (mounted) {
          setState(() {
            _error = error.toString();
            _running = false;
          });
        }
      },
    );
    try {
      await ScannerChannel.start(options);
    } catch (error) {
      await _events?.cancel();
      _events = null;
      if (mounted) {
        setState(() {
          _error = error.toString();
          _running = false;
        });
      }
    }
  }

  void _onEvent(ScannerEvent event) {
    if (!mounted) return;
    setState(() {
      switch (event.type) {
        case 'progress':
          _phase = 'Scanning';
          _completed = event.completed ?? _completed;
          _total = event.total ?? _total;
        case 'done':
        case 'stopped':
          _phase = event.type == 'done' ? 'Finished' : 'Stopped';
          _running = false;
          _paused = false;
          _results = event.results;
          _selectedResults = {for (final result in event.results) result.ip};
          if (event.results.isNotEmpty &&
              !Platform.environment.containsKey('FLUTTER_TEST')) {
            unawaited(_auditScannedResults(event.results));
          }
        case 'error':
          _phase = 'Failed';
          _running = false;
          _paused = false;
          _error = event.message ?? 'Scanner failed.';
          _results = event.results;
          _selectedResults = {for (final result in event.results) result.ip};
      }
    });
  }

  void _applyPreset({
    required int probes,
    required int attempts,
    required int outputs,
    required String mode,
  }) {
    if (_running) return;
    setState(() {
      _probeCount.text = '$probes';
      _attemptCount = attempts;
      _outputCount.text = '$outputs';
      _mode = mode;
    });
  }

  /// Runs real jitter, packet-loss, stability, clean TLS (/cdn-cgi/trace),
  /// download & upload throughput audit on the top scanned endpoints and
  /// re-ranks them by composite 0-100 quality score.
  Future<void> _auditScannedResults(List<ScanResult> candidates) async {
    if (_auditing || candidates.isEmpty) return;
    final targets = candidates.take(8).toList();
    final port = _resultPort ?? _port;
    setState(() {
      _auditing = true;
      _auditDone = 0;
      _auditTotal = targets.length;
    });
    try {
      for (final c in targets) {
        if (!mounted) return;
        final audit = await _liveScanner.auditEndpoint(
          c.ip,
          c.port ?? port,
          samples: 4,
          runSpeed: true,
        );
        if (!mounted) return;
        setState(() {
          _auditDone++;
          if (audit != null) {
            _audits[c.ip] = audit;
          }
          // Re-rank by composite quality score (falling back to native real delay).
          final sorted = List<ScanResult>.of(_results);
          sorted.sort((a, b) {
            final aa = _audits[a.ip];
            final ba = _audits[b.ip];
            if (aa != null && ba != null) {
              final byScore = ba.score.compareTo(aa.score);
              if (byScore != 0) return byScore;
            } else if (aa != null) {
              return -1;
            } else if (ba != null) {
              return 1;
            }
            return a.httpMillis.compareTo(b.httpMillis);
          });
          _results = sorted;
        });
      }
    } finally {
      if (mounted) setState(() => _auditing = false);
    }
  }

  Future<void> _togglePause() async {
    try {
      if (_paused) {
        await ScannerChannel.resume();
      } else {
        await ScannerChannel.pause();
      }
      if (mounted) setState(() => _paused = !_paused);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  Future<void> _stop() async {
    if (!ScannerChannel.isSupported) {
      _liveScanner.cancel();
      if (mounted) {
        setState(() {
          _running = false;
          _paused = false;
          _phase = 'Stopped';
        });
      }
      return;
    }
    try {
      await ScannerChannel.stop();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  List<String> _sampleIpv4FromCidrs(List<String> cidrs, int count) {
    final rng = math.Random();
    final v4 = <({int base, int hostCount})>[];
    for (final raw in cidrs) {
      final parts = raw.trim().split('/');
      if (parts.length != 2) continue;
      final octets = parts[0].split('.');
      if (octets.length != 4) continue;
      final prefix = int.tryParse(parts[1]);
      if (prefix == null || prefix < 8 || prefix > 32) continue;
      final a = int.tryParse(octets[0]);
      final b = int.tryParse(octets[1]);
      final c = int.tryParse(octets[2]);
      final d = int.tryParse(octets[3]);
      if (a == null || b == null || c == null || d == null) continue;
      final ipInt = ((a & 0xff) << 24) | ((b & 0xff) << 16) | ((c & 0xff) << 8) | (d & 0xff);
      final hostBits = 32 - prefix;
      final mask = hostBits == 32 ? 0 : (0xffffffff << hostBits) & 0xffffffff;
      final hostCount = 1 << (hostBits > 20 ? 20 : hostBits);
      v4.add((base: ipInt & mask, hostCount: hostCount));
    }
    if (v4.isEmpty) return const [];
    final picked = <String>{};
    final limit = count.clamp(1, 2000);
    var guard = limit * 6;
    while (picked.length < limit && guard-- > 0) {
      final range = v4[rng.nextInt(v4.length)];
      final offset = range.hostCount <= 2 ? 0 : 1 + rng.nextInt(range.hostCount - 2);
      final addr = range.base + offset;
      picked.add(
        '${(addr >> 24) & 0xff}.${(addr >> 16) & 0xff}.${(addr >> 8) & 0xff}.${addr & 0xff}',
      );
    }
    return picked.toList();
  }

  Future<void> _startDesktopVlessScan({
    required List<String> cidrs,
    required int probeCount,
    required int output,
    required List<int> ports,
  }) async {
    final ips = _sampleIpv4FromCidrs(cidrs, probeCount);
    if (ips.isEmpty) {
      setState(() => _error = 'No IPv4 CIDRs available for desktop scan.');
      return;
    }
    setState(() {
      _error = null;
      _results = const [];
      _selectedResults.clear();
      _audits.clear();
      _auditing = false;
      _completed = 0;
      _total = ips.length * ports.length;
      _resultPort = ports.first;
      _phase = 'Scanning';
      _running = true;
      _paused = false;
    });
    final entries = [
      for (final ip in ips) MiliIpEntry(ip: ip, country: 'CF'),
    ];
    List<MiliScanResult> latest = const [];
    try {
      await for (final progress in _liveScanner.scan(
        entries: entries,
        ports: ports,
        maxResults: output,
        samples: _attemptCount.clamp(1, 5),
      )) {
        if (!mounted) return;
        latest = progress.results;
        setState(() {
          _completed = progress.tested;
          _total = progress.total;
          _results = latest
              .take(output)
              .map(
                (r) => ScanResult(
                  ip: r.ip,
                  port: r.port,
                  httpMillis: r.pingMs.toDouble(),
                  lossPct: r.packetLossPct,
                ),
              )
              .toList();
          _selectedResults = {for (final r in _results) r.ip};
        });
      }
      if (!mounted) return;
      final wasStopped = _phase == 'Stopped' || !_running;
      setState(() {
        _running = false;
        if (!wasStopped) _phase = 'Finished';
      });
      if (!wasStopped &&
          _results.isNotEmpty &&
          !Platform.environment.containsKey('FLUTTER_TEST')) {
        unawaited(_auditScannedResults(_results));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _phase = 'Failed';
        _error = e.toString();
      });
    }
  }

  void _install(AppState state) {
    final picked = _results
        .where((result) => _selectedResults.contains(result.ip))
        .toList();
    if (picked.isEmpty) {
      setState(() => _error = 'Select at least one result to add.');
      return;
    }
    final byPort = <int, List<String>>{};
    final fallbackPort = _resultPort ?? _port;
    for (final result in picked) {
      final p = result.port ?? fallbackPort;
      byPort.putIfAbsent(p, () => <String>[]).add(result.ip);
    }
    var added = 0;
    final proto = _protocol.isMasque ? 'masque' : _protocol.wireName;
    for (final entry in byPort.entries) {
      added += state.installScannedIPs(
        entry.value,
        protocol: proto,
        port: entry.key,
      );
    }
    final skipped = picked.length - added;
    ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
      SnackBar(
        content: Text(
          added == 0
              ? 'These IPs are already installed'
              : 'Added $added IP${added == 1 ? '' : 's'}${skipped > 0 ? ' ($skipped already there)' : ''}',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final resultList = _results;
    final supported = ScannerChannel.isSupported || _protocol == ScanProtocol.vless;
    return Scaffold(
      appBar: ExpressiveSubpageHeader(
        title: MiliLocale.t(
          'اسکن عمیق ${_protocol.label}',
          '${_protocol.label} deep scan',
        ),
        subtitle: MiliLocale.t(
          'تونل واقعی و اندازه‌گیری تأخیر هر آی‌پی',
          'Real tunnel latency for every candidate IP',
        ),
      ),
      body: ExpressivePageBackdrop(
        child: ListView(
        padding: const EdgeInsets.only(bottom: 24, top: 6),
        children: [
          BentoSurface(
            highlight: true,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                BentoIcon(
                  _protocol == ScanProtocol.warp
                      ? Symbols.shield_rounded
                      : _protocol.isMasque
                      ? Symbols.swap_horiz_rounded
                      : Symbols.bolt_rounded,
                  filled: true,
                  box: 46,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _protocol.label,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        MiliLocale.t(
                          'تأخیر واقعی را از طریق تونل ${_protocol.isMasque ? "MASQUE" : _protocol == ScanProtocol.warp ? "WARP" : "VLESS"} اندازه‌گیری می‌کند. شروع اسکن، VPN فعلی را قطع می‌کند.',
                          'Measures real latency through a ${_protocol.isMasque ? "MASQUE" : _protocol == ScanProtocol.warp ? "WARP" : "VLESS"} tunnel. Starting a scan disconnects the current VPN.',
                        ),
                        style: TextStyle(
                          fontSize: 10.5,
                          height: 1.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (!supported)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Text(
                MiliLocale.t(
                  'اسکن در این دستگاه پشتیبانی نمی‌شود.',
                  'Scanning is currently available on Android.',
                ),
                style: TextStyle(color: scheme.error, fontSize: 11.5),
              ),
            ),
          BentoSectionLabel(
            MiliLocale.t('تنظیمات اسکن', 'Scan settings'),
            icon: Symbols.tune_rounded,
          ),
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            shape: roundedShape(
              kHeroRadius,
              side: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.75),
                width: 0.75,
              ),
            ),
            elevation: 0,
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  _DropdownSetting<String>(
                    label: MiliLocale.t('حالت اسکن', 'Mode'),
                    values: [
                      'normal',
                      _protocol == ScanProtocol.masqueH3 ||
                              _protocol == ScanProtocol.warp
                          ? 'noise'
                          : 'fragment',
                    ],
                    value: _mode,
                    itemLabel: (value) => switch (value) {
                      'normal' => 'Normal',
                      'fragment' => 'Fragment',
                      'noise' => 'Obfuscated',
                      _ => value,
                    },
                    enabled: !_running,
                    onChanged: (value) => setState(() => _mode = value),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        MiliLocale.t(
                          'پورت‌های اسکن همزمان (${_selectedPorts.length} انتخاب شده)',
                          'Simultaneous scan ports (${_selectedPorts.length} selected)',
                        ),
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final p in switch (_protocol) {
                            ScanProtocol.masqueH2 => ScannerAssets.masqueH2Ports,
                            ScanProtocol.masqueH3 => ScannerAssets.masqueH3Ports,
                            ScanProtocol.warp => ScannerAssets.warpPorts.take(12).toList(),
                            ScanProtocol.vless => XrayConfigBuilder.httpsPorts,
                          })
                            FilterChip(
                              label: Text('$p', style: const TextStyle(fontSize: 11)),
                              selected: _selectedPorts.contains(p),
                              visualDensity: VisualDensity.compact,
                              onSelected: _running
                                  ? null
                                  : (sel) => setState(() {
                                      if (sel) {
                                        _selectedPorts.add(p);
                                        _port = p;
                                      } else if (_selectedPorts.length > 1) {
                                        _selectedPorts.remove(p);
                                        _port = _selectedPorts.first;
                                      }
                                    }),
                            ),
                        ],
                      ),
                    ],
                  ),
                  _NumberInput(
                    controller: _probeCount,
                    label: MiliLocale.t('تعداد پروب', 'Probes count'),
                    enabled: !_running,
                  ),
                  _NumberInput(
                    controller: _probeInterval,
                    label: MiliLocale.t('فاصله پروب (ms)', 'Probes interval (ms)'),
                    enabled: !_running,
                  ),
                  _DropdownSetting<int>(
                    label: MiliLocale.t('تعداد تلاش', 'Attempts count'),
                    value: _attemptCount,
                    values: const [1, 2, 3, 4, 5],
                    enabled: !_running,
                    onChanged: (value) => setState(() => _attemptCount = value),
                  ),
                  _NumberInput(
                    controller: _attemptInterval,
                    label: MiliLocale.t('فاصله تلاش (ms)', 'Attempts interval (ms)'),
                    enabled: !_running,
                  ),
                  _NumberInput(
                    controller: _outputCount,
                    label: MiliLocale.t('تعداد خروجی', 'Outputs count'),
                    enabled: !_running,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(MiliLocale.t('رنج‌های CIDR دلخواه', 'Custom CIDRs')),
                    value: _customCidrs,
                    onChanged: _running
                        ? null
                        : (value) => setState(() => _customCidrs = value),
                  ),
                  if (_customCidrs)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      enabled: !_loadingCidrs && !_running,
                      title: Text(MiliLocale.t('انتخاب رنج‌های CIDR', 'Select CIDRs')),
                      trailing: const Icon(Symbols.chevron_right_rounded),
                      subtitle: Text(
                        '${_selectedCidrs.length} of ${_cidrs.length} CIDRs selected',
                      ),
                      onTap: _loadingCidrs || _running ? null : _selectCidrs,
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 0),
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              children: [
                FilledButton.icon(
                  icon: _loadingCidrs
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Symbols.network_check_rounded),
                  label: Text(_loadingCidrs ? MiliLocale.t('بارگذاری CIDRها…', 'Loading CIDRs…') : MiliLocale.t('شروع اسکن', 'Start scan')),
                  onPressed: _running || _loadingCidrs || !supported
                      ? null
                      : () => _start(state),
                ),
                if (_running)
                  OutlinedButton.icon(
                    icon: Icon(
                      _paused
                          ? Symbols.play_arrow_rounded
                          : Symbols.pause_rounded,
                    ),
                    label: Text(_paused ? MiliLocale.t('ادامه', 'Resume') : MiliLocale.t('توقف موقت', 'Pause')),
                    onPressed: _togglePause,
                  ),
                if (_running)
                  OutlinedButton.icon(
                    icon: const Icon(Symbols.stop_rounded),
                    label: Text(MiliLocale.t('توقف', 'Stop')),
                    onPressed: _stop,
                  ),
              ],
            ),
          ),
          if (_phase != null)
            ListTile(
              title: Text(_phase!),
              subtitle: _total > 0
                  ? Text(MiliLocale.t('$_completed / $_total کاندید', '$_completed / $_total candidates'))
                  : null,
              trailing: _running
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : null,
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
              child: Text(
                _error!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.error,
                ),
              ),
            ),
          if (!_running &&
              (_phase == 'Finished' || _phase == 'Stopped') &&
              resultList.isEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(24, 12, 24, 0),
              child: Text(MiliLocale.t('هیچ آی‌پی‌ای همه تست‌ها را پاس نکرد.', 'No candidates passed all attempts.')),
            ),
          if (_protocol.isMasque && !_running)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.center,
                children: [
                  ActionChip(
                    avatar: const Icon(Symbols.bolt_rounded, size: 15),
                    label: Text(MiliLocale.t('پریست سریع', 'Fast')),
                    onPressed: () => _applyPreset(
                      probes: 80,
                      attempts: 3,
                      outputs: 8,
                      mode: 'normal',
                    ),
                  ),
                  ActionChip(
                    avatar: const Icon(Symbols.verified_rounded, size: 15),
                    label: Text(
                      MiliLocale.t('متعادل (پایداری + جیتر)', 'Balanced (Stability)'),
                    ),
                    onPressed: () => _applyPreset(
                      probes: 160,
                      attempts: 4,
                      outputs: 12,
                      mode: 'normal',
                    ),
                  ),
                  ActionChip(
                    avatar: const Icon(Symbols.radar_rounded, size: 15),
                    label: Text(MiliLocale.t('اسکن عمقی', 'Deep')),
                    onPressed: () => _applyPreset(
                      probes: 300,
                      attempts: 5,
                      outputs: 15,
                      mode: 'normal',
                    ),
                  ),
                ],
              ),
            ),
          if (resultList.isNotEmpty) ...[
            SectionHeader(
              _auditing
                  ? MiliLocale.t(
                      '${resultList.length} نتیجه · در حال تست سرعت دانلود/آپلود و پایداری ($_auditDone/$_auditTotal)…',
                      '${resultList.length} results · auditing speed & stability ($_auditDone/$_auditTotal)…',
                    )
                  : MiliLocale.t(
                      '${resultList.length} نتیجه (رتبه‌بندی بر اساس امتیاز کیفیت)',
                      '${resultList.length} results (ranked by quality score)',
                    ),
            ),
            if (!_auditing)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    onPressed: () => _auditScannedResults(resultList),
                    icon: const Icon(Symbols.speed_rounded, size: 17),
                    label: Text(
                      MiliLocale.t(
                        'تست مجدد سرعت دانلود/آپلود، جیتر و پکت لاست',
                        'Re-run DL/UL speed, jitter & loss audit',
                      ),
                    ),
                  ),
                ),
              ),
            SettingsCard(
              children: [
                for (final result in resultList)
                  Builder(
                    builder: (context) {
                      final audit = _audits[result.ip];
                      final grade = audit?.grade;
                      final scoreColor = grade == 'S' || grade == 'A'
                          ? scheme.primary
                          : grade == 'B'
                          ? scheme.tertiary
                          : scheme.error;
                      final subtitleParts = <String>[
                        'Real delay ${result.httpMillis.toStringAsFixed(2)} ms',
                        if (audit != null) ...[
                          'J ${audit.jitterMs}ms',
                          'Loss ${audit.packetLossPct.round()}%',
                          'Stab ${(audit.stability * 100).round()}%',
                          if (audit.mbps != null)
                            '↓${audit.mbps!.toStringAsFixed(1)}M',
                          if (audit.uploadMbps != null)
                            '↑${audit.uploadMbps!.toStringAsFixed(1)}M',
                        ],
                      ];
                      return CheckboxListTile(
                        value: _selectedResults.contains(result.ip),
                        onChanged: (value) => setState(
                          () => value == true
                              ? _selectedResults.add(result.ip)
                              : _selectedResults.remove(result.ip),
                        ),
                        title: Row(
                          children: [
                            Flexible(
                              child: Text(
                                result.ip,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (audit != null) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: scoreColor.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '${audit.grade} · ${audit.score.round()}',
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                    color: scoreColor,
                                  ),
                                ),
                              ),
                              if (audit.tlsVerified) ...[
                                const SizedBox(width: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.primary.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    audit.colo != null && audit.colo!.isNotEmpty
                                        ? 'TLS · ${audit.colo}'
                                        : 'TLS',
                                    style: TextStyle(
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.w800,
                                      color: scheme.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ],
                        ),
                        subtitle: Text(
                          subtitleParts.join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      );
                    },
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 16, 12, 0),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    icon: const Icon(Symbols.add_circle_rounded),
                    label: Text(
                      _protocol == ScanProtocol.warp
                          ? 'Add to endpoints'
                          : _protocol.isMasque
                          ? 'Add to endpoints'
                          : 'Add to clean IPs',
                    ),
                    onPressed: () => _install(state),
                  ),
                  if (_protocol.isMasque || _protocol == ScanProtocol.warp)
                    OutlinedButton.icon(
                      icon: const Icon(Symbols.auto_awesome_rounded),
                      label: Text(
                        MiliLocale.t('اعمال به Aether Peer', 'Set as Aether Peer'),
                      ),
                    onPressed: () async {
                      final picked = _results
                          .where((r) => _selectedResults.contains(r.ip))
                          .firstOrNull ?? _results.firstOrNull;
                      if (picked == null) return;
                      final p = picked.port ?? _resultPort ?? _port;
                      final peer = picked.ip.contains(':') && !picked.ip.startsWith('[')
                          ? '[${picked.ip}]:$p'
                          : '${picked.ip}:$p';
                      await state.updateDevice('aether.peer', peer);
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(
                        SnackBar(
                          content: Text(
                            MiliLocale.t(
                              'آدرس $peer به عنوان Aether Peer ثبت شد',
                              'Set $peer as Aether Peer',
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
          if (!_loadingCidrs && _cidrs.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No CIDR asset is available. Rebuild the app after fetching scanner CIDRs.',
              ),
            ),
        ],
      ),
      ),
    );
  }
}

class _NumberInput extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool enabled;

  const _NumberInput({
    required this.controller,
    required this.label,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    enabled: enabled,
    keyboardType: TextInputType.number,
    decoration: InputDecoration(labelText: label),
  );
}

class _DropdownSetting<T> extends StatelessWidget {
  final String label;
  final T value;
  final List<T> values;
  final bool enabled;
  final ValueChanged<T> onChanged;
  final String Function(T)? itemLabel;

  const _DropdownSetting({
    required this.label,
    required this.value,
    required this.values,
    required this.enabled,
    required this.onChanged,
    this.itemLabel,
  });

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<T>(
    initialValue: value,
    decoration: InputDecoration(labelText: label, enabled: enabled),
    items: [
      for (final item in values)
        DropdownMenuItem(
          value: item,
          child: Text(itemLabel?.call(item) ?? '$item'),
        ),
    ],
    onChanged: enabled
        ? (value) {
            if (value != null) onChanged(value);
          }
        : null,
  );
}
