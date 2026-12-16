# Publishing MiliConfig on F-Droid

F-Droid does not take an APK upload. It builds the app from source on its own
build server. Two things are needed:

1. This repository has the source, the F-Droid build variant and the Fastlane
   metadata.
2. A recipe in the `fdroid/fdroiddata` repository (on GitLab) lists the build.
   The recipe is submitted as a merge request and reviewed by F-Droid.

## What is already in this repository

- `fastlane/metadata/android/en-US/` and `fa/`: title, short and full
  description, changelog for version code 47 and the 512x512 icon.
- F-Droid build variant. It is the normal app with two changes:
  - `--dart-define=FDROID_BUILD=true` turns off the in-app updater
    (`lib/services/build_flags.dart`); the store handles updates.
  - `ORG_GRADLE_PROJECT_fdroidBuild=true` limits `REQUEST_INSTALL_PACKAGES` to
    API 23 in the merged manifest, below minSdk 24, so the app cannot install
    APKs.
  Local build: `bash scripts/build_fdroid.sh`.
- `fdroid/com.miliconfig.vpn.yml`: draft recipe for the merge request.

## Before you submit: policy blockers

F-Droid's inclusion policy allows prebuilt binaries only from trusted sources
(Debian main, Maven Central, Google Maven and a few others) or when built from
source during the build. The current build downloads three binaries:

- `libtor.so` and `liblyrebird.so` from Tor Project's expert bundles
  (`scripts/fetch_tor.sh`). Tor Project's download server is not on F-Droid's
  trusted list. A reviewer will very likely ask for Tor and lyrebird to be
  built from source (Tor VPN's recipe builds its native parts from source).
- The Mihomo AAR (`oviron/libmihomo-android`, GPL-3.0) from a GitHub release.
  The source is free; the recipe must build it from source (the repository has
  `build-native.sh` and Gradle) instead of downloading the AAR, or the download
  task in `android/app/build.gradle.kts` must use a locally built AAR.
- `scripts/build_psiphon.sh` and `scripts/build_xray.sh` already build from
  source in this repository, so they fit the policy.
- Geo data (`scripts/fetch_geo.sh`) and Tor bridges
  (`scripts/fetch_tor_bridges.sh`) are data, not executables. Pinning their
  versions or committing them is safer for reproducibility.

Until Tor/lyrebird and Mihomo are built from source, the recipe is a draft and
may be rejected by F-Droid's reviewers.

## Submission steps (needs your GitLab account)

1. Merge this branch into `main` and push it.
2. Set `commit:` in `fdroid/com.miliconfig.vpn.yml` to that commit's full hash.
3. Fork `https://gitlab.com/fdroid/fdroiddata` on GitLab and create a branch.
4. Add the recipe as `metadata/com.miliconfig.vpn.yml` (remove the comments at
   the top of the draft).
5. Run locally if you have the tools: `fdroid readmeta`, `fdroid lint
   com.miliconfig.vpn`, `fdroid build -v -l com.miliconfig.vpn`.
6. Push the branch and open a merge request with F-Droid's template.
7. Watch the pipeline. After merge, a build and signing usually takes 24 to 48
   hours.

GitLab has no token in this environment, so the merge request could not be
opened here, and the Android SDK/NDK are not installed here, so the recipe was
not built with `fdroid build`.

## Faster alternative: IzzyOnDroid

IzzyOnDroid is an F-Droid-compatible repository that accepts the signed APKs
from GitHub releases and reads the same `fastlane/` metadata. It has no
build-from-source rule for Tor. To publish there, open an issue at
`https://gitlab.com/IzzyOnDroid/repo` with the repository link and the app ID
`com.miliconfig.vpn`.

## After every release

- Bump `version` in `pubspec.yaml` and keep `lib/version.dart` and
  `RELEASE_NOTES.md` in step (the release workflow checks this).
- Add `fastlane/metadata/android/<locale>/changelogs/<versionCode>.txt` (500
  characters or less) for the new version code, for example `48.txt`.
- F-Droid's AutoUpdateMode picks up new `vX.Y.Z` tags automatically.
