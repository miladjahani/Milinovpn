import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:pointycastle/digests/sha256.dart';

import 'updates.dart';
import 'vpn_channel.dart';

/// Downloads the release APK to the app cache. The actual install is handled by Android's
/// package installer (see VpnChannel.installApk); nothing here needs a third-party plugin.
class UpdateInstaller {
  final http.Client client;

  /// A test seam; production uses the app's native cache directory.
  final Future<String> Function()? cacheDir;
  const UpdateInstaller(this.client, {this.cacheDir});

  /// Downloads [update]'s APK and reports progress as a fraction (0–1). Returns the file.
  Future<File> download(
    AppUpdate update, {
    void Function(double fraction, int received, int total)? onProgress,
  }) async {
    final url = update.apkUrl;
    if (url == null || url.isEmpty) {
      throw const UpdateException(
        'This release has no APK for this phone. Open the release page instead.',
      );
    }

    final base = await (cacheDir?.call() ?? VpnChannel.cacheDir());
    if (base.isEmpty) {
      throw const UpdateException("Couldn't find the app cache directory.");
    }
    final dir = Directory('$base/updates');
    await dir.create(recursive: true);
    final file = File('${dir.path}/MiliConfig-${update.version}.apk');
    // Download to a temporary file: a failed or interrupted download must never
    // replace the last good APK that is already on disk.
    final part = File('${file.path}.part');
    if (await part.exists()) await part.delete();
    Future<void> discardPart() async {
      try {
        if (await part.exists()) await part.delete();
      } catch (_) {
        // The cache cleaner removes it later.
      }
    }

    final request = http.Request('GET', Uri.parse(url));
    final http.StreamedResponse response;
    try {
      response = await client.send(request).timeout(const Duration(seconds: 30));
    } catch (e) {
      throw UpdateException("Can't reach GitHub: $e");
    }
    if (response.statusCode != 200) {
      throw UpdateException('Download failed (HTTP ${response.statusCode})');
    }

    final total = response.contentLength ?? 0;
    var received = 0;
    final sink = part.openWrite();
    try {
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(
          total > 0 ? (received / total).clamp(0.0, 1.0).toDouble() : 0.0,
          received,
          total,
        );
      }
    } catch (e) {
      await sink.close();
      await discardPart();
      throw UpdateException('The download was interrupted: $e');
    } finally {
      await sink.close();
    }

    if (received < 64 * 1024) {
      await discardPart();
      throw const UpdateException('The downloaded file is incomplete. Try again.');
    }
    if (!await _isZip(part)) {
      await discardPart();
      throw const UpdateException('GitHub returned a file that is not an APK.');
    }
    final expected = update.sha256;
    if (expected != null) {
      final actual = await _sha256(part);
      if (actual != expected) {
        await discardPart();
        throw const UpdateException(
          'The download failed its integrity check. Try again.',
        );
      }
    }
    // Replace the final file only after every check passed.
    if (await file.exists()) await file.delete();
    return part.rename(file.path);
  }

  /// Lower-case hex SHA-256 of [file].
  static Future<String> _sha256(File file) async {
    final out = SHA256Digest().process(await file.readAsBytes());
    return out.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static Future<bool> _isZip(File file) async {
    final handle = await file.open();
    try {
      final head = await handle.read(2);
      return head.length == 2 && head[0] == 0x50 && head[1] == 0x4B;
    } finally {
      await handle.close();
    }
  }
}
