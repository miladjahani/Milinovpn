import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

/// Detects and manages Windows Portable Mode (`portable.mode` beside `MiliConfig.exe`).
///
/// When enabled, every preference, secret, and engine runtime file lives inside
/// `<exeDir>\data\` so deleting or moving the portable folder leaves zero trace
/// in `%APPDATA%`, `%LOCALAPPDATA%`, `%ProgramData%`, or Windows Credential Manager.
class PortableMode {
  PortableMode._();

  static String? _testDataDirOverride;

  /// Overrides portable mode directory for unit tests; pass `null` to restore.
  static void setTestOverride(String? dirPath) {
    _testDataDirOverride = dirPath;
  }

  /// True when running in portable mode (Windows build with `portable.mode`
  /// next to the executable, or when overridden in tests).
  static bool get isPortable {
    if (_testDataDirOverride != null) return true;
    if (!Platform.isWindows) return false;
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    return File('$exeDir${Platform.pathSeparator}portable.mode').existsSync();
  }

  /// The `<exeDir>\data` folder when portable mode is active; null otherwise.
  static Directory? get dataDir {
    if (!isPortable) return null;
    final path = _testDataDirOverride ??
        '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}data';
    final dir = Directory(path);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  /// Registers [PortableSharedPreferencesStore] before any `SharedPreferences.getInstance()`
  /// call so every preference reads and writes inside `<exeDir>\data\preferences.json`.
  static void installIfPortable() {
    final dir = dataDir;
    if (dir == null) return;
    final prefsFile = File(
      '${dir.path}${Platform.pathSeparator}preferences.json',
    );
    SharedPreferencesStorePlatform.instance =
        PortableSharedPreferencesStore(prefsFile);
  }
}

/// File-backed [SharedPreferencesStorePlatform] stored inside the portable folder.
class PortableSharedPreferencesStore extends SharedPreferencesStorePlatform {
  final File file;
  Map<String, Object>? _cache;

  PortableSharedPreferencesStore(this.file);

  Map<String, Object> _load() {
    if (_cache != null) return _cache!;
    final map = <String, Object>{};
    if (file.existsSync()) {
      try {
        final raw = jsonDecode(file.readAsStringSync());
        if (raw is Map) {
          for (final entry in raw.entries) {
            final k = '${entry.key}';
            final v = entry.value;
            if (v is List) {
              map[k] = v.map((e) => '$e').toList();
            } else if (v is Object) {
              map[k] = v;
            }
          }
        }
      } catch (_) {
        // Corrupt or unreadable file: start clean rather than crashing launch.
      }
    }
    _cache = map;
    return map;
  }

  void _save(Map<String, Object> data) {
    _cache = data;
    try {
      file.parent.createSync(recursive: true);
      final encoded = const JsonEncoder.withIndent('  ').convert(data);
      final tmp = File('${file.path}.tmp');
      tmp.writeAsStringSync(encoded, flush: true);
      if (file.existsSync()) {
        try {
          file.deleteSync();
        } catch (_) {}
      }
      tmp.renameSync(file.path);
    } catch (_) {
      try {
        file.writeAsStringSync(
          const JsonEncoder.withIndent('  ').convert(data),
          flush: true,
        );
      } catch (_) {}
    }
  }

  @override
  bool get isMock => false;

  @override
  Future<Map<String, Object>> getAll() async =>
      Map<String, Object>.from(_load());

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async {
    final data = _load();
    final prefix = parameters.filter.prefix;
    final allowList = parameters.filter.allowList;
    final out = <String, Object>{};
    for (final entry in data.entries) {
      if (prefix.isNotEmpty && !entry.key.startsWith(prefix)) continue;
      if (allowList != null && !allowList.contains(entry.key)) continue;
      out[entry.key] = entry.value;
    }
    return out;
  }

  @override
  Future<bool> remove(String key) async {
    final data = Map<String, Object>.from(_load());
    data.remove(key);
    _save(data);
    return true;
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    final data = Map<String, Object>.from(_load());
    data[key] = value is List ? value.map((e) => '$e').toList() : value;
    _save(data);
    return true;
  }

  @override
  Future<bool> clear() async {
    _save(<String, Object>{});
    return true;
  }

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async {
    final data = Map<String, Object>.from(_load());
    final prefix = parameters.filter.prefix;
    final allowList = parameters.filter.allowList;
    data.removeWhere((key, _) {
      if (prefix.isNotEmpty && !key.startsWith(prefix)) return false;
      if (allowList != null && !allowList.contains(key)) return false;
      return true;
    });
    _save(data);
    return true;
  }
}

/// Drop-in wrapper around [FlutterSecureStorage] that redirects secrets to
/// `<exeDir>\data\secrets.json` when [PortableMode.isPortable] is active,
/// keeping Windows Credential Manager untouched for portable zips.
class AppSecretsStore {
  final FlutterSecureStorage _secure;

  const AppSecretsStore({FlutterSecureStorage? secure})
      : _secure = secure ?? const FlutterSecureStorage();

  File? get _portableFile {
    final dir = PortableMode.dataDir;
    if (dir == null) return null;
    return File('${dir.path}${Platform.pathSeparator}secrets.json');
  }

  Map<String, String> _readPortableMap(File f) {
    if (!f.existsSync()) return <String, String>{};
    try {
      final raw = jsonDecode(f.readAsStringSync());
      if (raw is Map) {
        return {
          for (final e in raw.entries)
            if (e.value != null) '${e.key}': '${e.value}',
        };
      }
    } catch (_) {}
    return <String, String>{};
  }

  void _writePortableMap(File f, Map<String, String> map) {
    try {
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(map),
        flush: true,
      );
    } catch (_) {}
  }

  Future<String?> read({required String key}) async {
    final pf = _portableFile;
    if (pf != null) return _readPortableMap(pf)[key];
    return _secure.read(key: key);
  }

  Future<void> write({required String key, required String? value}) async {
    final pf = _portableFile;
    if (pf != null) {
      final map = _readPortableMap(pf);
      if (value == null) {
        map.remove(key);
      } else {
        map[key] = value;
      }
      _writePortableMap(pf, map);
      return;
    }
    await _secure.write(key: key, value: value);
  }

  Future<void> delete({required String key}) async {
    final pf = _portableFile;
    if (pf != null) {
      final map = _readPortableMap(pf)..remove(key);
      _writePortableMap(pf, map);
      return;
    }
    await _secure.delete(key: key);
  }
}
