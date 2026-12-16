#!/usr/bin/env bash
# Builds the store (F-Droid) APK locally: no in-app updater, no install-APK
# permission. This is not signed with the release key; F-Droid signs the build
# on its own build server. Needs the native cores prepared first (see README).
set -euo pipefail
cd "$(dirname "$0")/.."

ORG_GRADLE_PROJECT_fdroidBuild=true flutter build apk --release \
  --dart-define=FDROID_BUILD=true "$@"
