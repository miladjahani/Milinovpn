import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// The desktop tunnel: the same Xray config the Android app builds, run by a bundled
/// Xray-core process instead of the Android VPN service. The config's Android TUN inbound is
/// dropped; its mixed inbound (SOCKS5 + HTTP on [proxyPort]) carries the system's traffic.
class DesktopTunnel {
  /// Xray's mixed inbound, shared with the Android build (see XrayConfigBuilder).
  static const proxyPort = 10808;

  /// Set by tests (and by `--dart-define=CORE_PATH=...`) to run a core from elsewhere.
  static String? corePathOverride;

  Process? _process;
  File? _configFile;
  final List<String> _log = <String>[];
  DateTime? startedAt;

  bool get isRunning => _process != null;

  /// The lines the core printed since the session started.
  List<String> get log => List.unmodifiable(_log);

  /// Starts the core with [config], waits until the proxy answers, and returns its log.
  Future<void> start(Map<String, dynamic> config) async {
    await stop();
    final core = findCore();
    if (core == null) {
      throw const DesktopTunnelException(
        'Xray core not found. Reinstall the app (the release bundles xray next to it).',
      );
    }
    final dir = Directory(_runtimeDir())..createSync(recursive: true);
    _configFile = File('${dir.path}${Platform.pathSeparator}config.json');
    await _configFile!.writeAsString(
      const JsonEncoder.withIndent('  ').convert(tunnelConfig(config)),
    );
    _log.clear();
    _add('Starting ${core.split(Platform.pathSeparator).last} …');

    final process = await Process.start(
      core,
      ['-c', _configFile!.path],
      workingDirectory: dir.path,
    );
    _process = process;
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_add);
    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_add);
    unawaited(
      process.exitCode.then((code) {
        if (identical(_process, process)) {
          _process = null;
          startedAt = null;
        }
        _add('Core exited ($code).');
      }),
    );

    await _waitForProxy();
    startedAt = DateTime.now();
  }

  /// Stops the core if it runs; safe to call twice.
  Future<void> stop() async {
    final process = _process;
    _process = null;
    startedAt = null;
    if (process == null) return;
    process.kill();
    try {
      await process.exitCode.timeout(const Duration(seconds: 5));
    } catch (_) {
      process.kill(ProcessSignal.sigkill);
    }
  }

  /// The config the desktop core runs: everything the Android build made, without the TUN
  /// inbound that only the Android VPN service can use.
  static Map<String, dynamic> tunnelConfig(Map<String, dynamic> config) {
    final out =
        jsonDecode(jsonEncode(config)) as Map<String, dynamic>;
    final inbounds = (out['inbounds'] as List?) ?? const [];
    inbounds.removeWhere(
      (inbound) => inbound is Map && inbound['protocol'] == 'tun',
    );
    out['inbounds'] = inbounds;
    return out;
  }

  /// The bundled core: next to the executable in release builds, in the app data folder after
  /// an in-app download, or on PATH for development.
  static String? findCore() {
    final name = Platform.isWindows ? 'xray.exe' : 'xray';
    final override = corePathOverride;
    if (override != null && File(override).existsSync()) return override;
    final candidates = <String>[
      '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}$name',
      '${Directory.current.path}${Platform.pathSeparator}$name',
      '${Directory.current.path}${Platform.pathSeparator}assets'
          '${Platform.pathSeparator}bin${Platform.pathSeparator}$name',
      '${_dataRoot()}${Platform.pathSeparator}$name',
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) return path;
    }
    // Last resort: an xray the user already has installed.
    try {
      final lookup = Process.runSync(
        Platform.isWindows ? 'where' : 'which',
        [name],
        runInShell: true,
      );
      final found = '${lookup.stdout}'.trim().split('\n').first.trim();
      if (lookup.exitCode == 0 && found.isNotEmpty && File(found).existsSync()) {
        return found;
      }
    } catch (_) {
      // No shell lookup available; the message below says what to do.
    }
    return null;
  }

  /// Waits until the proxy port accepts connections; the core also exits on a bad config.
  Future<void> _waitForProxy() async {
    final deadline = DateTime.now().add(const Duration(seconds: 12));
    while (DateTime.now().isBefore(deadline)) {
      if (_process == null) {
        throw DesktopTunnelException(
          'The Xray core stopped while starting:\n${_tail()}',
        );
      }
      try {
        final socket = await Socket.connect(
          '127.0.0.1',
          proxyPort,
          timeout: const Duration(milliseconds: 350),
        );
        socket.destroy();
        return;
      } on SocketException {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    }
    await stop();
    throw DesktopTunnelException(
      'The Xray core did not open 127.0.0.1:$proxyPort in time:\n${_tail()}',
    );
  }

  String _tail([int lines = 6]) {
    if (_log.isEmpty) return '(no output)';
    final from = _log.length > lines ? _log.length - lines : 0;
    return _log.sublist(from).join('\n');
  }

  void _add(String line) {
    if (line.trim().isEmpty) return;
    _log.add(line);
    if (_log.length > 400) _log.removeRange(0, _log.length - 400);
  }

  static String _runtimeDir() =>
      '${_dataRoot()}${Platform.pathSeparator}runtime';

  /// Where the desktop build keeps its own files: the XDG config dir on Linux, APPDATA on
  /// Windows.
  static String _dataRoot() {
    final env = Platform.environment;
    if (Platform.isWindows) {
      final appData = env['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        return '$appData${Platform.pathSeparator}MiliConfig';
      }
      return '${env['USERPROFILE'] ?? '.'}${Platform.pathSeparator}MiliConfig';
    }
    final xdg = env['XDG_CONFIG_HOME'];
    if (xdg != null && xdg.isNotEmpty) {
      return '$xdg${Platform.pathSeparator}miliconfig';
    }
    return '${env['HOME'] ?? '.'}${Platform.pathSeparator}.config'
        '${Platform.pathSeparator}miliconfig';
  }
}

class DesktopTunnelException implements Exception {
  final String message;
  const DesktopTunnelException(this.message);

  @override
  String toString() => message;
}
