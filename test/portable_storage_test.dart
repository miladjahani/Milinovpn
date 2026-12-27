import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mili_vpn/desktop/portable_storage.dart';
import 'package:mili_vpn/desktop/windows_engines.dart';
import 'package:shared_preferences_platform_interface/types.dart';

void main() {
  group('Windows PortableMode storage', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('miliconfig_portable_test_');
      PortableMode.setTestOverride(tempDir.path);
    });

    tearDown(() {
      PortableMode.setTestOverride(null);
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('PortableSharedPreferencesStore persists preferences inside portable folder', () async {
      final prefsFile = File('${tempDir.path}${Platform.pathSeparator}preferences.json');
      final store = PortableSharedPreferencesStore(prefsFile);

      await store.setValue('String', 'flutter.theme', 'obsidian');
      await store.setValue('Bool', 'flutter.wizard_done', true);
      await store.setValue('StringList', 'flutter.nodes', ['vless://a', 'vless://b']);

      expect(prefsFile.existsSync(), isTrue);

      // Re-open with a fresh store instance to prove disk persistence.
      final reloaded = PortableSharedPreferencesStore(prefsFile);
      final all = await reloaded.getAll();
      expect(all['flutter.theme'], 'obsidian');
      expect(all['flutter.wizard_done'], isTrue);
      expect(all['flutter.nodes'], ['vless://a', 'vless://b']);

      final filtered = await reloaded.getAllWithParameters(
        GetAllParameters(
          filter: PreferencesFilter(prefix: 'flutter.theme'),
        ),
      );
      expect(filtered.keys, ['flutter.theme']);

      await reloaded.remove('flutter.theme');
      expect((await reloaded.getAll()).containsKey('flutter.theme'), isFalse);

      await reloaded.clear();
      expect(await reloaded.getAll(), isEmpty);
    });

    test('AppSecretsStore stores secrets inside portable folder without touching OS vault', () async {
      const secrets = AppSecretsStore();
      await secrets.write(key: 'cf_accounts', value: '[{"id":"acc1"}]');
      expect(await secrets.read(key: 'cf_accounts'), '[{"id":"acc1"}]');

      final secretsFile = File('${tempDir.path}${Platform.pathSeparator}secrets.json');
      expect(secretsFile.existsSync(), isTrue);

      await secrets.delete(key: 'cf_accounts');
      expect(await secrets.read(key: 'cf_accounts'), isNull);
    });

    test('WindowsEngines.runtimeDir routes into portable data directory', () {
      final dir = WindowsEngines.runtimeDir('mihomo');
      expect(dir.path.startsWith(tempDir.path), isTrue);
      expect(dir.path, contains('mihomo'));
    });
  });
}
