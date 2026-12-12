# Defect register

Severity: S1 critical, S2 high, S3 medium, S4 low. "Static" means verified by
reading code and tests, not on a device.

| # | Severity | Area | Defect | Fix | File(s) | Test |
| --- | --- | --- | --- | --- | --- | --- |
| D1 | S1 | Build | `worker/worker.min.js` and `assets/tor/bridges.json` were git-ignored; `flutter pub get`/`test` failed on a clean clone. | Whitelisted both paths; added `worker/worker.js` as a bundled fallback asset; `CloudflareApi.loadWorkerSource()`. | `.gitignore`, `pubspec.yaml`, `lib/services/cloudflare_api.dart` | `flutter test` |
| D2 | S1 | Worker | `crypto is not defined` on Node < 19 in the protocol test. | Install `node:crypto` `webcrypto` on `globalThis` when missing. | `scripts/test_worker_protocol.mjs` | 11 protocol checks pass |
| D3 | S1 | Android | `MihomoChannel.start()` ran without the VPN consent check, so the service could start without permission. | `VpnChannel.prepare()` before start in Dart; `VpnService.prepare(this) == null` check in `MainActivity` `"start"`. | `lib/state/app_state.dart`, `MainActivity.kt` | static |
| D4 | S1 | Networking | Every tunnel-dependent HTTP call assumed Xray's port 10808, so Mihomo sessions (7892) sent app traffic to a dead proxy. | `AppState.activeProxyPort`; all call sites use it. | `app_state.dart`, `local_proxy.dart`, `mili_toolbox_page.dart`, `proton_tab.dart`, `dashboard_tools.dart` | `test/proxy_port_and_disconnect_test.dart` |
| D5 | S2 | Lifecycle | Disconnect used the currently selected engine, not the running one; changing the selector mid-session left the real tunnel up. | `_activeEngine` recorded at connect time and used by `disconnect()`. | `app_state.dart` | same test file |
| D6 | S2 | Lifecycle | A slow `stopTun` left the UI stuck on "connected" until force stop. | `disconnect()` resets status in `finally`; desktop stop is per-engine try/catch. | `app_state.dart` | same test file |
| D7 | S2 | Mihomo | "Connected" was reported as soon as the TUN started, before the provider had any node. | Bounded 20 s wait for the first node; on timeout the core is stopped and a clear error is raised. | `app_state.dart`, `mihomo_controller.dart` | static |
| D8 | S2 | Security | Mihomo's loopback API (port 9090) had no authentication. | Per-session 24-byte random `secret` in the YAML; `Authorization: Bearer` on every API call. | `mihomo_profile.dart`, `mihomo_controller.dart` | static |
| D9 | S2 | Security | LAN proxy credentials were inserted into the proxy URL unencoded, so `@`, `:`, `/` broke it. | `Uri.encodeComponent` for user and password. | `local_proxy.dart` | test file above |
| D10 | S2 | Worker | A second WebSocket frame could be parsed as a protocol header while the first connect was in flight. | Connect promise is stored, awaited, and writes are serialised. | `worker/worker.js` | protocol tests |
| D11 | S2 | Worker | DoH path rejected `/<uuid>/` (trailing slash) used by some clients. | Trailing slashes are normalised before the compare. | `worker/worker.js` | static |
| D12 | S2 | Worker | Third-party proxy-IP fallback (`CMLiussss.net`) was always on and could not be disabled. | `pipsfb: false` in the Worker ENV disables it; the pools are then empty and the dial fails closed. | `worker/worker.js` | static |
| D13 | S2 | Updates | The APK was written straight to the final path and the old file was deleted first. | Download to `.part`, validate size/zip/SHA-256, then rename over the final file; `.part` removed on failure. | `update_installer.dart` | `test/update_installer_test.dart` |
| D14 | S2 | Updates | No integrity check of the downloaded file. | `AppUpdate.sha256` from GitHub's asset `digest`; mismatch deletes the temp file. | `updates.dart`, `update_installer.dart` | same test file |
| D15 | S2 | Desktop | A UAC prompt and a synchronous PowerShell probe blocked start-up for every user. | Elevation removed from `main()`; requested only for whole-system connect when the real token is not elevated. | `main.dart`, `elevation.dart`, `app_state.dart` | static |
| D16 | S3 | Desktop | Browsers kept the old proxy until the next WinINET poll. | `InternetSetOptionW` for `SETTINGS_CHANGED` and `REFRESH` after enable/disable. | `system_proxy.dart` | static |
| D17 | S3 | Desktop | A crash left the system proxy on 127.0.0.1 with no tunnel. | `SystemProxy.recover()` at start-up restores the saved values when the marker exists. | `system_proxy.dart`, `app_state.dart` | static |
| D18 | S3 | Android | The Quick Settings tile ignored the Mihomo engine. | `MiliTileService` listens to `MihomoStatus` and toggles `MihomoVpnService`. | `MiliTileService.kt` | static |
| D19 | S3 | Build | Release builds silently fell back to the debug signing key. | Hard failure unless `-PallowDebugSigning=true`; explicit warning otherwise. | `android/app/build.gradle.kts` | static |
| D20 | S3 | UI | `setState` after `await` without `mounted` in the scanner page. | `if (!mounted) return;` after the awaited calls. | `cloudflare_scanner_page.dart` | static |
| D21 | S3 | UI | Batch timezone/locale widgets stayed English while the app language changed. | `locale`, `supportedLocales`, Material/Cupertino/Widgets delegates. | `main.dart`, `pubspec.yaml` | static |
| D22 | S4 | Memory | `ValueNotifier`s were never disposed; the LAN timer ran forever. | All notifiers disposed; timer only while LAN sharing is on or a tunnel is up. | `app_state.dart` | static |
| D23 | S4 | Code | Dead widgets/fields/imports produced 30+ analyzer warnings; `home_page.dart` was unused. | Removed dead declarations and imports; deleted `home_page.dart`. | many `lib/ui/*` | `flutter analyze` (0 warnings) |
| D24 | S4 | Logging | Empty `catch (_) {}` in the scanner and panel client hid failures. | `debugPrint` diagnostics that contain no URLs or credentials. | `mili_live_scanner.dart`, `mili_panel_client.dart` | static |

## Known and accepted limitations

- The loopback controller secret is generated per app session, not stored in the
  keystore. A restart rotates it, which is safe because the config is rewritten
  at every connect.
- GitHub's asset `digest` is served by the same origin as the APK. It detects a
  corrupted download, not a compromised GitHub account.
- The Mihomo provider wait has a 20 s ceiling; a very slow panel can still fail
  and shows an explicit error instead of a false "connected".
