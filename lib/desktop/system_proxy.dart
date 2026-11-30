import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// Points the desktop's own traffic settings at the local tunnel and puts them back on
/// disconnect. Windows uses the WinINET proxy (HKCU), Linux the GNOME/GTK proxy settings; both
/// are restored to what the user had before.
class SystemProxy {
  static const _kLinuxMode = 'desktop.proxy.previousMode';
  static const _kWindowsProxy = 'desktop.proxy.previousServer';
  static const _kWindowsEnabled = 'desktop.proxy.previousEnabled';

  /// Routes traffic through the tunnel; returns a short note for the UI (or why it could not).
  static Future<String> enable(int port) async {
    if (Platform.isWindows) return _enableWindows(port);
    if (Platform.isMacOS) return 'The tunnel is on 127.0.0.1:$port (set it in Network settings).';
    return _enableLinux(port);
  }

  /// Puts the previous settings back; safe to call when nothing was changed.
  static Future<void> disable() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (Platform.isWindows) {
        if (!prefs.containsKey(_kWindowsEnabled)) return;
        final wasEnabled = prefs.getBool(_kWindowsEnabled) ?? false;
        final server = prefs.getString(_kWindowsProxy) ?? '';
        await _reg([
          'add',
          _winKey,
          '/v',
          'ProxyEnable',
          '/t',
          'REG_DWORD',
          '/d',
          wasEnabled ? '1' : '0',
          '/f',
        ]);
        if (server.isNotEmpty) {
          await _reg([
            'add',
            _winKey,
            '/v',
            'ProxyServer',
            '/t',
            'REG_SZ',
            '/d',
            server,
            '/f',
          ]);
        }
        await prefs.remove(_kWindowsEnabled);
        await prefs.remove(_kWindowsProxy);
        return;
      }
      final mode = prefs.getString(_kLinuxMode);
      if (mode == null) return;
      await _gsettings(['set', 'org.gnome.system.proxy', 'mode', mode]);
      await prefs.remove(_kLinuxMode);
    } catch (_) {
      // No settings backend (headless session, missing gsettings): nothing to restore.
    }
  }

  static const _winKey =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';

  static Future<String> _enableWindows(int port) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final current = await _reg(['query', _winKey, '/v', 'ProxyEnable']);
      final server = await _reg(['query', _winKey, '/v', 'ProxyServer']);
      // Remember the user's own settings once, so disconnecting restores them.
      if (!prefs.containsKey(_kWindowsEnabled)) {
        await prefs.setBool(
          _kWindowsEnabled,
          current.contains(RegExp(r'0x1\b')),
        );
        await prefs.setString(_kWindowsProxy, _regValue(server));
      }
      await _reg([
        'add',
        _winKey,
        '/v',
        'ProxyServer',
        '/t',
        'REG_SZ',
        '/d',
        'http=127.0.0.1:$port;https=127.0.0.1:$port;socks=127.0.0.1:$port',
        '/f',
      ]);
      await _reg([
        'add',
        _winKey,
        '/v',
        'ProxyEnable',
        '/t',
        'REG_DWORD',
        '/d',
        '1',
        '/f',
      ]);
      return 'System proxy on 127.0.0.1:$port';
    } catch (e) {
      return 'Tunnel is on 127.0.0.1:$port. Windows proxy was not changed: $e';
    }
  }

  static Future<String> _enableLinux(int port) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!prefs.containsKey(_kLinuxMode)) {
        final mode = await _gsettings([
          'get',
          'org.gnome.system.proxy',
          'mode',
        ]);
        await prefs.setString(
          _kLinuxMode,
          _unquote(mode).replaceAll("'", ''),
        );
      }
      await _gsettings(['set', 'org.gnome.system.proxy', 'mode', 'manual']);
      for (final scheme in ['http', 'https', 'socks']) {
        await _gsettings([
          'set',
          'org.gnome.system.proxy.$scheme',
          'host',
          '127.0.0.1',
        ]);
        await _gsettings([
          'set',
          'org.gnome.system.proxy.$scheme',
          'port',
          '$port',
        ]);
      }
      return 'System proxy on 127.0.0.1:$port';
    } catch (e) {
      return 'Tunnel is on 127.0.0.1:$port. Desktop proxy was not changed: $e';
    }
  }

  static Future<String> _gsettings(List<String> args) async {
    final result = await Process.run('gsettings', args);
    if (result.exitCode != 0) {
      throw StateError('${result.stderr}'.trim());
    }
    return '${result.stdout}'.trim();
  }

  static Future<String> _reg(List<String> args) async {
    final result = await Process.run('reg', args, runInShell: true);
    if (result.exitCode != 0) {
      throw StateError('${result.stderr}'.trim());
    }
    return '${result.stdout}';
  }

  /// The value column of `reg query`, e.g. "ProxyServer    REG_SZ    10.0.0.1:8080".
  static String _regValue(String query) {
    for (final line in query.split('\n')) {
      final trimmed = line.trim();
      if (!trimmed.startsWith('REG_')) continue;
      final parts = trimmed.split(RegExp(r'\s{2,}'));
      if (parts.length >= 2) return parts.last.trim();
    }
    return '';
  }

  static String _unquote(String value) {
    final trimmed = value.trim();
    if (trimmed.length >= 2 &&
        (trimmed.startsWith("'") || trimmed.startsWith('"'))) {
      return trimmed.substring(1, trimmed.length - 1);
    }
    return trimmed;
  }
}
