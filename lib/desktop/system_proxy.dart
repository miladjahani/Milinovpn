import 'dart:ffi';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

/// Points the desktop's own traffic settings at the local tunnel and puts them back on
/// disconnect. Windows uses the WinINET proxy (HKCU), Linux the GNOME/GTK proxy settings; both
/// are restored to what the user had before.
class SystemProxy {
  static const _kLinuxMode = 'desktop.proxy.previousMode';
  static const _kWindowsProxy = 'desktop.proxy.previousServer';
  static const _kWindowsEnabled = 'desktop.proxy.previousEnabled';

  /// Clears a proxy this app left behind when the last session crashed. Only the
  /// app's own loopback entries are touched, and only when the marker exists.
  static Future<void> recover() async {
    if (Platform.isWindows) {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (!prefs.containsKey(_kWindowsEnabled)) return;
        final current = await _winSettings();
        if (current.enable && current.server.contains('127.0.0.1:')) {
          await disable();
        } else {
          // Nothing of ours is active: drop the stale marker.
          await prefs.remove(_kWindowsEnabled);
          await prefs.remove(_kWindowsProxy);
        }
      } catch (_) {
        // No registry access: the next enable/disable still restores what it saved.
      }
      return;
    }
    if (Platform.isLinux) {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (!prefs.containsKey(_kLinuxMode)) return;
        final mode = _unquote(
          await _gsettings(['get', 'org.gnome.system.proxy', 'mode']),
        );
        final host = _unquote(
          await _gsettings(['get', 'org.gnome.system.proxy.http', 'host']),
        );
        if (mode == 'manual' && host == '127.0.0.1') {
          await disable();
        } else {
          await prefs.remove(_kLinuxMode);
        }
      } catch (_) {
        // gsettings unavailable in headless/non-GNOME session.
      }
    }
  }

  /// Tells WinINET (and so Edge, Chrome, the shell) that the proxy settings
  /// changed, so they apply at once instead of on the next poll.
  static void _notifyWinInet() {
    if (!Platform.isWindows) return;
    const internetOptionRefresh = 37;
    const internetOptionSettingsChanged = 39;
    try {
      final wininet = DynamicLibrary.open('wininet.dll');
      final setOption = wininet.lookupFunction<
        Int32 Function(IntPtr, Uint32, Pointer<Void>, Uint32),
        int Function(int, int, Pointer<Void>, int)
      >('InternetSetOptionW');
      setOption(0, internetOptionSettingsChanged, nullptr, 0);
      setOption(0, internetOptionRefresh, nullptr, 0);
    } catch (_) {
      // FFI unavailable: the registry change still applies on the next poll.
    }
  }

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
        await _regSet('ProxyEnable', 'REG_DWORD', wasEnabled ? '1' : '0');
        if (server.isNotEmpty) {
          await _regSet('ProxyServer', 'REG_SZ', server);
        } else {
          await _regDelete('ProxyServer');
        }
        await prefs.remove(_kWindowsEnabled);
        await prefs.remove(_kWindowsProxy);
        _notifyWinInet();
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
      // Remember the user's own settings once, so disconnecting restores them. A fresh
      // profile has neither value, and `reg query /v` fails on a missing one — which used to
      // abort the whole switch and leave the tunnel running behind an unchanged proxy — so
      // read the key as a whole instead.
      if (!prefs.containsKey(_kWindowsEnabled)) {
        final current = await _winSettings();
        await prefs.setBool(_kWindowsEnabled, current.enable);
        await prefs.setString(_kWindowsProxy, current.server);
      }
      await _regSet(
        'ProxyServer',
        'REG_SZ',
        'http=127.0.0.1:$port;https=127.0.0.1:$port;socks=127.0.0.1:$port',
      );
      await _regSet('ProxyEnable', 'REG_DWORD', '1');
      _notifyWinInet();
      return 'System proxy on 127.0.0.1:$port';
    } catch (e) {
      return 'Tunnel is on 127.0.0.1:$port. Windows proxy was not changed: $e';
    }
  }

  /// The current WinINET proxy values; values that are not set read as off and empty.
  static Future<({bool enable, String server})> _winSettings() async {
    final out = await _reg(['query', _winKey]);
    var enable = false;
    var server = '';
    for (final line in out.split('\n')) {
      final parts = line.trim().split(RegExp(r'\s{2,}'));
      if (parts.length < 3) continue;
      final value = parts.last.trim();
      switch (parts.first.trim()) {
        case 'ProxyEnable':
          enable = value.endsWith('1');
        case 'ProxyServer':
          server = value;
      }
    }
    return (enable: enable, server: server);
  }

  static Future<void> _regSet(String name, String type, String value) =>
      _reg(['add', _winKey, '/v', name, '/t', type, '/d', value, '/f']);

  /// Removing a value that is not there is not an error worth reporting.
  static Future<void> _regDelete(String name) async {
    try {
      await _reg(['delete', _winKey, '/v', name, '/f']);
    } catch (_) {
      // Already absent.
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
    final result = await Process.run('reg', args);
    if (result.exitCode != 0) {
      throw StateError('${result.stderr}'.trim());
    }
    return '${result.stdout}';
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
