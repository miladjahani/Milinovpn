# Final release report — Milinovpn engineering repair

- Repository: `miladjahani/Milinovpn`
- Engineering branch: `engineering/milinovpn-complete-repair`
- Baseline commit: `1a94b45` (v2.13.1)
- Final implementation commit: see the last commit on the branch
- Version: unchanged `2.13.1+39` (no behavior-breaking release was cut here)

## 1. What was actually changed

- Build and assets: `worker.min.js` and `assets/tor/bridges.json` are tracked;
  the readable worker source is bundled as a fallback; CI no longer fabricates
  assets and treats warnings as failures.
- Android: Mihomo now requires VPN consent before start (Dart and Kotlin); the
  Quick Settings tile follows both `CoreManager` and `MihomoStatus`; release
  builds fail instead of silently using the debug key.
- Flutter state: one `activeProxyPort` drives every tunnel HTTP call;
  `_activeEngine` makes disconnect stop the running engine; the Mihomo connect
  waits, bounded, for its first node and stops the core if none arrives.
- Security: random per-session secret for Mihomo's loopback API with a bearer
  header; proxy credentials are percent-encoded.
- Updates: `.part` download, size/zip/SHA-256 checks, atomic replace, last good
  APK preserved; checksum comes from GitHub's asset digest when present.
- Desktop: UAC no longer blocks start-up; WinINET refresh after proxy changes;
  recovery of a proxy left by a crash; notifiers and the LAN timer released.
- Worker: frame serialisation around the first upstream connect, DoH trailing
  slash, opt-out third-party proxy fallback, WebCrypto shim in the test.
- UI: Material/Cupertino localization delegates wired; unused page and dead
  widgets removed; empty catch blocks log safely.

## 2. Features preserved

All connection types (Worker/VLESS, WARP, MASQUE, Psiphon, Tor, Serverless,
node), both engines (Xray and Mihomo), Mihomo purpose routes, subscriptions,
scanner, dashboard, settings, Proton, update flow and desktop tunnel behavior
are unchanged except for the defects listed in `docs/DEFECT_REGISTER.md`.

## 3. Tests actually executed

| Command | Result |
| --- | --- |
| `flutter pub get` | success |
| `flutter analyze --no-pub` | 0 errors, 0 warnings, 22 info |
| `flutter test --no-pub --concurrency=1 --timeout 180s` | 291 passed, 3 skipped, exit 0 |
| `node scripts/test_worker_protocol.mjs` | 11 checks passed, exit 0 |
| `npm run minify` (worker) | success |

## 4. Not executed / blocked

- Android/Kotlin compile, unit tests, debug and release builds: no Android SDK
  in this environment.
- Linux/Windows desktop builds: no clang, cmake, ninja or GTK3, and no Windows
  host.
- Emulator, physical device, packet capture, handover, force-stop and long-run
  tests: no device.
- No APK, AAB or desktop artifact was produced.
- No memory profiling was run, so no full leak-free claim is made.

## 5. Build instructions

Android (machine with Android SDK 34+ and JDK 17):

```
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build apk --release --split-per-abi        # release key in android/key.properties
flutter build apk --debug                          # no signing needed
```

Linux desktop (clang, cmake, ninja, GTK3):

```
flutter pub get && flutter build linux --release
```

Windows desktop (Visual Studio C++ toolchain):

```
flutter pub get && flutter build windows --release
```

Worker:

```
cd worker && npm install && npm run minify
node ../scripts/test_worker_protocol.mjs
```

Android unit tests and Kotlin compile:

```
cd android && ./gradlew testDebugUnitTest assembleDebug
```

## 6. Remaining limitations

- Device-level VPN verification is pending (see `docs/TEST_EVIDENCE.md`).
- UI hardcoded-string sweep and the full `mounted` audit are partial.
- Android services still lack a generation token; a stale command can in theory
  race a new one.
- The update checksum comes from the same origin as the APK, so it proves
  integrity, not publisher identity.
- The source ZIP hash is written next to the archive (`dist/SHA256SUMS`), not
  inside it, because the hash changes when the report is included.

## 7. Status

Validated engineering build. **Not** certified as production-verified until
the Android build and device matrix run in CI or on real hardware.
