# Engineering progress

Branch: `engineering/milinovpn-complete-repair`
Baseline: `1a94b45` (v2.13.1)

Status: DONE = implemented and checked with the named test; STATIC = code read
and unit-tested where possible; BLOCKED = toolchain or device missing.

| Stage | Area | Status | Evidence |
| --- | --- | --- | --- |
| 1 | Baseline and build integrity | DONE | `pub get`, `analyze`, `test`; worker and tor assets now tracked; versions match. |
| 2 | Mihomo subscription reliability | DONE | URL scheme/host validation; 15 s timeout; bounded wait in `connect()`. Tests in `test/mihomo_controller_test.dart`. |
| 3 | Provider/node readiness | DONE | `_waitForMihomoNodes()` — 20 s ceiling; stops the core on failure. STATIC on device. |
| 4 | Ports and engine lifecycle | DONE | `activeProxyPort`; `_activeEngine`; idempotent desktop stop. `test/proxy_port_and_disconnect_test.dart`. |
| 5 | Security and auth | DONE | Controller secret + bearer header; credential encoding; no secrets in logs. |
| 6 | Worker protocols | DONE | Slash normalisation, frame race, opt-out fallback; 11 protocol checks. |
| 7 | Update integrity | DONE | `.part` download, size/zip/SHA-256, atomic rename; keeps last good file. Unit tested. |
| 8 | Desktop system proxy | DONE | Save/restore, WinINET refresh, crash recovery. STATIC on Windows. |
| 9 | Native resources | PARTIAL | Bounded stops already existed; no new unbounded loops added. Android process lifecycle not re-tested. |
| 10 | Flutter async safety | PARTIAL | Fixed the scanner page; full sweep of all pages not completed. |
| 11 | UI / localization | PARTIAL | Localization delegates wired; large hardcoded-string sweep not completed. |
| 12 | End-to-end routing audit | BLOCKED | No device or packet capture in this environment. |
| 13 | Release engineering and CI | DONE | CI: analyze with 0 warnings, tests, worker protocol; release signing now fails closed. |
| 14 | VPN lifecycle ordering | PARTIAL | Permission → start → node readiness implemented for Mihomo; Xray ordering unchanged and only read. |
| 15 | Operational resilience | BLOCKED | Needs device: handover, loss, cancellation timing. |
| 16 | Android service state machine | PARTIAL | Tile and permission fixed; generation-token redesign not done. |
| 17 | Memory and stability | PARTIAL | Notifier/timer leaks fixed; no profiling evidence, so no claim of full leak removal. |

## Next exact tasks

1. Android/Kotlin compile and unit test in CI (Gradle tasks).
2. Finish the `mounted` sweep and the hardcoded-string sweep.
3. Add a generation token to `MiliVpnService`/`MihomoVpnService` so stale commands cannot change the live state.
4. Device matrix: connect/disconnect, engine switch, Wi-Fi↔mobile, force stop.
