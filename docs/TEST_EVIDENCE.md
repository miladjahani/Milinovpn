# Test evidence

All commands below were executed in the Freebuff workspace on the
`engineering/milinovpn-complete-repair` branch. Results are copied from the
actual output.

## Environment

- Flutter 3.47.7 (stable, revision abaf9c5237).
- Dart bundled with that Flutter.
- Node.js v24.22.1.
- Terser 5.51.x (`worker/package.json` pins 5.51.2).
- No Android SDK, no clang/cmake/ninja, no GTK3.

## A. Static checks

### A1 — Flutter analysis

```
flutter analyze --no-pub
22 issues found. (ran in 4.8s)
```

All 22 are `info`. **0 errors, 0 warnings.**

### A2 — Worker syntax and minify

```
cd worker && npm install && npm run minify
> terser worker.js --module --compress passes=3,drop_console=true --mangle -o worker.min.js
```

`worker/worker.min.js` written (14,334 bytes).

## B. Unit tests

### B1 — Worker protocol

```
node scripts/test_worker_protocol.mjs
  ok  decrypts Xray AEAD stream split into uneven chunks
  ok  server stream decodes with the Xray AEAD reader
  ...
11 checks passed
```

Exit code 0.

### B2 — New and targeted tests

```
flutter test --no-pub test/mihomo_controller_test.dart \
  test/update_installer_test.dart test/proxy_port_and_disconnect_test.dart
00:02 +16: All tests passed!
```

Covers: activeProxyPort for Xray (10808) and Mihomo (7892), null while
disconnected, percent-encoded proxy credentials, disconnect after an engine
switch, subscription URL validation, atomic download with a bad checksum that
keeps the previous APK.

### B3 — Full Flutter suite

```
flutter test --no-pub --concurrency=1 --timeout 180s
00:52 +291 ~3: All tests passed!
EXIT=0
```

291 passed, 3 skipped, 0 failed.

The 3 skips are the two `desktop_tunnel_test` process tests (they need
`MILICONFIG_TEST_XRAY` pointing at a real Xray binary) and the embedded Tor
bridge test (no fetched bridge list in this build).

## C. Integration tests

**NOT RUN.** No emulator or physical device is available.

## D. Build tests

| Target | Result | Reason |
| --- | --- | --- |
| Android debug APK | **BLOCKED** | No `ANDROID_HOME` / Android SDK, so Gradle cannot run. |
| Android release APK | **BLOCKED** | Same, plus signing secrets are not present. |
| Linux desktop | **BLOCKED** | clang, cmake, ninja and GTK3 are not installed. |
| Windows desktop | **BLOCKED** | Not a Windows host. |
| Worker bundle | **PASS** | Terser minify succeeded; protocol tests pass. |

No APK, AAB or desktop artifact is claimed. Build instructions are in
`docs/FINAL_RELEASE_REPORT.md`.

## E. Emulator tests

**NOT RUN.**

## F. Physical-device tests

**NOT RUN.** Items that still need a phone: connect/disconnect, rapid toggling,
engine switch, permission revocation, Wi-Fi↔mobile handover, internet loss,
force stop, IPv4/IPv6 exit, DNS routing, long session.

## G. Security and packet-capture tests

**NOT RUN.** No packet capture in this environment.

## Test matrix status

| Category | Status |
| --- | --- |
| A. Static | PASS (0 errors, 0 warnings) |
| B. Unit | PASS (291 + 11 worker checks) |
| C. Integration | BLOCKED (no device) |
| D. Build | PARTIAL — worker PASS, Android/desktop BLOCKED |
| E. Emulator | NOT RUN |
| F. Physical device | NOT RUN |
| G. Security/pcap | NOT RUN |
