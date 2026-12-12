# Engineering baseline — Milinovpn / MiliConfig

Recorded at the start of the `engineering/milinovpn-complete-repair` workstream.

## Repository

- Repository: `miladjahani/Milinovpn` (connected through Freebuff).
- Default branch: `main`.
- Baseline for this work: branch `release/v2.13.1`, commit `1a94b45`
  ("Release 2.13.1: fix Mihomo on Android — disconnect, node loading, and core read safety").
- Baseline version: `pubspec.yaml` `2.13.1+39`, `lib/version.dart` `kAppVersion = '2.13.1'`.
  Both values match.
- Engineering branch: `engineering/milinovpn-complete-repair`, created from `1a94b45`.
- Working tree before the work: 39 modified/untracked paths from the v2.13.1 hotfix.

## Architecture (as found)

| Area | Location | Notes |
| --- | --- | --- |
| App state | `lib/state/app_state.dart` | Single `ChangeNotifier`; owns profile, device settings, engine selection, connection lifecycle. |
| Xray engine | `lib/services/*`, `lib/services/xray_config.dart` | Config builder, Android VPN service, desktop child process. |
| Mihomo engine | `lib/models/mihomo_profile.dart`, `lib/services/mihomo_channel.dart`, `lib/services/mihomo_controller.dart`, `android/.../MihomoCore.kt`, `MihomoVpnService.kt` | YAML config, bundled libmihomo AAR on Android, loopback API on desktop. |
| Android VPN | `android/app/src/main/kotlin/com/miliconfig/vpn/` | `MiliVpnService` (Xray), `MihomoVpnService` (Mihomo), `CoreManager`, `MihomoStatus`, `MiliTileService`. |
| Desktop | `lib/desktop/` | `DesktopTunnel`, `WindowsTor`, `WindowsMihomo`, `SystemProxy`, `elevation.dart`. |
| Cloudflare Worker | `worker/worker.js` (+ generated `worker.min.js`) | VLESS/Trojan/Shadowsocks over WebSocket, XHTTP, DoH, fallback. |
| Updates | `lib/services/updates.dart`, `lib/services/update_installer.dart` | GitHub latest release, APK download, package installer. |
| UI | `lib/ui/` | Expressive dashboard, Mihomo routes, scanner, settings, i18n (`mili_i18n.dart`). |
| CI | `.github/workflows/ci.yml`, `release.yml` | Analyze, test, release artifacts. |

## Runtime dependencies (pubspec, unchanged unless noted)

`flutter`, `flutter_localizations` (added for Material/Cupertino localization),
`file_selector`, `flutter_secure_storage`, `http`, `http_parser`,
`material_symbols_icons`, `mobile_scanner`, `pointycastle`, `qr_flutter`,
`shared_preferences`, `window_manager`.

## Baseline verification performed

- `flutter pub get` — succeeds.
- `flutter analyze --no-pub` on the baseline hotfix: 59 issues (info/warning), no errors.
- `flutter test --no-pub` on the baseline hotfix: 283 passed, 1 skipped.
- `node scripts/test_worker_protocol.mjs`: not runnable on Node < 19 without a
  WebCrypto shim (fixed in this workstream).

## Toolchain available in this environment

| Tool | State |
| --- | --- |
| Flutter 3.47.x (stable) | available |
| Dart (bundled) | available |
| Node.js 24 | available |
| Android SDK / Gradle | **absent** (`ANDROID_HOME` unset) |
| clang / cmake / ninja / GTK3 | **absent** |

Consequence: Android/Kotlin compilation and desktop builds are BLOCKED here and
must run in CI or on a machine with the toolchains.
