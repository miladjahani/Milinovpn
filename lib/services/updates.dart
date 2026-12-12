import 'dart:convert';

import 'package:http/http.dart' as http;

/// A newer release on GitHub (see [UpdateChecker]).
class AppUpdate {
  final String version;

  /// The release notes (Markdown, shown as text).
  final String notes;

  /// The release page.
  final String pageUrl;

  /// The APK for this phone's ABI, or null if the release has none (then [pageUrl]).
  final String? apkUrl;

  /// The desktop archive for this platform (Windows/Linux), or null on Android.
  final String? desktopUrl;

  /// The desktop archive's file name (e.g. `miliconfig-2.6.0-linux-x64.tar.gz`).
  final String? desktopName;

  /// Lower-case SHA-256 of the file to install, when GitHub reports one. The
  /// installer refuses a file that does not match it.
  final String? sha256;

  const AppUpdate({
    required this.version,
    required this.notes,
    required this.pageUrl,
    this.apkUrl,
    this.desktopUrl,
    this.desktopName,
    this.sha256,
  });
}

class UpdateException implements Exception {
  final String message;
  const UpdateException(this.message);

  @override
  String toString() => message;
}

/// Checks the repository's latest release (drafts and pre-releases aren't "latest") against
/// the installed version. Releases are tagged vX.Y.Z and carry one APK per ABI, named
/// `miliconfig-X.Y.Z-<abi>.apk` (see .github/workflows/release.yml).
class UpdateChecker {
  static const repository = 'miladjahani/Milinovpn';
  static const _latest = 'https://api.github.com/repos/$repository/releases/latest';

  final http.Client client;
  const UpdateChecker(this.client);

  /// The newer release, or null when [installed] is the latest. [abis]: the phone's, preferred
  /// first. [desktopAssetSuffix]: set on desktop builds, matching the file published for
  /// that platform.
  Future<AppUpdate?> check({
    required String installed,
    required List<String> abis,
    String? desktopAssetSuffix,
  }) async {
    final http.Response res;
    try {
      res = await client
          .get(
            Uri.parse(_latest),
            headers: {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'MiliConfig',
            },
          )
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      throw UpdateException("Can't reach GitHub: $e");
    }
    if (res.statusCode == 404) {
      throw const UpdateException(
        'GitHub returned 404. The repository may be private or have no published release; update status is unknown.',
      );
    }
    if (res.statusCode != 200) {
      throw UpdateException('GitHub answered HTTP ${res.statusCode}');
    }
    final Map<String, dynamic> json;
    try {
      json = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      throw const UpdateException('Unexpected answer from GitHub');
    }
    final version = '${json['tag_name'] ?? ''}'.replaceFirst(RegExp('^v'), '');
    if (compareVersions(version, installed) <= 0) return null;
    final assets = (json['assets'] as List? ?? const []).whereType<Map>();
    String? apkUrl;
    String? desktopUrl;
    String? desktopName;
    String? sha256;
    if (desktopAssetSuffix != null) {
      final match = assets
          .where((a) => '${a['name']}'.endsWith('-$desktopAssetSuffix'))
          .firstOrNull;
      if (match != null) {
        desktopName = '${match['name']}';
        desktopUrl = '${match['browser_download_url']}';
        sha256 = _digest(match);
      }
    } else {
      for (final abi in abis) {
        final match = assets
            .where((a) => '${a['name']}'.endsWith('-$abi.apk'))
            .firstOrNull;
        if (match == null) continue;
        apkUrl = '${match['browser_download_url']}';
        sha256 = _digest(match);
        break;
      }
    }
    return AppUpdate(
      version: version,
      notes: '${json['body'] ?? ''}'.trim(),
      pageUrl: '${json['html_url'] ?? 'https://github.com/$repository/releases'}',
      apkUrl: apkUrl,
      desktopUrl: desktopUrl,
      desktopName: desktopName,
      sha256: sha256,
    );
  }
}

/// GitHub's per-asset digest (`sha256:…`); null when the release has none.
String? _digest(Map asset) {
  final value = '${asset['digest'] ?? ''}'.trim().toLowerCase();
  if (value.startsWith('sha256:')) {
    final hex = value.substring(7);
    return RegExp(r'^[0-9a-f]{64}$').hasMatch(hex) ? hex : null;
  }
  return null;
}

/// Compares "X.Y.Z" versions numerically (missing or non-numeric parts count as 0); anything
/// after a "+" or "-" (build number, pre-release) is ignored.
int compareVersions(String a, String b) {
  List<int> parts(String v) => v.split(RegExp(r'[+-]')).first.split('.').map((p) => int.tryParse(p) ?? 0).toList();
  final pa = parts(a), pb = parts(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0, y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}
